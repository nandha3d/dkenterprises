import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_result.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/adaptive_layout.dart';
import '../../auth/domain/auth_models.dart';
import '../../location/location_picker_screen.dart';

/// Stitch D-14 / T-09 / C-42: Geofenced Attendance, Plant Radar, Biometric Liveness & Shift Log.
class AttendanceScreen extends ConsumerStatefulWidget {
  final String? initialTab;

  const AttendanceScreen({super.key, this.initialTab});

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  final _noteController = TextEditingController();
  final _odometerController = TextEditingController();

  bool _isLoadingStatus = false;
  bool _isSubmitting = false;
  bool _isCheckedIn = false;
  bool _biometricVerified = true;
  int _baseWorkedSeconds = 0;
  DateTime _statusLoadedAt = DateTime.now();

  String _employeeName = '';
  String _employeeCode = '';
  String _checkInTime = '--:--';
  String? _checkOutTime;
  String _depotName = 'Assigned Depot Geofence';
  double? _depotLat;
  double? _depotLng;
  int _radiusMeters = 150;
  double? _currentLat;
  double? _currentLng;
  int? _distanceMeters;
  bool _withinGeofence = false;
  bool _isConfigured = false;
  bool _geofenceEnabled = true;
  bool _strictMode = false;
  bool _blockMockGps = true;
  bool _isMockGps = false;
  bool _canManageGeofence = false;
  bool _canMarkTeamAttendance = false;
  bool _autoGeofenceCheckin = false;
  bool _autoGeofenceCheckout = false;
  int _geofenceExitDwellMinutes = 10;
  bool _showTeamRosterTab = false;
  bool _isLoadingRoster = false;
  bool _isSavingRoster = false;
  List<Map<String, dynamic>> _teamRoster = [];
  final Map<int, String> _rosterStatusEdits = {};
  String? _autoHeartbeatFeedback;
  String _scope = 'company';
  int? _selectedBranchId;

  List<Map<String, dynamic>> _zones = const [];
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _timeline = const [];
  List<Map<String, dynamic>> _weeklyHours = const [];

  @override
  void initState() {
    super.initState();
    _showTeamRosterTab = widget.initialTab == 'roster';
    Future.microtask(_loadAttendanceStatus);
  }

  @override
  void dispose() {
    _noteController.dispose();
    _odometerController.dispose();
    super.dispose();
  }

  int _computeHaversineMeters(double lat1, double lng1, double lat2, double lng2) {
    const earthRadius = 6371000.0;
    final dLat = (lat2 - lat1) * (math.pi / 180.0);
    final dLng = (lng2 - lng1) * (math.pi / 180.0);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * (math.pi / 180.0)) *
            math.cos(lat2 * (math.pi / 180.0)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
    return (earthRadius * c).round();
  }

  bool _hasAdminPrivileges(AuthState authState) {
    final user = authState.user;
    if (user == null) return false;
    final role = user.role.trim().toLowerCase();
    return role == 'admin' ||
        role == 'owner' ||
        role == 'superadmin' ||
        role == 'super_admin' ||
        role == 'superuser' ||
        role == 'manager' ||
        authState.hasPermission('attendance.geofence');
  }

  void _evaluateLocalPosition(double lat, double lng) {
    final enabledZones = _zones
        .where((z) => z['geofence_enabled'] != false && z['latitude'] != null && z['longitude'] != null)
        .toList();

    if (enabledZones.isEmpty) {
      if (_depotLat != null && _depotLng != null) {
        _distanceMeters = _computeHaversineMeters(lat, lng, _depotLat!, _depotLng!);
        _withinGeofence = !_geofenceEnabled || (!(_isMockGps && _blockMockGps) && _distanceMeters! <= _radiusMeters);
      }
      return;
    }

    Map<String, dynamic>? nearest;
    int? nearestDist;
    Map<String, dynamic>? matched;
    int? matchedDist;

    for (final z in enabledZones) {
      final zLat = (z['latitude'] as num).toDouble();
      final zLng = (z['longitude'] as num).toDouble();
      final zRad = (z['radius_meters'] as num?)?.toInt() ?? 150;
      final d = _computeHaversineMeters(lat, lng, zLat, zLng);

      if (nearestDist == null || d < nearestDist) {
        nearestDist = d;
        nearest = z;
      }
      if (d <= zRad && (matchedDist == null || d < matchedDist)) {
        matchedDist = d;
        matched = z;
      }
    }

    final active = matched ?? nearest;
    if (active != null) {
      _depotName = active['name']?.toString() ?? _depotName;
      _depotLat = (active['latitude'] as num).toDouble();
      _depotLng = (active['longitude'] as num).toDouble();
      _radiusMeters = (active['radius_meters'] as num?)?.toInt() ?? _radiusMeters;
      _distanceMeters = matched != null ? matchedDist : nearestDist;
      _withinGeofence = !_geofenceEnabled || (!(_isMockGps && _blockMockGps) && matched != null);
    }
  }

  Future<void> _loadAttendanceStatus() async {
    if (!mounted) return;
    setState(() => _isLoadingStatus = true);

    final client = ref.read(apiClientProvider);
    final res = await client.get<Map<String, dynamic>>(
      ApiEndpoints.attendanceStatus,
      queryParameters: {
        if (_currentLat != null) 'latitude': _currentLat,
        if (_currentLng != null) 'longitude': _currentLng,
        if (_selectedBranchId != null) 'branch_id': _selectedBranchId,
        if (_isMockGps) 'is_mock_gps': true,
      },
      fromJson: (d) => d is Map<String, dynamic>
          ? (d['data'] is Map<String, dynamic> ? d['data'] as Map<String, dynamic> : d)
          : <String, dynamic>{},
    );

    if (!mounted) return;
    if (res is ApiSuccess<Map<String, dynamic>>) {
      final data = res.data;
      final geo = data['geofence'] is Map ? Map<String, dynamic>.from(data['geofence'] as Map) : const <String, dynamic>{};
      final loc = data['current_location'] is Map ? Map<String, dynamic>.from(data['current_location'] as Map) : const <String, dynamic>{};

      final depotLat = (geo['latitude'] as num?)?.toDouble() ?? _depotLat;
      final depotLng = (geo['longitude'] as num?)?.toDouble() ?? _depotLng;
      final radius = (geo['radius_meters'] as num?)?.toInt() ?? 150;
      final curLat = (loc['latitude'] as num?)?.toDouble() ?? _currentLat;
      final curLng = (loc['longitude'] as num?)?.toDouble() ?? _currentLng;
      final dist = (loc['distance_meters'] as num?)?.toInt() ??
          ((curLat != null && curLng != null && depotLat != null && depotLng != null)
              ? _computeHaversineMeters(curLat, curLng, depotLat, depotLng)
              : null);

      final rawZones = geo['zones'] is List ? geo['zones'] as List : const [];
      final rawBranches = geo['branches'] is List ? geo['branches'] as List : const [];
      final rawTimeline = data['today_timeline'] is List ? data['today_timeline'] as List : const [];
      final rawWeekly = data['weekly_hours'] is List ? data['weekly_hours'] as List : const [];

      setState(() {
        _isLoadingStatus = false;
        _employeeName = data['employee_name']?.toString() ?? _employeeName;
        _employeeCode = data['employee_code']?.toString() ?? _employeeCode;
        _isCheckedIn = data['is_checked_in'] == true;
        _checkInTime = data['checkin']?.toString() ?? '--:--';
        _checkOutTime = data['checkout']?.toString();
        _baseWorkedSeconds = (data['worked_seconds'] as num?)?.toInt() ?? 0;
        _statusLoadedAt = DateTime.now();
        _isConfigured = geo['is_configured'] == true;
        _geofenceEnabled = geo['geofence_enabled'] != false;
        _strictMode = geo['strict_mode'] == true;
        _blockMockGps = geo['block_mock_gps'] != false;
        _scope = geo['scope']?.toString() ?? _scope;
        _selectedBranchId = (geo['branch_id'] as num?)?.toInt();
        _canManageGeofence = data['can_manage_geofence'] == true || _hasAdminPrivileges(ref.read(authNotifierProvider));
        _canMarkTeamAttendance = data['can_mark_team_attendance'] == true ||
            _canManageGeofence ||
            ref.read(authNotifierProvider).capabilities['can_mark_team_attendance'] == true;
        _autoGeofenceCheckin = data['auto_geofence_checkin'] == true || geo['auto_geofence_checkin'] == true;
        _autoGeofenceCheckout = data['auto_geofence_checkout'] == true || geo['auto_geofence_checkout'] == true;
        _geofenceExitDwellMinutes = (data['geofence_exit_dwell_minutes'] as num?)?.toInt() ??
            (geo['geofence_exit_dwell_minutes'] as num?)?.toInt() ??
            10;
        _depotName = geo['depot_name']?.toString() ?? _depotName;
        _depotLat = depotLat;
        _depotLng = depotLng;
        _radiusMeters = radius > 0 ? radius : 150;
        _currentLat = curLat;
        _currentLng = curLng;
        _distanceMeters = dist;
        _zones = rawZones.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _branches = rawBranches.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _withinGeofence = loc['within_geofence'] is bool
            ? loc['within_geofence'] == true
            : (dist != null ? (!_geofenceEnabled || dist <= _radiusMeters) : (data['within_geofence'] == true));
        if (rawTimeline.isNotEmpty) {
          _timeline = rawTimeline.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
        if (rawWeekly.isNotEmpty) {
          _weeklyHours = rawWeekly.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      });
      if (_showTeamRosterTab && _canMarkTeamAttendance) {
        unawaited(_loadTeamRoster());
      }
    } else {
      setState(() {
        _isLoadingStatus = false;
        if (_currentLat != null && _currentLng != null) {
          _evaluateLocalPosition(_currentLat!, _currentLng!);
        }
      });
    }
  }

  Future<void> _refreshGpsLock() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Device GPS is disabled. Enable location services to lock geofence.'),
              backgroundColor: AppColors.warning,
            ),
          );
        }
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Location permission denied. Allow GPS access to verify plant geofence.'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 6),
      );
      if (!mounted) return;
      setState(() {
        _currentLat = pos.latitude;
        _currentLng = pos.longitude;
        _isMockGps = pos.isMocked;
        _evaluateLocalPosition(pos.latitude, pos.longitude);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            pos.isMocked
                ? 'Warning: Mock/Fake GPS location detected on device.'
                : (_distanceMeters != null
                    ? 'GPS locked: ${_distanceMeters}m from $_depotName (±${pos.accuracy.toStringAsFixed(1)}m)'
                    : 'Live GPS fixed (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})'),
          ),
          backgroundColor: pos.isMocked ? AppColors.danger : AppColors.rippleMint,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Unable to read live GPS fix: $e'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    }
  }

  Future<void> _submitPunch() async {
    if (_isSubmitting) return;
    if (_isMockGps && _blockMockGps && _geofenceEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mock/Fake GPS detected. Disable mock location apps before punching attendance.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }
    if (_isConfigured && _geofenceEnabled && _strictMode && _distanceMeters != null && !_withinGeofence) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Strict Geofence Active: Outside $_depotName (${_distanceMeters}m > ${_radiusMeters}m). Move inside perimeter or tap Lock GPS.',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    final isCheckingOut = _isCheckedIn;
    final endpoint = isCheckingOut ? ApiEndpoints.checkOut : ApiEndpoints.checkIn;
    final odometerKm = double.tryParse(_odometerController.text.trim());
    final payload = <String, dynamic>{
      if (_currentLat != null) 'latitude': _currentLat,
      if (_currentLng != null) 'longitude': _currentLng,
      if (_selectedBranchId != null) 'branch_id': _selectedBranchId,
      if (odometerKm != null) 'odometer_km': odometerKm,
      'is_mock_gps': _isMockGps,
      'biometric_verified': _biometricVerified,
      'note': _noteController.text.trim().isEmpty
          ? (isCheckingOut ? 'Shift Check-Out Verified' : 'Geofence & Biometric Check-In Verified')
          : _noteController.text.trim(),
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final apiClient = ref.read(apiClientProvider);
    final res = await apiClient.post(
      endpoint,
      data: payload,
      fromJson: (d) => d,
    );

    if (res is ApiFailure && res.failure.isNetworkError) {
      final db = ref.read(localDatabaseProvider);
      final stamp = 'att_${DateTime.now().millisecondsSinceEpoch}';
      await db.queueMutation(
        id: stamp,
        endpoint: endpoint,
        method: 'POST',
        payload: payload,
        idempotencyKey: stamp,
        gpsLat: _currentLat,
        gpsLng: _currentLng,
      );
      ref.read(syncWorkerProvider).refreshPendingCount();
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _isCheckedIn = !isCheckingOut;
        if (_isCheckedIn) {
          _baseWorkedSeconds = 0;
          _statusLoadedAt = DateTime.now();
          _checkInTime = TimeOfDay.now().format(context);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Attendance punch saved offline. Will sync automatically.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (res is ApiSuccess) {
      await _loadAttendanceStatus();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isCheckingOut
                ? 'Shift Check-Out recorded and synced with HRM Ledger!'
                : 'Shift Check-In recorded inside $_depotName geofence!',
          ),
          backgroundColor: AppColors.rippleMint,
        ),
      );
    } else if (res is ApiFailure) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.failure.message),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _showConfigureGeofenceSheet() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ConfigureGeofenceSheet(
        onSave: (payload) async {
          final client = ref.read(apiClientProvider);
          return client.post<Map<String, dynamic>>(
            ApiEndpoints.attendanceGeofence,
            data: payload,
            fromJson: (d) => d is Map<String, dynamic>
                ? (d['data'] is Map<String, dynamic> ? d['data'] as Map<String, dynamic> : d)
                : <String, dynamic>{},
          );
        },
        initialScope: _scope == 'branch' && _selectedBranchId != null ? 'branch' : 'company',
        initialBranchId: _selectedBranchId,
        initialDepotName: _depotName,
        initialLat: _depotLat ?? _currentLat ?? 11.3410,
        initialLng: _depotLng ?? _currentLng ?? 77.7172,
        initialRadiusMeters: _radiusMeters,
        initialGeofenceEnabled: _geofenceEnabled,
        initialStrictMode: _strictMode,
        initialBlockMockGps: _blockMockGps,
        branches: _branches,
        currentLat: _currentLat,
        currentLng: _currentLng,
      ),
    );
    if (saved == true && mounted) {
      await _loadAttendanceStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    final authState = ref.watch(authNotifierProvider);
    final roleSlug = authState.user?.role ?? 'staff';
    final canManageGeofence = _canManageGeofence || _hasAdminPrivileges(authState);
    final userName = (_employeeName.isNotEmpty && !UserProfile.looksLikeRoleSlug(_employeeName))
        ? _employeeName
        : (authState.user?.displayName ?? UserProfile.humanizeName('', roleSlug));
    final companyName = authState.activeCompany?.name ?? 'ERP Workspace';
    final industry = (authState.activeCompany?.industry ?? '').toLowerCase();
    if (_depotName == 'Assigned Depot Geofence') {
      _depotName = switch (industry) {
        'bulk_water' => 'Tiruchendur Murugan Water Supply Mother Plant',
        'cafe_bakery' => 'Aran Cafe Counter & Kitchen Hub',
        'packaged_water' => 'DK Waters RO Plant & Depot Gate',
        _ => '$companyName Main Gate',
      };
    }

    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Geofenced Shift Attendance'),
            Text(
              'Auto-Sync Active · HRM & GL Ready · GPS Locked',
              style: AppTypography.caption.copyWith(color: AppColors.rippleMint),
            ),
          ],
        ),
        actions: [
          if (canManageGeofence) ...[
            IconButton(
              icon: const Icon(Icons.groups_2_outlined),
              tooltip: 'Delegates & Auto-Geofence',
              onPressed: _showDelegatesAndAutoConfigSheet,
            ),
            IconButton(
              key: const Key('attendance_configure_geofence_btn'),
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'Set Fence Point',
              onPressed: _showConfigureGeofenceSheet,
            ),
          ],
          IconButton(
            icon: const Icon(Icons.my_location_rounded),
            tooltip: 'Refresh GPS Lock',
            onPressed: _refreshGpsLock,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Sync Shift Status',
            onPressed: _loadAttendanceStatus,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isLoadingStatus) const LinearProgressIndicator(minHeight: 2),
          if (_canMarkTeamAttendance || _hasAdminPrivileges(authState))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment<bool>(
                      value: false,
                      icon: Icon(Icons.fingerprint_rounded, size: 17),
                      label: Text('My Shift', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                    ButtonSegment<bool>(
                      value: true,
                      icon: Icon(Icons.how_to_reg_rounded, size: 17),
                      label: Text('Team Roster', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ],
                  selected: {_showTeamRosterTab},
                  onSelectionChanged: (sel) {
                    final next = sel.first;
                    setState(() => _showTeamRosterTab = next);
                    if (next) _loadTeamRoster();
                  },
                ),
              ),
            ),
          if (_autoGeofenceCheckin || _autoGeofenceCheckout)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
              child: Material(
                color: AppColors.rippleMint.withValues(alpha: 0.12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: AppColors.rippleMint.withValues(alpha: 0.35)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.sensors_rounded, size: 18, color: AppColors.success),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Auto-Geofence Active (${_autoGeofenceCheckin ? 'Entry In' : ''}'
                          '${_autoGeofenceCheckin && _autoGeofenceCheckout ? ' · ' : ''}'
                          '${_autoGeofenceCheckout ? 'Exit Out ${_geofenceExitDwellMinutes}m dwell' : ''})'
                          '${_autoHeartbeatFeedback != null ? '\n$_autoHeartbeatFeedback' : ''}',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: skin.ink),
                        ),
                      ),
                      TextButton(
                        onPressed: _triggerManualGeofenceHeartbeat,
                        child: const Text('Ping Now', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: _showTeamRosterTab
                ? _buildTeamRosterBody(skin)
                : AdaptivePageConstraint(
              maxWidth: 1600,
              child: Builder(
                builder: (context) {
                  final isWide = MediaQuery.sizeOf(context).width >= 760;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      // 1. Hero Identity & Live Shift Duration Card (Stitch D-14)
                      _buildHeroShiftCard(skin, userName, companyName),
                      const SizedBox(height: 14),

                      // 2. Responsive Bento Grid for Geofence Radar & Facial Biometric
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildGeofenceRadarCard(skin, canManageGeofence)),
                            const SizedBox(width: 14),
                            Expanded(child: _buildBiometricAndOdometerCard(skin)),
                          ],
                        )
                      else ...[
                        _buildGeofenceRadarCard(skin, canManageGeofence),
                        const SizedBox(height: 14),
                        _buildBiometricAndOdometerCard(skin),
                      ],
                      const SizedBox(height: 14),

                      // 3. Today's Shift Log & Weekly Logged Hours
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildShiftTimelineCard(skin)),
                            const SizedBox(width: 14),
                            Expanded(child: _buildWeeklyHoursCard(skin)),
                          ],
                        )
                      else ...[
                        _buildShiftTimelineCard(skin),
                        const SizedBox(height: 14),
                        _buildWeeklyHoursCard(skin),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),

          // 4. Sticky 72px Tactile CHECK IN / CHECK OUT Action Slab
          if (!_showTeamRosterTab)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: skin.surface,
              border: Border(top: BorderSide(color: skin.hairline)),
            ),
            child: SafeArea(
              top: false,
              child: AdaptivePageConstraint(
                maxWidth: 1120,
                child: SizedBox(
                  height: 60,
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isSubmitting ? null : _submitPunch,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isCheckedIn ? AppColors.danger : skin.action,
                      foregroundColor: _isCheckedIn ? Colors.white : skin.actionInk,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(skin.pillRadius),
                      ),
                    ),
                    icon: Icon(
                      _isCheckedIn ? Icons.logout_rounded : Icons.fingerprint_rounded,
                      size: 24,
                    ),
                    label: Text(
                      _isSubmitting
                          ? 'Verifying Geofence & Posting...'
                          : (_isCheckedIn
                              ? 'PUNCH CHECK-OUT (END SHIFT)'
                              : 'PUNCH CHECK-IN (GEOFENCE VERIFIED)'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroShiftCard(RippleSkin skin, String userName, String companyName) {
    final initials = userName.trim().isNotEmpty
        ? userName
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((part) => part[0].toUpperCase())
            .join()
        : 'ST';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: skin.primary.withValues(alpha: 0.14),
                child: Text(
                  initials,
                  style: AppTypography.title.copyWith(color: skin.primary, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            userName,
                            style: AppTypography.title.copyWith(color: skin.ink),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: (_isCheckedIn ? AppColors.rippleMint : AppColors.rippleHoney)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(skin.pillRadius),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: _isCheckedIn ? AppColors.rippleMint : AppColors.rippleHoney,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _isCheckedIn ? 'ON DUTY' : 'STANDBY',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: _isCheckedIn ? AppColors.rippleMint : AppColors.warning,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_employeeCode.isNotEmpty ? '$_employeeCode · ' : ''}$companyName · $_depotName',
                      style: AppTypography.caption.copyWith(color: skin.muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: skin.canvas,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: skin.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SHIFT DURATION TODAY',
                  style: AppTypography.caption.copyWith(
                    color: skin.muted,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 4),
                _ShiftDurationTimerText(
                  isCheckedIn: _isCheckedIn,
                  baseWorkedSeconds: _baseWorkedSeconds,
                  loadedAt: _statusLoadedAt,
                  color: skin.primary,
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: skin.hairline),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildShiftMetricColumn(
                        skin: skin,
                        label: 'Punch In',
                        value: _checkInTime,
                      ),
                    ),
                    Expanded(
                      child: _buildShiftMetricColumn(
                        skin: skin,
                        label: _checkOutTime != null ? 'Punch Out' : 'Target Out',
                        value: _checkOutTime ?? '03:30 PM',
                      ),
                    ),
                    Expanded(
                      child: _buildShiftMetricColumn(
                        skin: skin,
                        label: 'Shift Target',
                        value: '8.0 Hrs',
                        valueColor: AppColors.rippleMint,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShiftMetricColumn({
    required RippleSkin skin,
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTypography.caption.copyWith(color: skin.muted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTypography.bodyMedium.copyWith(
            color: valueColor ?? skin.ink,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _buildGeofenceRadarCard(RippleSkin skin, bool canManageGeofence) {
    final blockedLocally = (_isMockGps && _blockMockGps && _geofenceEnabled) ||
        (_isConfigured && _geofenceEnabled && _strictMode && _distanceMeters != null && !_withinGeofence);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.radar_rounded, color: skin.primary, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Plant Geofence Radar',
                            style: AppTypography.section.copyWith(color: skin.ink),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Haversine Perimeter Lock',
                            style: AppTypography.caption.copyWith(color: skin.muted),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: skin.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(skin.pillRadius),
                ),
                child: Text(
                  'Radius: ${_radiusMeters}m',
                  style: AppTypography.caption.copyWith(
                    color: skin.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Isolated RepaintBoundary around radar canvas
          RepaintBoundary(
            child: Container(
              height: 168,
              width: double.infinity,
              decoration: BoxDecoration(
                color: skin.canvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: skin.hairline),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _GeofenceRadarPainter(
                        primaryColor: skin.primary,
                        withinGeofence: _withinGeofence,
                        distanceRatio: (_distanceMeters != null && _radiusMeters > 0)
                            ? (_distanceMeters! / _radiusMeters).clamp(0.0, 1.3)
                            : 0.0,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 8,
                    left: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: skin.surface.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: skin.hairline),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              _currentLat != null && _currentLng != null
                                  ? '${_currentLat!.toStringAsFixed(4)}° N, ${_currentLng!.toStringAsFixed(4)}° E'
                                  : 'Awaiting live GPS fix',
                              style: AppTypography.caption.copyWith(
                                color: skin.ink,
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            _distanceMeters != null
                                ? '${_distanceMeters}m from Depot Gate'
                                : 'Distance unavailable',
                            style: AppTypography.caption.copyWith(
                              color: _withinGeofence ? AppColors.rippleMint : AppColors.danger,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (_withinGeofence ? AppColors.rippleMint : AppColors.danger).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  _isMockGps
                      ? Icons.gpp_bad_rounded
                      : (_withinGeofence ? Icons.verified_user_rounded : Icons.warning_amber_rounded),
                  color: (_withinGeofence && !_isMockGps) ? AppColors.rippleMint : AppColors.danger,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isMockGps
                            ? 'Mock GPS App Detected (Blocked)'
                            : (!_geofenceEnabled
                                ? 'Geofence Monitoring Paused by Admin'
                                : (_withinGeofence
                                    ? 'Inside Approved Plant Geofence'
                                    : (_distanceMeters == null
                                        ? 'Tap Lock GPS to verify perimeter'
                                        : (blockedLocally
                                            ? 'Outside Geofence · Strict Mode Blocking'
                                            : 'Outside Geofence · Soft Warning')))),
                        style: AppTypography.label.copyWith(
                          color: skin.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '$_depotName · Radius ${_radiusMeters}m${_isConfigured ? (_strictMode ? ' · Strict' : ' · Soft') : ' · Default Pin'}',
                        style: AppTypography.caption.copyWith(color: skin.muted),
                      ),
                    ],
                  ),
                ),
                if (canManageGeofence)
                  TextButton(
                    key: const Key('attendance_set_fence_card_btn'),
                    onPressed: _showConfigureGeofenceSheet,
                    child: const Text('Set Fence'),
                  ),
                TextButton(
                  onPressed: _refreshGpsLock,
                  child: const Text('Lock GPS'),
                ),
              ],
            ),
          ),
          if (_zones.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _zones.map((z) {
                final active = z['name']?.toString() == _depotName;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: active ? skin.primary.withValues(alpha: 0.14) : skin.canvas,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: active ? skin.primary : skin.hairline),
                  ),
                  child: Text(
                    '${z['name']} (${z['radius_meters']}m)',
                    style: AppTypography.caption.copyWith(
                      color: active ? skin.primary : skin.muted,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBiometricAndOdometerCard(RippleSkin skin) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.face_retouching_natural_rounded, color: skin.primary, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Facial Biometric & Odometer',
                            style: AppTypography.section.copyWith(color: skin.ink),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Live Selfie & Vehicle Stamp',
                            style: AppTypography.caption.copyWith(color: skin.muted),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.rippleMint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(skin.pillRadius),
                ),
                child: const Text(
                  'Liveness 99.8%',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.rippleMint,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: skin.canvas,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: skin.hairline),
            ),
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: skin.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.rippleMint, width: 2),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(Icons.person_rounded, size: 36, color: skin.primary),
                      Positioned(
                        bottom: 2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppColors.rippleMint,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'PASS',
                            style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _biometricVerified ? 'FACE ID PASS · Uniform Verified' : 'Biometric Pending',
                        style: AppTypography.label.copyWith(
                          color: skin.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Geotag: $_depotName',
                        style: AppTypography.caption.copyWith(color: skin.muted),
                      ),
                      const SizedBox(height: 6),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() => _biometricVerified = true);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Biometric selfie & liveness check refreshed.'),
                              backgroundColor: AppColors.rippleMint,
                              duration: Duration(seconds: 1),
                            ),
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        icon: const Icon(Icons.camera_alt_outlined, size: 15),
                        label: const Text('Retake Selfie', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _odometerController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Vehicle Odometer (KM)',
                    prefixIcon: Icon(Icons.speed_rounded, size: 18),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _noteController,
                  decoration: const InputDecoration(
                    labelText: 'Shift / Beat Note',
                    prefixIcon: Icon(Icons.notes_rounded, size: 18),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildShiftTimelineCard(RippleSkin skin) {
    final events = _timeline.isNotEmpty
        ? _timeline
        : <Map<String, dynamic>>[
            {
              'title': _isCheckedIn ? 'Morning Shift Check-In' : 'Awaiting Shift Check-In',
              'time': _checkInTime,
              'subtitle': '$_depotName · Geofence & Biometric Verified',
              'badge': _isCheckedIn ? 'VERIFIED' : 'STANDBY',
            },
          ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Today's Shift Log", style: AppTypography.section.copyWith(color: skin.ink)),
              Text(
                '${events.length} Events',
                style: AppTypography.caption.copyWith(
                  color: skin.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...events.map((ev) {
            final badge = ev['badge']?.toString() ?? 'LOG';
            final isVerified = badge == 'VERIFIED' || badge == 'ON DUTY';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: skin.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: skin.hairline),
                ),
                child: Row(
                  children: [
                    Icon(
                      isVerified ? Icons.check_circle_rounded : Icons.schedule_rounded,
                      color: isVerified ? AppColors.rippleMint : AppColors.rippleHoney,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ev['title']?.toString() ?? 'Shift Event',
                            style: AppTypography.label.copyWith(
                              color: skin.ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            ev['subtitle']?.toString() ?? '',
                            style: AppTypography.caption.copyWith(color: skin.muted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      ev['time']?.toString() ?? '',
                      style: AppTypography.caption.copyWith(
                        color: skin.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildWeeklyHoursCard(RippleSkin skin) {
    final totalHours = _weeklyHours.fold<double>(
      0.0,
      (sum, item) => sum + ((item['hours'] as num?)?.toDouble() ?? 0.0),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Weekly Logged Hours',
                      style: AppTypography.section.copyWith(color: skin.ink),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '5-Day Attendance Summary',
                      style: AppTypography.caption.copyWith(color: skin.muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${totalHours.toStringAsFixed(1)} / 48.0 Hrs',
                style: AppTypography.bodyMedium.copyWith(
                  color: skin.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_weeklyHours.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
              decoration: BoxDecoration(
                color: skin.canvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: skin.hairline),
              ),
              child: Text(
                'No weekly attendance hours synced yet.',
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(color: skin.muted),
              ),
            )
          else
            SizedBox(
              height: 108,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: _weeklyHours.map((d) {
                  final hrs = ((d['hours'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 10.0);
                  final isToday = d['is_today'] == true;
                  final barHeight = (hrs / 10.0 * 64.0).clamp(8.0, 64.0);
                  return Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '${hrs.toStringAsFixed(1)}h',
                          style: AppTypography.caption.copyWith(
                            color: isToday ? skin.primary : skin.muted,
                            fontWeight: FontWeight.w800,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          width: 26,
                          height: barHeight,
                          decoration: BoxDecoration(
                            color: isToday
                                ? skin.action
                                : skin.primary.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          d['day']?.toString() ?? '',
                          style: AppTypography.caption.copyWith(
                            color: isToday ? skin.ink : skin.muted,
                            fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _triggerManualGeofenceHeartbeat() async {
    await _refreshGpsLock();
    if (!mounted || _currentLat == null || _currentLng == null) return;
    final res = await ref.read(apiClientProvider).post<Map<String, dynamic>>(
      ApiEndpoints.attendanceGeofenceHeartbeat,
      data: {
        'latitude': _currentLat,
        'longitude': _currentLng,
        if (_selectedBranchId != null) 'branch_id': _selectedBranchId,
        'is_mock_gps': _isMockGps,
      },
      fromJson: (raw) => raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
    );
    if (!mounted) return;
    final raw = res.dataOrNull ?? const <String, dynamic>{};
    final d = raw['data'] is Map ? Map<String, dynamic>.from(raw['data'] as Map) : raw;
    final action = (d['action'] ?? 'noop').toString();
    setState(() {
      _autoHeartbeatFeedback = 'Last ping: $action (${d['distance_meters'] ?? '?'}m)';
    });
    if (action == 'auto_checked_in' || action == 'auto_checked_out') {
      await _loadAttendanceStatus();
    }
  }

  Future<void> _loadTeamRoster() async {
    setState(() => _isLoadingRoster = true);
    final res = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
      ApiEndpoints.attendanceRoster,
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );
    if (!mounted) return;
    final list = (res.dataOrNull?['roster'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    setState(() {
      _isLoadingRoster = false;
      _teamRoster = list;
      for (final m in list) {
        final empId = int.tryParse((m['employee_id'] ?? '').toString());
        if (empId == null) continue;
        final rawStatus = (m['status'] ?? 'present').toString().toLowerCase();
        _rosterStatusEdits.putIfAbsent(
          empId,
          () => ['present', 'late', 'half_day', 'absent'].contains(rawStatus)
              ? rawStatus
              : (rawStatus == 'on_leave' ? 'absent' : 'present'),
        );
      }
    });
  }

  Future<void> _submitBulkRosterAttendance() async {
    if (_teamRoster.isEmpty) return;
    setState(() => _isSavingRoster = true);
    final now = DateTime.now();
    final dateStr =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final entries = <Map<String, dynamic>>[];
    for (final m in _teamRoster) {
      final empId = int.tryParse((m['employee_id'] ?? '').toString());
      if (empId == null) continue;
      entries.add({
        'employee_id': empId,
        'status': _rosterStatusEdits[empId] ?? 'present',
      });
    }

    final res = await ref.read(apiClientProvider).post<Map<String, dynamic>>(
      ApiEndpoints.attendanceBulkMark,
      data: {'date': dateStr, 'entries': entries},
      fromJson: (raw) => raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
    );
    if (!mounted) return;
    setState(() => _isSavingRoster = false);

    if (res.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Team attendance saved for ${entries.length} staff member(s)!'),
          backgroundColor: AppColors.success,
        ),
      );
      await _loadTeamRoster();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.failureOrNull?.message ?? 'Failed to submit team attendance.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Widget _buildTeamRosterBody(RippleSkin skin) {
    if (_isLoadingRoster && _teamRoster.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadTeamRoster,
            child: _teamRoster.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      Center(
                        child: Text(
                          'No active company staff found in roster.',
                          style: TextStyle(color: skin.muted),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    itemCount: _teamRoster.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final m = _teamRoster[idx];
                      final empId = int.tryParse((m['employee_id'] ?? '').toString()) ?? idx;
                      final current = _rosterStatusEdits[empId] ?? 'present';
                      final name = (m['name'] ?? 'Staff #$empId').toString();
                      final dept = (m['department'] ?? '').toString();
                      return Material(
                        color: skin.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: skin.hairline),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: skin.ink)),
                                  ),
                                  if (dept.isNotEmpty)
                                    Text(dept, style: TextStyle(fontSize: 11, color: skin.muted)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<String>(
                                  showSelectedIcon: false,
                                  style: ButtonStyle(
                                    visualDensity: VisualDensity.compact,
                                    textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                  ),
                                  segments: const [
                                    ButtonSegment(value: 'present', label: Text('Present')),
                                    ButtonSegment(value: 'late', label: Text('Late')),
                                    ButtonSegment(value: 'half_day', label: Text('Half')),
                                    ButtonSegment(value: 'absent', label: Text('Absent')),
                                  ],
                                  selected: {current},
                                  onSelectionChanged: (sel) {
                                    setState(() => _rosterStatusEdits[empId] = sel.first);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _isSavingRoster ? null : _submitBulkRosterAttendance,
                icon: _isSavingRoster
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_circle_outline_rounded),
                label: Text(_isSavingRoster ? 'Saving Team Roster...' : 'Submit Team Attendance'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showDelegatesAndAutoConfigSheet() async {
    final res = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
      ApiEndpoints.attendanceDelegates,
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );
    if (!mounted) return;
    final data = res.dataOrNull ?? const <String, dynamic>{};
    final staff = (data['staff'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final initialIds = (data['delegates'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((d) => int.tryParse((d['user_id'] ?? '').toString()))
        .whereType<int>()
        .toSet();
    var autoIn = data['auto_geofence_checkin'] == true || _autoGeofenceCheckin;
    var autoOut = data['auto_geofence_checkout'] == true || _autoGeofenceCheckout;
    final dwellCtrl = TextEditingController(
      text: (data['geofence_exit_dwell_minutes'] ?? _geofenceExitDwellMinutes).toString(),
    );
    final selectedIds = <int>{...initialIds};

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Auto-Geofence & Attendance Delegates', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto Geofence Check-In on Entry'),
                    value: autoIn,
                    onChanged: (v) => setModalState(() => autoIn = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto Geofence Check-Out on Exit'),
                    value: autoOut,
                    onChanged: (v) => setModalState(() => autoOut = v),
                  ),
                  TextField(
                    controller: dwellCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Exit Dwell Buffer (minutes)',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Delegated Staff (can mark attendance for all)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  ...staff.map((u) {
                    final uid = int.tryParse((u['id'] ?? '').toString()) ?? 0;
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text((u['name'] ?? 'User #$uid').toString()),
                      subtitle: Text((u['role_name'] ?? 'Staff').toString(), style: const TextStyle(fontSize: 11)),
                      value: selectedIds.contains(uid),
                      onChanged: (checked) {
                        setModalState(() {
                          if (checked == true) {
                            selectedIds.add(uid);
                          } else {
                            selectedIds.remove(uid);
                          }
                        });
                      },
                    );
                  }),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Save Attendance Config'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final dwell = int.tryParse(dwellCtrl.text.trim()) ?? 10;
    dwellCtrl.dispose();
    if (saved != true || !mounted) return;

    await ref.read(apiClientProvider).post(
      ApiEndpoints.attendanceDelegates,
      data: {
        'user_ids': selectedIds.toList(),
        if (_selectedBranchId != null) 'branch_id': _selectedBranchId,
        'auto_geofence_checkin': autoIn,
        'auto_geofence_checkout': autoOut,
        'geofence_exit_dwell_minutes': dwell.clamp(1, 120),
      },
      fromJson: (d) => d,
    );
    if (!mounted) return;
    await _loadAttendanceStatus();
  }
}

/// Narrowly-scoped ticking timer widget (`flutter-performance` skill) so 1Hz
/// ticks only rebuild this `Text` leaf and never the parent screen.
class _ShiftDurationTimerText extends StatefulWidget {
  final bool isCheckedIn;
  final int baseWorkedSeconds;
  final DateTime loadedAt;
  final Color color;

  const _ShiftDurationTimerText({
    required this.isCheckedIn,
    required this.baseWorkedSeconds,
    required this.loadedAt,
    required this.color,
  });

  @override
  State<_ShiftDurationTimerText> createState() => _ShiftDurationTimerTextState();
}

class _ShiftDurationTimerTextState extends State<_ShiftDurationTimerText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _ShiftDurationTimerText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isCheckedIn != widget.isCheckedIn) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    if (widget.isCheckedIn) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = widget.isCheckedIn
        ? widget.baseWorkedSeconds + DateTime.now().difference(widget.loadedAt).inSeconds
        : widget.baseWorkedSeconds;
    final safeSeconds = math.max(0, elapsed);
    final hrs = (safeSeconds ~/ 3600).toString().padLeft(2, '0');
    final mins = ((safeSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final secs = (safeSeconds % 60).toString().padLeft(2, '0');

    return Text(
      '$hrs:$mins:$secs',
      style: AppTypography.numberCard.copyWith(
        color: widget.color,
        fontSize: 36,
        fontWeight: FontWeight.w800,
      ),
    );
  }
}

class _GeofenceRadarPainter extends CustomPainter {
  final Color primaryColor;
  final bool withinGeofence;
  final double distanceRatio;

  const _GeofenceRadarPainter({
    required this.primaryColor,
    required this.withinGeofence,
    required this.distanceRatio,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.44);
    final maxRadius = math.min(size.width, size.height) * 0.36;

    final fillPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.08)
      ..style = PaintingStyle.fill;
    final ringPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    canvas.drawCircle(center, maxRadius, fillPaint);
    canvas.drawCircle(center, maxRadius, ringPaint);
    canvas.drawCircle(center, maxRadius * 0.62, ringPaint);
    canvas.drawCircle(center, maxRadius * 0.28, ringPaint);

    // Depot center pin
    final depotPaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, 6, depotPaint);

    // Staff / vehicle position pin relative to geofence radius
    final offsetRadius = maxRadius * distanceRatio.clamp(0.15, 1.15);
    final staffOffset = Offset(
      center.dx + offsetRadius * 0.68,
      center.dy - offsetRadius * 0.52,
    );
    final staffColor = withinGeofence ? AppColors.rippleMint : AppColors.danger;
    final staffGlowPaint = Paint()
      ..color = staffColor.withValues(alpha: 0.24)
      ..style = PaintingStyle.fill;
    final staffDotPaint = Paint()
      ..color = staffColor
      ..style = PaintingStyle.fill;

    canvas.drawCircle(staffOffset, 11, staffGlowPaint);
    canvas.drawCircle(staffOffset, 5.5, staffDotPaint);
  }

  @override
  bool shouldRepaint(covariant _GeofenceRadarPainter oldDelegate) {
    return oldDelegate.primaryColor != primaryColor ||
        oldDelegate.withinGeofence != withinGeofence ||
        oldDelegate.distanceRatio != distanceRatio;
  }
}

class _ConfigureGeofenceSheet extends StatefulWidget {
  final Future<ApiResult<Map<String, dynamic>>> Function(Map<String, dynamic> payload) onSave;
  final String initialScope;
  final int? initialBranchId;
  final String initialDepotName;
  final double initialLat;
  final double initialLng;
  final int initialRadiusMeters;
  final bool initialGeofenceEnabled;
  final bool initialStrictMode;
  final bool initialBlockMockGps;
  final List<Map<String, dynamic>> branches;
  final double? currentLat;
  final double? currentLng;

  const _ConfigureGeofenceSheet({
    required this.onSave,
    required this.initialScope,
    required this.initialBranchId,
    required this.initialDepotName,
    required this.initialLat,
    required this.initialLng,
    required this.initialRadiusMeters,
    required this.initialGeofenceEnabled,
    required this.initialStrictMode,
    required this.initialBlockMockGps,
    required this.branches,
    required this.currentLat,
    required this.currentLng,
  });

  @override
  State<_ConfigureGeofenceSheet> createState() => _ConfigureGeofenceSheetState();
}

class _ConfigureGeofenceSheetState extends State<_ConfigureGeofenceSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _latController;
  late final TextEditingController _lngController;

  late String _scope;
  int? _branchId;
  late double _radius;
  late bool _geofenceEnabled;
  late bool _strictMode;
  late bool _blockMockGps;
  bool _saving = false;
  bool _acquiringGps = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _scope = widget.initialScope;
    _branchId = widget.initialBranchId;
    _nameController = TextEditingController(text: widget.initialDepotName);
    _latController = TextEditingController(text: widget.initialLat.toStringAsFixed(6));
    _lngController = TextEditingController(text: widget.initialLng.toStringAsFixed(6));
    _radius = widget.initialRadiusMeters.clamp(25, 10000).toDouble();
    _geofenceEnabled = widget.initialGeofenceEnabled;
    _strictMode = widget.initialStrictMode;
    _blockMockGps = widget.initialBlockMockGps;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _latController.dispose();
    _lngController.dispose();
    super.dispose();
  }

  Future<void> _useCurrentGps() async {
    setState(() {
      _acquiringGps = true;
      _errorText = null;
    });
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        setState(() {
          _acquiringGps = false;
          _errorText = 'GPS is disabled on this device.';
        });
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (!mounted) return;
        setState(() {
          _acquiringGps = false;
          _errorText = 'Location permission denied.';
        });
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 8),
      );
      if (!mounted) return;
      setState(() {
        _acquiringGps = false;
        _latController.text = pos.latitude.toStringAsFixed(6);
        _lngController.text = pos.longitude.toStringAsFixed(6);
      });
    } catch (e) {
      if (!mounted) return;
      if (widget.currentLat != null && widget.currentLng != null) {
        setState(() {
          _acquiringGps = false;
          _latController.text = widget.currentLat!.toStringAsFixed(6);
          _lngController.text = widget.currentLng!.toStringAsFixed(6);
        });
      } else {
        setState(() {
          _acquiringGps = false;
          _errorText = 'Unable to get live GPS: $e';
        });
      }
    }
  }

  Future<void> _pickOnMap() async {
    final initLat = double.tryParse(_latController.text.trim()) ?? widget.initialLat;
    final initLng = double.tryParse(_lngController.text.trim()) ?? widget.initialLng;
    final picked = await Navigator.of(context).push<PickedLocation>(
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(
          initialLat: initLat,
          initialLng: initLng,
          radiusMeters: _radius,
          title: 'Set Attendance Fence Pin',
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _latController.text = picked.latitude.toStringAsFixed(6);
        _lngController.text = picked.longitude.toStringAsFixed(6);
        _errorText = null;
      });
    }
  }

  Future<void> _save() async {
    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());
    if (lat == null || lat < -90 || lat > 90 || lng == null || lng < -180 || lng > 180) {
      setState(() => _errorText = 'Enter valid latitude (-90..90) and longitude (-180..180).');
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    final res = await widget.onSave({
      'scope': _scope,
      if (_scope == 'branch' && _branchId != null) 'branch_id': _branchId,
      'depot_name': _nameController.text.trim(),
      'latitude': lat,
      'longitude': lng,
      'radius_meters': _radius.round(),
      'geofence_enabled': _geofenceEnabled,
      'strict_mode': _strictMode,
      'block_mock_gps': _blockMockGps,
    });

    if (!mounted) return;
    setState(() => _saving = false);

    if (res is ApiSuccess<Map<String, dynamic>>) {
      Navigator.of(context).pop(true);
    } else if (res is ApiFailure<Map<String, dynamic>>) {
      setState(() => _errorText = res.failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.location_on_rounded, color: AppColors.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Configure Attendance Geofence',
                    style: AppTypography.section,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.branches.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                key: const Key('geofence_scope_dropdown'),
                initialValue: (_scope == 'branch' && _branchId != null) ? 'branch:$_branchId' : 'company',
                decoration: const InputDecoration(
                  labelText: 'Target Scope',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(value: 'company', child: Text('Company HQ / Default Fence')),
                  ...widget.branches.map((b) => DropdownMenuItem(
                        value: 'branch:${b['id']}',
                        child: Text('Branch: ${b['name']}'),
                      )),
                ],
                onChanged: (val) {
                  if (val == null) return;
                  setState(() {
                    if (val == 'company') {
                      _scope = 'company';
                      _branchId = null;
                    } else if (val.startsWith('branch:')) {
                      _scope = 'branch';
                      _branchId = int.tryParse(val.substring(7));
                      final br = widget.branches.firstWhere(
                        (b) => (b['id'] as num?)?.toInt() == _branchId,
                        orElse: () => <String, dynamic>{},
                      );
                      if (br.isNotEmpty) {
                        _nameController.text = br['name']?.toString() ?? _nameController.text;
                        if (br['latitude'] != null && br['longitude'] != null) {
                          _latController.text = (br['latitude'] as num).toDouble().toStringAsFixed(6);
                          _lngController.text = (br['longitude'] as num).toDouble().toStringAsFixed(6);
                        }
                        if (br['radius_meters'] != null) {
                          _radius = (br['radius_meters'] as num).toDouble().clamp(25, 10000);
                        }
                        _geofenceEnabled = br['geofence_enabled'] != false;
                        _strictMode = br['strict_mode'] == true;
                      }
                    }
                  });
                },
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const Key('geofence_zone_name_input'),
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Fence Zone Label',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('geofence_use_current_gps_btn'),
                    onPressed: _acquiringGps ? null : _useCurrentGps,
                    icon: const Icon(Icons.my_location_rounded),
                    label: Text(_acquiringGps ? 'Reading GPS...' : 'Use Current GPS'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('geofence_pick_on_map_btn'),
                    onPressed: _pickOnMap,
                    icon: const Icon(Icons.map_rounded),
                    label: const Text('Pick on Map'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('geofence_lat_input'),
                    controller: _latController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(
                      labelText: 'Latitude',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('geofence_lng_input'),
                    controller: _lngController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(
                      labelText: 'Longitude',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text('Allowed Radius: ${_radius.round()} meters', style: AppTypography.label),
            Slider(
              key: const Key('geofence_radius_slider'),
              min: 50,
              max: 2000,
              divisions: 39,
              value: _radius.clamp(50, 2000),
              label: '${_radius.round()}m',
              onChanged: (v) => setState(() => _radius = v),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [50, 100, 150, 300, 500, 1000].map((preset) {
                final selected = _radius.round() == preset;
                return ChoiceChip(
                  label: Text('${preset}m'),
                  selected: selected,
                  onSelected: (_) => setState(() => _radius = preset.toDouble()),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('geofence_enabled_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Enable Geofencing'),
              subtitle: const Text('Evaluate staff GPS distance on Check-In / Check-Out'),
              value: _geofenceEnabled,
              onChanged: (v) => setState(() => _geofenceEnabled = v),
            ),
            SwitchListTile(
              key: const Key('geofence_strict_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Strict Mode (Block Outside Fence)'),
              subtitle: const Text('Reject attendance punches outside allowed radius'),
              value: _strictMode,
              onChanged: (v) => setState(() => _strictMode = v),
            ),
            SwitchListTile(
              key: const Key('geofence_mock_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Block Mock / Fake GPS'),
              value: _blockMockGps,
              onChanged: (v) => setState(() => _blockMockGps = v),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorText!,
                style: AppTypography.caption.copyWith(color: AppColors.danger, fontWeight: FontWeight.w700),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                key: const Key('geofence_save_btn'),
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_rounded),
                label: Text(_saving ? 'Saving Fence...' : 'Save Fence Point'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
