import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/domain/auth_models.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/adaptive_layout.dart';
import '../../../core/ui/amount_text.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/error_state.dart';
import '../../../core/ui/status_chip.dart';

class SalesInvoicesScreen extends ConsumerStatefulWidget {
  const SalesInvoicesScreen({super.key});

  @override
  ConsumerState<SalesInvoicesScreen> createState() => _SalesInvoicesScreenState();
}

class _SalesInvoicesScreenState extends ConsumerState<SalesInvoicesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _isLoading = true;
  String? _errorMessage;
  String _statusFilter = 'all'; // 'all', 'paid', 'due'
  List<Map<String, dynamic>> _invoices = [];

  @override
  void initState() {
    super.initState();
    _fetchInvoices();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchInvoices() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final authState = ref.read(authNotifierProvider);
    final companyId = authState.activeCompany?.id ?? 0;
    final branchId = authState.activeBranch?.id ?? 0;
    final fyId = authState.activeFinancialYear?.id ?? 0;
    final cacheKey = 'invoices_c${companyId}_b${branchId}_fy$fyId';

    final cached = await db.getCache(cacheKey);
    if (cached != null && cached is List) {
      setState(() {
        _invoices = cached.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      });
    } else {
      setState(() => _invoices = []);
    }

    final result = await client.get(
      ApiEndpoints.invoices,
      fromJson: (data) {
        final list = data is Map && data['data'] is List
            ? data['data'] as List
            : (data is List ? data : []);
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );

    if (!mounted) return;

    if (result.isSuccess) {
      final list = result.dataOrNull ?? [];
      await db.saveCache(cacheKey, list);
      setState(() {
        _invoices = list;
        _isLoading = false;
      });
    } else {
      if (_invoices.isEmpty) {
        setState(() {
          _isLoading = false;
          _errorMessage = result.failureOrNull?.message ?? 'Failed to load invoices';
        });
      } else {
        setState(() => _isLoading = false);
      }
    }
  }

  bool _canDeleteOrReverseSale(Map<String, dynamic> inv) {
    final authState = ref.read(authNotifierProvider);
    if (!authState.hasPermission('sales-delete')) {
      return false;
    }
    return inv['reversed_at'] == null;
  }

  Future<void> _confirmDeleteOrReverseInvoice(Map<String, dynamic> inv) async {
    final id = int.tryParse((inv['id'] ?? '').toString());
    if (id == null) return;
    final isPosted = inv['posted_at'] != null;
    final refNo = inv['reference_no']?.toString() ?? '#$id';
    final reasonCtrl = TextEditingController(
      text: isPosted ? 'Reversed from mobile register' : 'Deleted draft/unposted invoice',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isPosted ? 'Reverse Posted Sale $refNo?' : 'Delete Sale $refNo?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isPosted
                  ? 'This invoice is posted. Reversing restores stock and creates a balanced reversal journal entry.'
                  : 'This will restore inventory, reverse any linked entries, and archive the unposted sale.',
              style: const TextStyle(fontSize: 13),
            ),
            if (isPosted) ...[
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reversal Reason',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isPosted ? 'Reverse Sale' : 'Delete Sale'),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (ok != true || !mounted) return;

    final client = ref.read(apiClientProvider);
    final res = isPosted
        ? await client.post(
            ApiEndpoints.saleReverse(id),
            data: {'reason': reason.length >= 3 ? reason : 'Reversed from mobile'},
            fromJson: (d) => d,
          )
        : await client.delete(
            ApiEndpoints.saleDelete(id),
            fromJson: (d) => d,
          );
    if (!mounted) return;
    if (res.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isPosted ? 'Sale $refNo reversed cleanly.' : 'Sale $refNo deleted & stock restored.'),
          backgroundColor: AppColors.success,
        ),
      );
      await _fetchInvoices();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.failureOrNull?.message ?? 'Failed to remove sale.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  List<Map<String, dynamic>> get _filteredInvoices {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _invoices.where((inv) {
      final refNo = (inv['reference_no'] ?? '').toString().toLowerCase();
      final customer = (inv['customer'] is Map
              ? (inv['customer']['name'] ?? '')
              : (inv['customer_name'] ?? ''))
          .toString()
          .toLowerCase();
      final grandTotal = num.tryParse(inv['grand_total']?.toString() ?? '0') ?? 0;
      final paidAmount = num.tryParse(inv['paid_amount']?.toString() ?? '0') ?? 0;
      final isPaid = paidAmount >= grandTotal && grandTotal > 0;

      if (_statusFilter == 'paid' && !isPaid) return false;
      if (_statusFilter == 'due' && isPaid) return false;
      if (q.isEmpty) return true;
      return refNo.contains(q) || customer.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (previous?.activeCompany?.id != next.activeCompany?.id ||
          previous?.activeBranch?.id != next.activeBranch?.id ||
          previous?.activeFinancialYear?.id != next.activeFinancialYear?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fetchInvoices();
        });
      }
    });
    final skin = RippleSkin.of(context);
    final totalBilled = _invoices.fold<num>(
      0,
      (s, i) => s + (num.tryParse(i['grand_total']?.toString() ?? '0') ?? 0),
    );
    final totalPaid = _invoices.fold<num>(
      0,
      (s, i) => s + (num.tryParse(i['paid_amount']?.toString() ?? '0') ?? 0),
    );
    final totalDue = (totalBilled - totalPaid).clamp(0, double.infinity);
    final filtered = _filteredInvoices;

    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: AppBar(
        title: const Text('Sales Invoices'),
        actions: [
          IconButton(
            tooltip: 'Refresh Invoices',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetchInvoices,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/sales/new'),
        backgroundColor: skin.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Bill', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: AdaptivePageConstraint(
        maxWidth: 1120,
        child: _isLoading && _invoices.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null && _invoices.isEmpty
                ? ErrorState(message: _errorMessage ?? 'An error occurred', onRetry: _fetchInvoices)
                : _invoices.isEmpty
                    ? const EmptyState(
                        title: 'No Sales Invoices',
                        message: 'No commercial sales invoices recorded yet for this company.',
                      )
                    : Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: _InvoiceSummaryTile(
                                        label: 'Total Billed',
                                        amount: totalBilled,
                                        color: skin.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _InvoiceSummaryTile(
                                        label: 'Collected',
                                        amount: totalPaid,
                                        color: AppColors.success,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _InvoiceSummaryTile(
                                        label: 'Due',
                                        amount: totalDue,
                                        color: AppColors.warning,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _searchCtrl,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    hintText: 'Search invoice no or customer...',
                                    prefixIcon: Icon(Icons.search_rounded, color: skin.primary),
                                    suffixIcon: _searchCtrl.text.isEmpty
                                        ? null
                                        : IconButton(
                                            icon: const Icon(Icons.clear_rounded, size: 18),
                                            onPressed: () {
                                              _searchCtrl.clear();
                                              setState(() {});
                                            },
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Wrap(
                                    spacing: 8,
                                    children: [
                                      ChoiceChip(
                                        label: Text('All (${_invoices.length})'),
                                        selected: _statusFilter == 'all',
                                        onSelected: (_) => setState(() => _statusFilter = 'all'),
                                      ),
                                      ChoiceChip(
                                        label: const Text('Paid'),
                                        selected: _statusFilter == 'paid',
                                        onSelected: (_) => setState(() => _statusFilter = 'paid'),
                                      ),
                                      ChoiceChip(
                                        label: const Text('Due'),
                                        selected: _statusFilter == 'due',
                                        onSelected: (_) => setState(() => _statusFilter = 'due'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: _fetchInvoices,
                              child: LayoutBuilder(
                                builder: (ctx, constraints) {
                                  if (constraints.maxWidth < 700) {
                                    return ListView.separated(
                                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                                      itemCount: filtered.length,
                                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                                      itemBuilder: (_, idx) => _buildInvoiceCard(filtered[idx], skin),
                                    );
                                  }
                                  return GridView.builder(
                                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 2,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                      mainAxisExtent: 126,
                                    ),
                                    itemCount: filtered.length,
                                    itemBuilder: (_, idx) => _buildInvoiceCard(filtered[idx], skin),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
      ),
    );
  }

  Widget _buildInvoiceCard(Map<String, dynamic> inv, RippleSkin skin) {
    final refNo = inv['reference_no']?.toString() ?? '#INV-${inv['id']}';
    final customer = inv['customer'] is Map
        ? (inv['customer']['name']?.toString() ?? 'Walk-in Customer')
        : inv['customer_name']?.toString() ?? 'Customer';
    final grandTotal = num.tryParse(inv['grand_total']?.toString() ?? '0') ?? 0;
    final paidAmount = num.tryParse(inv['paid_amount']?.toString() ?? '0') ?? 0;
    final dateStr = inv['date']?.toString() ?? inv['created_at']?.toString() ?? '';
    final isPaid = paidAmount >= grandTotal && grandTotal > 0;
    final status = isPaid ? DocumentStatus.paid : DocumentStatus.pending;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  refNo,
                  style: AppTypography.label.copyWith(color: skin.primary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (inv['reversed_at'] != null)
                const StatusChip(status: DocumentStatus.pending, customLabel: 'Reversed')
              else ...[
                StatusChip(status: status, customLabel: isPaid ? 'Paid' : 'Due'),
                if (_canDeleteOrReverseSale(inv)) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: inv['posted_at'] != null ? 'Reverse Sale' : 'Delete Sale',
                    icon: Icon(
                      inv['posted_at'] != null ? Icons.undo_rounded : Icons.delete_outline_rounded,
                      size: 18,
                      color: AppColors.danger,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    onPressed: () => _confirmDeleteOrReverseInvoice(inv),
                  ),
                ],
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            customer,
            style: AppTypography.section.copyWith(fontSize: 15.5, color: skin.ink),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr,
                style: AppTypography.caption.copyWith(color: skin.muted),
              ),
              AmountText(amount: grandTotal),
            ],
          ),
        ],
      ),
    );
  }
}

class _InvoiceSummaryTile extends StatelessWidget {
  final String label;
  final num amount;
  final Color color;

  const _InvoiceSummaryTile({
    required this.label,
    required this.amount,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.caption.copyWith(color: skin.muted, fontSize: 10.5)),
          const SizedBox(height: 2),
          AmountText(
            amount: amount,
            color: color,
            style: AppTypography.numberInline.copyWith(fontSize: 14, fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }
}
