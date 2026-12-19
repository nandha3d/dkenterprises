import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_colors.dart';
import 'amount_text.dart';
import 'thermal_receipt_card.dart';

/// Daily Sales & Expense Activity feed with date filtering and 80mm thermal bill popups.
class LedgerTransactionsSection extends StatelessWidget {
  final List<dynamic> entries;
  final String activePeriod;
  final String activePeriodLabel;
  final String verticalIndustry;
  final String companyName;
  final String branchName;
  final bool openSalesAsThermal;
  final int maxVisibleEntries;
  final Function(String period, {DateTime? startDate, DateTime? endDate}) onDateFilterSelected;

  const LedgerTransactionsSection({
    super.key,
    required this.entries,
    required this.activePeriod,
    required this.activePeriodLabel,
    required this.verticalIndustry,
    required this.onDateFilterSelected,
    this.companyName = 'DK Enterprises',
    this.branchName = 'Main Branch',
    this.openSalesAsThermal = false,
    this.maxVisibleEntries = 0,
  });

  static const List<Map<String, String>> filterOptions = [
    {'key': 'today', 'label': 'Today'},
    {'key': 'yesterday', 'label': 'Yesterday'},
    {'key': 'this_week', 'label': 'This Week'},
    {'key': 'this_month', 'label': 'This Month'},
    {'key': 'custom', 'label': 'Custom...'},
  ];

  Future<void> _handleCustomDateRange(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: DateTimeRange(
        start: DateTime(now.year, now.month, 1),
        end: now,
      ),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.primary,
              brightness: Theme.of(context).brightness,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      onDateFilterSelected('custom', startDate: picked.start, endDate: picked.end);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF111827) : Colors.white;
    final borderCol = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    final textPrim = isDark ? Colors.white : const Color(0xFF0F172A);
    final textMuted = isDark ? Colors.white70 : const Color(0xFF64748B);

    // Client-side dedupe: hide collection receipts whose bill_no matches a sale already in list.
    final saleRefs = <String>{};
    for (final raw in entries) {
      if (raw is Map && raw['category']?.toString() == 'sale') {
        final v = raw['voucher_no']?.toString() ?? '';
        if (v.isNotEmpty) saleRefs.add(v);
      }
    }
    final dedupedEntries = entries.where((raw) {
      if (raw is! Map) return false;
      if (raw['category']?.toString() == 'receipt') {
        final meta = raw['meta'] is Map ? raw['meta'] as Map : const {};
        final billNo = meta['bill_no']?.toString() ?? '';
        if (billNo.isNotEmpty && saleRefs.contains(billNo)) {
          return false;
        }
      }
      return true;
    }).toList();

    final visibleEntries = (maxVisibleEntries > 0 && dedupedEntries.length > maxVisibleEntries)
        ? dedupedEntries.take(maxVisibleEntries).toList()
        : dedupedEntries;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Title & Subtitle
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Daily Activity',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: textPrim,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Sales bills & expenses ($activePeriodLabel)',
                    style: TextStyle(
                      fontSize: 11,
                      color: textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.brandEmerald.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.brandEmerald.withOpacity(0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.circle, size: 7, color: AppColors.brandEmerald),
                  const SizedBox(width: 4),
                  Text(
                    '${dedupedEntries.length} ${dedupedEntries.length == 1 ? 'BILL' : 'BILLS'}',
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.brandEmerald,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Horizontal Date Range Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: filterOptions.map((opt) {
              final isSel = opt['key'] == activePeriod;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  onTap: () {
                    if (opt['key'] == 'custom') {
                      _handleCustomDateRange(context);
                    } else {
                      onDateFilterSelected(opt['key']!);
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: isSel
                          ? AppColors.primary
                          : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSel ? AppColors.primary : borderCol,
                        width: 1.1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (opt['key'] == 'today')
                          Icon(Icons.today_rounded, size: 12, color: isSel ? Colors.white : textMuted)
                        else if (opt['key'] == 'custom')
                          Icon(Icons.date_range_rounded, size: 12, color: isSel ? Colors.white : textMuted),
                        if (opt['key'] == 'today' || opt['key'] == 'custom')
                          const SizedBox(width: 4),
                        Text(
                          opt['label']!,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                            color: isSel ? Colors.white : textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),

        const SizedBox(height: 12),

        // Ledger List Container
        if (entries.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderCol),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.receipt_long_rounded, size: 36, color: textMuted.withOpacity(0.5)),
                  const SizedBox(height: 10),
                  Text(
                    'No ledger entries found for $activePeriodLabel',
                    style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: textPrim),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Try selecting "This Month" or "This Week" to inspect posted journals.',
                    style: TextStyle(fontSize: 11, color: textMuted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.refresh_rounded, size: 14),
                    label: const Text('View This Month', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    onPressed: () => onDateFilterSelected('this_month'),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: AppColors.primary.withOpacity(0.4)),
                      foregroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: borderCol, width: 1.1),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleEntries.length,
              separatorBuilder: (context, index) => Divider(height: 1, color: borderCol),
              itemBuilder: (context, index) {
                final entry = visibleEntries[index] is Map ? visibleEntries[index] as Map : {};
                final title = entry['title']?.toString() ?? 'Journal Posting';
                final voucher = entry['voucher_no']?.toString() ?? '';
                final amount = (entry['amount'] as num?)?.toDouble() ?? 0.0;
                final isCredit = entry['is_credit'] == true || entry['is_credit'] == 1;
                final dateStr = entry['formatted_date']?.toString() ?? entry['date']?.toString() ?? '';
                final party = entry['party_name']?.toString() ?? '';
                final mode = entry['payment_mode']?.toString() ?? 'Cash';
                final category = entry['category']?.toString() ?? '';
                final entryItems = entry['items'] is List ? entry['items'] as List : const [];
                final meta = entry['meta'] is Map ? entry['meta'] as Map : const {};
                final itemsSummary = (entry['items_summary'] ?? '').toString().trim().isNotEmpty
                    ? entry['items_summary'].toString().trim()
                    : entryItems
                        .whereType<Map>()
                        .map((it) {
                          final q = (it['qty'] as num?)?.toDouble() ?? 0.0;
                          final qStr = q % 1 == 0 ? q.toInt().toString() : q.toStringAsFixed(1);
                          return '${it['name'] ?? 'Item'}${q > 0 ? ' ×$qStr' : ''}';
                        })
                        .join(', ');
                final typeLabel = switch (category) {
                  'sale' => 'SALE BILL',
                  'receipt' => 'COLLECTION',
                  'expense' => 'EXPENSE',
                  'trip' => 'TRIP',
                  'delivery' => 'DELIVERY',
                  _ => isCredit ? 'INFLOW' : 'OUTFLOW',
                };
                final subtitlePill = category == 'sale' && itemsSummary.isNotEmpty
                    ? itemsSummary
                    : [
                        if (party.isNotEmpty) party,
                        if (category == 'expense' && meta['qty'] != null)
                          '${meta['qty']}${meta['unit'] != null ? ' ${meta['unit']}' : ''}',
                        mode,
                      ].join(' • ');

                // Relevant visual colors and icons
                final (Color badgeColor, IconData itemIcon) = switch (category) {
                  'receipt' => (AppColors.brandEmerald, Icons.arrow_downward_rounded),
                  'sale' => (AppColors.brandAmber, Icons.point_of_sale_rounded),
                  'expense' => (AppColors.brandDanger, Icons.arrow_upward_rounded),
                  'trip' => (AppColors.brandSky, Icons.fire_truck_rounded),
                  'delivery' => (const Color(0xFF8B5CF6), Icons.water_drop_rounded),
                  _ => isCredit ? (AppColors.brandEmerald, Icons.add_rounded) : (AppColors.brandDanger, Icons.remove_rounded),
                };

                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    if (openSalesAsThermal && category == 'sale') {
                      showThermalReceiptModal(
                        context,
                        bill: ThermalBillData.fromMap(
                          entry,
                          companyName: companyName,
                          branchName: branchName,
                        ),
                      );
                    } else {
                      showJournalPostingDetailSheet(context, entry);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        // Leading Transaction Icon
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: isDark ? 0.20 : 0.12),
                            shape: BoxShape.circle,
                            border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
                          ),
                          child: Icon(itemIcon, size: 16, color: badgeColor),
                        ),
                        const SizedBox(width: 12),

                        // Description, Voucher & Time
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: textPrim,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  if (voucher.isNotEmpty) ...[
                                    Flexible(
                                      child: Text(
                                        voucher,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: textMuted,
                                        ),
                                      ),
                                    ),
                                    Text(' • ', style: TextStyle(fontSize: 10, color: textMuted)),
                                  ],
                                  Text(
                                    dateStr,
                                    style: TextStyle(fontSize: 10, color: textMuted),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              // Account Tag Pill
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  subtitlePill,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: textMuted),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Signed Amount Pill + Detail Chevron
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            AmountText(
                              amount: isCredit ? amount : -amount.abs(),
                              showSign: true,
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: isCredit ? AppColors.brandEmerald : AppColors.brandDanger,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  typeLabel,
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    color: badgeColor,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(Icons.chevron_right_rounded, size: 13, color: textMuted),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

        const SizedBox(height: 12),

        // View All Sales & Thermal Bills CTA
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            icon: const Icon(Icons.receipt_long_rounded, size: 15),
            label: Text(
              dedupedEntries.length > visibleEntries.length
                  ? 'View All ${dedupedEntries.length} Bills (80mm Thermal & Peak Analytics) →'
                  : 'Open 80mm Thermal Bills & Sales Analytics →',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            onPressed: () => context.push('/sales/analytics?period=$activePeriod'),
          ),
        ),
      ],
    );
  }
}

/// Opens a bottom sheet showing complete journal entry / voucher details (Dr/Cr lines, notes, line items).
Future<void> showJournalPostingDetailSheet(
  BuildContext context,
  Map<dynamic, dynamic> entry,
) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final surface = isDark ? AppColors.darkSurface : Colors.white;
  final subtleBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
  final borderCol = isDark ? AppColors.darkBorder : const Color(0xFFE2E8F0);
  final textPrim = isDark ? Colors.white : const Color(0xFF0F172A);
  final textMuted = isDark ? Colors.white70 : const Color(0xFF64748B);

  final title = entry['title']?.toString() ?? 'Journal Posting';
  final voucher = entry['voucher_no']?.toString() ?? '';
  final entryNumber = entry['entry_number']?.toString() ?? '';
  final party = entry['party_name']?.toString() ?? 'Internal / Walk-in';
  final amount = (entry['amount'] as num?)?.toDouble() ?? 0.0;
  final isCredit = entry['is_credit'] == true || entry['is_credit'] == 1;
  final dateStr = entry['formatted_date']?.toString() ??
      [entry['date']?.toString(), entry['time']?.toString()].where((s) => s != null && s.isNotEmpty).join(' • ');
  final mode = entry['payment_mode']?.toString() ?? 'Cash';
  final acCode = entry['account_code']?.toString() ?? '1010';
  final acName = entry['account_name']?.toString() ?? 'Main Cash';
  final note = entry['note']?.toString();
  final meta = entry['meta'] is Map ? entry['meta'] as Map : const {};
  final rawItems = entry['items'] is List ? entry['items'] as List : const [];

  final rawLines = entry['journal_lines'] is List ? entry['journal_lines'] as List : const [];
  final List<Map<String, dynamic>> lines = rawLines
      .whereType<Map>()
      .map((m) => Map<String, dynamic>.from(m))
      .toList();

  if (lines.isEmpty && amount > 0) {
    if (isCredit) {
      lines.add({
        'account_code': acCode,
        'account_name': acName,
        'debit': amount,
        'credit': 0.0,
        'memo': mode,
      });
      lines.add({
        'account_code': '4010',
        'account_name': 'Sales / Operating Revenue',
        'debit': 0.0,
        'credit': amount,
        'memo': party,
      });
    } else {
      lines.add({
        'account_code': acCode,
        'account_name': acName,
        'debit': amount,
        'credit': 0.0,
        'memo': party,
      });
      lines.add({
        'account_code': mode.toLowerCase().contains('bank') || mode.toLowerCase().contains('upi') ? '1020' : '1010',
        'account_name': mode,
        'debit': 0.0,
        'credit': amount,
        'memo': 'Disbursement',
      });
    }
  }

  double totalDr = 0;
  double totalCr = 0;
  for (final l in lines) {
    totalDr += (l['debit'] as num?)?.toDouble() ?? 0.0;
    totalCr += (l['credit'] as num?)?.toDouble() ?? 0.0;
  }

  final category = entry['category']?.toString() ?? '';
  final detailKindLabel = switch (category) {
    'sale' => 'SALE BILL DETAILS',
    'receipt' => 'COLLECTION DETAILS',
    'expense' => 'EXPENSE DETAILS',
    'trip' => 'TANKER TRIP DETAILS',
    'delivery' => 'DELIVERY DETAILS',
    _ => isCredit ? 'INFLOW DETAILS' : 'OUTFLOW DETAILS',
  };
  final accent = isCredit ? AppColors.brandEmerald : AppColors.brandDanger;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return DraggableScrollableSheet(
        initialChildSize: 0.68,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        expand: false,
        builder: (sheetCtx, scrollController) {
          return Container(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: borderCol,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isCredit ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                          color: accent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: GoogleFonts.inter(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: textPrim,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (voucher.isNotEmpty) voucher,
                                if (entryNumber.isNotEmpty) entryNumber,
                                if (dateStr.isNotEmpty) dateStr,
                              ].join(' • '),
                              style: TextStyle(fontSize: 11, color: textMuted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                        icon: Icon(Icons.close_rounded, color: textMuted),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderCol),
                Expanded(
                  child: ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
                    children: [
                      // Hero Amount & Voucher Summary
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: subtleBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderCol),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  detailKindLabel,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: accent,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    mode,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            AmountText(
                              amount: isCredit ? amount : -amount.abs(),
                              showSign: true,
                              style: GoogleFonts.inter(
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _JournalMetaRow(
                              label: category == 'expense' ? 'Category' : 'Customer / Party',
                              value: party,
                              textMuted: textMuted,
                              textPrim: textPrim,
                            ),
                            if (meta['expense_category'] != null && category == 'expense') ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(label: 'Expense Head', value: meta['expense_category'].toString(), textMuted: textMuted, textPrim: textPrim),
                            ],
                            if (meta['qty'] != null) ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(
                                label: 'Quantity & Rate',
                                value: '${meta['qty']}${meta['unit'] != null ? ' ${meta['unit']}' : ''}${meta['unit_price'] != null ? ' × ${AmountText.format((meta['unit_price'] as num).toDouble())}' : ''}',
                                textMuted: textMuted,
                                textPrim: textPrim,
                              ),
                            ],
                            if (meta['discount'] != null && ((meta['discount'] as num?)?.toDouble() ?? 0) > 0) ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(label: 'Discount', value: AmountText.format((meta['discount'] as num).toDouble()), textMuted: textMuted, textPrim: textPrim),
                            ],
                            if (meta['tax'] != null && ((meta['tax'] as num?)?.toDouble() ?? 0) > 0) ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(label: 'Tax', value: AmountText.format((meta['tax'] as num).toDouble()), textMuted: textMuted, textPrim: textPrim),
                            ],
                            if (meta['paid_amount'] != null) ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(label: 'Paid Amount', value: AmountText.format((meta['paid_amount'] as num).toDouble()), textMuted: textMuted, textPrim: AppColors.brandEmerald),
                            ],
                            if (meta['staff_name'] != null) ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(label: 'Recorded By', value: meta['staff_name'].toString(), textMuted: textMuted, textPrim: textPrim),
                            ],
                            if (meta['tag'] != null) ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(label: 'Vehicle / Staff', value: meta['tag'].toString(), textMuted: textMuted, textPrim: textPrim),
                            ],
                            if (meta['bill_no'] != null) ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(label: 'Bill / Ref #', value: meta['bill_no'].toString(), textMuted: textMuted, textPrim: textPrim),
                            ],
                            if (meta['due_amount'] != null && ((meta['due_amount'] as num?)?.toDouble() ?? 0) > 0) ...[
                              const SizedBox(height: 4),
                              _JournalMetaRow(
                                label: 'Pending Due',
                                value: AmountText.format((meta['due_amount'] as num).toDouble()),
                                textMuted: textMuted,
                                textPrim: AppColors.brandDanger,
                              ),
                            ],
                            if (note != null && note.trim().isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Text(
                                  'Note: $note',
                                  style: TextStyle(fontSize: 11.5, color: textPrim),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      if (rawItems.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Bill Items (${rawItems.length})',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: textPrim,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: subtleBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderCol),
                          ),
                          child: Column(
                            children: rawItems.whereType<Map>().map((item) {
                              final itemName = item['name']?.toString() ?? 'Item';
                              final qty = (item['qty'] as num?)?.toDouble() ?? 0.0;
                              final rate = (item['unit_price'] as num?)?.toDouble() ?? 0.0;
                              final total = (item['total'] as num?)?.toDouble() ?? 0.0;
                              final qtyStr = qty % 1 == 0 ? qty.toInt().toString() : qty.toStringAsFixed(2);
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(itemName, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textPrim)),
                                          Text(
                                            '$qtyStr × ${AmountText.format(rate)}',
                                            style: TextStyle(fontSize: 10.5, color: textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      AmountText.format(total),
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: textPrim),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ],

                      const SizedBox(height: 12),

                      // Collapsible Accounting View (for bookkeepers)
                      Material(
                        color: Colors.transparent,
                        child: Theme(
                          data: Theme.of(sheetCtx).copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: EdgeInsets.zero,
                            title: Text(
                              'Accounting Journal Breakdown (Dr/Cr)',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: textMuted,
                              ),
                            ),
                            children: [
                            Container(
                              decoration: BoxDecoration(
                                color: subtleBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: borderCol),
                              ),
                              child: Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: Text('Account', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: textMuted)),
                                        ),
                                        SizedBox(
                                          width: 78,
                                          child: Text('Debit', textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: textMuted)),
                                        ),
                                        SizedBox(
                                          width: 78,
                                          child: Text('Credit', textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: textMuted)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Divider(height: 1, color: borderCol),
                                  ...lines.map((line) {
                                    final code = line['account_code']?.toString() ?? '';
                                    final name = line['account_name']?.toString() ?? '';
                                    final lineMemo = line['memo']?.toString();
                                    final dr = (line['debit'] as num?)?.toDouble() ?? 0.0;
                                    final cr = (line['credit'] as num?)?.toDouble() ?? 0.0;
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            flex: 5,
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  code.isNotEmpty ? '$name ($code)' : name,
                                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textPrim),
                                                ),
                                                if (lineMemo != null && lineMemo.isNotEmpty)
                                                  Text(
                                                    lineMemo,
                                                    style: TextStyle(fontSize: 10.5, color: textMuted),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          SizedBox(
                                            width: 78,
                                            child: Text(
                                              dr > 0 ? AmountText.format(dr) : '-',
                                              textAlign: TextAlign.right,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: dr > 0 ? FontWeight.w700 : FontWeight.w500,
                                                color: dr > 0 ? textPrim : textMuted,
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 78,
                                            child: Text(
                                              cr > 0 ? AmountText.format(cr) : '-',
                                              textAlign: TextAlign.right,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: cr > 0 ? FontWeight.w700 : FontWeight.w500,
                                                color: cr > 0 ? AppColors.brandEmerald : textMuted,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                  Divider(height: 1, color: borderCol),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: Text('Total', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: textPrim)),
                                        ),
                                        SizedBox(
                                          width: 78,
                                          child: Text(
                                            AmountText.format(totalDr),
                                            textAlign: TextAlign.right,
                                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: textPrim),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 78,
                                          child: Text(
                                            AmountText.format(totalCr),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.brandEmerald),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

class _JournalMetaRow extends StatelessWidget {
  final String label;
  final String value;
  final Color textMuted;
  final Color textPrim;

  const _JournalMetaRow({
    required this.label,
    required this.value,
    required this.textMuted,
    required this.textPrim,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 104,
          child: Text(label, style: TextStyle(fontSize: 11, color: textMuted)),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: textPrim),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
