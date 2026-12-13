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
import 'package:dk_track_mobile/features/expenses/presentation/quick_expense_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ExpenseFakeApiClient implements ApiClient {
  final List<({String path, Map<String, dynamic> data})> posts = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<ApiResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.expensesAccountsSummary) {
      return ApiSuccess(
        fromJson({
          'data': {
            'accounts': [
              {'id': 1, 'name': 'CASH', 'opening': 0, 'current': 4200},
              {'id': 2, 'name': 'Main Bank Account', 'opening': 0, 'current': 12500},
            ],
            'total_in': 0,
            'total_out': 0,
          },
        }),
      );
    }
    if (path == ApiEndpoints.expenseCategories) {
      return ApiSuccess(
        fromJson({
          'data': [
            {'id': 1, 'name': 'Fuel / Diesel'},
            {'id': 2, 'name': 'Food & Tea'},
            {'id': 3, 'name': 'Milk / Supplies'},
          ],
        }),
      );
    }
    return ApiSuccess(fromJson({'data': {}}));
  }

  @override
  Future<ApiResult<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    String? idempotencyKey,
    required T Function(dynamic data) fromJson,
  }) async {
    final map = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    posts.add((path: path, data: map));
    return ApiSuccess(fromJson({'success': true, 'data': {'id': posts.length}}));
  }
}

class _ExpenseFakeLocalDatabase implements LocalDatabase {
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

class _ExpenseFakeSyncWorker extends ChangeNotifier implements SyncWorker {
  @override
  SyncState get state => const SyncState(status: SyncStatus.synced);

  @override
  Future<void> refreshPendingCount() async {}

  @override
  Future<void> drainOutbox() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ExpenseFakeAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  _ExpenseFakeAuthNotifier(super.initial);

  @override
  Future<void> checkInitialAuth() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrapExpenseApp({
  required SharedPreferences prefs,
  required _ExpenseFakeLocalDatabase fakeDb,
  required _ExpenseFakeApiClient fakeApi,
  required AuthState authState,
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      secureStorageProvider.overrideWithValue(
        SecureStorageService(const FlutterSecureStorage(), prefs),
      ),
      localDatabaseProvider.overrideWithValue(fakeDb),
      apiClientProvider.overrideWithValue(fakeApi),
      syncWorkerProvider.overrideWith((_) => _ExpenseFakeSyncWorker()),
      authNotifierProvider.overrideWith((_) => _ExpenseFakeAuthNotifier(authState)),
    ],
    child: MaterialApp(
      theme: AppTheme.themeForRole(RippleRole.admin, Brightness.light),
      home: const QuickExpenseScreen(),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Phone: defaults to Quick Multi-Row with top account, single rows, and Save All',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final fakeDb = _ExpenseFakeLocalDatabase();
    final fakeApi = _ExpenseFakeApiClient();

    const company = CompanyInfo(id: 1, name: 'Aran Cafe', code: 'AC1', industry: 'cafe_bakery');
    const user = UserProfile(id: 1, name: 'Admin', username: 'admin', role: 'admin', roleLabel: 'Owner');
    const authState = AuthState(
      isAuthenticated: true,
      token: 'test-token',
      user: user,
      roles: ['Admin'],
      companies: [company],
      activeCompany: company,
    );

    await tester.pumpWidget(
      _wrapExpenseApp(prefs: prefs, fakeDb: fakeDb, fakeApi: fakeApi, authState: authState),
    );
    await tester.pumpAndSettle();

    // Opens in Quick Rows mode by default + shows top Expense Account selector
    expect(find.text('Quick Rows'), findsOneWidget);
    expect(find.text('Detailed'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Expense Account'), findsOneWidget);
    expect(find.text('Add Row'), findsOneWidget);

    // Select Expense Account at the top
    await tester.tap(find.text('CASH').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Main Bank Account').last);
    await tester.pumpAndSettle();

    // Fill Row #1 Item & Amount
    await tester.enterText(find.widgetWithText(TextFormField, 'e.g. Milk, Diesel').first, 'Fresh Milk');
    await tester.enterText(find.widgetWithText(TextFormField, '0').first, '450');
    await tester.pump();

    // Add Row #2 and fill Item & Amount
    await tester.ensureVisible(find.text('Add Row'));
    await tester.tap(find.text('Add Row'));
    await tester.pumpAndSettle();

    expect(find.text('#2'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'e.g. Milk, Diesel').last, 'Diesel');
    await tester.enterText(find.widgetWithText(TextFormField, '0').last, '1000');
    await tester.pump();

    expect(find.text('Total ₹1450'), findsOneWidget);

    // Save All posts both rows to expenses/batch using selected top account
    await tester.tap(find.text('Save All (2)'));
    await tester.pumpAndSettle();

    expect(fakeApi.posts, hasLength(1));
    expect(fakeApi.posts.single.path, ApiEndpoints.expensesBatch);
    final rows = fakeApi.posts.single.data['rows'] as List<dynamic>;
    expect(rows, hasLength(2));
    expect((rows[0] as Map)['payment_account'], 'Main Bank Account');
    expect((rows[0] as Map)['account_id'], 2);
    expect((rows[0] as Map)['description'], 'Fresh Milk');
    expect((rows[0] as Map)['amount'], 450.0);
    expect((rows[1] as Map)['description'], 'Diesel');
    expect((rows[1] as Map)['amount'], 1000.0);
  });

  testWidgets('Tablet: renders single-row table and switches cleanly to Full Detailed mode',
      (tester) async {
    tester.view.physicalSize = const Size(900, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final fakeDb = _ExpenseFakeLocalDatabase();
    final fakeApi = _ExpenseFakeApiClient();

    const company = CompanyInfo(id: 1, name: 'Aran Cafe', code: 'AC1', industry: 'cafe_bakery');
    const user = UserProfile(id: 1, name: 'Admin', username: 'admin', role: 'admin', roleLabel: 'Owner');
    const authState = AuthState(
      isAuthenticated: true,
      token: 'test-token',
      user: user,
      roles: ['Admin'],
      companies: [company],
      activeCompany: company,
    );

    await tester.pumpWidget(
      _wrapExpenseApp(prefs: prefs, fakeDb: fakeDb, fakeApi: fakeApi, authState: authState),
    );
    await tester.pumpAndSettle();

    // Wide single-row header is visible on tablet
    expect(find.text('Item / Expense'), findsOneWidget);
    expect(find.text('Mode of Payment'), findsOneWidget);

    // Switch to Detailed mode
    await tester.tap(find.text('Detailed'));
    await tester.pumpAndSettle();

    expect(find.text('Save & Next'), findsOneWidget);
    await tester.tap(find.text('+₹500'));
    await tester.pump();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Item / Expense Name'),
      'Repair Valve',
    );
    await tester.tap(find.text('Save & Next'));
    await tester.pumpAndSettle();

    expect(fakeApi.posts, hasLength(1));
    expect(fakeApi.posts.single.path, ApiEndpoints.expenses);
    expect(fakeApi.posts.single.data['amount'], 500.0);
    expect(fakeApi.posts.single.data['payment_account'], 'CASH');
    expect(fakeApi.posts.single.data['payment_mode'], 'Cash');
    expect(fakeApi.posts.single.data['description'], 'Repair Valve');
  });
}
