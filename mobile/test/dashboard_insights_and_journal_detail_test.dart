import 'package:dk_track_mobile/core/theme/app_theme.dart';
import 'package:dk_track_mobile/core/ui/business_insights_card.dart';
import 'package:dk_track_mobile/core/ui/ledger_transactions_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Tapping ledger posting opens double-entry & line item detail sheet', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LedgerTransactionsSection(
              entries: const [
                {
                  'id': 'sale_99',
                  'voucher_no': 'POS-1099',
                  'title': 'Sale Invoice #POS-1099',
                  'party_name': 'Kavin Foods',
                  'amount': 450.0,
                  'is_credit': true,
                  'formatted_date': 'Today, 10:15 AM',
                  'account_code': '4010',
                  'account_name': 'Sales Revenue',
                  'category': 'sale',
                  'payment_mode': 'UPI',
                  'note': 'Counter urgent order',
                  'journal_lines': [
                    {
                      'account_code': '1020',
                      'account_name': 'Bank / UPI Account',
                      'debit': 450.0,
                      'credit': 0.0,
                      'memo': 'Collected at sale',
                    },
                    {
                      'account_code': '4010',
                      'account_name': 'Sales Revenue',
                      'debit': 0.0,
                      'credit': 450.0,
                      'memo': 'POS-1099',
                    },
                  ],
                  'items': [
                    {'name': 'Filter Coffee', 'qty': 10, 'unit_price': 20.0, 'total': 200.0},
                    {'name': 'Brownie', 'qty': 5, 'unit_price': 50.0, 'total': 250.0},
                  ],
                },
              ],
              activePeriod: 'today',
              activePeriodLabel: 'Today',
              verticalIndustry: 'cafe',
              onDateFilterSelected: (_, {startDate, endDate}) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('Filter Coffee ×10, Brownie ×5'), findsOneWidget);

    await tester.tap(find.text('Sale Invoice #POS-1099'));
    await tester.pumpAndSettle();

    expect(find.text('Bill Items (2)'), findsOneWidget);
    expect(find.text('Filter Coffee'), findsOneWidget);
    expect(find.text('Note: Counter urgent order'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Accounting Journal Breakdown (Dr/Cr)'),
      200.0,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Accounting Journal Breakdown (Dr/Cr)'), findsOneWidget);
    await tester.tap(find.text('Accounting Journal Breakdown (Dr/Cr)'));
    await tester.pumpAndSettle();
    expect(find.text('Bank / UPI Account (1020)'), findsOneWidget);
    expect(find.text('Sales Revenue (4010)'), findsWidgets);
  });

  testWidgets('Daily Activity deduplicates sale receipts and opens 80mm thermal bill modal', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LedgerTransactionsSection(
              companyName: 'Aran Cafe',
              branchName: 'Aran Cafe 1',
              openSalesAsThermal: true,
              entries: const [
                {
                  'id': 'rcpt_10',
                  'voucher_no': 'REC-00604',
                  'title': 'Collection • Walk-in Customer',
                  'party_name': 'Walk-in Customer',
                  'amount': 20.0,
                  'is_credit': true,
                  'formatted_date': 'Today, 06:58 AM',
                  'category': 'receipt',
                  'payment_mode': 'Cash',
                  'meta': {'bill_no': 'AC1-00604'},
                },
                {
                  'id': 'sale_10',
                  'voucher_no': 'AC1-00604',
                  'title': 'Sale Bill #AC1-00604',
                  'party_name': 'Walk-in Customer',
                  'amount': 20.0,
                  'is_credit': true,
                  'formatted_date': 'Today, 06:58 AM',
                  'category': 'sale',
                  'payment_mode': 'Cash',
                  'items_summary': 'Aran Spl TEA ×1, Bajji ×1',
                  'items': [
                    {'name': 'Aran Spl TEA', 'qty': 1, 'unit_price': 12.0, 'total': 12.0},
                    {'name': 'Bajji', 'qty': 1, 'unit_price': 8.0, 'total': 8.0},
                  ],
                },
              ],
              activePeriod: 'today',
              activePeriodLabel: 'Today',
              verticalIndustry: 'cafe_bakery',
              onDateFilterSelected: (_, {startDate, endDate}) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('Collection • Walk-in Customer'), findsNothing);
    expect(find.text('Sale Bill #AC1-00604'), findsOneWidget);
    expect(find.text('Aran Spl TEA ×1, Bajji ×1'), findsOneWidget);
    expect(find.text('1 BILL'), findsOneWidget);

    await tester.tap(find.text('Sale Bill #AC1-00604'));
    await tester.pumpAndSettle();

    expect(find.text('80mm THERMAL RECEIPT COPY'), findsOneWidget);
    expect(find.text('Print 80mm Receipt'), findsOneWidget);
  });

  testWidgets('BusinessInsightsCard displays swipeable top selling & seasonal pairs without Not Selling or Priority Improvement', (tester) async {
    final insights = {
      'summary': {
        'gross_margin_pct': 42.5,
        'expense_ratio_pct': 24.0,
        'active_sku_count': 12,
        'top_selling_period_label': 'Last 30d',
      },
      'top_selling_products': [
        {
          'name': 'Aran Spl TEA',
          'qty_sold': 667,
          'revenue': 8004.0,
          'revenue_share_pct': 32.0,
          'stock_qty': 40,
          'margin_pct': 17.0,
        },
        {
          'name': 'Filter Coffee',
          'qty_sold': 162,
          'revenue': 3240.0,
          'revenue_share_pct': 13.0,
          'stock_qty': 25,
          'margin_pct': 25.0,
        },
        {
          'name': 'Bajji Valakai',
          'qty_sold': 251,
          'revenue': 2008.0,
          'revenue_share_pct': 8.0,
          'stock_qty': 10,
          'margin_pct': 50.0,
        },
      ],
      'seasonal_products': [
        {
          'name': 'Rose Milk',
          'current_qty': 95,
          'prior_qty': 40,
          'trend_pct': 138.0,
          'peak_month': 'May',
          'season_tag': 'Surging Demand',
          'direction': 'up',
        },
        {
          'name': 'Badam Milk',
          'current_qty': 60,
          'prior_qty': 30,
          'trend_pct': 100.0,
          'peak_month': 'Jun',
          'season_tag': 'Surging Demand',
          'direction': 'up',
        },
      ],
      'cost_cutting_opportunities': [
        {
          'title': 'Dairy & Milk Purchase',
          'amount': 12500.0,
          'severity': 'high',
          'advice': 'Up 22% vs prior 30d. Lock weekly supplier rate.',
        },
      ],
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: BusinessInsightsCard(
              insights: insights,
              skin: RippleSkin.forRole(RippleRole.admin, Brightness.light),
              isDark: false,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Business Intelligence & Top Selling'), findsOneWidget);
    expect(find.text('Aran Spl TEA'), findsOneWidget);
    expect(find.text('Filter Coffee'), findsOneWidget);
    expect(find.text('Not Selling'), findsNothing);
    expect(find.text('Priority Improvement'), findsNothing);
    expect(find.text('Rose Milk'), findsOneWidget);
    expect(find.text('Badam Milk'), findsOneWidget);

    await tester.ensureVisible(find.text('Cut Costs (1)'));
    await tester.tap(find.text('Cut Costs (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Dairy & Milk Purchase'), findsOneWidget);
  });
}
