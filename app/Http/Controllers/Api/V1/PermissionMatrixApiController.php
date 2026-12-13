<?php

namespace App\Http\Controllers\Api\V1;

use App\Models\User;
use App\Services\Platform\PermissionResolverService;
use App\Support\StaffIdentityResolver;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Validator;

class PermissionMatrixApiController extends BaseApiController
{
    public function __construct(
        private readonly PermissionResolverService $resolver
    ) {}

    private function authorizeSuperAdmin(): ?JsonResponse
    {
        $user = Auth::user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }
        $roles = StaffIdentityResolver::resolveUserRoles($user);
        if ((int) ($user->role_id ?? 99) > 2 && !StaffIdentityResolver::isSuperAdmin($user, $roles)) {
            return $this->sendError('Forbidden: Super Admin access required to manage permission matrix.', [], 403);
        }
        return null;
    }

    /**
     * Get module Read/Write catalog, active roles with assigned permissions, and staff list.
     */
    public function matrix(Request $request): JsonResponse
    {
        if ($denied = $this->authorizeSuperAdmin()) {
            return $denied;
        }

        $this->resolver->ensureCatalogPermissionsExist();
        $modules = $this->resolver->getModuleCatalog();

        $roles = DB::table('roles')
            ->when(Schema::hasColumn('roles', 'is_active'), fn ($q) => $q->where('is_active', 1))
            ->orderBy('id')
            ->get(['id', 'name', 'description'])
            ->map(function ($role) {
                $perms = $this->resolver->getRolePermissionsCollection((int) $role->id)->pluck('name')->values()->all();
                return [
                    'id' => (int) $role->id,
                    'name' => (string) $role->name,
                    'description' => $role->description ?? '',
                    'permissions' => $perms,
                ];
            })
            ->values()
            ->all();

        $roleNamesById = collect($roles)->pluck('name', 'id')->all();

        $staff = User::where('is_active', true)
            ->orderBy('name')
            ->get(['id', 'name', 'email', 'phone', 'role_id'])
            ->map(fn ($u) => [
                'id' => (int) $u->id,
                'name' => (string) $u->name,
                'email' => $u->email ?? '',
                'phone' => $u->phone ?? '',
                'role_id' => (int) ($u->role_id ?? 0),
                'role_name' => $roleNamesById[$u->role_id] ?? 'Staff',
            ])
            ->values()
            ->all();

        return $this->sendResponse([
            'modules' => $modules,
            'roles' => $roles,
            'staff' => $staff,
        ], 'Permission matrix loaded successfully');
    }

    /**
     * Save exact permissions for a Role (`PUT /api/v1/permissions/roles/{roleId}`).
     */
    public function updateRole(Request $request, int $roleId): JsonResponse
    {
        if ($denied = $this->authorizeSuperAdmin()) {
            return $denied;
        }

        $validator = Validator::make($request->all(), [
            'permissions' => 'required|array',
            'permissions.*' => 'string|max:191',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        $this->resolver->syncRolePermissions($roleId, $request->input('permissions', []));
        $updatedPerms = $this->resolver->getRolePermissionsCollection($roleId)->pluck('name')->values()->all();

        return $this->sendResponse([
            'role_id' => $roleId,
            'permissions' => $updatedPerms,
        ], 'Role permissions updated cleanly');
    }

    /**
     * Inspect one staff member's effective permissions & per-user allow/deny overrides.
     */
    public function showUser(Request $request, int $userId): JsonResponse
    {
        if ($denied = $this->authorizeSuperAdmin()) {
            return $denied;
        }

        $user = User::find($userId);
        if (!$user) {
            return $this->sendError('Staff user not found', [], 404);
        }

        $companyId = $request->filled('company_id') ? (int) $request->query('company_id') : null;
        $roleId = $this->resolver->resolveEffectiveRoleId($user, $companyId);
        $rolePerms = $roleId ? $this->resolver->getRolePermissionsCollection($roleId)->pluck('name')->values()->all() : [];
        $effective = $this->resolver->effectivePermissionsForUser($user, $companyId);

        $overrides = Schema::hasTable('user_permission_overrides')
            ? DB::table('user_permission_overrides as uo')
                ->join('permissions as p', 'p.id', '=', 'uo.permission_id')
                ->where('uo.user_id', $user->id)
                ->when($companyId !== null, fn ($q) => $q->where('uo.company_id', $companyId))
                ->pluck('uo.effect', 'p.name')
                ->all()
            : [];

        return $this->sendResponse([
            'user' => [
                'id' => (int) $user->id,
                'name' => (string) $user->name,
                'email' => $user->email ?? '',
                'role_id' => $roleId,
            ],
            'role_permissions' => $rolePerms,
            'overrides' => (object) $overrides,
            'effective_permissions' => $effective,
        ], 'Staff permissions retrieved successfully');
    }

    /**
     * Save per-user allow / deny / inherit overrides (`PUT /api/v1/permissions/users/{userId}`).
     */
    public function updateUser(Request $request, int $userId): JsonResponse
    {
        if ($denied = $this->authorizeSuperAdmin()) {
            return $denied;
        }

        $user = User::find($userId);
        if (!$user) {
            return $this->sendError('Staff user not found', [], 404);
        }

        $validator = Validator::make($request->all(), [
            'overrides' => 'required|array',
            'company_id' => 'nullable|integer',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        $companyId = $request->filled('company_id') ? (int) $request->input('company_id') : null;
        $this->resolver->syncUserOverrides(
            $user->id,
            $request->input('overrides', []),
            $companyId,
            (int) Auth::id()
        );

        return $this->showUser($request, $userId);
    }
}
