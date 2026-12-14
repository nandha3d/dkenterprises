<?php

namespace App\Models;

use App\Support\StaffIdentityResolver;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;

class Employee extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;
    use \App\Models\Concerns\ValidatesCompanyReferences;

    protected function companyReferences(): array
    {
        return ['department_id' => 'departments', 'designation_id' => 'designations', 'shift_id' => 'shifts',
            'warehouse_id' => 'warehouses', 'biller_id' => 'billers'];
    }

    protected $fillable = [
        "company_id",
        "branch_id",
        "name",
        "image",
        "department_id",
        "warehouse_id",
        "biller_id",
        "designation_id",
        "shift_id",
        "role_id",
        "basic_salary",
        "email",
        "phone_number",
        "user_id",
        "staff_id",
        "address",
        "city",
        "country",
        "is_active",
        "is_sale_agent",
        "sale_commission_percent",
        "sales_target",
        "assigned_vehicle_type",
        "license_number",
        "license_expiry_date",
        "default_vehicle_id",
        "driver_allowance_rate",
        "driver_allowance_type",
    ];

    protected $casts = [
        'sales_target' => 'array',
        'is_active' => 'boolean',
        'is_sale_agent' => 'boolean',
        'basic_salary' => 'float',
        'driver_allowance_rate' => 'float',
        'license_expiry_date' => 'date:Y-m-d',
    ];

    public function payroll()
    {
        return $this->hasMany('App\Models\Payroll');
    }

    public function user()
    {
        return $this->belongsTo(User::class);
    }

    public function shift()
    {
        return $this->belongsTo(Shift::class);
    }

    public function designation()
    {
        return $this->belongsTo(Designation::class);
    }

    public function department()
    {
        return $this->belongsTo(Department::class);
    }

    public function role()
    {
        return $this->belongsTo(Roles::class, 'role_id');
    }

    public function warehouse()
    {
        return $this->belongsTo(Warehouse::class);
    }

    public function biller()
    {
        return $this->belongsTo(Biller::class);
    }

    public function defaultVehicle()
    {
        return $this->belongsTo(WaterTanker::class, 'default_vehicle_id');
    }

    public function attendances()
    {
        return $this->hasMany(Attendance::class);
    }

    public function leaves()
    {
        return $this->hasMany(Leave::class);
    }

    public function overtimes()
    {
        return $this->hasMany(Overtime::class);
    }

    public function transactions()
    {
        return $this->hasMany(EmployeeTransaction::class);
    }

    public function hasDriverRole(): bool
    {
        return StaffIdentityResolver::hasDriverRole($this->user, $this->role_id ? (int) $this->role_id : null);
    }

    public function isDriver(): bool
    {
        return StaffIdentityResolver::isDriverUserOrEmployee($this->user, $this);
    }

    public function scopeDrivers(Builder $query): Builder
    {
        $driverRoleIds = \Illuminate\Support\Facades\Schema::hasTable('roles')
            ? \Illuminate\Support\Facades\DB::table('roles')
                ->whereRaw("LOWER(name) LIKE '%driver%'")
                ->pluck('id')
                ->all()
            : [];

        return $query->where('is_active', true)->where(function (Builder $q) use ($driverRoleIds) {
            if (!empty($driverRoleIds) && \Illuminate\Support\Facades\Schema::hasColumn('employees', 'role_id')) {
                $q->whereIn('role_id', $driverRoleIds);
            }
            if (!empty($driverRoleIds)) {
                $q->orWhereHas('user', fn (Builder $u) => $u->whereIn('role_id', $driverRoleIds));
            }
            if (\Illuminate\Support\Facades\Schema::hasColumn('employees', 'assigned_vehicle_type')) {
                $q->orWhereNotNull('assigned_vehicle_type');
            }
            $q->orWhereHas('designation', fn (Builder $d) => $d->whereRaw("LOWER(name) LIKE '%driver%'"));
        });
    }
}
