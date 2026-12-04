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
              {'id': 2, 'name': 'Main Bank', 'opening': 0, 'current': 12500},
            ],
            'expense_categories': [
              {'id': 10, 'name': 'Fuel / Diesel'},
              {'id': 11, 'name': 'Food & Tea'},
              {'id': 12, 'name': 'Supplies'},
            ],
            'company_tags': ['MAIN BRANCH', 'DEPOT'],
            'vehicle_staff_tags': ['Van 01', 'Route Staff'],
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
            {'id': 10, 'name': 'Fuel / Diesel'},
            {'id': 11, 'name': 'Food & Tea'},
            {'id': 12, 'name': 'Supplies'},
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

Future<void> _pumpExpenseScreen(
  WidgetTester tester, {
  required Size size,
  required _ExpenseFakeApiClient fakeApi,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final prefs = await SharedPreferences.getInstance();
  final fakeDb = _ExpenseFakeLocalDatabase();

  const company = CompanyInfo(id: 1, name: 'Main Branch', code: 'MAIN', industry: 'general');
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
    ProviderScope(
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
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'Phone: QuickExpenseScreen defaults to Multi-Row Quick with top Expense Account and submits multiple single-row expenses',
      (tester) async {
    final fakeApi = _ExpenseFakeApiClient();
    await _pumpExpenseScreen(tester, size: const Size(390, 844), fakeApi: fakeApi);

    // Default mode is Multi-Row Quick, with Expense Account at top
    expect(find.text('Multi-Row Quick'), findsOneWidget);
    expect(find.text('Full Detailed'), findsOneWidget);
    expect(find.text('Expense Account (Paid From)'), findsOneWidget);
    expect(find.text('Add Row'), findsOneWidget);
    expect(find.text('Save All (1)'), findsOneWidget);

    // Select Expense Account at top -> Main Bank
    await tester.tap(find.text('CASH · ₹4200'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Main Bank · ₹12500').last);
    await tester.pumpAndSettle();

    // Fill Row #1 (Item + Amount)
    await tester.enterText(find.widgetWithText(TextFormField, 'Item / Expense').first, 'Van Diesel');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount').first, '850');
    await tester.pump();

    // Add Row #2 and fill it cleanly
    await tester.tap(find.text('Add Row'));
    await tester.pumpAndSettle();
    expect(find.text('Save All (2)'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Item / Expense').last, 'Staff Tea');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount').last, '150');
    await tester.pump();
    expect(find.text('Total ₹1000'), findsWidgets);

    // Submit batch of 2 single-row expenses
    await tester.tap(find.text('Save All (2)'));
    await tester.pumpAndSettle();

    expect(fakeApi.posts, hasLength(1));
    expect(fakeApi.posts.single.path, ApiEndpoints.expensesBatch);
    final postedRows = fakeApi.posts.single.data['rows'] as List<dynamic>;
    expect(postedRows, hasLength(2));
    expect(postedRows[0]['payment_account'], 'Main Bank');
    expect(postedRows[0]['account_id'], 2);
    expect(postedRows[0]['description'], 'Van Diesel');
    expect(postedRows[0]['amount'], 850.0);
    expect(postedRows[0]['payment_mode'], 'UPI');
    expect(postedRows[1]['payment_account'], 'Main Bank');
    expect(postedRows[1]['description'], 'Staff Tea');
    expect(postedRows[1]['amount'], 150.0);
  });

  testWidgets(
      'Tablet: Renders horizontal table rows cleanly and allows switching to Full Detailed mode',
      (tester) async {
    final fakeApi = _ExpenseFakeApiClient();
    await _pumpExpenseScreen(tester, size: const Size(900, 700), fakeApi: fakeApi);

    // Wide screen displays horizontal table column headers
    expect(find.text('Item / Expense'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('Mode of Payment'), findsOneWidget);
    expect(find.text('Amount (₹)'), findsOneWidget);

    // Switch to Full Detailed mode
    await tester.tap(find.text('Full Detailed'));
    await tester.pumpAndSettle();

    expect(find.text('Detailed Expense Voucher'), findsOneWidget);
    expect(find.text('Save & Next'), findsOneWidget);

    // Quick amount chips + item + detailed submit
    await tester.tap(find.text('+₹500'));
    await tester.tap(find.text('+₹200'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, 'Item / Expense Name'), 'Filter Spare');
    await tester.enterText(find.widgetWithText(TextFormField, 'Bill / Voucher No'), 'BILL-88');

    await tester.tap(find.text('Save & Next'));
    await tester.pumpAndSettle();

    expect(fakeApi.posts, hasLength(1));
    expect(fakeApi.posts.single.path, ApiEndpoints.expenses);
    expect(fakeApi.posts.single.data['amount'], 700.0);
    expect(fakeApi.posts.single.data['payment_account'], 'CASH');
    expect(fakeApi.posts.single.data['payment_mode'], 'Cash');
    expect(fakeApi.posts.single.data['bill_no'], 'BILL-88');
  });
}
