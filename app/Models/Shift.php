<?php

namespace App\Models;

use Carbon\Carbon;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class Shift extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;

    use HasFactory;
    protected $table = 'shifts';
    protected $fillable = [
        'company_id',
        'name',
        'start_time',
        'end_time',
        'grace_in',
        'grace_out',
        'total_hours',
        'is_active',
    ];

    protected $casts = [
        'grace_in' => 'integer',
        'grace_out' => 'integer',
        'total_hours' => 'float',
        'is_active' => 'boolean',
    ];

    /**
     * A shift can have many employees.
     */
    public function employees()
    {
        return $this->hasMany(Employee::class, 'shift_id');
    }

    /**
     * Effective working hours expected for this shift.
     */
    public function expectedHours(): float
    {
        if (!empty($this->total_hours) && (float) $this->total_hours > 0) {
            return round((float) $this->total_hours, 2);
        }

        if (!empty($this->start_time) && !empty($this->end_time)) {
            try {
                $start = Carbon::parse('2026-01-01 ' . $this->start_time);
                $end = Carbon::parse('2026-01-01 ' . $this->end_time);
                if ($end->lessThanOrEqualTo($start)) {
                    $end->addDay();
                }
                $hours = round($start->diffInMinutes($end) / 60, 2);
                if ($hours > 0) {
                    return $hours;
                }
            } catch (\Throwable $e) {
            }
        }

        return 8.0;
    }
}
