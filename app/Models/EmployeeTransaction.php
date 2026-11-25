<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class EmployeeTransaction extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;
    use \App\Models\Concerns\ValidatesCompanyReferences;

    protected function companyReferences(): array
    {
        return ['employee_id' => 'employees'];
    }

    use HasFactory;

    protected $fillable = [
        'company_id',
        'employee_id',
        'date',
        'amount',
        'type',
        'category',
        'reference_type',
        'reference_id',
        'payroll_id',
        'is_settled',
        'description',
        'created_by',
    ];

    protected $casts = [
        'amount' => 'float',
        'is_settled' => 'boolean',
        'date' => 'date:Y-m-d',
    ];

    // Relation with Employee
    public function employee()
    {
        return $this->belongsTo(Employee::class);
    }

    // Relation with User (created_by)
    public function creator()
    {
        return $this->belongsTo(User::class, 'created_by');
    }

    public function payroll()
    {
        return $this->belongsTo(Payroll::class, 'payroll_id');
    }

    public function isDeduction(): bool
    {
        $type = strtolower(trim((string) $this->type));
        $category = strtolower(trim((string) ($this->category ?? '')));
        if (in_array($type, ['debit', 'advance', 'loan', 'shortage', 'deduction', 'cash_shortage'], true)) {
            return true;
        }
        return in_array($category, ['advance', 'loan', 'cash_shortage', 'shortage', 'deduction'], true) && $type !== 'credit';
    }
}
