<?php

namespace App\Http\Controllers\Api\V1;

use App\Models\Product;
use App\Services\Water\FleetDispatchService;
use Illuminate\Http\Request;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\ValidationException;

class ProductApiController extends BaseApiController
{
    private function resolveCompanyIndustry(?int $companyId): string
    {
        $companyIndustry = 'general';
        if (!$companyId) {
            return $companyIndustry;
        }
        if (Schema::hasTable('company_industry_settings')) {
            $profileKey = DB::table('company_industry_settings')
                ->where('company_id', $companyId)
                ->value('profile_key');
            if (is_string($profileKey) && $profileKey !== '') {
                $companyIndustry = $profileKey;
            }
        }
        if ($companyIndustry === 'general' && Schema::hasTable('companies')) {
            $code = strtoupper(trim((string) (DB::table('companies')->where('id', $companyId)->value('code') ?? '')));
            if ($code === 'TMWS') {
                return 'bulk_water';
            }
            if ($code === 'DKW') {
                return 'packaged_water';
            }
            if (str_contains($code, 'ARAN')) {
                return 'cafe_bakery';
            }
        }
        return $companyIndustry;
    }

    public function metadata(Request $request): JsonResponse
    {
        $context = $this->companyContext($request);
        $companyId = $context->companyId;

        $companyIndustry = $this->resolveCompanyIndustry($companyId);

        if ($companyIndustry === 'bulk_water' && $companyId) {
            app(FleetDispatchService::class)->ensureBulkWaterCatalogDefaults((int) $companyId);
        }

        $categories = \App\Models\Category::where('is_active', true)
            ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
            ->when(Schema::hasColumn('categories', 'branch_id'), fn ($q) => $q->where('branch_id', $context->branchId))
            ->select('id', 'name', 'parent_id', 'default_hsn_code')
            ->get();

        $brands = \App\Models\Brand::where('is_active', true)
            ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
            ->select('id', 'title as name', 'image')
            ->get();

        $units = \App\Models\Unit::where('is_active', true)
            ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
            ->select('id', 'unit_name', 'unit_code', 'operator', 'operation_value')
            ->get();

        $taxes = \App\Models\Tax::where('is_active', true)
            ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
            ->select('id', 'name', 'rate')
            ->get();

        $warehouses = \App\Models\Warehouse::where('is_active', true)
            ->accessibleInBranch($companyId, $context->branchId)
            ->select('id', 'name', 'address', 'phone', 'branch_id', 'is_shared')
            ->get();

        $allowedSections = match ($companyIndustry) {
            'bulk_water' => ['bulk_water'],
            'packaged_water' => ['packaged_water'],
            'cafe_bakery' => ['cafe_bakery'],
            default => [],
        };

        $payload = [
            'company_industry' => $companyIndustry,
            'allowed_vertical_sections' => $allowedSections,
            'categories' => $categories,
            'brands' => $brands,
            'units' => $units,
            'taxes' => $taxes,
            'warehouses' => $warehouses,
            'types' => ['standard', 'combo', 'digital', 'service'],
            'barcode_symbologies' => ['C128', 'C39', 'UPCA', 'UPCE', 'EAN8', 'EAN13'],
            'tax_methods' => [
                ['id' => 1, 'name' => 'Exclusive'],
                ['id' => 2, 'name' => 'Inclusive'],
            ],
            'profit_margin_types' => ['percentage', 'fixed'],
            'usage_types' => ['composite', 'sale', 'purchase'],
        ];

        if ($companyIndustry === 'bulk_water') {
            $payload['bulk_water_config'] = [
                'billing_modes' => [
                    ['code' => Product::BILLING_SEGMENT, 'label' => 'Sell Segment-Wise (Per Segment)'],
                    ['code' => Product::BILLING_FULL_LOAD, 'label' => 'Sell Full Load (Flat per Truck)'],
                    ['code' => Product::BILLING_VOLUME_KL, 'label' => 'Sell by Volume (Per KL / Litres)'],
                ],
                'unload_modes' => [
                    ['code' => 'compartment_partial', 'label' => 'Multi-Segment Tank (Different Volumes)'],
                    ['code' => 'full_load_only', 'label' => 'Single Tank (Full Load Only)'],
                    ['code' => 'custom_partial', 'label' => 'Custom Partial Unload'],
                ],
                'default_hsn_code' => '22019090',
            ];
        } elseif ($companyIndustry === 'packaged_water') {
            $payload['packaged_water_config'] = [
                'default_deposit_amount' => 150,
                'default_capacity_liters' => 20,
                'container_types' => ['20L Can', '25L Can', '10L Can', '1L Bottle Case', '500ml Bottle Case'],
                'default_hsn_code' => '22019010',
            ];
        } elseif ($companyIndustry === 'cafe_bakery') {
            $payload['cafe_bakery_config'] = [
                'menu_types' => ['standard', 'breakfast', 'evening', 'special'],
            ];
        }

        return $this->sendResponse($payload, 'Product configuration metadata retrieved successfully');
    }

    public function index(Request $request): JsonResponse
    {
        $request->validate(['per_page' => 'sometimes|integer|min:1|max:100', 'search' => 'nullable|string|max:100']);
        $query = Product::catalogFor($this->companyContext($request));

        if ($request->filled('category_id')) {
            $query->where('category_id', $request->category_id);
        }
        if ($request->filled('brand_id')) {
            $query->where('brand_id', $request->brand_id);
        }
        if ($request->filled('search')) {
            $term = $request->search;
            $query->where(function ($q) use ($term) {
                $q->where('name', 'LIKE', "%{$term}%")
                  ->orWhere('code', 'LIKE', "%{$term}%");
            });
        }

        $perPage = (int) $request->input('per_page', 20);
        $products = $query->where('is_active', true)->paginate($perPage);

        return $this->sendResponse(\App\Http\Resources\ProductResource::collection($products->getCollection())->resolve($request), 'Products retrieved successfully', 200, [
            'pagination' => [
                'total' => $products->total(),
                'per_page' => $products->perPage(),
                'current_page' => $products->currentPage(),
                'last_page' => $products->lastPage(),
            ]
        ]);
    }

    public function show(Request $request, int $id): JsonResponse
    {
        $context = $this->companyContext($request);
        $product = Product::catalogFor($context)->with([
            'productWarehouse' => fn ($q) => $q->visibleIn($context)->with([
                'warehouse' => fn ($w) => $w->forCompany($context)->where('branch_id', $context->branchId),
            ]),
        ])->find($id);

        if (!$product) {
            return $this->sendError('Product not found', [], 404);
        }

        return $this->sendResponse((new \App\Http\Resources\ProductResource($product))->resolve($request), 'Product retrieved successfully');
    }

    public function search(Request $request, string $term): JsonResponse
    {
        validator(['term' => $term], ['term' => 'required|string|max:100'])->validate();
        $products = Product::catalogFor($this->companyContext($request), ['products.id', 'products.name', 'products.code', 'products.price', 'products.cost', 'products.image'])
            ->where('is_active', true)
            ->where(function ($q) use ($term) {
                $q->where('name', 'LIKE', "%{$term}%")
                  ->orWhere('code', 'LIKE', "%{$term}%");
            })
            ->limit(20)
            ->get();

        return $this->sendResponse(\App\Http\Resources\ProductResource::collection($products)->resolve($request), 'Search results');
    }

    public function store(Request $request): JsonResponse
    {
        $context = $this->companyContext($request);
        $validated = $request->validate([
            'name' => 'required|string|max:255',
            'print_name' => 'sometimes|nullable|string|max:255',
            'code' => 'sometimes|nullable|string|max:100',
            'type' => 'sometimes|nullable|string|in:standard,combo,digital,service',
            'price' => 'sometimes|nullable|numeric|min:0',
            'cost' => 'sometimes|nullable|numeric|min:0',
            'category_id' => 'sometimes|nullable|integer',
            'brand_id' => 'sometimes|nullable|integer',
            'unit_id' => 'sometimes|nullable|integer',
            'purchase_unit_id' => 'sometimes|nullable|integer',
            'sale_unit_id' => 'sometimes|nullable|integer',
            'alert_quantity' => 'sometimes|nullable|numeric|min:0',
            'hsn_code' => 'sometimes|nullable|string|max:50',
            'product_details' => 'sometimes|nullable|string|max:2000',
            'barcode_symbology' => 'sometimes|nullable|string|max:20',
            'tax_id' => 'sometimes|nullable|integer',
            'tax_method' => 'sometimes|nullable|integer|in:1,2',
            'featured' => 'sometimes|nullable|boolean',
            'product_usage' => 'sometimes|nullable|string|in:composite,sale,purchase',
            'is_water_logistics' => 'sometimes|nullable|boolean',
            'water_vertical_type' => 'sometimes|nullable|string|max:50',
            'billing_mode' => 'sometimes|nullable|string|in:segment,full_load,volume_kl',
            'unload_mode' => 'sometimes|nullable|string|in:compartment_partial,full_load_only,custom_partial',
            'total_volume_kl' => 'sometimes|nullable|numeric|min:0',
            'water_capacity_spec' => 'sometimes|nullable|string|max:50',
            'water_compartment_config' => 'sometimes|nullable|string|max:255',
            'segments' => 'sometimes|nullable|array',
            'segments_json' => 'sometimes|nullable|array',
            'full_load_price' => 'sometimes|nullable|numeric|min:0',
            'rate_per_kl' => 'sometimes|nullable|numeric|min:0',
            'base_km_limit' => 'sometimes|nullable|numeric|min:0',
            'excess_km_rate' => 'sometimes|nullable|numeric|min:0',
            'motor_pump_rate' => 'sometimes|nullable|numeric|min:0',
            'waiting_charge_rate' => 'sometimes|nullable|numeric|min:0',
        ]);

        $data = $this->prepareBulkWaterProductPayload($request, $validated, (int) $context->companyId, null);
        $data['company_id'] = $context->companyId;
        if (Schema::hasColumn('products', 'branch_id')) {
            $data['branch_id'] = $context->branchId;
        }
        $data['is_active'] = $request->boolean('is_active', true);

        // Ensure unique code per branch
        $existing = Product::forBranch($context)->where('code', $data['code'])->first();
        if ($existing) {
            return $this->sendError('Product code / SKU already exists in this branch.', [], 422);
        }

        $product = Product::create($data);

        // Initial warehouse stock if provided (must belong to active branch)
        if ($request->filled('initial_stock') && $request->filled('warehouse_id')) {
            $qty = (float) $request->input('initial_stock', 0);
            $warehouseId = (int) $request->input('warehouse_id');
            $ownsWarehouse = \App\Models\Warehouse::accessibleInBranch($context->companyId, $context->branchId)->whereKey($warehouseId)->exists();
            if ($qty > 0 && $ownsWarehouse) {
                \App\Models\Product_Warehouse::create([
                    'product_id' => $product->id,
                    'warehouse_id' => $warehouseId,
                    'qty' => $qty,
                    'price' => $product->price,
                    'company_id' => $context->companyId,
                    'branch_id' => $context->branchId,
                ]);
            }
        }

        return $this->sendResponse((new \App\Http\Resources\ProductResource($product->fresh()))->resolve($request), 'Product created successfully', 201);
    }

    public function update(Request $request, int $id): JsonResponse
    {
        $context = $this->companyContext($request);
        $product = Product::forBranch($context)->find($id);
        if (!$product) {
            return $this->sendError('Product not found in this branch.', [], 404);
        }

        $validated = $request->validate([
            'name' => 'sometimes|required|string|max:255',
            'print_name' => 'sometimes|nullable|string|max:255',
            'code' => 'sometimes|required|string|max:100',
            'type' => 'sometimes|nullable|string|in:standard,combo,digital,service',
            'price' => 'sometimes|nullable|numeric|min:0',
            'cost' => 'sometimes|nullable|numeric|min:0',
            'category_id' => 'sometimes|nullable|integer',
            'brand_id' => 'sometimes|nullable|integer',
            'unit_id' => 'sometimes|nullable|integer',
            'purchase_unit_id' => 'sometimes|nullable|integer',
            'sale_unit_id' => 'sometimes|nullable|integer',
            'alert_quantity' => 'sometimes|nullable|numeric|min:0',
            'hsn_code' => 'sometimes|nullable|string|max:50',
            'product_details' => 'sometimes|nullable|string|max:2000',
            'tax_id' => 'sometimes|nullable|integer',
            'tax_method' => 'sometimes|nullable|integer|in:1,2',
            'featured' => 'sometimes|nullable|boolean',
            'product_usage' => 'sometimes|nullable|string|in:composite,sale,purchase',
            'is_water_logistics' => 'sometimes|nullable|boolean',
            'water_vertical_type' => 'sometimes|nullable|string|max:50',
            'billing_mode' => 'sometimes|nullable|string|in:segment,full_load,volume_kl',
            'unload_mode' => 'sometimes|nullable|string|in:compartment_partial,full_load_only,custom_partial',
            'total_volume_kl' => 'sometimes|nullable|numeric|min:0',
            'water_capacity_spec' => 'sometimes|nullable|string|max:50',
            'water_compartment_config' => 'sometimes|nullable|string|max:255',
            'segments' => 'sometimes|nullable|array',
            'segments_json' => 'sometimes|nullable|array',
            'full_load_price' => 'sometimes|nullable|numeric|min:0',
            'rate_per_kl' => 'sometimes|nullable|numeric|min:0',
            'base_km_limit' => 'sometimes|nullable|numeric|min:0',
            'excess_km_rate' => 'sometimes|nullable|numeric|min:0',
            'motor_pump_rate' => 'sometimes|nullable|numeric|min:0',
            'waiting_charge_rate' => 'sometimes|nullable|numeric|min:0',
        ]);

        $data = $this->prepareBulkWaterProductPayload($request, $validated, (int) $context->companyId, $product);
        if ($request->has('is_active')) {
            $data['is_active'] = $request->boolean('is_active');
        }

        $product->update($data);

        return $this->sendResponse((new \App\Http\Resources\ProductResource($product->fresh()))->resolve($request), 'Product updated successfully');
    }

    /**
     * Normalize segment-wise / volume-specific bulk water product payloads cleanly,
     * preserving full compatibility for standard non-water products.
     */
    private function prepareBulkWaterProductPayload(Request $request, array $data, int $companyId, ?Product $existing = null): array
    {
        $dispatch = app(FleetDispatchService::class);
        $hasSegmentsInput = array_key_exists('segments', $data) || array_key_exists('segments_json', $data);
        $rawSegments = $data['segments'] ?? $data['segments_json'] ?? null;
        unset($data['segments']);

        $companyIndustry = $this->resolveCompanyIndustry($companyId);
        $reqWaterType = strtolower(trim((string) ($data['water_vertical_type'] ?? '')));
        $reqIsWater = array_key_exists('is_water_logistics', $data) && filter_var($data['is_water_logistics'], FILTER_VALIDATE_BOOLEAN);
        $hasBulkTankerFields = $hasSegmentsInput
            || ($data['billing_mode'] ?? null) === Product::BILLING_SEGMENT
            || !empty($data['unload_mode'])
            || (isset($data['total_volume_kl']) && (float) $data['total_volume_kl'] > 0)
            || (isset($data['full_load_price']) && (float) $data['full_load_price'] > 0);
        $reqKitchenId = $data['kitchen_id'] ?? $request->input('kitchen_id');
        $reqIsAddon = $data['is_addon'] ?? $request->input('is_addon');
        $reqMenuType = $data['menu_type'] ?? $request->input('menu_type');
        $hasCafeFields = !empty($reqKitchenId)
            || (!empty($reqIsAddon) && filter_var($reqIsAddon, FILTER_VALIDATE_BOOLEAN))
            || (!empty($reqMenuType) && strtolower(trim((string) $reqMenuType)) !== 'standard');

        // Strict cross-vertical gating: Bulk Water vs 20L Packaged Water vs Cafe Bakery vs General
        if ($companyIndustry !== 'cafe_bakery' && $hasCafeFields) {
            throw ValidationException::withMessages([
                'menu_type' => ['Bakery / kitchen POS fields are strictly disabled outside Cafe & Bakery companies.'],
            ]);
        }

        if ($companyIndustry === 'bulk_water') {
            if ($reqWaterType === 'packaged_water') {
                throw ValidationException::withMessages([
                    'water_vertical_type' => ['20L Packaged Water Can options are strictly disabled for Bulk Water Tanker companies.'],
                ]);
            }
            unset($data['kitchen_id'], $data['menu_type'], $data['is_addon']);
        } elseif ($companyIndustry === 'packaged_water') {
            if ($reqWaterType === 'bulk_water' || $hasBulkTankerFields) {
                throw ValidationException::withMessages([
                    'water_vertical_type' => ['Bulk Water Tanker segment options are strictly disabled for 20L Packaged Water Can companies.'],
                ]);
            }
            $data['is_water_logistics'] = true;
            $data['water_vertical_type'] = 'packaged_water';
            if (empty($data['hsn_code']) && empty($existing?->hsn_code)) {
                $data['hsn_code'] = '22019010';
            }
            unset(
                $data['billing_mode'],
                $data['unload_mode'],
                $data['total_volume_kl'],
                $data['segments_json'],
                $data['full_load_price'],
                $data['rate_per_kl'],
                $data['kitchen_id'],
                $data['menu_type'],
                $data['is_addon']
            );
        } elseif ($companyIndustry === 'cafe_bakery') {
            if ($reqIsWater || $reqWaterType !== '' || $hasBulkTankerFields) {
                throw ValidationException::withMessages([
                    'is_water_logistics' => ['Water logistics options are strictly disabled for Cafe & Bakery companies.'],
                ]);
            }
            unset(
                $data['is_water_logistics'],
                $data['water_vertical_type'],
                $data['billing_mode'],
                $data['unload_mode'],
                $data['total_volume_kl'],
                $data['water_capacity_spec'],
                $data['water_compartment_config'],
                $data['segments_json'],
                $data['full_load_price'],
                $data['rate_per_kl'],
                $data['base_km_limit'],
                $data['excess_km_rate'],
                $data['motor_pump_rate'],
                $data['waiting_charge_rate']
            );
        } elseif ($reqWaterType !== '' || $hasBulkTankerFields || $reqIsWater) {
            throw ValidationException::withMessages([
                'is_water_logistics' => ['Water tanker/can configuration is only available for Bulk Water or Packaged Water company profiles.'],
            ]);
        }

        $isBulkWater = $companyIndustry === 'bulk_water';

        if ($isBulkWater) {
            $data['is_water_logistics'] = true;
            $data['water_vertical_type'] = $data['water_vertical_type'] ?? ($existing?->water_vertical_type ?: 'bulk_water');
            if (empty($data['hsn_code']) && empty($existing?->hsn_code)) {
                $data['hsn_code'] = '22019090';
            }

            $ratePerKl = array_key_exists('rate_per_kl', $data)
                ? ($data['rate_per_kl'] !== null ? round((float) $data['rate_per_kl'], 2) : null)
                : ($existing?->rate_per_kl !== null ? (float) $existing->rate_per_kl : null);
            $fullLoadPrice = array_key_exists('full_load_price', $data)
                ? ($data['full_load_price'] !== null ? round((float) $data['full_load_price'], 2) : null)
                : ($existing?->full_load_price !== null ? (float) $existing->full_load_price : null);

            $segments = is_array($rawSegments)
                ? $dispatch->normalizeProductSegments($rawSegments, $ratePerKl)
                : (is_array($existing?->segments_json) ? $existing->segments_json : []);

            $hasSegPrices = collect($segments)->contains(fn ($s) => is_array($s) && isset($s['price']) && (float) $s['price'] > 0);
            $billingMode = strtolower(trim((string) ($data['billing_mode'] ?? ($existing?->billing_mode ?? ''))));
            if (!in_array($billingMode, [Product::BILLING_SEGMENT, Product::BILLING_FULL_LOAD, Product::BILLING_VOLUME_KL], true)) {
                $billingMode = (!empty($segments) && $hasSegPrices)
                    ? Product::BILLING_SEGMENT
                    : ($fullLoadPrice > 0 && empty($segments) ? Product::BILLING_FULL_LOAD : Product::BILLING_VOLUME_KL);
            }
            $data['billing_mode'] = $billingMode;

            $unloadMode = strtolower(trim((string) ($data['unload_mode'] ?? ($existing?->unload_mode ?? ''))));
            if (!in_array($unloadMode, ['compartment_partial', 'full_load_only', 'custom_partial'], true)) {
                $unloadMode = count($segments) >= 2 ? 'compartment_partial' : 'full_load_only';
            }
            $data['unload_mode'] = $unloadMode;

            $totalVolumeKl = !empty($segments)
                ? round(array_sum(array_map(fn ($s) => (float) ($s['volume_kl'] ?? $s['capacity_kl'] ?? 0), $segments)), 2)
                : round((float) ($data['total_volume_kl'] ?? ($existing?->total_volume_kl ?? 0)), 2);

            if ($hasSegmentsInput || (!empty($segments) && $existing === null)) {
                $data['segments_json'] = !empty($segments) ? array_values($segments) : null;
            }
            if ($totalVolumeKl > 0) {
                $data['total_volume_kl'] = $totalVolumeKl;
                $data['water_capacity_spec'] = $data['water_capacity_spec'] ?? (rtrim(rtrim(number_format($totalVolumeKl, 2, '.', ''), '0'), '.') . 'KL');
            }
            if (empty($data['water_compartment_config']) && ($totalVolumeKl > 0 || !empty($segments))) {
                $data['water_compartment_config'] = $dispatch->buildSegmentConfigSummary($segments, $billingMode, $unloadMode, $totalVolumeKl, $fullLoadPrice);
            }

            $segPriceSum = round(array_sum(array_map(fn ($s) => (float) ($s['price'] ?? 0), $segments)), 2);
            if (!isset($data['price']) || (float) $data['price'] <= 0) {
                if ($fullLoadPrice !== null && $fullLoadPrice > 0) {
                    $data['price'] = $fullLoadPrice;
                } elseif ($segPriceSum > 0) {
                    $data['price'] = $segPriceSum;
                } elseif ($ratePerKl !== null && $ratePerKl > 0) {
                    $data['price'] = $totalVolumeKl > 0 && $billingMode !== Product::BILLING_VOLUME_KL
                        ? round($ratePerKl * $totalVolumeKl, 2)
                        : $ratePerKl;
                } else {
                    $data['price'] = $existing ? (float) $existing->price : 0.0;
                }
            }

            if ($existing === null) {
                $defaults = $dispatch->ensureBulkWaterCatalogDefaults($companyId);
                if (empty($data['category_id'])) {
                    $data['category_id'] = $defaults['category_id'];
                }
                if (empty($data['unit_id'])) {
                    $prefCode = match ($billingMode) {
                        Product::BILLING_SEGMENT => 'SEG',
                        Product::BILLING_FULL_LOAD => 'LOAD',
                        default => 'KL',
                    };
                    $data['unit_id'] = $defaults['unit_ids'][$prefCode] ?? ($defaults['unit_ids']['KL'] ?? 1);
                }
                if (empty($data['type'])) {
                    $data['type'] = 'service';
                }
            }
        }

        if ($existing === null) {
            if (empty($data['code'])) {
                $volPrefix = !empty($data['total_volume_kl'])
                    ? rtrim(rtrim(number_format((float) $data['total_volume_kl'], 1, '.', ''), '0'), '.') . 'KL-'
                    : '';
                $basePrefix = strtoupper(substr(preg_replace('/[^A-Za-z0-9]/', '', (string) ($data['name'] ?? 'PRD')) ?: 'PRD', 0, 4));
                $code = ($isBulkWater ? 'BW-' . $volPrefix : $basePrefix . '-') . random_int(1000, 9999);
                while (DB::table('products')->where('company_id', $companyId)->where('code', $code)->exists()) {
                    $code .= '-' . random_int(10, 99);
                }
                $data['code'] = $code;
            }
            $data['print_name'] = $data['print_name'] ?? ($data['name'] ?? 'Product');
            $data['type'] = $data['type'] ?? 'standard';
            $data['barcode_symbology'] = $data['barcode_symbology'] ?? 'C128';
            $data['cost'] = isset($data['cost']) && $data['cost'] !== null ? round((float) $data['cost'], 2) : 0.0;
            $data['price'] = isset($data['price']) && $data['price'] !== null ? round((float) $data['price'], 2) : 0.0;

            if (empty($data['category_id'])) {
                $data['category_id'] = (int) (DB::table('categories')->where('company_id', $companyId)->orderBy('id')->value('id')
                    ?? DB::table('categories')->orderBy('id')->value('id')
                    ?? 1);
            }
            if (empty($data['unit_id'])) {
                $data['unit_id'] = (int) (DB::table('units')->where('company_id', $companyId)->orderBy('id')->value('id')
                    ?? DB::table('units')->orderBy('id')->value('id')
                    ?? 1);
            }
            $data['purchase_unit_id'] = $data['purchase_unit_id'] ?? $data['unit_id'];
            $data['sale_unit_id'] = $data['sale_unit_id'] ?? $data['unit_id'];
        } else {
            if (isset($data['unit_id']) && !isset($data['sale_unit_id'])) {
                $data['sale_unit_id'] = $data['unit_id'];
            }
            if (isset($data['unit_id']) && !isset($data['purchase_unit_id'])) {
                $data['purchase_unit_id'] = $data['unit_id'];
            }
        }

        // Filter out keys not present in SQLite/MySQL schema in minimal test environments
        $cols = array_flip(Schema::getColumnListing('products'));
        return array_intersect_key($data, $cols);
    }
}
