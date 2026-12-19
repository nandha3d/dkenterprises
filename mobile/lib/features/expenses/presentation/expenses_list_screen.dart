import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/domain/auth_models.dart';

/// Detailed date-filtered Expense list screen opened from the Expenses hero card.
class ExpensesListScreen extends ConsumerStatefulWidget {
  final String initialPeriod;

  const ExpensesListScreen({
    super.key,
    this.initialPeriod = 'today',
  });

  @override
  ConsumerState<ExpensesListScreen> createState() => _ExpensesListScreenState();
}

class _ExpensesListScreenState extends ConsumerState<ExpensesListScreen> {
  static final NumberFormat _inr = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  late String _period;
  DateTime? _startDate;
  DateTime? _endDate;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _expenses = const [];

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
    _loadExpenses();
  }

  (String start, String end, String label) _resolveRange() {
    final now = DateTime.now();
    final df = DateFormat('yyyy-MM-dd');
    return switch (_period) {
      'yesterday' => (
          df.format(now.subtract(const Duration(days: 1))),
          df.format(now.subtract(const Duration(days: 1))),
          'Yesterday',
        ),
      'this_week' => (
          df.format(now.subtract(const Duration(days: 6))),
          df.format(now),
          'Last 7 Days',
        ),
      'this_month' => (
          df.format(DateTime(now.year, now.month, 1)),
          df.format(now),
          'This Month',
        ),
      'custom' => (
          df.format(_startDate ?? now),
          df.format(_endDate ?? _startDate ?? now),
          '${DateFormat('dd MMM').format(_startDate ?? now)} - ${DateFormat('dd MMM').format(_endDate ?? _startDate ?? now)}',
        ),
      _ => (df.format(now), df.format(now), 'Today'),
    };
  }

  Future<void> _loadExpenses() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final range = _resolveRange();
    final res = await ref.read(apiClientProvider).get<List<Map<String, dynamic>>>(
      ApiEndpoints.expenses,
      queryParameters: {
        'starting_date': range.$1,
        'ending_date': range.$2,
        'limit': 100,
      },
      fromJson: (raw) {
        dynamic payload = raw;
        if (payload is Map && payload['data'] != null) {
          payload = payload['data'];
        }
        if (payload is Map && payload['data'] is List) {
          payload = payload['data'];
        }
        if (payload is List) {
          return payload
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
        return const <Map<String, dynamic>>[];
      },
    );

    if (!mounted) return;
    if (res.isSuccess) {
      setState(() {
        _expenses = res.dataOrNull ?? const [];
        _loading = false;
      });
    } else {
      setState(() {
        _loading = false;
        _error = res.failureOrNull?.message ?? 'Could not load expenses.';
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
      await _loadExpenses();
    }
  }

  double _toDouble(dynamic raw) =>
      raw is num ? raw.toDouble() : (double.tryParse(raw?.toString() ?? '') ?? 0.0);

  String _formatDateTime(dynamic raw) {
    final s = raw?.toString() ?? '';
    final dt = DateTime.tryParse(s)?.toLocal();
    if (dt == null) return s;
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return 'Today, ${DateFormat('h:mm a').format(dt)}';
    }
    return DateFormat('dd MMM, h:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (prev, next) {
      if (prev?.activeCompany?.id != next.activeCompany?.id ||
          prev?.activeBranch?.id != next.activeBranch?.id ||
          prev?.activeFinancialYear?.id != next.activeFinancialYear?.id) {
        _loadExpenses();
      }
    });

    final auth = ref.watch(authNotifierProvider);
    final branchName = auth.activeBranch?.name.trim().isNotEmpty == true
        ? auth.activeBranch!.name.trim()
        : 'Main Branch';
    final skin = RippleSkin.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rangeLabel = _resolveRange().$3;

    double total = 0.0;
    final byCategory = <String, double>{};
    for (final e in _expenses) {
      final amt = _toDouble(e['amount']);
      total += amt;
      final catMap = e['expense_category'] is Map ? e['expense_category'] as Map : null;
      final catName = (catMap?['name'] ?? e['category_name'] ?? 'General').toString();
      byCategory[catName] = (byCategory[catName] ?? 0.0) + amt;
    }
    final topCats = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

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
              'Expense Details',
              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: skin.ink),
            ),
            Text(
              '$branchName · $rangeLabel',
              style: TextStyle(fontSize: 11, color: skin.muted, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await context.push('/expenses/new');
              if (mounted) _loadExpenses();
            },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add'),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            decoration: BoxDecoration(
              color: skin.surface,
              border: Border(bottom: BorderSide(color: skin.hairline)),
            ),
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
                        selectedColor: AppColors.brandDanger,
                        backgroundColor: skin.surface2,
                        showCheckmark: false,
                        onSelected: (_) {
                          setState(() {
                            _period = opt.$1;
                            _startDate = null;
                            _endDate = null;
                          });
                          _loadExpenses();
                        },
                      ),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.date_range_rounded, size: 14, color: AppColors.brandDanger),
                    label: Text(
                      _period == 'custom' && _startDate != null
                          ? rangeLabel
                          : 'Custom',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: skin.ink),
                    ),
                    onPressed: _pickCustomRange,
                  ),
                ],
              ),
            ),
          ),

          // Total Summary Banner
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? const [Color(0xFF7F1D1D), Color(0xFF450A0A)]
                    : const [Color(0xFFB91C1C), Color(0xFF7F1D1D)],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TOTAL EXPENSES · $rangeLabel'.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: Colors.white.withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _inr.format(total),
                        style: GoogleFonts.inter(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_expenses.length} entries',
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),

          if (topCats.isNotEmpty)
            SizedBox(
              height: 36,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: topCats.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final c = topCats[idx];
                  return Chip(
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    backgroundColor: skin.surface,
                    side: BorderSide(color: skin.hairline),
                    label: Text(
                      '${c.key}: ${_inr.format(c.value)}',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: skin.ink),
                    ),
                  );
                },
              ),
            ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, style: TextStyle(color: skin.muted)),
                            const SizedBox(height: 10),
                            FilledButton(onPressed: _loadExpenses, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : _expenses.isEmpty
                        ? Center(
                            child: Text(
                              'No expenses recorded for $rangeLabel.',
                              style: TextStyle(color: skin.muted, fontWeight: FontWeight.w600),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadExpenses,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                              itemCount: _expenses.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final e = _expenses[idx];
                                final catMap = e['expense_category'] is Map ? e['expense_category'] as Map : null;
                                final catName = (catMap?['name'] ?? 'General Expense').toString();
                                final note = (e['note'] ?? '').toString().trim();
                                final refNo = (e['reference_no'] ?? '').toString();
                                final amount = _toDouble(e['amount']);
                                final qty = e['qty'] != null ? _toDouble(e['qty']) : null;
                                final unit = (e['unit'] ?? '').toString().trim();
                                final unitPrice = e['unit_price'] != null ? _toDouble(e['unit_price']) : null;
                                final mode = (e['payment_account'] ?? 'Cash').toString();
                                final dtStr = _formatDateTime(e['created_at']);

                                final metaParts = <String>[
                                  if (qty != null && qty > 0)
                                    '${qty % 1 == 0 ? qty.toInt() : qty.toStringAsFixed(1)}${unit.isNotEmpty ? ' $unit' : ''}${unitPrice != null && unitPrice > 0 ? ' × ₹${unitPrice.toStringAsFixed(0)}' : ''}',
                                  mode,
                                  if (refNo.isNotEmpty) refNo,
                                ];

                                return Container(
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
                                          color: AppColors.brandDanger.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: const Icon(Icons.arrow_upward_rounded, size: 19, color: AppColors.brandDanger),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              note.isNotEmpty ? note : catName,
                                              style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w800, color: skin.ink),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              [catName, ...metaParts].join(' · '),
                                              style: TextStyle(fontSize: 11, color: skin.muted, fontWeight: FontWeight.w600),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              dtStr,
                                              style: TextStyle(fontSize: 10.5, color: skin.muted),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '-${_inr.format(amount)}',
                                        style: GoogleFonts.inter(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w900,
                                          color: AppColors.brandDanger,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
