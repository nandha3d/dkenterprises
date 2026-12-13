import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../theme/app_colors.dart';

final NumberFormat _grpInrCompact = NumberFormat.compactCurrency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 1,
);

final NumberFormat _grpInrExact = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

double _toDouble(dynamic raw) => double.tryParse(raw?.toString() ?? '0') ?? 0.0;
int _toInt(dynamic raw) => int.tryParse(raw?.toString() ?? '0') ?? 0;

/// 1. Group Daily Revenue, Collected vs Due Stacked Bar Chart with 7D / 14D / 30D filter.
class GroupDailyTrendChartCard extends StatefulWidget {
  final List<Map<String, dynamic>> series;
  final int selectedDays;
  final ValueChanged<int> onDaysChanged;
  final bool isDark;
  final Color cardBg;
  final Color borderCol;
  final Color textCol;
  final Color mutedCol;

  const GroupDailyTrendChartCard({
    super.key,
    required this.series,
    required this.selectedDays,
    required this.onDaysChanged,
    required this.isDark,
    required this.cardBg,
    required this.borderCol,
    required this.textCol,
    required this.mutedCol,
  });

  @override
  State<GroupDailyTrendChartCard> createState() => _GroupDailyTrendChartCardState();
}

class _GroupDailyTrendChartCardState extends State<GroupDailyTrendChartCard> {
  int? _selectedIdx;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollToLatest();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        _scrollController.jumpTo(maxExtent);
      }
    });
  }

  @override
  void didUpdateWidget(covariant GroupDailyTrendChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIdx != null && _selectedIdx! >= widget.series.length) {
      _selectedIdx = widget.series.isEmpty ? null : widget.series.length - 1;
    }
    if (oldWidget.selectedDays != widget.selectedDays ||
        oldWidget.series.length != widget.series.length) {
      _selectedIdx = widget.series.isEmpty ? null : widget.series.length - 1;
      _scrollToLatest();
    }
  }

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    final activeIdx = series.isEmpty
        ? null
        : (_selectedIdx != null && _selectedIdx! < series.length ? _selectedIdx! : series.length - 1);

    double maxVal = 0.0;
    double sumTotal = 0.0;
    double sumCollected = 0.0;
    double sumDue = 0.0;
    for (final row in series) {
      final t = _toDouble(row['total']);
      final c = _toDouble(row['collected']);
      final d = _toDouble(row['due']);
      sumTotal += t;
      sumCollected += c;
      sumDue += d;
      if (t > maxVal) maxVal = t;
    }
    if (maxVal <= 0) maxVal = 1.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: widget.borderCol, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: widget.isDark ? 0.22 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFF4F46E5).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.bar_chart_rounded, size: 18, color: Color(0xFF4F46E5)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Whole Group Sales & Cashflow Trend',
                      style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: widget.textCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Daily consolidated revenue, collections & dues across all companies',
                      style: GoogleFonts.inter(fontSize: 10.5, color: widget.mutedCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Wrap(
                spacing: 4,
                children: [
                  for (final d in const [7, 14, 30])
                    InkWell(
                      onTap: () => widget.onDaysChanged(d),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: widget.selectedDays == d
                              ? const Color(0xFF4F46E5)
                              : (widget.isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${d}D',
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: widget.selectedDays == d ? Colors.white : widget.mutedCol,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _LegendChip(
                label: 'Total Sales',
                value: _grpInrExact.format(sumTotal),
                color: const Color(0xFF4F46E5),
              ),
              _LegendChip(
                label: 'Collected',
                value: _grpInrExact.format(sumCollected),
                color: AppColors.brandEmerald,
              ),
              _LegendChip(
                label: 'Credit Due',
                value: _grpInrExact.format(sumDue),
                color: const Color(0xFFF59E0B),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (series.isEmpty)
            Container(
              height: 130,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.isDark ? Colors.black12 : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: widget.borderCol),
              ),
              child: Text(
                'No group transactions in the last ${widget.selectedDays} days.',
                style: GoogleFonts.inter(fontSize: 12, color: widget.mutedCol),
              ),
            )
          else ...[
            SizedBox(
              height: 166,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final slotW = series.length > 14 ? 32.0 : 40.0;
                  final contentW = (series.length * slotW).clamp(constraints.maxWidth, 2400.0);
                  return Scrollbar(
                    controller: _scrollController,
                    thumbVisibility: series.length > 7,
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: contentW,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (var i = 0; i < series.length; i++)
                              Expanded(
                                child: _StackedBarColumn(
                                  row: series[i],
                                  maxTotal: maxVal,
                                  isSelected: i == activeIdx,
                                  isDark: widget.isDark,
                                  textCol: widget.textCol,
                                  mutedCol: widget.mutedCol,
                                  onTap: () => setState(() => _selectedIdx = i),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (activeIdx != null) ...[
              const SizedBox(height: 10),
              Builder(builder: (_) {
                final sel = series[activeIdx];
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF4F46E5).withValues(alpha: widget.isDark ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF4F46E5).withValues(alpha: 0.25)),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        '${sel['label'] ?? sel['date']} · ${_toInt(sel['orders_count'])} bills/trips',
                        style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w800, color: widget.textCol),
                      ),
                      Text(
                        'Sales ${_grpInrExact.format(_toDouble(sel['total']))}  |  Paid ${_grpInrExact.format(_toDouble(sel['collected']))}  |  Exp ${_grpInrExact.format(_toDouble(sel['expenses']))}',
                        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: const Color(0xFF4F46E5)),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ],
      ),
    );
  }
}

class _StackedBarColumn extends StatelessWidget {
  final Map<String, dynamic> row;
  final double maxTotal;
  final bool isSelected;
  final bool isDark;
  final Color textCol;
  final Color mutedCol;
  final VoidCallback onTap;

  const _StackedBarColumn({
    required this.row,
    required this.maxTotal,
    required this.isSelected,
    required this.isDark,
    required this.textCol,
    required this.mutedCol,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final total = _toDouble(row['total']);
    final collected = _toDouble(row['collected']);
    final ratio = (total / maxTotal).clamp(0.0, 1.0);
    final totalBarH = total > 0 ? (ratio * 102.0).clamp(6.0, 102.0) : 3.0;
    final paidShare = total > 0 ? (collected / total).clamp(0.0, 1.0) : 0.0;
    final paidH = total > 0 ? totalBarH * paidShare : 0.0;
    final dueH = total > 0 ? (totalBarH - paidH) : 0.0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (total > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                _grpInrCompact.format(total),
                style: GoogleFonts.inter(
                  fontSize: 8.5,
                  fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                  color: isSelected ? const Color(0xFF4F46E5) : mutedCol,
                ),
                maxLines: 1,
                overflow: TextOverflow.clip,
              ),
            )
          else
            const SizedBox(height: 14),
          Container(
            width: isSelected ? 18 : 13,
            height: totalBarH,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              border: isSelected ? Border.all(color: const Color(0xFF4F46E5), width: 1.5) : null,
              color: total <= 0 ? (isDark ? Colors.white12 : const Color(0xFFE2E8F0)) : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: total <= 0
                ? const SizedBox.shrink()
                : Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (dueH > 0.5)
                        Expanded(
                          flex: math.max(1, (dueH * 100).round()),
                          child: Container(color: const Color(0xFFF59E0B)),
                        ),
                      if (paidH > 0.5)
                        Expanded(
                          flex: math.max(1, (paidH * 100).round()),
                          child: Container(color: AppColors.brandEmerald),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 6),
          Text(
            (row['short_label'] ?? '').toString(),
            style: GoogleFonts.inter(
              fontSize: 9.5,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected ? textCol : mutedCol,
            ),
          ),
          Text(
            (row['label'] ?? '').toString().split(' ').first,
            style: GoogleFonts.inter(fontSize: 8.5, color: mutedCol),
          ),
        ],
      ),
    );
  }
}

/// 2. Interactive Donut Pie Chart showing each Company's Turnover Share & P&L Status.
class GroupRevenueDonutChartCard extends StatefulWidget {
  final List<Map<String, dynamic>> distribution;
  final double totalTurnover;
  final bool isDark;
  final Color cardBg;
  final Color borderCol;
  final Color textCol;
  final Color mutedCol;

  const GroupRevenueDonutChartCard({
    super.key,
    required this.distribution,
    required this.totalTurnover,
    required this.isDark,
    required this.cardBg,
    required this.borderCol,
    required this.textCol,
    required this.mutedCol,
  });

  @override
  State<GroupRevenueDonutChartCard> createState() => _GroupRevenueDonutChartCardState();
}

class _GroupRevenueDonutChartCardState extends State<GroupRevenueDonutChartCard> {
  int? _selectedIdx;

  Color _parseHex(String? raw, int index) {
    const fallback = [
      Color(0xFFD97706),
      Color(0xFF2563EB),
      Color(0xFF059669),
      Color(0xFF7C3AED),
      Color(0xFF0284C7),
    ];
    if (raw == null || raw.isEmpty) return fallback[index % fallback.length];
    final cleaned = raw.replaceAll('#', '');
    final parsed = int.tryParse('FF$cleaned', radix: 16);
    return parsed != null ? Color(parsed) : fallback[index % fallback.length];
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.distribution;
    final hasValidSelection = _selectedIdx != null && _selectedIdx! < items.length;
    final selectedItem = hasValidSelection ? items[_selectedIdx!] : null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: widget.borderCol, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: widget.isDark ? 0.22 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.pie_chart_rounded, size: 18, color: Color(0xFF0284C7)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Revenue Share Donut & Profit Mix',
                      style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: widget.textCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Tap any company below to inspect vertical contribution',
                      style: GoogleFonts.inter(fontSize: 10.5, color: widget.mutedCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (items.isEmpty)
            Text('No entity revenue data available yet.', style: GoogleFonts.inter(fontSize: 12, color: widget.mutedCol))
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 560;
                final donutWidget = GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) {
                    const size = 156.0;
                    const center = Offset(size / 2, size / 2);
                    final delta = details.localPosition - center;
                    final dist = delta.distance;
                    if (dist < 36 || dist > 78) {
                      setState(() => _selectedIdx = null);
                      return;
                    }
                    final total = items.fold<double>(0.0, (a, b) => a + math.max(0.0, _toDouble(b['turnover'])));
                    if (total <= 0) return;
                    var angle = math.atan2(delta.dy, delta.dx) + (math.pi / 2);
                    if (angle < 0) angle += 2 * math.pi;
                    var cursor = 0.0;
                    for (var i = 0; i < items.length; i++) {
                      final sweep = (math.max(0.0, _toDouble(items[i]['turnover'])) / total) * (2 * math.pi);
                      if (sweep > 0 && angle >= cursor && angle <= cursor + sweep) {
                        setState(() => _selectedIdx = _selectedIdx == i ? null : i);
                        break;
                      }
                      cursor += sweep;
                    }
                  },
                  child: SizedBox(
                    width: 156,
                    height: 156,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(156, 156),
                          painter: _DonutChartPainter(
                            values: items.map((e) => _toDouble(e['turnover'])).toList(),
                            colors: [
                              for (var i = 0; i < items.length; i++) _parseHex(items[i]['color']?.toString(), i),
                            ],
                            selectedIndex: _selectedIdx,
                            emptyColor: widget.isDark ? Colors.white12 : const Color(0xFFE2E8F0),
                            gapColor: widget.cardBg,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                selectedItem != null
                                    ? '${_toDouble(selectedItem['share_pct']).toStringAsFixed(1)}%'
                                    : '${items.length} Entities',
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: widget.textCol,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              Text(
                                selectedItem != null
                                    ? (selectedItem['name'] ?? '').toString()
                                    : _grpInrCompact.format(widget.totalTurnover),
                                style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: widget.mutedCol),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );

                final legendList = Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      InkWell(
                        onTap: () => setState(() => _selectedIdx = (_selectedIdx == i ? null : i)),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: _selectedIdx == i
                                ? _parseHex(items[i]['color']?.toString(), i).withValues(alpha: 0.12)
                                : (widget.isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _selectedIdx == i
                                  ? _parseHex(items[i]['color']?.toString(), i)
                                  : widget.borderCol,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: _parseHex(items[i]['color']?.toString(), i),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (items[i]['name'] ?? 'Company').toString(),
                                      style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w800, color: widget.textCol),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      'Profit ${_grpInrCompact.format(_toDouble(items[i]['profit']))} (${_toDouble(items[i]['margin_percent']).toStringAsFixed(1)}%)',
                                      style: GoogleFonts.inter(fontSize: 10, color: widget.mutedCol),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    _grpInrCompact.format(_toDouble(items[i]['turnover'])),
                                    style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w900, color: widget.textCol),
                                  ),
                                  Text(
                                    '${_toDouble(items[i]['share_pct']).toStringAsFixed(1)}%',
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: _parseHex(items[i]['color']?.toString(), i),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      donutWidget,
                      const SizedBox(width: 20),
                      Expanded(child: legendList),
                    ],
                  );
                }

                return Column(
                  children: [
                    Center(child: donutWidget),
                    const SizedBox(height: 14),
                    legendList,
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _DonutChartPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  final int? selectedIndex;
  final Color emptyColor;
  final Color gapColor;

  _DonutChartPainter({
    required this.values,
    required this.colors,
    required this.selectedIndex,
    required this.emptyColor,
    required this.gapColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 10;
    const strokeW = 24.0;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final total = values.fold<double>(0.0, (a, b) => a + math.max(0.0, b));
    if (total <= 0) {
      final basePaint = Paint()
        ..color = emptyColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW;
      canvas.drawCircle(center, radius, basePaint);
      return;
    }

    var startAngle = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final v = math.max(0.0, values[i]);
      if (v <= 0) continue;
      final sweep = (v / total) * (2 * math.pi);
      final isSel = selectedIndex == i;
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSel ? strokeW + 5 : strokeW
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, startAngle, math.max(0.02, sweep - 0.03), false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) => true;
}

/// 3. 6-Month Group Sales vs Costs (Purchases + Expenses) Bars + Net Profit Line Graph.
class GroupMonthlyPerformanceChartCard extends StatefulWidget {
  final List<Map<String, dynamic>> monthlyTrend;
  final bool isDark;
  final Color cardBg;
  final Color borderCol;
  final Color textCol;
  final Color mutedCol;

  const GroupMonthlyPerformanceChartCard({
    super.key,
    required this.monthlyTrend,
    required this.isDark,
    required this.cardBg,
    required this.borderCol,
    required this.textCol,
    required this.mutedCol,
  });

  @override
  State<GroupMonthlyPerformanceChartCard> createState() => _GroupMonthlyPerformanceChartCardState();
}

class _GroupMonthlyPerformanceChartCardState extends State<GroupMonthlyPerformanceChartCard> {
  int? _selectedIdx;

  @override
  Widget build(BuildContext context) {
    final rows = widget.monthlyTrend;
    final activeIdx = rows.isEmpty
        ? null
        : (_selectedIdx != null && _selectedIdx! < rows.length ? _selectedIdx! : rows.length - 1);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: widget.borderCol, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: widget.isDark ? 0.22 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: AppColors.brandPurple.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.show_chart_rounded, size: 18, color: AppColors.brandPurple),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '6-Month Revenue, Outflows & Net Profit',
                      style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: widget.textCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Consolidated monthly sales vs purchases+expenses & net margin',
                      style: GoogleFonts.inter(fontSize: 10.5, color: widget.mutedCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _DotLegend(label: 'Sales', color: Color(0xFF4F46E5)),
              _DotLegend(label: 'Purchases & Expenses', color: Color(0xFFF59E0B)),
              _DotLegend(label: 'Net Profit Trend', color: Color(0xFF10B981)),
            ],
          ),
          const SizedBox(height: 14),
          if (rows.isEmpty)
            Text('Monthly financial history unavailable.', style: GoogleFonts.inter(fontSize: 12, color: widget.mutedCol))
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                const leftPad = 42.0;
                const rightPad = 8.0;
                final chartW = math.max(1.0, constraints.maxWidth - leftPad - rightPad);
                void selectAt(double dx) {
                  if (rows.isEmpty) return;
                  final rel = (dx - leftPad).clamp(0.0, chartW);
                  final idx = ((rel / chartW) * rows.length).floor().clamp(0, rows.length - 1);
                  if (_selectedIdx != idx) {
                    setState(() => _selectedIdx = idx);
                  }
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => selectAt(d.localPosition.dx),
                  onHorizontalDragUpdate: (d) => selectAt(d.localPosition.dx),
                  child: SizedBox(
                    height: 170,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _MonthlyPerformancePainter(
                        rows: rows,
                        selectedIdx: activeIdx,
                        gridColor: widget.borderCol,
                        labelColor: widget.mutedCol,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (var i = 0; i < rows.length; i++)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedIdx = i),
                      child: Center(
                        child: Text(
                          (rows[i]['month'] ?? '').toString(),
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            fontWeight: activeIdx == i ? FontWeight.w900 : FontWeight.w600,
                            color: activeIdx == i ? const Color(0xFF4F46E5) : widget.mutedCol,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (activeIdx != null) ...[
              const SizedBox(height: 10),
              Builder(builder: (_) {
                final m = rows[activeIdx];
                final profit = _toDouble(m['profit']);
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: (profit >= 0 ? AppColors.brandEmerald : AppColors.danger)
                        .withValues(alpha: widget.isDark ? 0.14 : 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: (profit >= 0 ? AppColors.brandEmerald : AppColors.danger).withValues(alpha: 0.25),
                    ),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        '${m['month']} (${m['year_month']})',
                        style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w800, color: widget.textCol),
                      ),
                      Text(
                        'Sales ${_grpInrCompact.format(_toDouble(m['sales']))} · Cost ${_grpInrCompact.format(_toDouble(m['purchases']) + _toDouble(m['expenses']))} · Profit ${_grpInrCompact.format(profit)}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: profit >= 0 ? AppColors.brandEmerald : AppColors.danger,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ],
      ),
    );
  }
}

class _MonthlyPerformancePainter extends CustomPainter {
  final List<Map<String, dynamic>> rows;
  final int? selectedIdx;
  final Color gridColor;
  final Color labelColor;

  _MonthlyPerformancePainter({
    required this.rows,
    required this.selectedIdx,
    required this.gridColor,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (rows.isEmpty) return;

    const leftPad = 42.0;
    const topPad = 14.0;
    const bottomPad = 12.0;
    final chartW = math.max(1.0, size.width - leftPad - 8);
    final chartH = math.max(1.0, size.height - topPad - bottomPad);

    double maxY = 1.0;
    for (final r in rows) {
      final s = _toDouble(r['sales']);
      final c = _toDouble(r['purchases']) + _toDouble(r['expenses']);
      final p = math.max(0.0, _toDouble(r['profit']));
      maxY = math.max(maxY, math.max(s, math.max(c, p)));
    }

    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.65)
      ..strokeWidth = 0.8;

    for (var step = 0; step <= 3; step++) {
      final frac = step / 3.0;
      final y = topPad + chartH * (1.0 - frac);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + chartW, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: _grpInrCompact.format(maxY * frac),
          style: TextStyle(fontSize: 9, color: labelColor, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 4);
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }

    final groupW = chartW / rows.length;
    final barW = math.min(13.0, math.max(5.0, groupW * 0.24));
    final profitPts = <Offset>[];

    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final s = math.max(0.0, _toDouble(r['sales']));
      final c = math.max(0.0, _toDouble(r['purchases']) + _toDouble(r['expenses']));
      final p = _toDouble(r['profit']).clamp(0.0, maxY);

      final cx = leftPad + (i + 0.5) * groupW;
      if (selectedIdx == i) {
        final hiPaint = Paint()..color = const Color(0xFF4F46E5).withValues(alpha: 0.08);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - groupW * 0.42, topPad, groupW * 0.84, chartH),
            const Radius.circular(6),
          ),
          hiPaint,
        );
      }

      final sH = (s / maxY) * chartH;
      final cH = (c / maxY) * chartH;
      final baseBottom = topPad + chartH;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - barW - 1.5, baseBottom - math.max(2.0, sH), barW, math.max(2.0, sH)),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xFF4F46E5),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx + 1.5, baseBottom - math.max(2.0, cH), barW, math.max(2.0, cH)),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xFFF59E0B),
      );

      final py = topPad + chartH * (1.0 - (p / maxY));
      profitPts.add(Offset(cx, py));
    }

    if (profitPts.length >= 2) {
      final path = Path()..moveTo(profitPts.first.dx, profitPts.first.dy);
      for (var i = 1; i < profitPts.length; i++) {
        path.lineTo(profitPts[i].dx, profitPts[i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF10B981)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    for (var i = 0; i < profitPts.length; i++) {
      final pt = profitPts[i];
      canvas.drawCircle(pt, selectedIdx == i ? 4.5 : 3.2, Paint()..color = const Color(0xFF10B981));
      canvas.drawCircle(pt, 1.6, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _MonthlyPerformancePainter oldDelegate) => true;
}

/// 4. Horizontal Entity Benchmark Bars comparing Turnover, Cash/Bank & Receivables across Companies.
class GroupEntityComparisonChartCard extends StatelessWidget {
  final List<Map<String, dynamic>> distribution;
  final bool isDark;
  final Color cardBg;
  final Color borderCol;
  final Color textCol;
  final Color mutedCol;

  const GroupEntityComparisonChartCard({
    super.key,
    required this.distribution,
    required this.isDark,
    required this.cardBg,
    required this.borderCol,
    required this.textCol,
    required this.mutedCol,
  });

  @override
  Widget build(BuildContext context) {
    double maxVal = 1.0;
    for (final item in distribution) {
      maxVal = math.max(
        maxVal,
        math.max(
          _toDouble(item['turnover']),
          math.max(_toDouble(item['cash_and_bank']), _toDouble(item['receivables'])),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderCol, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: widgetAlpha(isDark)),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: AppColors.brandEmerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.stacked_bar_chart_rounded, size: 18, color: AppColors.brandEmerald),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Company-by-Company Financial Health',
                      style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: textCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Side-by-side Turnover vs Cash & Bank vs Pending Receivables',
                      style: GoogleFonts.inter(fontSize: 10.5, color: mutedCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _DotLegend(label: 'Turnover', color: Color(0xFF4F46E5)),
              _DotLegend(label: 'Cash & Bank', color: AppColors.brandEmerald),
              _DotLegend(label: 'Receivables', color: Color(0xFFF59E0B)),
            ],
          ),
          const SizedBox(height: 14),
          if (distribution.isEmpty)
            Text('No companies available to compare.', style: GoogleFonts.inter(fontSize: 12, color: mutedCol))
          else
            for (var i = 0; i < distribution.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _EntityBarGroup(
                item: distribution[i],
                maxVal: maxVal,
                isDark: isDark,
                textCol: textCol,
                mutedCol: mutedCol,
              ),
            ],
        ],
      ),
    );
  }

  double widgetAlpha(bool dark) => dark ? 0.22 : 0.04;
}

class _EntityBarGroup extends StatefulWidget {
  final Map<String, dynamic> item;
  final double maxVal;
  final bool isDark;
  final Color textCol;
  final Color mutedCol;

  const _EntityBarGroup({
    required this.item,
    required this.maxVal,
    required this.isDark,
    required this.textCol,
    required this.mutedCol,
  });

  @override
  State<_EntityBarGroup> createState() => _EntityBarGroupState();
}

class _EntityBarGroupState extends State<_EntityBarGroup> {
  bool _expanded = false;

  Widget _barRow(String label, double val, Color color) {
    final pct = widget.maxVal > 0 ? (val / widget.maxVal).clamp(0.0, 1.0) : 0.0;
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(label, style: GoogleFonts.inter(fontSize: 10, color: widget.mutedCol, fontWeight: FontWeight.w600)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: val > 0 ? math.max(0.03, pct) : 0.0,
              minHeight: 7,
              backgroundColor: widget.isDark ? Colors.white10 : const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 62,
          child: Text(
            _grpInrCompact.format(val),
            textAlign: TextAlign.right,
            style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w800, color: widget.textCol),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final turnover = _toDouble(widget.item['turnover']);
    final cashBank = _toDouble(widget.item['cash_and_bank']);
    final receivables = _toDouble(widget.item['receivables']);
    final profit = _toDouble(widget.item['profit']);
    final marginPct = turnover > 0 ? (profit / turnover) * 100.0 : 0.0;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: widget.isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: _expanded
                ? Border.all(color: const Color(0xFF4F46E5).withValues(alpha: 0.45))
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      (widget.item['name'] ?? 'Company').toString(),
                      style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w800, color: widget.textCol),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    (widget.item['industry'] ?? 'general').toString().replaceAll('_', ' ').toUpperCase(),
                    style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.w700, color: widget.mutedCol),
                  ),
                ],
              ),
              if (_expanded) ...[
                const SizedBox(height: 6),
                Text(
                  'Turnover ${_grpInrExact.format(turnover)} · Cash/Bank ${_grpInrExact.format(cashBank)} · Receivables ${_grpInrExact.format(receivables)} · Margin ${marginPct.toStringAsFixed(1)}%',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF4F46E5),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              _barRow('Turnover', turnover, const Color(0xFF4F46E5)),
              const SizedBox(height: 4),
              _barRow('Cash/Bank', cashBank, AppColors.brandEmerald),
              const SizedBox(height: 4),
              _barRow('Due/AR', receivables, const Color(0xFFF59E0B)),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _LegendChip({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text('$label: ', style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
          Text(value, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );
  }
}

class _DotLegend extends StatelessWidget {
  final String label;
  final Color color;

  const _DotLegend({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(label, style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w700)),
      ],
    );
  }
}
