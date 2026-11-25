<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Department extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;

    protected $fillable = [
        "company_id", "name", "is_active"
    ];

    protected $casts = [
        'is_active' => 'boolean',
    ];

    public function employees()
    {
        return $this->hasMany(Employee::class, 'department_id');
    }
}

