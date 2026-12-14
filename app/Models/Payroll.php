<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Payroll extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;
    use \App\Models\Concerns\ValidatesCompanyReferences;

    protected function companyReferences(): array
    {
        return ['employee_id' => 'employees', 'account_id' => 'accounts'];
    }

    public function setAccountIdAttribute($value): void
    {
        // Legacy draft/cash payrolls use zero to mean no settlement account.
        $this->attributes['account_id'] = ($value === 0 || $value === '0') ? null : $value;
    }


    protected $fillable = [
        "reference_no", "company_id", "branch_id", "employee_id", "account_id", "user_id",
        "amount", "paying_method", "note", "created_at",
        "status", "amount_array", "month",
        "period_start", "period_end", "basic_salary",
        "present_days", "half_days", "absent_days", "paid_leave_days", "unpaid_leave_days", "holiday_days",
        "late_count", "overtime_hours", "overtime_amount", "trip_allowance_amount", "commission_amount",
        "gross_salary", "advance_deduction", "shortage_deduction", "attendance_deduction",
        "total_deductions", "net_payable", "journal_entry_id", "expense_id", "breakdown_json"
    ];

    protected $casts = [
        'amount_array' => 'array',
        'breakdown_json' => 'array',
        'basic_salary' => 'float',
        'present_days' => 'float',
        'half_days' => 'float',
        'absent_days' => 'float',
        'paid_leave_days' => 'float',
        'unpaid_leave_days' => 'float',
        'holiday_days' => 'float',
        'late_count' => 'integer',
        'overtime_hours' => 'float',
        'overtime_amount' => 'float',
        'trip_allowance_amount' => 'float',
        'commission_amount' => 'float',
        'gross_salary' => 'float',
        'advance_deduction' => 'float',
        'shortage_deduction' => 'float',
        'attendance_deduction' => 'float',
        'total_deductions' => 'float',
        'net_payable' => 'float',
        'amount' => 'float',
        'period_start' => 'date:Y-m-d',
        'period_end' => 'date:Y-m-d',
    ];

    public function employee()
    {
        return $this->belongsTo('App\Models\Employee');
    }

    public function journalEntry()
    {
        return $this->belongsTo(\App\Models\JournalEntry::class, 'journal_entry_id');
    }

    public function expense()
    {
        return $this->belongsTo(\App\Models\Expense::class, 'expense_id');
    }

    public function account()
    {
        return $this->belongsTo(\App\Models\Account::class, 'account_id');
    }

    public function company()
    {
        return $this->belongsTo(Company::class);
    }
}
