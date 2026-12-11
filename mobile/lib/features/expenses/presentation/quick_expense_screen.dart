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

  /// Backward-compatible override: `false` opens Full Detailed mode; `null`/`true` opens Quick Multi-Row (default).
  final bool? initialBatchMode;

  const QuickExpenseScreen({
    super.key,
    this.embedded = false,
    this.initialBatchMode,
  });

  @override
  ConsumerState<QuickExpenseScreen> createState() => _QuickExpenseScreenState();
}

class _QuickExpenseRow {
  final TextEditingController itemCtrl;
  String category;
  String paymentMode;
  final TextEditingController amountCtrl;

  _QuickExpenseRow({
    String item = '',
    required this.category,
    this.paymentMode = 'Cash',
    String amount = '',
  })  : itemCtrl = TextEditingController(text: item),
        amountCtrl = TextEditingController(text: amount);

  double get amount => double.tryParse(amountCtrl.text.trim()) ?? 0.0;

  void dispose() {
    itemCtrl.dispose();
    amountCtrl.dispose();
  }
}

class _AccountSummaryItem {
  final int? id;
  final String name;
  final double opening;
  final double current;

  const _AccountSummaryItem({
    this.id,
    required this.name,
    this.opening = 0.0,
    this.current = 0.0,
  });
}

class _SessionExpenseEntry {
  final String entryType;
  final double amount;
  final String item;
  final String category;
  final String paymentAccount;
  final String paymentMode;
  final String companyTag;
  final String? vehicleOrStaff;
  final String? note;
  final DateTime createdAt;
  final bool queuedOffline;

  const _SessionExpenseEntry({
    required this.entryType,
    required this.amount,
    required this.item,
    required this.category,
    required this.paymentAccount,
    required this.paymentMode,
    required this.companyTag,
    this.vehicleOrStaff,
    this.note,
    required this.createdAt,
    this.queuedOffline = false,
  });
}

class _QuickExpenseScreenState extends ConsumerState<QuickExpenseScreen> {
  static const List<String> _fallbackAccounts = [
    'CASH',
    'Bank / UPI',
  ];

  static const List<String> _paymentModes = [
    'Cash',
    'UPI / GPay',
    'Card',
    'Bank Transfer',
    'Cheque',
  ];

  static const List<String> _defaultExpenseCategories = [
    'Fuel / Diesel',
    'Food & Tea',
    'Milk / Supplies',
    'Staff / Bata',
    'Vehicle Maint.',
    'Toll / Parking',
    'EB / Rent',
    'Misc Expense',
  ];

  static const List<String> _inflowCategories = [
    'Cash Inflow',
    'Counter Deposit',
    'Owner Capital',
    'Other Receipt',
  ];

  static const List<String> _defaultCompanyTags = [
    'MAIN',
    'COMMON',
    'FAMILY',
  ];

  static const List<int> _quickAmounts = [50, 100, 200, 500, 1000];

  // False = Quick Multi-Row (Default), True = Full Detailed Expense
  late bool _isDetailedMode;
  bool _isSubmitting = false;
  bool _isLoadingMeta = false;

  // Shared Top Context Controls
  DateTime _entryDate = DateTime.now();
  String _entryType = 'OUT';
  String _companyTag = 'MAIN';
  String _selectedAccount = 'CASH';
  List<_AccountSummaryItem> _accounts = const [
    _AccountSummaryItem(name: 'CASH'),
    _AccountSummaryItem(name: 'Bank / UPI'),
  ];
  List<String> _companyTags = List<String>.from(_defaultCompanyTags);
  List<String> _expenseCategories = List<String>.from(_defaultExpenseCategories);
  List<String> _vehicleStaffSuggestions = [];

  // Mode 1 (Default): Multiple Single-Row Add Expense
  final List<_QuickExpenseRow> _quickRows = [];

  // Mode 2: Full Detailed Expense
  final _detailedAmountCtrl = TextEditingController();
  final _detailedAmountFocus = FocusNode();
  final _detailedItemCtrl = TextEditingController();
  final _detailedVehicleStaffCtrl = TextEditingController();
  final _detailedBillNoCtrl = TextEditingController();
  final _detailedNoteCtrl = TextEditingController();
  String _detailedCategory = 'Fuel / Diesel';
  String _detailedPaymentMode = 'Cash';

  // Session Log (Shared across both modes)
  final List<_SessionExpenseEntry> _sessionEntries = [];

  @override
  void initState() {
    super.initState();
    _isDetailedMode = widget.initialBatchMode == false;
    _initCompanyContextDefaults();
    _quickRows.add(
      _QuickExpenseRow(
        category: _activeCategories.first,
        paymentMode: _paymentModes.first,
      ),
    );
    _fetchExpenseMetadata();
  }

  void _initCompanyContextDefaults() {
    final auth = ref.read(authNotifierProvider);
    final activeCompany = auth.activeCompany;
    final activeBranch = auth.activeBranch;
    final companyTagSet = <String>{};

    final branchCode = (activeBranch?.code ?? '').trim().toUpperCase();
    final companyCode = (activeCompany?.code ?? '').trim().toUpperCase();
    final companyName = (activeCompany?.name ?? '').trim();

    if (branchCode.isNotEmpty) {
      companyTagSet.add(branchCode);
    }
    if (companyCode.isNotEmpty) {
      companyTagSet.add(companyCode);
    } else if (companyName.isNotEmpty) {
      companyTagSet.add(companyName.toUpperCase());
    }

    for (final c in auth.companies) {
      final code = (c.code ?? '').trim().toUpperCase();
      if (code.isNotEmpty) {
        companyTagSet.add(code);
      } else if (c.name.trim().isNotEmpty) {
        companyTagSet.add(c.name.trim().toUpperCase());
      }
    }

    companyTagSet.add('COMMON');
    _companyTags = companyTagSet.isNotEmpty
        ? companyTagSet.toList()
        : List<String>.from(_defaultCompanyTags);
    _companyTag = _companyTags.first;
  }

  @override
  void dispose() {
    for (final r in _quickRows) {
      r.dispose();
    }
    _detailedAmountCtrl.dispose();
    _detailedAmountFocus.dispose();
    _detailedItemCtrl.dispose();
    _detailedVehicleStaffCtrl.dispose();
    _detailedBillNoCtrl.dispose();
    _detailedNoteCtrl.dispose();
    super.dispose();
  }

  List<String> get _activeCategories =>
      _entryType == 'IN' ? _inflowCategories : _expenseCategories;

  List<String> get _accountNames {
    final names = _accounts
        .map((a) => a.name.trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList();
    if (names.isEmpty) {
      return List<String>.from(_fallbackAccounts);
    }
    if (!names.contains(_selectedAccount)) {
      names.insert(0, _selectedAccount);
    }
    return names;
  }

  _AccountSummaryItem? get _selectedAccountObj {
    for (final acc in _accounts) {
      if (acc.name == _selectedAccount) return acc;
    }
    return null;
  }

  Future<void> _fetchExpenseMetadata() async {
    setState(() => _isLoadingMeta = true);
    final client = ref.read(apiClientProvider);

    try {
      final results = await Future.wait([
        client
            .get<Map<String, dynamic>>(
              ApiEndpoints.expensesAccountsSummary,
              fromJson: (d) => d is Map
                  ? Map<String, dynamic>.from(d)
                  : <String, dynamic>{},
            )
            .timeout(const Duration(seconds: 6)),
        client
            .get<Map<String, dynamic>>(
              ApiEndpoints.expenseCategories,
              fromJson: (d) => d is Map
                  ? Map<String, dynamic>.from(d)
                  : <String, dynamic>{},
            )
            .timeout(const Duration(seconds: 6)),
      ]);

      if (!mounted) return;

      final summaryRes = results[0];
      final catRes = results[1];

      final nextAccounts = <_AccountSummaryItem>[];
      final nextStaff = <String>{..._vehicleStaffSuggestions};
      final nextCompanyTags = <String>{..._companyTags};

      if (summaryRes.isSuccess) {
        final raw = summaryRes.dataOrNull ?? const <String, dynamic>{};
        final payload = raw['data'] is Map
            ? Map<String, dynamic>.from(raw['data'] as Map)
            : raw;

        final rawAccounts = payload['accounts'];
        if (rawAccounts is List) {
          for (final item in rawAccounts.whereType<Map>()) {
            final name = (item['name'] ?? item['account'] ?? '').toString().trim();
            if (name.isEmpty) continue;
            nextAccounts.add(
              _AccountSummaryItem(
                id: int.tryParse((item['id'] ?? '').toString()),
                name: name,
                opening: double.tryParse((item['opening'] ?? 0).toString()) ?? 0.0,
                current: double.tryParse((item['current'] ?? item['balance'] ?? 0).toString()) ?? 0.0,
              ),
            );
          }
        }

        final rawStaff = payload['vehicle_staff_tags'] ?? payload['staff_vehicle_tags'];
        if (rawStaff is List) {
          for (final s in rawStaff) {
            final t = s.toString().trim();
            if (t.isNotEmpty) nextStaff.add(t);
          }
        }

        final rawTags = payload['company_tags'];
        if (rawTags is List) {
          for (final tag in rawTags) {
            final t = tag.toString().trim();
            if (t.isNotEmpty) nextCompanyTags.add(t);
          }
        }
      }

      final nextCats = <String>{};
      if (catRes.isSuccess) {
        final raw = catRes.dataOrNull ?? const <String, dynamic>{};
        final listData = raw['data'];
        if (listData is List) {
          for (final item in listData) {
            final name = item is Map
                ? (item['name'] ?? '').toString().trim()
                : item.toString().trim();
            if (name.isNotEmpty) nextCats.add(name);
          }
        }
      }
      nextCats.addAll(_defaultExpenseCategories);

      setState(() {
        if (nextAccounts.isNotEmpty) {
          _accounts = nextAccounts;
          if (!nextAccounts.any((a) => a.name == _selectedAccount)) {
            _selectedAccount = nextAccounts.first.name;
          }
        }
        _expenseCategories = nextCats.toList();
        if (!_activeCategories.contains(_detailedCategory)) {
          _detailedCategory = _activeCategories.first;
        }
        for (final r in _quickRows) {
          if (!_activeCategories.contains(r.category)) {
            r.category = _activeCategories.first;
          }
        }
        _vehicleStaffSuggestions = nextStaff.toList();
        _companyTags = nextCompanyTags.toList();
        _isLoadingMeta = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingMeta = false);
      }
    }
  }

  double get _quickRowsTotal =>
      _quickRows.fold<double>(0.0, (sum, r) => sum + r.amount);

  int get _filledQuickRowCount =>
      _quickRows.where((r) => r.amount > 0).length;

  double get _sessionTotalOut => _sessionEntries
      .where((e) => e.entryType == 'OUT')
      .fold<double>(0.0, (sum, e) => sum + e.amount);

  double get _sessionTotalIn => _sessionEntries
      .where((e) => e.entryType == 'IN')
      .fold<double>(0.0, (sum, e) => sum + e.amount);

  void _setEntryType(String nextType) {
    if (_entryType == nextType) return;
    setState(() {
      _entryType = nextType;
      final cats = _activeCategories;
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

  void _addQuickRow() {
    final prev = _quickRows.isNotEmpty ? _quickRows.last : null;
    setState(() {
      _quickRows.add(
        _QuickExpenseRow(
          category: prev?.category ?? _activeCategories.first,
          paymentMode: prev?.paymentMode ?? _paymentModes.first,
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

  Future<void> _pickDate() async {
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

  void _addQuickAmountChip(int delta) {
    final current = double.tryParse(_detailedAmountCtrl.text.trim()) ?? 0.0;
    final next = current + delta;
    _detailedAmountCtrl.text = (next - next.roundToDouble()).abs() < 0.001
        ? next.round().toString()
        : next.toStringAsFixed(2);
    _detailedAmountCtrl.selection =
        TextSelection.collapsed(offset: _detailedAmountCtrl.text.length);
    setState(() {});
  }

  Future<void> _submitQuickMultiRows() async {
    final rowsToPost = <Map<String, dynamic>>[];
    final sessionRecords = <_SessionExpenseEntry>[];
    final dateIso = DateFormat('yyyy-MM-dd').format(_entryDate);
    final accObj = _selectedAccountObj;

    for (var i = 0; i < _quickRows.length; i++) {
      final row = _quickRows[i];
      final itemText = row.itemCtrl.text.trim();
      final amt = row.amount;

      if (amt <= 0 && itemText.isEmpty && _quickRows.length > 1) {
        continue;
      }
      if (amt <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Row #${i + 1}: Please enter an Amount greater than 0.'),
            backgroundColor: AppColors.warning,
          ),
        );
        return;
      }

      final descText = itemText.isNotEmpty ? itemText : row.category;
      rowsToPost.add({
        'entry_date': dateIso,
        'entry_type': _entryType,
        'company_tag': _companyTag,
        'payment_account': _selectedAccount,
        if (accObj?.id != null) 'account_id': accObj!.id,
        'payment_mode': row.paymentMode,
        'category': row.category,
        'description': descText,
        'note': descText,
        'amount': amt,
      });
      sessionRecords.add(
        _SessionExpenseEntry(
          entryType: _entryType,
          amount: amt,
          item: descText,
          category: row.category,
          paymentAccount: _selectedAccount,
          paymentMode: row.paymentMode,
          companyTag: _companyTag,
          createdAt: DateTime.now(),
        ),
      );
    }

    if (rowsToPost.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter at least one expense row with an Amount.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final syncWorker = ref.read(syncWorkerProvider);
    final idempotencyKey = const Uuid().v4();

    final payload = {
      'rows': rowsToPost,
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final result = await client.post(
      ApiEndpoints.expensesBatch,
      data: payload,
      idempotencyKey: idempotencyKey,
      fromJson: (d) => d,
    );

    if (!mounted) return;

    final statusCode = result.failureOrNull?.statusCode;
    if (!result.isSuccess && (statusCode == 422 || statusCode == 403)) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.failureOrNull?.message ?? 'Validation failed on expense rows.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final queuedOffline = !result.isSuccess;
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

    final savedList = sessionRecords
        .map(
          (e) => _SessionExpenseEntry(
            entryType: e.entryType,
            amount: e.amount,
            item: e.item,
            category: e.category,
            paymentAccount: e.paymentAccount,
            paymentMode: e.paymentMode,
            companyTag: e.companyTag,
            createdAt: e.createdAt,
            queuedOffline: queuedOffline,
          ),
        )
        .toList();

    for (final r in _quickRows) {
      r.dispose();
    }
    _quickRows
      ..clear()
      ..add(
        _QuickExpenseRow(
          category: _activeCategories.first,
          paymentMode: _paymentModes.first,
        ),
      );

    setState(() {
      for (final item in savedList.reversed) {
        _sessionEntries.insert(0, item);
      }
      _isSubmitting = false;
    });

    final totalSaved = rowsToPost.fold<double>(
      0.0,
      (sum, r) => sum + ((r['amount'] as num?)?.toDouble() ?? 0.0),
    );

    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            queuedOffline
                ? 'Queued ${rowsToPost.length} expense row(s) (₹${totalSaved.toStringAsFixed(0)}) offline'
                : 'Saved ${rowsToPost.length} expense row(s) (₹${totalSaved.toStringAsFixed(0)} · $_selectedAccount)',
          ),
          backgroundColor: queuedOffline ? AppColors.warning : AppColors.success,
        ),
      );

    if (!queuedOffline) {
      _fetchExpenseMetadata();
    }
  }

  Future<void> _submitDetailedExpense({bool closeAfter = false}) async {
    final amt = double.tryParse(_detailedAmountCtrl.text.trim()) ?? 0.0;
    if (amt <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter an Amount (₹) or tap a quick amount chip first.'),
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
    final note = _detailedNoteCtrl.text.trim();
    final dateIso = DateFormat('yyyy-MM-dd').format(_entryDate);
    final accObj = _selectedAccountObj;

    final combinedNote = [
      if (itemText.isNotEmpty) itemText,
      if (note.isNotEmpty) note,
    ].join(' — ');

    final payload = {
      'entry_type': _entryType,
      'entry_date': dateIso,
      'company_tag': _companyTag,
      'payment_account': _selectedAccount,
      if (accObj?.id != null) 'account_id': accObj!.id,
      'payment_mode': _detailedPaymentMode,
      'category': _detailedCategory,
      'amount': amt,
      if (vehStaff.isNotEmpty) 'vehicle_or_staff_tag': vehStaff,
      if (billNo.isNotEmpty) 'bill_no': billNo,
      if (combinedNote.isNotEmpty) 'note': combinedNote,
      if (combinedNote.isNotEmpty) 'description': combinedNote,
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final idempotencyKey = const Uuid().v4();
    final result = await client.post(
      ApiEndpoints.expenses,
      data: payload,
      idempotencyKey: idempotencyKey,
      fromJson: (d) => d,
    );

    if (!mounted) return;

    final statusCode = result.failureOrNull?.statusCode;
    if (!result.isSuccess && (statusCode == 422 || statusCode == 403)) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.failureOrNull?.message ?? 'Validation failed on expense entry.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final queuedOffline = !result.isSuccess;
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

    final savedEntry = _SessionExpenseEntry(
      entryType: _entryType,
      amount: amt,
      item: itemText.isNotEmpty ? itemText : _detailedCategory,
      category: _detailedCategory,
      paymentAccount: _selectedAccount,
      paymentMode: _detailedPaymentMode,
      companyTag: _companyTag,
      vehicleOrStaff: vehStaff.isEmpty ? null : vehStaff,
      note: note.isEmpty ? null : note,
      createdAt: DateTime.now(),
      queuedOffline: queuedOffline,
    );

    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            queuedOffline
                ? 'Queued ₹${amt.toStringAsFixed(0)} ($_detailedCategory) offline'
                : 'Saved ₹${amt.toStringAsFixed(0)} ($_detailedCategory · $_detailedPaymentMode · $_selectedAccount)',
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
      _sessionEntries.insert(0, savedEntry);
      _isSubmitting = false;
    });

    if (!queuedOffline) {
      _fetchExpenseMetadata();
    }

    if (closeAfter && !widget.embedded && mounted) {
      Navigator.of(context).pop();
      return;
    }

    if (mounted) {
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

    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(_isDetailedMode ? 'Detailed Expense' : 'Quick Expenses'),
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
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<bool>(
                    value: false,
                    icon: Icon(Icons.view_list_rounded, size: 17),
                    label: Text(
                      'Quick Multi-Row',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  ButtonSegment<bool>(
                    value: true,
                    icon: Icon(Icons.description_outlined, size: 17),
                    label: Text(
                      'Full Detailed',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
                selected: {_isDetailedMode},
                onSelectionChanged: (sel) {
                  setState(() => _isDetailedMode = sel.first);
                },
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                _buildTopAccountHeaderCard(textCol, mutedCol, borderCol, skin, isDark),
                const SizedBox(height: 10),
                if (_isDetailedMode)
                  _buildDetailedModeForm(textCol, mutedCol, borderCol, skin, isDark)
                else
                  _buildQuickMultiRowList(textCol, mutedCol, borderCol, skin, isDark),
                if (_sessionEntries.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _buildSessionHistoryCard(textCol, mutedCol, borderCol),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _isDetailedMode
          ? _buildDetailedBottomBar(textCol, mutedCol, borderCol, skin, isDark)
          : _buildQuickBottomBar(textCol, mutedCol, borderCol, skin, isDark),
    );
  }

  Widget _buildTopAccountHeaderCard(
    Color textCol,
    Color mutedCol,
    Color borderCol,
    RippleSkin skin,
    bool isDark,
  ) {
    final isToday = DateUtils.isSameDay(_entryDate, DateTime.now());
    final dateLabel = isToday
        ? 'Today · ${DateFormat('dd MMM').format(_entryDate)}'
        : DateFormat('dd MMM yyyy').format(_entryDate);
    final accObj = _selectedAccountObj;
    final accNames = _accountNames;

    return Material(
      color: skin.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: skin.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: accNames.contains(_selectedAccount)
                        ? _selectedAccount
                        : accNames.first,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Expense Account',
                      prefixIcon: Icon(Icons.account_balance_wallet_rounded, size: 19),
                      isDense: true,
                    ),
                    items: accNames
                        .map(
                          (name) => DropdownMenuItem<String>(
                            value: name,
                            child: Text(
                              name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedAccount = val);
                    },
                  ),
                ),
                if (accObj != null && accObj.current != 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: skin.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Bal', style: TextStyle(fontSize: 9.5, color: mutedCol, fontWeight: FontWeight.w700)),
                        Text(
                          '₹${accObj.current.toStringAsFixed(0)}',
                          style: TextStyle(fontSize: 12, color: skin.primary, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_isLoadingMeta) ...[
                  const SizedBox(width: 8),
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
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
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: borderCol),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.calendar_today_rounded, size: 12, color: mutedCol),
                        const SizedBox(width: 5),
                        Text(
                          dateLabel,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textCol),
                        ),
                      ],
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Select Branch / Tag',
                  initialValue: _companyTag,
                  onSelected: (val) => setState(() => _companyTag = val),
                  itemBuilder: (_) => _companyTags
                      .map((c) => PopupMenuItem<String>(value: c, child: Text(c)))
                      .toList(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: skin.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.business_rounded, size: 12, color: skin.primary),
                        const SizedBox(width: 4),
                        Text(
                          _companyTag,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: skin.primary),
                        ),
                        Icon(Icons.arrow_drop_down_rounded, size: 15, color: skin.primary),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickMultiRowList(
    Color textCol,
    Color mutedCol,
    Color borderCol,
    RippleSkin skin,
    bool isDark,
  ) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 680;
    final categories = _activeCategories;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isWide) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                SizedBox(
                  width: 110,
                  child: Text('Amount (₹)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: mutedCol)),
                ),
                const SizedBox(width: 36),
              ],
            ),
          ),
        ],
        ...List.generate(_quickRows.length, (index) {
          final row = _quickRows[index];
          final safeCategory = categories.contains(row.category) ? row.category : categories.first;
          final safeMode = _paymentModes.contains(row.paymentMode) ? row.paymentMode : _paymentModes.first;

          return Padding(
            key: ValueKey('quick_expense_row_$index'),
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: skin.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: borderCol),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: isWide ? 8 : 10),
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 30,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: skin.primary),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              controller: row.itemCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Item or description',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<String>(
                              value: safeCategory,
                              isExpanded: true,
                              decoration: const InputDecoration(isDense: true),
                              items: categories
                                  .map(
                                    (c) => DropdownMenuItem<String>(
                                      value: c,
                                      child: Text(c, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => row.category = v);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<String>(
                              value: safeMode,
                              isExpanded: true,
                              decoration: const InputDecoration(isDense: true),
                              items: _paymentModes
                                  .map(
                                    (m) => DropdownMenuItem<String>(
                                      value: m,
                                      child: Text(m, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => row.paymentMode = v);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 110,
                            child: TextFormField(
                              controller: row.amountCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                hintText: '0',
                                prefixText: '₹ ',
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 36,
                            child: _quickRows.length > 1
                                ? IconButton(
                                    tooltip: 'Remove Row',
                                    onPressed: () => _removeQuickRow(index),
                                    icon: const Icon(Icons.close_rounded, color: AppColors.danger, size: 18),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                                decoration: BoxDecoration(
                                  color: skin.primary.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '#${index + 1}',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: skin.primary),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 5,
                                child: TextFormField(
                                  controller: row.itemCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Item / Expense',
                                    hintText: 'e.g. Milk, Diesel',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 3,
                                child: TextFormField(
                                  controller: row.amountCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'Amount',
                                    hintText: '0',
                                    prefixText: '₹ ',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              if (_quickRows.length > 1) ...[
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'Remove Row',
                                  onPressed: () => _removeQuickRow(index),
                                  icon: const Icon(Icons.close_rounded, color: AppColors.danger, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  value: safeCategory,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Category',
                                    isDense: true,
                                  ),
                                  items: categories
                                      .map(
                                        (c) => DropdownMenuItem<String>(
                                          value: c,
                                          child: Text(c, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => row.category = v);
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  value: safeMode,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Mode of Payment',
                                    isDense: true,
                                  ),
                                  items: _paymentModes
                                      .map(
                                        (m) => DropdownMenuItem<String>(
                                          value: m,
                                          child: Text(m, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => row.paymentMode = v);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
            ),
          );
        }),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: _addQuickRow,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 44),
            side: BorderSide(color: skin.primary),
          ),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Row', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }

  Widget _buildDetailedModeForm(
    Color textCol,
    Color mutedCol,
    Color borderCol,
    RippleSkin skin,
    bool isDark,
  ) {
    final isIn = _entryType == 'IN';
    final categories = _activeCategories;
    final safeCategory = categories.contains(_detailedCategory) ? _detailedCategory : categories.first;
    final safeMode = _paymentModes.contains(_detailedPaymentMode) ? _detailedPaymentMode : _paymentModes.first;

    return Material(
      color: skin.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderCol),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                        icon: const Icon(Icons.clear_rounded, size: 19),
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
                      onPressed: () => _addQuickAmountChip(amt),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _detailedItemCtrl,
              decoration: const InputDecoration(
                labelText: 'Item / Expense Name',
                hintText: 'e.g. Fuel refill, Milk cans, Maintenance',
                prefixIcon: Icon(Icons.receipt_long_rounded, size: 19),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: safeCategory,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                      isDense: true,
                    ),
                    items: categories
                        .map(
                          (c) => DropdownMenuItem<String>(
                            value: c,
                            child: Text(c, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _detailedCategory = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: safeMode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Mode of Payment',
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
                    onChanged: (v) {
                      if (v != null) setState(() => _detailedPaymentMode = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _detailedVehicleStaffCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Vehicle / Staff',
                      hintText: 'Optional tag',
                      prefixIcon: Icon(Icons.badge_outlined, size: 18),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _detailedBillNoCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bill No',
                      hintText: 'INV / Bill #',
                      isDense: true,
                    ),
                  ),
                ),
              ],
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
                        label: Text(tag, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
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
                labelText: 'Full Details / Remarks (Optional)',
                hintText: 'Vendor name, location, or voucher notes...',
                prefixIcon: Icon(Icons.notes_rounded, size: 19),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSessionHistoryCard(Color textCol, Color mutedCol, Color borderCol) {
    return Material(
      color: Theme.of(context).cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderCol),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Saved This Session (${_sessionEntries.length})',
                    style: AppTypography.label.copyWith(color: textCol),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  'OUT ₹${_sessionTotalOut.toStringAsFixed(0)}${_sessionTotalIn > 0 ? ' · IN ₹${_sessionTotalIn.toStringAsFixed(0)}' : ''}',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mutedCol),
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
                            '${entry.item} (${entry.category})',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textCol),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            [
                              entry.paymentAccount,
                              entry.paymentMode,
                              entry.companyTag,
                              if (entry.vehicleOrStaff != null) entry.vehicleOrStaff!,
                              DateFormat('h:mm a').format(entry.createdAt),
                            ].join(' · '),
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
                          entry.queuedOffline ? 'Offline' : 'Saved ✓',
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

  Widget _buildQuickBottomBar(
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
                    '$_selectedAccount · ${_quickRows.length} ${_quickRows.length == 1 ? 'Row' : 'Rows'}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mutedCol),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Total ₹${_quickRowsTotal.toStringAsFixed(0)}',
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
            FilledButton.icon(
              onPressed: _isSubmitting ? null : _submitQuickMultiRows,
              style: FilledButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: accentInk,
                minimumSize: const Size(148, 48),
              ),
              icon: _isSubmitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: accentInk),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: Text(
                _isSubmitting
                    ? 'Saving...'
                    : 'Save All (${_filledQuickRowCount > 0 ? _filledQuickRowCount : _quickRows.length})',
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
                    _sessionEntries.isEmpty
                        ? '${isIn ? 'Receipt' : 'Expense'} · $_selectedAccount'
                        : 'Session: ${_sessionEntries.length} saved',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mutedCol),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    currentAmt > 0
                        ? '₹${currentAmt.toStringAsFixed(0)} ready'
                        : (_sessionEntries.isNotEmpty
                            ? 'OUT ₹${_sessionTotalOut.toStringAsFixed(0)}'
                            : 'Enter detailed expense'),
                    style: TextStyle(
                      fontSize: 13,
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
                  minimumSize: const Size(68, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(currentAmt > 0 ? 'Save & Exit' : 'Done'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton.icon(
              onPressed: _isSubmitting ? null : () => _submitDetailedExpense(closeAfter: false),
              style: FilledButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: accentInk,
                minimumSize: const Size(140, 48),
              ),
              icon: _isSubmitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: accentInk),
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
      onTap: () => _setEntryType(type),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
