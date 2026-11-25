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
        "company_id", "date", "employee_id", "user_id",
        "checkin", "checkout", "status", "attendance_status",
        "source", "is_late", "is_early_leave", "late_minutes", "worked_minutes",
        "latitude", "longitude", "within_geofence", "note"
    ];

    protected $casts = [
        'is_late' => 'boolean',
        'is_early_leave' => 'boolean',
        'within_geofence' => 'boolean',
        'late_minutes' => 'integer',
        'worked_minutes' => 'integer',
        'latitude' => 'float',
        'longitude' => 'float',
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
