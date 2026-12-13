<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class WaterCanPlantIntake extends Model
{
    use HasFactory;

    protected $table = 'water_can_plant_intakes';

    protected $fillable = [
        'company_id',
        'branch_id',
        'route_id',
        'vehicle_id',
        'vehicle_no',
        'driver_id',
        'plant_name',
        'load_sequence',
        'cans_loaded',
        'can_size',
        'empty_cans_handed_over',
        'damaged_cans',
        'total_items_loaded',
        'items_json',
        'purchase_rate_per_can',
        'slip_number',
        'slip_photo',
        'odometer_km',
        'latitude',
        'longitude',
        'intake_time',
        'notes',
    ];

    protected $casts = [
        'company_id' => 'integer',
        'branch_id' => 'integer',
        'vehicle_id' => 'integer',
        'load_sequence' => 'integer',
        'cans_loaded' => 'integer',
        'empty_cans_handed_over' => 'integer',
        'damaged_cans' => 'integer',
        'total_items_loaded' => 'integer',
        'items_json' => 'array',
        'purchase_rate_per_can' => 'decimal:2',
        'odometer_km' => 'integer',
        'latitude' => 'decimal:7',
        'longitude' => 'decimal:7',
        'intake_time' => 'datetime',
    ];

    public function route()
    {
        return $this->belongsTo(WaterCanRoute::class, 'route_id');
    }

    public function driver()
    {
        return $this->belongsTo(User::class, 'driver_id');
    }
}
