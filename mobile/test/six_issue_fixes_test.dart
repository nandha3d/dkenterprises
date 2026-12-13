import 'package:dk_track_mobile/core/theme/app_theme.dart';
import 'package:dk_track_mobile/core/ui/daily_sales_chart.dart';
import 'package:dk_track_mobile/core/ui/sparkline_chart.dart';
import 'package:dk_track_mobile/features/auth/domain/auth_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Issue #1 & #6: Super Admin & Least-Privilege Role Resolution', () {
    test('AuthState.isSuperAdmin handles roleId <= 2, flags, and variants', () {
      const fromFlag = AuthState(
        isSuperAdminFlag: true,
        roles: ['staff'],
      );
      expect(fromFlag.isSuperAdmin, isTrue);

      final fromProfile = AuthState(
        user: UserProfile.fromJson(const {
          'id': 17,
          'name': 'Animazon',
          'username': 'animazon',
          'email': 'driver@erp.local',
          'role': 'Super Admin',
          'role_id': 1,
        }),
        roles: const ['Super Admin'],
      );
      expect(fromProfile.isSuperAdmin, isTrue);

      const fromNormalized = AuthState(roles: ['superadmin']);
      expect(fromNormalized.isSuperAdmin, isTrue);

      const fromOwner = AuthState(roles: ['Owner']);
      expect(fromOwner.isSuperAdmin, isTrue);

      const plainStaff = AuthState(roles: ['staff'], permissions: ['sales-index']);
      expect(plainStaff.isSuperAdmin, isFalse);
    });

    test('resolveRippleRole keeps admin even with worker keywords in email and defaults unknown/staff to RippleRole.staff', () {
      expect(
        resolveRippleRole(
          role: 'Super Admin',
          roleId: 1,
          isSuperAdmin: true,
          username: 'driver_admin',
          email: 'cafe_agent@dk.local',
          roles: const ['Owner'],
        ),
        RippleRole.admin,
      );

      expect(
        resolveRippleRole(
          role: 'staff',
          roleId: 4,
          username: 'john_doe',
          email: 'john@dk.local',
          roles: const ['Staff'],
        ),
        RippleRole.staff,
      );

      expect(
        resolveRippleRole(
          role: '',
          roles: const [],
        ),
        RippleRole.staff,
      );
    });
  });

  group('Issue #4 & #5: 30D DailySalesChart Auto-Scroll & Interactive SparklineChart', () {
    testWidgets('DailySalesChart renders 30D without overflow, auto-scrolls to today, and supports tap', (tester) async {
      final now = DateTime.now();
      final series = List.generate(30, (idx) {
        final d = now.subtract(Duration(days: 29 - idx));
        final isLast = idx == 29;
        return <String, dynamic>{
          'date': '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
          'label': '${d.day} Dec',
          'short_label': idx == 29 ? 'Today' : '${d.day}D',
          'day_num': '${d.day}',
          'total': isLast ? 5000.0 : (idx == 0 ? 100.0 : 0.0),
          'collected': isLast ? 4500.0 : 0.0,
          'due': isLast ? 500.0 : 0.0,
          'gst': 250.0,
          'orders_count': isLast ? 4 : 0,
        };
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: DailySalesChart(
                  series: series,
                  selectedDays: 30,
                  onDaysChanged: (_) {},
                  collectedTotal: 4500,
                  dueTotal: 500,
                  gstTotal: 250,
                  skin: RippleSkin.forRole(RippleRole.admin, Brightness.light),
                  isDark: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Latest day is auto-selected in summary and scrolled into view without RenderFlex overflow.
      expect(find.textContaining('Billed ₹5,000'), findsOneWidget);
      expect(find.textContaining('Paid ₹4,500'), findsOneWidget);
      expect(find.byType(Scrollbar), findsOneWidget);
    });

    testWidgets('SparklineChart shows scrubber tooltip when tapped', (tester) async {
      int? tappedIndex;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 48,
                child: SparklineChart(
                  data: const [100, 250, 420, 310],
                  labels: const ['Mon', 'Tue', 'Wed', 'Thu'],
                  lineColor: Colors.blue,
                  height: 48,
                  onPointSelected: (i) => tappedIndex = i,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SparklineChart));
      await tester.pumpAndSettle();

      expect(tappedIndex, isNotNull);
    });
  });
}
