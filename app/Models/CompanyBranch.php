<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class CompanyBranch extends Model
{
    protected $fillable = [
        'company_id', 'code', 'name', 'branch_type', 'address', 'phone', 'email',
        'latitude', 'longitude', 'radius_meters', 'geofence_enabled', 'geofence_strict_mode',
        'auto_geofence_checkin', 'auto_geofence_checkout', 'geofence_exit_dwell_minutes', 'is_active',
        'pos_colors_json',
    ];

    protected $casts = [
        'is_active' => 'boolean',
        'pos_colors_json' => 'array',
        'geofence_enabled' => 'boolean',
        'geofence_strict_mode' => 'boolean',
        'auto_geofence_checkin' => 'boolean',
        'auto_geofence_checkout' => 'boolean',
        'geofence_exit_dwell_minutes' => 'integer',
        'latitude' => 'float',
        'longitude' => 'float',
        'radius_meters' => 'integer',
    ];

    public function company(): BelongsTo
    {
        return $this->belongsTo(Company::class);
    }
}
