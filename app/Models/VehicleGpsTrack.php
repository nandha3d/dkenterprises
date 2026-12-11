<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class VehicleGpsTrack extends Model
{
    protected $table = 'vehicle_gps_tracks';

    protected $fillable = [
        'company_id',
        'vehicle_type',
        'vehicle_id',
        'vehicle_number',
        'route_name',
        'driver_user_id',
        'driver_name',
        'trip_id',
        'recorded_at',
        'track_date',
        'latitude',
        'longitude',
        'speed_kmh',
        'heading_deg',
        'accuracy_meters',
        'odometer_km',
        'distance_from_prev_meters',
        'movement_state',
        'gps_enabled',
        'background_gps_enabled',
        'is_mocked',
        'battery_level',
        'customer_id',
        'customer_name',
        'source',
    ];

    protected $casts = [
        'company_id' => 'integer',
        'vehicle_id' => 'integer',
        'driver_user_id' => 'integer',
        'trip_id' => 'integer',
        'recorded_at' => 'datetime',
        'track_date' => 'date:Y-m-d',
        'latitude' => 'float',
        'longitude' => 'float',
        'speed_kmh' => 'float',
        'heading_deg' => 'float',
        'accuracy_meters' => 'float',
        'odometer_km' => 'float',
        'distance_from_prev_meters' => 'float',
        'gps_enabled' => 'boolean',
        'background_gps_enabled' => 'boolean',
        'is_mocked' => 'boolean',
        'battery_level' => 'integer',
        'customer_id' => 'integer',
    ];
}
