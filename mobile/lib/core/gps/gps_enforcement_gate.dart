import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/app_typography.dart';
import 'gps_service.dart';

/// Wraps operational driver routes so Delivery Boys & Tanker Drivers must keep
/// device GPS location services active at all times on mobile devices.
///
/// Desktop & web sessions bypass OS location locking while still allowing
/// GPS coordinates to be pinned on interactive maps.
class GpsEnforcementGate extends ConsumerStatefulWidget {
  final Widget child;
  final bool enforceOverrideForTest;

  const GpsEnforcementGate({
    super.key,
    required this.child,
    this.enforceOverrideForTest = false,
  });

  @override
  ConsumerState<GpsEnforcementGate> createState() => _GpsEnforcementGateState();
}

class _GpsEnforcementGateState extends ConsumerState<GpsEnforcementGate>
    with WidgetsBindingObserver {
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(gpsPingerProvider).checkNow(requestIfDenied: false));
    }
  }

  Future<void> _retryCheck({
    required bool openSettingsFirst,
    bool promptBackgroundPermission = false,
  }) async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final gpsService = ref.read(gpsServiceProvider);
      final pinger = ref.read(gpsPingerProvider);
      if (openSettingsFirst) {
        final status = pinger.snapshot.status;
        if (status == GpsHealthStatus.permissionDeniedForever) {
          await gpsService.openAppSettings();
        } else {
          await gpsService.openLocationSettings();
        }
      }
      final next = await pinger.checkNow(requestIfDenied: true);
      if (promptBackgroundPermission &&
          (next.status == GpsHealthStatus.backgroundPermissionDenied ||
              (next.isGpsReady && !next.hasBackgroundPermission))) {
        await gpsService.openAppSettings();
      }
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  bool _isDriverRoleSlug(String? rawRole) {
    final slug = (rawRole ?? '').trim().toLowerCase();
    return slug == 'delivery_driver' ||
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
        slug == 'driver' ||
        slug == 'tanker_driver' ||
        slug == 'tankerdriver' ||
        slug == 'tanker';
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authNotifierProvider);
    final pinger = ref.watch(gpsPingerProvider);
    final gpsService = ref.watch(gpsServiceProvider);
    final rippleRole = ref.watch(activeRippleRoleProvider);

    final isDriver = rippleRole == RippleRole.driver ||
        _isDriverRoleSlug(auth.user?.role) ||
        auth.roles.any(_isDriverRoleSlug);
    final snap = pinger.snapshot;
    final mustBlock = auth.isAuthenticated &&
        isDriver &&
        (gpsService.isMobileHardware || widget.enforceOverrideForTest) &&
        (!snap.isGpsReady || !snap.hasBackgroundPermission || snap.isMocked);

    if (!mustBlock) {
      return widget.child;
    }

    final skin = RippleSkin.of(context);
    final isMock = snap.isMocked;
    final isOff = snap.status == GpsHealthStatus.serviceDisabled;
    final isPermanent = snap.status == GpsHealthStatus.permissionDeniedForever;
    final isBackgroundDenied =
        snap.status == GpsHealthStatus.backgroundPermissionDenied ||
            (snap.isGpsReady && !snap.hasBackgroundPermission);

    final title = isMock
        ? 'Mock Location App Blocked'
        : isOff
            ? 'Turn On Device GPS'
            : isBackgroundDenied
                ? 'Background GPS Required ("Allow all the time")'
                : 'Location Permission Required';

    final description = isMock
        ? 'Simulated GPS coordinates were detected. Disable all mock location apps to resume deliveries and billing.'
        : isOff
            ? 'Active duty requires continuous GPS location tracking for geofenced deliveries, trip mileage, and live supervisor safety alerts.'
            : isBackgroundDenied
                ? 'Delivery boys & drivers must enable "Allow all the time" location access so live route, geofence, and trip tracking continue even when the screen is locked or another app is open.'
                : 'Grant location access first, then select "Allow all the time" so deliveries and route tracking remain verified even in the background.';

    final foregroundReady = snap.status == GpsHealthStatus.ready ||
        snap.status == GpsHealthStatus.backgroundPermissionDenied;
    final backgroundReady = snap.hasBackgroundPermission;

    return Stack(
      children: [
        AbsorbPointer(
          absorbing: true,
          child: ExcludeSemantics(child: widget.child),
        ),
        Positioned.fill(
          child: Material(
            color: skin.canvas.withValues(alpha: 0.96),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: skin.surface,
                        borderRadius: BorderRadius.circular(skin.cardRadius),
                        border: Border.all(
                          color: AppColors.danger.withValues(alpha: 0.35),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: AppColors.danger.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              isMock
                                  ? Icons.gpp_bad_rounded
                                  : isBackgroundDenied
                                      ? Icons.my_location_rounded
                                      : Icons.location_off_rounded,
                              color: AppColors.danger,
                              size: 34,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: AppTypography.title
                                .copyWith(color: skin.ink),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            description,
                            textAlign: TextAlign.center,
                            style: AppTypography.body
                                .copyWith(color: skin.muted, height: 1.45),
                          ),
                          if (!isMock) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: skin.canvas,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: skin.hairline),
                              ),
                              child: Column(
                                children: [
                                  _GpsChecklistRow(
                                    label: '1. Device GPS & Location Access',
                                    ready: !isOff && foregroundReady,
                                    skin: skin,
                                  ),
                                  const SizedBox(height: 8),
                                  _GpsChecklistRow(
                                    label: '2. Background GPS ("Allow all the time")',
                                    ready: backgroundReady,
                                    skin: skin,
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: AppColors.warning.withValues(alpha: 0.12),
                              borderRadius:
                                  BorderRadius.circular(skin.pillRadius),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.notifications_active_rounded,
                                    size: 16, color: AppColors.warning),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Supervisor alerted when duty GPS is disabled',
                                    style: AppTypography.caption.copyWith(
                                      color: AppColors.warning,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 22),
                          if (!isMock) ...[
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const Key('gps_gate_primary_btn'),
                                onPressed: _checking
                                    ? null
                                    : () => _retryCheck(
                                          openSettingsFirst:
                                              isOff || isPermanent,
                                          promptBackgroundPermission:
                                              isBackgroundDenied,
                                        ),
                                icon: Icon(isPermanent
                                    ? Icons.settings_rounded
                                    : Icons.gps_fixed_rounded),
                                label: Text(
                                  isOff
                                      ? 'Enable GPS in Settings'
                                      : isPermanent
                                          ? 'Open App Location Settings'
                                          : isBackgroundDenied
                                              ? 'Allow Background GPS ("All the time")'
                                              : 'Grant Continuous GPS Access',
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const Key('gps_gate_verify_btn'),
                              onPressed: _checking
                                  ? null
                                  : () => _retryCheck(openSettingsFirst: false),
                              icon: _checking
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.refresh_rounded),
                              label: Text(_checking
                                  ? 'Checking GPS...'
                                  : 'Verify GPS Signal Now'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            key: const Key('gps_gate_logout_btn'),
                            onPressed: _checking
                                ? null
                                : () => ref
                                    .read(authNotifierProvider.notifier)
                                    .logout(),
                            child: const Text('Sign Out'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GpsChecklistRow extends StatelessWidget {
  final String label;
  final bool ready;
  final RippleSkin skin;

  const _GpsChecklistRow({
    required this.label,
    required this.ready,
    required this.skin,
  });

  @override
  Widget build(BuildContext context) {
    final color = ready ? AppColors.rippleMint : AppColors.danger;
    return Row(
      children: [
        Icon(
          ready ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
          color: color,
          size: 18,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: AppTypography.caption.copyWith(
              color: skin.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          ready ? 'Active' : 'Required',
          style: AppTypography.caption.copyWith(
            color: color,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
