<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;

class WaterTanker extends Model
{
    const TYPE_TRUCK = 'truck';
    const TYPE_AUTO = 'auto';
    const TYPE_TANKER = 'tanker';
    const TYPE_CAN_VEHICLE = 'can_vehicle';

    const UNLOAD_FULL_ONLY = 'full_load_only';
    const UNLOAD_COMPARTMENT_PARTIAL = 'compartment_partial';
    const UNLOAD_CUSTOM_PARTIAL = 'custom_partial';

    const BILLING_SEGMENT = 'segment';
    const BILLING_FULL_LOAD = 'full_load';
    const BILLING_VOLUME_KL = 'volume_kl';

    protected $fillable = [
        'company_id',
        'vehicle_type',
        'vehicle_number',
        'model_type',
        'vehicle_variant',
        'capacity_kl',
        'capacity_liters',
        'capacity_value',
        'capacity_unit',
        'supported_capacities_json',
        'has_compartments',
        'compartment_notes',
        'default_product_id',
        'unload_mode',
        'billing_mode',
        'compartment_count',
        'compartments_json',
        'rate_per_kl',
        'full_load_rate',
        'allow_custom_qty_override',
        'is_outsourced',
        'vendor_name',
        'vendor_phone',
        'driver_name',
        'driver_phone',
        'driver_user_id',
        'driver_employee_id',
        'default_route_id',
        'gps_tracker_id',
        'fuel_type',
        'availability_status',
        'notes',
        'is_active',
    ];

    protected $casts = [
        'is_active' => 'boolean',
        'is_outsourced' => 'boolean',
        'has_compartments' => 'boolean',
        'allow_custom_qty_override' => 'boolean',
        'compartment_count' => 'integer',
        'capacity_kl' => 'float',
        'capacity_liters' => 'float',
        'capacity_value' => 'float',
        'rate_per_kl' => 'float',
        'full_load_rate' => 'float',
        'supported_capacities_json' => 'array',
        'compartments_json' => 'array',
    ];

    public function defaultProduct()
    {
        return $this->belongsTo(Product::class, 'default_product_id');
    }

    public function trips()
    {
        return $this->hasMany(WaterTankerTrip::class, 'tanker_id');
    }

    public function company()
    {
        return $this->belongsTo(Company::class);
    }

    public function driverUser()
    {
        return $this->belongsTo(User::class, 'driver_user_id');
    }

    public function driverEmployee()
    {
        return $this->belongsTo(Employee::class, 'driver_employee_id');
    }

    public function scopeAvailable(Builder $query): Builder
    {
        return $query->where('is_active', true)
            ->where(function (Builder $q) {
                $q->whereNull('availability_status')
                  ->orWhere('availability_status', 'available');
            });
    }

    public function scopeTrucks(Builder $query): Builder
    {
        return $query->where('vehicle_type', self::TYPE_TRUCK);
    }

    public function scopeAutos(Builder $query): Builder
    {
        return $query->where('vehicle_type', self::TYPE_AUTO);
    }

    public function scopeTankers(Builder $query): Builder
    {
        return $query->where('vehicle_type', self::TYPE_TANKER);
    }

    public function scopeCanVehicles(Builder $query): Builder
    {
        return $query->where('vehicle_type', self::TYPE_CAN_VEHICLE);
    }
}
