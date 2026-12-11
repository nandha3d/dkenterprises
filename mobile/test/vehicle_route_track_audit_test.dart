import 'dart:typed_data';
import 'package:dk_track_mobile/core/gps/gps_pinger.dart';
import 'package:dk_track_mobile/core/gps/gps_service.dart';
import 'package:dk_track_mobile/core/network/api_client.dart';
import 'package:dk_track_mobile/core/network/api_endpoints.dart';
import 'package:dk_track_mobile/core/network/api_result.dart';
import 'package:dk_track_mobile/core/providers.dart';
import 'package:dk_track_mobile/core/theme/app_theme.dart';
import 'package:dk_track_mobile/features/auth/domain/auth_models.dart';
import 'package:dk_track_mobile/models/models.dart';
import 'package:dk_track_mobile/screens/fleet_gps_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Uint8List _kTransparentPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _StubTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_kTransparentPng);
}

class _StubAdapter implements GpsHardwareAdapter {
  double lat = 9.9252;
  double lng = 78.1198;

  @override
  bool get isMobileHardware => true;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.always;

  @override
  Future<LocationPermission> requestPermission() async => LocationPermission.always;

  @override
  Future<bool> hasAlwaysPermission() async => true;

  @override
  Future<bool> requestAlwaysPermission() async => true;

  @override
  Future<void> ensureNotificationPermissionForForegroundService() async {}

  @override
  Future<Position?> getCurrentPosition() async => Position(
        longitude: lng,
        latitude: lat,
        timestamp: DateTime(2026, 12, 5, 9, 30),
        accuracy: 4.0,
        altitude: 120.0,
        altitudeAccuracy: 1.0,
        heading: 88.0,
        headingAccuracy: 1.0,
        speed: 10.0,
        speedAccuracy: 1.0,
      );

  @override
  Future<Position?> getLastKnownPosition() => getCurrentPosition();

  @override
  Stream<Position> positionStream({bool enableBackgroundForegroundService = false}) =>
      const Stream<Position>.empty();

  @override
  Stream<ServiceStatus> serviceStatusStream() =>
      const Stream<ServiceStatus>.empty();

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Future<bool> openAppSettings() async => true;
}

class _TrackAuditApiClient implements ApiClient {
  bool failPings = false;
  final List<Map<String, dynamic>> singlePings = [];
  final List<List<Map<String, dynamic>>> batchFlushes = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<ApiResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.fleetTracks) {
      return ApiSuccess(
        fromJson({
          'success': true,
          'data': {
            'vehicle': {
              'vehicle_type': 'route',
              'vehicle_id': 7,
              'route_name': 'Madurai North Can Van',
            },
            'date': '2026-12-05',
            'summary': {
              'total_points': 3,
              'total_distance_km': 4.85,
              'max_speed_kmh': 42.0,
              'stop_count': 1,
            },
            'polyline': [
              {'lat': 9.9200, 'lng': 78.1100},
              {'lat': 9.9260, 'lng': 78.1180},
              {'lat': 9.9320, 'lng': 78.1250},
            ],
            'stops': [
              {
                'latitude': 9.9260,
                'longitude': 78.1180,
                'customer_name': 'Meenakshi Hotel',
                'duration_minutes': 8,
              }
            ],
            'points': [
              {'latitude': 9.9200, 'longitude': 78.1100, 'speed_kmh': 25.0},
              {'latitude': 9.9260, 'longitude': 78.1180, 'speed_kmh': 0.0},
              {'latitude': 9.9320, 'longitude': 78.1250, 'speed_kmh': 42.0},
            ],
          },
        }),
      );
    }
    return ApiSuccess(fromJson(<String, dynamic>{'data': <String, dynamic>{}}));
  }

  @override
  Future<ApiResult<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    String? idempotencyKey,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.fleetPing) {
      if (failPings) {
        return const ApiFailure(
          NetworkFailure(message: 'Offline', isNetworkError: true),
        );
      }
      if (data is Map) {
        singlePings.add(Map<String, dynamic>.from(data));
      }
      return ApiSuccess(fromJson({'success': true, 'data': {'track_id': singlePings.length}}));
    }
    if (path == ApiEndpoints.fleetPingBatch) {
      final rawPts = (data is Map ? data['points'] : null) as List<dynamic>? ?? const [];
      batchFlushes.add(rawPts.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
      return ApiSuccess(fromJson({'success': true, 'data': {'recorded_count': rawPts.length}}));
    }
    return ApiSuccess(fromJson(<String, dynamic>{'success': true}));
  }
}

void main() {
  test('GpsPinger records offline tracks zero-loss and flushes batch when back online', () async {
    final client = _TrackAuditApiClient();
    final adapter = _StubAdapter();
    final pinger = GpsPinger(client, GpsService(adapter: adapter));

    client.failPings = true;
    await pinger.syncSession(
      const AuthState(
        isAuthenticated: true,
        token: 'drv-token',
        user: UserProfile(
          id: 2,
          name: 'S. Karthik',
          username: 'driver',
          role: 'deliveryDriver',
        ),
      ),
    );
    pinger.setActiveVehicle(vehicleType: 'route', vehicleId: 7, tripId: 41);

    adapter.lat = 9.9270;
    await pinger.checkNow(requestIfDenied: false);

    expect(pinger.pendingTrackCount, greaterThanOrEqualTo(1));

    // Reconnect and verify automatic batch flush on next checkNow
    client.failPings = false;
    adapter.lat = 9.9300;
    await pinger.checkNow(requestIfDenied: false);

    expect(pinger.pendingTrackCount, 0);
    expect(client.singlePings, isNotEmpty);
    expect(client.singlePings.last['vehicle_id'], 7);
    expect(client.singlePings.last['trip_id'], 41);
    expect(client.singlePings.last['recorded_at'], isNotNull);
    expect(client.batchFlushes, isNotEmpty);

    await pinger.stop();
    pinger.dispose();
  });

  testWidgets('FleetGpsScreen loads recorded route trail polyline & audit summary and closes cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final client = _TrackAuditApiClient();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          apiClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp(
          theme: AppTheme.themeForRole(RippleRole.admin, Brightness.light),
          home: FleetGpsScreen(
            isTamil: false,
            initialMode: FleetViewMode.packagedWater,
            activeRole: UserRole.superAdmin,
            skipInitialFetch: true,
            tileProvider: _StubTileProvider(),
            initialCustomers: const [
              {
                'id': 1,
                'name': 'Meenakshi Hotel',
                'latitude': 9.9260,
                'longitude': 78.1180,
                'geofence_radius': 150,
                'total_paid': 5000,
                'due_amount': 0,
              }
            ],
            initialVehicles: const [
              {
                'id': 7,
                '_vtype': 'route',
                'route_name': 'Madurai North Can Van',
                'vehicle_no': 'TN-58-CW-0707',
                'driver_name': 'S. Karthik',
                'latitude': 9.9320,
                'longitude': 78.1250,
                'current_speed': 30,
              }
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap the Trail icon button in the bottom driver strip
    await tester.tap(find.byKey(const ValueKey('fleet_strip_trail_btn_route_7')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fleet_route_audit_card')), findsOneWidget);
    expect(find.text('4.85 km'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.byType(PolylineLayer), findsOneWidget);
    expect(find.byKey(const Key('fleet_route_replay_btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('fleet_route_audit_close_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fleet_route_audit_card')), findsNothing);
    expect(find.byType(PolylineLayer), findsNothing);
  });
}
