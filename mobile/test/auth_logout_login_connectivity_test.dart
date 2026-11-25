import 'package:dk_track_mobile/core/network/api_client.dart';
import 'package:dk_track_mobile/core/network/api_endpoints.dart';
import 'package:dk_track_mobile/core/network/api_result.dart';
import 'package:dk_track_mobile/core/storage/local_database.dart';
import 'package:dk_track_mobile/core/storage/secure_storage_service.dart';
import 'package:dk_track_mobile/features/auth/data/auth_repository.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemorySecureStorage extends FlutterSecureStorage {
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

class _StubApiClient extends ApiClient {
  _StubApiClient(super.storage);

  String activeRole = 'superAdmin';

  @override
  Future<ApiResult<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    String? idempotencyKey,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.login) {
      final username = (data as Map)['username']?.toString() ?? 'admin';
      activeRole = username == 'driver' ? 'deliveryDriver' : 'superAdmin';
      return ApiSuccess(
        fromJson({
          'success': true,
          'data': {
            'token': 'token-$username',
            'role': activeRole,
            'user': {
              'id': username == 'driver' ? 2 : 1,
              'name': username == 'driver' ? 'S. Karthik' : 'DK Super Admin',
              'username': username,
              'role': activeRole,
              'role_slug': activeRole,
            },
            'companies': [
              {
                'id': 8,
                'code': 'DRNK',
                'trade_name': 'DRINKAA MINERAL WATER',
                'industry': 'packaged_water',
              },
            ],
          },
        }),
      );
    }
    return ApiSuccess(fromJson({'success': true}));
  }

  @override
  Future<ApiResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.me) {
      return ApiSuccess(
        fromJson({
          'success': true,
          'data': {
            'user': {
              'id': activeRole == 'deliveryDriver' ? 2 : 1,
              'name': activeRole == 'deliveryDriver' ? 'S. Karthik' : 'DK Super Admin',
              'username': activeRole == 'deliveryDriver' ? 'driver' : 'admin',
              'role': activeRole,
              'role_slug': activeRole,
            },
            'roles': [activeRole == 'deliveryDriver' ? 'Can Driver' : 'Admin'],
            'permissions': ['*'],
            'companies': [
              {
                'id': 8,
                'code': 'DRNK',
                'trade_name': 'DRINKAA MINERAL WATER',
                'industry': 'packaged_water',
                'branches': [
                  {'id': 9, 'name': 'Main branch', 'is_main': true},
                ],
                'fiscal_years': [
                  {'id': 1, 'name': 'FY 2026-27', 'is_current': true},
                ],
              },
            ],
          },
        }),
      );
    }
    return ApiSuccess(fromJson({'success': true}));
  }
}

void main() {
  test('SecureStorageService defaults and migrates dk-track.test to cloud API URL', () async {
    SharedPreferences.setMockInitialValues({'custom_server_url': 'http://dk-track.test/api/v1'});
    final prefs = await SharedPreferences.getInstance();
    final storage = SecureStorageService(_InMemorySecureStorage(), prefs);

    expect(storage.getServerUrl(), ApiEndpoints.cloudBaseUrl);
    expect(ApiEndpoints.defaultBaseUrl, ApiEndpoints.cloudBaseUrl);
  });

  test('AuthNotifier cleanly logs in, logs out, and logs back in with cleared cache', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = SecureStorageService(_InMemorySecureStorage(), prefs);
    final apiClient = _StubApiClient(storage);
    final db = LocalDatabase();
    final auth = AuthNotifier(apiClient, storage, localDb: db);

    final firstLogin = await auth.login(username: 'admin', password: 'admin');
    expect(firstLogin, isTrue);
    expect(auth.state.isAuthenticated, isTrue);
    expect(auth.state.isLoading, isFalse);
    expect(auth.state.errorMessage, isNull);
    expect(auth.state.user?.username, 'admin');

    await db.saveCache('group_workspace_insights', {'stale': true});
    await auth.logout();

    expect(auth.state.isAuthenticated, isFalse);
    expect(auth.state.user, isNull);
    expect(await storage.getToken(), isNull);
    expect(await db.getCache('group_workspace_insights'), isNull);

    final secondLogin = await auth.login(username: 'driver', password: 'driver123');
    expect(secondLogin, isTrue);
    expect(auth.state.isAuthenticated, isTrue);
    expect(auth.state.isLoading, isFalse);
    expect(auth.state.errorMessage, isNull);
    expect(auth.state.user?.username, 'driver');
  });
}
