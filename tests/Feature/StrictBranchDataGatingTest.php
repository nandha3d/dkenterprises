<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Company;
use App\Models\CompanyBranch;
use App\Models\Customer;
use App\Models\Expense;
use App\Models\ExpenseCategory;
use App\Models\Product;
use App\Models\Purchase;
use App\Models\Sale;
use App\Models\Supplier;
use App\Models\User;
use App\Models\Warehouse;
use App\Services\Platform\CompanyContext;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Tests\TestCase;

class StrictBranchDataGatingTest extends TestCase
{
    use DatabaseTransactions;

    private function createTwoBranchFixture(): array
    {
        $admin = User::where('role_id', '<=', 2)->orderBy('id')->firstOrFail();
        $companyId = (int) (DB::table('companies')->where('status', 'active')->orderBy('id')->value('id') ?? 1);
        $currencyId = (int) (DB::table('currencies')->orderBy('id')->value('id') ?? 1);
        $fyId = (int) DB::table('fiscal_years')
            ->where('company_id', $companyId)
            ->orderByDesc('id')
            ->value('id');
        if (!$fyId) {
            $fyId = DB::table('fiscal_years')->insertGetId([
                'company_id' => $companyId,
                'name' => 'FY Test',
                'start_date' => '2026-01-01',
                'end_date' => '2026-12-31',
                'status' => 'open',
                'is_closed' => 0,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }

        $groupId = (int) (DB::table('customer_groups')->orderBy('id')->value('id') ?: 1);
        $unitId = (int) (DB::table('units')->where('is_active', true)->orderBy('id')->value('id') ?: 1);
        $accountId = (int) (DB::table('accounts')->where('company_id', $companyId)->orderBy('id')->value('id')
            ?: DB::table('accounts')->orderBy('id')->value('id') ?: 1);
        $billerId = (int) (DB::table('billers')->where('company_id', $companyId)->orderBy('id')->value('id')
            ?: DB::table('billers')->orderBy('id')->value('id') ?: 1);

        $b1Id = DB::table('company_branches')->insertGetId([
            'company_id' => $companyId,
            'code' => 'CAFE-B1-' . rand(100, 999),
            'name' => 'Aran Cafe Test 1',
            'branch_type' => 'branch',
            'is_active' => 1,
            'pos_colors_json' => json_encode(['header_bg' => '#112233']),
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $b2Id = DB::table('company_branches')->insertGetId([
            'company_id' => $companyId,
            'code' => 'CAFE-B2-' . rand(100, 999),
            'name' => 'Aran Cafe Test 2',
            'branch_type' => 'branch',
            'is_active' => 1,
            'pos_colors_json' => json_encode(['header_bg' => '#445566']),
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        foreach ([$b1Id, $b2Id] as $bid) {
            DB::table('company_user_branches')->insertOrIgnore([
                'company_id' => $companyId,
                'user_id' => $admin->id,
                'branch_id' => $bid,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }

        $wh1Id = DB::table('warehouses')->insertGetId([
            'name' => 'WH Branch One',
            'phone' => '9000000011',
            'address' => 'Road 1',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b1Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $wh2Id = DB::table('warehouses')->insertGetId([
            'name' => 'WH Branch Two',
            'phone' => '9000000022',
            'address' => 'Road 2',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b2Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $cat1Id = DB::table('categories')->insertGetId([
            'name' => 'B1 Masala Tea',
            'company_id' => $companyId,
            'branch_id' => $b1Id,
            'is_active' => 1,
            'color_hex' => '#FF0000',
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $cat2Id = DB::table('categories')->insertGetId([
            'name' => 'B2 Filter Coffee',
            'company_id' => $companyId,
            'branch_id' => $b2Id,
            'is_active' => 1,
            'color_hex' => '#00AA55',
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $prod1Id = DB::table('products')->insertGetId([
            'name' => 'B1 Signature Bun',
            'code' => 'B1-BUN-' . rand(100, 999),
            'type' => 'standard',
            'barcode_symbology' => 'C128',
            'category_id' => $cat1Id,
            'unit_id' => $unitId,
            'purchase_unit_id' => $unitId,
            'sale_unit_id' => $unitId,
            'cost' => 15,
            'price' => 30,
            'qty' => 25,
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b1Id,
            'pos_color_hex' => '#AA1122',
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $prod2Id = DB::table('products')->insertGetId([
            'name' => 'B2 Cold Brew',
            'code' => 'B2-BREW-' . rand(100, 999),
            'type' => 'standard',
            'barcode_symbology' => 'C128',
            'category_id' => $cat2Id,
            'unit_id' => $unitId,
            'purchase_unit_id' => $unitId,
            'sale_unit_id' => $unitId,
            'cost' => 40,
            'price' => 90,
            'qty' => 12,
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b2Id,
            'pos_color_hex' => '#2244CC',
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        DB::table('product_warehouse')->insert([
            ['product_id' => $prod1Id, 'warehouse_id' => $wh1Id, 'qty' => 25, 'price' => 30, 'company_id' => $companyId, 'created_at' => now(), 'updated_at' => now()],
            ['product_id' => $prod2Id, 'warehouse_id' => $wh2Id, 'qty' => 12, 'price' => 90, 'company_id' => $companyId, 'created_at' => now(), 'updated_at' => now()],
        ]);

        $cust1Id = DB::table('customers')->insertGetId([
            'customer_group_id' => $groupId,
            'name' => 'B1 Customer Alpha',
            'phone_number' => '9111111111',
            'address' => 'Addr 1',
            'city' => 'Erode',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b1Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $cust2Id = DB::table('customers')->insertGetId([
            'customer_group_id' => $groupId,
            'name' => 'B2 Customer Beta',
            'phone_number' => '9222222222',
            'address' => 'Addr 2',
            'city' => 'Erode',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b2Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $sup1Id = DB::table('suppliers')->insertGetId([
            'name' => 'B1 Dairy Vendor',
            'company_name' => 'B1 Dairy Vendor',
            'phone_number' => '9333333331',
            'address' => 'S1',
            'city' => 'Erode',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b1Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $sup2Id = DB::table('suppliers')->insertGetId([
            'name' => 'B2 Coffee Roaster',
            'company_name' => 'B2 Coffee Roaster',
            'phone_number' => '9333333332',
            'address' => 'S2',
            'city' => 'Erode',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b2Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $expCat1Id = DB::table('expense_categories')->insertGetId([
            'code' => 'EXPB1-' . rand(100, 999),
            'name' => 'B1 Milk Expense',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b1Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $expCat2Id = DB::table('expense_categories')->insertGetId([
            'code' => 'EXPB2-' . rand(100, 999),
            'name' => 'B2 Beans Expense',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $b2Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $exp1Id = DB::table('expenses')->insertGetId([
            'reference_no' => 'EXP-B1-' . rand(100, 999),
            'expense_category_id' => $expCat1Id,
            'warehouse_id' => $wh1Id,
            'account_id' => $accountId,
            'user_id' => $admin->id,
            'amount' => 125.00,
            'note' => 'Branch 1 Expense Note',
            'company_id' => $companyId,
            'branch_id' => $b1Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $exp2Id = DB::table('expenses')->insertGetId([
            'reference_no' => 'EXP-B2-' . rand(100, 999),
            'expense_category_id' => $expCat2Id,
            'warehouse_id' => $wh2Id,
            'account_id' => $accountId,
            'user_id' => $admin->id,
            'amount' => 340.00,
            'note' => 'Branch 2 Expense Note',
            'company_id' => $companyId,
            'branch_id' => $b2Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        DB::table('sales')->insert([
            [
                'reference_no' => 'POS-B1-' . rand(100, 999),
                'user_id' => $admin->id,
                'customer_id' => $cust1Id,
                'warehouse_id' => $wh1Id,
                'biller_id' => $billerId,
                'item' => 1,
                'total_qty' => 1,
                'total_discount' => 0,
                'total_tax' => 0,
                'total_price' => 30,
                'grand_total' => 30,
                'currency_id' => $currencyId,
                'exchange_rate' => 1,
                'sale_status' => 1,
                'payment_status' => 4,
                'paid_amount' => 30,
                'company_id' => $companyId,
                'branch_id' => $b1Id,
                'financial_year_id' => $fyId,
                'created_at' => now(),
                'updated_at' => now(),
            ],
            [
                'reference_no' => 'POS-B2-' . rand(100, 999),
                'user_id' => $admin->id,
                'customer_id' => $cust2Id,
                'warehouse_id' => $wh2Id,
                'biller_id' => $billerId,
                'item' => 1,
                'total_qty' => 1,
                'total_discount' => 0,
                'total_tax' => 0,
                'total_price' => 90,
                'grand_total' => 90,
                'currency_id' => $currencyId,
                'exchange_rate' => 1,
                'sale_status' => 1,
                'payment_status' => 4,
                'paid_amount' => 90,
                'company_id' => $companyId,
                'branch_id' => $b2Id,
                'financial_year_id' => $fyId,
                'created_at' => now(),
                'updated_at' => now(),
            ],
        ]);

        $staffB2 = User::create([
            'name' => 'Branch2 Cashier ' . rand(100, 999),
            'email' => 'b2cashier_' . uniqid() . '@erp.local',
            'phone' => '98' . random_int(10000000, 99999999),
            'phone_number' => '98' . random_int(10000000, 99999999),
            'password' => Hash::make('Secret@1234'),
            'role_id' => 4,
            'warehouse_id' => $wh2Id,
            'is_active' => 1,
            'is_deleted' => 0,
        ]);
        DB::table('company_user')->insert([
            'company_id' => $companyId,
            'user_id' => $staffB2->id,
            'is_default' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        DB::table('company_user_branches')->insert([
            'company_id' => $companyId,
            'user_id' => $staffB2->id,
            'branch_id' => $b2Id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        return compact(
            'admin', 'staffB2', 'companyId', 'fyId', 'b1Id', 'b2Id', 'wh1Id', 'wh2Id',
            'cat1Id', 'cat2Id', 'prod1Id', 'prod2Id', 'cust1Id', 'cust2Id',
            'sup1Id', 'sup2Id', 'expCat1Id', 'expCat2Id', 'exp1Id', 'exp2Id'
        );
    }

    public function test_branch_1_and_branch_2_catalogs_parties_expenses_and_pos_are_strictly_isolated(): void
    {
        $f = $this->createTwoBranchFixture();
        $hB1 = ['X-Company-ID' => (string) $f['companyId'], 'X-Branch-ID' => (string) $f['b1Id'], 'X-Financial-Year-ID' => (string) $f['fyId']];
        $hB2 = ['X-Company-ID' => (string) $f['companyId'], 'X-Branch-ID' => (string) $f['b2Id'], 'X-Financial-Year-ID' => (string) $f['fyId']];

        // 1. POS Bootstrap: Branch 1 vs Branch 2 see ONLY their own products, categories, customers, warehouses, and colors
        $pos1 = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)->getJson('/api/v1/pos/bootstrap')->assertOk();
        $pos1Prods = collect($pos1->json('data.products'))->pluck('name')->all();
        $pos1Cats = collect($pos1->json('data.categories'))->pluck('name')->all();
        $pos1Custs = collect($pos1->json('data.customers'))->pluck('name')->all();
        $pos1Whs = collect($pos1->json('data.warehouses'))->pluck('id')->all();
        $this->assertContains('B1 Signature Bun', $pos1Prods);
        $this->assertNotContains('B2 Cold Brew', $pos1Prods);
        $this->assertContains('B1 Masala Tea', $pos1Cats);
        $this->assertNotContains('B2 Filter Coffee', $pos1Cats);
        $this->assertContains('B1 Customer Alpha', $pos1Custs);
        $this->assertNotContains('B2 Customer Beta', $pos1Custs);
        $this->assertContains($f['wh1Id'], $pos1Whs);
        $this->assertNotContains($f['wh2Id'], $pos1Whs);
        $this->assertSame('#112233', $pos1->json('data.pos_colors.header_bg'));

        $pos2 = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB2)->getJson('/api/v1/pos/bootstrap')->assertOk();
        $pos2Prods = collect($pos2->json('data.products'))->pluck('name')->all();
        $pos2Cats = collect($pos2->json('data.categories'))->pluck('name')->all();
        $pos2Custs = collect($pos2->json('data.customers'))->pluck('name')->all();
        $pos2Whs = collect($pos2->json('data.warehouses'))->pluck('id')->all();
        $this->assertContains('B2 Cold Brew', $pos2Prods);
        $this->assertNotContains('B1 Signature Bun', $pos2Prods);
        $this->assertContains('B2 Filter Coffee', $pos2Cats);
        $this->assertNotContains('B1 Masala Tea', $pos2Cats);
        $this->assertContains('B2 Customer Beta', $pos2Custs);
        $this->assertNotContains('B1 Customer Alpha', $pos2Custs);
        $this->assertContains($f['wh2Id'], $pos2Whs);
        $this->assertNotContains($f['wh1Id'], $pos2Whs);
        $this->assertSame('#445566', $pos2->json('data.pos_colors.header_bg'));

        // 2. Cafe Menu, Products API, Customers, Suppliers, Expenses, Expense Categories
        $menu2 = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB2)->getJson('/api/v1/cafe/menu')->assertOk();
        $menu2Names = collect($menu2->json('data.products'))->pluck('name')->all();
        $this->assertContains('B2 Cold Brew', $menu2Names);
        $this->assertNotContains('B1 Signature Bun', $menu2Names);

        $pApi1 = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)->getJson('/api/v1/products?per_page=100')->assertOk();
        $this->assertContains('B1 Signature Bun', collect($pApi1->json('data'))->pluck('name')->all());
        $this->assertNotContains('B2 Cold Brew', collect($pApi1->json('data'))->pluck('name')->all());

        $custApi2 = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB2)->getJson('/api/v1/customers?per_page=100')->assertOk();
        $this->assertContains('B2 Customer Beta', collect($custApi2->json('data'))->pluck('name')->all());
        $this->assertNotContains('B1 Customer Alpha', collect($custApi2->json('data'))->pluck('name')->all());

        $supApi1 = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)->getJson('/api/v1/suppliers?per_page=100')->assertOk();
        $this->assertContains('B1 Dairy Vendor', collect($supApi1->json('data'))->pluck('name')->all());
        $this->assertNotContains('B2 Coffee Roaster', collect($supApi1->json('data'))->pluck('name')->all());

        $expCat1 = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)->getJson('/api/v1/expenses/categories')->assertOk();
        $this->assertContains('B1 Milk Expense', collect($expCat1->json('data'))->pluck('name')->all());
        $this->assertNotContains('B2 Beans Expense', collect($expCat1->json('data'))->pluck('name')->all());

        // 3. POS Colors save & reset in Branch 1 must NEVER overwrite or wipe Branch 2 colors
        $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)->postJson('/api/v1/pos/colors', [
            'pos_colors' => ['header_bg' => '#ABCDEF'],
        ])->assertOk();
        $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)->postJson('/api/v1/pos/colors', [
            'reset' => true,
        ])->assertOk();

        $this->assertSame('#445566', $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB2)
            ->getJson('/api/v1/pos/bootstrap')->assertOk()->json('data.pos_colors.header_bg'));
        $this->assertSame('#00AA55', DB::table('categories')->where('id', $f['cat2Id'])->value('color_hex'));
        $this->assertSame('#2244CC', DB::table('products')->where('id', $f['prod2Id'])->value('pos_color_hex'));
    }

    public function test_cross_branch_writes_and_ungranted_branch_headers_are_blocked(): void
    {
        $f = $this->createTwoBranchFixture();

        // Single-branch user granted ONLY Branch 2 must get 403 when sending Branch 1 header
        $this->actingAs($f['staffB2'], 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $f['companyId'], 'X-Branch-ID' => (string) $f['b1Id'], 'X-Financial-Year-ID' => (string) $f['fyId']])
            ->getJson('/api/v1/pos/bootstrap')
            ->assertForbidden();

        // Cross-branch update via API (trying to update Branch 2 product while active context is Branch 1) -> 404
        $this->actingAs($f['admin'], 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $f['companyId'], 'X-Branch-ID' => (string) $f['b1Id'], 'X-Financial-Year-ID' => (string) $f['fyId']])
            ->putJson('/api/v1/products/' . $f['prod2Id'], ['name' => 'Tampered'])
            ->assertNotFound();

        // Direct Model/Query-Builder write specifying foreign branch_id under active Branch 1 context throws AuthorizationException
        request()->attributes->set(CompanyContext::class, new CompanyContext($f['companyId'], $f['b1Id'], $f['fyId']));
        $this->actingAs($f['admin']);
        try {
            $this->expectException(AuthorizationException::class);
            Category::create([
                'company_id' => $f['companyId'],
                'branch_id' => $f['b2Id'],
                'name' => 'Cross Branch Category',
                'is_active' => true,
            ]);
        } finally {
            request()->attributes->remove(CompanyContext::class);
        }
    }

    public function test_owner_can_import_items_from_source_branch_to_target_branch_with_full_overrides(): void
    {
        $f = $this->createTwoBranchFixture();
        $hB2 = ['X-Company-ID' => (string) $f['companyId'], 'X-Branch-ID' => (string) $f['b2Id'], 'X-Financial-Year-ID' => (string) $f['fyId']];

        // Non-admin staff must be rejected
        $this->actingAs($f['staffB2'], 'sanctum')->withHeaders($hB2)
            ->getJson('/api/v1/products/branch-import/preview?source_branch_id=' . $f['b1Id'])
            ->assertForbidden();

        // Owner previews Branch 1 items while active branch is Branch 2
        $preview = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB2)
            ->getJson('/api/v1/products/branch-import/preview?source_branch_id=' . $f['b1Id'])
            ->assertOk();
        $previewNames = collect($preview->json('data.products'))->pluck('name')->all();
        $this->assertContains('B1 Signature Bun', $previewNames);

        // Execute import into Branch 2 with overridden Name, Price, Cost, Stock, Category, Color
        $srcProd = collect($preview->json('data.products'))->firstWhere('name', 'B1 Signature Bun');
        $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB2)
            ->postJson('/api/v1/products/branch-import/execute', [
                'source_branch_id' => $f['b1Id'],
                'include_categories' => true,
                'include_expense_categories' => true,
                'override_existing' => true,
                'items' => [
                    [
                        'source_product_id' => $srcProd['id'],
                        'name' => 'B2 Oven Fresh Bun',
                        'category_name' => 'B2 Artisan Bakery',
                        'code' => $srcProd['code'],
                        'price' => 45.0,
                        'cost' => 18.0,
                        'opening_qty' => 40,
                        'alert_quantity' => 8,
                        'pos_color_hex' => '#12AA88',
                    ],
                ],
            ])
            ->assertOk()
            ->assertJsonPath('data.created_products', 1);

        // Source Branch 1 item remains untouched at original name & price
        $this->assertSame('B1 Signature Bun', DB::table('products')->where('id', $f['prod1Id'])->value('name'));
        $this->assertEquals(30.0, (float) DB::table('products')->where('id', $f['prod1Id'])->value('price'));

        // Target Branch 2 POS bootstrap now sees the newly imported overridden item
        $pos2 = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB2)->getJson('/api/v1/pos/bootstrap')->assertOk();
        $imported = collect($pos2->json('data.products'))->firstWhere('name', 'B2 Oven Fresh Bun');
        $this->assertNotNull($imported);
        $this->assertEquals(45.0, (float) $imported['price']);
        $this->assertEquals(40.0, (float) $imported['stock_qty']);
        $this->assertSame('#12AA88', $imported['pos_color_hex']);

        // Also test preview + execute when logged into populated Branch 1 pushing directly to Branch 2 via target_branch_id
        DB::table('products')->where('company_id', $f['companyId'])->where('branch_id', '!=', $f['b1Id'])->delete();
        $hB1 = ['X-Company-ID' => (string) $f['companyId'], 'X-Branch-ID' => (string) $f['b1Id'], 'X-Financial-Year-ID' => (string) $f['fyId']];
        $smartPreview = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)
            ->getJson('/api/v1/products/branch-import/preview')
            ->assertOk();
        $this->assertSame($f['b1Id'], (int) $smartPreview->json('data.selected_source_branch_id'));
        $this->assertNotSame($f['b1Id'], (int) $smartPreview->json('data.selected_target_branch_id'));
        $this->assertContains('B1 Signature Bun', collect($smartPreview->json('data.products'))->pluck('name')->all());

        // Explicitly choosing Branch 2 as target_branch_id while logged into Branch 1
        $explicitPreview = $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)
            ->getJson('/api/v1/products/branch-import/preview?target_branch_id=' . $f['b2Id'])
            ->assertOk();
        $this->assertSame($f['b1Id'], (int) $explicitPreview->json('data.selected_source_branch_id'));
        $this->assertSame($f['b2Id'], (int) $explicitPreview->json('data.selected_target_branch_id'));
        $this->assertContains('B1 Signature Bun', collect($explicitPreview->json('data.products'))->pluck('name')->all());

        $this->actingAs($f['admin'], 'sanctum')->withHeaders($hB1)
            ->postJson('/api/v1/products/branch-import/execute', [
                'source_branch_id' => $f['b1Id'],
                'target_branch_id' => $f['b2Id'],
                'include_categories' => true,
                'override_existing' => true,
                'items' => [
                    [
                        'source_product_id' => $f['prod1Id'],
                        'name' => 'Push B2 Bun',
                        'code' => 'PUSH-B2-1',
                        'price' => 52.0,
                        'cost' => 20.0,
                        'opening_qty' => 25,
                    ],
                ],
            ])
            ->assertOk()
            ->assertJsonPath('data.target_branch_id', $f['b2Id'])
            ->assertJsonPath('data.created_products', 1);

        $this->assertNotNull(
            DB::table('products')->where('company_id', $f['companyId'])->where('branch_id', $f['b2Id'])->where('name', 'Push B2 Bun')->first()
        );
        $this->assertNull(
            DB::table('products')->where('company_id', $f['companyId'])->where('branch_id', $f['b1Id'])->where('name', 'Push B2 Bun')->first()
        );
    }
}
