<?php

namespace App\Support;

use App\Models\Department;
use App\Models\Designation;
use App\Models\Employee;
use App\Models\Shift;
use App\Models\User;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\ValidationException;

class StaffIdentityResolver
{
    public const DRIVER_ROLES = [
        'Driver',
        'Can Driver',
        'Tanker Driver',
    ];

    public const DRIVER_VEHICLE_TYPES = [
        'truck',
        'auto',
        'tanker',
        'can_vehicle',
        'both',
    ];

    private const DRIVER_ROLE_ALIASES = [
        'driver',
        'can driver',
        'can_driver',
        'candriver',
        'tanker driver',
        'tanker_driver',
        'tankerdriver',
        'delivery driver',
        'delivery_driver',
        'deliverydriver',
        'truck driver',
        'truck_driver',
        'truckdriver',
        'auto driver',
        'auto_driver',
        'autodriver',
    ];

    private const CANONICAL_NAMES = [
        'tanker_driver' => 'K. Murugan',
        'tanker' => 'K. Murugan',
        'tankerdriver' => 'K. Murugan',
        'driver' => 'S. Karthik',
        'delivery_driver' => 'S. Karthik',
        'deliverydriver' => 'S. Karthik',
        'can_driver' => 'S. Karthik',
        'candriver' => 'S. Karthik',
        'cashier' => 'A. Priya',
        'agent' => 'R. Senthil',
        'field_agent' => 'R. Senthil',
        'fieldagent' => 'R. Senthil',
        'admin' => 'DK Super Admin',
        'super_admin' => 'DK Super Admin',
        'superadmin' => 'DK Super Admin',
    ];

    private const ROLE_LABELS = [
        'superAdmin' => 'Super Admin',
        'tankerDriver' => 'Bulk Tanker Driver',
        'deliveryDriver' => 'Delivery & Can Driver',
        'cashier' => 'Cafe POS Cashier',
        'fieldAgent' => 'Field Collection Incharge',
        'staff' => 'Operations Staff',
    ];

    public static function resolveUserRoles(object $user): array
    {
        if (method_exists($user, 'roles')) {
            $roles = $user->roles->pluck('name')->values()->all();
        } else {
            $roles = [];
        }

        if (empty($roles) && !empty($user->role_id)) {
            $roleName = DB::table('roles')->where('id', $user->role_id)->value('name');
            if ($roleName) {
                $roles[] = $roleName;
            }
        }

        return $roles;
    }

    public static function isSuperAdmin(?object $user, array $roles = []): bool
    {
        if (!$user) {
            return false;
        }
        $roles = empty($roles) ? self::resolveUserRoles($user) : $roles;
        if ((int) ($user->role_id ?? 0) === 1) {
            return true;
        }
        $nameLower = strtolower(trim((string) ($user->name ?? '')));
        if (in_array($nameLower, ['admin', 'superadmin', 'super_admin', 'owner'], true)) {
            return true;
        }
        foreach ($roles as $r) {
            if (in_array(strtolower(trim((string) $r)), ['admin', 'superadmin', 'super_admin', 'owner'], true)) {
                return true;
            }
        }
        return false;
    }

    public static function resolveRoleSlug(object $user, array $roles = [], ?string $requestedRoleSlug = null): string
    {
        $roles = empty($roles) ? self::resolveUserRoles($user) : $roles;
        $isSuperAdmin = self::isSuperAdmin($user, $roles);

        if ($isSuperAdmin && $requestedRoleSlug !== null && trim($requestedRoleSlug) !== '') {
            return self::normalizeRoleSlug($requestedRoleSlug);
        }

        $primaryRole = strtolower(trim((string) ($roles[0] ?? 'Staff')));
        $userNameLower = strtolower(trim((string) ($user->name ?? '')));

        $slug = match ($userNameLower) {
            'admin', 'superadmin', 'super_admin' => 'superAdmin',
            'driver', 'delivery_driver', 'can_driver' => 'deliveryDriver',
            'tanker_driver', 'tanker' => 'tankerDriver',
            'cashier' => 'cashier',
            'agent', 'field_agent' => 'fieldAgent',
            default => match ($primaryRole) {
                'admin', 'superadmin', 'super_admin', 'owner' => 'superAdmin',
                'delivery driver', 'deliverydriver', 'delivery_driver', 'driver', 'can driver', 'candriver', 'can_driver', 'truck driver', 'truckdriver', 'truck_driver', 'auto driver', 'autodriver', 'auto_driver' => 'deliveryDriver',
                'tanker driver', 'tankerdriver', 'tanker_driver' => 'tankerDriver',
                'field agent', 'fieldagent', 'field_agent', 'agent', 'incharge' => 'fieldAgent',
                'cashier' => 'cashier',
                default => $isSuperAdmin ? 'superAdmin' : 'staff',
            },
        };

        return self::normalizeRoleSlug($slug);
    }

    public static function normalizeRoleSlug(string $slug): string
    {
        return match (strtolower(trim($slug))) {
            'deliverydriver', 'delivery_driver', 'driver', 'candriver', 'can_driver', 'truckdriver', 'truck_driver', 'autodriver', 'auto_driver' => 'deliveryDriver',
            'tankerdriver', 'tanker_driver', 'tanker' => 'tankerDriver',
            'fieldagent', 'field_agent', 'agent' => 'fieldAgent',
            'superadmin', 'super_admin', 'admin' => 'superAdmin',
            'cashier' => 'cashier',
            default => $slug,
        };
    }

    public static function resolveRoleLabel(string $roleSlug): string
    {
        $norm = self::normalizeRoleSlug($roleSlug);
        return self::ROLE_LABELS[$norm] ?? ucwords(str_replace('_', ' ', $norm));
    }

    public static function looksLikeRoleSlug(?string $value): bool
    {
        $v = strtolower(trim((string) $value));
        if ($v === '') {
            return true;
        }
        return array_key_exists($v, self::CANONICAL_NAMES)
            || (bool) preg_match('/^[a-z0-9]+(_[a-z0-9]+)+$/', $v);
    }

    public static function resolveDisplayName(object $user, ?string $roleSlug = null, ?int $companyId = null): string
    {
        $raw = trim((string) ($user->name ?? ''));
        $rawLower = strtolower($raw);

        // Prefer a genuine human name from linked employee record when available
        $empQuery = DB::table('employees')->where('user_id', $user->id);
        if ($companyId !== null) {
            $empQuery->orderByRaw('CASE WHEN company_id = ? THEN 0 ELSE 1 END', [$companyId]);
        }
        $employeeName = trim((string) ($empQuery->value('name') ?? ''));
        if ($employeeName !== '' && !self::looksLikeRoleSlug($employeeName)) {
            return $employeeName;
        }

        if ($raw !== '' && !self::looksLikeRoleSlug($raw)) {
            return $raw;
        }

        if (isset(self::CANONICAL_NAMES[$rawLower])) {
            return self::CANONICAL_NAMES[$rawLower];
        }

        $normSlug = $roleSlug ? self::normalizeRoleSlug($roleSlug) : self::resolveRoleSlug($user);
        if (isset(self::CANONICAL_NAMES[strtolower($normSlug)])) {
            return self::CANONICAL_NAMES[strtolower($normSlug)];
        }

        if ($raw !== '') {
            return ucwords(str_replace(['_', '-'], ' ', $raw));
        }

        return self::resolveRoleLabel($normSlug);
    }

    public static function requiredIndustryForRole(string $roleSlug): ?string
    {
        return match (self::normalizeRoleSlug($roleSlug)) {
            'tankerDriver' => 'bulk_water',
            'deliveryDriver' => 'packaged_water',
            'cashier' => 'cafe_bakery',
            default => null,
        };
    }

    /**
     * Restrict accessible company IDs for non-super-admins strictly to their single assigned vertical company.
     */
    public static function resolveAllowedCompanyIds(object $user, ?string $roleSlug = null): array
    {
        $roles = self::resolveUserRoles($user);
        if (self::isSuperAdmin($user, $roles)) {
            return DB::table('companies')
                ->where('status', 'active')
                ->pluck('id')
                ->map(fn ($id) => (int) $id)
                ->values()
                ->all();
        }

        $normSlug = $roleSlug ? self::normalizeRoleSlug($roleSlug) : self::resolveRoleSlug($user, $roles);
        $requiredIndustry = self::requiredIndustryForRole($normSlug);

        $rows = DB::table('company_user')
            ->join('companies', 'company_user.company_id', '=', 'companies.id')
            ->leftJoin('company_industry_settings', 'companies.id', '=', 'company_industry_settings.company_id')
            ->where('company_user.user_id', $user->id)
            ->where('companies.status', 'active')
            ->select(
                'companies.id',
                'companies.code',
                'company_user.is_default',
                DB::raw("COALESCE(company_industry_settings.profile_key, 'general') as industry")
            )
            ->orderByDesc('company_user.is_default')
            ->orderBy('companies.id')
            ->get();

        if ($rows->isEmpty() && $requiredIndustry !== null) {
            $matchId = DB::table('company_industry_settings as cis')
                ->join('companies as c', 'c.id', '=', 'cis.company_id')
                ->where('c.status', 'active')
                ->where('cis.profile_key', $requiredIndustry)
                ->orderBy('c.id')
                ->value('c.id');
            if ($matchId) {
                return [(int) $matchId];
            }
        }

        if ($requiredIndustry !== null) {
            $matched = $rows->first(fn ($r) => $r->industry === $requiredIndustry);
            if ($matched) {
                return [(int) $matched->id];
            }
        }

        // Strict single-vertical lock for all other non-super-admin staff (e.g., field agents)
        $primary = $rows->firstWhere('is_default', 1) ?? $rows->first();
        if ($primary) {
            return [(int) $primary->id];
        }

        $firstActiveId = DB::table('companies')
            ->where('status', 'active')
            ->orderBy('id')
            ->value('id');

        return [$firstActiveId ? (int) $firstActiveId : 1];
    }

    public static function resolveLockedCompanyId(object $user, ?int $requestedCompanyId = null, ?string $roleSlug = null): int
    {
        $allowed = self::resolveAllowedCompanyIds($user, $roleSlug);
        $roles = self::resolveUserRoles($user);
        if (self::isSuperAdmin($user, $roles)) {
            if ($requestedCompanyId !== null && $requestedCompanyId > 0) {
                if (empty($allowed) || in_array($requestedCompanyId, $allowed, true)) {
                    return $requestedCompanyId;
                }
            }
            $defaultId = DB::table('company_user')
                ->join('companies', 'companies.id', '=', 'company_user.company_id')
                ->where('company_user.user_id', $user->id)
                ->where('companies.status', 'active')
                ->where('company_user.is_default', 1)
                ->value('companies.id');
            return (int) ($defaultId ?? ($allowed[0] ?? 1));
        }

        if ($requestedCompanyId !== null && in_array($requestedCompanyId, $allowed, true)) {
            return $requestedCompanyId;
        }

        return (int) ($allowed[0] ?? 1);
    }

    /**
     * Filter an already-built collection of company items down strictly for non-super-admins.
     */
    public static function filterCompaniesForUser(object $user, Collection $companies, ?string $roleSlug = null): Collection
    {
        if (self::isSuperAdmin($user)) {
            return $companies;
        }
        $allowedIds = self::resolveAllowedCompanyIds($user, $roleSlug);
        $filtered = $companies->filter(function ($c) use ($allowedIds) {
            $id = is_array($c) ? (int) ($c['id'] ?? 0) : (int) ($c->id ?? 0);
            return in_array($id, $allowedIds, true);
        })->values();
        return $filtered->isNotEmpty() ? $filtered : $companies->take(1)->values();
    }

    /**
     * Ensure canonical Driver roles (Driver, Can Driver, Tanker Driver) exist in `roles`
     * and return a map of [role_name => role_id].
     */
    public static function ensureDriverRoles(): array
    {
        if (!Schema::hasTable('roles')) {
            return [];
        }

        $roleColumns = array_flip(Schema::getColumnListing('roles'));
        $map = [];
        $now = now();

        foreach (self::DRIVER_ROLES as $roleName) {
            $existing = DB::table('roles')
                ->whereRaw('LOWER(name) = ?', [strtolower($roleName)])
                ->first();

            if ($existing) {
                if (isset($roleColumns['is_active']) && empty($existing->is_active)) {
                    DB::table('roles')->where('id', $existing->id)->update(['is_active' => 1]);
                }
                $map[$roleName] = (int) $existing->id;
                continue;
            }

            $payload = array_intersect_key([
                'name' => $roleName,
                'description' => $roleName . ' fleet and delivery operations role',
                'guard_name' => 'web',
                'is_active' => 1,
                'created_at' => $now,
                'updated_at' => $now,
            ], $roleColumns);

            $roleId = (int) DB::table('roles')->insertGetId($payload);
            $map[$roleName] = $roleId;

            self::grantDefaultDriverPermissions($roleId);
        }

        return $map;
    }

    private static function grantDefaultDriverPermissions(int $roleId): void
    {
        if (!Schema::hasTable('permissions') || !Schema::hasTable('role_has_permissions')) {
            return;
        }
        try {
            $permIds = DB::table('permissions')
                ->whereIn('name', ['attendance', 'leave', 'delivery'])
                ->pluck('id');
            foreach ($permIds as $pid) {
                DB::table('role_has_permissions')->updateOrInsert(
                    ['permission_id' => $pid, 'role_id' => $roleId],
                    []
                );
            }
        } catch (\Throwable $e) {
            // Optional permission tables may not be seeded in minimal unit fixtures.
        }
    }

    public static function resolveRoleNameById(?int $roleId): ?string
    {
        if (!$roleId || !Schema::hasTable('roles')) {
            return null;
        }
        $name = DB::table('roles')->where('id', $roleId)->value('name');
        return $name !== null ? (string) $name : null;
    }

    public static function isDriverRoleName(?string $roleName): bool
    {
        $norm = strtolower(trim((string) $roleName));
        if ($norm === '') {
            return false;
        }
        if (in_array($norm, self::DRIVER_ROLE_ALIASES, true)) {
            return true;
        }
        return str_contains($norm, 'driver');
    }

    public static function isDriverDesignationName(?string $designationName): bool
    {
        $norm = strtolower(trim((string) $designationName));
        return $norm !== '' && str_contains($norm, 'driver');
    }

    public static function isCustomerRole(?int $roleId, ?object $user = null): bool
    {
        if ($roleId !== null && $roleId > 0) {
            $name = self::resolveRoleNameById($roleId);
            if ($name !== null) {
                return strtolower(trim($name)) === 'customer';
            }
            if ($roleId === 5) {
                return true;
            }
        }

        if ($user) {
            foreach (self::resolveUserRoles($user) as $r) {
                if (strtolower(trim((string) $r)) === 'customer') {
                    return true;
                }
            }
        }

        return false;
    }

    public static function hasDriverRole(?object $user = null, ?int $roleId = null): bool
    {
        if ($roleId !== null && $roleId > 0) {
            if (self::isDriverRoleName(self::resolveRoleNameById($roleId))) {
                return true;
            }
        }

        if ($user) {
            if (!empty($user->role_id) && self::isDriverRoleName(self::resolveRoleNameById((int) $user->role_id))) {
                return true;
            }
            foreach (self::resolveUserRoles($user) as $roleName) {
                if (self::isDriverRoleName((string) $roleName)) {
                    return true;
                }
            }
        }

        return false;
    }

    public static function isDriverUserOrEmployee(?object $user = null, ?Employee $employee = null): bool
    {
        if ($employee !== null) {
            if (!$employee->is_active) {
                return false;
            }
            $user = $user ?? $employee->user;
            if (self::hasDriverRole($user, $employee->role_id ? (int) $employee->role_id : null)) {
                return true;
            }
            if ($employee->designation_id && Schema::hasTable('designations')) {
                $desigName = DB::table('designations')->where('id', $employee->designation_id)->value('name');
                if (self::isDriverDesignationName($desigName ? (string) $desigName : null)) {
                    return true;
                }
            }
            return false;
        }

        return self::hasDriverRole($user);
    }

    public static function hasDriverConfigPayload(array $data): bool
    {
        if (!empty(trim((string) ($data['assigned_vehicle_type'] ?? '')))) {
            return true;
        }
        if (!empty(trim((string) ($data['license_number'] ?? '')))) {
            return true;
        }
        if (!empty(trim((string) ($data['license_expiry_date'] ?? '')))) {
            return true;
        }
        if (!empty($data['default_vehicle_id'])) {
            return true;
        }
        if (isset($data['driver_allowance_rate']) && is_numeric($data['driver_allowance_rate']) && (float) $data['driver_allowance_rate'] > 0) {
            return true;
        }
        return false;
    }

    public static function validateDriverConfiguration(
        array $data,
        ?int $roleId = null,
        ?object $user = null,
        ?Employee $employee = null
    ): void {
        $vehicleType = isset($data['assigned_vehicle_type']) ? strtolower(trim((string) $data['assigned_vehicle_type'])) : '';
        if ($vehicleType !== '' && !in_array($vehicleType, self::DRIVER_VEHICLE_TYPES, true) && !preg_match('/^[a-z0-9_-]{2,40}$/', $vehicleType)) {
            throw ValidationException::withMessages([
                'assigned_vehicle_type' => 'Select a valid vehicle type code.',
            ]);
        }

        if (!self::hasDriverConfigPayload($data)) {
            return;
        }

        $effectiveRoleId = $roleId
            ?? ($employee?->role_id ? (int) $employee->role_id : null)
            ?? ($user?->role_id ? (int) $user->role_id : null);

        if (!self::hasDriverRole($user, $effectiveRoleId)) {
            throw ValidationException::withMessages([
                'role_id' => 'Anyone configured as a Truck, Auto, Tanker, or Can driver must hold a Driver role (Driver, Can Driver, or Tanker Driver).',
            ]);
        }

        if ($employee !== null && array_key_exists('is_active', $data) && !$data['is_active']) {
            throw ValidationException::withMessages([
                'is_active' => 'Driver configuration requires an active HRM Employee record.',
            ]);
        }
    }

    public static function syncSpatieRole(User $user, int $roleId): void
    {
        if (!Schema::hasTable('model_has_roles') || !Schema::hasTable('roles')) {
            return;
        }
        try {
            $roleName = self::resolveRoleNameById($roleId);
            if ($roleName !== null) {
                $spatieRole = \Spatie\Permission\Models\Role::where('id', $roleId)->first();
                if ($spatieRole) {
                    $user->syncRoles([$spatieRole]);
                }
            }
        } catch (\Throwable $e) {
            // Spatie role sync is best-effort when legacy roles omit guard_name or permissions.
        }
    }

    public static function resolveOrCreateCompanyDepartment(int $companyId, ?int $preferredId = null): int
    {
        if ($preferredId && DB::table('departments')->where('company_id', $companyId)->where('id', $preferredId)->exists()) {
            return $preferredId;
        }

        $existingId = DB::table('departments')
            ->where('company_id', $companyId)
            ->where('is_active', true)
            ->orderBy('id')
            ->value('id');
        if ($existingId) {
            return (int) $existingId;
        }

        $anyId = DB::table('departments')->where('company_id', $companyId)->orderBy('id')->value('id');
        if ($anyId) {
            DB::table('departments')->where('id', $anyId)->update(['is_active' => 1]);
            return (int) $anyId;
        }

        return (int) DB::table('departments')->insertGetId([
            'company_id' => $companyId,
            'name' => 'Operations',
            'is_active' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
    }

    public static function resolveOrCreateDesignationForRole(int $companyId, ?string $roleName, ?int $preferredId = null): ?int
    {
        if (!Schema::hasTable('designations')) {
            return null;
        }

        if ($preferredId && DB::table('designations')->where('company_id', $companyId)->where('id', $preferredId)->exists()) {
            return $preferredId;
        }

        $targetName = trim((string) ($roleName ?: 'Staff'));
        if ($targetName === '') {
            $targetName = 'Staff';
        }

        $matchedId = DB::table('designations')
            ->where('company_id', $companyId)
            ->whereRaw('LOWER(name) = ?', [strtolower($targetName)])
            ->value('id');

        if ($matchedId) {
            DB::table('designations')->where('id', $matchedId)->update(['is_active' => 1]);
            return (int) $matchedId;
        }

        try {
            return (int) DB::table('designations')->insertGetId([
                'company_id' => $companyId,
                'name' => $targetName,
                'is_active' => 1,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        } catch (\Throwable $e) {
            try {
                Schema::table('designations', fn ($t) => $t->dropUnique('designations_name_unique'));
                return (int) DB::table('designations')->insertGetId([
                    'company_id' => $companyId,
                    'name' => $targetName,
                    'is_active' => 1,
                    'created_at' => now(),
                    'updated_at' => now(),
                ]);
            } catch (\Throwable $e2) {
                return (int) DB::table('designations')->insertGetId([
                    'company_id' => $companyId,
                    'name' => "{$targetName} (C{$companyId})",
                    'is_active' => 1,
                    'created_at' => now(),
                    'updated_at' => now(),
                ]);
            }
        }
    }

    /**
     * Guarantee every non-customer staff/driver User has an active linked HRM Employee in the company.
     */
    public static function syncUserEmployee(User $user, int $companyId, array $attributes = []): ?Employee
    {
        if (!Schema::hasTable('employees')) {
            return null;
        }

        self::ensureDriverRoles();

        $roleId = (int) ($attributes['role_id'] ?? $user->role_id ?? 0);
        if (self::isCustomerRole($roleId, $user)) {
            Employee::withoutGlobalScopes()
                ->where('company_id', $companyId)
                ->where('user_id', $user->id)
                ->update(['is_active' => false, 'updated_at' => now()]);
            return null;
        }

        if (Schema::hasTable('company_user')) {
            DB::table('company_user')->updateOrInsert(
                ['company_id' => $companyId, 'user_id' => $user->id],
                ['is_default' => true, 'updated_at' => now(), 'created_at' => now()]
            );
        }

        $employee = Employee::withoutGlobalScopes()
            ->where('company_id', $companyId)
            ->where('user_id', $user->id)
            ->first();

        if (!$employee && !empty($user->email)) {
            $employee = Employee::withoutGlobalScopes()
                ->where('company_id', $companyId)
                ->whereNull('user_id')
                ->where('email', $user->email)
                ->first();
        }

        $roleName = self::resolveRoleNameById($roleId);
        if (self::hasDriverConfigPayload($attributes)) {
            self::validateDriverConfiguration($attributes, $roleId, $user, $employee);
        }

        $departmentId = Schema::hasTable('departments')
            ? self::resolveOrCreateCompanyDepartment(
                $companyId,
                isset($attributes['department_id']) ? (int) $attributes['department_id'] : ($employee?->department_id ? (int) $employee->department_id : null)
            )
            : ($employee?->department_id ?? 1);

        $designationId = self::resolveOrCreateDesignationForRole(
            $companyId,
            $roleName,
            isset($attributes['designation_id']) ? (int) $attributes['designation_id'] : ($employee?->designation_id ? (int) $employee->designation_id : null)
        );

        $shiftId = null;
        if (Schema::hasTable('shifts')) {
            $reqShift = isset($attributes['shift_id']) ? (int) $attributes['shift_id'] : ($employee?->shift_id ? (int) $employee->shift_id : null);
            if ($reqShift && DB::table('shifts')->where('company_id', $companyId)->where('id', $reqShift)->exists()) {
                $shiftId = $reqShift;
            } else {
                $firstShift = DB::table('shifts')->where('company_id', $companyId)->where('is_active', true)->orderBy('id')->value('id');
                $shiftId = $firstShift ? (int) $firstShift : null;
            }
        }

        $warehouseId = isset($attributes['warehouse_id']) ? (int) $attributes['warehouse_id'] : ($user->warehouse_id ?: $employee?->warehouse_id);
        if ($warehouseId && (!Schema::hasTable('warehouses') || !DB::table('warehouses')->where('company_id', $companyId)->where('id', $warehouseId)->exists())) {
            $warehouseId = null;
        }

        $billerId = isset($attributes['biller_id']) ? (int) $attributes['biller_id'] : ($user->biller_id ?: $employee?->biller_id);
        if ($billerId && (!Schema::hasTable('billers') || !DB::table('billers')->where('company_id', $companyId)->where('id', $billerId)->exists())) {
            $billerId = null;
        }

        $explicitName = trim((string) ($attributes['employee_name'] ?? ''));
        if ($explicitName === '' && !empty($attributes['name']) && !self::looksLikeRoleSlug((string) $attributes['name'])) {
            $explicitName = trim((string) $attributes['name']);
        }
        $resolvedName = $explicitName !== ''
            ? $explicitName
            : (($employee && !empty($employee->name) && !self::looksLikeRoleSlug($employee->name))
                ? $employee->name
                : self::resolveDisplayName($user, null, $companyId));

        $isActive = array_key_exists('is_active', $attributes)
            ? (bool) $attributes['is_active']
            : ((bool) $user->is_active && !(bool) ($user->is_deleted ?? false));

        $empCols = array_flip(Schema::getColumnListing('employees'));
        $payload = [
            'company_id' => $companyId,
            'user_id' => $user->id,
            'name' => $resolvedName,
            'email' => (string) ($attributes['email'] ?? $user->email ?: ($employee?->email ?? "staff-{$user->id}@erp.local")),
            'phone_number' => (string) ($attributes['phone_number'] ?? $attributes['phone'] ?? $user->phone ?: ($employee?->phone_number ?? '')),
            'department_id' => $departmentId,
            'designation_id' => $designationId,
            'shift_id' => $shiftId,
            'warehouse_id' => $warehouseId ?: null,
            'biller_id' => $billerId ?: null,
            'basic_salary' => array_key_exists('basic_salary', $attributes) && $attributes['basic_salary'] !== null && $attributes['basic_salary'] !== ''
                ? (float) $attributes['basic_salary']
                : (float) ($employee?->basic_salary ?? 0),
            'staff_id' => $attributes['staff_id'] ?? $employee?->staff_id ?? ('EMP-' . str_pad((string) $user->id, 4, '0', STR_PAD_LEFT)),
            'address' => $attributes['address'] ?? $employee?->address,
            'city' => $attributes['city'] ?? $employee?->city,
            'country' => $attributes['country'] ?? $employee?->country,
            'is_active' => $isActive,
        ];

        if (isset($empCols['role_id']) && $roleId > 0) {
            $payload['role_id'] = $roleId;
        }

        $isDriver = self::hasDriverRole($user, $roleId);
        if ($isDriver) {
            if (isset($empCols['assigned_vehicle_type'])) {
                $vType = strtolower(trim((string) ($attributes['assigned_vehicle_type'] ?? $employee?->assigned_vehicle_type ?? '')));
                if ($vType === '') {
                    $slug = self::resolveRoleSlug($user);
                    $vType = $slug === 'tankerDriver' ? 'tanker' : ($slug === 'deliveryDriver' ? 'can_vehicle' : 'both');
                }
                $payload['assigned_vehicle_type'] = $vType;
            }
            if (isset($empCols['license_number']) && array_key_exists('license_number', $attributes)) {
                $payload['license_number'] = $attributes['license_number'] ?: null;
            }
            if (isset($empCols['license_expiry_date']) && array_key_exists('license_expiry_date', $attributes)) {
                $payload['license_expiry_date'] = $attributes['license_expiry_date'] ?: null;
            }
            if (isset($empCols['default_vehicle_id']) && array_key_exists('default_vehicle_id', $attributes)) {
                $payload['default_vehicle_id'] = $attributes['default_vehicle_id'] ? (int) $attributes['default_vehicle_id'] : null;
            }
            if (isset($empCols['driver_allowance_rate']) && array_key_exists('driver_allowance_rate', $attributes)) {
                $payload['driver_allowance_rate'] = (float) ($attributes['driver_allowance_rate'] ?? 0);
            }
            if (isset($empCols['driver_allowance_type']) && array_key_exists('driver_allowance_type', $attributes)) {
                $payload['driver_allowance_type'] = in_array($attributes['driver_allowance_type'], ['per_trip', 'daily'], true)
                    ? $attributes['driver_allowance_type']
                    : 'per_trip';
            }
        } elseif ($employee && !self::hasDriverRole($user, $roleId)) {
            // Clear driver vehicle fields if user changed away from a Driver role.
            foreach (['assigned_vehicle_type', 'license_number', 'license_expiry_date', 'default_vehicle_id'] as $col) {
                if (isset($empCols[$col])) {
                    $payload[$col] = null;
                }
            }
            if (isset($empCols['driver_allowance_rate'])) {
                $payload['driver_allowance_rate'] = 0;
            }
        }

        $filteredPayload = array_intersect_key($payload, $empCols);

        if ($employee) {
            $employee->forceFill($filteredPayload)->save();
            return $employee->fresh();
        }

        $created = new Employee();
        $created->forceFill($filteredPayload)->save();
        return $created->fresh();
    }

    /**
     * Synchronize Employee changes back to its linked login User (or create/link one).
     */
    public static function syncEmployeeUser(Employee $employee, int $companyId, array $userAttributes = []): ?User
    {
        if (!Schema::hasTable('users')) {
            return null;
        }

        self::ensureDriverRoles();

        $user = null;
        if (!empty($userAttributes['user_id'])) {
            $user = User::where('id', (int) $userAttributes['user_id'])->where('is_deleted', false)->first();
        } elseif (!empty($employee->user_id)) {
            $user = User::where('id', (int) $employee->user_id)->where('is_deleted', false)->first();
        }

        $createLogin = !empty($userAttributes['create_user']);
        if (!$user && !$createLogin) {
            return null;
        }

        $roleId = (int) ($userAttributes['role_id'] ?? $employee->role_id ?? ($user?->role_id ?? 4));
        $email = (string) ($userAttributes['email'] ?? $employee->email ?? ($user?->email ?? ''));
        $phone = (string) ($userAttributes['phone'] ?? $userAttributes['phone_number'] ?? $employee->phone_number ?? ($user?->phone ?? ''));

        if ($user) {
            $updateData = [
                'email' => $email !== '' ? $email : $user->email,
                'phone' => $phone !== '' ? $phone : $user->phone,
                'role_id' => $roleId > 0 ? $roleId : $user->role_id,
                'warehouse_id' => $employee->warehouse_id ?? $user->warehouse_id,
                'biller_id' => $employee->biller_id ?? $user->biller_id,
                'is_active' => array_key_exists('is_active', $userAttributes)
                    ? (bool) $userAttributes['is_active']
                    : ($employee->is_active !== null ? (bool) $employee->is_active : (bool) $user->is_active),
            ];
            if (!empty($userAttributes['username'])) {
                $updateData['name'] = (string) $userAttributes['username'];
            }
            if (!empty($userAttributes['password'])) {
                $updateData['password'] = bcrypt((string) $userAttributes['password']);
            }
            $user->forceFill($updateData)->save();
        } else {
            $baseUsername = trim((string) ($userAttributes['username'] ?? $userAttributes['name'] ?? $employee->name));
            if ($baseUsername === '') {
                $baseUsername = 'staff_' . $employee->id;
            }
            $username = $baseUsername;
            $suffix = 1;
            while (User::where('name', $username)->where('is_deleted', false)->exists()) {
                $username = $baseUsername . '_' . (++$suffix);
            }

            $user = User::create([
                'name' => $username,
                'email' => $email !== '' ? $email : "emp-{$employee->id}@erp.local",
                'password' => bcrypt((string) ($userAttributes['password'] ?? '123456')),
                'phone' => $phone,
                'company_name' => $userAttributes['company_name'] ?? null,
                'role_id' => $roleId > 0 ? $roleId : 4,
                'warehouse_id' => $employee->warehouse_id,
                'biller_id' => $employee->biller_id,
                'is_active' => array_key_exists('is_active', $userAttributes)
                    ? (bool) $userAttributes['is_active']
                    : ($employee->is_active !== null ? (bool) $employee->is_active : true),
                'is_deleted' => false,
            ]);
        }

        if (Schema::hasTable('company_user')) {
            DB::table('company_user')->updateOrInsert(
                ['company_id' => $companyId, 'user_id' => $user->id],
                ['is_default' => true, 'updated_at' => now(), 'created_at' => now()]
            );
        }
        if (Schema::hasTable('company_user_branches') && Schema::hasTable('company_branches')) {
            $branchId = $userAttributes['branch_id']
                ?? DB::table('company_branches')->where('company_id', $companyId)->where('is_active', true)->value('id');
            if ($branchId) {
                DB::table('company_user_branches')->updateOrInsert(
                    ['company_id' => $companyId, 'user_id' => $user->id, 'branch_id' => $branchId],
                    ['updated_at' => now(), 'created_at' => now()]
                );
            }
        }

        self::syncSpatieRole($user, (int) $user->role_id);

        if ($employee->exists && (int) $employee->user_id !== (int) $user->id) {
            $employee->forceFill(['user_id' => $user->id])->save();
        }

        return $employee;
    }

    /**
     * Idempotently ensure canonical mobile login roles exist in `users` and link them
     * to active vertical companies so multi-role fast login and attendance always work.
     */
    public static function ensureCanonicalMobileUsers(): void
    {
        if (!Schema::hasTable('users') || !Schema::hasTable('companies')) {
            return;
        }

        $activeCompanies = DB::table('companies as c')
            ->leftJoin('company_industry_settings as cis', 'cis.company_id', '=', 'c.id')
            ->where('c.status', 'active')
            ->select(
                'c.id',
                DB::raw("COALESCE(cis.profile_key, 'general') as industry")
            )
            ->orderBy('c.id')
            ->get();

        if ($activeCompanies->isEmpty()) {
            return;
        }

        $firstActiveCompanyId = (int) $activeCompanies->first()->id;
        $driverRoles = self::ensureDriverRoles();
        $staffRoleId = Schema::hasTable('roles')
            ? (int) (DB::table('roles')->whereRaw('LOWER(name) = ?', ['staff'])->value('id') ?: 4)
            : 4;
        $cashierRoleId = Schema::hasTable('roles')
            ? (int) (DB::table('roles')->whereRaw('LOWER(name) = ?', ['cashier'])->value('id') ?: $staffRoleId)
            : $staffRoleId;

        $definitions = [
            [
                'username' => 'admin',
                'display_name' => 'DK Super Admin',
                'email' => 'admin@gmail.com',
                'password' => 'admin',
                'role_id' => 1,
                'industry' => null,
                'is_admin' => true,
            ],
            [
                'username' => 'driver',
                'display_name' => 'S. Karthik',
                'email' => 'driver@dkenterprises.local',
                'password' => 'driver123',
                'role_id' => (int) ($driverRoles['Can Driver'] ?? $driverRoles['Driver'] ?? 6),
                'industry' => 'packaged_water',
                'is_admin' => false,
            ],
            [
                'username' => 'tanker_driver',
                'display_name' => 'K. Murugan',
                'email' => 'tanker.driver@dkenterprises.local',
                'password' => 'driver123',
                'role_id' => (int) ($driverRoles['Tanker Driver'] ?? 8),
                'industry' => 'bulk_water',
                'is_admin' => false,
            ],
            [
                'username' => 'cashier',
                'display_name' => 'A. Priya',
                'email' => 'cashier@dkenterprises.local',
                'password' => 'cashier123',
                'role_id' => $cashierRoleId,
                'industry' => 'cafe_bakery',
                'is_admin' => false,
            ],
            [
                'username' => 'agent',
                'display_name' => 'R. Senthil',
                'email' => 'agent@dkenterprises.local',
                'password' => 'agent123',
                'role_id' => $staffRoleId,
                'industry' => 'packaged_water',
                'is_admin' => false,
            ],
        ];

        $now = now();
        foreach ($definitions as $def) {
            $user = User::whereRaw('LOWER(name) = ?', [strtolower($def['username'])])
                ->where('is_deleted', false)
                ->first();

            $createdNow = false;
            if (!$user) {
                $email = $def['email'];
                $suffix = 1;
                while (User::where('email', $email)->exists()) {
                    $parts = explode('@', $def['email']);
                    $email = ($parts[0] ?? $def['username']) . '+' . (++$suffix) . '@' . ($parts[1] ?? 'dkenterprises.local');
                }

                $user = User::create([
                    'name' => $def['username'],
                    'email' => $email,
                    'password' => Hash::make($def['password']),
                    'phone' => '0000000000',
                    'role_id' => $def['role_id'],
                    'is_active' => true,
                    'is_deleted' => false,
                ]);
                $createdNow = true;
                self::syncSpatieRole($user, (int) $user->role_id);
            } elseif (!$user->is_active) {
                $user->forceFill(['is_active' => true])->save();
            }

            if ($def['is_admin']) {
                if (Schema::hasTable('company_user')) {
                    foreach ($activeCompanies as $ac) {
                        $exists = DB::table('company_user')
                            ->where('company_id', (int) $ac->id)
                            ->where('user_id', $user->id)
                            ->exists();
                        if (!$exists) {
                            DB::table('company_user')->insert([
                                'company_id' => (int) $ac->id,
                                'user_id' => $user->id,
                                'is_default' => (int) $ac->id === $firstActiveCompanyId,
                                'created_at' => $now,
                                'updated_at' => $now,
                            ]);
                        }
                    }
                }
                continue;
            }

            $targetCompany = $activeCompanies->firstWhere('industry', $def['industry']) ?? $activeCompanies->first();
            $targetCompanyId = (int) $targetCompany->id;

            if (Schema::hasTable('company_user')) {
                $hasActiveLink = DB::table('company_user as cu')
                    ->join('companies as c', 'c.id', '=', 'cu.company_id')
                    ->where('cu.user_id', $user->id)
                    ->where('c.status', 'active')
                    ->exists();
                if (!$hasActiveLink) {
                    DB::table('company_user')->updateOrInsert(
                        ['company_id' => $targetCompanyId, 'user_id' => $user->id],
                        ['is_default' => true, 'created_at' => $now, 'updated_at' => $now]
                    );
                }
            }

            if ($createdNow) {
                self::syncUserEmployee($user, $targetCompanyId, [
                    'employee_name' => $def['display_name'],
                    'role_id' => $def['role_id'],
                ]);
            }
        }
    }
}

