<?php

namespace App\Http\Controllers\Api\V1;

use App\Models\Product;
use App\Models\Warehouse;
use App\Services\Platform\CompanyContext;
use App\Support\Database\CompanyScopedBuilder;
use App\Support\StaffIdentityResolver;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

class BranchImportController extends BaseApiController
{
    private function authorizeOwner(): void
    {
        $user = Auth::user();
        if (!$user || (!StaffIdentityResolver::isSuperAdmin($user) && (int) ($user->role_id ?? 99) > 2)) {
            abort(403, 'Only company owners and administrators can import master data across branches.');
        }
    }

    private function unscopedTable(string $table)
    {
        $q = DB::table($table);
        if ($q instanceof CompanyScopedBuilder) {
            $q->withoutCompanyScope();
        }
        return $q;
    }

    public function preview(Request $request): JsonResponse
    {
        $this->authorizeOwner();
        $context = $this->companyContext($request);
        $companyId = $context->companyId;
        $hasProdBranch = Schema::hasColumn('products', 'branch_id');
        $hasCatBranch = Schema::hasColumn('categories', 'branch_id');
        $hasExpCatBranch = Schema::hasColumn('expense_categories', 'branch_id');

        $allBranchesRaw = $this->unscopedTable('company_branches')
            ->where('company_id', $companyId)
            ->where('is_active', 1)
            ->orderByRaw("CASE WHEN branch_type = 'main' THEN 0 ELSE 1 END")
            ->orderBy('id')
            ->get(['id', 'name', 'code', 'branch_type']);

        $allBranches = $allBranchesRaw->map(function ($b) use ($companyId, $hasProdBranch, $hasCatBranch) {
            $pCount = $this->unscopedTable('products')
                ->where('company_id', $companyId)
                ->where('is_active', 1)
                ->when($hasProdBranch, fn ($q) => $q->where('branch_id', (int) $b->id))
                ->count();
            $cCount = $this->unscopedTable('categories')
                ->where('company_id', $companyId)
                ->where('is_active', 1)
                ->when($hasCatBranch, fn ($q) => $q->where('branch_id', (int) $b->id))
                ->count();
            return [
                'id' => (int) $b->id,
                'name' => (string) $b->name,
                'code' => (string) ($b->code ?? ''),
                'branch_type' => (string) ($b->branch_type ?? 'branch'),
                'product_count' => $pCount,
                'category_count' => $cCount,
            ];
        })->values();

        if ($allBranches->count() < 2) {
            $onlyTarget = $allBranches->firstWhere('id', $context->branchId) ?? $allBranches->first();
            return $this->sendResponse([
                'target_branch' => $onlyTarget,
                'selected_target_branch_id' => $onlyTarget['id'] ?? $context->branchId,
                'selected_source_branch_id' => null,
                'all_branches' => $allBranches,
                'source_branches' => collect(),
                'categories' => [],
                'expense_categories' => [],
                'products' => [],
            ], 'No other active branches available to import from.');
        }

        $requestedTargetId = $request->filled('target_branch_id') ? (int) $request->input('target_branch_id') : null;
        $requestedSourceId = $request->filled('source_branch_id') ? (int) $request->input('source_branch_id') : null;

        $richestBranch = $allBranches->sortByDesc('product_count')->first();
        $activeBranch = $allBranches->firstWhere('id', $context->branchId) ?? $allBranches->first();

        // Smart default: if active branch already owns items and another branch is empty (and caller didn't force target),
        // pre-select richest branch as Source and empty branch as Target so owner immediately sees items ready to push.
        if ($requestedTargetId && $allBranches->firstWhere('id', $requestedTargetId)) {
            $targetBranch = $allBranches->firstWhere('id', $requestedTargetId);
        } elseif (!$requestedSourceId && (int) ($activeBranch['product_count'] ?? 0) > 0 && $allBranches->contains(fn ($b) => (int) $b['id'] !== (int) $activeBranch['id'] && (int) $b['product_count'] === 0)) {
            $targetBranch = $allBranches->first(fn ($b) => (int) $b['id'] !== (int) $activeBranch['id'] && (int) $b['product_count'] === 0);
        } else {
            $targetBranch = $activeBranch;
        }

        $targetBranchId = (int) $targetBranch['id'];
        $sourceBranches = $allBranches->filter(fn ($b) => (int) $b['id'] !== $targetBranchId)->values();

        $selectedSource = ($requestedSourceId && (int) $requestedSourceId !== $targetBranchId)
            ? $sourceBranches->firstWhere('id', $requestedSourceId)
            : null;
        if (!$selectedSource) {
            $selectedSource = $sourceBranches->sortByDesc('product_count')->first();
        }
        if ($requestedSourceId && !$selectedSource && $allBranches->firstWhere('id', $requestedSourceId)) {
            $selectedSource = $allBranches->firstWhere('id', $requestedSourceId);
            $targetBranch = $allBranches->first(fn ($b) => (int) $b['id'] !== (int) $selectedSource['id']);
            $targetBranchId = (int) $targetBranch['id'];
            $sourceBranches = $allBranches->filter(fn ($b) => (int) $b['id'] !== $targetBranchId)->values();
        }

        if (!$selectedSource) {
            return $this->sendResponse([
                'target_branch' => $targetBranch,
                'selected_target_branch_id' => $targetBranchId,
                'selected_source_branch_id' => null,
                'all_branches' => $allBranches,
                'source_branches' => $sourceBranches,
                'categories' => [],
                'expense_categories' => [],
                'products' => [],
            ], 'No other active branches available to import from.');
        }

        $sourceBranchId = (int) $selectedSource['id'];

        $categories = $this->unscopedTable('categories')
            ->where('company_id', $companyId)
            ->where('is_active', 1)
            ->when($hasCatBranch, fn ($q) => $q->where('branch_id', $sourceBranchId))
            ->orderBy('name')
            ->get(['id', 'name', 'default_hsn_code', 'color_hex', 'text_color_hex', 'is_active']);

        $catNameById = $categories->pluck('name', 'id');

        $expenseCategories = Schema::hasTable('expense_categories')
            ? $this->unscopedTable('expense_categories')
                ->where('company_id', $companyId)
                ->where('is_active', 1)
                ->when($hasExpCatBranch, fn ($q) => $q->where('branch_id', $sourceBranchId))
                ->orderBy('name')
                ->get(['id', 'code', 'name'])
            : collect();

        $sourceWhIds = $this->unscopedTable('warehouses')
            ->where('company_id', $companyId)
            ->where('branch_id', $sourceBranchId)
            ->pluck('id')
            ->all();

        $productCols = array_values(array_filter([
            'id', 'name', 'print_name', 'code', 'type', 'category_id', 'brand_id',
            'unit_id', 'purchase_unit_id', 'sale_unit_id', 'tax_id', 'tax_method',
            'cost', 'price', 'wholesale_price', 'qty', 'alert_quantity', 'hsn_code',
            Schema::hasColumn('products', 'pos_color_hex') ? 'pos_color_hex' : null,
            Schema::hasColumn('products', 'product_usage') ? 'product_usage' : null,
            'is_active', 'featured', 'product_details', 'image',
        ]));

        $rawProducts = $this->unscopedTable('products')
            ->where('company_id', $companyId)
            ->where('is_active', 1)
            ->when($hasProdBranch, fn ($q) => $q->where('branch_id', $sourceBranchId))
            ->orderBy('name')
            ->get($productCols);

        $stockByProd = ($sourceWhIds !== [] && $rawProducts->isNotEmpty() && Schema::hasTable('product_warehouse'))
            ? $this->unscopedTable('product_warehouse')
                ->whereIn('warehouse_id', $sourceWhIds)
                ->whereIn('product_id', $rawProducts->pluck('id')->all())
                ->selectRaw('product_id, COALESCE(SUM(qty), 0) as wh_qty')
                ->groupBy('product_id')
                ->pluck('wh_qty', 'product_id')
            : collect();

        $products = $rawProducts->map(function ($p) use ($catNameById, $stockByProd) {
            $qty = $stockByProd->has($p->id) ? (float) $stockByProd->get($p->id) : (float) ($p->qty ?? 0);
            return [
                'id' => (int) $p->id,
                'name' => (string) $p->name,
                'print_name' => (string) ($p->print_name ?? $p->name),
                'code' => (string) ($p->code ?? ''),
                'type' => (string) ($p->type ?? 'standard'),
                'category_id' => $p->category_id ? (int) $p->category_id : null,
                'category_name' => $p->category_id ? (string) ($catNameById->get($p->category_id) ?? 'General') : 'General',
                'brand_id' => $p->brand_id ? (int) $p->brand_id : null,
                'unit_id' => $p->unit_id ? (int) $p->unit_id : null,
                'purchase_unit_id' => $p->purchase_unit_id ? (int) $p->purchase_unit_id : null,
                'sale_unit_id' => $p->sale_unit_id ? (int) $p->sale_unit_id : null,
                'tax_id' => $p->tax_id ? (int) $p->tax_id : null,
                'tax_method' => (int) ($p->tax_method ?? 1),
                'cost' => round((float) ($p->cost ?? 0), 2),
                'price' => round((float) ($p->price ?? 0), 2),
                'wholesale_price' => isset($p->wholesale_price) && $p->wholesale_price !== null
                    ? round((float) $p->wholesale_price, 2)
                    : null,
                'qty' => round($qty, 2),
                'alert_quantity' => round((float) ($p->alert_quantity ?? 5), 2),
                'hsn_code' => $p->hsn_code,
                'pos_color_hex' => $p->pos_color_hex ?? null,
                'product_usage' => $p->product_usage ?? 'composite',
                'is_active' => (bool) ($p->is_active ?? true),
                'featured' => (bool) ($p->featured ?? false),
                'product_details' => $p->product_details,
                'image' => $p->image,
            ];
        })->values();

        return $this->sendResponse([
            'target_branch' => $targetBranch,
            'selected_target_branch_id' => $targetBranchId,
            'selected_source_branch_id' => $sourceBranchId,
            'all_branches' => $allBranches,
            'source_branches' => $sourceBranches,
            'categories' => $categories,
            'expense_categories' => $expenseCategories,
            'products' => $products,
        ], 'Source branch catalog loaded for import');
    }

    public function execute(Request $request): JsonResponse
    {
        $this->authorizeOwner();
        $context = $this->companyContext($request);
        $companyId = $context->companyId;
        $targetBranchId = $request->filled('target_branch_id')
            ? (int) $request->input('target_branch_id')
            : $context->branchId;

        $validated = $request->validate([
            'source_branch_id' => ['required', 'integer', 'min:1'],
            'target_branch_id' => ['nullable', 'integer', 'min:1'],
            'include_categories' => ['nullable', 'boolean'],
            'include_expense_categories' => ['nullable', 'boolean'],
            'override_existing' => ['nullable', 'boolean'],
            'categories' => ['nullable', 'array'],
            'categories.*.source_category_id' => ['nullable', 'integer'],
            'categories.*.name' => ['required_with:categories', 'string', 'max:191'],
            'categories.*.default_hsn_code' => ['nullable', 'string', 'max:50'],
            'categories.*.color_hex' => ['nullable', 'string', 'max:16'],
            'categories.*.text_color_hex' => ['nullable', 'string', 'max:16'],
            'items' => ['required', 'array', 'min:1'],
            'items.*.source_product_id' => ['nullable', 'integer', 'min:1'],
            'items.*.name' => ['required', 'string', 'max:255'],
            'items.*.print_name' => ['nullable', 'string', 'max:255'],
            'items.*.code' => ['nullable', 'string', 'max:100'],
            'items.*.type' => ['nullable', 'string', 'in:standard,combo,digital,service'],
            'items.*.category_id' => ['nullable', 'integer'],
            'items.*.category_name' => ['nullable', 'string', 'max:191'],
            'items.*.cost' => ['nullable', 'numeric', 'min:0'],
            'items.*.price' => ['required', 'numeric', 'min:0'],
            'items.*.wholesale_price' => ['nullable', 'numeric', 'min:0'],
            'items.*.opening_qty' => ['nullable', 'numeric', 'min:0'],
            'items.*.qty' => ['nullable', 'numeric', 'min:0'],
            'items.*.alert_quantity' => ['nullable', 'numeric', 'min:0'],
            'items.*.hsn_code' => ['nullable', 'string', 'max:50'],
            'items.*.tax_method' => ['nullable', 'integer', 'in:1,2'],
            'items.*.pos_color_hex' => ['nullable', 'string', 'max:16'],
            'items.*.product_usage' => ['nullable', 'string', 'in:composite,sale,purchase'],
            'items.*.is_active' => ['nullable', 'boolean'],
            'items.*.featured' => ['nullable', 'boolean'],
            'items.*.product_details' => ['nullable', 'string', 'max:2000'],
        ]);

        $sourceBranchId = (int) $validated['source_branch_id'];
        if ($sourceBranchId === $targetBranchId) {
            return $this->sendError('Source and target branch must be different.', [], 422);
        }

        $sourceExists = $this->unscopedTable('company_branches')
            ->where('company_id', $companyId)
            ->where('id', $sourceBranchId)
            ->where('is_active', 1)
            ->exists();
        if (!$sourceExists) {
            return $this->sendError('Source branch does not belong to active company.', [], 404);
        }

        $targetExists = $this->unscopedTable('company_branches')
            ->where('company_id', $companyId)
            ->where('id', $targetBranchId)
            ->where('is_active', 1)
            ->exists();
        if (!$targetExists) {
            return $this->sendError('Target branch does not belong to active company.', [], 404);
        }

        $includeCategories = $request->boolean('include_categories', true);
        $includeExpenseCats = $request->boolean('include_expense_categories', false);
        $overrideExisting = $request->boolean('override_existing', true);

        $hasProdBranch = Schema::hasColumn('products', 'branch_id');
        $hasCatBranch = Schema::hasColumn('categories', 'branch_id');
        $hasExpCatBranch = Schema::hasColumn('expense_categories', 'branch_id');
        $hasPosColor = Schema::hasColumn('products', 'pos_color_hex');
        $hasUsage = Schema::hasColumn('products', 'product_usage');

        $summary = DB::transaction(function () use (
            $validated, $companyId, $targetBranchId, $sourceBranchId,
            $includeCategories, $includeExpenseCats, $overrideExisting,
            $hasProdBranch, $hasCatBranch, $hasExpCatBranch, $hasPosColor, $hasUsage
        ) {
            $targetWhId = (int) ($this->unscopedTable('warehouses')
                ->where('company_id', $companyId)
                ->where('branch_id', $targetBranchId)
                ->where('is_active', 1)
                ->orderBy('id')
                ->value('id') ?: Warehouse::createBranchDefault($companyId, $targetBranchId)->id);

            // Load existing target categories map (lower name -> id)
            $targetCats = $this->unscopedTable('categories')
                ->where('company_id', $companyId)
                ->when($hasCatBranch, fn ($q) => $q->where('branch_id', $targetBranchId))
                ->get(['id', 'name']);
            $targetCatByName = [];
            foreach ($targetCats as $tc) {
                $targetCatByName[mb_strtolower(trim((string) $tc->name))] = (int) $tc->id;
            }

            // Source category lookup
            $sourceCats = $this->unscopedTable('categories')
                ->where('company_id', $companyId)
                ->when($hasCatBranch, fn ($q) => $q->where('branch_id', $sourceBranchId))
                ->get(['id', 'name', 'default_hsn_code', 'color_hex', 'text_color_hex', 'image']);
            $sourceCatById = $sourceCats->keyBy('id');

            $createdCategories = 0;
            $updatedCategories = 0;
            $sourceCatToTargetCat = [];

            $ensureTargetCategory = function (?int $sourceCatId, ?string $overrideName = null, array $overrideMeta = []) use (
                $companyId, $targetBranchId, $hasCatBranch, $overrideExisting,
                &$targetCatByName, &$sourceCatById, &$sourceCatToTargetCat, &$createdCategories, &$updatedCategories
            ): ?int {
                if ($sourceCatId && isset($sourceCatToTargetCat[$sourceCatId]) && $overrideName === null) {
                    return $sourceCatToTargetCat[$sourceCatId];
                }
                $src = $sourceCatId ? $sourceCatById->get($sourceCatId) : null;
                $name = trim((string) ($overrideName ?? $src?->name ?? ''));
                if ($name === '') {
                    return null;
                }
                $key = mb_strtolower($name);
                if (isset($targetCatByName[$key])) {
                    $existingId = $targetCatByName[$key];
                    if ($overrideExisting && $overrideMeta !== []) {
                        $patch = array_filter([
                            'default_hsn_code' => $overrideMeta['default_hsn_code'] ?? null,
                            'color_hex' => $overrideMeta['color_hex'] ?? null,
                            'text_color_hex' => $overrideMeta['text_color_hex'] ?? null,
                            'updated_at' => now(),
                        ], fn ($v) => $v !== null);
                        if (count($patch) > 1) {
                            $this->unscopedTable('categories')->where('id', $existingId)->update($patch);
                            $updatedCategories++;
                        }
                    }
                    if ($sourceCatId) {
                        $sourceCatToTargetCat[$sourceCatId] = $existingId;
                    }
                    return $existingId;
                }

                $insert = [
                    'company_id' => $companyId,
                    'name' => $name,
                    'is_active' => 1,
                    'default_hsn_code' => $overrideMeta['default_hsn_code'] ?? ($src->default_hsn_code ?? null),
                    'image' => $src->image ?? null,
                    'created_at' => now(),
                    'updated_at' => now(),
                ];
                if ($hasCatBranch) {
                    $insert['branch_id'] = $targetBranchId;
                }
                if (Schema::hasColumn('categories', 'color_hex')) {
                    $insert['color_hex'] = $overrideMeta['color_hex'] ?? ($src->color_hex ?? null);
                }
                if (Schema::hasColumn('categories', 'text_color_hex')) {
                    $insert['text_color_hex'] = $overrideMeta['text_color_hex'] ?? ($src->text_color_hex ?? null);
                }
                $newId = (int) $this->unscopedTable('categories')->insertGetId($insert);
                $targetCatByName[$key] = $newId;
                $createdCategories++;
                if ($sourceCatId) {
                    $sourceCatToTargetCat[$sourceCatId] = $newId;
                }
                return $newId;
            };

            if ($includeCategories) {
                $catPayloads = $validated['categories'] ?? [];
                if ($catPayloads !== []) {
                    foreach ($catPayloads as $cp) {
                        $ensureTargetCategory(
                            !empty($cp['source_category_id']) ? (int) $cp['source_category_id'] : null,
                            $cp['name'],
                            $cp
                        );
                    }
                } else {
                    foreach ($sourceCats as $sc) {
                        $ensureTargetCategory((int) $sc->id);
                    }
                }
            }

            // Optional expense category clone
            $createdExpCategories = 0;
            if ($includeExpenseCats && Schema::hasTable('expense_categories')) {
                $srcExpCats = $this->unscopedTable('expense_categories')
                    ->where('company_id', $companyId)
                    ->where('is_active', 1)
                    ->when($hasExpCatBranch, fn ($q) => $q->where('branch_id', $sourceBranchId))
                    ->get(['id', 'code', 'name']);
                $existingTargetExpNames = $this->unscopedTable('expense_categories')
                    ->where('company_id', $companyId)
                    ->when($hasExpCatBranch, fn ($q) => $q->where('branch_id', $targetBranchId))
                    ->pluck('name')
                    ->map(fn ($n) => mb_strtolower(trim((string) $n)))
                    ->all();
                foreach ($srcExpCats as $ec) {
                    $key = mb_strtolower(trim((string) $ec->name));
                    if (in_array($key, $existingTargetExpNames, true)) {
                        continue;
                    }
                    $insert = [
                        'company_id' => $companyId,
                        'code' => trim((string) $ec->code) . '-B' . $targetBranchId,
                        'name' => $ec->name,
                        'is_active' => 1,
                        'created_at' => now(),
                        'updated_at' => now(),
                    ];
                    if ($hasExpCatBranch) {
                        $insert['branch_id'] = $targetBranchId;
                    }
                    $this->unscopedTable('expense_categories')->insert($insert);
                    $existingTargetExpNames[] = $key;
                    $createdExpCategories++;
                }
            }

            // Source products template lookup
            $sourceProdIds = array_values(array_unique(array_filter(array_map(
                fn ($row) => isset($row['source_product_id']) ? (int) $row['source_product_id'] : null,
                $validated['items']
            ))));
            $sourceProducts = $sourceProdIds !== []
                ? $this->unscopedTable('products')
                    ->where('company_id', $companyId)
                    ->when($hasProdBranch, fn ($q) => $q->where('branch_id', $sourceBranchId))
                    ->whereIn('id', $sourceProdIds)
                    ->get()
                    ->keyBy('id')
                : collect();

            $defaultUnitId = (int) ($this->unscopedTable('units')->where('company_id', $companyId)->orderBy('id')->value('id')
                ?: $this->unscopedTable('units')->orderBy('id')->value('id')
                ?: 1);

            $createdProducts = 0;
            $updatedProducts = 0;
            $skippedProducts = 0;

            foreach ($validated['items'] as $row) {
                $srcProd = !empty($row['source_product_id']) ? $sourceProducts->get((int) $row['source_product_id']) : null;
                $name = trim((string) $row['name']);
                $rawCode = trim((string) ($row['code'] ?? $srcProd?->code ?? ''));
                if ($rawCode === '') {
                    $rawCode = 'SKU-' . strtoupper(substr(bin2hex(random_bytes(3)), 0, 6));
                }

                // Resolve category in target branch (from override category_name, or mapped from source category_id)
                $targetCategoryId = null;
                if (!empty($row['category_name'])) {
                    $targetCategoryId = $ensureTargetCategory(
                        $srcProd?->category_id ? (int) $srcProd->category_id : null,
                        (string) $row['category_name']
                    );
                } elseif (!empty($row['category_id'])) {
                    $reqCatId = (int) $row['category_id'];
                    if (in_array($reqCatId, $targetCatByName, true)) {
                        $targetCategoryId = $reqCatId;
                    } else {
                        $targetCategoryId = $ensureTargetCategory($reqCatId);
                    }
                } elseif ($srcProd?->category_id) {
                    $targetCategoryId = $ensureTargetCategory((int) $srcProd->category_id);
                }

                $openingQty = round((float) ($row['opening_qty'] ?? $row['qty'] ?? 0), 4);
                $price = round((float) ($row['price'] ?? $srcProd?->price ?? 0), 2);
                $cost = round((float) ($row['cost'] ?? $srcProd?->cost ?? 0), 2);
                $wholesale = array_key_exists('wholesale_price', $row) && $row['wholesale_price'] !== null
                    ? round((float) $row['wholesale_price'], 2)
                    : ($srcProd?->wholesale_price ?? null);

                $payload = [
                    'company_id' => $companyId,
                    'name' => $name,
                    'print_name' => trim((string) ($row['print_name'] ?? $name)),
                    'code' => $rawCode,
                    'type' => (string) ($row['type'] ?? $srcProd?->type ?? 'standard'),
                    'barcode_symbology' => (string) ($srcProd?->barcode_symbology ?? 'C128'),
                    'category_id' => $targetCategoryId,
                    'brand_id' => $srcProd?->brand_id ?? null,
                    'unit_id' => (int) ($srcProd?->unit_id ?? $defaultUnitId),
                    'purchase_unit_id' => (int) ($srcProd?->purchase_unit_id ?? $srcProd?->unit_id ?? $defaultUnitId),
                    'sale_unit_id' => (int) ($srcProd?->sale_unit_id ?? $srcProd?->unit_id ?? $defaultUnitId),
                    'tax_id' => $srcProd?->tax_id ?? null,
                    'tax_method' => (int) ($row['tax_method'] ?? $srcProd?->tax_method ?? 1),
                    'cost' => $cost,
                    'price' => $price,
                    'qty' => $openingQty,
                    'alert_quantity' => round((float) ($row['alert_quantity'] ?? $srcProd?->alert_quantity ?? 5), 2),
                    'hsn_code' => array_key_exists('hsn_code', $row) ? $row['hsn_code'] : ($srcProd?->hsn_code ?? null),
                    'image' => $srcProd?->image ?? null,
                    'is_active' => array_key_exists('is_active', $row) ? (bool) $row['is_active'] : true,
                    'featured' => array_key_exists('featured', $row) ? (bool) $row['featured'] : (bool) ($srcProd?->featured ?? false),
                    'product_details' => array_key_exists('product_details', $row) ? $row['product_details'] : ($srcProd?->product_details ?? null),
                    'updated_at' => now(),
                ];
                if ($hasProdBranch) {
                    $payload['branch_id'] = $targetBranchId;
                }
                if (Schema::hasColumn('products', 'wholesale_price')) {
                    $payload['wholesale_price'] = $wholesale;
                }
                if ($hasPosColor) {
                    $rawClr = array_key_exists('pos_color_hex', $row) ? $row['pos_color_hex'] : ($srcProd?->pos_color_hex ?? null);
                    $payload['pos_color_hex'] = (is_string($rawClr) && preg_match('/^#[0-9A-Fa-f]{6}$/', trim($rawClr)))
                        ? strtoupper(trim($rawClr))
                        : null;
                }
                if ($hasUsage) {
                    $payload['product_usage'] = (string) ($row['product_usage'] ?? $srcProd?->product_usage ?? 'composite');
                }

                $existingTarget = $this->unscopedTable('products')
                    ->where('company_id', $companyId)
                    ->when($hasProdBranch, fn ($q) => $q->where('branch_id', $targetBranchId))
                    ->whereRaw('LOWER(code) = ?', [mb_strtolower($rawCode)])
                    ->first(['id']);

                if ($existingTarget) {
                    if (!$overrideExisting) {
                        $skippedProducts++;
                        continue;
                    }
                    $this->unscopedTable('products')->where('id', $existingTarget->id)->update($payload);
                    $targetProdId = (int) $existingTarget->id;
                    $updatedProducts++;
                } else {
                    $payload['created_at'] = now();
                    $targetProdId = (int) $this->unscopedTable('products')->insertGetId($payload);
                    $createdProducts++;
                }

                if (Schema::hasTable('product_warehouse')) {
                    $pwExisting = $this->unscopedTable('product_warehouse')
                        ->where('product_id', $targetProdId)
                        ->where('warehouse_id', $targetWhId)
                        ->first(['id']);
                    if ($pwExisting) {
                        $this->unscopedTable('product_warehouse')->where('id', $pwExisting->id)->update([
                            'qty' => $openingQty,
                            'price' => $price,
                            'updated_at' => now(),
                        ]);
                    } else {
                        $this->unscopedTable('product_warehouse')->insert([
                            'product_id' => $targetProdId,
                            'warehouse_id' => $targetWhId,
                            'qty' => $openingQty,
                            'price' => $price,
                            'company_id' => $companyId,
                            'created_at' => now(),
                            'updated_at' => now(),
                        ]);
                    }
                }
            }

            return [
                'target_branch_id' => $targetBranchId,
                'source_branch_id' => $sourceBranchId,
                'target_warehouse_id' => $targetWhId,
                'created_categories' => $createdCategories,
                'updated_categories' => $updatedCategories,
                'created_expense_categories' => $createdExpCategories,
                'created_products' => $createdProducts,
                'updated_products' => $updatedProducts,
                'skipped_products' => $skippedProducts,
            ];
        });

        return $this->sendResponse($summary, sprintf(
            'Imported %d new and %d updated items into active branch.',
            $summary['created_products'],
            $summary['updated_products']
        ));
    }
}
