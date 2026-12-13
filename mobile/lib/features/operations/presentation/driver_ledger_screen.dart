import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';

class DriverLedgerScreen extends ConsumerStatefulWidget {
  final int? initialDriverId;

  const DriverLedgerScreen({super.key, this.initialDriverId});

  @override
  ConsumerState<DriverLedgerScreen> createState() => _DriverLedgerScreenState();
}

class _DriverLedgerScreenState extends ConsumerState<DriverLedgerScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

  String _period = 'today';
  DateTime? _customStart;
  DateTime? _customEnd;
  int? _selectedDriverId;
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _selectedDriverId = widget.initialDriverId;
    _fetchLedger();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchLedger() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final query = <String, dynamic>{'period': _period};
    if (_period == 'custom' && _customStart != null && _customEnd != null) {
      query['start_date'] = DateFormat('yyyy-MM-dd').format(_customStart!);
      query['end_date'] = DateFormat('yyyy-MM-dd').format(_customEnd!);
    }
    if (_selectedDriverId != null) {
      query['driver_id'] = _selectedDriverId;
    }

    final client = ref.read(apiClientProvider);
    final res = await client.get<Map<String, dynamic>>(
      ApiEndpoints.driverLedger,
      queryParameters: query,
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );

    if (!mounted) return;
    if (res.isSuccess) {
      setState(() {
        _data = res.dataOrNull ?? const {};
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = res.failureOrNull?.message ?? 'Failed to load driver ledger.';
        _isLoading = false;
      });
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: DateTimeRange(
        start: _customStart ?? now.subtract(const Duration(days: 6)),
        end: _customEnd ?? now,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _period = 'custom';
      _customStart = picked.start;
      _customEnd = picked.end;
    });
    await _fetchLedger();
  }

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    final isAdmin = ref.watch(authNotifierProvider).isAdmin;
    final summary = _data['summary'] is Map
        ? Map<String, dynamic>.from(_data['summary'] as Map)
        : const <String, dynamic>{};
    final items = (_data['item_breakdown'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final entries = (_data['entries'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final settlements = (_data['settlements'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final drivers = (_data['drivers'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final itemsSold = (summary['total_items_sold'] as num?)?.toDouble() ?? 0.0;
    final totalBilled = (summary['total_billed'] as num?)?.toDouble() ?? 0.0;
    final cashCollected = (summary['cash_collected'] as num?)?.toDouble() ?? 0.0;
    final surrendered = (summary['cash_surrendered'] as num?)?.toDouble() ?? 0.0;
    final cashInHand = (summary['cash_in_hand'] as num?)?.toDouble() ?? 0.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Driver Ledger'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _fetchLedger,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: 'Items Sold (${items.length})'),
            Tab(text: 'Ledger (${entries.length})'),
            Tab(text: 'Settlements (${settlements.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final opt in const [
                        ('today', 'Today'),
                        ('yesterday', 'Yesterday'),
                        ('7d', '7 Days'),
                        ('this_month', 'Month'),
                      ])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(opt.$2),
                            selected: _period == opt.$1,
                            onSelected: (_) {
                              setState(() => _period = opt.$1);
                              _fetchLedger();
                            },
                          ),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.date_range_rounded, size: 16),
                        label: Text(
                          _period == 'custom' && _customStart != null && _customEnd != null
                              ? '${DateFormat('dd MMM').format(_customStart!)} - ${DateFormat('dd MMM').format(_customEnd!)}'
                              : 'Custom',
                        ),
                        onPressed: _pickCustomRange,
                      ),
                    ],
                  ),
                ),
                if (isAdmin && drivers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    value: drivers.any((d) => (d['id'] as num?)?.toInt() == _selectedDriverId)
                        ? _selectedDriverId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Select Driver',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: drivers
                        .map((d) => DropdownMenuItem<int>(
                              value: (d['id'] as num).toInt(),
                              child: Text((d['name'] ?? 'Driver').toString()),
                            ))
                        .toList(),
                    onChanged: (val) {
                      setState(() => _selectedDriverId = val);
                      _fetchLedger();
                    },
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: skin.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: skin.hairline),
                  ),
                  child: Row(
                    children: [
                      _kpiCell('Sold Qty', itemsSold.toStringAsFixed(0), skin.ink),
                      _kpiCell('Billed', _inr.format(totalBilled), AppColors.primary),
                      _kpiCell('Cash In', _inr.format(cashCollected), AppColors.rippleMint),
                      _kpiCell('Settled', _inr.format(surrendered), AppColors.info),
                      _kpiCell('In Hand', _inr.format(cashInHand), AppColors.warning),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, style: const TextStyle(color: AppColors.danger)),
                            const SizedBox(height: 8),
                            ElevatedButton(onPressed: _fetchLedger, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildItemsTab(items, skin),
                          _buildLedgerTab(entries, skin),
                          _buildSettlementsTab(settlements, cashInHand, skin),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _kpiCell(String label, String val, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(val, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color)),
          ),
        ],
      ),
    );
  }

  Widget _buildItemsTab(List<Map<String, dynamic>> items, RippleSkin skin) {
    if (items.isEmpty) {
      return const Center(child: Text('No items sold in selected range.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final it = items[idx];
        final qty = (it['qty_sold'] as num?)?.toDouble() ?? 0.0;
        final billed = (it['billed_amount'] as num?)?.toDouble() ?? 0.0;
        final cash = (it['cash_amount'] as num?)?.toDouble() ?? 0.0;
        final upi = (it['upi_amount'] as num?)?.toDouble() ?? 0.0;
        final credit = (it['credit_amount'] as num?)?.toDouble() ?? 0.0;
        return Card(
          child: ListTile(
            title: Text(
              '${it['name']} (${it['unit'] ?? 'unit'})',
              style: AppTypography.body.copyWith(fontWeight: FontWeight.w800, color: skin.ink),
            ),
            subtitle: Text(
              'Cash: ${_inr.format(cash)} · UPI: ${_inr.format(upi)} · Credit: ${_inr.format(credit)}',
              style: AppTypography.caption.copyWith(color: skin.muted),
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Qty ${qty.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(_inr.format(billed), style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 12)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLedgerTab(List<Map<String, dynamic>> entries, RippleSkin skin) {
    if (entries.isEmpty) {
      return const Center(child: Text('No driver ledger activity in selected range.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: entries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final e = entries[idx];
        final type = (e['type'] ?? '').toString();
        final cashIn = (e['cash_in'] as num?)?.toDouble() ?? 0.0;
        final cashOut = (e['cash_out'] as num?)?.toDouble() ?? 0.0;
        final bal = (e['running_cash_balance'] as num?)?.toDouble() ?? 0.0;
        final icon = type == 'surrender'
            ? Icons.savings_rounded
            : (type == 'intake' ? Icons.local_drink_rounded : Icons.receipt_long_rounded);
        final badgeCol = type == 'surrender'
            ? AppColors.info
            : (type == 'intake' ? AppColors.aquaPrimary : AppColors.rippleMint);
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: badgeCol.withValues(alpha: 0.14),
              child: Icon(icon, color: badgeCol, size: 18),
            ),
            title: Text((e['title'] ?? '').toString(), style: AppTypography.body.copyWith(fontWeight: FontWeight.w800, color: skin.ink)),
            subtitle: Text(
              '${e['date']} · ${e['reference']}\n${e['subtitle'] ?? ''}',
              style: AppTypography.caption.copyWith(color: skin.muted),
            ),
            isThreeLine: true,
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (cashIn > 0)
                  Text('+${_inr.format(cashIn)}', style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w800)),
                if (cashOut > 0)
                  Text('-${_inr.format(cashOut)}', style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800)),
                Text('Bal ${_inr.format(bal)}', style: TextStyle(fontSize: 11, color: skin.muted)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSettlementsTab(List<Map<String, dynamic>> settlements, double cashInHand, RippleSkin skin) {
    return Column(
      children: [
        if (cashInHand > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => context.push('/operations/driver-surrender').then((_) => _fetchLedger()),
                icon: const Icon(Icons.flash_on_rounded),
                label: Text('Settle Pending ${_inr.format(cashInHand)}'),
              ),
            ),
          ),
        Expanded(
          child: settlements.isEmpty
              ? const Center(child: Text('No cash settlements recorded in this period.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: settlements.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final s = settlements[idx];
                    final isQuick = s['surrender_mode'] == 'quick_full';
                    return Card(
                      child: ListTile(
                        title: Text(
                          '${s['receipt_no']} · ${isQuick ? 'Quick 1-Click' : 'Manual'}',
                          style: AppTypography.body.copyWith(fontWeight: FontWeight.w800, color: skin.ink),
                        ),
                        subtitle: Text(
                          '${s['date']} · Empties: ${s['empty_cans_returned'] ?? 0} · ${s['status'] ?? ''}',
                          style: AppTypography.caption.copyWith(color: skin.muted),
                        ),
                        trailing: Text(
                          _inr.format((s['cash_surrendered'] as num?)?.toDouble() ?? 0),
                          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.success),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
