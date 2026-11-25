<?php

namespace App\Services\Platform;

use App\Models\Biller;
use App\Models\Department;
use App\Models\Designation;
use App\Models\Employee;
use App\Models\Shift;
use App\Models\User;
use App\Models\Warehouse;
use App\Support\StaffIdentityResolver;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\ValidationException;

/** Validate staff references before creating a global user or storing an uploaded portrait. */
final class EmployeeReferenceValidator
{
    public function validate(Request $request, ?Employee $existingEmployee = null): void
    {
        $context = $request->attributes->get(CompanyContext::class);
        abort_unless($context instanceof CompanyContext, 403);
        foreach (['warehouse_id' => Warehouse::class, 'biller_id' => Biller::class,
            'department_id' => Department::class, 'designation_id' => Designation::class, 'shift_id' => Shift::class] as $field => $model) {
            if (!$request->filled($field)) continue;
            if (!$model::query()->where('company_id', $context->companyId)->whereKey($request->input($field))->exists()) {
                throw ValidationException::withMessages([$field => 'Select an authorized company-owned record.']);
            }
        }
        if ($request->filled('warehouse_id')) app(BranchAccess::class)->assertWarehouse((int) $request->input('warehouse_id'), $context, null, true);
        if ($request->filled('user_id') && !DB::table('company_user')
            ->where('company_id', $context->companyId)->where('user_id', $request->input('user_id'))->exists()) {
            throw ValidationException::withMessages(['user_id' => 'Select a company member.']);
        }
        if ($request->filled('default_vehicle_id') && Schema::hasTable('water_tankers')) {
            $vehicleQuery = DB::table('water_tankers')->where('id', (int) $request->input('default_vehicle_id'));
            if (Schema::hasColumn('water_tankers', 'company_id')) {
                $vehicleQuery->where(function ($q) use ($context) {
                    $q->where('company_id', $context->companyId)->orWhereNull('company_id');
                });
            }
            if (!$vehicleQuery->exists()) {
                throw ValidationException::withMessages(['default_vehicle_id' => 'Select an authorized company-owned vehicle.']);
            }
        }

        $roleId = $request->filled('role_id')
            ? (int) $request->input('role_id')
            : ($existingEmployee?->role_id ? (int) $existingEmployee->role_id : null);
        $user = $request->filled('user_id')
            ? User::find((int) $request->input('user_id'))
            : $existingEmployee?->user;

        StaffIdentityResolver::validateDriverConfiguration($request->all(), $roleId, $user, $existingEmployee);
    }
}
