<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class CompanyBranch extends Model
{
    protected $fillable = [
        'company_id', 'code', 'name', 'branch_type', 'address', 'phone', 'email',
        'latitude', 'longitude', 'radius_meters', 'geofence_enabled', 'geofence_strict_mode', 'is_active',
    ];

    protected $casts = [
        'is_active' => 'boolean',
        'geofence_enabled' => 'boolean',
        'geofence_strict_mode' => 'boolean',
        'latitude' => 'float',
        'longitude' => 'float',
        'radius_meters' => 'integer',
    ];

    public function company(): BelongsTo
    {
        return $this->belongsTo(Company::class);
    }
}
