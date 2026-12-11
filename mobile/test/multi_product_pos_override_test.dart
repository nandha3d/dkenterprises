import 'package:dk_track_mobile/core/network/api_client.dart';
import 'package:dk_track_mobile/core/network/api_endpoints.dart';
import 'package:dk_track_mobile/core/network/api_result.dart';
import 'package:dk_track_mobile/core/providers.dart';
import 'package:dk_track_mobile/core/storage/local_database.dart';
import 'package:dk_track_mobile/core/storage/secure_storage_service.dart';
import 'package:dk_track_mobile/core/sync/sync_worker.dart';
import 'package:dk_track_mobile/core/theme/app_theme.dart';
import 'package:dk_track_mobile/features/auth/data/auth_repository.dart';
import 'package:dk_track_mobile/features/auth/domain/auth_models.dart';
import 'package:dk_track_mobile/features/operations/presentation/can_sales_screen.dart';
import 'package:dk_track_mobile/features/sales/presentation/new_sale_bill_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestFakeApiClient implements ApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<ApiResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.products) {
      return ApiSuccess(
        fromJson({
          'data': [
            {'id': 1, 'name': '20L Can', 'price': 35.0},
            {'id': 2, 'name': '500ml Case', 'price': 0.0},
          ],
        }),
      );
    }
    if (path == ApiEndpoints.customers) {
      return ApiSuccess(
        fromJson({
          'data': [
            {'id': 11, 'name': 'One Cup', 'master_can_rate': 35.0, 'cans_held': 5},
          ],
        }),
      );
    }
    if (path == ApiEndpoints.driverManifest) {
      return ApiSuccess(
        fromJson({
          'data': {
            'company_name': 'DK Water',
            'can_inventory': {'loaded_cans': 100, 'remaining_full_cans': 80},
            'rate_slabs': [
              {'label': 'Wholesale', 'rate': 30.0},
            ],
          },
        }),
      );
    }
    return ApiSuccess(fromJson({'data': []}));
  }
}

class _TestFakeLocalDatabase implements LocalDatabase {
  @override
  Future<void> queueMutation({
    required String id,
    required String endpoint,
    required String method,
    required Map<String, dynamic> payload,
    required String idempotencyKey,
    double? gpsLat,
    double? gpsLng,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestFakeSyncWorker extends ChangeNotifier implements SyncWorker {
  @override
  SyncState get state => const SyncState(status: SyncStatus.synced);

  @override
  Future<void> refreshPendingCount() async {}

  @override
  Future<void> drainOutbox() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestFakeAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  _TestFakeAuthNotifier(super.initial);

  @override
  Future<void> checkInitialAuth() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('NewSaleBillScreen allows multiple products and live Unit Price override', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final fakeDb = _TestFakeLocalDatabase();
    final fakeApi = _TestFakeApiClient();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureStorageProvider.overrideWithValue(
            SecureStorageService(const FlutterSecureStorage(), prefs),
          ),
          localDatabaseProvider.overrideWithValue(fakeDb),
          apiClientProvider.overrideWithValue(fakeApi),
          syncWorkerProvider.overrideWith((_) => _TestFakeSyncWorker()),
        ],
        child: MaterialApp(
          theme: AppTheme.themeForRole(RippleRole.admin, Brightness.light),
          home: const NewSaleBillScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bill Items (1)'), findsOneWidget);

    final priceField = find.widgetWithText(TextFormField, '35.00');
    expect(priceField, findsOneWidget);
    await tester.enterText(priceField, '50');
    await tester.pump();
    expect(find.text('₹50.00'), findsWidgets);

    await tester.tap(find.text('Add Product'));
    await tester.pumpAndSettle();
    expect(find.text('Bill Items (2)'), findsOneWidget);
  });

  testWidgets('CanSalesScreen supports adding multiple water container SKUs to one bill', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final fakeDb = _TestFakeLocalDatabase();
    final fakeApi = _TestFakeApiClient();
    const company = CompanyInfo(
      id: 3,
      name: 'DK Waters',
      code: 'DKW',
      industry: 'packaged_water',
    );
    const user = UserProfile(
      id: 1,
      name: 'Admin',
      username: 'admin',
      role: 'admin',
      roleLabel: 'Owner',
    );
    const authState = AuthState(
      isAuthenticated: true,
      token: 'test-token',
      user: user,
      roles: ['Admin'],
      companies: [company],
      activeCompany: company,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureStorageProvider.overrideWithValue(
            SecureStorageService(const FlutterSecureStorage(), prefs),
          ),
          localDatabaseProvider.overrideWithValue(fakeDb),
          apiClientProvider.overrideWithValue(fakeApi),
          syncWorkerProvider.overrideWith((_) => _TestFakeSyncWorker()),
          authNotifierProvider.overrideWith((_) => _TestFakeAuthNotifier(authState)),
        ],
        child: MaterialApp(
          theme: AppTheme.themeForRole(RippleRole.admin, Brightness.light),
          home: CanSalesScreen(
            gpsFetcher: () async => (lat: 11.34, lng: 77.71, isMocked: false),
            initialOrder: const {
              'order_id': 99,
              'order_no': 'ORD-TEST-99',
              'customer_id': 11,
              'customer_name': 'One Cup',
              'ordered_cans': 2,
              'can_rate': 35.0,
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final addExtraFinder = find.text('+ Add Extra Item (500ml / 1L / Bottle Box)');
    await tester.dragUntilVisible(
      addExtraFinder,
      find.byType(ListView).first,
      const Offset(0, -250),
    );
    await tester.ensureVisible(addExtraFinder);
    await tester.tap(addExtraFinder);
    await tester.pumpAndSettle();

    final addMultiFinder = find.text('Add to Multi-Product Bill (Sell More SKUs)');
    await tester.dragUntilVisible(
      addMultiFinder,
      find.byType(ListView).first,
      const Offset(0, -250),
    );
    await tester.ensureVisible(addMultiFinder);
    await tester.pumpAndSettle();
    await tester.tap(addMultiFinder);
    await tester.pumpAndSettle();

    expect(find.text('Added Bill Items (1)'), findsOneWidget);
    expect(find.textContaining('2 × ₹35 = ₹70'), findsOneWidget);
  });
}
