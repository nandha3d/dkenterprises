import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/thermal_receipt_card.dart';
import '../../auth/domain/auth_models.dart';

/// Sales Drilldown Screen opened when tapping the Sales hero card:
/// - Swipeable 80mm thermal print bill view
/// - List view with date, time & item names
/// - Grouped product quantities + hourly/time-slot peak analytics
class SalesAnalyticsBillsScreen extends ConsumerStatefulWidget {
  final String initialPeriod;
  final String initialView; // 'thermal', 'list', 'analytics'

  const SalesAnalyticsBillsScreen({
    super.key,
    this.initialPeriod = 'today',
    this.initialView = 'thermal',
  });

  @override
  ConsumerState<SalesAnalyticsBillsScreen> createState() =>
      _SalesAnalyticsBillsScreenState();
}

enum _SalesViewMode { thermal, list, analytics }

class _SalesAnalyticsBillsScreenState
    extends ConsumerState<SalesAnalyticsBillsScreen> {
  static final NumberFormat _inr = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  static final NumberFormat _inrCompact = NumberFormat.compactCurrency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 1,
  );

  late String _period;
  late _SalesViewMode _mode;
  DateTime? _startDate;
  DateTime? _endDate;

  bool _loading = true;
  String? _error;
  Map<String, dynamic> _payload = const {};
  final PageController _billPageCtrl = PageController(viewportFraction: 0.90);
  int _currentBillIdx = 0;

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
    _mode = switch (widget.initialView) {
      'list' => _SalesViewMode.list,
      'analytics' => _SalesViewMode.analytics,
      _ => _SalesViewMode.thermal,
    };
    _loadData();
  }

  @override
  void dispose() {
    _billPageCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final query = <String, dynamic>{'period': _period};
    if (_period == 'custom' && _startDate != null) {
      query['start_date'] = DateFormat('yyyy-MM-dd').format(_startDate!);
      query['end_date'] = DateFormat('yyyy-MM-dd').format(_endDate ?? _startDate!);
    }

    final res = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
      ApiEndpoints.salesAnalytics,
      queryParameters: query,
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );

    if (!mounted) return;
    if (res.isSuccess && res.dataOrNull != null) {
      setState(() {
        _payload = res.dataOrNull!;
        _loading = false;
        _currentBillIdx = 0;
      });
      if (_billPageCtrl.hasClients) {
        _billPageCtrl.jumpToPage(0);
      }
    } else {
      setState(() {
        _loading = false;
        _error = res.failureOrNull?.message ?? 'Could not load sales analytics.';
      });
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : DateTimeRange(start: now.subtract(const Duration(days: 6)), end: now),
    );
    if (picked != null && mounted) {
      setState(() {
        _period = 'custom';
        _startDate = picked.start;
        _endDate = picked.end;
      });
      await _loadData();
    }
  }

  String _fmtQty(num v) => v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  double _toDouble(dynamic raw) =>
      raw is num ? raw.toDouble() : (double.tryParse(raw?.toString() ?? '') ?? 0.0);

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (prev, next) {
      if (prev?.activeCompany?.id != next.activeCompany?.id ||
          prev?.activeBranch?.id != next.activeBranch?.id ||
          prev?.activeFinancialYear?.id != next.activeFinancialYear?.id) {
        _loadData();
      }
    });

    final auth = ref.watch(authNotifierProvider);
    final companyName = auth.activeCompany?.name.trim().isNotEmpty == true
        ? auth.activeCompany!.name.trim()
        : 'DK Enterprises';
    final branchName = auth.activeBranch?.name.trim().isNotEmpty == true
        ? auth.activeBranch!.name.trim()
        : 'Main Branch';

    final skin = RippleSkin.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final summary = _payload['summary'] is Map
        ? Map<String, dynamic>.from(_payload['summary'] as Map)
        : const <String, dynamic>{};
    final bills = (_payload['bills'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final groupedItems = (_payload['grouped_items'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final hourly = (_payload['hourly_breakdown'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final timeSlots = (_payload['time_slots'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final periodLabel = (_payload['period_label'] ?? 'Today').toString();

    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: AppBar(
        backgroundColor: skin.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sales Bills & Peak Analytics',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: skin.ink,
              ),
            ),
            Text(
              '$branchName · $periodLabel',
              style: TextStyle(fontSize: 11, color: skin.muted, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadData,
            icon: Icon(Icons.refresh_rounded, color: skin.ink),
          ),
        ],
      ),
      body: Column(
        children: [
          // Period Filter Chips
          Container(
            width: double.infinity,
            color: skin.surface,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final opt in const [
                    ('today', 'Today'),
                    ('yesterday', 'Yesterday'),
                    ('this_week', '7D'),
                    ('this_month', 'Month'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _period == opt.$1 ? Colors.white : skin.ink,
                          ),
                        ),
                        selected: _period == opt.$1,
                        selectedColor: skin.primary,
                        backgroundColor: skin.surface2,
                        showCheckmark: false,
                        onSelected: (_) {
                          setState(() {
                            _period = opt.$1;
                            _startDate = null;
                            _endDate = null;
                          });
                          _loadData();
                        },
                      ),
                    ),
                  ActionChip(
                    avatar: Icon(Icons.date_range_rounded, size: 14, color: skin.primary),
                    label: Text(
                      _period == 'custom' && _startDate != null
                          ? '${DateFormat('dd MMM').format(_startDate!)} - ${DateFormat('dd MMM').format(_endDate ?? _startDate!)}'
                          : 'Custom',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: skin.ink),
                    ),
                    onPressed: _pickCustomRange,
                  ),
                ],
              ),
            ),
          ),

          // View Mode Switcher: Thermal | List | Items & Peak
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            decoration: BoxDecoration(
              color: skin.surface,
              border: Border(bottom: BorderSide(color: skin.hairline)),
            ),
            child: Row(
              children: [
                _ModeSegment(
                  label: 'Thermal Bills',
                  icon: Icons.receipt_long_rounded,
                  selected: _mode == _SalesViewMode.thermal,
                  skin: skin,
                  onTap: () => setState(() => _mode = _SalesViewMode.thermal),
                ),
                const SizedBox(width: 8),
                _ModeSegment(
                  label: 'List View',
                  icon: Icons.view_list_rounded,
                  selected: _mode == _SalesViewMode.list,
                  skin: skin,
                  onTap: () => setState(() => _mode = _SalesViewMode.list),
                ),
                const SizedBox(width: 8),
                _ModeSegment(
                  label: 'Items & Peak',
                  icon: Icons.insights_rounded,
                  selected: _mode == _SalesViewMode.analytics,
                  skin: skin,
                  onTap: () => setState(() => _mode = _SalesViewMode.analytics),
                ),
              ],
            ),
          ),

          // Summary KPI Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(
              children: [
                _SummaryMiniTile(
                  label: 'Sales',
                  value: _inr.format(_toDouble(summary['total_sales'])),
                  color: AppColors.rippleMint,
                  skin: skin,
                ),
                const SizedBox(width: 8),
                _SummaryMiniTile(
                  label: 'Bills',
                  value: '${summary['total_bills'] ?? bills.length}',
                  color: skin.primary,
                  skin: skin,
                ),
                const SizedBox(width: 8),
                _SummaryMiniTile(
                  label: 'Items',
                  value: _fmtQty(_toDouble(summary['total_items_qty'])),
                  color: AppColors.brandSky,
                  skin: skin,
                ),
                const SizedBox(width: 8),
                _SummaryMiniTile(
                  label: 'Peak',
                  value: (summary['peak_hour_label'] ?? '-').toString(),
                  color: AppColors.brandAmber,
                  skin: skin,
                ),
              ],
            ),
          ),

          // Body
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, style: TextStyle(color: skin.muted)),
                              const SizedBox(height: 12),
                              FilledButton(onPressed: _loadData, child: const Text('Retry')),
                            ],
                          ),
                        ),
                      )
                    : switch (_mode) {
                        _SalesViewMode.thermal => _buildThermalCarousel(
                            bills: bills,
                            companyName: companyName,
                            branchName: branchName,
                            skin: skin,
                          ),
                        _SalesViewMode.list => _buildBillsList(
                            bills: bills,
                            companyName: companyName,
                            branchName: branchName,
                            skin: skin,
                          ),
                        _SalesViewMode.analytics => _buildAnalyticsView(
                            groupedItems: groupedItems,
                            hourly: hourly,
                            timeSlots: timeSlots,
                            summary: summary,
                            skin: skin,
                            isDark: isDark,
                          ),
                      },
          ),
        ],
      ),
    );
  }

  Widget _buildThermalCarousel({
    required List<Map<String, dynamic>> bills,
    required String companyName,
    required String branchName,
    required RippleSkin skin,
  }) {
    if (bills.isEmpty) {
      return Center(
        child: Text(
          'No bills recorded for this period.',
          style: TextStyle(color: skin.muted, fontWeight: FontWeight.w600),
        ),
      );
    }

    final safeIdx = _currentBillIdx.clamp(0, bills.length - 1);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Text(
                'Swipe left or right to flip 80mm bills',
                style: TextStyle(fontSize: 11.5, color: skin.muted, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: safeIdx > 0
                    ? () => _billPageCtrl.previousPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        )
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text(
                '${safeIdx + 1} / ${bills.length}',
                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w800, color: skin.ink),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: safeIdx < bills.length - 1
                    ? () => _billPageCtrl.nextPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        )
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: _billPageCtrl,
            itemCount: bills.length,
            onPageChanged: (idx) => setState(() => _currentBillIdx = idx),
            itemBuilder: (ctx, idx) {
              final data = ThermalBillData.fromMap(
                bills[idx],
                companyName: companyName,
                branchName: branchName,
              );
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 28),
                child: Center(
                  child: ThermalReceiptCard(
                    bill: data,
                    indexBadge: '#${idx + 1} of ${bills.length}',
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBillsList({
    required List<Map<String, dynamic>> bills,
    required String companyName,
    required String branchName,
    required RippleSkin skin,
  }) {
    if (bills.isEmpty) {
      return Center(
        child: Text(
          'No sales bills recorded for this period.',
          style: TextStyle(color: skin.muted, fontWeight: FontWeight.w600),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      itemCount: bills.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (ctx, idx) {
        final b = bills[idx];
        final refNo = (b['reference_no'] ?? '').toString();
        final formattedDate = (b['formatted_date'] ?? b['date'] ?? '').toString();
        final itemsSummary = (b['items_summary'] ?? '').toString();
        final amount = _toDouble(b['grand_total']);
        final mode = (b['payment_method'] ?? 'Cash').toString();
        final due = _toDouble(b['due_amount']);

        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => showThermalReceiptModal(
            context,
            bill: ThermalBillData.fromMap(
              b,
              companyName: companyName,
              branchName: branchName,
            ),
          ),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: skin.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: skin.hairline),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: skin.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.receipt_long_rounded, size: 19, color: skin.primary),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bill #$refNo',
                        style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w800, color: skin.ink),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        itemsSummary.isNotEmpty
                            ? itemsSummary
                            : (b['customer_name'] ?? 'Walk-in Customer').toString(),
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: skin.muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$formattedDate · $mode',
                        style: TextStyle(fontSize: 10.5, color: skin.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _inr.format(amount),
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                        color: AppColors.rippleMint,
                      ),
                    ),
                    Text(
                      due > 0.01 ? 'Due ${_inr.format(due)}' : 'View Bill >',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: due > 0.01 ? AppColors.brandDanger : skin.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAnalyticsView({
    required List<Map<String, dynamic>> groupedItems,
    required List<Map<String, dynamic>> hourly,
    required List<Map<String, dynamic>> timeSlots,
    required Map<String, dynamic> summary,
    required RippleSkin skin,
    required bool isDark,
  }) {
    final maxHourRev = hourly.fold<double>(
      1.0,
      (m, h) => _toDouble(h['revenue']) > m ? _toDouble(h['revenue']) : m,
    );
    final maxItemQty = groupedItems.fold<double>(
      1.0,
      (m, g) => _toDouble(g['qty_sold']) > m ? _toDouble(g['qty_sold']) : m,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        // Peak Insight Banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.brandAmber.withValues(alpha: isDark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.brandAmber.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              const Icon(Icons.local_fire_department_rounded, color: AppColors.brandAmber, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Peak Hour: ${summary['peak_hour_label'] ?? 'No peak yet'}',
                      style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w800, color: skin.ink),
                    ),
                    Text(
                      'Busiest Slot: ${summary['peak_slot_label'] ?? '-'} · Top: ${(summary['top_item_name'] ?? '').toString().isNotEmpty ? '${summary['top_item_name']} (${_fmtQty(_toDouble(summary['top_item_qty']))} sold)' : '-'}',
                      style: TextStyle(fontSize: 11, color: skin.muted, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Hourly Peak Chart
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: skin.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: skin.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sales by Hour (Peak Time Detection)',
                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: skin.ink),
              ),
              const SizedBox(height: 2),
              Text(
                'Focus prep & staff around highlighted peak hours',
                style: TextStyle(fontSize: 11, color: skin.muted),
              ),
              const SizedBox(height: 14),
              if (hourly.isEmpty || hourly.every((h) => _toDouble(h['revenue']) == 0))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text('No hourly sales data for this range.', style: TextStyle(color: skin.muted, fontSize: 12)),
                  ),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: hourly.map((h) {
                      final rev = _toDouble(h['revenue']);
                      final isPeak = h['is_peak'] == true;
                      final billsCnt = h['bills_count'] ?? 0;
                      final ratio = rev > 0 ? (rev / maxHourRev).clamp(0.08, 1.0) : 0.04;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (rev > 0)
                              Text(
                                _inrCompact.format(rev),
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: isPeak ? FontWeight.w900 : FontWeight.w700,
                                  color: isPeak ? AppColors.brandAmber : skin.muted,
                                ),
                              ),
                            const SizedBox(height: 3),
                            Container(
                              width: isPeak ? 22 : 16,
                              height: 92 * ratio,
                              decoration: BoxDecoration(
                                color: rev <= 0
                                    ? skin.hairline
                                    : (isPeak ? AppColors.brandAmber : skin.primary),
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              (h['label'] ?? '').toString(),
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: isPeak ? FontWeight.w900 : FontWeight.w600,
                                color: isPeak ? AppColors.brandAmber : skin.muted,
                              ),
                            ),
                            Text(
                              '${billsCnt}b',
                              style: TextStyle(fontSize: 8, color: skin.muted),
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
        const SizedBox(height: 14),

        // Time-of-Day Slot Breakdown
        Text(
          'Sales by Time Slot',
          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: skin.ink),
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: timeSlots.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            mainAxisExtent: 82,
          ),
          itemBuilder: (_, idx) {
            final slot = timeSlots[idx];
            final rev = _toDouble(slot['revenue']);
            final qty = _toDouble(slot['items_qty']);
            final cnt = slot['bills_count'] ?? 0;
            return Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: skin.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: skin.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    (slot['label'] ?? '').toString(),
                    style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: skin.ink),
                  ),
                  Text(
                    (slot['window'] ?? '').toString(),
                    style: TextStyle(fontSize: 9.5, color: skin.muted),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_inr.format(rev)} · ${cnt}b · ${_fmtQty(qty)} qty',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: skin.primary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),

        // Grouped Item Sales Breakdown (Tea, Coffee, Snacks...)
        Text(
          'Items Sold Breakdown (${groupedItems.length})',
          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: skin.ink),
        ),
        const SizedBox(height: 2),
        Text(
          'Total quantity sold grouped by product for this period',
          style: TextStyle(fontSize: 11, color: skin.muted),
        ),
        const SizedBox(height: 8),
        if (groupedItems.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: skin.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: skin.hairline),
            ),
            child: Text('No item sales recorded in this period.', style: TextStyle(color: skin.muted)),
          )
        else
          ...groupedItems.asMap().entries.map((entry) {
            final idx = entry.key;
            final g = entry.value;
            final qty = _toDouble(g['qty_sold']);
            final rev = _toDouble(g['revenue']);
            final share = _toDouble(g['share_pct']);
            final billCnt = g['bill_count'] ?? 0;
            final barRatio = (qty / maxItemQty).clamp(0.05, 1.0);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: skin.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: skin.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 11,
                        backgroundColor: (idx == 0 ? AppColors.brandEmerald : skin.primary).withValues(alpha: 0.14),
                        child: Text(
                          '${idx + 1}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: idx == 0 ? AppColors.brandEmerald : skin.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          (g['name'] ?? 'Item').toString(),
                          style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: skin.ink),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${_fmtQty(qty)} sold',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: idx == 0 ? AppColors.brandEmerald : skin.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      value: barRatio,
                      backgroundColor: skin.surface2,
                      color: idx == 0 ? AppColors.brandEmerald : skin.primary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'In $billCnt bill${billCnt == 1 ? '' : 's'} · ${share.toStringAsFixed(0)}% of revenue',
                        style: TextStyle(fontSize: 10.5, color: skin.muted),
                      ),
                      Text(
                        _inr.format(rev),
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w800, color: skin.ink),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

class _ModeSegment extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final RippleSkin skin;
  final VoidCallback onTap;

  const _ModeSegment({
    required this.label,
    required this.icon,
    required this.selected,
    required this.skin,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? skin.primary : skin.surface2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? skin.primary : skin.hairline),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: selected ? Colors.white : skin.muted),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : skin.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryMiniTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final RippleSkin skin;

  const _SummaryMiniTile({
    required this.label,
    required this.value,
    required this.color,
    required this.skin,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: skin.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: skin.muted)),
            const SizedBox(height: 1),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w900, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
