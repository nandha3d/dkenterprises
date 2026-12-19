import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'amount_text.dart';

/// Actionable business intelligence card for the Admin Dashboard:
/// - Swipeable Top Selling 2-card carousel
/// - Swipeable Seasonal Pulse 2-card carousel
/// - Where to Cut Cost insights
class BusinessInsightsCard extends StatefulWidget {
  final Map<String, dynamic>? insights;
  final RippleSkin skin;
  final bool isDark;
  final bool isLoading;

  const BusinessInsightsCard({
    super.key,
    required this.insights,
    required this.skin,
    required this.isDark,
    this.isLoading = false,
  });

  @override
  State<BusinessInsightsCard> createState() => _BusinessInsightsCardState();
}

enum _InsightTab {
  overview('Overview', Icons.auto_awesome_rounded),
  topSelling('Top Selling', Icons.trending_up_rounded),
  seasonal('Seasonal', Icons.waves_rounded),
  cutCosts('Cut Costs', Icons.savings_outlined);

  const _InsightTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _BusinessInsightsCardState extends State<BusinessInsightsCard> {
  _InsightTab _selectedTab = _InsightTab.overview;
  int _topPage = 0;
  int _seasonalPage = 0;

  @override
  Widget build(BuildContext context) {
    final insights = widget.insights;
    if (insights == null) {
      if (!widget.isLoading) {
        return const SizedBox.shrink();
      }
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: widget.skin.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: widget.skin.hairline),
        ),
        child: const Row(
          children: [
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 12),
            Text('Analyzing product & cost intelligence...'),
          ],
        ),
      );
    }

    final summary = insights['summary'] is Map
        ? Map<String, dynamic>.from(insights['summary'] as Map)
        : <String, dynamic>{};
    final topSelling = _asMapList(insights['top_selling_products']);
    final seasonal = _asMapList(insights['seasonal_products']);
    final costCuts = _asMapList(insights['cost_cutting_opportunities']);

    final marginPct = (summary['gross_margin_pct'] as num?)?.toDouble() ?? 0.0;
    final expRatioPct = (summary['expense_ratio_pct'] as num?)?.toDouble() ?? 0.0;
    final activeSkuCount = (summary['active_sku_count'] as num?)?.toInt() ?? topSelling.length;
    final periodLabel = summary['top_selling_period_label']?.toString() ?? 'Last 30d';

    final subtleBg = widget.isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.skin.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: widget.skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.insights_rounded, size: 18, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Business Intelligence & Top Selling',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: widget.skin.ink,
                      ),
                    ),
                    Text(
                      'Top sellers, seasonal demand & cost insights',
                      style: TextStyle(fontSize: 11, color: widget.skin.muted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: widget.skin.hairline),
                ),
                child: Text(
                  periodLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: widget.skin.muted,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Summary Ratio Strip
          Row(
            children: [
              Expanded(
                child: _MetricTile(
                  label: 'Gross Margin',
                  value: '${marginPct.toStringAsFixed(1)}%',
                  color: marginPct >= 20 ? AppColors.brandEmerald : AppColors.brandAmber,
                  skin: widget.skin,
                  subtleBg: subtleBg,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricTile(
                  label: 'Expense Ratio',
                  value: '${expRatioPct.toStringAsFixed(1)}%',
                  color: expRatioPct <= 30 ? AppColors.brandEmerald : AppColors.brandDanger,
                  skin: widget.skin,
                  subtleBg: subtleBg,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricTile(
                  label: 'Active SKUs',
                  value: '$activeSkuCount',
                  color: widget.skin.primary,
                  skin: widget.skin,
                  subtleBg: subtleBg,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Section Selector Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _InsightTab.values.map((tab) {
                final selected = _selectedTab == tab;
                final count = switch (tab) {
                  _InsightTab.overview => null,
                  _InsightTab.topSelling => topSelling.length,
                  _InsightTab.seasonal => seasonal.length,
                  _InsightTab.cutCosts => costCuts.length,
                };
                final chipText = count != null ? '${tab.label} ($count)' : tab.label;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: selected,
                    onSelected: (_) => setState(() => _selectedTab = tab),
                    avatar: Icon(
                      tab.icon,
                      size: 14,
                      color: selected ? Colors.white : widget.skin.muted,
                    ),
                    label: Text(
                      chipText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : widget.skin.ink,
                      ),
                    ),
                    selectedColor: AppColors.primary,
                    backgroundColor: subtleBg,
                    side: BorderSide(color: selected ? AppColors.primary : widget.skin.hairline),
                    showCheckmark: false,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 12),

          // Active Tab Body
          switch (_selectedTab) {
            _InsightTab.overview => _buildOverview(
                topSelling: topSelling,
                seasonal: seasonal,
                costCuts: costCuts,
                subtleBg: subtleBg,
              ),
            _InsightTab.topSelling => _buildTopSellingList(topSelling, subtleBg),
            _InsightTab.seasonal => _buildSeasonalList(seasonal, subtleBg),
            _InsightTab.cutCosts => _buildCostCutsList(costCuts, subtleBg),
          },
        ],
      ),
    );
  }

  Widget _buildOverview({
    required List<Map<String, dynamic>> topSelling,
    required List<Map<String, dynamic>> seasonal,
    required List<Map<String, dynamic>> costCuts,
    required Color subtleBg,
  }) {
    final topPageCount = (topSelling.length / 2).ceil();
    final seasonPageCount = (seasonal.length / 2).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top Selling Swipeable 2-Card Row
        _SectionHeading(
          title: 'Top Selling Items',
          actionLabel: topSelling.isNotEmpty ? 'See all (${topSelling.length})' : null,
          onAction: () => setState(() => _selectedTab = _InsightTab.topSelling),
          skin: widget.skin,
        ),
        const SizedBox(height: 8),
        if (topSelling.isEmpty)
          _EmptyHint(text: 'No billed product velocity recorded yet for this window.', skin: widget.skin, subtleBg: subtleBg)
        else ...[
          SizedBox(
            height: 112,
            child: PageView.builder(
              itemCount: topPageCount,
              onPageChanged: (p) => setState(() => _topPage = p),
              itemBuilder: (_, pageIdx) {
                final firstIdx = pageIdx * 2;
                final secondIdx = firstIdx + 1;
                return Row(
                  children: [
                    Expanded(
                      child: _TopSellingPairCard(
                        rank: firstIdx + 1,
                        item: topSelling[firstIdx],
                        skin: widget.skin,
                        subtleBg: subtleBg,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: secondIdx < topSelling.length
                          ? _TopSellingPairCard(
                              rank: secondIdx + 1,
                              item: topSelling[secondIdx],
                              skin: widget.skin,
                              subtleBg: subtleBg,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                );
              },
            ),
          ),
          if (topPageCount > 1) ...[
            const SizedBox(height: 6),
            _CarouselDots(count: topPageCount, active: _topPage.clamp(0, topPageCount - 1), color: AppColors.brandEmerald),
          ],
        ],

        const SizedBox(height: 14),

        // Seasonal Pulse Swipeable 2-Card Row
        _SectionHeading(
          title: 'Seasonal Pulse',
          actionLabel: seasonal.isNotEmpty ? 'See all (${seasonal.length})' : null,
          onAction: () => setState(() => _selectedTab = _InsightTab.seasonal),
          skin: widget.skin,
        ),
        const SizedBox(height: 8),
        if (seasonal.isEmpty)
          _EmptyHint(text: 'Needs multi-week history to surface seasonal spikes.', skin: widget.skin, subtleBg: subtleBg)
        else ...[
          SizedBox(
            height: 98,
            child: PageView.builder(
              itemCount: seasonPageCount,
              onPageChanged: (p) => setState(() => _seasonalPage = p),
              itemBuilder: (_, pageIdx) {
                final firstIdx = pageIdx * 2;
                final secondIdx = firstIdx + 1;
                return Row(
                  children: [
                    Expanded(
                      child: _SeasonalPairCard(
                        item: seasonal[firstIdx],
                        skin: widget.skin,
                        subtleBg: subtleBg,
                        onTap: () => setState(() => _selectedTab = _InsightTab.seasonal),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: secondIdx < seasonal.length
                          ? _SeasonalPairCard(
                              item: seasonal[secondIdx],
                              skin: widget.skin,
                              subtleBg: subtleBg,
                              onTap: () => setState(() => _selectedTab = _InsightTab.seasonal),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                );
              },
            ),
          ),
          if (seasonPageCount > 1) ...[
            const SizedBox(height: 6),
            _CarouselDots(count: seasonPageCount, active: _seasonalPage.clamp(0, seasonPageCount - 1), color: AppColors.brandSky),
          ],
        ],

        // Where to Cut Cost Highlight
        if (costCuts.isNotEmpty) ...[
          const SizedBox(height: 14),
          _SectionHeading(
            title: 'Where to Cut Cost',
            actionLabel: 'Details',
            onAction: () => setState(() => _selectedTab = _InsightTab.cutCosts),
            skin: widget.skin,
          ),
          const SizedBox(height: 6),
          _CostCutRow(item: costCuts.first, skin: widget.skin, subtleBg: subtleBg),
        ],
      ],
    );
  }

  Widget _buildTopSellingList(List<Map<String, dynamic>> items, Color subtleBg) {
    if (items.isEmpty) {
      return _EmptyHint(text: 'No product sales recorded in this period yet.', skin: widget.skin, subtleBg: subtleBg);
    }
    return Column(
      children: items
          .asMap()
          .entries
          .map((entry) => _TopSellingRow(
                rank: entry.key + 1,
                item: entry.value,
                skin: widget.skin,
                subtleBg: subtleBg,
              ))
          .toList(),
    );
  }

  Widget _buildSeasonalList(List<Map<String, dynamic>> items, Color subtleBg) {
    if (items.isEmpty) {
      return _EmptyHint(text: 'Needs sales activity across multiple periods to detect seasonality.', skin: widget.skin, subtleBg: subtleBg);
    }
    return Column(
      children: items.map((item) {
        final name = item['name']?.toString() ?? 'Item';
        final tag = item['season_tag']?.toString() ?? 'Steady';
        final peakMonth = item['peak_month']?.toString() ?? '';
        final direction = item['direction']?.toString() ?? 'flat';
        final currQty = _fmtQty(item['current_qty']);
        final prevQty = _fmtQty(item['prior_qty']);
        final badgeColor = switch (direction) {
          'up' => AppColors.brandEmerald,
          'down' => AppColors.brandDanger,
          'seasonal' => AppColors.brandSky,
          _ => widget.skin.muted,
        };
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: widget.skin.hairline),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: widget.skin.ink)),
                    const SizedBox(height: 2),
                    Text(
                      'Now: $currQty vs Prior: $prevQty • Peak: $peakMonth',
                      style: TextStyle(fontSize: 10.5, color: widget.skin.muted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _signedPct(item['trend_pct']),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: badgeColor),
                  ),
                  Text(
                    tag,
                    style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: badgeColor),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildCostCutsList(List<Map<String, dynamic>> items, Color subtleBg) {
    if (items.isEmpty) {
      return _EmptyHint(text: 'No major expense concentration or margin leaks detected yet.', skin: widget.skin, subtleBg: subtleBg);
    }
    return Column(
      children: items.map((item) => _CostCutRow(item: item, skin: widget.skin, subtleBg: subtleBg)).toList(),
    );
  }

  static List<Map<String, dynamic>> _asMapList(dynamic raw) {
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  static String _fmtQty(dynamic v) {
    final d = (v as num?)?.toDouble() ?? 0.0;
    return d % 1 == 0 ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  static String _signedPct(dynamic v) {
    final d = (v as num?)?.toDouble() ?? 0.0;
    final prefix = d > 0 ? '+' : '';
    return '$prefix${d.toStringAsFixed(0)}%';
  }
}

class _TopSellingPairCard extends StatelessWidget {
  final int rank;
  final Map<String, dynamic> item;
  final RippleSkin skin;
  final Color subtleBg;

  const _TopSellingPairCard({
    required this.rank,
    required this.item,
    required this.skin,
    required this.subtleBg,
  });

  @override
  Widget build(BuildContext context) {
    final name = item['name']?.toString() ?? 'Product';
    final qty = _BusinessInsightsCardState._fmtQty(item['qty_sold']);
    final rev = (item['revenue'] as num?)?.toDouble() ?? 0.0;
    final share = (item['revenue_share_pct'] as num?)?.toDouble() ?? 0.0;
    final accent = rank == 1 ? AppColors.brandEmerald : AppColors.primary;

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: subtleBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '#$rank',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: accent),
                ),
              ),
              const Spacer(),
              Text(
                '${share.toStringAsFixed(0)}% sales',
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: accent),
              ),
            ],
          ),
          Text(
            name,
            style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: skin.ink),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '$qty sold',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: skin.muted),
              ),
              Flexible(
                child: Text(
                  AmountText.format(rev),
                  style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w900, color: skin.ink),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SeasonalPairCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final RippleSkin skin;
  final Color subtleBg;
  final VoidCallback onTap;

  const _SeasonalPairCard({
    required this.item,
    required this.skin,
    required this.subtleBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final name = item['name']?.toString() ?? 'Item';
    final tag = item['season_tag']?.toString() ?? 'Steady';
    final direction = item['direction']?.toString() ?? 'flat';
    final accent = switch (direction) {
      'up' => AppColors.brandEmerald,
      'down' => AppColors.brandDanger,
      'seasonal' => AppColors.brandSky,
      _ => AppColors.brandSky,
    };

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: subtleBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.waves_rounded, size: 13, color: accent),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Seasonal Pulse',
                    style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: accent),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Text(
              name,
              style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: skin.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '$tag (${_BusinessInsightsCardState._signedPct(item['trend_pct'])})',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: skin.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _CarouselDots extends StatelessWidget {
  final int count;
  final int active;
  final Color color;

  const _CarouselDots({required this.count, required this.active, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        count,
        (idx) => AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 2.5),
          width: idx == active ? 16 : 6,
          height: 5,
          decoration: BoxDecoration(
            color: idx == active ? color : color.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final RippleSkin skin;
  final Color subtleBg;

  const _MetricTile({
    required this.label,
    required this.value,
    required this.color,
    required this.skin,
    required this.subtleBg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: subtleBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10, color: skin.muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final RippleSkin skin;

  const _SectionHeading({
    required this.title,
    this.actionLabel,
    this.onAction,
    required this.skin,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: skin.ink)),
        if (actionLabel != null && onAction != null)
          InkWell(
            onTap: onAction,
            child: Text(
              actionLabel!,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary),
            ),
          ),
      ],
    );
  }
}

class _TopSellingRow extends StatelessWidget {
  final int rank;
  final Map<String, dynamic> item;
  final RippleSkin skin;
  final Color subtleBg;

  const _TopSellingRow({
    required this.rank,
    required this.item,
    required this.skin,
    required this.subtleBg,
  });

  @override
  Widget build(BuildContext context) {
    final name = item['name']?.toString() ?? 'Product';
    final qty = _BusinessInsightsCardState._fmtQty(item['qty_sold']);
    final rev = (item['revenue'] as num?)?.toDouble() ?? 0.0;
    final share = (item['revenue_share_pct'] as num?)?.toDouble() ?? 0.0;
    final stock = _BusinessInsightsCardState._fmtQty(item['stock_qty']);
    final margin = (item['margin_pct'] as num?)?.toDouble() ?? 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: subtleBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: skin.hairline),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: (rank == 1 ? AppColors.brandEmerald : AppColors.primary).withValues(alpha: 0.14),
            child: Text(
              '#$rank',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: rank == 1 ? AppColors.brandEmerald : AppColors.primary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: skin.ink),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '$qty sold • $stock left • ${margin.toStringAsFixed(0)}% margin',
                  style: TextStyle(fontSize: 10.5, color: skin.muted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                AmountText.format(rev),
                style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: skin.ink),
              ),
              Text(
                '${share.toStringAsFixed(0)}% of sales',
                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.brandEmerald),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CostCutRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final RippleSkin skin;
  final Color subtleBg;

  const _CostCutRow({required this.item, required this.skin, required this.subtleBg});

  @override
  Widget build(BuildContext context) {
    final title = item['title']?.toString() ?? 'Expense';
    final amount = (item['amount'] as num?)?.toDouble() ?? 0.0;
    final advice = item['advice']?.toString() ?? '';
    final severity = item['severity']?.toString() ?? 'medium';
    final badgeCol = severity == 'high' ? AppColors.brandDanger : AppColors.brandAmber;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: subtleBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: badgeCol.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: skin.ink)),
              ),
              Text(
                AmountText.format(amount),
                style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: badgeCol),
              ),
            ],
          ),
          if (advice.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(advice, style: TextStyle(fontSize: 11, color: skin.muted)),
          ],
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final String text;
  final RippleSkin skin;
  final Color subtleBg;

  const _EmptyHint({required this.text, required this.skin, required this.subtleBg});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: subtleBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: skin.hairline),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, color: skin.muted),
      ),
    );
  }
}
