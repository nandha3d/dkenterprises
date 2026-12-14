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

  testWidgets('BusinessInsightsCard displays top selling, unsold, seasonal, cost-cut & improvement tabs', (tester) async {
    final insights = {
      'summary': {
        'gross_margin_pct': 42.5,
        'expense_ratio_pct': 24.0,
        'dead_stock_value': 3200.0,
        'top_selling_period_label': 'Last 30d',
      },
      'top_selling_products': [
        {
          'name': 'Aran Spl TEA',
          'qty_sold': 310,
          'revenue': 3720.0,
          'revenue_share_pct': 48.0,
          'stock_qty': 40,
          'margin_pct': 55.0,
        },
      ],
      'slow_or_unsold_products': [
        {
          'name': 'Fruit Cake Box',
          'status': 'Zero Sales',
          'stock_qty': 16,
          'locked_value': 3200.0,
          'days_since_last_sale': null,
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
      ],
      'cost_cutting_opportunities': [
        {
          'title': 'Dairy & Milk Purchase',
          'amount': 12500.0,
          'severity': 'high',
          'advice': 'Up 22% vs prior 30d. Lock weekly supplier rate.',
        },
      ],
      'improvement_actions': [
        {
          'title': 'Clear Unsold Inventory',
          'impact_area': 'Free Working Capital',
          'priority': 'high',
          'metric': 'Rs 3,200 tied up',
          'action': 'Run combo offer on Fruit Cake Box.',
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

    await tester.ensureVisible(find.text('Not Selling (1)'));
    await tester.tap(find.text('Not Selling (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Fruit Cake Box'), findsOneWidget);

    await tester.ensureVisible(find.text('Seasonal (1)'));
    await tester.tap(find.text('Seasonal (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Rose Milk'), findsOneWidget);
    expect(find.text('Surging Demand'), findsOneWidget);

    await tester.ensureVisible(find.text('Cut Costs (1)'));
    await tester.tap(find.text('Cut Costs (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Dairy & Milk Purchase'), findsOneWidget);

    await tester.ensureVisible(find.text('Improve (1)'));
    await tester.tap(find.text('Improve (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Clear Unsold Inventory'), findsOneWidget);
  });
}
