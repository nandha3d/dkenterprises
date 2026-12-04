import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';

class QuickExpenseScreen extends ConsumerStatefulWidget {
  final bool embedded;
  final bool? initialBatchMode;

  const QuickExpenseScreen({
    super.key,
    this.embedded = false,
    this.initialBatchMode,
  });

  @override
  ConsumerState<QuickExpenseScreen> createState() => _QuickExpenseScreenState();
}

enum _ExpenseEntryMode {
  quickRows,
  fullDetailed,
}

class _ExpenseAccountOption {
  final int? id;
  final String name;
  final double currentBalance;

  const _ExpenseAccountOption({
    this.id,
    required this.name,
    this.currentBalance = 0.0,
  });
}

class _ExpenseCategoryOption {
  final int? id;
  final String name;

  const _ExpenseCategoryOption({
    this.id,
    required this.name,
  });
}

class _QuickExpenseRow {
  final TextEditingController itemCtrl;
  final TextEditingController amountCtrl;
  String category;
  String paymentMode;

  _QuickExpenseRow({
    String item = '',
    String amount = '',
    required this.category,
    required this.paymentMode,
  })  : itemCtrl = TextEditingController(text: item),
        amountCtrl = TextEditingController(text: amount);

  double get amount => double.tryParse(amountCtrl.text.trim()) ?? 0.0;

  void dispose() {
    itemCtrl.dispose();
    amountCtrl.dispose();
  }
}

class _SavedSessionEntry {
  final String entryType;
  final double amount;
  final String itemTitle;
  final String category;
  final String paymentMode;
  final String paymentAccount;
  final DateTime createdAt;
  final bool queuedOffline;

  const _SavedSessionEntry({
    required this.entryType,
    required this.amount,
    required this.itemTitle,
    required this.category,
    required this.paymentMode,
    required this.paymentAccount,
    required this.createdAt,
    this.queuedOffline = false,
  });
}

class _QuickExpenseScreenState extends ConsumerState<QuickExpenseScreen> {
  static const List<String> _paymentModes = [
    'Cash',
    'UPI / GPay',
    'Card',
    'Bank Transfer',
    'Cheque',
  ];

  static const List<String> _defaultOutCategories = [
    'Operational Expense',
    'Fuel / Diesel',
    'Food & Tea',
    'Supplies',
    'Staff / Bata',
    'Maintenance',
    'Utilities / Rent',
    'Misc Expense',
  ];

  static const List<String> _defaultInCategories = [
    'Cash Inflow',
    'Counter Deposit',
    'Owner Capital',
    'Other Receipt',
  ];

  static const List<int> _quickAmounts = [50, 100, 200, 500, 1000];

  late _ExpenseEntryMode _mode;
  DateTime _entryDate = DateTime.now();
  String _entryType = 'OUT'; // 'OUT' | 'IN'
  bool _isSubmitting = false;
  bool _isLoadingMeta = false;

  // Shared Top Expense Account state
  List<_ExpenseAccountOption> _accounts = const [
    _ExpenseAccountOption(name: 'CASH'),
    _ExpenseAccountOption(name: 'Bank / UPI'),
  ];
  String _selectedAccount = 'CASH';

  // Categories & optional tags loaded from API
  List<_ExpenseCategoryOption> _apiCategories = const [];
  List<String> _companyTags = const ['GENERAL'];
  List<String> _vehicleStaffSuggestions = const [];

  // Default Multi-Row Quick mode state
  final List<_QuickExpenseRow> _quickRows = [];

  // Full Detailed mode state
  final _detailedAmountCtrl = TextEditingController();
  final _detailedAmountFocus = FocusNode();
  final _detailedItemCtrl = TextEditingController();
  final _detailedCompanyTagCtrl = TextEditingController();
  final _detailedBillNoCtrl = TextEditingController();
  final _detailedVehicleStaffCtrl = TextEditingController();
  final _detailedNoteCtrl = TextEditingController();
  late String _detailedCategory;
  String _detailedPaymentMode = 'Cash';
  String _detailedCompanyTag = 'GENERAL';

  final List<_SavedSessionEntry> _sessionEntries = [];

  @override
  void initState() {
    super.initState();
    // Multi-Row Quick is the default; passing initialBatchMode: false opens Full Detailed.
    _mode = widget.initialBatchMode == false
        ? _ExpenseEntryMode.fullDetailed
        : _ExpenseEntryMode.quickRows;
    _initContextDefaults();
    _detailedCategory = _activeCategoryNames.first;
    _quickRows.add(
      _QuickExpenseRow(
        category: _activeCategoryNames.first,
        paymentMode: _defaultModeForAccount(_selectedAccount),
      ),
    );
    _fetchExpenseMetadata();
  }

  void _initContextDefaults() {
    final auth = ref.read(authNotifierProvider);
    final activeCompany = auth.activeCompany;
    final companyTag = (activeCompany?.name ?? '').trim().toUpperCase();
    final tags = <String>{
      if (companyTag.isNotEmpty) companyTag,
      for (final c in auth.companies)
        if (c.name.trim().isNotEmpty) c.name.trim().toUpperCase(),
      'GENERAL',
    };
    _companyTags = tags.toList();
    _detailedCompanyTag = _companyTags.first;
  }

  @override
  void dispose() {
    for (final row in _quickRows) {
      row.dispose();
    }
    _detailedAmountCtrl.dispose();
    _detailedAmountFocus.dispose();
    _detailedItemCtrl.dispose();
    _detailedCompanyTagCtrl.dispose();
    _detailedBillNoCtrl.dispose();
    _detailedVehicleStaffCtrl.dispose();
    _detailedNoteCtrl.dispose();
    super.dispose();
  }

  List<String> get _activeCategoryNames {
    if (_entryType == 'IN') {
      return _defaultInCategories;
    }
    final names = <String>{};
    for (final c in _apiCategories) {
      if (c.name.trim().isNotEmpty) {
        names.add(c.name.trim());
      }
    }
    for (final d in _defaultOutCategories) {
      names.add(d);
    }
    return names.toList();
  }

  int? _categoryIdForName(String name) {
    final lower = name.trim().toLowerCase();
    for (final c in _apiCategories) {
      if (c.name.trim().toLowerCase() == lower) {
        return c.id;
      }
    }
    return null;
  }

  _ExpenseAccountOption? get _selectedAccountOption {
    for (final a in _accounts) {
      if (a.name == _selectedAccount) return a;
    }
    return _accounts.isNotEmpty ? _accounts.first : null;
  }

  String _defaultModeForAccount(String accountName) {
    return accountName.toLowerCase().contains('cash') ? 'Cash' : 'UPI / GPay';
  }

  String _backendPaymentModeValue(String uiMode) {
    return uiMode == 'UPI / GPay' ? 'UPI' : uiMode;
  }

  Future<void> _fetchExpenseMetadata() async {
    setState(() => _isLoadingMeta = true);
    final client = ref.read(apiClientProvider);

    try {
      final summaryRes = await client
          .get<Map<String, dynamic>>(
            ApiEndpoints.expensesAccountsSummary,
            fromJson: (data) => data is Map
                ? Map<String, dynamic>.from(data)
                : <String, dynamic>{},
          )
          .timeout(const Duration(seconds: 6));

      if (!mounted) return;

      if (summaryRes.isSuccess) {
        final raw = summaryRes.dataOrNull ?? const <String, dynamic>{};
        final payload = raw['data'] is Map
            ? Map<String, dynamic>.from(raw['data'] as Map)
            : raw;

        final parsedAccounts = <_ExpenseAccountOption>[];
        final rawAccounts = payload['accounts'];
        if (rawAccounts is List) {
          for (final item in rawAccounts.whereType<Map>()) {
            final name = (item['name'] ?? item['account'] ?? '').toString().trim();
            if (name.isEmpty) continue;
            if (parsedAccounts.any((a) => a.name == name)) continue;
            final rawId = item['id'];
            parsedAccounts.add(
              _ExpenseAccountOption(
                id: rawId is int ? rawId : int.tryParse(rawId?.toString() ?? ''),
                name: name,
                currentBalance:
                    double.tryParse((item['current'] ?? item['balance'] ?? 0).toString()) ?? 0.0,
              ),
            );
          }
        }

        final parsedCategories = <_ExpenseCategoryOption>[];
        final rawCategories = payload['expense_categories'];
        if (rawCategories is List) {
          for (final item in rawCategories.whereType<Map>()) {
            final name = (item['name'] ?? '').toString().trim();
            if (name.isEmpty) continue;
            final rawId = item['id'];
            parsedCategories.add(
              _ExpenseCategoryOption(
                id: rawId is int ? rawId : int.tryParse(rawId?.toString() ?? ''),
                name: name,
              ),
            );
          }
        }

        final parsedCompanyTags = <String>{..._companyTags};
        final rawCompanyTags = payload['company_tags'];
        if (rawCompanyTags is List) {
          for (final t in rawCompanyTags) {
            final s = t.toString().trim().toUpperCase();
            if (s.isNotEmpty) parsedCompanyTags.add(s);
          }
        }

        final parsedStaffTags = <String>[];
        final rawStaffTags = payload['vehicle_staff_tags'] ?? payload['staff_vehicle_tags'];
        if (rawStaffTags is List) {
          for (final t in rawStaffTags) {
            final s = t.toString().trim();
            if (s.isNotEmpty && !parsedStaffTags.contains(s)) {
              parsedStaffTags.add(s);
            }
          }
        }

        setState(() {
          if (parsedAccounts.isNotEmpty) {
            _accounts = parsedAccounts;
            if (!_accounts.any((a) => a.name == _selectedAccount)) {
              _selectedAccount = _accounts.first.name;
            }
          }
          if (parsedCategories.isNotEmpty) {
            _apiCategories = parsedCategories;
          }
          _companyTags = parsedCompanyTags.toList();
          if (!_companyTags.contains(_detailedCompanyTag) && _companyTags.isNotEmpty) {
            _detailedCompanyTag = _companyTags.first;
          }
          _vehicleStaffSuggestions = parsedStaffTags;
          _isLoadingMeta = false;
        });

        // If summary did not embed categories, fetch /expenses/categories once cleanly.
        if (parsedCategories.isEmpty) {
          await _fetchCategoriesFallback();
        }
        return;
      }
    } catch (_) {
      // Offline / network error falls back cleanly to local options.
    }

    if (mounted) {
      setState(() => _isLoadingMeta = false);
    }
  }

  Future<void> _fetchCategoriesFallback() async {
    try {
      final res = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>(
            ApiEndpoints.expenseCategories,
            fromJson: (data) => data is Map
                ? Map<String, dynamic>.from(data)
                : <String, dynamic>{},
          )
          .timeout(const Duration(seconds: 5));
      if (!mounted || !res.isSuccess) return;
      final raw = res.dataOrNull ?? const <String, dynamic>{};
      final list = raw['data'] is List ? raw['data'] as List : const [];
      final parsed = <_ExpenseCategoryOption>[];
      for (final item in list.whereType<Map>()) {
        final name = (item['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final rawId = item['id'];
        parsed.add(
          _ExpenseCategoryOption(
            id: rawId is int ? rawId : int.tryParse(rawId?.toString() ?? ''),
            name: name,
          ),
        );
      }
      if (parsed.isNotEmpty && mounted) {
        setState(() => _apiCategories = parsed);
      }
    } catch (_) {}
  }

  double get _multiRowTotal =>
      _quickRows.fold<double>(0.0, (sum, row) => sum + row.amount);

  void _onAccountChanged(String? newAccount) {
    if (newAccount == null || newAccount == _selectedAccount) return;
    final defaultMode = _defaultModeForAccount(newAccount);
    setState(() {
      _selectedAccount = newAccount;
      _detailedPaymentMode = defaultMode;
      // Sync untouched/all empty rows or default next entries cleanly
      for (final row in _quickRows) {
        if (row.amount <= 0 && row.itemCtrl.text.trim().isEmpty) {
          row.paymentMode = defaultMode;
        }
      }
    });
  }

  void _onEntryTypeChanged(String nextType) {
    if (_entryType == nextType) return;
    setState(() {
      _entryType = nextType;
      final cats = _activeCategoryNames;
      if (!cats.contains(_detailedCategory)) {
        _detailedCategory = cats.first;
      }
      for (final row in _quickRows) {
        if (!cats.contains(row.category)) {
          row.category = cats.first;
        }
      }
    });
  }

  Future<void> _pickEntryDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _entryDate,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null && mounted) {
      setState(() => _entryDate = picked);
    }
  }

  void _addQuickRow() {
    final last = _quickRows.isNotEmpty ? _quickRows.last : null;
    final cats = _activeCategoryNames;
    final nextCat = (last != null && cats.contains(last.category)) ? last.category : cats.first;
    final nextMode = last?.paymentMode ?? _defaultModeForAccount(_selectedAccount);
    setState(() {
      _quickRows.add(
        _QuickExpenseRow(
          category: nextCat,
          paymentMode: nextMode,
        ),
      );
    });
  }

  void _removeQuickRow(int index) {
    if (_quickRows.length <= 1 || index < 0 || index >= _quickRows.length) return;
    setState(() {
      final removed = _quickRows.removeAt(index);
      removed.dispose();
    });
  }

  void _addQuickAmount(int delta) {
    final current = double.tryParse(_detailedAmountCtrl.text.trim()) ?? 0.0;
    final next = current + delta;
    _detailedAmountCtrl.text = (next - next.roundToDouble()).abs() < 0.001
        ? next.round().toString()
        : next.toStringAsFixed(2);
    _detailedAmountCtrl.selection =
        TextSelection.collapsed(offset: _detailedAmountCtrl.text.length);
    setState(() {});
  }

  Future<void> _submitMultiRows() async {
    final rowsToPost = <Map<String, dynamic>>[];
    final sessionRecords = <_SavedSessionEntry>[];
    final accountOpt = _selectedAccountOption;
    final dateIso = DateFormat('yyyy-MM-dd').format(_entryDate);

    for (var i = 0; i < _quickRows.length; i++) {
      final row = _quickRows[i];
      final amt = row.amount;
      if (amt <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Row #${i + 1}: Please enter an Amount greater than 0.'),
            backgroundColor: AppColors.warning,
          ),
        );
        return;
      }

      final itemText = row.itemCtrl.text.trim();
      final catId = _categoryIdForName(row.category);
      final modeValue = _backendPaymentModeValue(row.paymentMode);
      final desc = itemText.isNotEmpty ? itemText : row.category;

      rowsToPost.add({
        'entry_date': dateIso,
        'entry_type': _entryType,
        'company_tag': _detailedCompanyTag,
        'payment_account': _selectedAccount,
        if (accountOpt?.id != null) 'account_id': accountOpt!.id,
        'payment_mode': modeValue,
        'category': row.category,
        if (catId != null) 'expense_category_id': catId,
        'amount': amt,
        'description': desc,
        'note': desc,
      });

      sessionRecords.add(
        _SavedSessionEntry(
          entryType: _entryType,
          amount: amt,
          itemTitle: desc,
          category: row.category,
          paymentMode: row.paymentMode,
          paymentAccount: _selectedAccount,
          createdAt: DateTime.now(),
        ),
      );
    }

    if (rowsToPost.isEmpty) return;

    setState(() => _isSubmitting = true);

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final syncWorker = ref.read(syncWorkerProvider);
    final idempotencyKey = const Uuid().v4();

    final payload = {
      'rows': rowsToPost,
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final res = await client.post(
      ApiEndpoints.expensesBatch,
      data: payload,
      idempotencyKey: idempotencyKey,
      fromJson: (data) => data,
    );

    if (!mounted) return;

    final statusCode = res.failureOrNull?.statusCode;
    if (!res.isSuccess && (statusCode == 422 || statusCode == 403)) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.failureOrNull?.message ?? 'Validation failed on expense batch.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final queuedOffline = !res.isSuccess;
    if (queuedOffline) {
      await db.queueMutation(
        id: const Uuid().v4(),
        endpoint: ApiEndpoints.expensesBatch,
        method: 'POST',
        payload: payload,
        idempotencyKey: idempotencyKey,
      );
      await syncWorker.refreshPendingCount();
      if (!mounted) return;
    } else {
      ref.read(dashboardRefreshSignalProvider.notifier).state++;
    }

    final lastCat = _quickRows.last.category;
    final lastMode = _quickRows.last.paymentMode;
    for (final r in _quickRows) {
      r.dispose();
    }
    _quickRows
      ..clear()
      ..add(_QuickExpenseRow(category: lastCat, paymentMode: lastMode));

    setState(() {
      _isSubmitting = false;
      for (final entry in sessionRecords.reversed) {
        _sessionEntries.insert(
          0,
          _SavedSessionEntry(
            entryType: entry.entryType,
            amount: entry.amount,
            itemTitle: entry.itemTitle,
            category: entry.category,
            paymentMode: entry.paymentMode,
            paymentAccount: entry.paymentAccount,
            createdAt: entry.createdAt,
            queuedOffline: queuedOffline,
          ),
        );
      }
    });

    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            queuedOffline
                ? '${rowsToPost.length} expense row(s) queued offline for sync.'
                : 'Saved ${rowsToPost.length} expense row(s) from $_selectedAccount!',
          ),
          backgroundColor: queuedOffline ? AppColors.warning : AppColors.success,
          duration: const Duration(seconds: 2),
        ),
      );

    if (!queuedOffline) {
      _fetchExpenseMetadata();
    }
  }

  Future<void> _submitDetailedExpense({bool closeAfter = false}) async {
    final amount = double.tryParse(_detailedAmountCtrl.text.trim()) ?? 0.0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter an amount (₹) greater than 0 first.'),
          backgroundColor: AppColors.warning,
        ),
      );
      _detailedAmountFocus.requestFocus();
      return;
    }

    setState(() => _isSubmitting = true);

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final syncWorker = ref.read(syncWorkerProvider);

    final itemText = _detailedItemCtrl.text.trim();
    final vehStaff = _detailedVehicleStaffCtrl.text.trim();
    final billNo = _detailedBillNoCtrl.text.trim();
    final noteText = _detailedNoteCtrl.text.trim();
    final combinedDesc = [
      if (itemText.isNotEmpty) itemText,
      if (noteText.isNotEmpty) noteText,
    ].join(' — ');
    final accountOpt = _selectedAccountOption;
    final catId = _categoryIdForName(_detailedCategory);
    final modeValue = _backendPaymentModeValue(_detailedPaymentMode);

    final payload = {
      'entry_type': _entryType,
      'entry_date': DateFormat('yyyy-MM-dd').format(_entryDate),
      'company_tag': _detailedCompanyTag,
      'payment_account': _selectedAccount,
      if (accountOpt?.id != null) 'account_id': accountOpt!.id,
      'payment_mode': modeValue,
      'category': _detailedCategory,
      if (catId != null) 'expense_category_id': catId,
      'amount': amount,
      if (vehStaff.isNotEmpty) 'vehicle_or_staff_tag': vehStaff,
      if (billNo.isNotEmpty) 'bill_no': billNo,
      if (combinedDesc.isNotEmpty) 'note': combinedDesc,
      if (combinedDesc.isNotEmpty) 'description': combinedDesc,
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final idempotencyKey = const Uuid().v4();
    final res = await client.post(
      ApiEndpoints.expenses,
      data: payload,
      idempotencyKey: idempotencyKey,
      fromJson: (data) => data,
    );

    if (!mounted) return;

    final statusCode = res.failureOrNull?.statusCode;
    if (!res.isSuccess && (statusCode == 422 || statusCode == 403)) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.failureOrNull?.message ?? 'Validation failed on expense entry.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final queuedOffline = !res.isSuccess;
    if (queuedOffline) {
      await db.queueMutation(
        id: const Uuid().v4(),
        endpoint: ApiEndpoints.expenses,
        method: 'POST',
        payload: payload,
        idempotencyKey: idempotencyKey,
      );
      await syncWorker.refreshPendingCount();
      if (!mounted) return;
    } else {
      ref.read(dashboardRefreshSignalProvider.notifier).state++;
    }

    final displayTitle = itemText.isNotEmpty
        ? itemText
        : (noteText.isNotEmpty ? noteText : _detailedCategory);

    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            queuedOffline
                ? 'Queued ₹${amount.toStringAsFixed(0)} ($displayTitle) offline.'
                : 'Saved ₹${amount.toStringAsFixed(0)} ($displayTitle · $_detailedPaymentMode)',
          ),
          backgroundColor: queuedOffline ? AppColors.warning : AppColors.success,
          duration: const Duration(seconds: 2),
        ),
      );

    _detailedAmountCtrl.clear();
    _detailedItemCtrl.clear();
    _detailedBillNoCtrl.clear();
    _detailedNoteCtrl.clear();

    setState(() {
      _isSubmitting = false;
      _sessionEntries.insert(
        0,
        _SavedSessionEntry(
          entryType: _entryType,
          amount: amount,
          itemTitle: displayTitle,
          category: _detailedCategory,
          paymentMode: _detailedPaymentMode,
          paymentAccount: _selectedAccount,
          createdAt: DateTime.now(),
          queuedOffline: queuedOffline,
        ),
      );
    });

    if (!queuedOffline) {
      _fetchExpenseMetadata();
    }

    if (closeAfter && !widget.embedded && mounted) {
      Navigator.of(context).pop();
    } else if (mounted) {
      _detailedAmountFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textCol = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final mutedCol = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderCol = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final skin = RippleSkin.of(context);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final isWide = viewportWidth >= 640;

    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(
                _mode == _ExpenseEntryMode.quickRows
                    ? 'Quick Multi-Row Expense'
                    : 'Full Detailed Expense',
              ),
              actions: [
                IconButton(
                  tooltip: 'Refresh Accounts & Categories',
                  onPressed: _isLoadingMeta ? null : _fetchExpenseMetadata,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_ExpenseEntryMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<_ExpenseEntryMode>(
                    value: _ExpenseEntryMode.quickRows,
                    icon: Icon(Icons.playlist_add_rounded, size: 16),
                    label: Text(
                      'Multi-Row Quick',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment<_ExpenseEntryMode>(
                    value: _ExpenseEntryMode.fullDetailed,
                    icon: Icon(Icons.article_outlined, size: 16),
                    label: Text(
                      'Full Detailed',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (sel) => setState(() => _mode = sel.first),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
              children: [
                _buildTopAccountHeaderCard(
                  textCol: textCol,
                  mutedCol: mutedCol,
                  borderCol: borderCol,
                  skin: skin,
                  isDark: isDark,
                  isWide: isWide,
                ),
                const SizedBox(height: 10),
                if (_mode == _ExpenseEntryMode.quickRows)
                  _buildMultiRowQuickSection(
                    textCol: textCol,
                    mutedCol: mutedCol,
                    borderCol: borderCol,
                    skin: skin,
                    isDark: isDark,
                    isWide: isWide,
                  )
                else
                  _buildFullDetailedSection(
                    textCol: textCol,
                    mutedCol: mutedCol,
                    borderCol: borderCol,
                    skin: skin,
                    isDark: isDark,
                    isWide: isWide,
                  ),
                if (_sessionEntries.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildSessionHistoryCard(
                    textCol: textCol,
                    mutedCol: mutedCol,
                    borderCol: borderCol,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _mode == _ExpenseEntryMode.quickRows
          ? _buildQuickRowsBottomBar(textCol, mutedCol, borderCol, skin, isDark)
          : _buildDetailedBottomBar(textCol, mutedCol, borderCol, skin, isDark),
    );
  }

  Widget _buildTopAccountHeaderCard({
    required Color textCol,
    required Color mutedCol,
    required Color borderCol,
    required RippleSkin skin,
    required bool isDark,
    required bool isWide,
  }) {
    final isIn = _entryType == 'IN';
    final isToday = DateUtils.isSameDay(_entryDate, DateTime.now());
    final dateLabel = isToday
        ? 'Today · ${DateFormat('dd MMM').format(_entryDate)}'
        : DateFormat('dd MMM yyyy').format(_entryDate);

    final accountField = DropdownButtonFormField<String>(
      value: _accounts.any((a) => a.name == _selectedAccount)
          ? _selectedAccount
          : _accounts.first.name,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: isIn ? 'Expense / Receipt Account (Credit To)' : 'Expense Account (Paid From)',
        prefixIcon: Icon(Icons.account_balance_wallet_rounded, size: 18, color: skin.primary),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      items: _accounts.map((acc) {
        final balStr = acc.currentBalance != 0
            ? ' · ₹${acc.currentBalance.toStringAsFixed(0)}'
            : '';
        return DropdownMenuItem<String>(
          value: acc.name,
          child: Text(
            '${acc.name}$balStr',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        );
      }).toList(),
      onChanged: _onAccountChanged,
    );

    final controlsRow = Row(
      children: [
        Container(
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderCol),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _entryTypeTogglePill('OUT', Icons.arrow_upward_rounded, AppColors.danger, isDark),
              _entryTypeTogglePill('IN', Icons.arrow_downward_rounded, AppColors.success, isDark),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: InkWell(
            onTap: _pickEntryDate,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: borderCol),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.calendar_today_rounded, size: 12, color: mutedCol),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      dateLabel,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textCol),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        if (_isLoadingMeta)
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          IconButton(
            tooltip: 'Sync Accounts & Categories',
            onPressed: _fetchExpenseMetadata,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            icon: Icon(Icons.sync_rounded, size: 18, color: mutedCol),
          ),
      ],
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: isWide
            ? Row(
                children: [
                  Expanded(flex: 3, child: accountField),
                  const SizedBox(width: 12),
                  Expanded(flex: 3, child: controlsRow),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  accountField,
                  const SizedBox(height: 10),
                  controlsRow,
                ],
              ),
      ),
    );
  }

  Widget _buildMultiRowQuickSection({
    required Color textCol,
    required Color mutedCol,
    required Color borderCol,
    required RippleSkin skin,
    required bool isDark,
    required bool isWide,
  }) {
    final categoryNames = _activeCategoryNames;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.table_rows_rounded, size: 17, color: skin.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Single-Row Expenses (${_quickRows.length})',
                    style: AppTypography.label.copyWith(fontSize: 13.5, color: textCol),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: skin.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Total ₹${_multiRowTotal.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: skin.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (isWide)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: borderCol),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 30,
                      child: Text('#', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: mutedCol)),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text('Item / Expense', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: mutedCol)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: Text('Category', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: mutedCol)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: Text('Mode of Payment', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: mutedCol)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: Text('Amount (₹)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: mutedCol)),
                    ),
                    const SizedBox(width: 36),
                  ],
                ),
              ),
            ...List.generate(_quickRows.length, (index) {
              final row = _quickRows[index];
              final safeCategory = categoryNames.contains(row.category)
                  ? row.category
                  : categoryNames.first;
              final safeMode = _paymentModes.contains(row.paymentMode)
                  ? row.paymentMode
                  : _paymentModes.first;

              final itemField = TextFormField(
                controller: row.itemCtrl,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: isWide ? null : 'Item / Expense',
                  hintText: 'e.g. Diesel, Milk, Tea',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                ),
              );

              final amountField = TextFormField(
                controller: row.amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: isWide ? null : 'Amount',
                  hintText: '0',
                  prefixText: '₹ ',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                ),
              );

              final categoryDropdown = DropdownButtonFormField<String>(
                value: safeCategory,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: isWide ? null : 'Category',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: categoryNames
                    .map(
                      (c) => DropdownMenuItem<String>(
                        value: c,
                        child: Text(
                          c,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => row.category = val);
                },
              );

              final modeDropdown = DropdownButtonFormField<String>(
                value: safeMode,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: isWide ? null : 'Mode',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: _paymentModes
                    .map(
                      (m) => DropdownMenuItem<String>(
                        value: m,
                        child: Text(
                          m,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => row.paymentMode = val);
                },
              );

              final removeBtn = _quickRows.length > 1
                  ? IconButton(
                      tooltip: 'Remove Row #${index + 1}',
                      onPressed: () => _removeQuickRow(index),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.danger),
                    )
                  : const SizedBox(width: 32);

              return Container(
                key: ValueKey('quick_expense_row_$index'),
                margin: const EdgeInsets.only(bottom: 8),
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: isWide ? 6 : 9),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : const Color(0xFFFCFDFD),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderCol),
                ),
                child: isWide
                    ? Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            margin: const EdgeInsets.only(right: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: skin.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: skin.primary,
                              ),
                            ),
                          ),
                          Expanded(flex: 3, child: itemField),
                          const SizedBox(width: 8),
                          Expanded(flex: 2, child: categoryDropdown),
                          const SizedBox(width: 8),
                          Expanded(flex: 2, child: modeDropdown),
                          const SizedBox(width: 8),
                          Expanded(flex: 2, child: amountField),
                          const SizedBox(width: 4),
                          removeBtn,
                        ],
                      )
                    : Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: skin.primary.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '#${index + 1}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: skin.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(flex: 3, child: itemField),
                              const SizedBox(width: 6),
                              Expanded(flex: 2, child: amountField),
                              if (_quickRows.length > 1) ...[
                                const SizedBox(width: 2),
                                removeBtn,
                              ],
                            ],
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(child: categoryDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: modeDropdown),
                            ],
                          ),
                        ],
                      ),
              );
            }),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: _addQuickRow,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 42),
                side: BorderSide(color: skin.primary),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text(
                'Add Row',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFullDetailedSection({
    required Color textCol,
    required Color mutedCol,
    required Color borderCol,
    required RippleSkin skin,
    required bool isDark,
    required bool isWide,
  }) {
    final isIn = _entryType == 'IN';
    final categoryNames = _activeCategoryNames;
    final safeCategory = categoryNames.contains(_detailedCategory)
        ? _detailedCategory
        : categoryNames.first;
    final safeMode = _paymentModes.contains(_detailedPaymentMode)
        ? _detailedPaymentMode
        : _paymentModes.first;
    final safeCompany = _companyTags.contains(_detailedCompanyTag)
        ? _detailedCompanyTag
        : _companyTags.first;

    final categoryDropdown = DropdownButtonFormField<String>(
      value: safeCategory,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: isIn ? 'Receipt Category' : 'Expense Category',
        prefixIcon: const Icon(Icons.category_outlined, size: 18),
        isDense: true,
      ),
      items: categoryNames
          .map(
            (c) => DropdownMenuItem<String>(
              value: c,
              child: Text(c, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            ),
          )
          .toList(),
      onChanged: (val) {
        if (val != null) setState(() => _detailedCategory = val);
      },
    );

    final paymentModeDropdown = DropdownButtonFormField<String>(
      value: safeMode,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Mode of Payment',
        prefixIcon: Icon(Icons.payments_outlined, size: 18),
        isDense: true,
      ),
      items: _paymentModes
          .map(
            (m) => DropdownMenuItem<String>(
              value: m,
              child: Text(m, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            ),
          )
          .toList(),
      onChanged: (val) {
        if (val != null) setState(() => _detailedPaymentMode = val);
      },
    );

    final companyTagDropdown = DropdownButtonFormField<String>(
      value: safeCompany,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Company / Unit Tag',
        prefixIcon: Icon(Icons.business_rounded, size: 18),
        isDense: true,
      ),
      items: _companyTags
          .map(
            (c) => DropdownMenuItem<String>(
              value: c,
              child: Text(c, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            ),
          )
          .toList(),
      onChanged: (val) {
        if (val != null) setState(() => _detailedCompanyTag = val);
      },
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Detailed Expense Voucher',
              style: AppTypography.section.copyWith(fontSize: 15, color: textCol),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _detailedAmountCtrl,
              focusNode: _detailedAmountFocus,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: AppTypography.title.copyWith(
                fontSize: 28,
                color: isIn ? AppColors.success : textCol,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: isIn ? 'Receipt Amount (₹)' : 'Expense Amount (₹)',
                prefixIcon: const Icon(Icons.currency_rupee_rounded, size: 24),
                hintText: '0',
                suffixIcon: _detailedAmountCtrl.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear amount',
                        icon: const Icon(Icons.clear_rounded, size: 20),
                        onPressed: () {
                          _detailedAmountCtrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _quickAmounts.map((amt) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '+₹$amt',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: isIn ? AppColors.success : skin.primary,
                        ),
                      ),
                      onPressed: () => _addQuickAmount(amt),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _detailedItemCtrl,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Item / Expense Name',
                hintText: 'e.g. Delivery Van Diesel, Packaging Tape',
                prefixIcon: Icon(Icons.shopping_bag_outlined, size: 18),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            if (isWide)
              Row(
                children: [
                  Expanded(child: categoryDropdown),
                  const SizedBox(width: 10),
                  Expanded(child: paymentModeDropdown),
                ],
              )
            else ...[
              categoryDropdown,
              const SizedBox(height: 10),
              paymentModeDropdown,
            ],
            const SizedBox(height: 10),
            if (isWide)
              Row(
                children: [
                  Expanded(child: companyTagDropdown),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _detailedBillNoCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Bill / Voucher No',
                        hintText: 'e.g. INV-1024',
                        prefixIcon: Icon(Icons.receipt_long_outlined, size: 18),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              )
            else ...[
              companyTagDropdown,
              const SizedBox(height: 10),
              TextFormField(
                controller: _detailedBillNoCtrl,
                decoration: const InputDecoration(
                  labelText: 'Bill / Voucher No',
                  hintText: 'e.g. INV-1024',
                  prefixIcon: Icon(Icons.receipt_long_outlined, size: 18),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextFormField(
              controller: _detailedVehicleStaffCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Vehicle / Staff (Optional)',
                hintText: 'Enter vehicle no or staff name',
                prefixIcon: Icon(Icons.badge_outlined, size: 18),
                isDense: true,
              ),
            ),
            if (_vehicleStaffSuggestions.isNotEmpty) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _vehicleStaffSuggestions.map((tag) {
                    final selected =
                        _detailedVehicleStaffCtrl.text.trim().toLowerCase() == tag.toLowerCase();
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        selected: selected,
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          tag,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        onSelected: (_) {
                          setState(() {
                            _detailedVehicleStaffCtrl.text = selected ? '' : tag;
                          });
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextFormField(
              controller: _detailedNoteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Full Remarks / Description',
                hintText: 'Add vendor details, quantity, or justification...',
                prefixIcon: Icon(Icons.notes_rounded, size: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSessionHistoryCard({
    required Color textCol,
    required Color mutedCol,
    required Color borderCol,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'Saved This Session (${_sessionEntries.length})',
                    style: AppTypography.label.copyWith(color: textCol),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  DateFormat('dd MMM').format(_entryDate),
                  style: AppTypography.caption.copyWith(color: mutedCol),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ..._sessionEntries.take(8).map((entry) {
              final entryIsIn = entry.entryType == 'IN';
              final col = entryIsIn ? AppColors.success : AppColors.danger;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderCol),
                ),
                child: Row(
                  children: [
                    Icon(
                      entryIsIn ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                      size: 16,
                      color: col,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.itemTitle,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: textCol),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${entry.category} · ${entry.paymentMode} · ${entry.paymentAccount}',
                            style: AppTypography.caption.copyWith(color: mutedCol, fontSize: 10.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${entryIsIn ? '+' : '-'}₹${entry.amount.toStringAsFixed(0)}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: col),
                        ),
                        Text(
                          entry.queuedOffline ? 'Offline' : 'Saved',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: entry.queuedOffline ? AppColors.warning : AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickRowsBottomBar(
    Color textCol,
    Color mutedCol,
    Color borderCol,
    RippleSkin skin,
    bool isDark,
  ) {
    final isIn = _entryType == 'IN';
    final accentColor = isIn ? AppColors.success : skin.action;
    final accentInk = isIn ? Colors.white : skin.actionInk;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : AppColors.lightCard,
        border: Border(top: BorderSide(color: borderCol, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_quickRows.length} ${_quickRows.length == 1 ? 'Row' : 'Rows'} · $_selectedAccount',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mutedCol),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Total ₹${_multiRowTotal.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: isIn ? AppColors.success : textCol,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _submitMultiRows,
              style: ElevatedButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: accentInk,
                minimumSize: const Size(148, 46),
              ),
              icon: _isSubmitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accentInk),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: Text(
                _isSubmitting ? 'Saving...' : 'Save All (${_quickRows.length})',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailedBottomBar(
    Color textCol,
    Color mutedCol,
    Color borderCol,
    RippleSkin skin,
    bool isDark,
  ) {
    final currentAmt = double.tryParse(_detailedAmountCtrl.text.trim()) ?? 0.0;
    final isIn = _entryType == 'IN';
    final accentColor = isIn ? AppColors.success : skin.action;
    final accentInk = isIn ? Colors.white : skin.actionInk;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : AppColors.lightCard,
        border: Border(top: BorderSide(color: borderCol, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$_selectedAccount · $_detailedPaymentMode',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mutedCol),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    currentAmt > 0
                        ? '₹${currentAmt.toStringAsFixed(0)} ready'
                        : 'Session: ${_sessionEntries.length} saved',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: isIn ? AppColors.success : textCol,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (!widget.embedded) ...[
              OutlinedButton(
                onPressed: _isSubmitting
                    ? null
                    : () {
                        if (currentAmt > 0) {
                          _submitDetailedExpense(closeAfter: true);
                        } else {
                          Navigator.of(context).pop();
                        }
                      },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(64, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(currentAmt > 0 ? 'Save & Exit' : 'Done'),
              ),
              const SizedBox(width: 8),
            ],
            ElevatedButton.icon(
              onPressed: _isSubmitting ? null : () => _submitDetailedExpense(closeAfter: false),
              style: ElevatedButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: accentInk,
                minimumSize: const Size(138, 46),
              ),
              icon: _isSubmitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accentInk),
                    )
                  : const Icon(Icons.bolt_rounded, size: 18),
              label: Text(_isSubmitting ? 'Saving...' : 'Save & Next'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _entryTypeTogglePill(String type, IconData icon, Color color, bool isDark) {
    final selected = _entryType == type;
    return InkWell(
      onTap: () => _onEntryTypeChanged(type),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: selected ? Colors.white : color),
            const SizedBox(width: 4),
            Text(
              type,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: selected
                    ? Colors.white
                    : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
