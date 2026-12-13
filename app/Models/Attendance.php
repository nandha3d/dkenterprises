<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Attendance extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;
    use \App\Models\Concerns\ValidatesCompanyReferences;

    protected function companyReferences(): array
    {
        return ['employee_id' => 'employees'];
    }


    protected $fillable = [
        "company_id", "branch_id", "date", "employee_id", "user_id", "marked_by_user_id",
        "checkin", "checkout", "status", "attendance_status",
        "source", "is_late", "is_early_leave", "late_minutes", "worked_minutes",
        "latitude", "longitude", "within_geofence", "auto_geofence_checkin", "distance_meters",
        "geofence_zone_name", "checkout_latitude", "checkout_longitude",
        "checkout_distance_meters", "checkout_within_geofence", "auto_geofence_checkout",
        "geofence_exit_detected_at", "is_mock_gps", "note"
    ];

    protected $casts = [
        'branch_id' => 'integer',
        'marked_by_user_id' => 'integer',
        'is_late' => 'boolean',
        'is_early_leave' => 'boolean',
        'within_geofence' => 'boolean',
        'auto_geofence_checkin' => 'boolean',
        'checkout_within_geofence' => 'boolean',
        'auto_geofence_checkout' => 'boolean',
        'geofence_exit_detected_at' => 'datetime',
        'is_mock_gps' => 'boolean',
        'late_minutes' => 'integer',
        'worked_minutes' => 'integer',
        'latitude' => 'float',
        'longitude' => 'float',
        'distance_meters' => 'float',
        'checkout_latitude' => 'float',
        'checkout_longitude' => 'float',
        'checkout_distance_meters' => 'float',
        'date' => 'date:Y-m-d',
    ];

    public function employee()
    {
        return $this->belongsTo(Employee::class);
    }

    public function user()
    {
        return $this->belongsTo(User::class);
    }

    public function company()
    {
        return $this->belongsTo(Company::class);
    }
}
