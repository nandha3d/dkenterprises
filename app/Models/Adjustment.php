<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Adjustment extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;

    protected $fillable =[
        "company_id",
        "branch_id",
        "reference_no", 
        "warehouse_id", 
        "document", 
        "total_qty", 
        "item",
        "note"
    ];

    public function warehouse()
    {
        return $this->belongsTo(Warehouse::class);
    }
}
