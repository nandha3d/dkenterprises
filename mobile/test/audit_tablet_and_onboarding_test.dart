import 'package:dk_track_mobile/core/network/api_client.dart';
import 'package:dk_track_mobile/core/network/api_endpoints.dart';
import 'package:dk_track_mobile/core/network/api_result.dart';
import 'package:dk_track_mobile/core/notifications/push_notification_service.dart';
import 'package:dk_track_mobile/core/providers.dart';
import 'package:dk_track_mobile/core/storage/local_database.dart';
import 'package:dk_track_mobile/core/sync/sync_worker.dart';
import 'package:dk_track_mobile/core/theme/app_theme.dart';
import 'package:dk_track_mobile/core/ui/app_scaffold.dart';
import 'package:dk_track_mobile/core/ui/fluid_curved_nav_bar.dart';
import 'package:dk_track_mobile/core/ui/vertical_vector_art.dart';
import 'package:dk_track_mobile/features/auth/data/auth_repository.dart';
import 'package:dk_track_mobile/features/auth/domain/auth_models.dart';
import 'package:dk_track_mobile/features/purchases/presentation/suppliers_screen.dart';
import 'package:dk_track_mobile/features/workspace/presentation/workspace_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  _StubAuthNotifier(super.initial);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubSyncWorker extends ChangeNotifier implements SyncWorker {
  @override
  SyncState get state => const SyncState(status: SyncStatus.synced);

  @override
  Future<void> refreshPendingCount() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPushService extends ChangeNotifier implements PushNotificationService {
  @override
  int get unreadCount => 2;

  @override
  void markLocalRead() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubLocalDb extends LocalDatabase {
  @override
  Future<dynamic> getCache(String key) async => null;

  @override
  Future<void> saveCache(String key, dynamic data) async {}
}

class _AuditFakeApiClient implements ApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<ApiResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path.contains('workspace')) {
      return ApiSuccess(
        fromJson({
          'status': 'success',
          'data': {
            'summary': {
              'total_turnover': 0,
              'total_cash_and_bank': 0,
              'total_receivables': 0,
            },
            'companies': <dynamic>[],
          },
        }),
      );
    }

    if (path == ApiEndpoints.suppliers) {
      return ApiSuccess(
        fromJson({
          'data': [
            {
              'id': 11,
              'name': 'Sri Murugan Borewells',
              'company_name': 'Erode Plant Supply',
              'phone_number': '9842101122',
              'vat_number': '33AAACS1234A1Z5',
              'is_regular_vendor': true,
              'due_amount': 4500,
            },
            {
              'id': 12,
              'name': 'Kaveri Packaging Co',
              'company_name': '20L Pet Preforms',
              'phone_number': '9842103344',
              'is_regular_vendor': false,
              'due_amount': 0,
            },
          ],
        }),
      );
    }

    return ApiSuccess(fromJson({'data': <dynamic>[]}));
  }
}

void main() {
  late SharedPreferences prefs;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('Audit fixes: Adaptive Shell, Zero-Company Onboarding & SuppliersScreen', () {
    testWidgets('AppScaffold switches between bottom FluidCurvedNavBar (<900) and tablet side rail (>=900)', (tester) async {
      const driverAuth = AuthState(
        isAuthenticated: true,
        token: 'tok',
        user: UserProfile(id: 2, name: 'S. Karthik', username: 'driver', role: 'deliveryDriver'),
        companies: [CompanyInfo(id: 1, name: 'DK Waters', industry: 'packaged_water')],
        activeCompany: CompanyInfo(id: 1, name: 'DK Waters', industry: 'packaged_water'),
      );

      final driverSkin = RippleSkin.forRole(RippleRole.driver, Brightness.light);

      // 1. Mobile width (390x844) -> FluidCurvedNavBar + Logout button present
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authNotifierProvider.overrideWith((_) => _StubAuthNotifier(driverAuth)),
            syncWorkerProvider.overrideWith((_) => _StubSyncWorker()),
            pushNotificationServiceProvider.overrideWith((_) => _StubPushService()),
          ],
          child: MaterialApp(
            theme: ThemeData.light().copyWith(extensions: [driverSkin]),
            home: const AppScaffold(
              currentIndex: 0,
              child: Center(child: Text('Driver Home')),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(FluidCurvedNavBar), findsOneWidget);
      expect(find.byKey(const Key('ripple_tablet_side_rail')), findsNothing);
      expect(find.byKey(const Key('appbar_logout_btn')), findsOneWidget);

      // 2. Landscape Tablet width (1024x768) -> Side Rail replaces bottom bar
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authNotifierProvider.overrideWith((_) => _StubAuthNotifier(driverAuth)),
            syncWorkerProvider.overrideWith((_) => _StubSyncWorker()),
            pushNotificationServiceProvider.overrideWith((_) => _StubPushService()),
          ],
          child: MaterialApp(
            theme: ThemeData.light().copyWith(extensions: [driverSkin]),
            home: const AppScaffold(
              currentIndex: 0,
              child: Center(child: Text('Driver Home Tablet')),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('ripple_tablet_side_rail')), findsOneWidget);
      expect(find.byKey(const Key('tablet_rail_quick_action_btn')), findsOneWidget);
      expect(find.byType(FluidCurvedNavBar), findsNothing);
      expect(find.byKey(const Key('appbar_logout_btn')), findsOneWidget);
    });

    testWidgets('WorkspaceScreen renders Fresh Software Onboarding Hero when 0 companies exist', (tester) async {
      tester.view.physicalSize = const Size(430, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const zeroCompanyAuth = AuthState(
        isAuthenticated: true,
        token: 'tok',
        user: UserProfile(id: 1, name: 'Super Admin', username: 'admin', role: 'superAdmin'),
        companies: [],
        activeCompany: null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localDatabaseProvider.overrideWithValue(_StubLocalDb()),
            apiClientProvider.overrideWithValue(_AuditFakeApiClient()),
            authNotifierProvider.overrideWith((_) => _StubAuthNotifier(zeroCompanyAuth)),
          ],
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: [RippleSkin.forRole(RippleRole.admin, Brightness.light)],
            ),
            home: const WorkspaceScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('fresh_workspace_onboarding_hero')), findsOneWidget);
      expect(find.text('Set Up Your First Company'), findsOneWidget);
      expect(find.text('Bulk Water Tankers'), findsOneWidget);
      expect(find.text('Cafe & Bakery POS'), findsOneWidget);
      expect(find.text('Revenue Share & Multi-Vertical Insights'), findsNothing);
    });

    testWidgets('SuppliersScreen renders KPI tiles, search & vendor cards on tablet without overflow', (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const adminAuth = AuthState(
        isAuthenticated: true,
        token: 'tok',
        user: UserProfile(id: 1, name: 'Admin', username: 'admin', role: 'superAdmin'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localDatabaseProvider.overrideWithValue(_StubLocalDb()),
            apiClientProvider.overrideWithValue(_AuditFakeApiClient()),
            authNotifierProvider.overrideWith((_) => _StubAuthNotifier(adminAuth)),
          ],
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: [RippleSkin.forRole(RippleRole.admin, Brightness.light)],
            ),
            home: const SuppliersScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Suppliers Directory'), findsOneWidget);
      expect(find.text('Sri Murugan Borewells'), findsOneWidget);
      expect(find.text('Kaveri Packaging Co'), findsOneWidget);
      expect(find.text('Pay'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('WorkspaceScreen shows Edit Branch button and Edit Branch modal pre-populates fields cleanly', (tester) async {
      tester.view.physicalSize = const Size(430, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const sampleBranch = BranchInfo(
        id: 14,
        name: 'North Depot',
        code: 'NDEP',
        branchType: 'depot',
        address: 'Perundurai Road, Erode',
        phone: '9842109988',
        email: 'north@dk.in',
      );
      const sampleCompany = CompanyInfo(
        id: 5,
        name: 'DK Mineral Water',
        industry: 'packaged_water',
        branches: [sampleBranch],
      );
      const authWithBranch = AuthState(
        isAuthenticated: true,
        token: 'tok',
        user: UserProfile(id: 1, name: 'Admin', username: 'admin', role: 'superAdmin'),
        companies: [sampleCompany],
        activeCompany: sampleCompany,
        activeBranch: sampleBranch,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localDatabaseProvider.overrideWithValue(_StubLocalDb()),
            apiClientProvider.overrideWithValue(_AuditFakeApiClient()),
            authNotifierProvider.overrideWith((_) => _StubAuthNotifier(authWithBranch)),
          ],
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: [RippleSkin.forRole(RippleRole.admin, Brightness.light)],
            ),
            home: const WorkspaceScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final editBtn = find.byKey(const Key('workspace_edit_branch_btn'));
      expect(editBtn, findsOneWidget);

      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      expect(find.text('Edit Company Branch'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'North Depot'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'NDEP'), findsOneWidget);
      expect(find.byKey(const Key('save_edit_branch_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('WorkspaceScreen renders bespoke VerticalVectorIllustration on Tablet and Mobile without overflow', (tester) async {
      const multiVerticalAuth = AuthState(
        isAuthenticated: true,
        token: 'tok',
        user: UserProfile(id: 1, name: 'Admin', username: 'admin', role: 'superAdmin'),
        companies: [
          CompanyInfo(
            id: 1,
            name: 'ARAN CAFE',
            code: 'AC1',
            industry: 'cafe_bakery',
            branches: [BranchInfo(id: 10, name: 'branch 2', code: 'BR2')],
          ),
          CompanyInfo(
            id: 2,
            name: 'DRINKAA MINERAL WATER',
            code: 'DRINK',
            industry: 'packaged_water',
            branches: [BranchInfo(id: 11, name: 'Main Branch', code: 'MAIN', isMain: true)],
          ),
          CompanyInfo(
            id: 3,
            name: 'SRI THIRUCHENDUR MURUGAN WATER SUPPLIERS',
            code: 'STMW',
            industry: 'bulk_water',
            branches: [BranchInfo(id: 12, name: 'Main Branch', code: 'MAIN', isMain: true)],
          ),
        ],
        activeCompany: CompanyInfo(
          id: 1,
          name: 'ARAN CAFE',
          code: 'AC1',
          industry: 'cafe_bakery',
          branches: [BranchInfo(id: 10, name: 'branch 2', code: 'BR2')],
        ),
        activeBranch: BranchInfo(id: 10, name: 'branch 2', code: 'BR2'),
      );

      for (final viewport in [const Size(1100, 900), const Size(400, 900)]) {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              localDatabaseProvider.overrideWithValue(_StubLocalDb()),
              apiClientProvider.overrideWithValue(_AuditFakeApiClient()),
              authNotifierProvider.overrideWith((_) => _StubAuthNotifier(multiVerticalAuth)),
            ],
            child: MaterialApp(
              theme: ThemeData.light().copyWith(
                extensions: [RippleSkin.forRole(RippleRole.admin, Brightness.light)],
              ),
              home: const WorkspaceScreen(),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(VerticalVectorIllustration), findsAtLeastNWidgets(1));
        expect(find.text('branch 2'), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);
      }
    });
  });
}
