<?php

namespace App\Models;

use App\Models\Concerns\ScopesCompanyQueries;
use Illuminate\Database\Eloquent\Model;

class ExpenseCategory extends Model
{
    use ScopesCompanyQueries;

    protected $fillable =[
        "company_id", "branch_id", "code", "name", "is_active"
    ];

    public function expense() {
    	return $this->hasMany('App\Models\Expense');
    }
}
