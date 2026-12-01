<?php

namespace App\Models;

use App\Models\Concerns\ScopesCompanyQueries;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

class Warehouse extends Model
{
    use ScopesCompanyQueries;

    protected $fillable = [
        'name',
        'phone',
        'email',
        'address',
        'is_active',
        'company_id',
        'branch_id',
        'is_shared',
    ];

    protected $casts = [
        'is_active' => 'boolean',
        'is_shared' => 'boolean',
    ];

    public function branches()
    {
        return $this->belongsToMany(CompanyBranch::class, 'branch_warehouse', 'warehouse_id', 'branch_id')
            ->withTimestamps();
    }

    /** Return explicit branch IDs linked in the branch_warehouse pivot table. */
    public function sharedBranchIds(): array
    {
        if (!Schema::hasTable('branch_warehouse')) {
            return [];
        }

        return DB::table('branch_warehouse')
            ->where('warehouse_id', $this->id)
            ->pluck('branch_id')
            ->map(fn ($id) => (int) $id)
            ->all();
    }

    /** Determine whether this warehouse can be used when operating inside the given branch. */
    public function isAccessibleInBranch(int $branchId): bool
    {
        if ((int) $this->branch_id === $branchId) {
            return true;
        }

        $linkedBranchIds = $this->sharedBranchIds();
        if (in_array($branchId, $linkedBranchIds, true)) {
            return true;
        }

        // Common warehouse: is_shared=true with no explicit branch restriction means all company branches.
        return (bool) ($this->is_shared ?? false) && empty($linkedBranchIds);
    }

    /** Scope query to active warehouses belonging to the branch or shared with it inside the company. */
    public function scopeAccessibleInBranch(Builder $query, int $companyId, int $branchId): Builder
    {
        $query->where('warehouses.company_id', $companyId);
        $hasSharedCol = Schema::hasColumn('warehouses', 'is_shared');
        $hasPivot = Schema::hasTable('branch_warehouse');

        if (!$hasSharedCol && !$hasPivot) {
            return $query->where('warehouses.branch_id', $branchId);
        }

        return $query->where(function (Builder $nested) use ($branchId, $hasSharedCol, $hasPivot) {
            $nested->where('warehouses.branch_id', $branchId);
            if ($hasPivot) {
                $nested->orWhereExists(function ($sub) use ($branchId) {
                    $sub->selectRaw('1')
                        ->from('branch_warehouse')
                        ->whereColumn('branch_warehouse.warehouse_id', 'warehouses.id')
                        ->where('branch_warehouse.branch_id', $branchId);
                });
            }
            if ($hasSharedCol) {
                $nested->orWhere(function (Builder $common) use ($hasPivot) {
                    $common->where('warehouses.is_shared', true);
                    if ($hasPivot) {
                        $common->whereNotExists(function ($sub) {
                            $sub->selectRaw('1')
                                ->from('branch_warehouse')
                                ->whereColumn('branch_warehouse.warehouse_id', 'warehouses.id');
                        });
                    }
                });
            }
        });
    }

    /**
     * Create or return the default warehouse for a branch while respecting sparse schema columns.
     */
    public static function createBranchDefault(int $companyId, int $branchId, array $overrides = []): self
    {
        $existing = static::withoutGlobalScope('request_company')
            ->where('company_id', $companyId)
            ->where('branch_id', $branchId)
            ->orderBy('id')
            ->first();
        if ($existing) {
            if (Schema::hasColumn('warehouses', 'is_active') && !$existing->is_active) {
                $existing->is_active = true;
                $existing->save();
            }
            return $existing;
        }

        $branch = Schema::hasTable('company_branches')
            ? DB::table('company_branches')->where('id', $branchId)->first()
            : null;
        $company = Schema::hasTable('companies')
            ? DB::table('companies')->where('id', $companyId)->first()
            : null;

        $branchName = trim((string) ($branch->name ?? ''));
        $name = trim((string) ($overrides['name'] ?? '')) ?: ($branchName !== '' ? "{$branchName} Warehouse" : "Branch {$branchId} Warehouse");

        $attrs = [
            'company_id' => $companyId,
            'branch_id' => $branchId,
            'name' => $name,
        ];
        if (Schema::hasColumn('warehouses', 'address')) {
            $attrs['address'] = trim((string) ($overrides['address'] ?? ''))
                ?: ($branch->address ?? $company->address ?? $branchName ?: 'Main Branch');
        }
        if (Schema::hasColumn('warehouses', 'phone')) {
            $attrs['phone'] = trim((string) ($overrides['phone'] ?? ''))
                ?: ($branch->phone ?? $company->phone ?? '0000000000');
        }
        if (Schema::hasColumn('warehouses', 'email')) {
            $attrs['email'] = trim((string) ($overrides['email'] ?? ''))
                ?: ($branch->email ?? $company->email ?? null);
        }
        if (Schema::hasColumn('warehouses', 'is_active')) {
            $attrs['is_active'] = true;
        }
        if (Schema::hasColumn('warehouses', 'is_shared')) {
            $attrs['is_shared'] = filter_var($overrides['is_shared'] ?? false, FILTER_VALIDATE_BOOLEAN);
        }

        return static::forceCreate($attrs);
    }

    public function product()
    {
    	return $this->hasMany('App\Models\Product');

    }

    public function products()
    {
        return $this->belongsToMany(Product::class)->withPivot('qty');
    }

    public function printers()
    {
        return $this->hasMany(Printer::class, 'warehouse_id');
    }

    /**
     * Deactivate warehouse and delete related printers
     */
    public function deactivate()
    {
        // set warehouse inactive
        $this->is_active = false;
        $this->save();
        // HARD delete related printers
        $this->printers()->delete();
    }
}
