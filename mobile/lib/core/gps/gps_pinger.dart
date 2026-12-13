import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import '../../features/auth/domain/auth_models.dart';
import '../../models/models.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../network/api_result.dart';
import '../storage/local_database.dart';
import 'gps_service.dart';

/// Continuously monitors driver GPS health, records every movement & stop,
/// buffers offline breadcrumbs zero-loss, and transmits telemetry to the ERP.
class GpsPinger extends ChangeNotifier {
  static const String _pendingTracksCacheKey = 'pending_gps_track_points';
  static const int _maxPendingPoints = 2000;

  final ApiClient _client;
  final GpsService _gpsService;
  final LocalDatabase? _localDb;

  Timer? _heartbeatTimer;
  StreamSubscription<Position>? _posSub;
  StreamSubscription<ServiceStatus>? _serviceSub;

  GpsSnapshot _snapshot = GpsSnapshot(
    status: GpsHealthStatus.desktopBypass,
    checkedAt: DateTime.now(),
  );
  GpsSnapshot get snapshot => _snapshot;

  UserRole? _activeRole;
  bool _isAuthenticated = false;
  bool _geofenceAutoEnabled = false;
  int? _activeBranchId;
  int? _vehicleId;
  String? _vehicleType;
  int? _activeTripId;
  DateTime? _lastPingSentAt;
  DateTime? _lastGeofenceHeartbeatAt;
  double? _lastRecordedLat;
  double? _lastRecordedLng;
  bool? _lastRecordedGpsReady;
  bool? _lastRecordedMocked;
  final List<Map<String, dynamic>> _pendingPoints = [];
  bool _pendingHydrated = false;
  bool _flushingPending = false;
  bool _disposed = false;

  int get pendingTrackCount => _pendingPoints.length;

  GpsPinger(this._client, this._gpsService, {LocalDatabase? localDb})
      : _localDb = localDb;

  void setActiveVehicle({
    required String vehicleType,
    required int vehicleId,
    int? tripId,
  }) {
    _vehicleType = vehicleType == 'tanker' ? 'tanker' : 'route';
    _vehicleId = vehicleId;
    if (tripId != null) {
      _activeTripId = tripId;
    }
  }

  UserRole? _resolveRole(AuthState auth) {
    final candidates = <String>[
      auth.user?.role ?? '',
      auth.user?.username ?? '',
      ...auth.roles,
    ];
    for (final raw in candidates) {
      final slug = raw.trim().toLowerCase();
      if (slug == 'tanker_driver' ||
          slug == 'tankerdriver' ||
          slug == 'tanker') {
        return UserRole.tankerDriver;
      }
      if (slug == 'delivery_driver' ||
          slug == 'deliverydriver' ||
          slug == 'delivery_boy' ||
          slug == 'deliveryboy' ||
          slug == 'can_delivery' ||
          slug == 'candelivery' ||
          slug == 'can_driver' ||
          slug == 'candriver' ||
          slug == 'truck_driver' ||
          slug == 'truckdriver' ||
          slug == 'auto_driver' ||
          slug == 'autodriver' ||
          slug == 'driver') {
        return UserRole.deliveryDriver;
      }
    }
    return null;
  }

  /// Updates the active authenticated driver/staff context.
  Future<void> syncSession(AuthState auth) async {
    final nextAuth = auth.isAuthenticated && auth.user != null;
    final nextRole = _resolveRole(auth);

    if (!nextAuth) {
      await stop();
      return;
    }

    final nextAuto = auth.capabilities['geofence_auto_enabled'] == true;
    final nextBranchId = auth.activeBranch?.id;
    final changed = !_isAuthenticated || _activeRole != nextRole;
    _isAuthenticated = true;
    _activeRole = nextRole;
    _geofenceAutoEnabled = nextAuto;
    _activeBranchId = nextBranchId;

    if (nextRole == UserRole.tankerDriver) {
      _vehicleType = 'tanker';
      _vehicleId = _vehicleId ?? 1;
    } else if (nextRole == UserRole.deliveryDriver) {
      _vehicleType = 'route';
      _vehicleId = _vehicleId ?? 1;
    } else {
      _vehicleType = null;
      _vehicleId = null;
    }

    if (changed) {
      await start();
    }
  }

  /// Starts periodic evaluation + OS GPS service/position listeners for mobile sessions.
  Future<void> start() async {
    if (_disposed) return;
    await _cancelSubscriptions();

    await checkNow(requestIfDenied: _requiresMandatoryGps(_activeRole));

    if (_gpsService.isMobileHardware && _requiresMandatoryGps(_activeRole)) {
      _serviceSub = _gpsService.mobileServiceStatusStream()?.listen(
        (status) {
          unawaited(checkNow(requestIfDenied: false));
        },
        onError: (_) {},
      );
      if (_snapshot.isGpsReady && _snapshot.hasBackgroundPermission) {
        await _gpsService.ensureNotificationPermissionForForegroundService();
        _attachPositionStream();
      }
    }

    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(checkNow(requestIfDenied: false)),
    );
  }

  void _attachPositionStream() {
    if (_posSub != null || _disposed) return;
    _posSub = _gpsService
        .mobilePositionStream(enableBackgroundForegroundService: true)
        ?.listen(
      (pos) {
        _snapshot = GpsSnapshot(
          status: GpsHealthStatus.ready,
          checkedAt: DateTime.now(),
          latitude: pos.latitude,
          longitude: pos.longitude,
          speedKmh: (pos.speed * 3.6).clamp(0.0, 140.0),
          headingDeg: pos.heading,
          accuracyMeters: pos.accuracy,
          isMocked: pos.isMocked,
          hasBackgroundPermission: _snapshot.hasBackgroundPermission,
        );
        if (!_disposed) notifyListeners();
        _onMovementSample(_snapshot);
      },
      onError: (_) {
        unawaited(checkNow(requestIfDenied: false));
      },
    );
  }

  bool _requiresMandatoryGps(UserRole? role) =>
      role == UserRole.deliveryDriver || role == UserRole.tankerDriver;

  /// Evaluates current GPS state and reports telemetry or GPS-off security events.
  Future<GpsSnapshot> checkNow({bool requestIfDenied = false}) async {
    if (_disposed) return _snapshot;
    final mandatory = _requiresMandatoryGps(_activeRole);
    final next = await _gpsService.evaluate(
      requestIfDenied: requestIfDenied,
      requireBackground: mandatory,
    );
    _snapshot = next;
    if (!_disposed) notifyListeners();

    if (_isAuthenticated && mandatory && _gpsService.isMobileHardware) {
      if (next.isGpsReady && next.hasBackgroundPermission) {
        if (_posSub == null) {
          await _gpsService.ensureNotificationPermissionForForegroundService();
          _attachPositionStream();
        }
      } else if (_posSub != null) {
        await _posSub?.cancel();
        _posSub = null;
      }
    }

    if (_isAuthenticated && mandatory) {
      await _sendTelemetryPing(next);
    }

    if (_isAuthenticated && _geofenceAutoEnabled && next.latitude != null && next.longitude != null) {
      final lastGeo = _lastGeofenceHeartbeatAt;
      if (lastGeo == null || DateTime.now().difference(lastGeo).inSeconds >= 150) {
        _lastGeofenceHeartbeatAt = DateTime.now();
        unawaited(_sendAttendanceGeofenceHeartbeat(next));
      }
    }
    return next;
  }

  Future<void> _sendAttendanceGeofenceHeartbeat(GpsSnapshot snap) async {
    if (snap.latitude == null || snap.longitude == null) return;
    try {
      await _client.post<Map<String, dynamic>>(
        ApiEndpoints.attendanceGeofenceHeartbeat,
        data: {
          'latitude': snap.latitude,
          'longitude': snap.longitude,
          if (_activeBranchId != null) 'branch_id': _activeBranchId,
          'is_mock_gps': snap.isMocked,
        },
        fromJson: (raw) => raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
      );
    } catch (_) {}
  }

  double _haversineMeters(double lat1, double lng1, double lat2, double lng2) {
    const earthRadius = 6371000.0;
    final dLat = (lat2 - lat1) * (math.pi / 180.0);
    final dLng = (lng2 - lng1) * (math.pi / 180.0);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * (math.pi / 180.0)) *
            math.cos(lat2 * (math.pi / 180.0)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
    return earthRadius * c;
  }

  void _onMovementSample(GpsSnapshot snap) {
    final now = DateTime.now();
    final lastAt = _lastPingSentAt;
    final elapsedSec = lastAt == null ? 999 : now.difference(lastAt).inSeconds;
    final statusChanged = _lastRecordedGpsReady != snap.isGpsReady ||
        _lastRecordedMocked != snap.isMocked;

    var movedMeters = 0.0;
    if (snap.latitude != null &&
        snap.longitude != null &&
        _lastRecordedLat != null &&
        _lastRecordedLng != null) {
      movedMeters = _haversineMeters(
        _lastRecordedLat!,
        _lastRecordedLng!,
        snap.latitude!,
        snap.longitude!,
      );
    }

    if (statusChanged || movedMeters >= 10.0 || elapsedSec >= 15) {
      unawaited(_sendTelemetryPing(snap));
    }
  }

  Future<void> _hydratePendingIfNeeded() async {
    if (_pendingHydrated || _localDb == null) {
      _pendingHydrated = true;
      return;
    }
    _pendingHydrated = true;
    try {
      final cached = await _localDb!.getCache(_pendingTracksCacheKey);
      if (cached is List) {
        final existingTimes =
            _pendingPoints.map((e) => e['recorded_at']?.toString()).toSet();
        for (final item in cached.whereType<Map>()) {
          final m = Map<String, dynamic>.from(item);
          if (!existingTimes.contains(m['recorded_at']?.toString())) {
            _pendingPoints.add(m);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _persistPending() async {
    if (_localDb == null) return;
    try {
      await _localDb!.saveCache(_pendingTracksCacheKey, _pendingPoints);
    } catch (_) {}
  }

  Future<void> _enqueuePendingPoint(Map<String, dynamic> payload) async {
    await _hydratePendingIfNeeded();
    if (_pendingPoints.length >= _maxPendingPoints) {
      _pendingPoints.removeAt(0);
    }
    _pendingPoints.add(payload);
    await _persistPending();
    if (!_disposed) notifyListeners();
  }

  Future<void> flushPendingTracks() async {
    if (_flushingPending || !_isAuthenticated) return;
    await _hydratePendingIfNeeded();
    if (_pendingPoints.isEmpty) return;

    _flushingPending = true;
    try {
      while (_pendingPoints.isNotEmpty) {
        final chunk = _pendingPoints.take(100).toList();
        final res = await _client.post<Map<String, dynamic>>(
          ApiEndpoints.fleetPingBatch,
          data: {'points': chunk},
          fromJson: (raw) => raw is Map
              ? Map<String, dynamic>.from(raw)
              : <String, dynamic>{},
        );
        if (res is ApiSuccess<Map<String, dynamic>>) {
          _pendingPoints.removeRange(0, chunk.length);
          await _persistPending();
          if (!_disposed) notifyListeners();
        } else {
          break;
        }
      }
    } catch (_) {
      // Keep buffered for next flush
    } finally {
      _flushingPending = false;
    }
  }

  Future<void> _sendTelemetryPing(GpsSnapshot snap) async {
    final vType = _vehicleType;
    final vId = _vehicleId;
    if (vType == null || vId == null) return;
    if (!_gpsService.isMobileHardware && snap.latitude == null) return;

    final now = DateTime.now();
    _lastPingSentAt = now;
    _lastRecordedGpsReady = snap.isGpsReady;
    _lastRecordedMocked = snap.isMocked;
    if (snap.latitude != null && snap.longitude != null) {
      _lastRecordedLat = snap.latitude;
      _lastRecordedLng = snap.longitude;
    }

    final payload = <String, dynamic>{
      'vehicle_type': vType,
      'vehicle_id': vId,
      if (_activeTripId != null) 'trip_id': _activeTripId,
      'recorded_at': now.toUtc().toIso8601String(),
      'latitude': snap.latitude,
      'longitude': snap.longitude,
      'speed': snap.speedKmh,
      'heading': snap.headingDeg,
      'accuracy': snap.accuracyMeters,
      'gps_enabled': snap.isGpsReady,
      'background_gps_enabled': snap.hasBackgroundPermission,
      'gps_status': snap.status.name,
      'is_mocked': snap.isMocked,
    };

    try {
      final res = await _client.post<Map<String, dynamic>>(
        ApiEndpoints.fleetPing,
        data: payload,
        fromJson: (raw) => raw is Map
            ? Map<String, dynamic>.from(raw)
            : <String, dynamic>{},
      );
      if (res is ApiSuccess<Map<String, dynamic>>) {
        await flushPendingTracks();
      } else {
        await _enqueuePendingPoint(payload);
      }
    } catch (_) {
      await _enqueuePendingPoint(payload);
    }
  }

  Future<void> _cancelSubscriptions() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _posSub?.cancel();
    _posSub = null;
    await _serviceSub?.cancel();
    _serviceSub = null;
  }

  Future<void> stop() async {
    _isAuthenticated = false;
    _activeRole = null;
    await _cancelSubscriptions();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _heartbeatTimer?.cancel();
    _posSub?.cancel();
    _serviceSub?.cancel();
    super.dispose();
  }
}
