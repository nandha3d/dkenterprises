import 'package:dk_track_mobile/core/network/api_client.dart';
import 'package:dk_track_mobile/core/network/api_endpoints.dart';
import 'package:dk_track_mobile/core/network/api_result.dart';
import 'package:dk_track_mobile/core/providers.dart';
import 'package:dk_track_mobile/core/storage/secure_storage_service.dart';
import 'package:dk_track_mobile/core/theme/app_theme.dart';
import 'package:dk_track_mobile/features/auth/data/auth_repository.dart';
import 'package:dk_track_mobile/features/auth/domain/auth_models.dart';
import 'package:dk_track_mobile/features/auth/presentation/login_screen.dart';
import 'package:dk_track_mobile/features/profile/presentation/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _store[key];

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _store.remove(key);
  }
}

class _PasswordStubApiClient extends ApiClient {
  _PasswordStubApiClient(super.storage);

  String? lastPostPath;
  Map<String, dynamic>? lastPostData;

  @override
  Future<ApiResult<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    String? idempotencyKey,
    required T Function(dynamic data) fromJson,
  }) async {
    lastPostPath = path;
    lastPostData = data is Map<String, dynamic> ? data : null;

    if (path == ApiEndpoints.forgotPassword) {
      return ApiSuccess(fromJson({
        'success': true,
        'message': 'Password reset link has been sent to your registered email address.',
      }));
    }
    if (path == ApiEndpoints.changePassword) {
      return ApiSuccess(fromJson({
        'success': true,
        'message': 'Password changed successfully.',
      }));
    }
    return ApiSuccess(fromJson({'success': true}));
  }
}

class _TestAuthNotifier extends AuthNotifier {
  _TestAuthNotifier(super.client, super.storage, AuthState initialState) {
    state = initialState;
  }

  @override
  Future<void> checkInitialAuth() async {}
}

void main() {
  testWidgets('LoginScreen exposes Forgot Password dialog and submits reset request',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = SecureStorageService(_MemorySecureStorage(), prefs);
    final apiClient = _PasswordStubApiClient(storage);
    final notifier = _TestAuthNotifier(apiClient, storage, const AuthState());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureStorageProvider.overrideWithValue(storage),
          apiClientProvider.overrideWithValue(apiClient),
          authNotifierProvider.overrideWith((ref) => notifier),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const LoginScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final forgotBtn = find.text('Forgot Password?');
    expect(forgotBtn, findsOneWidget);

    await tester.ensureVisible(forgotBtn);
    await tester.tap(forgotBtn);
    await tester.pumpAndSettle();

    expect(find.text('Forgot Password'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Email / Username / Phone'),
      'staff@example.com',
    );
    await tester.tap(find.text('Send Reset Link'));
    await tester.pumpAndSettle();

    expect(apiClient.lastPostPath, ApiEndpoints.forgotPassword);
    expect(
      find.text('Password reset link has been sent to your registered email address.'),
      findsOneWidget,
    );
  });

  testWidgets('ProfileScreen exposes Change Password dialog and validates inputs',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = SecureStorageService(_MemorySecureStorage(), prefs);
    final apiClient = _PasswordStubApiClient(storage);
    final notifier = _TestAuthNotifier(
      apiClient,
      storage,
      const AuthState(
        isAuthenticated: true,
        user: UserProfile(
          id: 10,
          name: 'Field Staff',
          username: 'staff1',
          email: 'staff@example.com',
          role: 'agent',
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          secureStorageProvider.overrideWithValue(storage),
          apiClientProvider.overrideWithValue(apiClient),
          authNotifierProvider.overrideWith((ref) => notifier),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ProfileScreen(embedded: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final changeTile = find.text('Change Password');
    expect(changeTile, findsOneWidget);

    await tester.ensureVisible(changeTile);
    await tester.tap(changeTile);
    await tester.pumpAndSettle();

    expect(find.text('Update Password'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Current Password'),
      'oldpass123',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'New Password'),
      'newpass123',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm New Password'),
      'newpass123',
    );

    await tester.tap(find.text('Update Password'));
    await tester.pumpAndSettle();

    expect(apiClient.lastPostPath, ApiEndpoints.changePassword);
    expect(apiClient.lastPostData?['current_password'], 'oldpass123');
    expect(apiClient.lastPostData?['password'], 'newpass123');
  });
}
