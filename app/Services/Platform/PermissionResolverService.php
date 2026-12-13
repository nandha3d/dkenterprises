<?php

namespace App\Services\Platform;

use App\Models\User;
use App\Models\UserPermissionOverride;
use App\Support\StaffIdentityResolver;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Spatie\Permission\Models\Permission;
use Spatie\Permission\Models\Role;
use Spatie\Permission\PermissionRegistrar;

class PermissionResolverService
{
    /**
     * Structured Read / Write module catalog for the ERP Role & Staff Matrix.
     */
    public function getModuleCatalog(): array
    {
        return [
            [
                'key' => 'dashboard',
                'label' => 'Dashboard & Executive KPIs',
                'read' => ['dashboard-index'],
                'write' => ['dashboard-index'],
            ],
            [
                'key' => 'pos',
                'label' => 'POS Terminal & Cafe',
                'read' => ['sales-index', 'cafe-pos-index'],
                'write' => ['sales-add', 'cafe-pos-add', 'sales.override_credit'],
            ],
            [
                'key' => 'sales',
                'label' => 'Sales, Invoices & Quotations',
                'read' => ['sales-index', 'quotes-index'],
                'write' => ['sales-add', 'sales-edit', 'sales-delete', 'quotes-add'],
            ],
            [
                'key' => 'expenses',
                'label' => 'Expenses & Cash Outflows',
                'read' => ['expenses-index'],
                'write' => ['expenses-add', 'expenses-edit', 'expenses-delete'],
            ],
            [
                'key' => 'water_logistics',
                'label' => 'Water Plant, Drivers & Settlements',
                'read' => ['water-logistics-index', 'driver-ledger-index'],
                'write' => ['water-logistics-add', 'water-logistics-surrender'],
            ],
            [
                'key' => 'inventory',
                'label' => 'Products, Stock & Adjustments',
                'read' => ['products-index', 'adjustment'],
                'write' => ['products-add', 'products-edit', 'products-delete', 'adjustment'],
            ],
            [
                'key' => 'customers',
                'label' => 'Customers & Credit Limits',
                'read' => ['customers-index'],
                'write' => ['customers-add', 'customers-edit', 'customers-delete'],
            ],
            [
                'key' => 'hrm',
                'label' => 'HRM, Attendance & Payroll',
                'read' => ['employees-index', 'attendance', 'hrm-setting'],
                'write' => ['employees-add', 'attendance-mark', 'attendance-team-mark', 'leave-approve', 'payroll'],
            ],
            [
                'key' => 'accounting',
                'label' => 'Accounting, Vouchers & Ledgers',
                'read' => ['account-index', 'accounting.view', 'balance-sheet', 'trial-balance'],
                'write' => ['accounting.voucher.post', 'accounting.journal.reverse', 'money-transfer'],
            ],
            [
                'key' => 'reports',
                'label' => 'Financial & Activity Reports',
                'read' => ['profit-loss', 'product-report', 'sale-report', 'payment-report', 'driver-settlements-index'],
                'write' => ['report-export'],
            ],
            [
                'key' => 'settings',
                'label' => 'Settings, Print & POS Colors',
                'read' => ['general-setting', 'pos-setting', 'hrm-setting'],
                'write' => ['general-setting', 'pos-setting', 'pos-colors-edit'],
            ],
            [
                'key' => 'users_roles',
                'label' => 'Users, Staff & Permissions',
                'read' => ['users-index'],
                'write' => ['users-add', 'users-edit', 'users-delete', 'role-permission'],
            ],
        ];
    }

    /**
     * Ensure every permission named in the module catalog exists in `permissions`.
     */
    public function ensureCatalogPermissionsExist(): void
    {
        if (!Schema::hasTable('permissions')) {
            return;
        }
        $needed = [];
        foreach ($this->getModuleCatalog() as $mod) {
            foreach ($mod['read'] as $p) {
                $needed[$p] = true;
            }
            foreach ($mod['write'] as $p) {
                $needed[$p] = true;
            }
        }
        $existing = DB::table('permissions')->whereIn('name', array_keys($needed))->pluck('name')->all();
        $missing = array_diff(array_keys($needed), $existing);
        if (empty($missing)) {
            return;
        }
        $now = now();
        $rows = [];
        foreach ($missing as $name) {
            $rows[] = [
                'name' => $name,
                'guard_name' => 'web',
                'created_at' => $now,
                'updated_at' => $now,
            ];
        }
        DB::table('permissions')->insertOrIgnore($rows);
        app(PermissionRegistrar::class)->forgetCachedPermissions();
    }

    private function resolveContextCompanyId(?int $companyId = null): ?int
    {
        if ($companyId !== null && $companyId > 0) {
            return $companyId;
        }
        $reqContext = request()->attributes->get(CompanyContext::class);
        if ($reqContext instanceof CompanyContext && $reqContext->companyId > 0) {
            return $reqContext->companyId;
        }
        if (request()->hasSession() && session('company_id')) {
            return (int) session('company_id');
        }
        return null;
    }

    public function resolveEffectiveRoleId(User $user, ?int $companyId = null): ?int
    {
        $resolvedCompanyId = $this->resolveContextCompanyId($companyId);
        if ($resolvedCompanyId && Schema::hasTable('company_user') && Schema::hasColumn('company_user', 'role_id_override')) {
            $override = DB::table('company_user')
                ->where('company_id', $resolvedCompanyId)
                ->where('user_id', $user->id)
                ->value('role_id_override');
            if ($override) {
                return (int) $override;
            }
        }
        if (!empty($user->role_id)) {
            return (int) $user->role_id;
        }
        if (Schema::hasTable('model_has_roles')) {
            $spatieRoleId = DB::table('model_has_roles')
                ->where('model_id', $user->id)
                ->where('model_type', User::class)
                ->value('role_id');
            if ($spatieRoleId) {
                return (int) $spatieRoleId;
            }
        }
        return null;
    }

    public function isSuperAdmin(User $user): bool
    {
        if ((int) ($user->role_id ?? 99) <= 2) {
            return true;
        }
        $roles = StaffIdentityResolver::resolveUserRoles($user);
        return StaffIdentityResolver::isSuperAdmin($user, $roles);
    }

    /**
     * Get cached list of base role permissions (`stdClass{name}` items for compatibility).
     */
    public function getRolePermissionsCollection(int $roleId)
    {
        return Cache::remember(
            'role_has_permissions_list' . $roleId,
            60 * 60 * 24 * 365,
            function () use ($roleId) {
                if (!Schema::hasTable('permissions') || !Schema::hasTable('role_has_permissions')) {
                    return collect();
                }
                return DB::table('permissions')
                    ->join('role_has_permissions', 'permissions.id', '=', 'role_has_permissions.permission_id')
                    ->where('role_has_permissions.role_id', $roleId)
                    ->select('permissions.name')
                    ->get();
            }
        );
    }

    /**
     * Compute effective permission names for a user (Role base + per-user Allow/Deny overrides).
     */
    public function effectivePermissionsForUser(User $user, ?int $companyId = null): array
    {
        if (!Schema::hasTable('permissions')) {
            return [];
        }
        if ($this->isSuperAdmin($user)) {
            return DB::table('permissions')->orderBy('name')->pluck('name')->values()->all();
        }

        $roleId = $this->resolveEffectiveRoleId($user, $companyId);
        $base = $roleId
            ? $this->getRolePermissionsCollection($roleId)->pluck('name')->all()
            : [];

        $permSet = array_fill_keys($base, true);

        if (Schema::hasTable('user_permission_overrides')) {
            $resolvedCompanyId = $this->resolveContextCompanyId($companyId);
            $overrides = DB::table('user_permission_overrides as uo')
                ->join('permissions as p', 'p.id', '=', 'uo.permission_id')
                ->where('uo.user_id', $user->id)
                ->when(
                    $resolvedCompanyId,
                    fn ($q) => $q->where(fn ($sub) => $sub->where('uo.company_id', $resolvedCompanyId)->orWhereNull('uo.company_id'))
                )
                ->orderByRaw('CASE WHEN uo.company_id IS NULL THEN 0 ELSE 1 END')
                ->select('p.name', 'uo.effect')
                ->get();

            foreach ($overrides as $ov) {
                $name = (string) $ov->name;
                if ($ov->effect === 'allow') {
                    $permSet[$name] = true;
                } elseif ($ov->effect === 'deny') {
                    unset($permSet[$name]);
                }
            }
        }

        $names = array_keys($permSet);
        sort($names);
        return $names;
    }

    public function userHasPermission(User $user, string $permission, ?int $companyId = null): bool
    {
        if ($this->isSuperAdmin($user)) {
            return true;
        }
        return in_array($permission, $this->effectivePermissionsForUser($user, $companyId), true);
    }

    /**
     * Filter a subset of candidate permissions for fast CommercialPermission checks.
     */
    public function filterAllowed(User $user, array $candidates, ?int $companyId = null): array
    {
        if ($this->isSuperAdmin($user)) {
            return array_values($candidates);
        }
        $effective = array_fill_keys($this->effectivePermissionsForUser($user, $companyId), true);
        return array_values(array_filter($candidates, fn ($p) => isset($effective[$p])));
    }

    /**
     * Sync exact permission names for a Role and bust all permission caches.
     */
    public function syncRolePermissions(int $roleId, array $permissionNames): void
    {
        $this->ensureCatalogPermissionsExist();
        $role = Role::firstOrCreate(['id' => $roleId], ['name' => "Role {$roleId}", 'guard_name' => 'web']);
        $cleanNames = array_values(array_unique(array_filter(array_map('trim', $permissionNames))));

        foreach ($cleanNames as $name) {
            Permission::firstOrCreate(['name' => $name, 'guard_name' => 'web']);
        }

        $permIds = empty($cleanNames)
            ? []
            : DB::table('permissions')->whereIn('name', $cleanNames)->pluck('id')->all();

        DB::transaction(function () use ($role, $permIds) {
            DB::table('role_has_permissions')->where('role_id', $role->id)->delete();
            if (!empty($permIds)) {
                $rows = array_map(fn ($pid) => ['permission_id' => $pid, 'role_id' => $role->id], $permIds);
                DB::table('role_has_permissions')->insert($rows);
            }
        });

        $this->flushCacheForRole($role->id);
    }

    /**
     * Sync per-user permission overrides (`allow` / `deny` / `inherit` -> deletes override).
     *
     * @param array<string, string> $overrides Map of permission_name => 'allow'|'deny'|'inherit'
     */
    public function syncUserOverrides(int $userId, array $overrides, ?int $companyId, int $actorId): void
    {
        $this->ensureCatalogPermissionsExist();
        if (!Schema::hasTable('user_permission_overrides')) {
            return;
        }

        $permMap = DB::table('permissions')->pluck('id', 'name')->all();

        DB::transaction(function () use ($userId, $overrides, $companyId, $actorId, &$permMap) {
            foreach ($overrides as $permName => $effect) {
                $permName = trim((string) $permName);
                $effect = strtolower(trim((string) $effect));
                if ($permName === '') {
                    continue;
                }
                if (!isset($permMap[$permName])) {
                    $p = Permission::firstOrCreate(['name' => $permName, 'guard_name' => 'web']);
                    $permMap[$permName] = $p->id;
                }
                $permId = (int) $permMap[$permName];

                if (!in_array($effect, ['allow', 'deny'], true)) {
                    UserPermissionOverride::where('user_id', $userId)
                        ->where('permission_id', $permId)
                        ->when($companyId !== null, fn ($q) => $q->where('company_id', $companyId))
                        ->delete();
                } else {
                    UserPermissionOverride::updateOrCreate(
                        [
                            'company_id' => $companyId,
                            'user_id' => $userId,
                            'permission_id' => $permId,
                        ],
                        [
                            'effect' => $effect,
                            'granted_by' => $actorId,
                        ]
                    );
                }
            }
        });

        $this->flushCacheForUser($userId);
    }

    public function flushCacheForRole(int $roleId): void
    {
        Cache::forget('role_has_permissions_list' . $roleId);
        Cache::forget('permissions');
        cache()->forget('permissions');
        app(PermissionRegistrar::class)->forgetCachedPermissions();
    }

    public function flushCacheForUser(int $userId): void
    {
        Cache::forget('user_effective_permissions_' . $userId);
        app(PermissionRegistrar::class)->forgetCachedPermissions();
    }
}
