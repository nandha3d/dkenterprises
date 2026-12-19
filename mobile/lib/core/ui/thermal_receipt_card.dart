import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'pos_print_preview_sheet.dart';

/// Normalized data holder for displaying a bill in 80mm thermal receipt format.
class ThermalBillData {
  final String companyName;
  final String branchName;
  final String? gstin;
  final String referenceNo;
  final String formattedDate;
  final String customerName;
  final String paymentMethod;
  final String staffName;
  final String note;
  final List<ThermalBillLine> items;
  final double discount;
  final double tax;
  final double grandTotal;
  final double paidAmount;
  final double dueAmount;

  const ThermalBillData({
    required this.companyName,
    this.branchName = 'Main Branch',
    this.gstin,
    required this.referenceNo,
    required this.formattedDate,
    this.customerName = 'Walk-in Customer',
    this.paymentMethod = 'Cash',
    this.staffName = '',
    this.note = '',
    required this.items,
    this.discount = 0.0,
    this.tax = 0.0,
    required this.grandTotal,
    required this.paidAmount,
    this.dueAmount = 0.0,
  });

  double get subtotal {
    final sum = items.fold<double>(0.0, (acc, i) => acc + i.total);
    return sum > 0 ? sum : (grandTotal + discount - tax).clamp(0.0, double.infinity);
  }

  double get totalQty => items.fold<double>(0.0, (acc, i) => acc + i.qty);

  factory ThermalBillData.fromMap(
    Map<dynamic, dynamic> map, {
    required String companyName,
    String branchName = 'Main Branch',
    String? gstin,
  }) {
    final meta = map['meta'] is Map ? map['meta'] as Map : const {};
    final rawItems = map['items'] is List ? map['items'] as List : const [];
    final items = rawItems.whereType<Map>().map((it) {
      final qty = _toDouble(it['qty']);
      final rate = _toDouble(it['unit_price'] ?? it['rate'] ?? it['price']);
      final total = _toDouble(it['total']) > 0 ? _toDouble(it['total']) : qty * rate;
      return ThermalBillLine(
        name: (it['name'] ?? 'Item').toString(),
        code: (it['code'] ?? '').toString(),
        qty: qty > 0 ? qty : 1.0,
        unitPrice: rate,
        total: total,
      );
    }).toList();

    final grand = _toDouble(map['grand_total'] ?? map['amount']);
    final paid = map['paid_amount'] != null
        ? _toDouble(map['paid_amount'])
        : (meta['paid_amount'] != null ? _toDouble(meta['paid_amount']) : grand);
    final due = map['due_amount'] != null
        ? _toDouble(map['due_amount'])
        : (meta['due_amount'] != null
            ? _toDouble(meta['due_amount'])
            : (grand - paid).clamp(0.0, double.infinity));

    final formatted = (map['formatted_date'] ??
            [map['date'], map['time']]
                .where((e) => e != null && e.toString().isNotEmpty)
                .join(' • '))
        .toString();

    return ThermalBillData(
      companyName: companyName.trim().isNotEmpty ? companyName.trim() : 'DK Enterprises',
      branchName: branchName.trim().isNotEmpty ? branchName.trim() : 'Main Branch',
      gstin: gstin,
      referenceNo: (map['reference_no'] ?? map['voucher_no'] ?? 'BILL').toString(),
      formattedDate: formatted.isNotEmpty
          ? formatted
          : DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now()),
      customerName: (map['customer_name'] ?? map['party_name'] ?? 'Walk-in Customer').toString(),
      paymentMethod: (map['payment_method'] ?? map['payment_mode'] ?? (due > 0.01 ? 'Credit' : 'Cash')).toString(),
      staffName: (map['staff_name'] ?? meta['staff_name'] ?? '').toString(),
      note: (map['note'] ?? '').toString(),
      items: items,
      discount: _toDouble(map['discount'] ?? meta['discount']),
      tax: _toDouble(map['tax'] ?? meta['tax']),
      grandTotal: grand,
      paidAmount: paid,
      dueAmount: due,
    );
  }

  static double _toDouble(dynamic raw) =>
      raw is num ? raw.toDouble() : (double.tryParse(raw?.toString() ?? '') ?? 0.0);
}

class ThermalBillLine {
  final String name;
  final String code;
  final double qty;
  final double unitPrice;
  final double total;

  const ThermalBillLine({
    required this.name,
    this.code = '',
    required this.qty,
    required this.unitPrice,
    required this.total,
  });

  String get qtyFormatted =>
      qty % 1 == 0 ? qty.toInt().toString() : qty.toStringAsFixed(1);
}

/// Authentic 80mm thermal receipt paper preview widget reusable across dashboards,
/// swipeable bill carousels, and detail sheets.
class ThermalReceiptCard extends StatelessWidget {
  final ThermalBillData bill;
  final bool showPrintButton;
  final String? indexBadge;

  const ThermalReceiptCard({
    super.key,
    required this.bill,
    this.showPrintButton = true,
    this.indexBadge,
  });

  void _openPrintStudio(BuildContext context) {
    final printItems = bill.items.isNotEmpty
        ? bill.items
            .map(
              (i) => PosPrintLineItem(
                name: i.name,
                code: i.code.isNotEmpty ? i.code : 'SKU',
                qty: i.qty,
                unitPrice: i.unitPrice,
              ),
            )
            .toList()
        : [
            PosPrintLineItem(
              name: 'Sale Bill ${bill.referenceNo}',
              code: 'BILL',
              qty: 1,
              unitPrice: bill.grandTotal,
            ),
          ];

    PosPrintPreviewSheet.show(
      context,
      companyName: bill.companyName,
      branchName: bill.branchName,
      gstin: bill.gstin,
      referenceNo: bill.referenceNo,
      tokenNumber: bill.referenceNo.length >= 4
          ? bill.referenceNo.substring(bill.referenceNo.length - 4)
          : bill.referenceNo,
      customerName: bill.customerName,
      paymentMethod: bill.paymentMethod,
      items: printItems,
      discount: bill.discount,
      taxAmount: bill.tax,
      grandTotal: bill.grandTotal,
      paidAmount: bill.paidAmount,
      initialFormat: PosPrintFormat.thermal80mm,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mono = GoogleFonts.robotoMono(
      color: const Color(0xFF111827),
      fontSize: 11.5,
      height: 1.35,
    );
    final monoBold = mono.copyWith(fontWeight: FontWeight.w700);
    final monoSmall = mono.copyWith(fontSize: 10, color: const Color(0xFF374151));
    final fmt = NumberFormat('#,##0.00', 'en_IN');

    return Container(
      constraints: const BoxConstraints(maxWidth: 340),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFEFA),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD6D3D1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.09),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Paper Top Header Strip
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (indexBadge != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        indexBadge!,
                        style: monoSmall.copyWith(fontSize: 9.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                Text(
                  bill.companyName.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: monoBold.copyWith(fontSize: 14.5, letterSpacing: 0.6),
                ),
                Text(
                  bill.branchName,
                  textAlign: TextAlign.center,
                  style: monoSmall.copyWith(fontSize: 10.5),
                ),
                if (bill.gstin != null && bill.gstin!.trim().isNotEmpty)
                  Text(
                    'GSTIN: ${bill.gstin!.trim()}',
                    textAlign: TextAlign.center,
                    style: monoSmall,
                  ),
                const SizedBox(height: 6),
                const _ThermalDashedDivider(),
                const SizedBox(height: 6),
                _ThermalMetaLine(label: 'BILL NO', value: bill.referenceNo, style: monoSmall, bold: true),
                _ThermalMetaLine(label: 'DATE', value: bill.formattedDate, style: monoSmall),
                _ThermalMetaLine(label: 'PARTY', value: bill.customerName, style: monoSmall),
                _ThermalMetaLine(label: 'PAY MODE', value: bill.paymentMethod.toUpperCase(), style: monoSmall),
                if (bill.staffName.isNotEmpty)
                  _ThermalMetaLine(label: 'CASHIER', value: bill.staffName, style: monoSmall),
                const SizedBox(height: 6),
                const _ThermalDashedDivider(),
                const SizedBox(height: 6),
                // Table Header
                Row(
                  children: [
                    Expanded(flex: 5, child: Text('ITEM', style: monoBold.copyWith(fontSize: 10.5))),
                    SizedBox(width: 34, child: Text('QTY', textAlign: TextAlign.right, style: monoBold.copyWith(fontSize: 10.5))),
                    SizedBox(width: 52, child: Text('RATE', textAlign: TextAlign.right, style: monoBold.copyWith(fontSize: 10.5))),
                    SizedBox(width: 60, child: Text('AMT', textAlign: TextAlign.right, style: monoBold.copyWith(fontSize: 10.5))),
                  ],
                ),
                const SizedBox(height: 4),
                const _ThermalDashedDivider(dashWidth: 3),
                const SizedBox(height: 5),
                if (bill.items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'No line item breakdown stored for this bill.',
                      textAlign: TextAlign.center,
                      style: monoSmall.copyWith(fontStyle: FontStyle.italic),
                    ),
                  )
                else
                  ...bill.items.map(
                    (it) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Text(
                              it.name,
                              style: mono.copyWith(fontSize: 11, fontWeight: FontWeight.w600),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(it.qtyFormatted, textAlign: TextAlign.right, style: mono.copyWith(fontSize: 11)),
                          ),
                          SizedBox(
                            width: 52,
                            child: Text(fmt.format(it.unitPrice), textAlign: TextAlign.right, style: monoSmall),
                          ),
                          SizedBox(
                            width: 60,
                            child: Text(fmt.format(it.total), textAlign: TextAlign.right, style: monoBold.copyWith(fontSize: 11)),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                const _ThermalDashedDivider(),
                const SizedBox(height: 6),
                _ThermalAmountRow(
                  label: 'Items Qty: ${bill.totalQty % 1 == 0 ? bill.totalQty.toInt() : bill.totalQty.toStringAsFixed(1)}',
                  value: 'Sub: ₹${fmt.format(bill.subtotal)}',
                  style: monoSmall,
                ),
                if (bill.discount > 0.01)
                  _ThermalAmountRow(label: 'Discount', value: '-₹${fmt.format(bill.discount)}', style: monoSmall),
                if (bill.tax > 0.01)
                  _ThermalAmountRow(label: 'GST / Tax', value: '₹${fmt.format(bill.tax)}', style: monoSmall),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('TOTAL', style: monoBold.copyWith(fontSize: 14.5)),
                    Text(
                      '₹${fmt.format(bill.grandTotal)}',
                      style: monoBold.copyWith(fontSize: 15.5, color: const Color(0xFF000000)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _ThermalAmountRow(
                  label: 'Paid (${bill.paymentMethod})',
                  value: '₹${fmt.format(bill.paidAmount)}',
                  style: monoSmall,
                ),
                if (bill.dueAmount > 0.01)
                  _ThermalAmountRow(
                    label: 'BALANCE DUE',
                    value: '₹${fmt.format(bill.dueAmount)}',
                    style: monoBold.copyWith(fontSize: 11, color: const Color(0xFFB91C1C)),
                  ),
                if (bill.note.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  const _ThermalDashedDivider(dashWidth: 3),
                  const SizedBox(height: 4),
                  Text('Note: ${bill.note.trim()}', style: monoSmall),
                ],
                const SizedBox(height: 8),
                const _ThermalDashedDivider(),
                const SizedBox(height: 6),
                Text(
                  '80mm THERMAL RECEIPT COPY',
                  textAlign: TextAlign.center,
                  style: monoSmall.copyWith(fontSize: 9.5, letterSpacing: 0.8),
                ),
                Text(
                  'Thank you! Visit again.',
                  textAlign: TextAlign.center,
                  style: monoBold.copyWith(fontSize: 11),
                ),
                if (showPrintButton) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => _openPrintStudio(context),
                    icon: const Icon(Icons.print_rounded, size: 15, color: Color(0xFF111827)),
                    label: Text(
                      'Print 80mm Receipt',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF111827),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFF9CA3AF)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Serrated / Perforated bottom edge accent
          const _ThermalPerforatedEdge(),
        ],
      ),
    );
  }
}

/// Modal bottom sheet showing a single bill in 80mm thermal format.
Future<void> showThermalReceiptModal(
  BuildContext context, {
  required ThermalBillData bill,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (sheetCtx, scrollController) => Container(
        decoration: BoxDecoration(
          color: Theme.of(sheetCtx).brightness == Brightness.dark
              ? const Color(0xFF0F172A)
              : const Color(0xFFF1F5F9),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 10, 6),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Bill #${bill.referenceNo}',
                      style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w800),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                child: Center(child: ThermalReceiptCard(bill: bill)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ThermalMetaLine extends StatelessWidget {
  final String label;
  final String value;
  final TextStyle style;
  final bool bold;

  const _ThermalMetaLine({
    required this.label,
    required this.value,
    required this.style,
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 68, child: Text('$label:', style: style)),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: bold ? style.copyWith(fontWeight: FontWeight.w700, color: const Color(0xFF111827)) : style,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _ThermalAmountRow extends StatelessWidget {
  final String label;
  final String value;
  final TextStyle style;

  const _ThermalAmountRow({
    required this.label,
    required this.value,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _ThermalDashedDivider extends StatelessWidget {
  final double dashWidth;

  const _ThermalDashedDivider({this.dashWidth = 5});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final count = (constraints.maxWidth / (dashWidth * 2)).floor().clamp(10, 120);
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(
            count,
            (_) => Container(
              width: dashWidth,
              height: 1,
              color: const Color(0xFF9CA3AF),
            ),
          ),
        );
      },
    );
  }
}

class _ThermalPerforatedEdge extends StatelessWidget {
  const _ThermalPerforatedEdge();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 10,
      decoration: const BoxDecoration(
        color: Color(0xFFF3F4F6),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(12)),
        border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: List.generate(
          16,
          (_) => Container(
            width: 6,
            height: 3,
            decoration: BoxDecoration(
              color: const Color(0xFFD1D5DB),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}
