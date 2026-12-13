<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class CompanyAttendanceDelegate extends Model
{
    protected $table = 'company_attendance_delegates';

    protected $fillable = [
        'company_id',
        'branch_id',
        'user_id',
        'can_mark_all',
        'assigned_by',
    ];

    protected $casts = [
        'company_id' => 'integer',
        'branch_id' => 'integer',
        'user_id' => 'integer',
        'can_mark_all' => 'boolean',
        'assigned_by' => 'integer',
    ];

    public function company(): BelongsTo
    {
        return $this->belongsTo(Company::class);
    }

    public function branch(): BelongsTo
    {
        return $this->belongsTo(CompanyBranch::class, 'branch_id');
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }
}
