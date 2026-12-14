<?php

namespace App\Services\Platform;

use App\Services\ERP\CompanyWriteGuard;
use App\Support\Database\SchemaCache;
use Illuminate\Database\Query\Builder;
use Illuminate\Support\Facades\DB;

/** Legacy lists and reports may aggregate authorized branches; writes keep their selected-branch policy. */
class BranchAccess
{
    public const BRANCH_OWNED_TABLES = [
        'products', 'categories', 'customers', 'suppliers', 'expense_categories',
        'expenses', 'incomes', 'quotations', 'adjustments', 'stock_counts',
        'employees', 'attendances', 'leaves', 'payrolls', 'overtimes',
        'accounts', 'billers', 'tables', 'cafe_raw_materials', 'cafe_cash_drawers',
        'sales', 'purchases', 'returns', 'return_purchases', 'sale_drafts', 'sales_orders',
        'delivery_challans', 'goods_received_notes', 'damage_stocks', 'exchanges',
        'production_orders', 'projects', 'project_installations', 'stock_movements',
        'water_can_deliveries', 'water_tanker_trips', 'water_can_routes',
        'water_can_driver_surrenders', 'water_can_plant_intakes', 'water_can_spot_audits',
    ];

    public const MASTER_JOIN_LOOKUP_TABLES = [
        'products', 'categories', 'customers', 'suppliers', 'accounts', 'billers',
    ];

    public const TRANSACTIONAL_BASE_TABLES = [
        'sales', 'product_sales', 'purchases', 'product_purchases', 'payments',
        'returns', 'product_returns', 'return_purchases', 'purchase_product_return',
        'transfers', 'product_transfer', 'adjustments', 'product_adjustments',
        'deliveries', 'packing_slips',
    ];

    private const WAREHOUSE_COLUMNS = [
        'sales' => ['warehouse_id'], 'purchases' => ['warehouse_id'],
        'returns' => ['warehouse_id'], 'return_purchases' => ['warehouse_id'],
        'adjustments' => ['warehouse_id'], 'stock_counts' => ['warehouse_id'],
        'product_warehouse' => ['warehouse_id'], 'cash_registers' => ['warehouse_id'],
        'quotations' => ['warehouse_id'], 'expenses' => ['warehouse_id'], 'incomes' => ['warehouse_id'],
        'damage_stocks' => ['warehouse_id'], 'exchanges' => ['warehouse_id'], 'employees' => ['warehouse_id'],
        'productions' => ['warehouse_id'], 'transfers' => ['from_warehouse_id', 'to_warehouse_id'],
        'goods_received_notes' => ['warehouse_id'], 'delivery_challans' => ['warehouse_id'],
    ];

    private const PARENTS = [
        'product_sales' => ['sales', 'sale_id'],
        'product_purchases' => ['purchases', 'purchase_id'],
        'product_returns' => ['returns', 'return_id'],
        'purchase_product_return' => ['return_purchases', 'return_id'],
        'product_transfer' => ['transfers', 'transfer_id'],
        'product_adjustments' => ['adjustments', 'adjustment_id'],
        'deliveries' => ['sales', 'sale_id'], 'packing_slips' => ['sales', 'sale_id'],
        'packing_slip_products' => ['packing_slips', 'packing_slip_id'],
    ];

    private const PAYMENT_PARENTS = ['sales' => 'sale_id', 'purchases' => 'purchase_id', 'cash_registers' => 'cash_register_id'];

    /** @var array<string, list<int>> "company:actor" => branch ids; the scoping asks this on almost every query */
    private array $authorized = [];

    /** Branch access changed (a write to company_user, company_branches or company_user_branches). */
    public function forget(): void
    {
        $this->authorized = [];
    }

    public function authorizedBranchIds(CompanyContext $context, ?int $actorId = null): array
    {
        $actorId ??= auth()->id();
        if (!$actorId) {
            return [];
        }
        $key = $context->companyId.':'.$actorId;
        if (array_key_exists($key, $this->authorized)) {
            return $this->authorized[$key];
        }
        $query = DB::table('company_user_branches as access')
            ->join('company_branches as branch', 'branch.id', '=', 'access.branch_id')
            ->join('company_user as member', function ($join) {
                $join->on('member.company_id', '=', 'access.company_id')->on('member.user_id', '=', 'access.user_id');
            })
            ->where('access.company_id', $context->companyId)->where('access.user_id', $actorId)
            ->where('branch.company_id', $context->companyId)->where('branch.is_active', true);
        if ($query instanceof \App\Support\Database\CompanyScopedBuilder) {
            $query->withoutCompanyScope();
        }
        return $this->authorized[$key] = $query->pluck('branch.id')->map(fn ($id) => (int) $id)->all();
    }

    public function activeBranchIds(CompanyContext $context, ?int $actorId = null): array
    {
        $actorId ??= auth()->id();
        if (!$actorId) {
            return [$context->branchId];
        }
        $authorized = $this->authorizedBranchIds($context, $actorId);
        if (!in_array($context->branchId, $authorized, true)) {
            return [];
        }
        if (app()->bound('request') && request()->query('branch_scope') === 'all') {
            return $authorized;
        }

        return [$context->branchId];
    }

    public function assertWarehouse(int $warehouseId, CompanyContext $context, ?int $actorId = null, bool $selectedOnly = false): void
    {
        $actorId ??= auth()->id();
        app(CompanyContextResolver::class)->forActor($context, $actorId);
        app(CompanyWriteGuard::class)->warehouse($warehouseId, $context, $actorId, $selectedOnly);
    }

    public function scope(Builder $query, string $table, string $alias, CompanyContext $context, bool $isJoin = false, ?string $baseTable = null): void
    {
        $needsDirectBranch = in_array($table, self::BRANCH_OWNED_TABLES, true);
        $needsWarehouseBranch = $table === 'warehouses' || isset(self::WAREHOUSE_COLUMNS[$table]);
        if (!$needsDirectBranch && !$needsWarehouseBranch && !isset(self::PARENTS[$table]) && $table !== 'payments') {
            return;
        }
        $cache = app(SchemaCache::class);
        $connection = $query->getConnection();
        $has = fn (string $table, string $column) => $cache->hasColumn($connection, $table, $column);
        $branchIds = null;
        if ($needsDirectBranch || $needsWarehouseBranch) {
            $isTransferWarehouse = in_array($table, ['warehouses', 'product_warehouse'], true)
                && app()->bound('request')
                && request()->is('api/v1/inventory/transfer*', 'transfers*');
            $branchIds = ($table === 'transfers' || $isTransferWarehouse)
                ? $this->authorizedBranchIds($context)
                : $this->activeBranchIds($context);
        }

        if (in_array($table, self::BRANCH_OWNED_TABLES, true) && $has($table, 'branch_id')) {
            $skipLookupJoin = $isJoin
                && $baseTable !== null
                && in_array($table, self::MASTER_JOIN_LOOKUP_TABLES, true)
                && in_array($baseTable, self::TRANSACTIONAL_BASE_TABLES, true);
            if (!$skipLookupJoin) {
                if ($branchIds === []) {
                    $query->whereRaw('1 = 0');
                } else {
                    $whCols = self::WAREHOUSE_COLUMNS[$table] ?? [];
                    if (count($whCols) === 1 && $has($table, $whCols[0])) {
                        $whCol = $whCols[0];
                        $query->where(function ($nested) use ($alias, $branchIds, $whCol, $query, $context) {
                            $nested->whereIntegerInRaw($alias.'.branch_id', $branchIds)
                                ->orWhere(function ($legacy) use ($alias, $whCol, $query, $context, $branchIds) {
                                    $legacy->whereNull($alias.'.branch_id')
                                        ->whereIn($alias.'.'.$whCol, $this->warehouses($query, $context, $branchIds));
                                });
                        });
                    } else {
                        $query->whereIntegerInRaw($alias.'.branch_id', $branchIds);
                    }
                }
            }
        }

        if ($table === 'warehouses' && $has($table, 'branch_id')) {
            $hasSharedCol = $has($table, 'is_shared');
            $hasPivot = $cache->hasTable($connection, 'branch_warehouse');
            if ($branchIds === []) {
                $query->whereRaw('1 = 0');
            } elseif (!$hasSharedCol && !$hasPivot) {
                $query->whereIntegerInRaw($alias.'.branch_id', $branchIds);
            } else {
                $query->where(function ($nested) use ($alias, $branchIds, $hasSharedCol, $hasPivot) {
                    $nested->whereIntegerInRaw($alias.'.branch_id', $branchIds);
                    if ($hasPivot && !empty($branchIds)) {
                        $nested->orWhereExists(function ($sub) use ($alias, $branchIds) {
                            $sub->selectRaw('1')
                                ->from('branch_warehouse')
                                ->whereColumn('branch_warehouse.warehouse_id', $alias.'.id')
                                ->whereIntegerInRaw('branch_warehouse.branch_id', $branchIds);
                        });
                    }
                    if ($hasSharedCol) {
                        $nested->orWhere(function ($common) use ($alias, $hasPivot) {
                            $common->whereRaw($common->getGrammar()->wrap($alias.'.is_shared').' = 1');
                            if ($hasPivot) {
                                $common->whereNotExists(function ($sub) use ($alias) {
                                    $sub->selectRaw('1')
                                        ->from('branch_warehouse')
                                        ->whereColumn('branch_warehouse.warehouse_id', $alias.'.id');
                                });
                            }
                        });
                    }
                });
            }
        }
        foreach (self::WAREHOUSE_COLUMNS[$table] ?? [] as $column) {
            if (!$has($table, $column)) {
                continue;
            }
            $query->where(function ($nested) use ($query, $column, $alias, $context, $table, $has, $branchIds) {
                if (in_array($table, ['expenses', 'incomes', 'employees'], true) && !$has($table, 'branch_id')) {
                    // Sparse schemas without branch_id treat null warehouse as company-wide fallback.
                    $nested->whereNull($alias.'.'.$column)->orWhereIn($alias.'.'.$column, $this->warehouses($query, $context, $branchIds));
                } elseif (in_array($table, ['expenses', 'incomes', 'employees'], true) && $has($table, 'branch_id')) {
                    // branch_id already isolates records strictly to the active branch; allow nullable warehouse_id within that branch.
                    $nested->whereNull($alias.'.'.$column)->orWhereIn($alias.'.'.$column, $this->warehouses($query, $context, $branchIds));
                } else {
                    $nested->whereIn($alias.'.'.$column, $this->warehouses($query, $context, $branchIds));
                }
            });
        }
        if (isset(self::PARENTS[$table])) {
            [$parent, $column] = self::PARENTS[$table];
            if ($has($table, $column)) {
                $parents = $this->plain($query)->from($parent)->select($parent.'.id');
                if ($has($parent, 'company_id')) {
                    $parents->whereRaw($parents->getGrammar()->wrap($parent.'.company_id').' = '.(int) $context->companyId);
                }
                $this->scope($parents, $parent, $parent, $context);
                $query->whereIn($alias.'.'.$column, $parents);
            }
        }
        if ($table === 'payments') {
            foreach (self::PAYMENT_PARENTS as $parent => $column) {
                if (!$has($table, $column) || !$cache->hasTable($connection, $parent)) continue;
                $query->where(function ($nested) use ($query, $context, $alias, $has, $parent, $column) {
                    $parents = $this->plain($query)->from($parent)->select($parent.'.id');
                    if ($has($parent, 'company_id')) {
                        $parents->whereRaw($parents->getGrammar()->wrap($parent.'.company_id').' = '.(int) $context->companyId);
                    }
                    $this->scope($parents, $parent, $parent, $context);
                    // Legacy zero is an unassigned reference, as in Payment::visibleIn.
                    $nested->whereNull($alias.'.'.$column)
                        ->orWhereRaw($nested->getGrammar()->wrap($alias.'.'.$column).' = 0')
                        ->orWhereIn($alias.'.'.$column, $parents);
                });
            }
        }
    }

    public function validateReferences(string $table, array $attributes, CompanyContext $context): void
    {
        if (in_array($table, self::BRANCH_OWNED_TABLES, true)
            && array_key_exists('branch_id', $attributes)
            && $attributes['branch_id'] !== null
            && (int) $attributes['branch_id'] !== $context->branchId) {
            throw new \Illuminate\Auth\Access\AuthorizationException('The record belongs to another branch.');
        }
        if ($table === 'payments') {
            foreach (self::PAYMENT_PARENTS as $parent => $column) {
                if (!empty($attributes[$column]) && !DB::table($parent)->where('id', $attributes[$column])->exists()) {
                    throw new \Illuminate\Auth\Access\AuthorizationException('The payment source is outside the authorized branches.');
                }
            }
        }
        foreach (self::WAREHOUSE_COLUMNS[$table] ?? [] as $column) {
            if (isset($attributes[$column])) {
                $this->assertWarehouse((int) $attributes[$column], $context, selectedOnly: !in_array($table, ['transfers', 'product_warehouse'], true));
            }
        }
        if (isset(self::PARENTS[$table])) {
            [$parent, $column] = self::PARENTS[$table];
            if (isset($attributes[$column])) {
                $query = DB::table($parent)->where('id', $attributes[$column]);
                $this->scope($query, $parent, $parent, $context);
                if (!$query->exists()) {
                    throw new \Illuminate\Auth\Access\AuthorizationException('The parent record is outside the authorized branches.');
                }
            }
        }
        if ($table === 'warehouses' && isset($attributes['branch_id'])) {
            app(CompanyContextResolver::class)->resolve(auth()->id(), $context->companyId, (int) $attributes['branch_id'], $context->financialYearId);
        }
    }

    private function warehouses(Builder $query, CompanyContext $context, ?array $branchIds = null): Builder
    {
        $cache = app(SchemaCache::class);
        $connection = $query->getConnection();
        $branchIds ??= $this->activeBranchIds($context);
        $hasSharedCol = $cache->hasColumn($connection, 'warehouses', 'is_shared');
        $hasPivot = $cache->hasTable($connection, 'branch_warehouse');

        $subQuery = $this->plain($query)->from('warehouses')->select('warehouses.id')
            ->whereRaw($query->getGrammar()->wrap('warehouses.company_id').' = '.(int) $context->companyId);

        if ($branchIds === []) {
            return $subQuery->whereRaw('1 = 0');
        }

        if (!$hasSharedCol && !$hasPivot) {
            return $subQuery->whereIntegerInRaw('warehouses.branch_id', $branchIds);
        }

        return $subQuery->where(function ($nested) use ($branchIds, $hasSharedCol, $hasPivot) {
            $nested->whereIntegerInRaw('warehouses.branch_id', $branchIds);
            if ($hasPivot && !empty($branchIds)) {
                $nested->orWhereExists(function ($sub) use ($branchIds) {
                    $sub->selectRaw('1')
                        ->from('branch_warehouse')
                        ->whereColumn('branch_warehouse.warehouse_id', 'warehouses.id')
                        ->whereIntegerInRaw('branch_warehouse.branch_id', $branchIds);
                });
            }
            if ($hasSharedCol) {
                $nested->orWhere(function ($common) use ($hasPivot) {
                    $common->whereRaw($common->getGrammar()->wrap('warehouses.is_shared').' = 1');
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

    private function plain(Builder $query): Builder
    {
        return new Builder($query->getConnection(), $query->getGrammar(), $query->getProcessor());
    }
}
