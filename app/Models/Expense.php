<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\SoftDeletes;

class Expense extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;
    use SoftDeletes;

    protected $fillable = [
        "company_id", "branch_id", "reference_no", "expense_category_id", "warehouse_id", "account_id",
        "user_id", "cash_register_id", "employee_id", "type",
        "entry_type", "company_tag", "payment_account", "payment_mode", "vehicle_or_staff_tag", "bill_no", "entry_date",
        "amount", "qty", "unit", "unit_id", "unit_price", "note", "document", "deleted_by", "created_at",
    ];

    protected $casts = [
        'amount' => 'float',
        'qty' => 'float',
        'unit_price' => 'float',
    ];

    public function unitRef()
    {
        return $this->belongsTo(Unit::class, 'unit_id');
    }


    public function warehouse()
    {
    	return $this->belongsTo('App\Models\Warehouse');
    }

    public function expenseCategory() {
    	return $this->belongsTo('App\Models\ExpenseCategory');
    }

    public function employee()
    {
        return $this->belongsTo('App\Models\Employee');
    }

}
