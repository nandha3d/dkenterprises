<?php

namespace App\Models;

use App\Models\Concerns\ScopesBranchQueries;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class Table extends Model
{
    use HasFactory, ScopesBranchQueries;

    protected $fillable = ['branch_id', 'name', 'number_of_person', 'description', 'floor_id', 'is_active'];
}
