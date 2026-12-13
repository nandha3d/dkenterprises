<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use App\Models\Roles;
use Auth;
use Illuminate\Validation\Rule;
use Spatie\Permission\Models\Role;
use Spatie\Permission\Models\Permission;

class RoleController extends Controller
{
    public function index()
    {
        if(Auth::user()->role_id <= 2) {
            $lims_role_all = Roles::where('is_active', true)->get();
            return view('backend.role.create', compact('lims_role_all'));
        }
        else
            return redirect()->back()->with('not_permitted', __('db.Sorry! You are not allowed to access this module'));
    }

    public function store(Request $request)
    {
        $this->validate($request, [
            'name' => [
                'max:255',
                    Rule::unique('roles')->where(function ($query) {
                    return $query->where('is_active', 1);
                }),
            ],
        ]);

        $data = $request->all();
        Roles::create($data);
        return redirect('role')->with('message', __('db.Data inserted successfully'));
    }

    public function edit($id)
    {
        if(Auth::user()->role_id <= 2) {
            $lims_role_data = Roles::find($id);
            return $lims_role_data;
        }
        else
            return redirect()->back()->with('not_permitted', __('db.Sorry! You are not allowed to access this module'));
    }

    public function update(Request $request, $id)
    {
        $this->validate($request, [
            'name' => [
                'max:255',
                Rule::unique('roles')->ignore($request->role_id)->where(function ($query) {
                    return $query->where('is_active', 1);
                }),
            ],
        ]);

        $input = $request->all();
        $lims_role_data = Roles::where('id', $input['role_id'])->first();
        $lims_role_data->update($input);
        return redirect('role')->with('message', __('db.Data updated successfully'));
    }

    public function permission($id)
    {
        if(Auth::user()->role_id <= 2) {
            $lims_role_data = Roles::findOrFail($id);
            $permissions = Role::findByName($lims_role_data->name)->permissions;
            foreach ($permissions as $permission)
                $all_permission[] = $permission->name;
            if(empty($all_permission))
                $all_permission[] = 'dummy text';
            return view('backend.role.permission', ['lims_role_data' => $lims_role_data, 'all_permission' => $all_permission, 'operation_permissions' => Permission::where(function ($query) {
                foreach (['accounting.%', 'manufacturing.%', 'job_work.%', 'profiles.%', 'projects.%'] as $prefix) $query->orWhere('name', 'like', $prefix);
            })->orderBy('name')->pluck('name')]);
        }
        else
            return redirect()->back()->with('not_permitted', __('db.Sorry! You are not allowed to access this module'));
    }

    public function setPermission(Request $request)
    {
        abort_unless(Auth::user()->role_id <= 2, 403);
        if(!config('app.user_verified'))
            return redirect()->back()->with('not_permitted', __('db.This feature is disable for demo!'));
        
        $lims_permissions = Permission::pluck('name')->toArray();
        $operations = $request->validate(['operation_permissions' => 'sometimes|array', 'operation_permissions.*' => ['string', Rule::in($lims_permissions)]])['operation_permissions'] ?? [];
        
        $lims_new_request_permissions = array_diff(
            array_keys($request->except('_token', 'role_id', 'credit_override', 'operation_permissions')),
            $lims_permissions
        );
        
        $lims_permissions = array_merge($lims_permissions, $lims_new_request_permissions);
        $lims_permissions = array_unique($lims_permissions);

        $role = Role::firstOrCreate(['id' => $request['role_id']]);

        foreach ($lims_permissions as $permission_name) {
            $permission = Permission::firstOrCreate(['name' => $permission_name]);
            
            if($permission_name === 'sales.override_credit' ? $request->boolean('credit_override') : ($request->has($permission_name) || in_array($permission_name, $operations, true))) {
                if(!$role->hasPermissionTo($permission_name)) {
                    $role->givePermissionTo($permission);
                }
            }
            else {
                if($permission) $role->revokePermissionTo($permission_name);
            }
        }

        $resolver = app(\App\Services\Platform\PermissionResolverService::class);
        $resolver->flushCacheForRole((int) $role->id);

        return redirect('role')->with('message', __('db.Permission updated successfully'));
    }

    public function permissionMatrix(Request $request)
    {
        abort_unless((int) (Auth::user()?->role_id ?? 99) <= 2, 403);
        $resolver = app(\App\Services\Platform\PermissionResolverService::class);
        $resolver->ensureCatalogPermissionsExist();

        $modules = $resolver->getModuleCatalog();
        $roles = Roles::where('is_active', true)->orderBy('id')->get();
        $selectedRoleId = (int) ($request->query('role_id') ?: ($roles->firstWhere('id', '>', 2)?->id ?? ($roles->first()?->id ?? 1)));
        $selectedRolePerms = $resolver->getRolePermissionsCollection($selectedRoleId)->pluck('name')->all();

        $staff = \App\Models\User::where('is_active', true)
            ->orderBy('name')
            ->get(['id', 'name', 'email', 'role_id', 'is_active']);
        $selectedUserId = (int) ($request->query('user_id') ?: ($staff->first()?->id ?? 0));
        $selectedUser = $selectedUserId ? \App\Models\User::find($selectedUserId) : null;
        $userOverrides = [];
        $userEffective = [];
        if ($selectedUser) {
            $userEffective = $resolver->effectivePermissionsForUser($selectedUser);
            $userOverrides = \Illuminate\Support\Facades\DB::table('user_permission_overrides as uo')
                ->join('permissions as p', 'p.id', '=', 'uo.permission_id')
                ->where('uo.user_id', $selectedUser->id)
                ->pluck('uo.effect', 'p.name')
                ->all();
        }
        $activeTab = $request->query('tab') === 'user' || $request->filled('user_id') ? 'user' : 'role';

        return view('backend.role.permission_matrix', compact(
            'modules',
            'roles',
            'selectedRoleId',
            'selectedRolePerms',
            'staff',
            'selectedUserId',
            'selectedUser',
            'userOverrides',
            'userEffective',
            'activeTab'
        ));
    }

    public function saveRoleMatrix(Request $request, int $roleId)
    {
        abort_unless((int) (Auth::user()?->role_id ?? 99) <= 2, 403);
        $resolver = app(\App\Services\Platform\PermissionResolverService::class);
        $permNames = (array) $request->input('permissions', []);
        $resolver->syncRolePermissions($roleId, $permNames);

        return redirect()
            ->route('permissions.matrix', ['tab' => 'role', 'role_id' => $roleId])
            ->with('message', 'Role read/write permissions updated and caches refreshed.');
    }

    public function saveUserMatrix(Request $request, int $userId)
    {
        abort_unless((int) (Auth::user()?->role_id ?? 99) <= 2, 403);
        $resolver = app(\App\Services\Platform\PermissionResolverService::class);
        $overrides = (array) $request->input('overrides', []);
        $companyId = $request->filled('company_id') ? (int) $request->input('company_id') : null;
        $resolver->syncUserOverrides($userId, $overrides, $companyId, (int) Auth::id());

        return redirect()
            ->route('permissions.matrix', ['tab' => 'user', 'user_id' => $userId])
            ->with('message', 'Staff permission overrides saved successfully.');
    }

    public function destroy($id)
    {
        if(!config('app.user_verified'))
            return redirect()->back()->with('not_permitted', __('db.This feature is disable for demo!'));
        $lims_role_data = Roles::findOrFail($id);
        $lims_role_data->is_active = false;
        $lims_role_data->save();
        return redirect('role')->with('not_permitted', __('db.Data deleted successfully'));
    }
}
