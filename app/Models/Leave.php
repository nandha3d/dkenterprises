<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Leave extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;
    use \App\Models\Concerns\ValidatesCompanyReferences;

    protected function companyReferences(): array
    {
        return ['employee_id' => 'employees', 'leave_types' => 'leave_types'];
    }

    protected $table = 'leaves';
    protected $fillable = [
        'company_id',
        'branch_id',
        'employee_id',
        'leave_types',
        'start_date',
        'end_date',
        'days',
        'status',
        'approver_id'
    ];

    public function employee()
    {
        return $this->belongsTo(Employee::class);
    }

    public function leaveType()
    {
        return $this->belongsTo(LeaveType::class, 'leave_types');
    }

    public function approver()
    {
        return $this->belongsTo(User::class, 'approver_id');
    }

    public function isApproved(): bool
    {
        return in_array(strtolower(trim((string) $this->status)), ['approved', '1'], true);
    }

    public function isPaid(): bool
    {
        $type = $this->leaveType;
        if (!$type) {
            return false;
        }
        if ((bool) $type->encashable) {
            return true;
        }
        $nameLower = strtolower(trim((string) $type->name));
        return !str_contains($nameLower, 'unpaid') && !str_contains($nameLower, 'lop') && !str_contains($nameLower, 'loss of pay');
    }
}
