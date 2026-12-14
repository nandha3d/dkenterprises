<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /** @var list<string> */
    private array $branchOwnedTables = [
        'products',
        'categories',
        'customers',
        'suppliers',
        'expense_categories',
        'expenses',
        'incomes',
        'quotations',
        'adjustments',
        'stock_counts',
        'employees',
        'leaves',
        'payrolls',
        'overtimes',
        'accounts',
        'billers',
        'tables',
        'cafe_raw_materials',
        'cafe_cash_drawers',
        'water_can_deliveries',
        'water_tanker_trips',
        'water_can_routes',
    ];

    public function up(): void
    {
        foreach (['cafe_raw_materials', 'cafe_cash_drawers'] as $tbl) {
            if (Schema::hasTable($tbl) && !Schema::hasColumn($tbl, 'company_id')) {
                Schema::table($tbl, function (Blueprint $table) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                });
            }
        }

        foreach ($this->branchOwnedTables as $tbl) {
            if (Schema::hasTable($tbl) && !Schema::hasColumn($tbl, 'branch_id')) {
                Schema::table($tbl, function (Blueprint $table) {
                    $table->unsignedBigInteger('branch_id')->nullable()->index();
                });
            }
        }

        if (Schema::hasTable('company_branches') && !Schema::hasColumn('company_branches', 'pos_colors_json')) {
            Schema::table('company_branches', function (Blueprint $table) {
                $table->json('pos_colors_json')->nullable();
            });
        }

        $this->backfillBranchesAndDefaults();
    }

    public function down(): void
    {
        foreach ($this->branchOwnedTables as $tbl) {
            if (Schema::hasTable($tbl) && Schema::hasColumn($tbl, 'branch_id')) {
                Schema::table($tbl, function (Blueprint $table) {
                    $table->dropColumn('branch_id');
                });
            }
        }

        foreach (['cafe_raw_materials', 'cafe_cash_drawers'] as $tbl) {
            if (Schema::hasTable($tbl) && Schema::hasColumn($tbl, 'company_id')) {
                Schema::table($tbl, function (Blueprint $table) {
                    $table->dropColumn('company_id');
                });
            }
        }

        if (Schema::hasTable('company_branches') && Schema::hasColumn('company_branches', 'pos_colors_json')) {
            Schema::table('company_branches', function (Blueprint $table) {
                $table->dropColumn('pos_colors_json');
            });
        }
    }

    private function backfillBranchesAndDefaults(): void
    {
        if (!Schema::hasTable('companies') || !Schema::hasTable('company_branches')) {
            return;
        }

        // Map each company's main branch ID (branch_type='main' first, then lowest id)
        $mainBranchByCompany = [];
        $allBranches = DB::table('company_branches')
            ->orderByRaw("CASE WHEN branch_type = 'main' THEN 0 ELSE 1 END")
            ->orderBy('id')
            ->get(['id', 'company_id', 'code', 'is_active', 'pos_colors_json']);

        foreach ($allBranches as $branch) {
            $cid = (int) $branch->company_id;
            if (!isset($mainBranchByCompany[$cid])) {
                $mainBranchByCompany[$cid] = (int) $branch->id;
            }
        }

        if ($mainBranchByCompany === []) {
            return;
        }

        // Warehouse -> branch_id lookup
        $warehouseBranchMap = [];
        $warehouseCompanyMap = [];
        if (Schema::hasTable('warehouses') && Schema::hasColumn('warehouses', 'branch_id')) {
            foreach (DB::table('warehouses')->get(['id', 'company_id', 'branch_id']) as $w) {
                if ($w->branch_id !== null) {
                    $warehouseBranchMap[(int) $w->id] = (int) $w->branch_id;
                }
                if ($w->company_id !== null) {
                    $warehouseCompanyMap[(int) $w->id] = (int) $w->company_id;
                }
            }
        }

        // Step A: Warehouse-linked tables backfill branch_id from warehouses.branch_id
        $warehouseLinkedTables = [
            'expenses', 'incomes', 'quotations', 'adjustments', 'stock_counts',
            'employees', 'sales', 'purchases', 'returns', 'return_purchases',
        ];
        foreach ($warehouseLinkedTables as $tbl) {
            if (!Schema::hasTable($tbl) || !Schema::hasColumn($tbl, 'branch_id') || !Schema::hasColumn($tbl, 'warehouse_id')) {
                continue;
            }
            $rows = DB::table($tbl)
                ->whereNull('branch_id')
                ->whereNotNull('warehouse_id')
                ->get(['id', 'warehouse_id']);
            foreach ($rows as $row) {
                $bId = $warehouseBranchMap[(int) $row->warehouse_id] ?? null;
                if ($bId !== null) {
                    DB::table($tbl)->where('id', $row->id)->update(['branch_id' => $bId]);
                }
            }
        }

        // Step B: Remaining null branch_id rows across newly gated + existing branch-aware tables -> company's main branch
        $stepBTables = array_values(array_unique(array_merge($this->branchOwnedTables, [
            'attendances', 'journal_entries', 'sales', 'purchases', 'returns', 'return_purchases',
        ])));
        foreach ($stepBTables as $tbl) {
            if (!Schema::hasTable($tbl) || !Schema::hasColumn($tbl, 'branch_id') || !Schema::hasColumn($tbl, 'company_id')) {
                continue;
            }
            foreach ($mainBranchByCompany as $companyId => $mainBranchId) {
                DB::table($tbl)
                    ->where('company_id', $companyId)
                    ->whereNull('branch_id')
                    ->update(['branch_id' => $mainBranchId]);
            }
        }

        // Step C: Copy company settings_json['pos_colors'] onto main branch pos_colors_json when empty
        if (Schema::hasColumn('companies', 'settings_json') && Schema::hasColumn('company_branches', 'pos_colors_json')) {
            foreach (DB::table('companies')->select(['id', 'settings_json'])->get() as $company) {
                $mainBranchId = $mainBranchByCompany[(int) $company->id] ?? null;
                if (!$mainBranchId) {
                    continue;
                }
                $settings = is_string($company->settings_json)
                    ? (json_decode($company->settings_json, true) ?: [])
                    : (is_array($company->settings_json) ? $company->settings_json : []);
                $colors = $settings['pos_colors'] ?? null;
                if (is_array($colors) && $colors !== []) {
                    $existing = DB::table('company_branches')->where('id', $mainBranchId)->value('pos_colors_json');
                    if (empty($existing)) {
                        DB::table('company_branches')->where('id', $mainBranchId)->update([
                            'pos_colors_json' => json_encode($colors),
                        ]);
                    }
                }
            }
        }

        // Step D: Ensure every active branch has a Walk-in Customer so strict branch gating never breaks POS default customer
        if (Schema::hasTable('customers') && Schema::hasColumn('customers', 'company_id') && Schema::hasColumn('customers', 'branch_id')) {
            $hasCustomerGroupTable = Schema::hasTable('customer_groups');
            $hasCustomerGroupCol = Schema::hasColumn('customers', 'customer_group_id');
            $defaultGroupId = $hasCustomerGroupTable ? (DB::table('customer_groups')->orderBy('id')->value('id') ?: 1) : 1;

            foreach ($allBranches as $branch) {
                if (!$branch->is_active) {
                    continue;
                }
                $cid = (int) $branch->company_id;
                $bid = (int) $branch->id;
                $hasAnyCustomer = DB::table('customers')
                    ->where('company_id', $cid)
                    ->where('branch_id', $bid)
                    ->when(Schema::hasColumn('customers', 'is_active'), fn ($q) => $q->where('is_active', true))
                    ->exists();
                if ($hasAnyCustomer) {
                    continue;
                }
                $template = DB::table('customers')
                    ->where('company_id', $cid)
                    ->orderByRaw("CASE WHEN LOWER(name) LIKE '%walk%' THEN 0 ELSE 1 END")
                    ->orderBy('id')
                    ->first();

                if ($template) {
                    $row = (array) $template;
                    unset($row['id']);
                    $row['company_id'] = $cid;
                    $row['branch_id'] = $bid;
                    $row['name'] = stripos((string) ($row['name'] ?? ''), 'walk') !== false ? $row['name'] : 'Walk-in Customer';
                    if (Schema::hasColumn('customers', 'is_active')) {
                        $row['is_active'] = 1;
                    }
                    if (array_key_exists('created_at', $row)) {
                        $row['created_at'] = now();
                    }
                    if (array_key_exists('updated_at', $row)) {
                        $row['updated_at'] = now();
                    }
                    DB::table('customers')->insert($row);
                } else {
                    $row = [
                        'company_id' => $cid,
                        'branch_id' => $bid,
                        'name' => 'Walk-in Customer',
                    ];
                    if ($hasCustomerGroupCol) {
                        $row['customer_group_id'] = $defaultGroupId;
                    }
                    if (Schema::hasColumn('customers', 'phone_number')) {
                        $row['phone_number'] = '0000000000';
                    }
                    if (Schema::hasColumn('customers', 'address')) {
                        $row['address'] = '-';
                    }
                    if (Schema::hasColumn('customers', 'city')) {
                        $row['city'] = '-';
                    }
                    if (Schema::hasColumn('customers', 'is_active')) {
                        $row['is_active'] = 1;
                    }
                    if (Schema::hasColumn('customers', 'created_at')) {
                        $row['created_at'] = now();
                        $row['updated_at'] = now();
                    }
                    DB::table('customers')->insert($row);
                }
            }
        }

        // Step E: Clone global (company_id IS NULL) expense_categories into every active branch when no branch copies exist
        if (Schema::hasTable('expense_categories')
            && Schema::hasColumn('expense_categories', 'company_id')
            && Schema::hasColumn('expense_categories', 'branch_id')) {
            $globalCats = DB::table('expense_categories')
                ->whereNull('company_id')
                ->when(Schema::hasColumn('expense_categories', 'is_active'), fn ($q) => $q->where('is_active', true))
                ->get();

            if ($globalCats->isNotEmpty()) {
                foreach ($allBranches as $branch) {
                    if (!$branch->is_active) {
                        continue;
                    }
                    $cid = (int) $branch->company_id;
                    $bid = (int) $branch->id;
                    foreach ($globalCats as $gc) {
                        $exists = DB::table('expense_categories')
                            ->where('company_id', $cid)
                            ->where('branch_id', $bid)
                            ->where('name', $gc->name)
                            ->exists();
                        if ($exists) {
                            continue;
                        }
                        $insert = [
                            'company_id' => $cid,
                            'branch_id' => $bid,
                            'code' => trim((string) $gc->code) . '-B' . $bid,
                            'name' => $gc->name,
                        ];
                        if (Schema::hasColumn('expense_categories', 'is_active')) {
                            $insert['is_active'] = 1;
                        }
                        if (Schema::hasColumn('expense_categories', 'created_at')) {
                            $insert['created_at'] = now();
                            $insert['updated_at'] = now();
                        }
                        DB::table('expense_categories')->insert($insert);
                    }
                }
            }
        }
    }
};
