import 'package:dk_track_mobile/core/network/api_client.dart';
import 'package:dk_track_mobile/core/network/api_endpoints.dart';
import 'package:dk_track_mobile/core/network/api_result.dart';
import 'package:dk_track_mobile/core/providers.dart';
import 'package:dk_track_mobile/core/storage/secure_storage_service.dart';
import 'package:dk_track_mobile/features/auth/data/auth_repository.dart';
import 'package:dk_track_mobile/features/auth/domain/auth_models.dart';
import 'package:dk_track_mobile/features/hrm/presentation/attendance_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage extends FlutterSecureStorage {
  final Map<String, String> _map = {};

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
      _map.remove(key);
    } else {
      _map[key] = value;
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
      _map[key];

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
    _map.remove(key);
  }
}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(
    super.client,
    super.storage, {
    required AuthState initialState,
  }) {
    state = initialState;
  }

  @override
  Future<void> checkInitialAuth() async {}
}

class _FakeGeofenceApiClient extends ApiClient {
  _FakeGeofenceApiClient(super.storage, {required this.strictMode, required this.distanceMeters, required this.withinGeofence, required this.canManage});

  bool strictMode;
  int distanceMeters;
  bool withinGeofence;
  bool canManage;
  Map<String, dynamic>? lastSavedGeofencePayload;

  @override
  Future<ApiResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.attendanceStatus) {
      return ApiSuccess(
        fromJson({
          'success': true,
          'data': {
            'employee_id': 1,
            'employee_name': canManage ? 'Admin User' : 'Field Driver',
            'employee_code': 'EMP-001',
            'date': '2026-12-05',
            'is_checked_in': false,
            'worked_seconds': 0,
            'can_manage_geofence': canManage,
            'geofence': {
              'is_configured': true,
              'scope': 'company',
              'branch_id': null,
              'depot_name': 'Main Plant Gate',
              'latitude': 11.3410,
              'longitude': 77.7172,
              'radius_meters': 150,
              'geofence_enabled': true,
              'strict_mode': strictMode,
              'block_mock_gps': true,
              'zones': [
                {
                  'id': 'company:1',
                  'name': 'Main Plant Gate',
                  'latitude': 11.3410,
                  'longitude': 77.7172,
                  'radius_meters': 150,
                  'geofence_enabled': true,
                  'strict_mode': strictMode,
                },
              ],
              'branches': [
                {'id': 10, 'name': 'North Depot', 'radius_meters': 200, 'geofence_enabled': true, 'strict_mode': false},
              ],
            },
            'current_location': {
              'latitude': 11.3410,
              'longitude': 77.7172,
              'distance_meters': distanceMeters,
              'within_geofence': withinGeofence,
            },
            'today_timeline': [],
            'weekly_hours': [],
          },
        }),
      );
    }
    return ApiSuccess(fromJson({'success': true, 'data': {}}));
  }

  @override
  Future<ApiResult<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    String? idempotencyKey,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.attendanceGeofence && data is Map) {
      lastSavedGeofencePayload = Map<String, dynamic>.from(data);
      return ApiSuccess(
        fromJson({
          'success': true,
          'data': {
            'depot_name': data['depot_name'] ?? 'Updated Gate',
            'latitude': data['latitude'],
            'longitude': data['longitude'],
            'radius_meters': data['radius_meters'],
            'strict_mode': data['strict_mode'],
            'geofence_enabled': data['geofence_enabled'],
          },
        }),
      );
    }
    return ApiSuccess(fromJson({'success': true, 'data': {}}));
  }
}

Future<Widget> _buildTestApp({
  required _FakeGeofenceApiClient client,
  required AuthState authState,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final storage = SecureStorageService(_MemStorage(), prefs);

  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      secureStorageProvider.overrideWithValue(storage),
      apiClientProvider.overrideWithValue(client),
      authNotifierProvider.overrideWith(
        (ref) => _FakeAuthNotifier(client, storage, initialState: authState),
      ),
    ],
    child: const MaterialApp(
      home: AttendanceScreen(),
    ),
  );
}

void main() {
  testWidgets('Admin sees Set Fence controls and can save geofence point', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = SecureStorageService(_MemStorage(), prefs);
    final client = _FakeGeofenceApiClient(
      storage,
      strictMode: true,
      distanceMeters: 25,
      withinGeofence: true,
      canManage: true,
    );

    const adminAuth = AuthState(
      isAuthenticated: true,
      token: 'admin-token',
      user: UserProfile(
        id: 1,
        name: 'DK Admin',
        username: 'admin',
        role: 'superAdmin',
      ),
      roles: ['superAdmin'],
      permissions: ['*'],
    );

    await tester.pumpWidget(await _buildTestApp(client: client, authState: adminAuth));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attendance_configure_geofence_btn')), findsOneWidget);
    expect(find.byKey(const Key('attendance_set_fence_card_btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('attendance_configure_geofence_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Configure Attendance Geofence'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('geofence_zone_name_input')), 'RO Gate West');
    await tester.tap(find.text('300m'));
    await tester.pumpAndSettle();

    final saveBtn = find.byKey(const Key('geofence_save_btn'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(client.lastSavedGeofencePayload, isNotNull);
    expect(client.lastSavedGeofencePayload!['depot_name'], 'RO Gate West');
    expect(client.lastSavedGeofencePayload!['radius_meters'], 300);
  });

  testWidgets('Non-admin driver does not see configure fence button and strict outside punch shows block warning', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = SecureStorageService(_MemStorage(), prefs);
    final client = _FakeGeofenceApiClient(
      storage,
      strictMode: true,
      distanceMeters: 420,
      withinGeofence: false,
      canManage: false,
    );

    const driverAuth = AuthState(
      isAuthenticated: true,
      token: 'driver-token',
      user: UserProfile(
        id: 2,
        name: 'S. Karthik',
        username: 'driver',
        role: 'deliveryDriver',
      ),
      roles: ['deliveryDriver'],
      permissions: [],
    );

    await tester.pumpWidget(await _buildTestApp(client: client, authState: driverAuth));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attendance_configure_geofence_btn')), findsNothing);
    expect(find.byKey(const Key('attendance_set_fence_card_btn')), findsNothing);
    expect(find.textContaining('Strict Mode Blocking'), findsOneWidget);

    await tester.tap(find.text('PUNCH CHECK-IN (GEOFENCE VERIFIED)'));
    await tester.pump();
    expect(find.textContaining('Strict Geofence Active'), findsOneWidget);
  });
}
