import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/domain/auth_models.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_result.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/adaptive_layout.dart';
import '../../../core/ui/amount_text.dart';

/// Suppliers & Vendor Payables Directory (`/suppliers`)
/// Supports instant search, vendor category filters, KPI totals, and 1-tap vendor payments.
class SuppliersScreen extends ConsumerStatefulWidget {
  const SuppliersScreen({super.key});

  @override
  ConsumerState<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends ConsumerState<SuppliersScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _isLoading = true;
  String? _error;
  String _filterMode = 'all'; // 'all', 'regular', 'gst'
  List<Map<String, dynamic>> _suppliers = [];

  @override
  void initState() {
    super.initState();
    _loadSuppliers();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSuppliers() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final db = ref.read(localDatabaseProvider);
    final api = ref.read(apiClientProvider);
    final authState = ref.read(authNotifierProvider);
    final companyId = authState.activeCompany?.id ?? 0;
    final branchId = authState.activeBranch?.id ?? 0;
    final cacheKey = 'suppliers_c${companyId}_b$branchId';
    final cached = await db.getCache(cacheKey);
    if (cached is List && _suppliers.isEmpty && mounted) {
      setState(() {
        _suppliers = cached
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _isLoading = false;
      });
    }

    final res = await api.get<List<Map<String, dynamic>>>(
      ApiEndpoints.suppliers,
      queryParameters: const {'per_page': 100},
      fromJson: (json) {
        final raw = (json is Map && json['data'] != null) ? json['data'] : json;
        if (raw is List) {
          return raw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        return [];
      },
    );

    if (res is ApiSuccess<List<Map<String, dynamic>>>) {
      await db.saveCache(cacheKey, res.data);
      if (mounted) {
        setState(() {
          _suppliers = res.data;
          _isLoading = false;
        });
      }
      return;
    }

    // Fallback to regular vendors list if main directory endpoint failed offline
    final regularRes = await api.get<List<Map<String, dynamic>>>(
      ApiEndpoints.purchasesRegularVendors,
      fromJson: (json) {
        final raw = (json is Map && json['data'] != null) ? json['data'] : json;
        if (raw is List) {
          return raw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        return [];
      },
    );

    if (!mounted) return;
    if (regularRes.isSuccess) {
      setState(() {
        _suppliers = regularRes.dataOrNull ?? [];
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
        if (_suppliers.isEmpty) {
          _error = res.failureOrNull?.message ?? 'Failed to load suppliers';
        }
      });
    }
  }

  List<Map<String, dynamic>> get _filteredSuppliers {
    final query = _searchCtrl.text.trim().toLowerCase();
    return _suppliers.where((s) {
      final name = (s['name'] ?? '').toString().toLowerCase();
      final company = (s['company_name'] ?? '').toString().toLowerCase();
      final phone = (s['phone_number'] ?? s['phone'] ?? '').toString().toLowerCase();
      final gst = (s['vat_number'] ?? s['gstin'] ?? '').toString().trim();
      final isRegular = s['is_regular_vendor'] == true || s['is_regular_vendor'] == 1;

      if (_filterMode == 'regular' && !isRegular) return false;
      if (_filterMode == 'gst' && gst.isEmpty) return false;
      if (query.isEmpty) return true;
      return name.contains(query) || company.contains(query) || phone.contains(query);
    }).toList();
  }

  Future<void> _showPaySupplierSheet(Map<String, dynamic> supplier) async {
    final skin = RippleSkin.of(context);
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String method = 'Cash';
    bool isSubmitting = false;

    final supplierId = int.tryParse((supplier['id'] ?? '').toString()) ?? 0;
    final supplierName = (supplier['name'] ?? 'Supplier').toString();
    if (supplierId <= 0) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            decoration: BoxDecoration(
              color: skin.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: skin.hairline)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: skin.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.outbox_rounded, color: skin.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pay Supplier',
                            style: AppTypography.section.copyWith(color: skin.ink),
                          ),
                          Text(
                            supplierName,
                            style: AppTypography.caption.copyWith(color: skin.muted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Settlement Amount (₹)',
                    prefixIcon: const Icon(Icons.currency_rupee_rounded),
                    filled: true,
                    fillColor: skin.canvas,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: ['Cash', 'UPI / GPay', 'Bank NEFT'].map((m) {
                    final selected = method == m;
                    return ChoiceChip(
                      label: Text(m),
                      selected: selected,
                      onSelected: (_) => setSheetState(() => method = m),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: InputDecoration(
                    labelText: 'Reference / Remarks (Optional)',
                    prefixIcon: const Icon(Icons.notes_rounded),
                    filled: true,
                    fillColor: skin.canvas,
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                          if (amt <= 0) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('Enter a valid amount above ₹0')),
                            );
                            return;
                          }
                          setSheetState(() => isSubmitting = true);
                          final payload = {
                            'amount': amt,
                            'paying_method': method,
                            'note': noteCtrl.text.trim().isEmpty
                                ? 'Payment to $supplierName'
                                : noteCtrl.text.trim(),
                          };
                          final res = await ref.read(apiClientProvider).post<dynamic>(
                                ApiEndpoints.supplierPay(supplierId),
                                data: payload,
                                fromJson: (j) => j,
                              );
                          if (!ctx.mounted) return;
                          setSheetState(() => isSubmitting = false);
                          if (res is ApiSuccess) {
                            Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Paid ${AmountText.format(amt)} to $supplierName ($method)',
                                  ),
                                  backgroundColor: AppColors.success,
                                ),
                              );
                              _loadSuppliers();
                            }
                          } else {
                            final mutId =
                                'spay_${supplierId}_${DateTime.now().millisecondsSinceEpoch}';
                            await ref.read(localDatabaseProvider).queueMutation(
                                  id: mutId,
                                  method: 'POST',
                                  endpoint: ApiEndpoints.supplierPay(supplierId),
                                  payload: payload,
                                  idempotencyKey: mutId,
                                );
                            await ref.read(syncWorkerProvider).refreshPendingCount();
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Saved offline — ${AmountText.format(amt)} payment queued for sync',
                                  ),
                                  backgroundColor: AppColors.warning,
                                ),
                              );
                            }
                          }
                        },
                  icon: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_rounded),
                  label: Text(isSubmitting ? 'Posting Voucher...' : 'Post Payment Voucher'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (previous?.activeCompany?.id != next.activeCompany?.id ||
          previous?.activeBranch?.id != next.activeBranch?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() => _suppliers = []);
            _loadSuppliers();
          }
        });
      }
    });
    final skin = RippleSkin.of(context);
    final filtered = _filteredSuppliers;
    final regularCount = _suppliers
        .where((s) => s['is_regular_vendor'] == true || s['is_regular_vendor'] == 1)
        .length;
    final payableTotal = _suppliers.fold<double>(
      0,
      (sum, s) => sum + (double.tryParse((s['due_amount'] ?? s['balance'] ?? 0).toString()) ?? 0),
    );

    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: AppBar(
        title: const Text('Suppliers Directory'),
        actions: [
          IconButton(
            tooltip: 'Quick Purchase Bill',
            icon: const Icon(Icons.add_shopping_cart_rounded),
            onPressed: () => context.push('/operations/quick-purchase'),
          ),
          IconButton(
            tooltip: 'Refresh Suppliers',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadSuppliers,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: skin.primary,
        foregroundColor: Colors.white,
        onPressed: () => context.push('/operations/quick-purchase'),
        icon: const Icon(Icons.receipt_long_rounded, size: 18),
        label: const Text('Quick Purchase', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AdaptivePageConstraint(
        maxWidth: 1120,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _VendorStatPill(
                          label: 'Vendors',
                          value: '${_suppliers.length}',
                          icon: Icons.storefront_rounded,
                          color: skin.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _VendorStatPill(
                          label: 'Regular',
                          value: '$regularCount',
                          icon: Icons.verified_rounded,
                          color: AppColors.success,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _VendorStatPill(
                          label: 'Open Payable',
                          value: AmountText.format(payableTotal),
                          icon: Icons.account_balance_wallet_rounded,
                          color: AppColors.warning,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search supplier, shop or phone...',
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
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('All Vendors'),
                          selected: _filterMode == 'all',
                          onSelected: (_) => setState(() => _filterMode = 'all'),
                        ),
                        ChoiceChip(
                          label: const Text('Regular'),
                          selected: _filterMode == 'regular',
                          onSelected: (_) => setState(() => _filterMode = 'regular'),
                        ),
                        ChoiceChip(
                          label: const Text('With GSTIN'),
                          selected: _filterMode == 'gst',
                          onSelected: (_) => setState(() => _filterMode = 'gst'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null && filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.cloud_off_rounded, size: 42, color: skin.muted),
                                const SizedBox(height: 10),
                                Text(_error!, textAlign: TextAlign.center),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _loadSuppliers,
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : filtered.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.storefront_outlined, size: 48, color: skin.muted),
                                    const SizedBox(height: 10),
                                    Text(
                                      'No suppliers matched',
                                      style: AppTypography.section.copyWith(color: skin.ink),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Record a Quick Purchase bill to auto-register vendors here.',
                                      textAlign: TextAlign.center,
                                      style: AppTypography.caption.copyWith(color: skin.muted),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : RefreshIndicator(
                              onRefresh: _loadSuppliers,
                              child: LayoutBuilder(
                                builder: (ctx, constraints) {
                                  final isTablet = constraints.maxWidth >= 680;
                                  if (!isTablet) {
                                    return ListView.separated(
                                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                                      itemCount: filtered.length,
                                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                                      itemBuilder: (_, idx) => _buildVendorCard(filtered[idx], skin),
                                    );
                                  }
                                  return GridView.builder(
                                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 2,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                      mainAxisExtent: 136,
                                    ),
                                    itemCount: filtered.length,
                                    itemBuilder: (_, idx) => _buildVendorCard(filtered[idx], skin),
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

  Widget _buildVendorCard(Map<String, dynamic> supplier, RippleSkin skin) {
    final name = (supplier['name'] ?? 'Supplier').toString();
    final companyName = (supplier['company_name'] ?? '').toString().trim();
    final phone = (supplier['phone_number'] ?? supplier['phone'] ?? '').toString().trim();
    final gst = (supplier['vat_number'] ?? supplier['gstin'] ?? '').toString().trim();
    final due = double.tryParse((supplier['due_amount'] ?? supplier['balance'] ?? 0).toString()) ?? 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: skin.hairline),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: skin.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Center(
              child: Text(
                name.isEmpty ? 'S' : name.substring(0, 1).toUpperCase(),
                style: AppTypography.section.copyWith(color: skin.primary),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  name,
                  style: AppTypography.label.copyWith(color: skin.ink, fontSize: 14),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (companyName.isNotEmpty) companyName,
                    if (phone.isNotEmpty) phone,
                    if (gst.isNotEmpty) 'GST: $gst',
                  ].join(' • ').ifEmpty('Active Vendor Account'),
                  style: AppTypography.caption.copyWith(color: skin.muted, fontSize: 11.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (due > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Due: ${AmountText.format(due)}',
                    style: AppTypography.numberInline.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.warning,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonalIcon(
            onPressed: () => _showPaySupplierSheet(supplier),
            icon: const Icon(Icons.payments_rounded, size: 16),
            label: const Text('Pay'),
          ),
        ],
      ),
    );
  }
}

class _VendorStatPill extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _VendorStatPill({
    required this.label,
    required this.value,
    required this.icon,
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
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTypography.caption.copyWith(fontSize: 10.5, color: skin.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  value,
                  style: AppTypography.numberInline.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: skin.ink,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
