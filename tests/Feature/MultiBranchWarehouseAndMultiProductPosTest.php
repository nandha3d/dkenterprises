<?php

namespace Tests\Feature;

use App\Models\Company;
use App\Models\CompanyBranch;
use App\Models\User;
use App\Models\Warehouse;
use App\Services\ERP\CompanyWriteGuard;
use App\Services\Platform\CompanyContext;
use App\Services\Platform\CompanySetupService;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\ValidationException;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class MultiBranchWarehouseAndMultiProductPosTest extends TestCase
{
    use DatabaseTransactions;

    public function test_new_branch_auto_creates_default_warehouse_and_pos_works_across_branches_with_shared_warehouses(): void
    {
        $admin = User::findOrFail(1);
        Sanctum::actingAs($admin, ['*']);
        $companyId = (int) (DB::table('products')
            ->join('companies', 'companies.id', '=', 'products.company_id')
            ->where('companies.status', 'active')
            ->where('products.is_active', true)
            ->orderBy('companies.id')
            ->value('companies.id') ?? Company::where('status', 'active')->orderBy('id')->value('id'));
        $company = Company::findOrFail($companyId);
        $mainBranch = CompanyBranch::where('company_id', $company->id)->orderBy('id')->firstOrFail();
        $mainWarehouse = Warehouse::withoutGlobalScope('request_company')
            ->where('company_id', $company->id)
            ->where('branch_id', $mainBranch->id)
            ->first()
            ?? Warehouse::createBranchDefault($company->id, $mainBranch->id);

        $yearId = (int) DB::table('fiscal_years')
            ->where('company_id', $company->id)
            ->where('is_closed', false)
            ->value('id');

        /** @var CompanySetupService $setup */
        $setup = app(CompanySetupService::class);

        // Create a new branch without specifying create_warehouse -> auto-creates default warehouse.
        $suffix = random_int(1000, 9999);
        $branch2 = $setup->branch($admin->id, $company->id, [
            'name' => "Branch Two {$suffix}",
            'code' => "BR2_{$suffix}",
            'branch_type' => 'retail_outlet',
        ]);

        $branch2Warehouse = Warehouse::withoutGlobalScope('request_company')
            ->where('company_id', $company->id)
            ->where('branch_id', $branch2->id)
            ->first();
        $this->assertNotNull($branch2Warehouse);
        $this->assertSame("Branch Two {$suffix} Warehouse", $branch2Warehouse->name);

        $headers = [
            'Accept' => 'application/json',
            'X-Company-ID' => (string) $company->id,
            'X-Branch-ID' => (string) $branch2->id,
            'X-Financial-Year-ID' => (string) $yearId,
        ];

        // Bootstrap ignores stale MAIN warehouse_id and picks branch 2's active warehouse.
        $bootstrapRes = $this->getJson('/api/v1/pos/bootstrap?warehouse_id=' . $mainWarehouse->id, $headers);
        $bootstrapRes->assertOk()->assertJsonPath('success', true);
        $this->assertSame((int) $branch2Warehouse->id, (int) $bootstrapRes->json('data.active_warehouse_id'));

        $productId = (int) (
            $bootstrapRes->json('data.products.0.id')
            ?? DB::table('products')->where('company_id', $company->id)->where('is_active', true)->value('id')
            ?? DB::table('products')->insertGetId([
                'name' => 'POS Test Coffee ' . $suffix,
                'code' => 'POS-COF-' . $suffix,
                'type' => 'standard',
                'barcode_symbology' => 'C128',
                'brand_id' => 1,
                'category_id' => 1,
                'unit_id' => 1,
                'purchase_unit_id' => 1,
                'sale_unit_id' => 1,
                'cost' => 10,
                'price' => 37.50,
                'qty' => 100,
                'alert_quantity' => 5,
                'is_active' => true,
                'company_id' => $company->id,
                'created_at' => now(),
                'updated_at' => now(),
            ])
        );

        // Posting a POS order with stale MAIN warehouse_id falls back cleanly instead of failing branch check.
        $orderRes = $this->postJson('/api/v1/pos/orders', [
            'warehouse_id' => $mainWarehouse->id,
            'order_type' => 'takeaway',
            'payment_method' => 'Cash',
            'paid_amount' => 75,
            'items' => [
                ['product_id' => $productId, 'qty' => 2, 'unit_price' => 37.50],
            ],
        ], $headers);
        $orderRes->assertStatus(201)->assertJsonPath('success', true);
        $this->assertSame((int) $branch2Warehouse->id, (int) $orderRes->json('data.warehouse_id'));

        // Mark MAIN's warehouse as common/shared for branch 2 via API.
        $updateWhRes = $this->putJson("/api/v1/companies/{$company->id}/warehouses/{$mainWarehouse->id}", [
            'is_shared' => true,
            'branch_ids' => [$branch2->id],
        ], $headers);
        $updateWhRes->assertOk()->assertJsonPath('data.warehouse.is_shared', true);

        // Now branch 2 can explicitly transact against MAIN's shared warehouse without branch error.
        $sharedOrderRes = $this->postJson('/api/v1/pos/orders', [
            'warehouse_id' => $mainWarehouse->id,
            'order_type' => 'takeaway',
            'payment_method' => 'Cash',
            'paid_amount' => 110,
            'items' => [
                ['product_id' => $productId, 'qty' => 2, 'unit_price' => 55.00],
            ],
        ], $headers);
        $sharedOrderRes->assertStatus(201)->assertJsonPath('success', true);
        $this->assertSame((int) $mainWarehouse->id, (int) $sharedOrderRes->json('data.warehouse_id'));

        // Unshared warehouse on an unrelated branch 3 stays strictly guarded when asserted directly.
        $branch3 = $setup->branch($admin->id, $company->id, [
            'name' => "Branch Three {$suffix}",
            'code' => "BR3_{$suffix}",
        ]);
        $branch3Warehouse = Warehouse::withoutGlobalScope('request_company')
            ->where('company_id', $company->id)
            ->where('branch_id', $branch3->id)
            ->firstOrFail();

        $this->expectException(ValidationException::class);
        app(CompanyWriteGuard::class)->warehouse(
            $branch3Warehouse->id,
            new CompanyContext($company->id, $branch2->id, $yearId),
            $admin->id,
            true
        );
    }

    public function test_mobile_sale_bill_and_water_can_delivery_support_multiple_products_with_price_override(): void
    {
        $admin = User::findOrFail(1);
        Sanctum::actingAs($admin, ['*']);

        $waterCompanyId = (int) (DB::table('company_industry_settings')
            ->where('profile_key', 'packaged_water')
            ->where('subtype', 'can_distribution')
            ->value('company_id') ?? 2);
        $waterBranchId = (int) (DB::table('company_branches')
            ->where('company_id', $waterCompanyId)
            ->where('is_active', true)
            ->orderBy('id')
            ->value('id') ?? 1);
        $waterYearId = (int) (DB::table('fiscal_years')
            ->where('company_id', $waterCompanyId)
            ->where('is_closed', false)
            ->value('id') ?? 1);

        $headers = [
            'Accept' => 'application/json',
            'X-Company-ID' => (string) $waterCompanyId,
            'X-Branch-ID' => (string) $waterBranchId,
            'X-Financial-Year-ID' => (string) $waterYearId,
        ];

        $products = DB::table('products')
            ->where('company_id', $waterCompanyId)
            ->where('is_active', true)
            ->orderBy('id')
            ->limit(2)
            ->pluck('id')
            ->all();

        $product1Id = (int) ($products[0] ?? 1);
        $product2Id = (int) ($products[1] ?? $product1Id);

        // 1. Multi-product quick sale bill with unit price overrides
        $saleRes = $this->postJson('/api/v1/sales', [
            'customer_name' => 'Ramesh',
            'payment_mode' => 'Cash',
            'grand_total' => 290,
            'paid_amount' => 290,
            'client_timestamp' => now()->toIso8601String(),
            'items' => [
                ['product_id' => $product1Id, 'item_name' => '20L Can', 'qty' => 2, 'unit_price' => 55],
                ['product_id' => $product2Id, 'item_name' => '500ml Case', 'qty' => 3, 'unit_price' => 60],
            ],
        ], $headers);
        $saleRes->assertStatus(201)->assertJsonPath('success', true);
        $saleId = (int) $saleRes->json('data.id');
        $this->assertDatabaseHas('sales', [
            'id' => $saleId,
            'item' => 2,
            'grand_total' => 290,
        ]);
        $this->assertSame(2, DB::table('product_sales')->where('sale_id', $saleId)->count());
        $this->assertDatabaseHas('product_sales', [
            'sale_id' => $saleId,
            'product_id' => $product2Id,
            'net_unit_price' => 60,
            'total' => 180,
        ]);

        // 2. Multi-product Water Can Delivery with independent SKU rates
        $routeId = (int) (DB::table('water_can_routes')
            ->where('company_id', $waterCompanyId)
            ->value('id')
            ?: DB::table('water_can_routes')->insertGetId([
                'company_id' => $waterCompanyId,
                'route_name' => 'Multi-SKU Route',
                'driver_name' => 'Ravi',
                'vehicle_no' => 'TN-33-AB-1111',
                'daily_avg_cans' => 100,
                'is_active' => true,
                'created_at' => now(),
                'updated_at' => now(),
            ]));

        $deliveryRes = $this->postJson('/api/v1/water/can-deliveries', [
            'route_id' => $routeId,
            'customer_name' => 'One Cup',
            'item_category' => 'water_can',
            'empty_cans_returned' => 10,
            'payment_mode' => 'Cash',
            'paid_amount' => 875,
            'items' => [
                ['name' => '20L Can', 'can_size' => '20L Can', 'qty' => 10, 'unit_price' => 35],
                ['name' => '1L Box', 'can_size' => '1L Box', 'qty' => 2, 'unit_price' => 120],
                ['name' => '500ml Box', 'can_size' => '500ml Box', 'qty' => 3, 'unit_price' => 95],
            ],
        ], $headers);
        $deliveryRes->assertStatus(201)->assertJsonPath('success', true);
        $deliveryId = (int) $deliveryRes->json('data.id');
        $this->assertDatabaseHas('water_can_deliveries', [
            'id' => $deliveryId,
            'cans_delivered' => 15,
            'total_amount' => 875,
        ]);
        if (Schema::hasColumn('water_can_deliveries', 'items_json')) {
            $storedJson = DB::table('water_can_deliveries')->where('id', $deliveryId)->value('items_json');
            $decoded = json_decode((string) $storedJson, true);
            $this->assertCount(3, $decoded);
        }
    }
}
