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

class PurchaseBillsScreen extends ConsumerStatefulWidget {
  const PurchaseBillsScreen({super.key});

  @override
  ConsumerState<PurchaseBillsScreen> createState() => _PurchaseBillsScreenState();
}

class _PurchaseBillsScreenState extends ConsumerState<PurchaseBillsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _isLoading = true;
  String? _errorMessage;
  String _statusFilter = 'all';
  List<Map<String, dynamic>> _purchases = [];

  @override
  void initState() {
    super.initState();
    _fetchPurchases();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchPurchases() async {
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
    final cacheKey = 'purchases_c${companyId}_b${branchId}_fy$fyId';

    final cached = await db.getCache(cacheKey);
    if (cached != null && cached is List) {
      setState(() {
        _purchases = cached.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      });
    } else {
      setState(() => _purchases = []);
    }

    final result = await client.get(
      ApiEndpoints.purchases,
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
        _purchases = list;
        _isLoading = false;
      });
    } else {
      if (_purchases.isEmpty) {
        setState(() {
          _isLoading = false;
          _errorMessage = result.failureOrNull?.message ?? 'Failed to load purchase bills';
        });
      } else {
        setState(() => _isLoading = false);
      }
    }
  }

  List<Map<String, dynamic>> get _filteredPurchases {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _purchases.where((p) {
      final refNo = (p['reference_no'] ?? '').toString().toLowerCase();
      final supplier = (p['supplier'] is Map
              ? (p['supplier']['name'] ?? '')
              : (p['supplier_name'] ?? ''))
          .toString()
          .toLowerCase();
      final grandTotal = num.tryParse(p['grand_total']?.toString() ?? '0') ?? 0;
      final paidAmount = num.tryParse(p['paid_amount']?.toString() ?? '0') ?? 0;
      final isSettled = paidAmount >= grandTotal && grandTotal > 0;

      if (_statusFilter == 'settled' && !isSettled) return false;
      if (_statusFilter == 'due' && isSettled) return false;
      if (q.isEmpty) return true;
      return refNo.contains(q) || supplier.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (previous?.activeCompany?.id != next.activeCompany?.id ||
          previous?.activeBranch?.id != next.activeBranch?.id ||
          previous?.activeFinancialYear?.id != next.activeFinancialYear?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fetchPurchases();
        });
      }
    });
    final skin = RippleSkin.of(context);
    final totalPurchases = _purchases.fold<num>(
      0,
      (s, p) => s + (num.tryParse(p['grand_total']?.toString() ?? '0') ?? 0),
    );
    final totalPaid = _purchases.fold<num>(
      0,
      (s, p) => s + (num.tryParse(p['paid_amount']?.toString() ?? '0') ?? 0),
    );
    final totalPayable = (totalPurchases - totalPaid).clamp(0, double.infinity);
    final filtered = _filteredPurchases;

    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: AppBar(
        title: const Text('Purchase Bills & GRN'),
        actions: [
          IconButton(
            tooltip: 'Suppliers Directory',
            icon: const Icon(Icons.storefront_rounded),
            onPressed: () => context.push('/suppliers'),
          ),
          IconButton(
            tooltip: 'Refresh Bills',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetchPurchases,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: skin.primary,
        foregroundColor: Colors.white,
        onPressed: () => context.push('/operations/quick-purchase'),
        icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
        label: const Text('Quick Purchase', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AdaptivePageConstraint(
        maxWidth: 1120,
        child: _isLoading && _purchases.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null && _purchases.isEmpty
                ? ErrorState(message: _errorMessage ?? 'An error occurred', onRetry: _fetchPurchases)
                : _purchases.isEmpty
                    ? const EmptyState(
                        title: 'No Purchase Bills',
                        message: 'No inward procurement bills recorded for this company yet.',
                        icon: Icons.shopping_bag_outlined,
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
                                      child: _PurchaseStatCard(
                                        label: 'Total Bills',
                                        amount: totalPurchases,
                                        color: skin.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _PurchaseStatCard(
                                        label: 'Paid',
                                        amount: totalPaid,
                                        color: AppColors.success,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _PurchaseStatCard(
                                        label: 'Payable Due',
                                        amount: totalPayable,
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
                                    hintText: 'Search bill no or supplier...',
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
                                        label: Text('All (${_purchases.length})'),
                                        selected: _statusFilter == 'all',
                                        onSelected: (_) => setState(() => _statusFilter = 'all'),
                                      ),
                                      ChoiceChip(
                                        label: const Text('Settled'),
                                        selected: _statusFilter == 'settled',
                                        onSelected: (_) => setState(() => _statusFilter = 'settled'),
                                      ),
                                      ChoiceChip(
                                        label: const Text('Payable Due'),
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
                              onRefresh: _fetchPurchases,
                              child: LayoutBuilder(
                                builder: (ctx, constraints) {
                                  if (constraints.maxWidth < 700) {
                                    return ListView.separated(
                                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                                      itemCount: filtered.length,
                                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                                      itemBuilder: (_, idx) => _buildPurchaseCard(filtered[idx], skin),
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
                                    itemBuilder: (_, idx) => _buildPurchaseCard(filtered[idx], skin),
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

  Widget _buildPurchaseCard(Map<String, dynamic> p, RippleSkin skin) {
    final refNo = p['reference_no']?.toString() ?? '#PUR-${p['id']}';
    final supplier = p['supplier'] is Map
        ? (p['supplier']['name']?.toString() ?? 'Supplier')
        : p['supplier_name']?.toString() ?? 'Supplier';
    final grandTotal = num.tryParse(p['grand_total']?.toString() ?? '0') ?? 0;
    final paidAmount = num.tryParse(p['paid_amount']?.toString() ?? '0') ?? 0;
    final dateStr = p['date']?.toString() ?? '';
    final isSettled = paidAmount >= grandTotal && grandTotal > 0;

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
              StatusChip(
                status: isSettled ? DocumentStatus.paid : DocumentStatus.pending,
                customLabel: isSettled ? 'Settled' : 'Payable Due',
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            supplier,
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

class _PurchaseStatCard extends StatelessWidget {
  final String label;
  final num amount;
  final Color color;

  const _PurchaseStatCard({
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
