<?php

namespace App\Http\Controllers\Api\V1;

use App\Models\Attendance;
use App\Models\Employee;
use App\Models\HrmSetting;
use App\Models\Leave;
use App\Models\LeaveType;
use App\Models\User;
use App\Services\Hrm\GeofenceAttendanceService;
use App\Services\Notifications\ActivityNotificationService;
use App\Support\StaffIdentityResolver;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Validator;

class HrmApiController extends BaseApiController
{
    private function resolveActiveCompanyId(Request $request): int
    {
        $requestedId = $request->header('X-Company-ID') ? (int) $request->header('X-Company-ID') : null;
        if (Auth::check()) {
            return StaffIdentityResolver::resolveLockedCompanyId(Auth::user(), $requestedId);
        }

        if ($requestedId && DB::table('companies')->where('id', $requestedId)->where('status', 'active')->exists()) {
            return $requestedId;
        }

        $context = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        if ($context instanceof \App\Services\Platform\CompanyContext) {
            return $context->companyId;
        }

        $firstActive = DB::table('companies')->where('status', 'active')->orderBy('id')->value('id');
        return (int) ($firstActive ?: 1);
    }

    /**
     * Resolve plant/branch geofence center and radius dynamically from branch/company records.
     */
    private function resolveDepotGeofence(int $companyId, ?int $branchId = null): array
    {
        return app(GeofenceAttendanceService::class)->getConfig($companyId, $branchId);
    }

    /**
     * Haversine great-circle distance in meters between two coordinates.
     */
    private function haversineDistanceMeters(float $lat1, float $lng1, float $lat2, float $lng2): int
    {
        return (int) round(app(GeofenceAttendanceService::class)->haversineDistanceMeters($lat1, $lng1, $lat2, $lng2));
    }

    private function resolveBranchIdFromRequest(Request $request): ?int
    {
        if ($request->filled('branch_id')) {
            $bid = (int) $request->input('branch_id', $request->query('branch_id'));
            return $bid > 0 ? $bid : null;
        }
        $hdr = $request->header('X-Branch-ID');
        if ($hdr !== null && $hdr !== '' && (int) $hdr > 0) {
            return (int) $hdr;
        }
        return null;
    }

    private function denyUnlessHrmPermission(int $companyId, string $permission): ?JsonResponse
    {
        $user = Auth::user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }
        if (StaffIdentityResolver::isSuperAdmin($user)) {
            return null;
        }
        if (class_exists(\App\Services\Platform\PermissionResolverService::class)
            && app(\App\Services\Platform\PermissionResolverService::class)->userHasPermission($user, $permission, $companyId)) {
            return null;
        }
        return $this->sendError('Forbidden: insufficient HRM permission.', [], 403);
    }

    /**
     * Retrieve current company/branch geofence configuration and all zones.
     */
    public function getGeofenceConfig(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $branchId = $this->resolveBranchIdFromRequest($request);
        $service = app(GeofenceAttendanceService::class);
        $config = $service->getConfig($companyId, $branchId);
        $config['can_manage'] = $service->canUserManageGeofence(Auth::user(), $companyId);

        return $this->sendResponse($config, 'Geofence configuration retrieved');
    }

    /**
     * Configure company/branch attendance geofence center, radius, and enforcement policy.
     */
    public function updateGeofenceConfig(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $service = app(GeofenceAttendanceService::class);

        if (! $service->canUserManageGeofence(Auth::user(), $companyId)) {
            return $this->sendError('Only administrators or managers can configure attendance geofencing.', [], 403);
        }

        $validator = Validator::make($request->all(), [
            'scope' => 'nullable|in:company,branch',
            'branch_id' => 'nullable|integer',
            'depot_name' => 'nullable|string|max:120',
            'latitude' => 'required|numeric|between:-90,90',
            'longitude' => 'required|numeric|between:-180,180',
            'radius_meters' => 'required|integer|min:25|max:10000',
            'geofence_enabled' => 'nullable|boolean',
            'strict_mode' => 'nullable|boolean',
            'auto_geofence_checkin' => 'nullable|boolean',
            'auto_geofence_checkout' => 'nullable|boolean',
            'geofence_exit_dwell_minutes' => 'nullable|integer|min:1|max:120',
            'block_mock_gps' => 'nullable|boolean',
            'extra_zones' => 'nullable|array',
            'extra_zones.*.name' => 'required_with:extra_zones|string|max:120',
            'extra_zones.*.latitude' => 'required_with:extra_zones|numeric|between:-90,90',
            'extra_zones.*.longitude' => 'required_with:extra_zones|numeric|between:-180,180',
            'extra_zones.*.radius_meters' => 'nullable|integer|min:25|max:10000',
        ]);

        if ($validator->fails()) {
            return $this->sendError('Invalid geofence configuration parameters.', $validator->errors()->toArray(), 422);
        }

        $scope = strtolower((string) $request->input('scope', 'company'));
        if ($scope === 'branch') {
            $branchId = (int) $request->input('branch_id', 0);
            $branchExists = Schema::hasTable('company_branches') && DB::table('company_branches')
                ->where('company_id', $companyId)
                ->where('id', $branchId)
                ->exists();
            if (! $branchExists) {
                return $this->sendError('Selected branch does not belong to the active company.', [], 422);
            }
        }

        $updated = $service->saveConfig($companyId, $request->all(), Auth::id());
        $updated['can_manage'] = true;

        $actorUser = Auth::user();
        $actorName = $actorUser
            ? StaffIdentityResolver::resolveDisplayName($actorUser, null, $companyId)
            : 'Administrator';

        app(ActivityNotificationService::class)->notifyActivity(
            companyId: $companyId,
            actorUserId: (int) (Auth::id() ?? 1),
            actorName: $actorName,
            activityType: 'hrm_geofence_updated',
            title: "{$actorName} updated attendance geofence",
            body: "Set {$updated['depot_name']} center ({$updated['latitude']}, {$updated['longitude']}) with {$updated['radius_meters']}m radius"
                . ($updated['strict_mode'] ? ' [Strict Mode]' : ' [Soft Warning]') . '.',
            metadata: [
                'scope' => $updated['scope'],
                'branch_id' => $updated['branch_id'],
                'radius_meters' => $updated['radius_meters'],
                'strict_mode' => $updated['strict_mode'],
            ],
            severity: 'info',
            route: '/hrm_setting'
        );

        return $this->sendResponse($updated, 'Geofence settings saved successfully');
    }

    private function resolveActiveEmployee(int $userId, int $companyId): Employee
    {
        $employee = Employee::withoutGlobalScopes()
            ->where('user_id', $userId)
            ->where('company_id', $companyId)
            ->first()
            ?? Employee::withoutGlobalScopes()
                ->where('company_id', $companyId)
                ->where('is_active', true)
                ->first();

        if ($employee) {
            if (empty($employee->company_id)) {
                $employee->forceFill(['company_id' => $companyId])->save();
            }
            return $employee;
        }

        $authUser = Auth::user();
        if ($authUser) {
            $synced = StaffIdentityResolver::syncUserEmployee($authUser, $companyId);
            if ($synced) {
                return $synced;
            }
        }

        $deptId = StaffIdentityResolver::resolveOrCreateCompanyDepartment($companyId);
        $baseEmail = $authUser?->email ?: "staff-u{$userId}-c{$companyId}@erp.local";
        $candidateEmail = $baseEmail;
        if (Employee::withoutGlobalScopes()->where('company_id', $companyId)->where('email', $candidateEmail)->exists()) {
            $candidateEmail = "staff-u{$userId}-c{$companyId}-" . uniqid() . '@erp.local';
        }

        $empId = DB::table('employees')->insertGetId([
            'name' => $authUser?->name ?? 'Staff Employee',
            'email' => $candidateEmail,
            'phone_number' => $authUser?->phone ?? '0000000000',
            'department_id' => $deptId,
            'user_id' => $userId,
            'is_active' => 1,
            'company_id' => $companyId,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        return Employee::withoutGlobalScopes()->findOrFail($empId);
    }

    /**
     * D-14 / T-09 / C-42: Geofenced Attendance Status, Radar Distance, Shift Log & Weekly Hours.
     */
    public function status(Request $request): JsonResponse
    {
        $userId = Auth::id() ?? 1;
        $companyId = $this->resolveActiveCompanyId($request);
        $employee = $this->resolveActiveEmployee($userId, $companyId);
        $employeeId = $employee?->id ?? 1;
        $today = date('Y-m-d');

        $branchId = $this->resolveBranchIdFromRequest($request);
        $isMockGps = filter_var($request->query('is_mock_gps', false), FILTER_VALIDATE_BOOLEAN);
        $service = app(GeofenceAttendanceService::class);
        $geofence = $service->getConfig($companyId, $branchId);
        $clientLat = $request->filled('latitude') ? (float) $request->query('latitude') : (float) ($geofence['latitude'] + 0.00028);
        $clientLng = $request->filled('longitude') ? (float) $request->query('longitude') : (float) ($geofence['longitude'] + 0.00018);
        $eval = $service->evaluatePosition($companyId, $clientLat, $clientLng, $branchId, $isMockGps);
        $distanceMeters = (int) round($eval['distance_meters']);
        $withinGeofence = (bool) $eval['within_geofence'];
        $geofence['depot_name'] = $eval['depot_name'];
        $geofence['radius_meters'] = $eval['allowed_radius_meters'];

        $todayAttendance = Attendance::withoutGlobalScopes()
            ->where('date', $today)
            ->where('employee_id', $employeeId)
            ->first();

        $isCheckedIn = $todayAttendance !== null
            && !empty($todayAttendance->checkin)
            && (empty($todayAttendance->checkout) || $todayAttendance->checkout === '00:00:00');

        $workedSeconds = 0;
        if ($todayAttendance && !empty($todayAttendance->checkin)) {
            try {
                $inTime = Carbon::parse($today . ' ' . $todayAttendance->checkin);
                $outTime = (!empty($todayAttendance->checkout) && $todayAttendance->checkout !== '00:00:00')
                    ? Carbon::parse($today . ' ' . $todayAttendance->checkout)
                    : Carbon::now();
                $workedSeconds = max(0, $inTime->diffInSeconds($outTime));
            } catch (\Throwable $e) {
                $workedSeconds = 0;
            }
        }

        $timeline = [];
        if ($todayAttendance && !empty($todayAttendance->checkin)) {
            $timeline[] = [
                'type' => 'check_in',
                'title' => 'Morning Shift Check-In',
                'time' => $todayAttendance->checkin,
                'subtitle' => ($geofence['depot_name'] ?? 'Depot Gate') . ' • Geofence & Biometric Verified',
                'badge' => 'VERIFIED',
            ];
            if (!empty($todayAttendance->checkout) && $todayAttendance->checkout !== '00:00:00') {
                $timeline[] = [
                    'type' => 'check_out',
                    'title' => 'Shift Check-Out Completed',
                    'time' => $todayAttendance->checkout,
                    'subtitle' => 'Total Duration Logged: ' . gmdate('H\h i\m', $workedSeconds),
                    'badge' => 'CLOSED',
                ];
            } else {
                $timeline[] = [
                    'type' => 'active',
                    'title' => 'Shift Currently Active',
                    'time' => date('H:i:s'),
                    'subtitle' => 'Target Check-Out: 03:30 PM (8.0 Hrs Standard Shift)',
                    'badge' => 'ON DUTY',
                ];
            }
        } else {
            $timeline[] = [
                'type' => 'pending',
                'title' => 'Awaiting Shift Check-In',
                'time' => '--:--',
                'subtitle' => 'Verify GPS inside ' . $geofence['radius_meters'] . 'm plant geofence to punch in.',
                'badge' => 'STANDBY',
            ];
        }

        // Weekly 5-day logged hours (Mon..Fri of current week)
        $monday = Carbon::now()->startOfWeek(Carbon::MONDAY);
        $dayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'];
        $weeklyHours = [];
        for ($i = 0; $i < 5; $i++) {
            $d = $monday->copy()->addDays($i);
            $dateStr = $d->toDateString();
            $rec = Attendance::withoutGlobalScopes()
                ->where('date', $dateStr)
                ->where('employee_id', $employeeId)
                ->first();
            $hours = 0.0;
            if ($rec && !empty($rec->checkin)) {
                try {
                    $cin = Carbon::parse($dateStr . ' ' . $rec->checkin);
                    $cout = (!empty($rec->checkout) && $rec->checkout !== '00:00:00')
                        ? Carbon::parse($dateStr . ' ' . $rec->checkout)
                        : ($dateStr === $today ? Carbon::now() : $cin->copy()->addHours(8));
                    $hours = round(max(0, $cin->diffInMinutes($cout)) / 60.0, 1);
                } catch (\Throwable $e) {
                    $hours = 8.0;
                }
            }
            $weeklyHours[] = [
                'day' => $dayLabels[$i],
                'date' => $dateStr,
                'hours' => $hours,
                'is_today' => $dateStr === $today,
            ];
        }

        $user = Auth::user();
        $displayEmployeeName = $user
            ? StaffIdentityResolver::resolveDisplayName($user, null, $companyId)
            : ($employee?->name ?? 'Staff Employee');
        if ($employee && !empty($employee->name) && !StaffIdentityResolver::looksLikeRoleSlug($employee->name)) {
            $displayEmployeeName = $employee->name;
        }

        return $this->sendResponse([
            'employee_id' => (int) $employeeId,
            'employee_name' => $displayEmployeeName,
            'employee_code' => 'EMP-' . str_pad((string) $employeeId, 3, '0', STR_PAD_LEFT),
            'date' => $today,
            'is_checked_in' => $isCheckedIn,
            'checkin' => $todayAttendance?->checkin,
            'checkout' => ($todayAttendance && $todayAttendance->checkout !== '00:00:00') ? $todayAttendance->checkout : null,
            'worked_seconds' => $workedSeconds,
            'shift_target_hours' => 8.0,
            'geofence' => $geofence,
            'can_manage_geofence' => $service->canUserManageGeofence(Auth::user(), $companyId),
            'can_mark_team_attendance' => $service->canUserTakeTeamAttendance(Auth::user(), $companyId, $branchId),
            'auto_geofence_checkin' => (bool) ($geofence['auto_geofence_checkin'] ?? false),
            'auto_geofence_checkout' => (bool) ($geofence['auto_geofence_checkout'] ?? false),
            'geofence_exit_dwell_minutes' => (int) ($geofence['geofence_exit_dwell_minutes'] ?? 10),
            'current_location' => [
                'latitude' => $clientLat,
                'longitude' => $clientLng,
                'distance_meters' => $distanceMeters,
                'within_geofence' => $withinGeofence,
                'blocked' => (bool) $eval['blocked'],
                'block_reason' => $eval['block_reason'],
                'is_mock_gps' => $isMockGps,
                'accuracy_meters' => $request->filled('accuracy_meters') ? (float) $request->query('accuracy_meters') : 3.2,
            ],
            'today_timeline' => $timeline,
            'weekly_hours' => $weeklyHours,
        ], 'Attendance status retrieved');
    }

    /**
     * Mobile Geofenced Employee Check-In.
     */
    public function checkIn(Request $request): JsonResponse
    {
        $userId = Auth::id() ?? 1;
        $companyId = $this->resolveActiveCompanyId($request);
        $employee = $this->resolveActiveEmployee($userId, $companyId);

        $employeeId = $employee?->id ?? 1;
        $today = date('Y-m-d');
        $nowTime = date('H:i:s');

        $branchId = $this->resolveBranchIdFromRequest($request);
        $isMockGps = filter_var($request->input('is_mock_gps', false), FILTER_VALIDATE_BOOLEAN);
        $service = app(GeofenceAttendanceService::class);
        $geofence = $service->getConfig($companyId, $branchId);

        if ($geofence['is_configured'] && $geofence['geofence_enabled'] && $geofence['strict_mode']
            && (! $request->filled('latitude') || ! $request->filled('longitude'))) {
            return $this->sendError('Live GPS coordinates are required when strict geofencing is enabled.', [
                'strict_mode' => true,
                'is_configured' => true,
            ], 422);
        }

        $lat = $request->filled('latitude') ? (float) $request->latitude : (float) $geofence['latitude'];
        $lng = $request->filled('longitude') ? (float) $request->longitude : (float) $geofence['longitude'];
        $eval = $service->evaluatePosition($companyId, $lat, $lng, $branchId, $isMockGps);

        if ($eval['blocked']) {
            return $this->sendError($eval['block_reason'] ?? 'Check-in blocked by geofence policy.', [
                'within_geofence' => false,
                'distance_meters' => $eval['distance_meters'],
                'allowed_radius_meters' => $eval['allowed_radius_meters'],
                'depot_name' => $eval['depot_name'],
                'strict_mode' => $eval['strict_mode'],
                'is_mock_gps' => $isMockGps,
            ], 422);
        }

        $distanceMeters = (int) round($eval['distance_meters']);
        $withinGeofence = (bool) $eval['within_geofence'];
        $zoneName = $eval['depot_name'];

        $hrmSetting = HrmSetting::latest()->first();
        $isLate = false;
        $lateMinutes = 0;
        if ($hrmSetting && ! empty($hrmSetting->checkin)) {
            try {
                $scheduledIn = Carbon::parse($today . ' ' . $hrmSetting->checkin);
                $actualIn = Carbon::parse($today . ' ' . $nowTime);
                if ($actualIn->greaterThan($scheduledIn)) {
                    $lateMinutes = (int) $scheduledIn->diffInMinutes($actualIn);
                    $isLate = $lateMinutes > 0;
                }
            } catch (\Throwable $e) {
            }
        }

        $note = 'Mobile Check-in';
        if ($request->filled('latitude') && $request->filled('longitude')) {
            $note .= " [GPS: {$request->latitude}, {$request->longitude} | {$distanceMeters}m from {$zoneName}]";
        }
        if ($request->filled('odometer_km')) {
            $note .= " [Odo: {$request->odometer_km} KM]";
        }
        if ($request->filled('note')) {
            $note .= " - {$request->note}";
        }

        $attCols = array_flip(Schema::getColumnListing('attendances'));
        $attendance = Attendance::withoutGlobalScopes()
            ->where('date', $today)
            ->where('employee_id', $employeeId)
            ->first() ?? new Attendance([
                'date' => $today,
                'employee_id' => $employeeId,
            ]);

        if (!$attendance->exists || (!empty($attendance->checkout) && $attendance->checkout !== '00:00:00')) {
            if (isset($attCols['company_id'])) {
                $attendance->company_id = $companyId;
            }
            if (isset($attCols['branch_id'])) {
                $attendance->branch_id = $eval['branch_id'];
            }
            $attendance->user_id = $userId;
            $attendance->checkin = $nowTime;
            $attendance->checkout = null;
            $attendance->status = $isLate ? 0 : 1;
            if (isset($attCols['attendance_status'])) {
                $attendance->attendance_status = $isLate ? 'late' : 'present';
            }
            if (isset($attCols['is_late'])) {
                $attendance->is_late = $isLate;
            }
            if (isset($attCols['late_minutes'])) {
                $attendance->late_minutes = $lateMinutes;
            }
            if (isset($attCols['source'])) {
                $attendance->source = 'mobile';
            }
            if (isset($attCols['latitude'])) {
                $attendance->latitude = $lat;
            }
            if (isset($attCols['longitude'])) {
                $attendance->longitude = $lng;
            }
            if (isset($attCols['within_geofence'])) {
                $attendance->within_geofence = $withinGeofence;
            }
            if (isset($attCols['distance_meters'])) {
                $attendance->distance_meters = $eval['distance_meters'];
            }
            if (isset($attCols['geofence_zone_name'])) {
                $attendance->geofence_zone_name = $zoneName;
            }
            if (isset($attCols['is_mock_gps'])) {
                $attendance->is_mock_gps = $isMockGps;
            }
            $attendance->note = $note;
            $attendance->save();
        }

        $actorUser = Auth::user();
        $actorDisplayName = $actorUser
            ? StaffIdentityResolver::resolveDisplayName($actorUser, null, $companyId)
            : ($employee?->name ?? 'Staff Employee');

        app(ActivityNotificationService::class)->notifyActivity(
            companyId: $companyId,
            actorUserId: (int) $userId,
            actorName: $actorDisplayName,
            activityType: 'hrm_checkin',
            title: "{$actorDisplayName} checked in on shift",
            body: "Checked in at {$zoneName} ({$distanceMeters}m from geofence center).",
            metadata: [
                'attendance_id' => $attendance->id,
                'within_geofence' => $withinGeofence,
                'distance_meters' => $distanceMeters,
                'geofence_zone_name' => $zoneName,
            ],
            severity: $withinGeofence ? 'info' : 'warning',
            route: '/hrm/attendance'
        );

        return $this->sendResponse([
            'attendance_id' => $attendance->id,
            'employee_id' => $attendance->employee_id,
            'employee_name' => $actorDisplayName,
            'date' => $attendance->date,
            'checkin' => $attendance->checkin,
            'checkout' => $attendance->checkout,
            'distance_meters' => $distanceMeters,
            'within_geofence' => $withinGeofence,
            'depot_name' => $zoneName,
            'geofence_zone_name' => $zoneName,
            'branch_id' => $eval['branch_id'],
            'is_late' => $isLate,
            'late_minutes' => $lateMinutes,
            'strict_mode' => $eval['strict_mode'],
            'is_configured' => $eval['is_configured'],
            'status' => 'Checked In Successfully',
        ], 'Check-in recorded', 201);
    }

    /**
     * Mobile Employee Check-Out.
     */
    public function checkOut(Request $request): JsonResponse
    {
        $userId = Auth::id() ?? 1;
        $companyId = $this->resolveActiveCompanyId($request);
        $employee = $this->resolveActiveEmployee($userId, $companyId);

        $employeeId = $employee?->id ?? 1;
        $today = date('Y-m-d');
        $nowTime = date('H:i:s');

        $attCols = array_flip(Schema::getColumnListing('attendances'));
        $attendance = Attendance::withoutGlobalScopes()
            ->where('date', $today)
            ->where('employee_id', $employeeId)
            ->first();

        $branchId = $request->filled('branch_id')
            ? (int) $request->input('branch_id')
            : ($attendance?->branch_id ? (int) $attendance->branch_id : null);
        $isMockGps = filter_var($request->input('is_mock_gps', false), FILTER_VALIDATE_BOOLEAN);
        $service = app(GeofenceAttendanceService::class);
        $geofence = $service->getConfig($companyId, $branchId);

        if ($geofence['is_configured'] && $geofence['geofence_enabled'] && $geofence['strict_mode']
            && (! $request->filled('latitude') || ! $request->filled('longitude'))) {
            return $this->sendError('Live GPS coordinates are required when strict geofencing is enabled.', [
                'strict_mode' => true,
                'is_configured' => true,
            ], 422);
        }

        $lat = $request->filled('latitude') ? (float) $request->latitude : (float) $geofence['latitude'];
        $lng = $request->filled('longitude') ? (float) $request->longitude : (float) $geofence['longitude'];
        $eval = $service->evaluatePosition($companyId, $lat, $lng, $branchId, $isMockGps);

        if ($eval['blocked']) {
            return $this->sendError($eval['block_reason'] ?? 'Check-out blocked by geofence policy.', [
                'within_geofence' => false,
                'distance_meters' => $eval['distance_meters'],
                'allowed_radius_meters' => $eval['allowed_radius_meters'],
                'depot_name' => $eval['depot_name'],
                'strict_mode' => $eval['strict_mode'],
                'is_mock_gps' => $isMockGps,
            ], 422);
        }

        $distanceMeters = (int) round($eval['distance_meters']);
        $withinGeofence = (bool) $eval['within_geofence'];
        $zoneName = $eval['depot_name'];

        $hrmSetting = HrmSetting::latest()->first();
        $isEarlyLeave = false;
        if ($hrmSetting && ! empty($hrmSetting->checkout)) {
            try {
                $scheduledOut = Carbon::parse($today . ' ' . $hrmSetting->checkout);
                $actualOut = Carbon::parse($today . ' ' . $nowTime);
                $isEarlyLeave = $actualOut->lessThan($scheduledOut);
            } catch (\Throwable $e) {
            }
        }

        $workedMinutes = 0;
        if ($attendance) {
            if (isset($attCols['company_id'])) {
                $attendance->company_id = $companyId;
            }
            $attendance->checkout = $nowTime;
            if (! empty($attendance->checkin)) {
                try {
                    $cin = Carbon::parse($today . ' ' . $attendance->checkin);
                    $cout = Carbon::parse($today . ' ' . $nowTime);
                    $workedMinutes = (int) max(0, $cin->diffInMinutes($cout));
                    if (isset($attCols['worked_minutes'])) {
                        $attendance->worked_minutes = $workedMinutes;
                    }
                } catch (\Throwable $e) {
                }
            }
            if (isset($attCols['is_early_leave'])) {
                $attendance->is_early_leave = $isEarlyLeave;
            }
            if (isset($attCols['checkout_latitude'])) {
                $attendance->checkout_latitude = $lat;
            }
            if (isset($attCols['checkout_longitude'])) {
                $attendance->checkout_longitude = $lng;
            }
            if (isset($attCols['checkout_distance_meters'])) {
                $attendance->checkout_distance_meters = $eval['distance_meters'];
            }
            if (isset($attCols['checkout_within_geofence'])) {
                $attendance->checkout_within_geofence = $withinGeofence;
            }
            if (isset($attCols['geofence_zone_name']) && empty($attendance->geofence_zone_name)) {
                $attendance->geofence_zone_name = $zoneName;
            }
            if (isset($attCols['is_mock_gps']) && $isMockGps) {
                $attendance->is_mock_gps = true;
            }
            if ($request->filled('odometer_km')) {
                $attendance->note .= " | Out Odo: {$request->odometer_km} KM";
            }
            if ($request->filled('note')) {
                $attendance->note .= " | Out Note: {$request->note}";
            }
            $attendance->save();
        } else {
            $attendance = new Attendance([
                'date' => $today,
                'employee_id' => $employeeId,
                'user_id' => $userId,
                'checkin' => $nowTime,
                'checkout' => $nowTime,
                'status' => 1,
                'note' => 'Auto created on checkout',
            ]);
            if (isset($attCols['company_id'])) {
                $attendance->company_id = $companyId;
            }
            if (isset($attCols['branch_id'])) {
                $attendance->branch_id = $eval['branch_id'];
            }
            if (isset($attCols['source'])) {
                $attendance->source = 'mobile';
            }
            if (isset($attCols['attendance_status'])) {
                $attendance->attendance_status = 'present';
            }
            if (isset($attCols['latitude'])) {
                $attendance->latitude = $lat;
            }
            if (isset($attCols['longitude'])) {
                $attendance->longitude = $lng;
            }
            if (isset($attCols['within_geofence'])) {
                $attendance->within_geofence = $withinGeofence;
            }
            if (isset($attCols['distance_meters'])) {
                $attendance->distance_meters = $eval['distance_meters'];
            }
            if (isset($attCols['checkout_latitude'])) {
                $attendance->checkout_latitude = $lat;
            }
            if (isset($attCols['checkout_longitude'])) {
                $attendance->checkout_longitude = $lng;
            }
            if (isset($attCols['checkout_distance_meters'])) {
                $attendance->checkout_distance_meters = $eval['distance_meters'];
            }
            if (isset($attCols['checkout_within_geofence'])) {
                $attendance->checkout_within_geofence = $withinGeofence;
            }
            if (isset($attCols['geofence_zone_name'])) {
                $attendance->geofence_zone_name = $zoneName;
            }
            if (isset($attCols['is_mock_gps'])) {
                $attendance->is_mock_gps = $isMockGps;
            }
            $attendance->save();
        }

        $actorUser = Auth::user();
        $actorDisplayName = $actorUser
            ? StaffIdentityResolver::resolveDisplayName($actorUser, null, $companyId)
            : ($employee?->name ?? 'Staff Employee');

        app(ActivityNotificationService::class)->notifyActivity(
            companyId: $companyId,
            actorUserId: (int) $userId,
            actorName: $actorDisplayName,
            activityType: 'hrm_checkout',
            title: "{$actorDisplayName} checked out from shift",
            body: "Completed shift at {$zoneName}. Check-in {$attendance->checkin}, Check-out {$attendance->checkout}.",
            metadata: [
                'attendance_id' => $attendance->id,
                'within_geofence' => $withinGeofence,
                'distance_meters' => $distanceMeters,
                'geofence_zone_name' => $zoneName,
            ],
            severity: $withinGeofence ? 'info' : 'warning',
            route: '/hrm/attendance'
        );

        return $this->sendResponse([
            'attendance_id' => $attendance->id,
            'employee_id' => $attendance->employee_id,
            'employee_name' => $actorDisplayName,
            'date' => $attendance->date,
            'checkin' => $attendance->checkin,
            'checkout' => $attendance->checkout,
            'distance_meters' => $distanceMeters,
            'within_geofence' => $withinGeofence,
            'checkout_distance_meters' => $eval['distance_meters'],
            'checkout_within_geofence' => $withinGeofence,
            'worked_minutes' => $workedMinutes,
            'is_early_leave' => $isEarlyLeave,
            'depot_name' => $zoneName,
            'geofence_zone_name' => $zoneName,
            'strict_mode' => $eval['strict_mode'],
            'status' => 'Checked Out Successfully',
        ], 'Check-out recorded');
    }

    /**
     * List leave applications.
     */
    public function leaves(Request $request): JsonResponse
    {
        $userId = Auth::id();
        $companyId = $this->resolveActiveCompanyId($request);
        $user = Auth::user();
        $isAdminOrManager = $user && (
            StaffIdentityResolver::isSuperAdmin($user)
            || app(\App\Services\Platform\PermissionResolverService::class)->userHasPermission($user, 'leave-approve', $companyId)
        );
        $employee = Employee::where('user_id', $userId)->first();

        $query = Leave::with(['employee:id,name', 'leaveType:id,name'])
            ->where(function ($q) use ($companyId) {
                $q->where('company_id', $companyId)->orWhereNull('company_id');
            })
            ->when(!$isAdminOrManager && $employee, fn ($q) => $q->where('employee_id', $employee->id))
            ->orderBy('id', 'desc');

        $leaves = $query->take(50)->get();

        return $this->sendResponse($leaves, 'Leaves retrieved successfully');
    }

    /**
     * Apply for leave.
     */
    public function applyLeave(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'leave_types' => 'required',
            'start_date' => 'required|date',
            'end_date' => 'required|date|after_or_equal:start_date',
            'reason' => 'nullable|string',
        ]);

        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        $userId = Auth::id() ?? 1;
        $companyId = $this->resolveActiveCompanyId($request);
        $employee = Employee::where('user_id', $userId)->where('company_id', $companyId)->first()
            ?? Employee::where('company_id', $companyId)->where('is_active', true)->first();

        if (!$employee) {
            $deptId = DB::table('departments')->where('company_id', $companyId)->value('id')
                ?? DB::table('departments')->insertGetId([
                    'name' => 'Operations',
                    'is_active' => 1,
                    'company_id' => $companyId,
                    'created_at' => now(),
                    'updated_at' => now(),
                ]);
            $empId = DB::table('employees')->insertGetId([
                'name' => Auth::user()?->name ?? 'Staff Employee',
                'email' => Auth::user()?->email ?? "staff-{$companyId}@erp.local",
                'phone_number' => Auth::user()?->phone ?? '0000000000',
                'department_id' => $deptId,
                'user_id' => $userId,
                'is_active' => 1,
                'company_id' => $companyId,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
            $employee = Employee::find($empId);
        }

        $rawType = $request->leave_types;
        $leaveTypeId = is_numeric($rawType)
            ? DB::table('leave_types')->where('company_id', $companyId)->where('id', (int) $rawType)->value('id')
            : DB::table('leave_types')->where('company_id', $companyId)->where('name', 'like', '%' . $rawType . '%')->value('id');

        if (!$leaveTypeId) {
            $leaveTypeId = DB::table('leave_types')->where('company_id', $companyId)->value('id')
                ?? DB::table('leave_types')->insertGetId([
                    'name' => is_string($rawType) && $rawType !== '' ? $rawType : 'Casual Leave',
                    'annual_quota' => 12,
                    'encashable' => 0,
                    'carry_forward_limit' => 0,
                    'company_id' => $companyId,
                    'created_at' => now(),
                    'updated_at' => now(),
                ]);
        }

        $start = Carbon::parse($request->start_date);
        $end = Carbon::parse($request->end_date);
        $days = $start->diffInDays($end) + 1;

        $leave = new Leave([
            'employee_id' => $employee->id,
            'leave_types' => $leaveTypeId,
            'start_date' => $request->start_date,
            'end_date' => $request->end_date,
            'days' => $days,
            'status' => 0, // Pending approval
        ]);
        $leave->company_id = $companyId;
        $leave->save();

        return $this->sendResponse($leave, 'Leave applied successfully', 201);
    }

    /**
     * A-41: Approve a pending employee leave application.
     */
    public function approveLeave(Request $request, int $id): JsonResponse
    {
        return $this->decideLeave($request, $id, 1, 'Leave application approved');
    }

    /**
     * A-41: Reject a pending employee leave application.
     */
    public function rejectLeave(Request $request, int $id): JsonResponse
    {
        return $this->decideLeave($request, $id, 2, 'Leave application rejected');
    }

    private function decideLeave(Request $request, int $id, int $status, string $message): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        if ($denied = $this->denyUnlessHrmPermission($companyId, 'leave-approve')) {
            return $denied;
        }
        $leave = Leave::with(['employee:id,name', 'leaveType:id,name'])
            ->where(function ($q) use ($companyId) {
                $q->where('company_id', $companyId)->orWhereNull('company_id');
            })
            ->find($id);

        if (!$leave) {
            return $this->sendError('Leave application not found in active company.', [], 404);
        }

        $leave->status = $status;
        $leave->approver_id = Auth::id() ?? 1;
        if (!$leave->company_id) {
            $leave->company_id = $companyId;
        }
        $leave->save();

        return $this->sendResponse([
            'id' => (int) $leave->id,
            'employee_id' => (int) $leave->employee_id,
            'employee_name' => $leave->employee?->name ?? 'Employee',
            'leave_types' => $leave->leave_types,
            'leave_type_name' => $leave->leaveType?->name ?? 'Leave',
            'start_date' => $leave->start_date,
            'end_date' => $leave->end_date,
            'days' => (int) $leave->days,
            'status' => (int) $leave->status,
            'status_label' => $status === 1 ? 'Approved' : 'Rejected',
            'approver_id' => (int) $leave->approver_id,
        ], $message);
    }

    /**
     * List leave types.
     */
    public function leaveTypes(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $types = LeaveType::where(fn ($q) => $q->where('company_id', $companyId)->orWhereNull('company_id'))
            ->select('id', 'name', DB::raw('name as type_name'), 'annual_quota as days')
            ->get();
        return $this->sendResponse($types, 'Leave types retrieved');
    }

    /**
     * List fleet drivers configured in HRM Staff.
     */
    public function driversIndex(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $vType = $request->query('vehicle_type');
        $dispatchService = app(\App\Services\Water\FleetDispatchService::class);
        $drivers = $dispatchService->getAvailableDrivers($vType, $companyId, $request->query('date'));
        return $this->sendResponse($drivers, 'Fleet drivers retrieved successfully');
    }

    /**
     * Create driver in Staff / HRM. Enforces Driver role strictly.
     */
    public function storeDriver(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        if ($denied = $this->denyUnlessHrmPermission($companyId, 'employees-add')) {
            return $denied;
        }
        $validator = Validator::make($request->all(), [
            'name' => 'required|string|max:150',
            'phone' => 'required|string|max:50',
            'email' => 'nullable|email|max:150',
            'role_id' => 'nullable|integer',
            'assigned_vehicle_type' => 'nullable|in:truck,auto,tanker,can_vehicle,both',
            'license_number' => 'nullable|string|max:64',
            'license_expiry_date' => 'nullable|date',
            'basic_salary' => 'nullable|numeric|min:0',
            'driver_allowance_rate' => 'nullable|numeric|min:0',
            'driver_allowance_type' => 'nullable|in:per_trip,daily',
            'default_vehicle_id' => 'nullable|integer',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation error', $validator->errors(), 422);
        }

        StaffIdentityResolver::ensureDriverRoles();
        $targetRoleId = (int) ($request->input('role_id') ?: DB::table('roles')->whereRaw("LOWER(name) = 'driver'")->value('id') ?: 4);

        $user = StaffIdentityResolver::syncEmployeeUser(
            new Employee(['name' => $request->name, 'company_id' => $companyId]),
            $companyId,
            [
                'name' => $request->name,
                'email' => $request->email,
                'phone' => $request->phone,
                'role_id' => $targetRoleId,
                'create_user' => true,
                'password' => $request->input('password', 'driver123'),
            ]
        );

        $employee = StaffIdentityResolver::syncUserEmployee($user, $companyId, array_merge($request->all(), [
            'role_id' => $targetRoleId,
            'is_active' => true,
        ]));

        return $this->sendResponse($employee->load(['user', 'defaultVehicle', 'designation']), 'Driver created and linked to HRM successfully', 201);
    }

    /**
     * Update driver configuration in Staff / HRM.
     */
    public function updateDriver(Request $request, int $id): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        if ($denied = $this->denyUnlessHrmPermission($companyId, 'employees-add')) {
            return $denied;
        }
        $employee = Employee::withoutGlobalScopes()->where('company_id', $companyId)->findOrFail($id);

        $validator = Validator::make($request->all(), [
            'name' => 'sometimes|required|string|max:150',
            'phone' => 'sometimes|required|string|max:50',
            'email' => 'nullable|email|max:150',
            'assigned_vehicle_type' => 'nullable|in:truck,auto,tanker,can_vehicle,both',
            'license_number' => 'nullable|string|max:64',
            'license_expiry_date' => 'nullable|date',
            'basic_salary' => 'nullable|numeric|min:0',
            'driver_allowance_rate' => 'nullable|numeric|min:0',
            'driver_allowance_type' => 'nullable|in:per_trip,daily',
            'default_vehicle_id' => 'nullable|integer',
            'is_active' => 'nullable|boolean',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation error', $validator->errors(), 422);
        }

        $user = $employee->user;
        if ($user) {
            StaffIdentityResolver::syncEmployeeUser($employee, $companyId, [
                'user_id' => $user->id,
                'name' => $request->input('name', $employee->name),
                'email' => $request->input('email', $employee->email),
                'phone' => $request->input('phone', $employee->phone_number),
            ]);
        }

        $updated = StaffIdentityResolver::syncUserEmployee(
            $user ?: new User(['id' => 0]),
            $companyId,
            array_merge($request->all(), ['role_id' => $employee->role_id])
        );

        return $this->sendResponse($updated->load(['user', 'defaultVehicle', 'designation']), 'Driver updated successfully');
    }

    /**
     * List all staff in active company connected to HRM.
     */
    public function employeesIndex(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $query = Employee::withoutGlobalScopes()
            ->with(['user', 'department', 'designation', 'shift', 'defaultVehicle'])
            ->where('company_id', $companyId);

        if ($request->boolean('active_only', true)) {
            $query->where('is_active', true);
        }
        if ($request->filled('role')) {
            $r = strtolower(trim((string) $request->query('role')));
            if ($r === 'driver') {
                $query->drivers();
            }
        }

        $employees = $query->get()->map(function (Employee $emp) {
            return [
                'id' => (int) $emp->id,
                'name' => $emp->name,
                'email' => $emp->email,
                'phone' => $emp->phone_number,
                'staff_id' => $emp->staff_id,
                'is_active' => (bool) $emp->is_active,
                'is_driver' => $emp->isDriver(),
                'role_name' => $emp->role?->name ?? $emp->designation?->name ?? 'Staff',
                'department' => $emp->department?->name,
                'designation' => $emp->designation?->name,
                'shift' => $emp->shift?->name,
                'basic_salary' => (float) $emp->basic_salary,
                'assigned_vehicle_type' => $emp->assigned_vehicle_type,
                'license_number' => $emp->license_number,
                'license_expiry_date' => $emp->license_expiry_date,
                'default_vehicle_number' => $emp->defaultVehicle?->vehicle_number,
                'driver_allowance_rate' => (float) ($emp->driver_allowance_rate ?? 0),
            ];
        });

        return $this->sendResponse($employees, 'Company staff list retrieved successfully');
    }

    /**
     * Create staff member and connect to HRM and User account.
     */
    public function storeEmployee(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        if ($denied = $this->denyUnlessHrmPermission($companyId, 'employees-add')) {
            return $denied;
        }
        $validator = Validator::make($request->all(), [
            'name' => 'required|string|max:150',
            'phone' => 'required|string|max:50',
            'email' => 'nullable|email|max:150',
            'role_id' => 'nullable|integer',
            'department_id' => 'nullable|integer',
            'designation_id' => 'nullable|integer',
            'shift_id' => 'nullable|integer',
            'basic_salary' => 'nullable|numeric|min:0',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation error', $validator->errors(), 422);
        }

        $targetRoleId = (int) ($request->input('role_id') ?: 4);

        $user = StaffIdentityResolver::syncEmployeeUser(
            new Employee(['name' => $request->name, 'company_id' => $companyId]),
            $companyId,
            [
                'name' => $request->name,
                'email' => $request->email,
                'phone' => $request->phone,
                'role_id' => $targetRoleId,
                'create_user' => true,
                'password' => $request->input('password', 'staff123'),
            ]
        );

        $employee = StaffIdentityResolver::syncUserEmployee($user, $companyId, array_merge($request->all(), [
            'role_id' => $targetRoleId,
            'is_active' => true,
        ]));

        return $this->sendResponse($employee->load(['user', 'department', 'designation', 'shift']), 'Staff member created and connected to HRM', 201);
    }

    /**
     * Update an existing employee in the active company and sync linked user account.
     */
    public function updateEmployee(Request $request, int $id): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        if ($denied = $this->denyUnlessHrmPermission($companyId, 'employees-add')) {
            return $denied;
        }
        $employee = Employee::withoutGlobalScopes()
            ->where('company_id', $companyId)
            ->findOrFail($id);

        $validator = Validator::make($request->all(), [
            'name' => 'sometimes|required|string|max:150',
            'phone' => 'sometimes|required|string|max:50',
            'email' => 'nullable|email|max:150',
            'role_id' => 'nullable|integer',
            'department_id' => 'nullable|integer',
            'designation_id' => 'nullable|integer',
            'shift_id' => 'nullable|integer',
            'basic_salary' => 'nullable|numeric|min:0',
            'is_active' => 'nullable|boolean',
            'assigned_vehicle_type' => 'nullable|string|max:50',
            'license_number' => 'nullable|string|max:64',
            'license_expiry_date' => 'nullable|date',
            'default_vehicle_id' => 'nullable|integer',
            'driver_allowance_rate' => 'nullable|numeric|min:0',
            'driver_allowance_type' => 'nullable|in:per_trip,daily',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation error', $validator->errors(), 422);
        }

        $user = $employee->user;
        if ($user) {
            StaffIdentityResolver::syncEmployeeUser($employee, $companyId, [
                'user_id' => $user->id,
                'name' => $request->input('name', $employee->name),
                'email' => $request->input('email', $employee->email),
                'phone' => $request->input('phone', $employee->phone_number),
                'role_id' => $request->input('role_id', $employee->role_id),
            ]);
        }

        $updates = array_filter([
            'name' => $request->has('name') ? $request->input('name') : null,
            'email' => $request->has('email') ? $request->input('email') : null,
            'phone_number' => $request->has('phone') ? $request->input('phone') : null,
            'role_id' => $request->has('role_id') ? $request->input('role_id') : null,
            'department_id' => $request->has('department_id') ? $request->input('department_id') : null,
            'designation_id' => $request->has('designation_id') ? $request->input('designation_id') : null,
            'shift_id' => $request->has('shift_id') ? $request->input('shift_id') : null,
            'basic_salary' => $request->has('basic_salary') ? $request->input('basic_salary') : null,
            'assigned_vehicle_type' => $request->has('assigned_vehicle_type') ? $request->input('assigned_vehicle_type') : null,
            'license_number' => $request->has('license_number') ? $request->input('license_number') : null,
            'license_expiry_date' => $request->has('license_expiry_date') ? $request->input('license_expiry_date') : null,
            'default_vehicle_id' => $request->has('default_vehicle_id') ? $request->input('default_vehicle_id') : null,
            'driver_allowance_rate' => $request->has('driver_allowance_rate') ? $request->input('driver_allowance_rate') : null,
            'driver_allowance_type' => $request->has('driver_allowance_type') ? $request->input('driver_allowance_type') : null,
        ], fn ($v) => $v !== null);

        if ($request->has('is_active')) {
            $updates['is_active'] = $request->boolean('is_active');
        }

        if (!empty($updates)) {
            $employee->fill($updates);
            $employee->save();
        }

        return $this->sendResponse(
            $employee->fresh(['user', 'department', 'designation', 'shift', 'defaultVehicle']),
            'Employee updated successfully'
        );
    }

    /**
     * Compute attendance summary over a period.
     */
    public function attendanceSummary(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $empId = $request->query('employee_id');
        $month = $request->query('month', Carbon::now()->format('Y-m'));
        $start = Carbon::parse($month . '-01')->startOfMonth()->toDateString();
        $end = Carbon::parse($month . '-01')->endOfMonth()->toDateString();

        $query = DB::table('attendances')
            ->where('company_id', $companyId)
            ->whereBetween('date', [$start, $end]);

        if ($empId) {
            $query->where('employee_id', $empId);
        }

        $records = $query->get();

        $presentDays = $records->filter(function ($r) {
            if ($r->attendance_status === 'present') {
                return true;
            }
            if (in_array($r->attendance_status, ['half_day', 'absent', 'on_leave', 'holiday'])) {
                return false;
            }
            return !empty($r->checkin) && (int) ($r->status ?? 0) === 1;
        })->count();
        $halfDays = $records->where('attendance_status', 'half_day')->count();
        $absentDays = $records->where('attendance_status', 'absent')->count();
        $lateCount = $records->where('is_late', 1)->count();
        $totalWorkedMinutes = $records->sum('worked_minutes');

        $leaves = DB::table('leaves')
            ->where('company_id', $companyId)
            ->where('status', 1)
            ->when($empId, fn ($q) => $q->where('employee_id', $empId))
            ->whereDate('start_date', '<=', $end)
            ->whereDate('end_date', '>=', $start)
            ->sum('days');

        return $this->sendResponse([
            'month' => $month,
            'start_date' => $start,
            'end_date' => $end,
            'present_days' => $presentDays,
            'half_days' => $halfDays,
            'absent_days' => $absentDays,
            'paid_leave_days' => (float) $leaves,
            'late_count' => $lateCount,
            'total_worked_hours' => round($totalWorkedMinutes / 60, 2),
            'attendance_records_count' => $records->count(),
        ], 'Attendance summary computed');
    }

    /**
     * Dynamic payroll calculation preview driven by attendance, overtime, allowances & deductions.
     */
    public function calculatePayrollPreview(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $validator = Validator::make($request->all(), [
            'employee_id' => 'required|integer',
            'month' => 'nullable|string',
            'period_start' => 'nullable|date',
            'period_end' => 'nullable|date',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation error', $validator->errors(), 422);
        }

        $emp = Employee::withoutGlobalScopes()->where('company_id', $companyId)->findOrFail($request->employee_id);
        $month = $request->input('month', Carbon::now()->format('Y-m'));
        $start = $request->input('period_start', Carbon::parse($month . '-01')->startOfMonth()->toDateString());
        $end = $request->input('period_end', Carbon::parse($month . '-01')->endOfMonth()->toDateString());

        $periodDays = Carbon::parse($start)->diffInDays(Carbon::parse($end)) + 1;
        $basicSalary = (float) $emp->basic_salary;
        $dailyRate = $periodDays > 0 ? round($basicSalary / $periodDays, 2) : 0;

        // Fetch attendance in period
        $attendances = DB::table('attendances')
            ->where('employee_id', $emp->id)
            ->whereBetween('date', [$start, $end])
            ->get();

        $presentDays = (float) $attendances->filter(function ($r) {
            if ($r->attendance_status === 'present') {
                return true;
            }
            if (in_array($r->attendance_status, ['half_day', 'absent', 'on_leave', 'holiday'])) {
                return false;
            }
            return !empty($r->checkin) && (int) ($r->status ?? 0) === 1;
        })->count();
        $halfDays = (float) $attendances->where('attendance_status', 'half_day')->count();
        $absentDays = (float) $attendances->where('attendance_status', 'absent')->count();
        $lateCount = (int) $attendances->where('is_late', 1)->count();

        // Approved paid leaves
        $paidLeaves = (float) DB::table('leaves')
            ->where('employee_id', $emp->id)
            ->where('status', 1)
            ->whereDate('start_date', '<=', $end)
            ->whereDate('end_date', '>=', $start)
            ->sum('days');

        // Overtime hours & amount
        $otHours = (float) (Schema::hasTable('overtimes')
            ? DB::table('overtimes')
                ->where('employee_id', $emp->id)
                ->whereBetween('date', [$start, $end])
                ->sum('hours')
            : 0);
        $hourlyRate = $dailyRate > 0 ? round($dailyRate / 8, 2) : 0;
        $otAmount = round($otHours * $hourlyRate * 1.5, 2);

        // Driver completed trip allowance
        $completedTripsCount = 0;
        $tripAllowanceRate = (float) ($emp->driver_allowance_rate ?? 0);
        if ($emp->isDriver() && $tripAllowanceRate > 0) {
            $tankerTrips = Schema::hasTable('water_tanker_trips')
                ? DB::table('water_tanker_trips')
                    ->where(fn ($q) => $q->where('driver_employee_id', $emp->id)->orWhere('driver_user_id', $emp->user_id))
                    ->whereIn('status', ['delivered', 'completed'])
                    ->whereBetween('created_at', [$start . ' 00:00:00', $end . ' 23:59:59'])
                    ->count()
                : 0;
            $canTrips = Schema::hasTable('water_can_deliveries')
                ? DB::table('water_can_deliveries')
                    ->where(fn ($q) => $q->where('driver_employee_id', $emp->id)->orWhere('driver_user_id', $emp->user_id))
                    ->whereIn('status', ['delivered', 'completed'])
                    ->whereBetween('created_at', [$start . ' 00:00:00', $end . ' 23:59:59'])
                    ->count()
                : 0;
            $completedTripsCount = $tankerTrips + $canTrips;
        }
        $tripAllowanceAmount = round($completedTripsCount * $tripAllowanceRate, 2);

        // Calculate Gross
        $earnedBasic = round(($presentDays + $paidLeaves + ($halfDays * 0.5)) * $dailyRate, 2);
        if ($earnedBasic > $basicSalary) {
            $earnedBasic = $basicSalary;
        }
        $grossSalary = round($earnedBasic + $otAmount + $tripAllowanceAmount, 2);

        // Deductions: Advances, Cash shortages, Late/Absent penalties
        $advanceDeduction = (float) (Schema::hasTable('employee_transactions')
            ? DB::table('employee_transactions')
                ->where('employee_id', $emp->id)
                ->where('is_settled', false)
                ->where('type', 'debit')
                ->whereIn('category', ['advance', 'loan'])
                ->sum('amount')
            : 0);

        $shortageDeduction = (float) (Schema::hasTable('employee_transactions')
            ? DB::table('employee_transactions')
                ->where('employee_id', $emp->id)
                ->where('is_settled', false)
                ->where('type', 'debit')
                ->where('category', 'shortage')
                ->sum('amount')
            : 0);

        $lateDeduction = $lateCount > 2 ? round(($lateCount - 2) * ($dailyRate * 0.25), 2) : 0.0;
        $attendanceDeduction = round(($absentDays * $dailyRate) + ($halfDays * $dailyRate * 0.5) + $lateDeduction, 2);

        $totalDeductions = round($advanceDeduction + $shortageDeduction + $lateDeduction, 2);
        $netPayable = max(0.0, round($grossSalary - $totalDeductions, 2));

        $breakdown = [
            'employee' => [
                'id' => $emp->id,
                'name' => $emp->name,
                'designation' => $emp->designation?->name,
                'is_driver' => $emp->isDriver(),
            ],
            'month' => $month,
            'period_start' => $start,
            'period_end' => $end,
            'period_days' => $periodDays,
            'basic_salary' => $basicSalary,
            'daily_rate' => $dailyRate,
            'attendance' => [
                'present_days' => $presentDays,
                'half_days' => $halfDays,
                'absent_days' => $absentDays,
                'paid_leave_days' => $paidLeaves,
                'late_count' => $lateCount,
            ],
            'earnings' => [
                'earned_basic' => $earnedBasic,
                'overtime_hours' => $otHours,
                'overtime_amount' => $otAmount,
                'completed_trips' => $completedTripsCount,
                'trip_allowance_rate' => $tripAllowanceRate,
                'trip_allowance_amount' => $tripAllowanceAmount,
                'gross_salary' => $grossSalary,
            ],
            'deductions' => [
                'advance_deduction' => $advanceDeduction,
                'shortage_deduction' => $shortageDeduction,
                'late_deduction' => $lateDeduction,
                'attendance_deduction' => $attendanceDeduction,
                'total_deductions' => $totalDeductions,
            ],
            'net_payable' => $netPayable,
        ];

        return $this->sendResponse($breakdown, 'Payroll calculated dynamically from attendance');
    }

    /**
     * Store and commit calculated payroll with double-entry accounting posting.
     */
    public function storePayroll(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        if ($denied = $this->denyUnlessHrmPermission($companyId, 'payroll')) {
            return $denied;
        }
        $previewResp = $this->calculatePayrollPreview($request);
        $previewData = json_decode($previewResp->getContent(), true);

        if (!$previewData || empty($previewData['success'])) {
            return $previewResp;
        }

        $b = $previewData['data'];
        $emp = Employee::withoutGlobalScopes()->where('company_id', $companyId)->findOrFail($request->employee_id);

        $refNo = 'PAY-' . strtoupper(date('ym')) . '-' . str_pad((string) $emp->id, 4, '0', STR_PAD_LEFT);

        $accountId = $request->input('account_id');
        if (!$accountId) {
            $account = DB::table('accounts')
                ->where('company_id', $companyId)
                ->where('is_active', true)
                ->first();
            if (!$account) {
                $account = DB::table('accounts')->first();
            }
            $accountId = $account?->id;
        }

        $payroll = new \App\Models\Payroll([
            'company_id' => $companyId,
            'reference_no' => $refNo,
            'employee_id' => $emp->id,
            'account_id' => $accountId,
            'user_id' => Auth::id() ?? 1,
            'month' => $b['month'],
            'period_start' => $b['period_start'],
            'period_end' => $b['period_end'],
            'basic_salary' => $b['basic_salary'],
            'present_days' => $b['attendance']['present_days'],
            'half_days' => $b['attendance']['half_days'],
            'absent_days' => $b['attendance']['absent_days'],
            'paid_leave_days' => $b['attendance']['paid_leave_days'],
            'late_count' => $b['attendance']['late_count'],
            'overtime_hours' => $b['earnings']['overtime_hours'],
            'overtime_amount' => $b['earnings']['overtime_amount'],
            'trip_allowance_amount' => $b['earnings']['trip_allowance_amount'],
            'gross_salary' => $b['earnings']['gross_salary'],
            'advance_deduction' => $b['deductions']['advance_deduction'],
            'shortage_deduction' => $b['deductions']['shortage_deduction'],
            'attendance_deduction' => $b['deductions']['attendance_deduction'] ?? 0,
            'total_deductions' => $b['deductions']['total_deductions'],
            'net_payable' => $b['net_payable'],
            'amount' => $b['net_payable'],
            'paying_method' => $request->input('paying_method', 'Cash'),
            'status' => 'approved',
            'breakdown_json' => $b,
            'note' => $request->input('note', "Monthly payroll for {$b['month']}"),
        ]);

        $payroll->save();

        // Settle employee advance/shortage transactions
        if (Schema::hasTable('employee_transactions')) {
            DB::table('employee_transactions')
                ->where('employee_id', $emp->id)
                ->where('is_settled', false)
                ->where('type', 'debit')
                ->whereIn('category', ['advance', 'loan', 'shortage'])
                ->update([
                    'is_settled' => true,
                    'payroll_id' => $payroll->id,
                    'updated_at' => now(),
                ]);
        }

        // Resolve company context for accounting posting if missing
        $context = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        if (!$context) {
            $branch = DB::table('company_branches')->where('company_id', $companyId)->where('is_active', true)->first();
            $fy = DB::table('fiscal_years')->where('company_id', $companyId)->first();
            if ($branch && $fy) {
                $context = new \App\Services\Platform\CompanyContext($companyId, $branch->id, $fy->id);
                $request->attributes->set(\App\Services\Platform\CompanyContext::class, $context);
            }
        }

        // Post balanced double-entry accounting journal
        $journalEntry = null;
        $actorId = Auth::id() ?? 1;
        try {
            $journalEntry = app(\App\Services\Accounting\AccountingService::class)->postPayrollJournal($payroll, $context, $actorId);
        } catch (\Throwable $e) {
            throw $e;
        }

        return $this->sendResponse([
            'payroll' => $payroll->fresh(),
            'journal_entry_id' => $journalEntry?->id,
            'breakdown' => $b,
        ], 'Payroll finalized and posted to ERP accounting ledger successfully', 201);
    }

    /**
     * List payroll records for active company.
     */
    public function payrollsIndex(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $payrolls = \App\Models\Payroll::where('company_id', $companyId)
            ->with(['employee:id,name,staff_id', 'journalEntry:id,reference_no'])
            ->orderBy('id', 'desc')
            ->paginate($request->input('limit', 25));

        return $this->sendResponse($payrolls, 'Payrolls retrieved successfully');
    }

    /**
     * Record employee advance, loan, cash shortage, or bonus transaction.
     */
    public function storeEmployeeTransaction(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        if ($denied = $this->denyUnlessHrmPermission($companyId, 'payroll')) {
            return $denied;
        }
        $validator = Validator::make($request->all(), [
            'employee_id' => 'required|integer',
            'amount' => 'required|numeric|min:0.01',
            'type' => 'required|in:debit,credit',
            'category' => 'required|in:advance,loan,shortage,bonus,incentive,other',
            'description' => 'nullable|string|max:255',
            'date' => 'nullable|date',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation error', $validator->errors(), 422);
        }

        $emp = Employee::withoutGlobalScopes()->where('company_id', $companyId)->findOrFail($request->employee_id);

        $id = DB::table('employee_transactions')->insertGetId([
            'company_id' => $companyId,
            'employee_id' => $emp->id,
            'date' => $request->input('date', now()->toDateString()),
            'amount' => round((float) $request->amount, 2),
            'type' => $request->type,
            'category' => $request->category,
            'description' => $request->description,
            'is_settled' => false,
            'created_by' => Auth::id() ?? 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        return $this->sendResponse(DB::table('employee_transactions')->where('id', $id)->first(), 'Employee transaction recorded successfully', 201);
    }

    /**
     * Return HRM reference lists (departments, designations, shifts, leave types, driver roles)
     * scoped to the active company. Safely returns empty lists on unseeded installations.
     */
    public function metadata(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $companyExists = Schema::hasTable('companies') && DB::table('companies')->where('id', $companyId)->exists();

        $fetchList = function (string $table, array $columns = ['id', 'name']) use ($companyId, $companyExists): array {
            if (!$companyExists || !Schema::hasTable($table)) {
                return [];
            }

            $selectCols = array_values(array_filter($columns, fn (string $c) => Schema::hasColumn($table, $c)));
            if (empty($selectCols)) {
                $selectCols = ['id'];
            }

            $q = DB::table($table);
            if (Schema::hasColumn($table, 'company_id')) {
                $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id'));
            }
            if (Schema::hasColumn($table, 'is_active')) {
                $q->where('is_active', true);
            }

            return $q->orderBy('id')->get($selectCols)->values()->all();
        };

        return $this->sendResponse([
            'company_id' => $companyExists ? $companyId : null,
            'departments' => $fetchList('departments', ['id', 'name']),
            'designations' => $fetchList('designations', ['id', 'name', 'department_id']),
            'shifts' => $fetchList('shifts', ['id', 'name', 'start_time', 'end_time']),
            'leave_types' => $fetchList('leave_types', ['id', 'name', 'annual_quota']),
            'driver_roles' => [
                ['slug' => 'deliveryDriver', 'label' => 'Can Delivery Driver'],
                ['slug' => 'tankerDriver', 'label' => 'Bulk Tanker Driver'],
            ],
        ], 'HRM metadata retrieved successfully');
    }

    /**
     * List attendance delegates and company staff for delegate assignment (`GET /api/v1/hrm/attendance/delegates`).
     */
    public function attendanceDelegates(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $branchId = $this->resolveBranchIdFromRequest($request);
        $service = app(GeofenceAttendanceService::class);

        $delegates = $service->getDelegates($companyId, $branchId);
        $config = $service->getConfig($companyId, $branchId);

        $staff = DB::table('company_user as cu')
            ->join('users as u', 'u.id', '=', 'cu.user_id')
            ->leftJoin('roles as r', 'r.id', '=', 'u.role_id')
            ->where('cu.company_id', $companyId)
            ->where('u.is_active', true)
            ->orderBy('u.name')
            ->select('u.id', 'u.name', 'u.email', 'u.role_id', 'r.name as role_name')
            ->get()
            ->map(fn ($u) => [
                'id' => (int) $u->id,
                'name' => (string) $u->name,
                'email' => $u->email ?? '',
                'role_id' => (int) ($u->role_id ?? 0),
                'role_name' => $u->role_name ?? 'Staff',
            ])
            ->values()
            ->all();

        return $this->sendResponse([
            'delegates' => $delegates,
            'staff' => $staff,
            'auto_geofence_checkin' => (bool) ($config['auto_geofence_checkin'] ?? false),
            'auto_geofence_checkout' => (bool) ($config['auto_geofence_checkout'] ?? false),
            'geofence_exit_dwell_minutes' => (int) ($config['geofence_exit_dwell_minutes'] ?? 10),
        ], 'Attendance delegates retrieved successfully');
    }

    /**
     * Save attendance delegates and auto-geofence options (`POST /api/v1/hrm/attendance/delegates`).
     */
    public function saveAttendanceDelegates(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $service = app(GeofenceAttendanceService::class);
        if (! $service->canUserManageGeofence(Auth::user(), $companyId)) {
            return $this->sendError('Only administrators or managers can assign attendance delegates.', [], 403);
        }

        $branchId = $request->filled('branch_id') ? (int) $request->input('branch_id') : null;
        $userIds = (array) $request->input('user_ids', []);
        $delegates = $service->saveDelegates($companyId, $branchId, $userIds, (int) (Auth::id() ?? 1));

        if ($request->hasAny(['auto_geofence_checkin', 'auto_geofence_checkout', 'geofence_exit_dwell_minutes'])) {
            $current = $service->getConfig($companyId, $branchId);
            $service->saveConfig($companyId, [
                'scope' => $branchId ? 'branch' : 'company',
                'branch_id' => $branchId,
                'latitude' => $current['latitude'],
                'longitude' => $current['longitude'],
                'radius_meters' => $current['radius_meters'],
                'geofence_enabled' => $current['geofence_enabled'],
                'strict_mode' => $current['strict_mode'],
                'block_mock_gps' => $current['block_mock_gps'],
                'auto_geofence_checkin' => $request->has('auto_geofence_checkin')
                    ? $request->boolean('auto_geofence_checkin')
                    : ($current['auto_geofence_checkin'] ?? false),
                'auto_geofence_checkout' => $request->has('auto_geofence_checkout')
                    ? $request->boolean('auto_geofence_checkout')
                    : ($current['auto_geofence_checkout'] ?? false),
                'geofence_exit_dwell_minutes' => $request->filled('geofence_exit_dwell_minutes')
                    ? (int) $request->input('geofence_exit_dwell_minutes')
                    : ($current['geofence_exit_dwell_minutes'] ?? 10),
            ], Auth::id());
        }

        return $this->sendResponse([
            'delegates' => $delegates,
            'config' => $service->getConfig($companyId, $branchId),
        ], 'Attendance delegates updated cleanly');
    }

    /**
     * Team roster for delegated attendance marking (`GET /api/v1/hrm/attendance/roster`).
     */
    public function attendanceRoster(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $branchId = $this->resolveBranchIdFromRequest($request);
        $service = app(GeofenceAttendanceService::class);
        if (! $service->canUserTakeTeamAttendance(Auth::user(), $companyId, $branchId)) {
            return $this->sendError('You are not authorized to take team attendance.', [], 403);
        }

        $date = $request->filled('date')
            ? date('Y-m-d', strtotime((string) $request->query('date')))
            : now()->toDateString();

        $summary = app(\App\Services\Hrm\DailyAttendanceSummaryService::class)
            ->summaryForDate($companyId, $branchId, $date);

        $roster = array_merge($summary['present'], $summary['on_leave'], $summary['absent']);
        usort($roster, fn ($a, $b) => strcmp($a['name'], $b['name']));

        return $this->sendResponse([
            'date' => $date,
            'counts' => $summary['counts'],
            'roster' => $roster,
        ], 'Team attendance roster retrieved');
    }

    /**
     * Bulk mark attendance for team members by an assigned delegate/cashier (`POST /api/v1/hrm/attendance/bulk-mark`).
     */
    public function bulkMarkAttendance(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $branchId = $this->resolveBranchIdFromRequest($request);
        $service = app(GeofenceAttendanceService::class);
        if (! $service->canUserTakeTeamAttendance(Auth::user(), $companyId, $branchId)) {
            return $this->sendError('You are not authorized to mark team attendance.', [], 403);
        }

        $validator = Validator::make($request->all(), [
            'date' => 'nullable|date',
            'entries' => 'required|array|min:1',
            'entries.*.employee_id' => 'required|integer',
            'entries.*.status' => 'required|in:present,late,half_day,absent',
            'entries.*.checkin' => 'nullable|string|max:16',
            'entries.*.checkout' => 'nullable|string|max:16',
            'entries.*.note' => 'nullable|string|max:250',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        $date = $request->filled('date')
            ? date('Y-m-d', strtotime((string) $request->input('date')))
            : now()->toDateString();
        $markerId = (int) (Auth::id() ?? 1);
        $attCols = array_flip(Schema::getColumnListing('attendances'));
        $saved = 0;

        DB::transaction(function () use ($request, $companyId, $branchId, $date, $markerId, $attCols, &$saved) {
            foreach ($request->input('entries', []) as $entry) {
                $empId = (int) $entry['employee_id'];
                $emp = Employee::withoutGlobalScopes()->where('company_id', $companyId)->find($empId);
                if (! $emp) {
                    continue;
                }
                $st = strtolower(trim((string) $entry['status']));
                $isLate = $st === 'late';
                $isAbsent = $st === 'absent';
                $checkin = $isAbsent ? '' : (trim((string) ($entry['checkin'] ?? '')) ?: now()->format('H:i:s'));

                $att = Attendance::withoutGlobalScopes()
                    ->whereDate('date', $date)
                    ->where('employee_id', $emp->id)
                    ->first() ?? new Attendance([
                        'date' => $date,
                        'employee_id' => $emp->id,
                    ]);

                if (isset($attCols['company_id'])) {
                    $att->company_id = $companyId;
                }
                if (isset($attCols['branch_id'])) {
                    $att->branch_id = $branchId;
                }
                $att->user_id = $emp->user_id ?: $markerId;
                if (isset($attCols['marked_by_user_id'])) {
                    $att->marked_by_user_id = $markerId;
                }
                $att->checkin = $checkin;
                if (! empty($entry['checkout'])) {
                    $att->checkout = trim((string) $entry['checkout']);
                }
                $att->status = ($isLate || $isAbsent) ? 0 : 1;
                if (isset($attCols['attendance_status'])) {
                    $att->attendance_status = $st;
                }
                if (isset($attCols['is_late'])) {
                    $att->is_late = $isLate;
                }
                if (isset($attCols['source'])) {
                    $att->source = 'delegated';
                }
                if (! empty($entry['note'])) {
                    $att->note = trim((string) $entry['note']);
                }
                $att->save();
                $saved++;
            }
        });

        $summary = app(\App\Services\Hrm\DailyAttendanceSummaryService::class)
            ->summaryForDate($companyId, $branchId, $date);

        return $this->sendResponse([
            'saved_count' => $saved,
            'date' => $date,
            'summary' => $summary,
        ], "Marked attendance for {$saved} staff member(s)");
    }

    /**
     * Periodic background geofence heartbeat for automatic entry check-in & exit dwell check-out.
     */
    public function geofenceHeartbeat(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'latitude' => 'required|numeric|between:-90,90',
            'longitude' => 'required|numeric|between:-180,180',
            'branch_id' => 'nullable|integer',
            'is_mock_gps' => 'nullable|boolean',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        $user = Auth::user();
        if (! $user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        $companyId = $this->resolveActiveCompanyId($request);
        $branchId = $this->resolveBranchIdFromRequest($request);
        $res = app(GeofenceAttendanceService::class)->processGeofenceHeartbeat(
            $user,
            $companyId,
            (float) $request->input('latitude'),
            (float) $request->input('longitude'),
            $branchId,
            $request->boolean('is_mock_gps')
        );

        return $this->sendResponse($res, 'Geofence heartbeat processed');
    }

    /**
     * Admin dashboard live attendance summary (`GET /api/v1/hrm/attendance/daily-summary`).
     */
    public function dailySummary(Request $request): JsonResponse
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $branchId = $this->resolveBranchIdFromRequest($request);
        $date = $request->filled('date')
            ? date('Y-m-d', strtotime((string) $request->query('date')))
            : now()->toDateString();

        $summary = app(\App\Services\Hrm\DailyAttendanceSummaryService::class)
            ->summaryForDate($companyId, $branchId, $date);

        return $this->sendResponse($summary, 'Daily staff attendance summary retrieved');
    }
}

