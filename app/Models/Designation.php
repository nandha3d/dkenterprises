<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class Designation extends Model
{
    use \App\Models\Concerns\ScopesCompanyQueries;

    use HasFactory;

    protected $fillable = [
        'company_id',
        'name',
        'is_active',
    ];

    protected $casts = [
        'is_active' => 'boolean',
    ];

    /**
     * A designation can have many employees.
     */
    public function employees()
    {
        return $this->hasMany(Employee::class, 'designation_id');
    }

    /**
     * Scope for only active designations.
     */
    public function scopeActive($query)
    {
        return $query->where('is_active', true);
    }

    public function isDriverDesignation(): bool
    {
        return str_contains(strtolower((string) $this->name), 'driver');
    }
}
