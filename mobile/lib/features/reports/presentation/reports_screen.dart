import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/domain/auth_models.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/adaptive_layout.dart';
import '../../../core/ui/amount_text.dart';
import '../../../core/ui/error_state.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _salesSummary;
  Map<String, dynamic>? _stockSummary;
  Map<String, dynamic>? _purchaseSummary;

  @override
  void initState() {
    super.initState();
    _fetchReports();
  }

  Future<void> _fetchReports() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final client = ref.read(apiClientProvider);

    final results = await Future.wait([
      client.get(ApiEndpoints.reportSales, fromJson: (d) => d as Map<String, dynamic>),
      client.get(ApiEndpoints.reportStock, fromJson: (d) => d as Map<String, dynamic>),
      client.get(ApiEndpoints.reportPurchases, fromJson: (d) => d as Map<String, dynamic>),
    ]);

    if (!mounted) return;

    final salesRes = results[0];
    final stockRes = results[1];
    final purchRes = results[2];

    Map<String, dynamic>? extract(dynamic raw) {
      if (raw is! Map) return null;
      return raw['data'] is Map
          ? Map<String, dynamic>.from(raw['data'] as Map)
          : Map<String, dynamic>.from(raw);
    }

    if (salesRes.isSuccess || stockRes.isSuccess || purchRes.isSuccess) {
      setState(() {
        _salesSummary = extract(salesRes.dataOrNull);
        _stockSummary = extract(stockRes.dataOrNull);
        _purchaseSummary = extract(purchRes.dataOrNull);
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load report analytics';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (previous?.activeCompany?.id != next.activeCompany?.id ||
          previous?.activeBranch?.id != next.activeBranch?.id ||
          previous?.activeFinancialYear?.id != next.activeFinancialYear?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fetchReports();
        });
      }
    });
    final skin = RippleSkin.of(context);
    final totalSales = _salesSummary?['total_sales'] as num? ?? 0;
    final totalInvoices =
        _salesSummary?['total_invoices'] as num? ?? _salesSummary?['invoice_count'] as num? ?? 0;
    final totalStockValuation = _stockSummary?['total_valuation'] as num? ?? 0;
    final totalItems =
        _stockSummary?['total_items'] as num? ?? _stockSummary?['item_count'] as num? ?? 0;
    final totalPurchases = _purchaseSummary?['total_purchases'] as num? ?? 0;
    final totalBills = _purchaseSummary?['total_bills'] as num? ??
        _purchaseSummary?['purchase_count'] as num? ?? 0;

    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: AppBar(
        title: const Text('Reports & Statements'),
        actions: [
          IconButton(
            tooltip: 'Refresh Reports',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetchReports,
          ),
        ],
      ),
      body: AdaptivePageConstraint(
        maxWidth: 1120,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null && _salesSummary == null && _stockSummary == null
                ? ErrorState(message: _errorMessage ?? 'An error occurred', onRetry: _fetchReports)
                : RefreshIndicator(
                    onRefresh: _fetchReports,
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final cards = [
                          _ReportSectionCard(
                            title: 'Sales Performance',
                            subtitle: 'B2B / B2C Tax Invoices & Collections',
                            icon: Icons.trending_up_rounded,
                            accent: skin.primary,
                            primaryLabel: 'Total Invoiced Revenue',
                            primaryValue: AmountText(amount: totalSales, color: skin.primary),
                            secondaryLabel: 'Total Invoices Count',
                            secondaryValue: '$totalInvoices Bills',
                          ),
                          _ReportSectionCard(
                            title: 'Procurement Summary',
                            subtitle: 'Vendor Bills & Inward Supply',
                            icon: Icons.shopping_bag_rounded,
                            accent: AppColors.rippleSky,
                            primaryLabel: 'Total Inward Purchases',
                            primaryValue: AmountText(amount: totalPurchases, color: AppColors.rippleSky),
                            secondaryLabel: 'Purchase Bills Recorded',
                            secondaryValue: '$totalBills Bills',
                          ),
                          _ReportSectionCard(
                            title: 'Inventory Valuation',
                            subtitle: 'Active Warehouse Stock on Hand',
                            icon: Icons.inventory_2_rounded,
                            accent: AppColors.success,
                            primaryLabel: 'Current Stock Valuation',
                            primaryValue: AmountText(amount: totalStockValuation, color: AppColors.success),
                            secondaryLabel: 'Tracked SKU Items',
                            secondaryValue: '$totalItems Products',
                          ),
                        ];

                        if (constraints.maxWidth < 720) {
                          return ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: cards.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 14),
                            itemBuilder: (_, idx) => cards[idx],
                          );
                        }

                        const gap = 14.0;
                        final tileW = (constraints.maxWidth - 32 - gap) / 2;
                        return SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          child: Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: cards
                                .map((c) => SizedBox(width: tileW, child: c))
                                .toList(),
                          ),
                        );
                      },
                    ),
                  ),
      ),
    );
  }
}

class _ReportSectionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final String primaryLabel;
  final Widget primaryValue;
  final String secondaryLabel;
  final String secondaryValue;

  const _ReportSectionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.primaryLabel,
    required this.primaryValue,
    required this.secondaryLabel,
    required this.secondaryValue,
  });

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTypography.section.copyWith(color: skin.ink)),
                    Text(subtitle, style: AppTypography.caption.copyWith(color: skin.muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(primaryLabel, style: AppTypography.body.copyWith(color: skin.ink)),
              primaryValue,
            ],
          ),
          Divider(height: 22, color: skin.hairline),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(secondaryLabel, style: AppTypography.caption.copyWith(color: skin.muted)),
              Text(secondaryValue, style: AppTypography.label.copyWith(color: skin.ink)),
            ],
          ),
        ],
      ),
    );
  }
}
