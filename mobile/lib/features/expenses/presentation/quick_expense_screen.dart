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

class _BatchLedgerRow {
  DateTime date;
  String entryType; // 'OUT' | 'IN'
  String companyTag;
  String paymentAccount;
  final TextEditingController amountCtrl;
  final TextEditingController vehicleStaffCtrl;
  final TextEditingController billNoCtrl;
  final TextEditingController descriptionCtrl;

  _BatchLedgerRow({
    required this.date,
    this.entryType = 'OUT',
    this.companyTag = 'TM WATER SUPPLY',
    this.paymentAccount = 'GPAY - KAVIN AXIS',
    String amount = '',
    String vehicleStaff = '',
    String billNo = '',
    String description = '',
  })  : amountCtrl = TextEditingController(text: amount),
        vehicleStaffCtrl = TextEditingController(text: vehicleStaff),
        billNoCtrl = TextEditingController(text: billNo),
        descriptionCtrl = TextEditingController(text: description);

  double get amount => double.tryParse(amountCtrl.text.trim()) ?? 0.0;

  void dispose() {
    amountCtrl.dispose();
    vehicleStaffCtrl.dispose();
    billNoCtrl.dispose();
    descriptionCtrl.dispose();
  }
}

class _AccountSummaryItem {
  final String name;
  final double opening;
  final double current;

  const _AccountSummaryItem({
    required this.name,
    this.opening = 0.0,
    this.current = 0.0,
  });
}

class _QuickSessionEntry {
  final String entryType;
  final double amount;
  final String category;
  final String paymentAccount;
  final String companyTag;
  final String? vehicleOrStaff;
  final String? note;
  final DateTime createdAt;
  final bool queuedOffline;

  const _QuickSessionEntry({
    required this.entryType,
    required this.amount,
    required this.category,
    required this.paymentAccount,
    required this.companyTag,
    this.vehicleOrStaff,
    this.note,
    required this.createdAt,
    this.queuedOffline = false,
  });
}

class _QuickExpenseScreenState extends ConsumerState<QuickExpenseScreen> {
  static const List<String> _companyTags = [
    'TM WATER SUPPLY',
    'DRINKAA',
    'ARAN1',
    'ARAN2',
    'ARAN',
    'FAMILY',
    'COMMON',
  ];

  static const List<String> _paymentAccounts = [
    'CASH',
    'GPAY - KAVIN AXIS',
    'KAVIN KVB',
    'KAVIN CANARA',
    'SASI',
    'AXIS OD LOAN',
    'DEEKTEX',
  ];

  static const List<String> _defaultVehicleStaff = [
    'platina',
    'SURESH',
    'TN 47 M 4585',
    'RAJA',
  ];

  static const List<_AccountSummaryItem> _defaultAccounts = [
    _AccountSummaryItem(name: 'CASH'),
    _AccountSummaryItem(name: 'Kavin Axis'),
    _AccountSummaryItem(name: 'Sasi'),
    _AccountSummaryItem(name: 'Axis OD LOAN'),
    _AccountSummaryItem(name: 'DeekTex'),
    _AccountSummaryItem(name: 'Kavin KVB'),
    _AccountSummaryItem(name: 'Kavin Canara'),
  ];

  static const List<({String label, IconData icon})> _expenseCategories = [
    (label: 'Fuel / Diesel', icon: Icons.local_gas_station_rounded),
    (label: 'Food & Tea', icon: Icons.local_cafe_rounded),
    (label: 'Milk / Supplies', icon: Icons.shopping_bag_rounded),
    (label: 'Staff / Bata', icon: Icons.badge_rounded),
    (label: 'Vehicle Maint.', icon: Icons.build_rounded),
    (label: 'Toll / Parking', icon: Icons.local_parking_rounded),
    (label: 'EB / Rent', icon: Icons.bolt_rounded),
    (label: 'Misc Expense', icon: Icons.receipt_long_rounded),
  ];

  static const List<({String label, IconData icon})> _inflowCategories = [
    (label: 'Cash Inflow', icon: Icons.south_west_rounded),
    (label: 'Counter Deposit', icon: Icons.storefront_rounded),
    (label: 'Owner Capital', icon: Icons.account_balance_rounded),
    (label: 'Other Receipt', icon: Icons.receipt_rounded),
  ];

  static const List<int> _quickAmounts = [50, 100, 200, 500, 1000];

  // Quick Single Entry state & controllers
  final _amountController = TextEditingController();
  final _amountFocusNode = FocusNode();
  final _vehicleStaffController = TextEditingController();
  final _billNoController = TextEditingController();
  final _noteController = TextEditingController();
  DateTime _singleDate = DateTime.now();
  String _singleEntryType = 'OUT';
  String _singleCompanyTag = 'TM WATER SUPPLY';
  String _singlePaymentAccount = 'CASH';
  String _category = 'Fuel / Diesel';
  bool _showMoreDetails = false;
  final List<_QuickSessionEntry> _sessionEntries = [];

  // Mode & Sheet Batch state
  late bool _isBatchMode;
  bool _isSubmitting = false;
  bool _isLoadingSummary = false;
  final List<_BatchLedgerRow> _rows = [];
  List<_AccountSummaryItem> _accountBalances = _defaultAccounts;
  List<String> _vehicleStaffSuggestions = List<String>.from(_defaultVehicleStaff);
  double _serverTotalIn = 0.0;
  double _serverTotalOut = 0.0;

  @override
  void initState() {
    super.initState();
    // Always open in fast one-by-one Quick Expense mode unless caller explicitly requests Sheet Batch.
    _isBatchMode = widget.initialBatchMode ?? false;
    _singleCompanyTag = _defaultCompanyTagFromContext();
    _rows.add(
      _BatchLedgerRow(
        date: DateTime.now(),
        entryType: 'OUT',
        companyTag: _singleCompanyTag,
        paymentAccount: 'GPAY - KAVIN AXIS',
      ),
    );
    _fetchAccountsSummary();
  }

  String _defaultCompanyTagFromContext() {
    final activeCompany = ref.read(authNotifierProvider).activeCompany;
    final activeBranch = ref.read(authNotifierProvider).activeBranch;
    final branchCode = (activeBranch?.code ?? '').trim().toUpperCase();
    if (branchCode == 'ARAN1' || branchCode == 'ARAN2') {
      return branchCode;
    }
    final industry = (activeCompany?.industry ?? '').toLowerCase();
    final code = (activeCompany?.code ?? '').toUpperCase();
    if (industry == 'bulk_water' || code == 'TMWS') return 'TM WATER SUPPLY';
    if (industry == 'packaged_water' || code.contains('DKW')) return 'DRINKAA';
    if (industry == 'cafe_bakery' || code.contains('ARAN')) return 'ARAN1';
    return 'TM WATER SUPPLY';
  }

  @override
  void dispose() {
    _amountController.dispose();
    _amountFocusNode.dispose();
    _vehicleStaffController.dispose();
    _billNoController.dispose();
    _noteController.dispose();
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _fetchAccountsSummary() async {
    setState(() => _isLoadingSummary = true);
    try {
      final res = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>(
            ApiEndpoints.expensesAccountsSummary,
            fromJson: (data) => data is Map
                ? Map<String, dynamic>.from(data)
                : <String, dynamic>{},
          )
          .timeout(const Duration(seconds: 6));

      if (!mounted) return;
      if (res.isSuccess) {
        final raw = res.dataOrNull ?? const <String, dynamic>{};
        final payload = raw['data'] is Map
            ? Map<String, dynamic>.from(raw['data'] as Map)
            : raw;

        final rawAccounts = payload['accounts'];
        final parsedAccounts = <_AccountSummaryItem>[];
        if (rawAccounts is List) {
          for (final item in rawAccounts.whereType<Map>()) {
            final name = (item['name'] ?? item['account'] ?? '').toString().trim();
            if (name.isEmpty) continue;
            parsedAccounts.add(
              _AccountSummaryItem(
                name: name,
                opening: double.tryParse((item['opening'] ?? item['opening_balance'] ?? 0).toString()) ?? 0.0,
                current: double.tryParse((item['current'] ?? item['current_balance'] ?? item['balance'] ?? 0).toString()) ?? 0.0,
              ),
            );
          }
        }

        final rawTags = payload['vehicle_staff_tags'] ?? payload['staff_vehicle_tags'];
        final parsedTags = <String>{..._defaultVehicleStaff};
        if (rawTags is List) {
          for (final t in rawTags) {
            final s = t.toString().trim();
            if (s.isNotEmpty) parsedTags.add(s);
          }
        }

        setState(() {
          if (parsedAccounts.isNotEmpty) {
            _accountBalances = parsedAccounts;
          }
          _vehicleStaffSuggestions = parsedTags.toList();
          _serverTotalIn = double.tryParse((payload['total_in'] ?? 0).toString()) ?? 0.0;
          _serverTotalOut = double.tryParse((payload['total_out'] ?? 0).toString()) ?? 0.0;
          _isLoadingSummary = false;
        });
        return;
      }
    } catch (_) {
      // Graceful fallback to defaults when offline or 404
    }
    if (mounted) {
      setState(() => _isLoadingSummary = false);
    }
  }

  double get _batchTotalIn => _rows
      .where((r) => r.entryType == 'IN')
      .fold<double>(0.0, (sum, r) => sum + r.amount);

  double get _batchTotalOut => _rows
      .where((r) => r.entryType == 'OUT')
      .fold<double>(0.0, (sum, r) => sum + r.amount);

  double get _sessionTotalOut => _sessionEntries
      .where((e) => e.entryType == 'OUT')
      .fold<double>(0.0, (sum, e) => sum + e.amount);

  double get _sessionTotalIn => _sessionEntries
      .where((e) => e.entryType == 'IN')
      .fold<double>(0.0, (sum, e) => sum + e.amount);

  double? _balanceForAccount(String paymentAccount) {
    final normTarget = paymentAccount.toLowerCase().replaceAll('gpay - ', '').trim();
    for (final acc in _accountBalances) {
      final normAcc = acc.name.toLowerCase().trim();
      if (normAcc == normTarget || normTarget.contains(normAcc) || normAcc.contains(normTarget)) {
        return acc.current;
      }
    }
    return null;
  }

  void _addQuickAmount(int delta) {
    final current = double.tryParse(_amountController.text.trim()) ?? 0.0;
    final next = current + delta;
    _amountController.text = (next - next.roundToDouble()).abs() < 0.001
        ? next.round().toString()
        : next.toStringAsFixed(2);
    _amountController.selection = TextSelection.collapsed(offset: _amountController.text.length);
    setState(() {});
  }

  void _addBatchRow() {
    final last = _rows.isNotEmpty ? _rows.last : null;
    setState(() {
      _rows.add(
        _BatchLedgerRow(
          date: last?.date ?? DateTime.now(),
          entryType: last?.entryType ?? 'OUT',
          companyTag: last?.companyTag ?? _defaultCompanyTagFromContext(),
          paymentAccount: last?.paymentAccount ?? 'GPAY - KAVIN AXIS',
        ),
      );
    });
  }

  void _removeBatchRow(int index) {
    if (_rows.length <= 1 || index < 0 || index >= _rows.length) return;
    setState(() {
      final removed = _rows.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _pickSingleDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _singleDate,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null && mounted) {
      setState(() => _singleDate = picked);
    }
  }

  Future<void> _pickRowDate(int index) async {
    final current = _rows[index].date;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null && mounted) {
      setState(() => _rows[index].date = picked);
    }
  }

  Future<void> _submitSingleExpense({bool closeAfter = false}) async {
    final amount = double.tryParse(_amountController.text.trim()) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter an amount (₹) or tap a quick amount chip first.'),
          backgroundColor: AppColors.warning,
        ),
      );
      _amountFocusNode.requestFocus();
      return;
    }

    setState(() => _isSubmitting = true);

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final syncWorker = ref.read(syncWorkerProvider);

    final vehStaff = _vehicleStaffController.text.trim();
    final billNo = _billNoController.text.trim();
    final note = _noteController.text.trim();
    final entryDateIso = DateFormat('yyyy-MM-dd').format(_singleDate);
    final paymentMode = _singlePaymentAccount == 'CASH' ? 'Cash' : 'UPI';

    final payload = {
      'entry_type': _singleEntryType,
      'entry_date': entryDateIso,
      'company_tag': _singleCompanyTag,
      'payment_account': _singlePaymentAccount,
      'payment_mode': paymentMode,
      'category': _category,
      'amount': amount,
      if (vehStaff.isNotEmpty) 'vehicle_or_staff_tag': vehStaff,
      if (billNo.isNotEmpty) 'bill_no': billNo,
      if (note.isNotEmpty) 'note': note,
      if (note.isNotEmpty) 'description': note,
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final idempotencyKey = const Uuid().v4();

    final result = await client.post(
      ApiEndpoints.expenses,
      data: payload,
      idempotencyKey: idempotencyKey,
      fromJson: (data) => data,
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

    final savedRecord = _QuickSessionEntry(
      entryType: _singleEntryType,
      amount: amount,
      category: _category,
      paymentAccount: _singlePaymentAccount,
      companyTag: _singleCompanyTag,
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
                ? 'Queued ₹${amount.toStringAsFixed(0)} ($_category) offline · Ready for next entry'
                : 'Saved ₹${amount.toStringAsFixed(0)} ($_category · $_singlePaymentAccount) · Ready for next entry',
          ),
          backgroundColor: queuedOffline ? AppColors.warning : AppColors.success,
          duration: const Duration(seconds: 2),
        ),
      );

    _amountController.clear();
    _billNoController.clear();
    _noteController.clear();

    setState(() {
      _sessionEntries.insert(0, savedRecord);
      _isSubmitting = false;
    });

    if (!queuedOffline) {
      _fetchAccountsSummary();
    }

    if (closeAfter && !widget.embedded && mounted) {
      Navigator.of(context).pop();
      return;
    }

    if (mounted) {
      _amountFocusNode.requestFocus();
    }
  }

  Future<void> _submitBatchRows() async {
    final validRows = <Map<String, dynamic>>[];
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      if (r.amount <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Row #${i + 1}: Please enter an Amount greater than 0.'),
            backgroundColor: AppColors.warning,
          ),
        );
        return;
      }
      final dateIso = DateFormat('yyyy-MM-dd').format(r.date);
      final desc = r.descriptionCtrl.text.trim();
      final vehStaff = r.vehicleStaffCtrl.text.trim();
      final billNo = r.billNoCtrl.text.trim();
      validRows.add({
        'entry_date': dateIso,
        'entry_type': r.entryType,
        'company_tag': r.companyTag,
        'payment_account': r.paymentAccount,
        'amount': r.amount,
        if (vehStaff.isNotEmpty) 'vehicle_or_staff_tag': vehStaff,
        if (billNo.isNotEmpty) 'bill_no': billNo,
        'category': r.entryType == 'IN' ? 'Cash Inflow' : 'Operational Expense',
        'description': desc,
        'note': desc,
      });
    }

    if (validRows.isEmpty) return;

    setState(() => _isSubmitting = true);

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final syncWorker = ref.read(syncWorkerProvider);
    final idempotencyKey = const Uuid().v4();

    final payload = {
      'rows': validRows,
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final result = await client.post(
      ApiEndpoints.expensesBatch,
      data: payload,
      idempotencyKey: idempotencyKey,
      fromJson: (data) => data,
    );

    if (!mounted) return;

    final statusCode = result.failureOrNull?.statusCode;
    if (result.isSuccess) {
      ref.read(dashboardRefreshSignalProvider.notifier).state++;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Posted ${validRows.length} ledger rows to 2026 Accounts!'),
          backgroundColor: AppColors.success,
        ),
      );
      _resetBatchRowsAfterSubmit();
      await _fetchAccountsSummary();
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
      if (!widget.embedded && mounted) {
        Navigator.of(context).pop();
      }
    } else if (statusCode == 422 || statusCode == 403) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.failureOrNull?.message ?? 'Validation failed on batch ledger.'),
          backgroundColor: AppColors.danger,
        ),
      );
    } else {
      await db.queueMutation(
        id: const Uuid().v4(),
        endpoint: ApiEndpoints.expensesBatch,
        method: 'POST',
        payload: payload,
        idempotencyKey: idempotencyKey,
      );
      await syncWorker.refreshPendingCount();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${validRows.length} rows queued offline in Outbox! Will sync automatically.'),
          backgroundColor: AppColors.warning,
        ),
      );
      _resetBatchRowsAfterSubmit();
      setState(() => _isSubmitting = false);
      if (!widget.embedded) {
        Navigator.of(context).pop();
      }
    }
  }

  void _resetBatchRowsAfterSubmit() {
    final lastCompany = _rows.isNotEmpty ? _rows.last.companyTag : _defaultCompanyTagFromContext();
    final lastAccount = _rows.isNotEmpty ? _rows.last.paymentAccount : 'GPAY - KAVIN AXIS';
    for (final r in _rows) {
      r.dispose();
    }
    _rows
      ..clear()
      ..add(
        _BatchLedgerRow(
          date: DateTime.now(),
          entryType: 'OUT',
          companyTag: lastCompany,
          paymentAccount: lastAccount,
        ),
      );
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
              title: Text(_isBatchMode ? '2026 Accounts Sheet Batch' : 'Quick Expense'),
              actions: [
                IconButton(
                  tooltip: 'Refresh Account Balances',
                  onPressed: _isLoadingSummary ? null : _fetchAccountsSummary,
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
                    icon: Icon(Icons.bolt_rounded, size: 16),
                    label: Text('Quick Expense (1-by-1)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                  ButtonSegment<bool>(
                    value: true,
                    icon: Icon(Icons.table_chart_rounded, size: 16),
                    label: Text('Sheet Batch', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
                selected: {_isBatchMode},
                onSelectionChanged: (sel) {
                  setState(() => _isBatchMode = sel.first);
                },
              ),
            ),
          ),
          Expanded(
            child: _isBatchMode
                ? _buildBatchModeBody(textCol, mutedCol, borderCol, skin, isDark)
                : _buildSingleModeBody(textCol, mutedCol, borderCol, skin, isDark),
          ),
        ],
      ),
      bottomNavigationBar: _isBatchMode
          ? _buildBatchBottomBar(mutedCol, borderCol, isDark)
          : _buildSingleBottomBar(textCol, mutedCol, borderCol, skin, isDark),
    );
  }

  Widget _buildSingleBottomBar(
    Color textCol,
    Color mutedCol,
    Color borderCol,
    RippleSkin skin,
    bool isDark,
  ) {
    final currentAmt = double.tryParse(_amountController.text.trim()) ?? 0.0;
    final isIn = _singleEntryType == 'IN';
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
                        ? '${_singleEntryType == 'OUT' ? 'Expense' : 'Receipt'} · $_singlePaymentAccount'
                        : 'Session: ${_sessionEntries.length} saved',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mutedCol),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _sessionEntries.isEmpty
                        ? (currentAmt > 0 ? '₹${currentAmt.toStringAsFixed(0)} ready' : 'Enter amount & tap Save')
                        : 'OUT ₹${_sessionTotalOut.toStringAsFixed(0)}${_sessionTotalIn > 0 ? ' · IN ₹${_sessionTotalIn.toStringAsFixed(0)}' : ''}',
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
                          _submitSingleExpense(closeAfter: true);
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
            ElevatedButton.icon(
              onPressed: _isSubmitting ? null : () => _submitSingleExpense(closeAfter: false),
              style: ElevatedButton.styleFrom(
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
                  : const Icon(Icons.bolt_rounded, size: 18),
              label: Text(_isSubmitting ? 'Saving...' : 'Save & Next'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchBottomBar(Color mutedCol, Color borderCol, bool isDark) {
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
                    '${_rows.length} ${_rows.length == 1 ? 'Row' : 'Rows'} Ready',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mutedCol),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    children: [
                      Text(
                        'IN ₹${_batchTotalIn.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.success,
                        ),
                      ),
                      Text(
                        'OUT ₹${_batchTotalOut.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _submitBatchRows,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(168, 48),
              ),
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: Text('Submit All (${_rows.length} Rows)'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSingleModeBody(
    Color textCol,
    Color mutedCol,
    Color borderCol,
    RippleSkin skin,
    bool isDark,
  ) {
    final isIn = _singleEntryType == 'IN';
    final categories = isIn ? _inflowCategories : _expenseCategories;
    final isToday = DateUtils.isSameDay(_singleDate, DateTime.now());
    final dateLabel = isToday ? 'Today · ${DateFormat('dd MMM').format(_singleDate)}' : DateFormat('dd MMM yyyy').format(_singleDate);
    final selectedBalance = _balanceForAccount(_singlePaymentAccount);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        // Hero Quick Amount Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: OUT/IN toggle + Date + Company Tag
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // OUT / IN Toggle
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
                    // Date Chip
                    InkWell(
                      onTap: _pickSingleDate,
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
                    // Compact Company Tag Selector
                    PopupMenuButton<String>(
                      tooltip: 'Switch Company Tag',
                      initialValue: _singleCompanyTag,
                      onSelected: (val) => setState(() => _singleCompanyTag = val),
                      itemBuilder: (_) => _companyTags
                          .map((c) => PopupMenuItem<String>(value: c, child: Text(c)))
                          .toList(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: skin.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.business_rounded, size: 12, color: skin.primary),
                            const SizedBox(width: 4),
                            Text(
                              _singleCompanyTag,
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: skin.primary),
                            ),
                            Icon(Icons.arrow_drop_down_rounded, size: 15, color: skin.primary),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Big Amount Field
                TextFormField(
                  controller: _amountController,
                  focusNode: _amountFocusNode,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: AppTypography.title.copyWith(
                    fontSize: 30,
                    color: isIn ? AppColors.success : textCol,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: isIn ? 'Receipt Amount (₹)' : 'Expense Amount (₹)',
                    prefixIcon: const Icon(Icons.currency_rupee_rounded, size: 26),
                    hintText: '0',
                    suffixIcon: _amountController.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear amount',
                            icon: const Icon(Icons.clear_rounded, size: 20),
                            onPressed: () {
                              _amountController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),

                // Quick Amount Add Chips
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
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 1-Tap Category Chips Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isIn ? 'Receipt Source' : 'Expense Category (1-Tap)',
                  style: AppTypography.label.copyWith(color: textCol),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: categories.map((cat) {
                    final selected = _category == cat.label;
                    return ChoiceChip(
                      selected: selected,
                      avatar: Icon(
                        cat.icon,
                        size: 16,
                        color: selected ? skin.primary : mutedCol,
                      ),
                      label: Text(
                        cat.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      onSelected: (_) => setState(() => _category = cat.label),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Payment Account 1-Tap Chips + Vehicle/Staff Quick Chips
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        isIn ? 'Credit To Account' : 'Paid From Account',
                        style: AppTypography.label.copyWith(color: textCol),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (selectedBalance != null)
                      Text(
                        'Bal: ₹${selectedBalance.toStringAsFixed(0)}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mutedCol),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _paymentAccounts.map((acc) {
                      final selected = _singlePaymentAccount == acc;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          selected: selected,
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            acc,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                            ),
                          ),
                          onSelected: (_) => setState(() => _singlePaymentAccount = acc),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Vehicle / Staff (Optional)', style: AppTypography.label.copyWith(color: textCol)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _vehicleStaffSuggestions.map((tag) {
                      final selected = _vehicleStaffController.text.trim().toLowerCase() == tag.toLowerCase();
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          selected: selected,
                          visualDensity: VisualDensity.compact,
                          label: Text(tag, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          onSelected: (_) {
                            setState(() {
                              _vehicleStaffController.text = selected ? '' : tag;
                            });
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _noteController,
                        decoration: const InputDecoration(
                          hintText: 'Note / Remarks (optional)',
                          prefixIcon: Icon(Icons.edit_note_rounded, size: 19),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      tooltip: _showMoreDetails ? 'Hide Bill No & Vehicle input' : 'Add Bill No / Custom Vehicle',
                      onPressed: () => setState(() => _showMoreDetails = !_showMoreDetails),
                      icon: Icon(
                        _showMoreDetails ? Icons.expand_less_rounded : Icons.tune_rounded,
                        size: 19,
                      ),
                    ),
                  ],
                ),
                if (_showMoreDetails) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: _vehicleStaffController,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Vehicle / Staff',
                            hintText: 'e.g. SURESH',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: _billNoController,
                          decoration: const InputDecoration(
                            labelText: 'Bill No',
                            hintText: 'WL9554',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),

        // Recent One-by-One Entries Added in This Session
        if (_sessionEntries.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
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
                          'Recent Entries (${_sessionEntries.length})',
                          style: AppTypography.label.copyWith(color: textCol),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Save & Next adds more',
                          style: AppTypography.caption.copyWith(color: mutedCol),
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                        ),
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
                                  '${entry.category} · ${entry.paymentAccount}',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textCol),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  [
                                    entry.companyTag,
                                    if (entry.vehicleOrStaff != null) entry.vehicleOrStaff!,
                                    if (entry.note != null) entry.note!,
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
          ),
        ],
      ],
    );
  }

  Widget _entryTypeTogglePill(String type, IconData icon, Color color, bool isDark) {
    final selected = _singleEntryType == type;
    return InkWell(
      onTap: () {
        if (_singleEntryType == type) return;
        setState(() {
          _singleEntryType = type;
          _category = type == 'IN' ? _inflowCategories.first.label : _expenseCategories.first.label;
        });
      },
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
                color: selected ? Colors.white : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchModeBody(
    Color textCol,
    Color mutedCol,
    Color borderCol,
    RippleSkin skin,
    bool isDark,
  ) {
    final totalInDisplay = _serverTotalIn + _batchTotalIn;
    final totalOutDisplay = _serverTotalOut + _batchTotalOut;
    final wide = MediaQuery.sizeOf(context).width >= 600;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
      children: [
        // Account Balances Strip + Total IN / Total OUT
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.account_balance_wallet_rounded, size: 16, color: skin.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '2026 Accounts Strip',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: textCol),
                      ),
                    ),
                    if (_isLoadingSummary)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    const SizedBox(width: 6),
                    _summaryTotalPill('Total IN', totalInDisplay, AppColors.success),
                    const SizedBox(width: 6),
                    _summaryTotalPill('Total OUT', totalOutDisplay, AppColors.danger),
                  ],
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _accountBalances.map((acc) {
                      return Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkSurface : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: borderCol),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              acc.name,
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: mutedCol),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '₹${acc.current.toStringAsFixed(0)}',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: textCol),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Editable Batch Rows
        ...List.generate(_rows.length, (index) {
          final row = _rows[index];
          final isIn = row.entryType == 'IN';
          final dateLabel = DateFormat('dd.MM.yyyy').format(row.date);

          return Card(
            key: ValueKey('batch_row_$index'),
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: skin.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'S.NO #${index + 1}',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: skin.primary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () => setState(() {
                          row.entryType = isIn ? 'OUT' : 'IN';
                        }),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: (isIn ? AppColors.success : AppColors.danger).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isIn ? AppColors.success : AppColors.danger,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isIn ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                size: 13,
                                color: isIn ? AppColors.success : AppColors.danger,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                row.entryType,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: isIn ? AppColors.success : AppColors.danger,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () => _pickRowDate(index),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: borderCol),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.calendar_today_rounded, size: 12, color: mutedCol),
                              const SizedBox(width: 4),
                              Text(
                                dateLabel,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textCol),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (_rows.length > 1)
                        IconButton(
                          tooltip: 'Remove Row',
                          onPressed: () => _removeBatchRow(index),
                          icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger, size: 20),
                          constraints: const BoxConstraints(),
                          padding: const EdgeInsets.all(4),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Company & Payment Account Dropdowns
                  if (wide)
                    Row(
                      children: [
                        Expanded(child: _buildCompanyDropdown(row)),
                        const SizedBox(width: 10),
                        Expanded(child: _buildAccountDropdown(row)),
                      ],
                    )
                  else ...[
                    _buildCompanyDropdown(row),
                    const SizedBox(height: 8),
                    _buildAccountDropdown(row),
                  ],
                  const SizedBox(height: 8),

                  // Amount & Bill No
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: row.amountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Amount (₹)',
                            hintText: '0',
                            prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: row.billNoCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Bill No',
                            hintText: 'WL9554',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Vehicle / Staff Tag + Suggestion Chips
                  TextFormField(
                    controller: row.vehicleStaffCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Vehicle / Staff',
                      hintText: 'e.g. platina, SURESH, TN 47 M 4585',
                      prefixIcon: Icon(Icons.badge_outlined, size: 18),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _vehicleStaffSuggestions.map((tag) {
                        final selected = row.vehicleStaffCtrl.text.trim().toLowerCase() == tag.toLowerCase();
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            selected: selected,
                            visualDensity: VisualDensity.compact,
                            label: Text(tag, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                            onSelected: (_) {
                              setState(() {
                                row.vehicleStaffCtrl.text = selected ? '' : tag;
                              });
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Description
                  TextFormField(
                    controller: row.descriptionCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      hintText: 'e.g. suresh went to amirtha / Chendhur gas agency',
                      prefixIcon: Icon(Icons.notes_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),

        // Add Row Button
        OutlinedButton.icon(
          onPressed: _addBatchRow,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 46),
            side: BorderSide(color: skin.primary),
          ),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text(
            'Add Row',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _summaryTotalPill(String label, double amount, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label ₹${amount.toStringAsFixed(0)}',
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color),
      ),
    );
  }

  Widget _buildCompanyDropdown(_BatchLedgerRow row) {
    return DropdownButtonFormField<String>(
      value: _companyTags.contains(row.companyTag) ? row.companyTag : _companyTags.first,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Company',
        isDense: true,
        prefixIcon: Icon(Icons.business_rounded, size: 18),
      ),
      items: _companyTags
          .map((c) => DropdownMenuItem<String>(
                value: c,
                child: Text(c, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              ))
          .toList(),
      onChanged: (val) {
        if (val != null) setState(() => row.companyTag = val);
      },
    );
  }

  Widget _buildAccountDropdown(_BatchLedgerRow row) {
    return DropdownButtonFormField<String>(
      value: _paymentAccounts.contains(row.paymentAccount) ? row.paymentAccount : _paymentAccounts.first,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Payment Account',
        isDense: true,
        prefixIcon: Icon(Icons.account_balance_rounded, size: 18),
      ),
      items: _paymentAccounts
          .map((a) => DropdownMenuItem<String>(
                value: a,
                child: Text(a, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              ))
          .toList(),
      onChanged: (val) {
        if (val != null) setState(() => row.paymentAccount = val);
      },
    );
  }
}
