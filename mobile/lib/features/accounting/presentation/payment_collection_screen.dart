import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../auth/domain/auth_models.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/amount_text.dart';

class PaymentCollectionScreen extends ConsumerStatefulWidget {
  final int? initialCustomerId;

  const PaymentCollectionScreen({super.key, this.initialCustomerId});

  @override
  ConsumerState<PaymentCollectionScreen> createState() => _PaymentCollectionScreenState();
}

class _PaymentCollectionScreenState extends ConsumerState<PaymentCollectionScreen> {
  final _customerController = TextEditingController();
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();
  String _paymentMode = 'Cash';
  bool _isSubmitting = false;
  bool _isLoadingCustomers = true;
  int? _selectedCustomerId;
  double _currentDue = 0.0;
  List<Map<String, dynamic>> _customers = [];

  @override
  void initState() {
    super.initState();
    _fetchCustomers();
  }

  double _extractDue(Map<String, dynamic> c) {
    final raw = c['due_amount'] ?? c['outstanding_due'] ?? c['balance'] ?? 0;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString().replaceAll(',', '')) ?? 0.0;
  }

  void _selectCustomer(Map<String, dynamic> c, {bool autoFillAmount = true}) {
    final id = c['id'] is int ? c['id'] as int : int.tryParse(c['id']?.toString() ?? '');
    final due = _extractDue(c);
    setState(() {
      _selectedCustomerId = id;
      _customerController.text = c['name']?.toString() ?? '';
      _currentDue = due;
      if (autoFillAmount && due > 0 && _amountController.text.trim().isEmpty) {
        _amountController.text = due == due.roundToDouble()
            ? due.toStringAsFixed(0)
            : due.toStringAsFixed(2);
      }
    });
  }

  Future<void> _fetchCustomers() async {
    setState(() => _isLoadingCustomers = true);
    final client = ref.read(apiClientProvider);
    final res = await client.get(
      ApiEndpoints.customers,
      queryParameters: const {'limit': 100},
      fromJson: (data) {
        final list = data is Map && data['data'] is List
            ? data['data'] as List
            : (data is List ? data : []);
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
    if (!mounted) return;
    if (res.isSuccess) {
      final list = List<Map<String, dynamic>>.from(res.dataOrNull ?? []);
      list.sort((a, b) => _extractDue(b).compareTo(_extractDue(a)));
      setState(() {
        _customers = list;
        _isLoadingCustomers = false;
      });
      if (_customers.isNotEmpty) {
        Map<String, dynamic>? chosen;
        final targetId = widget.initialCustomerId ?? _selectedCustomerId;
        if (targetId != null) {
          for (final c in _customers) {
            final cid = c['id'] is int ? c['id'] as int : int.tryParse(c['id']?.toString() ?? '');
            if (cid == targetId) {
              chosen = c;
              break;
            }
          }
        }
        chosen ??= _customers.firstWhere(
          (c) => _extractDue(c) > 0.01,
          orElse: () => _customers.first,
        );
        _selectCustomer(chosen, autoFillAmount: true);
      }
    } else {
      setState(() => _isLoadingCustomers = false);
    }
  }

  Future<void> _openCustomerPicker() async {
    if (_customers.isEmpty) {
      await _fetchCustomers();
    }
    if (!mounted || _customers.isEmpty) return;
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        String search = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final bgCol = isDark ? AppColors.darkCard : AppColors.lightCard;
            final filtered = _customers.where((c) {
              if (search.isEmpty) return true;
              final q = search.toLowerCase();
              final name = (c['name'] ?? '').toString().toLowerCase();
              final phone = (c['phone'] ?? c['phone_number'] ?? '').toString().toLowerCase();
              return name.contains(q) || phone.contains(q);
            }).toList();

            return Container(
              height: MediaQuery.sizeOf(ctx).height * 0.78,
              decoration: BoxDecoration(
                color: bgCol,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.lightBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Select Customer (Due Balances First)',
                          style: AppTypography.section,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    autofocus: false,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded, size: 20),
                      hintText: 'Search customer name or phone...',
                      isDense: true,
                    ),
                    onChanged: (v) => setSheetState(() => search = v.trim()),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No matching customers'))
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, idx) {
                              final c = filtered[idx];
                              final due = _extractDue(c);
                              final phone = (c['phone'] ?? c['phone_number'] ?? '').toString();
                              final cid = c['id'] is int
                                  ? c['id'] as int
                                  : int.tryParse(c['id']?.toString() ?? '');
                              final isSelected = cid != null && cid == _selectedCustomerId;
                              return ListTile(
                                dense: true,
                                selected: isSelected,
                                title: Text(
                                  c['name']?.toString() ?? 'Customer',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: phone.isNotEmpty ? Text(phone) : null,
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: (due > 0.01 ? AppColors.danger : AppColors.success)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    due > 0.01 ? '₹${due.toStringAsFixed(0)} due' : 'Clear',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: due > 0.01 ? AppColors.danger : AppColors.success,
                                    ),
                                  ),
                                ),
                                onTap: () => Navigator.of(sheetCtx).pop(c),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (picked != null && mounted) {
      _amountController.clear();
      _selectCustomer(picked, autoFillAmount: true);
    }
  }

  @override
  void dispose() {
    _customerController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submitCollection() async {
    final amount = double.tryParse(_amountController.text.trim()) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid collection amount')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final syncWorker = ref.read(syncWorkerProvider);

    final payload = {
      'customer_id': _selectedCustomerId ?? 1,
      'customer_name': _customerController.text.trim(),
      'amount': amount,
      'amount_collected': amount,
      'payment_mode': _paymentMode,
      'notes': _notesController.text.trim(),
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final idempotencyKey = const Uuid().v4();

    final result = await client.post(
      ApiEndpoints.collectPayment,
      data: payload,
      idempotencyKey: idempotencyKey,
      fromJson: (data) => data,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      ref.read(dashboardRefreshSignalProvider.notifier).state++;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Payment collection posted to ledger accounts!'),
          backgroundColor: AppColors.success,
        ),
      );
      Navigator.of(context).pop();
    } else {
      await db.queueMutation(
        id: const Uuid().v4(),
        endpoint: ApiEndpoints.collectPayment,
        method: 'POST',
        payload: payload,
        idempotencyKey: idempotencyKey,
      );
      await syncWorker.refreshPendingCount();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Collection saved offline to Outbox! Will sync automatically.'),
          backgroundColor: AppColors.warning,
        ),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (previous?.activeCompany?.id != next.activeCompany?.id ||
          previous?.activeBranch?.id != next.activeBranch?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fetchCustomers();
        });
      }
    });
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textCol = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Collect Customer Payment'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Customer Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Party / Customer', style: AppTypography.label.copyWith(color: textCol)),
                      if (_isLoadingCustomers)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        TextButton.icon(
                          onPressed: _openCustomerPicker,
                          icon: const Icon(Icons.list_alt_rounded, size: 16),
                          label: Text(_customers.isEmpty ? 'Reload' : 'Choose (${_customers.length})'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _customerController,
                    readOnly: true,
                    onTap: _openCustomerPicker,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.person_search_rounded, size: 20),
                      suffixIcon: Icon(Icons.keyboard_arrow_down_rounded, size: 22),
                      hintText: 'Tap to select customer...',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Current Outstanding Due:', style: AppTypography.caption),
                      AmountText(
                        amount: _currentDue,
                        color: _currentDue > 0 ? AppColors.danger : AppColors.success,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Amount Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Collected Amount (₹)', style: AppTypography.label.copyWith(color: textCol)),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: AppTypography.title.copyWith(fontSize: 22),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.currency_rupee_rounded, size: 22),
                      hintText: '0.00',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Payment Method', style: AppTypography.label.copyWith(color: textCol)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _buildPaymentModeOption('Cash', Icons.money_rounded),
                      const SizedBox(width: 8),
                      _buildPaymentModeOption('UPI', Icons.qr_code_rounded),
                      const SizedBox(width: 8),
                      _buildPaymentModeOption('Cheque', Icons.description_rounded),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Notes
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Payment Receipt Memo / Reference', style: AppTypography.label.copyWith(color: textCol)),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _notesController,
                    decoration: const InputDecoration(
                      hintText: 'e.g. UPI Ref / Cheque No / Cash memo',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),

          ElevatedButton(
            onPressed: _isSubmitting ? null : _submitCollection,
            child: _isSubmitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                  )
                : const Text('Post Receipt & Update Balance'),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentModeOption(String mode, IconData icon) {
    final isSelected = _paymentMode == mode;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _paymentMode = mode),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppColors.primaryDark : AppColors.primary)
                : (isDark ? AppColors.darkBorder : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? (isDark ? Colors.black : Colors.white) : AppColors.lightTextSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                mode,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? (isDark ? Colors.black : Colors.white) : AppColors.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

