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
              {'name': 'CASH', 'opening': 0, 'current': 4200},
              {'name': 'Kavin Axis', 'opening': 0, 'current': 12500},
            ],
            'total_in': 0,
            'total_out': 0,
          },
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('QuickExpenseScreen defaults to 1-by-1 mode and supports rapid Save & Next', (tester) async {
    tester.view.physicalSize = const Size(500, 1000);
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

    // Opens in Quick Expense (1-by-1) mode by default even for Admin
    expect(find.text('Quick Expense'), findsOneWidget);
    expect(find.text('Save & Next'), findsOneWidget);

    // Quick amount chips accumulate amount cleanly
    await tester.tap(find.text('+₹500'));
    await tester.tap(find.text('+₹200'));
    await tester.pump();
    expect(find.widgetWithText(TextFormField, '700'), findsOneWidget);

    // 1-tap category, account & staff selection
    await tester.tap(find.text('Food & Tea'));
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('GPAY - KAVIN AXIS'),
      find.byType(ListView).first,
      const Offset(0, -150),
    );
    await tester.tap(find.text('GPAY - KAVIN AXIS'));
    await tester.tap(find.text('SURESH'));
    await tester.pump();

    // Save & Next submits immediately and clears amount for next rapid entry
    await tester.tap(find.text('Save & Next'));
    await tester.pumpAndSettle();

    expect(fakeApi.posts, hasLength(1));
    expect(fakeApi.posts.single.path, ApiEndpoints.expenses);
    expect(fakeApi.posts.single.data['entry_type'], 'OUT');
    expect(fakeApi.posts.single.data['amount'], 700.0);
    expect(fakeApi.posts.single.data['category'], 'Food & Tea');
    expect(fakeApi.posts.single.data['payment_account'], 'GPAY - KAVIN AXIS');
    expect(fakeApi.posts.single.data['vehicle_or_staff_tag'], 'SURESH');
    expect(find.text('Session: 1 saved'), findsOneWidget);
    expect(find.text('-₹700'), findsOneWidget);

    // Switch to Sheet Batch mode cleanly and check Add Row button text
    await tester.tap(find.text('Sheet Batch'));
    await tester.pumpAndSettle();
    expect(find.text('2026 Accounts Sheet Batch'), findsOneWidget);
    expect(find.text('+ + Add Row'), findsNothing);
    expect(find.text('Add Row'), findsOneWidget);
  });
}
