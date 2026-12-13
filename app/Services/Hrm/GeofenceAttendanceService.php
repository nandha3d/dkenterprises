<?php

namespace App\Services\Hrm;

use App\Models\Company;
use App\Models\CompanyBranch;
use App\Models\User;
use App\Support\StaffIdentityResolver;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

class GeofenceAttendanceService
{
    public const DEFAULT_LATITUDE = 11.3410;
    public const DEFAULT_LONGITUDE = 77.7172;
    public const DEFAULT_RADIUS_METERS = 150;

    /**
     * Determine whether the authenticated user can view/update geofence settings.
     */
    public function canUserManageGeofence(?User $user, int $companyId): bool
    {
        if (! $user) {
            return false;
        }

        $roleSlug = StaffIdentityResolver::resolveRoleSlug($user);
        if (in_array($roleSlug, ['deliveryDriver', 'tankerDriver', 'cashier', 'fieldAgent'], true)) {
            return false;
        }

        if (StaffIdentityResolver::isSuperAdmin($user)) {
            return true;
        }

        $roles = array_map(
            fn ($r) => strtolower(trim((string) $r)),
            StaffIdentityResolver::resolveUserRoles($user)
        );
        foreach ($roles as $r) {
            if (in_array($r, ['admin', 'superadmin', 'super_admin', 'super admin', 'owner', 'manager', 'administrator'], true)) {
                return true;
            }
        }

        if (Schema::hasTable('company_user')) {
            $pivotRole = DB::table('company_user')
                ->where('company_id', $companyId)
                ->where('user_id', $user->id)
                ->value('role_id_override');

            if ($pivotRole !== null && in_array((int) $pivotRole, [1, 2], true)) {
                return true;
            }
        }

        if (method_exists($user, 'hasPermissionTo')) {
            try {
                if ($user->hasPermissionTo('hrm-setting') || $user->hasPermissionTo('attendance.geofence')) {
                    return true;
                }
            } catch (\Throwable $e) {
            }
        }

        return in_array(strtolower(trim((string) ($user->name ?? ''))), ['admin', 'owner', 'manager', 'superuser'], true);
    }

    /**
     * Determine whether a staff member (admin, manager, permission holder, or delegated cashier)
     * can mark attendance for all team members.
     */
    public function canUserTakeTeamAttendance(?User $user, int $companyId, ?int $branchId = null): bool
    {
        if (! $user) {
            return false;
        }
        if ($this->canUserManageGeofence($user, $companyId)) {
            return true;
        }
        if (class_exists(\App\Services\Platform\PermissionResolverService::class)) {
            if (app(\App\Services\Platform\PermissionResolverService::class)->userHasPermission($user, 'attendance-team-mark', $companyId)) {
                return true;
            }
        }
        if (Schema::hasTable('company_attendance_delegates')) {
            $exists = DB::table('company_attendance_delegates')
                ->where('company_id', $companyId)
                ->where('user_id', $user->id)
                ->where('can_mark_all', true)
                ->when($branchId !== null, fn ($q) => $q->where(fn ($sub) => $sub->whereNull('branch_id')->orWhere('branch_id', $branchId)))
                ->exists();
            if ($exists) {
                return true;
            }
        }
        return false;
    }

    /**
     * List delegated team attendance markers for a company/branch.
     */
    public function getDelegates(int $companyId, ?int $branchId = null): array
    {
        if (! Schema::hasTable('company_attendance_delegates')) {
            return [];
        }
        return DB::table('company_attendance_delegates as cad')
            ->join('users as u', 'u.id', '=', 'cad.user_id')
            ->where('cad.company_id', $companyId)
            ->when($branchId !== null, fn ($q) => $q->where(fn ($sub) => $sub->whereNull('cad.branch_id')->orWhere('cad.branch_id', $branchId)))
            ->orderBy('u.name')
            ->select('cad.id', 'cad.user_id', 'cad.branch_id', 'cad.can_mark_all', 'u.name', 'u.email', 'u.role_id')
            ->get()
            ->map(fn ($r) => (array) $r)
            ->all();
    }

    /**
     * Replace attendance delegates for a company/branch scope.
     */
    public function saveDelegates(int $companyId, ?int $branchId, array $userIds, int $actorId): array
    {
        if (! Schema::hasTable('company_attendance_delegates')) {
            return [];
        }
        $cleanIds = array_values(array_unique(array_filter(array_map('intval', $userIds), fn ($id) => $id > 0)));
        DB::transaction(function () use ($companyId, $branchId, $cleanIds, $actorId) {
            DB::table('company_attendance_delegates')
                ->where('company_id', $companyId)
                ->when($branchId === null, fn ($q) => $q->whereNull('branch_id'), fn ($q) => $q->where('branch_id', $branchId))
                ->delete();

            $now = now();
            foreach ($cleanIds as $uid) {
                DB::table('company_attendance_delegates')->insert([
                    'company_id' => $companyId,
                    'branch_id' => $branchId,
                    'user_id' => $uid,
                    'can_mark_all' => true,
                    'assigned_by' => $actorId,
                    'created_at' => $now,
                    'updated_at' => $now,
                ]);
            }
        });
        return $this->getDelegates($companyId, $branchId);
    }

    /**
     * Great-circle distance in meters between two WGS84 coordinates.
     */
    public function haversineDistanceMeters(float $lat1, float $lon1, float $lat2, float $lon2): float
    {
        $earthRadius = 6371000.0;
        $dLat = deg2rad($lat2 - $lat1);
        $dLon = deg2rad($lon2 - $lon1);

        $a = sin($dLat / 2) * sin($dLat / 2)
            + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLon / 2) * sin($dLon / 2);
        $c = 2 * atan2(sqrt($a), sqrt(max(0.0, 1.0 - $a)));

        return round($earthRadius * $c, 2);
    }

    /**
     * Resolve effective company/branch geofence configuration and all active zones.
     */
    public function getConfig(int $companyId, ?int $branchId = null): array
    {
        $company = Company::find($companyId);
        $companyName = $company?->trade_name ?: $company?->legal_name ?: $company?->name ?: 'Headquarters';

        $settings = $company && is_array($company->settings_json)
            ? $company->settings_json
            : (json_decode((string) ($company?->settings_json ?? ''), true) ?: []);

        $companyGeo = is_array($settings['geofence'] ?? null) ? $settings['geofence'] : [];
        $extraZonesRaw = is_array($settings['geofence_zones'] ?? null) ? $settings['geofence_zones'] : [];

        $branches = [];
        $configuredBranchZones = [];
        $selectedBranchZone = null;

        if (Schema::hasTable('company_branches')) {
            $branchCols = array_flip(Schema::getColumnListing('company_branches'));
            $branchRows = CompanyBranch::query()
                ->where('company_id', $companyId)
                ->when(isset($branchCols['is_active']), fn ($q) => $q->where('is_active', true))
                ->orderBy('id')
                ->get();

            foreach ($branchRows as $row) {
                $bLat = isset($branchCols['latitude']) && $row->latitude !== null ? (float) $row->latitude : null;
                $bLng = isset($branchCols['longitude']) && $row->longitude !== null ? (float) $row->longitude : null;
                $bRadius = isset($branchCols['radius_meters']) && $row->radius_meters
                    ? (int) $row->radius_meters
                    : self::DEFAULT_RADIUS_METERS;
                $bEnabled = isset($branchCols['geofence_enabled']) ? (bool) $row->geofence_enabled : true;
                $bStrict = isset($branchCols['geofence_strict_mode']) ? (bool) $row->geofence_strict_mode : false;
                $bAutoIn = isset($branchCols['auto_geofence_checkin']) ? (bool) $row->auto_geofence_checkin : false;
                $bAutoOut = isset($branchCols['auto_geofence_checkout']) ? (bool) $row->auto_geofence_checkout : false;
                $bDwell = isset($branchCols['geofence_exit_dwell_minutes']) && $row->geofence_exit_dwell_minutes
                    ? (int) $row->geofence_exit_dwell_minutes
                    : 10;

                $branchEntry = [
                    'id' => (int) $row->id,
                    'name' => (string) $row->name,
                    'code' => (string) ($row->code ?? ''),
                    'branch_type' => (string) ($row->branch_type ?? ''),
                    'latitude' => $bLat,
                    'longitude' => $bLng,
                    'radius_meters' => $bRadius,
                    'geofence_enabled' => $bEnabled,
                    'strict_mode' => $bStrict,
                    'auto_geofence_checkin' => $bAutoIn,
                    'auto_geofence_checkout' => $bAutoOut,
                    'geofence_exit_dwell_minutes' => $bDwell,
                    'is_configured' => $bLat !== null && $bLng !== null,
                ];
                $branches[] = $branchEntry;

                if ($bLat !== null && $bLng !== null) {
                    $zone = [
                        'id' => 'branch:' . $row->id,
                        'scope' => 'branch',
                        'branch_id' => (int) $row->id,
                        'name' => (string) $row->name,
                        'latitude' => $bLat,
                        'longitude' => $bLng,
                        'radius_meters' => $bRadius,
                        'geofence_enabled' => $bEnabled,
                        'strict_mode' => $bStrict,
                        'auto_geofence_checkin' => $bAutoIn,
                        'auto_geofence_checkout' => $bAutoOut,
                        'geofence_exit_dwell_minutes' => $bDwell,
                    ];
                    $configuredBranchZones[] = $zone;
                    if ($branchId !== null && (int) $row->id === (int) $branchId) {
                        $selectedBranchZone = $zone;
                    }
                }
            }
        }

        $zones = [];
        $companyPrimaryZone = null;
        if (isset($companyGeo['latitude'], $companyGeo['longitude'])
            && is_numeric($companyGeo['latitude'])
            && is_numeric($companyGeo['longitude'])) {
            $companyPrimaryZone = [
                'id' => 'company:' . $companyId,
                'scope' => 'company',
                'branch_id' => null,
                'name' => (string) ($companyGeo['depot_name'] ?? ($companyName . ' Depot')),
                'latitude' => (float) $companyGeo['latitude'],
                'longitude' => (float) $companyGeo['longitude'],
                'radius_meters' => max(25, min(10000, (int) ($companyGeo['radius_meters'] ?? self::DEFAULT_RADIUS_METERS))),
                'geofence_enabled' => array_key_exists('geofence_enabled', $companyGeo)
                    ? (bool) $companyGeo['geofence_enabled']
                    : true,
                'strict_mode' => (bool) ($companyGeo['strict_mode'] ?? false),
                'auto_geofence_checkin' => (bool) ($companyGeo['auto_geofence_checkin'] ?? false),
                'auto_geofence_checkout' => (bool) ($companyGeo['auto_geofence_checkout'] ?? false),
                'geofence_exit_dwell_minutes' => max(1, min(120, (int) ($companyGeo['geofence_exit_dwell_minutes'] ?? 10))),
            ];
            $zones[] = $companyPrimaryZone;
        }

        foreach ($configuredBranchZones as $bz) {
            $zones[] = $bz;
        }

        $extraZones = [];
        foreach ($extraZonesRaw as $idx => $ez) {
            if (! is_array($ez) || ! isset($ez['latitude'], $ez['longitude'])) {
                continue;
            }
            if (! is_numeric($ez['latitude']) || ! is_numeric($ez['longitude'])) {
                continue;
            }
            $normalizedExtra = [
                'id' => (string) ($ez['id'] ?? ('extra:' . $idx)),
                'scope' => 'extra',
                'branch_id' => null,
                'name' => trim((string) ($ez['name'] ?? ('Zone ' . ($idx + 1)))) ?: ('Zone ' . ($idx + 1)),
                'latitude' => (float) $ez['latitude'],
                'longitude' => (float) $ez['longitude'],
                'radius_meters' => max(25, min(10000, (int) ($ez['radius_meters'] ?? self::DEFAULT_RADIUS_METERS))),
                'geofence_enabled' => array_key_exists('geofence_enabled', $ez) ? (bool) $ez['geofence_enabled'] : true,
                'strict_mode' => (bool) ($ez['strict_mode'] ?? false),
            ];
            $extraZones[] = $normalizedExtra;
            $zones[] = $normalizedExtra;
        }

        $primary = $selectedBranchZone
            ?? $companyPrimaryZone
            ?? ($configuredBranchZones[0] ?? ($extraZones[0] ?? null));

        $isConfigured = $primary !== null;
        $blockMockGps = array_key_exists('block_mock_gps', $companyGeo)
            ? (bool) $companyGeo['block_mock_gps']
            : true;

        return [
            'is_configured' => $isConfigured,
            'scope' => $primary['scope'] ?? 'unconfigured',
            'branch_id' => $primary['branch_id'] ?? null,
            'depot_name' => $primary['name'] ?? ($companyName . ' Depot'),
            'latitude' => (float) ($primary['latitude'] ?? self::DEFAULT_LATITUDE),
            'longitude' => (float) ($primary['longitude'] ?? self::DEFAULT_LONGITUDE),
            'radius_meters' => (int) ($primary['radius_meters'] ?? self::DEFAULT_RADIUS_METERS),
            'geofence_enabled' => $isConfigured
                ? (bool) ($primary['geofence_enabled'] ?? true)
                : (array_key_exists('geofence_enabled', $companyGeo) ? (bool) $companyGeo['geofence_enabled'] : true),
            'strict_mode' => $isConfigured ? (bool) ($primary['strict_mode'] ?? false) : false,
            'auto_geofence_checkin' => (bool) ($primary['auto_geofence_checkin'] ?? ($companyGeo['auto_geofence_checkin'] ?? false)),
            'auto_geofence_checkout' => (bool) ($primary['auto_geofence_checkout'] ?? ($companyGeo['auto_geofence_checkout'] ?? false)),
            'geofence_exit_dwell_minutes' => max(1, min(120, (int) ($primary['geofence_exit_dwell_minutes'] ?? ($companyGeo['geofence_exit_dwell_minutes'] ?? 10)))),
            'block_mock_gps' => $blockMockGps,
            'zones' => $zones,
            'extra_zones' => $extraZones,
            'branches' => $branches,
            'updated_at' => $companyGeo['updated_at'] ?? null,
        ];
    }

    /**
     * Evaluate a GPS coordinate against configured geofence zones and enforcement policy.
     */
    public function evaluatePosition(
        int $companyId,
        float $lat,
        float $lng,
        ?int $branchId = null,
        bool $isMockGps = false
    ): array {
        $config = $this->getConfig($companyId, $branchId);
        $zones = $config['zones'];

        // If a specific configured branch was targeted, evaluate against it first.
        $candidateZones = [];
        if ($branchId !== null) {
            foreach ($zones as $z) {
                if ((int) ($z['branch_id'] ?? 0) === (int) $branchId) {
                    $candidateZones[] = $z;
                }
            }
        }
        if ($candidateZones === []) {
            $enabledZones = array_values(array_filter($zones, fn (array $z) => (bool) ($z['geofence_enabled'] ?? true)));
            $candidateZones = $enabledZones !== [] ? $enabledZones : $zones;
        }
        if ($candidateZones === []) {
            $candidateZones = [[
                'id' => 'fallback:' . $companyId,
                'scope' => 'unconfigured',
                'branch_id' => null,
                'name' => $config['depot_name'],
                'latitude' => $config['latitude'],
                'longitude' => $config['longitude'],
                'radius_meters' => $config['radius_meters'],
                'geofence_enabled' => $config['geofence_enabled'],
                'strict_mode' => false,
            ]];
        }

        $nearestZone = null;
        $nearestDistance = null;
        $matchedZone = null;
        $matchedDistance = null;

        foreach ($candidateZones as $zone) {
            $dist = $this->haversineDistanceMeters(
                $lat,
                $lng,
                (float) $zone['latitude'],
                (float) $zone['longitude']
            );

            if ($nearestDistance === null || $dist < $nearestDistance) {
                $nearestDistance = $dist;
                $nearestZone = $zone;
            }

            if ($dist <= (float) $zone['radius_meters']) {
                if ($matchedDistance === null || $dist < $matchedDistance) {
                    $matchedDistance = $dist;
                    $matchedZone = $zone;
                }
            }
        }

        $activeZone = $matchedZone ?? $nearestZone;
        $distanceMeters = $matchedZone ? $matchedDistance : $nearestDistance;
        $insideRadius = $matchedZone !== null;
        $geofenceEnabled = (bool) ($activeZone['geofence_enabled'] ?? $config['geofence_enabled']);
        $strictMode = $config['is_configured']
            ? (bool) ($activeZone['strict_mode'] ?? $config['strict_mode'])
            : false;

        $blocked = false;
        $blockReason = null;

        if ($isMockGps && $config['block_mock_gps'] && $geofenceEnabled) {
            $blocked = true;
            $blockReason = 'Mock or fake GPS location detected. Disable mock location apps to punch attendance.';
            $withinGeofence = false;
        } else {
            $withinGeofence = $geofenceEnabled ? $insideRadius : true;
            if ($config['is_configured'] && $geofenceEnabled && $strictMode && ! $insideRadius) {
                $blocked = true;
                $rounded = round((float) $distanceMeters);
                $allowed = (int) ($activeZone['radius_meters'] ?? $config['radius_meters']);
                $zoneName = (string) ($activeZone['name'] ?? $config['depot_name']);
                $blockReason = "Outside {$zoneName} geofence ({$rounded}m away; allowed radius {$allowed}m).";
            }
        }

        return [
            'is_configured' => $config['is_configured'],
            'geofence_enabled' => $geofenceEnabled,
            'strict_mode' => $strictMode,
            'block_mock_gps' => $config['block_mock_gps'],
            'is_mock_gps' => $isMockGps,
            'inside_radius' => $insideRadius,
            'within_geofence' => $withinGeofence,
            'blocked' => $blocked,
            'block_reason' => $blockReason,
            'distance_meters' => round((float) $distanceMeters, 2),
            'allowed_radius_meters' => (int) ($activeZone['radius_meters'] ?? $config['radius_meters']),
            'depot_name' => (string) ($activeZone['name'] ?? $config['depot_name']),
            'branch_id' => $activeZone['branch_id'] ?? $config['branch_id'],
            'zone_latitude' => (float) ($activeZone['latitude'] ?? $config['latitude']),
            'zone_longitude' => (float) ($activeZone['longitude'] ?? $config['longitude']),
            'config' => $config,
        ];
    }

    /**
     * Persist geofence settings for a company or branch.
     */
    public function saveConfig(int $companyId, array $payload, ?int $userId = null): array
    {
        $scope = strtolower((string) ($payload['scope'] ?? 'company'));
        $branchId = isset($payload['branch_id']) && is_numeric($payload['branch_id'])
            ? (int) $payload['branch_id']
            : null;
        $radiusMeters = max(25, min(10000, (int) ($payload['radius_meters'] ?? self::DEFAULT_RADIUS_METERS)));
        $geofenceEnabled = array_key_exists('geofence_enabled', $payload)
            ? filter_var($payload['geofence_enabled'], FILTER_VALIDATE_BOOLEAN)
            : true;
        $strictMode = array_key_exists('strict_mode', $payload)
            ? filter_var($payload['strict_mode'], FILTER_VALIDATE_BOOLEAN)
            : false;
        $blockMockGps = array_key_exists('block_mock_gps', $payload)
            ? filter_var($payload['block_mock_gps'], FILTER_VALIDATE_BOOLEAN)
            : true;
        $autoCheckin = array_key_exists('auto_geofence_checkin', $payload)
            ? filter_var($payload['auto_geofence_checkin'], FILTER_VALIDATE_BOOLEAN)
            : null;
        $autoCheckout = array_key_exists('auto_geofence_checkout', $payload)
            ? filter_var($payload['auto_geofence_checkout'], FILTER_VALIDATE_BOOLEAN)
            : null;
        $dwellMinutes = isset($payload['geofence_exit_dwell_minutes']) && is_numeric($payload['geofence_exit_dwell_minutes'])
            ? max(1, min(120, (int) $payload['geofence_exit_dwell_minutes']))
            : null;

        $lat = isset($payload['latitude']) && is_numeric($payload['latitude']) ? (float) $payload['latitude'] : null;
        $lng = isset($payload['longitude']) && is_numeric($payload['longitude']) ? (float) $payload['longitude'] : null;

        if ($scope === 'branch' && $branchId !== null && Schema::hasTable('company_branches')) {
            $branchCols = array_flip(Schema::getColumnListing('company_branches'));
            $branch = CompanyBranch::query()
                ->where('company_id', $companyId)
                ->where('id', $branchId)
                ->firstOrFail();

            if ($lat !== null && isset($branchCols['latitude'])) {
                $branch->latitude = round($lat, 7);
            }
            if ($lng !== null && isset($branchCols['longitude'])) {
                $branch->longitude = round($lng, 7);
            }
            if (isset($branchCols['radius_meters'])) {
                $branch->radius_meters = $radiusMeters;
            }
            if (isset($branchCols['geofence_enabled'])) {
                $branch->geofence_enabled = $geofenceEnabled;
            }
            if (isset($branchCols['geofence_strict_mode'])) {
                $branch->geofence_strict_mode = $strictMode;
            }
            if ($autoCheckin !== null && isset($branchCols['auto_geofence_checkin'])) {
                $branch->auto_geofence_checkin = $autoCheckin;
            }
            if ($autoCheckout !== null && isset($branchCols['auto_geofence_checkout'])) {
                $branch->auto_geofence_checkout = $autoCheckout;
            }
            if ($dwellMinutes !== null && isset($branchCols['geofence_exit_dwell_minutes'])) {
                $branch->geofence_exit_dwell_minutes = $dwellMinutes;
            }
            $branch->save();
        } else {
            $company = Company::findOrFail($companyId);
            $settings = is_array($company->settings_json)
                ? $company->settings_json
                : (json_decode((string) ($company->settings_json ?? ''), true) ?: []);

            $existingGeo = is_array($settings['geofence'] ?? null) ? $settings['geofence'] : [];
            $depotName = trim((string) ($payload['depot_name'] ?? ($existingGeo['depot_name'] ?? '')));
            if ($depotName === '') {
                $depotName = ($company->trade_name ?: $company->legal_name ?: 'Headquarters') . ' Depot';
            }

            if ($lat === null && isset($existingGeo['latitude'])) {
                $lat = (float) $existingGeo['latitude'];
            }
            if ($lng === null && isset($existingGeo['longitude'])) {
                $lng = (float) $existingGeo['longitude'];
            }

            $settings['geofence'] = [
                'depot_name' => $depotName,
                'latitude' => $lat !== null ? round($lat, 7) : self::DEFAULT_LATITUDE,
                'longitude' => $lng !== null ? round($lng, 7) : self::DEFAULT_LONGITUDE,
                'radius_meters' => $radiusMeters,
                'geofence_enabled' => $geofenceEnabled,
                'strict_mode' => $strictMode,
                'block_mock_gps' => $blockMockGps,
                'auto_geofence_checkin' => $autoCheckin ?? (bool) ($existingGeo['auto_geofence_checkin'] ?? false),
                'auto_geofence_checkout' => $autoCheckout ?? (bool) ($existingGeo['auto_geofence_checkout'] ?? false),
                'geofence_exit_dwell_minutes' => $dwellMinutes ?? max(1, min(120, (int) ($existingGeo['geofence_exit_dwell_minutes'] ?? 10))),
                'updated_by' => $userId,
                'updated_at' => now()->toIso8601String(),
            ];

            if (array_key_exists('extra_zones', $payload) && is_array($payload['extra_zones'])) {
                $cleanExtra = [];
                foreach ($payload['extra_zones'] as $idx => $ez) {
                    if (! is_array($ez) || ! isset($ez['latitude'], $ez['longitude'])) {
                        continue;
                    }
                    if (! is_numeric($ez['latitude']) || ! is_numeric($ez['longitude'])) {
                        continue;
                    }
                    $zLat = (float) $ez['latitude'];
                    $zLng = (float) $ez['longitude'];
                    if ($zLat < -90 || $zLat > 90 || $zLng < -180 || $zLng > 180) {
                        continue;
                    }
                    $cleanExtra[] = [
                        'id' => (string) ($ez['id'] ?? ('extra:' . ($idx + 1))),
                        'name' => trim((string) ($ez['name'] ?? ('Zone ' . ($idx + 1)))) ?: ('Zone ' . ($idx + 1)),
                        'latitude' => round($zLat, 7),
                        'longitude' => round($zLng, 7),
                        'radius_meters' => max(25, min(10000, (int) ($ez['radius_meters'] ?? self::DEFAULT_RADIUS_METERS))),
                        'geofence_enabled' => array_key_exists('geofence_enabled', $ez)
                            ? filter_var($ez['geofence_enabled'], FILTER_VALIDATE_BOOLEAN)
                            : true,
                        'strict_mode' => array_key_exists('strict_mode', $ez)
                            ? filter_var($ez['strict_mode'], FILTER_VALIDATE_BOOLEAN)
                            : $strictMode,
                    ];
                }
                $settings['geofence_zones'] = $cleanExtra;
            }

            $company->settings_json = $settings;
            $company->save();
        }

        return $this->getConfig($companyId, $scope === 'branch' ? $branchId : null);
    }

    /**
     * Automated geofence check-in (on boundary entry) & dwell-buffered check-out (on exit).
     */
    public function processGeofenceHeartbeat(
        User $user,
        int $companyId,
        float $lat,
        float $lng,
        ?int $branchId = null,
        bool $isMockGps = false
    ): array {
        $eval = $this->evaluatePosition($companyId, $lat, $lng, $branchId, $isMockGps);
        $config = $eval['config'] ?? $this->getConfig($companyId, $branchId);
        $autoIn = (bool) ($config['auto_geofence_checkin'] ?? false);
        $autoOut = (bool) ($config['auto_geofence_checkout'] ?? false);
        $dwellMinutes = max(1, (int) ($config['geofence_exit_dwell_minutes'] ?? 10));

        if ($eval['blocked']) {
            return [
                'action' => 'blocked',
                'message' => $eval['block_reason'] ?? 'Mock GPS rejected.',
                'inside_radius' => false,
                'distance_meters' => $eval['distance_meters'],
                'allowed_radius_meters' => $eval['allowed_radius_meters'],
            ];
        }

        $employee = StaffIdentityResolver::syncUserEmployee($user, $companyId);
        if (! $employee) {
            return [
                'action' => 'no_employee',
                'message' => 'No employee profile linked to staff user.',
                'inside_radius' => (bool) $eval['inside_radius'],
                'distance_meters' => $eval['distance_meters'],
            ];
        }

        $today = now()->toDateString();
        $nowTime = now()->format('H:i:s');
        $attCols = array_flip(Schema::getColumnListing('attendances'));

        $att = \App\Models\Attendance::withoutGlobalScopes()
            ->where('date', $today)
            ->where('employee_id', $employee->id)
            ->first();

        $inside = (bool) $eval['inside_radius'];
        $hasCheckin = $att && ! empty($att->checkin);
        $hasCheckout = $att && ! empty($att->checkout) && $att->checkout !== '00:00:00';

        // 1. Inside geofence -> Auto Check-in or reset pending exit timer
        if ($inside) {
            if ($att && $att->geofence_exit_detected_at !== null && isset($attCols['geofence_exit_detected_at'])) {
                $att->geofence_exit_detected_at = null;
                $att->save();
            }

            if ($autoIn && ! $hasCheckin) {
                $hrmSetting = \App\Models\HrmSetting::latest()->first();
                $isLate = false;
                $lateMinutes = 0;
                if ($hrmSetting && ! empty($hrmSetting->checkin)) {
                    try {
                        $scheduledIn = \Carbon\Carbon::parse($today . ' ' . $hrmSetting->checkin);
                        $actualIn = \Carbon\Carbon::parse($today . ' ' . $nowTime);
                        if ($actualIn->greaterThan($scheduledIn)) {
                            $lateMinutes = (int) $scheduledIn->diffInMinutes($actualIn);
                            $isLate = $lateMinutes > 0;
                        }
                    } catch (\Throwable $e) {
                    }
                }

                $att = $att ?? new \App\Models\Attendance(['date' => $today, 'employee_id' => $employee->id]);
                if (isset($attCols['company_id'])) {
                    $att->company_id = $companyId;
                }
                if (isset($attCols['branch_id'])) {
                    $att->branch_id = $eval['branch_id'];
                }
                $att->user_id = $user->id;
                $att->checkin = $nowTime;
                $att->status = $isLate ? 0 : 1;
                if (isset($attCols['attendance_status'])) {
                    $att->attendance_status = $isLate ? 'late' : 'present';
                }
                if (isset($attCols['is_late'])) {
                    $att->is_late = $isLate;
                }
                if (isset($attCols['late_minutes'])) {
                    $att->late_minutes = $lateMinutes;
                }
                if (isset($attCols['source'])) {
                    $att->source = 'auto_geofence';
                }
                if (isset($attCols['auto_geofence_checkin'])) {
                    $att->auto_geofence_checkin = true;
                }
                if (isset($attCols['within_geofence'])) {
                    $att->within_geofence = true;
                }
                if (isset($attCols['latitude'])) {
                    $att->latitude = $lat;
                }
                if (isset($attCols['longitude'])) {
                    $att->longitude = $lng;
                }
                if (isset($attCols['distance_meters'])) {
                    $att->distance_meters = (int) round($eval['distance_meters']);
                }
                if (isset($attCols['geofence_zone_name'])) {
                    $att->geofence_zone_name = $eval['depot_name'];
                }
                $att->note = trim(($att->note ?? '') . " [Auto Geofence In @ {$nowTime} ({$eval['depot_name']})]");
                $att->save();

                return [
                    'action' => 'auto_checked_in',
                    'checkin' => $nowTime,
                    'is_late' => $isLate,
                    'inside_radius' => true,
                    'distance_meters' => $eval['distance_meters'],
                    'depot_name' => $eval['depot_name'],
                ];
            }

            return [
                'action' => $hasCheckin ? 'inside_active' : 'inside_idle',
                'inside_radius' => true,
                'distance_meters' => $eval['distance_meters'],
                'depot_name' => $eval['depot_name'],
            ];
        }

        // 2. Outside geofence -> Dwell timer -> Auto Check-out
        if ($autoOut && $hasCheckin && ! $hasCheckout && $att) {
            $exitAt = $att->geofence_exit_detected_at;
            if (! $exitAt) {
                if (isset($attCols['geofence_exit_detected_at'])) {
                    $att->geofence_exit_detected_at = now();
                    $att->save();
                }
                return [
                    'action' => 'exit_dwell_started',
                    'dwell_minutes' => $dwellMinutes,
                    'dwell_minutes_remaining' => $dwellMinutes,
                    'inside_radius' => false,
                    'distance_meters' => $eval['distance_meters'],
                ];
            }

            $elapsed = \Carbon\Carbon::parse($exitAt)->diffInMinutes(now());
            if ($elapsed >= $dwellMinutes) {
                $att->checkout = $nowTime;
                if (isset($attCols['auto_geofence_checkout'])) {
                    $att->auto_geofence_checkout = true;
                }
                if (isset($attCols['checkout_within_geofence'])) {
                    $att->checkout_within_geofence = false;
                }
                if (isset($attCols['checkout_latitude'])) {
                    $att->checkout_latitude = $lat;
                }
                if (isset($attCols['checkout_longitude'])) {
                    $att->checkout_longitude = $lng;
                }
                if (isset($attCols['checkout_distance_meters'])) {
                    $att->checkout_distance_meters = (int) round($eval['distance_meters']);
                }
                if (isset($attCols['worked_minutes']) && ! empty($att->checkin)) {
                    try {
                        $inT = \Carbon\Carbon::parse($today . ' ' . $att->checkin);
                        $outT = \Carbon\Carbon::parse($today . ' ' . $nowTime);
                        $att->worked_minutes = max(0, $inT->diffInMinutes($outT));
                    } catch (\Throwable $e) {
                    }
                }
                $att->note = trim(($att->note ?? '') . " [Auto Geofence Out after {$elapsed}m dwell]");
                $att->save();

                return [
                    'action' => 'auto_checked_out',
                    'checkout' => $nowTime,
                    'inside_radius' => false,
                    'distance_meters' => $eval['distance_meters'],
                ];
            }

            return [
                'action' => 'exit_dwell_pending',
                'dwell_minutes' => $dwellMinutes,
                'dwell_minutes_remaining' => max(1, $dwellMinutes - $elapsed),
                'inside_radius' => false,
                'distance_meters' => $eval['distance_meters'],
            ];
        }

        return [
            'action' => 'noop',
            'inside_radius' => $inside,
            'distance_meters' => $eval['distance_meters'],
            'auto_geofence_checkin' => $autoIn,
            'auto_geofence_checkout' => $autoOut,
        ];
    }
}
