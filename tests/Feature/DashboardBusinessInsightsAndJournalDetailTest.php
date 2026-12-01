<?php

namespace Tests\Feature;

use App\Models\Company;
use App\Models\CompanyBranch;
use App\Models\User;
use App\Models\Warehouse;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class DashboardBusinessInsightsAndJournalDetailTest extends TestCase
{
    use DatabaseTransactions;

    public function test_mobile_financials_returns_business_insights_and_tappable_journal_details(): void
    {
        $suffix = random_int(1000, 9999);
        $company = Company::where('status', 'active')->orderBy('id')->firstOrFail();
        $branch = CompanyBranch::where('company_id', $company->id)->orderBy('id')->firstOrFail();
        $warehouse = Warehouse::withoutGlobalScope('request_company')
            ->where('company_id', $company->id)
            ->firstOrFail();
        $yearId = (int) DB::table('fiscal_years')
            ->where('company_id', $company->id)
            ->where('is_closed', false)
            ->value('id');

        $template = (array) DB::table('users')->where('id', 1)->first();
        unset($template['id']);
        $template['name'] = "owner_bi_{$suffix}";
        $template['email'] = "owner_bi_{$suffix}@example.com";
        $template['phone'] = "9999{$suffix}";
        $template['role_id'] = 1;
        $template['is_active'] = 1;
        if (array_key_exists('is_deleted', $template)) {
            $template['is_deleted'] = 0;
        }
        $template['created_at'] = now();
        $template['updated_at'] = now();
        $adminId = DB::table('users')->insertGetId($template);
        $admin = User::findOrFail($adminId);
        if (Schema::hasTable('company_user')) {
            DB::table('company_user')->insert([
                'company_id' => $company->id,
                'user_id' => $admin->id,
                'is_default' => 1,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }
        Sanctum::actingAs($admin, ['*']);

        // 1. Seed active products: fast seller, seasonal surging SKU, and slow/unsold dead-stock SKU
        $baseProd = [
            'type' => 'standard',
            'barcode_symbology' => 'C128',
            'brand_id' => 1,
            'category_id' => 1,
            'unit_id' => 1,
            'purchase_unit_id' => 1,
            'sale_unit_id' => 1,
            'is_active' => true,
            'company_id' => $company->id,
            'created_at' => now(),
            'updated_at' => now(),
        ];

        $topId = DB::table('products')->insertGetId(array_merge($baseProd, [
            'name' => "Filter Coffee Top {$suffix}",
            'code' => "TOP-{$suffix}",
            'cost' => 12.0,
            'price' => 30.0,
            'qty' => 4.0, // low stock on best-seller triggers restock insight
            'alert_quantity' => 5.0,
        ]));

        $seasonalId = DB::table('products')->insertGetId(array_merge($baseProd, [
            'name' => "Mango Cooler Seasonal {$suffix}",
            'code' => "SEA-{$suffix}",
            'cost' => 20.0,
            'price' => 60.0,
            'qty' => 50.0,
            'alert_quantity' => 5.0,
        ]));

        $deadId = DB::table('products')->insertGetId(array_merge($baseProd, [
            'name' => "Slow Herbal Tea {$suffix}",
            'code' => "DEAD-{$suffix}",
            'cost' => 100.0,
            'price' => 180.0,
            'qty' => 25.0, // Rs 2,500 dead stock
            'alert_quantity' => 5.0,
        ]));

        $customerId = (int) (DB::table('customers')->value('id') ?? DB::table('customers')->insertGetId([
            'customer_group_id' => 1,
            'name' => "Test Buyer {$suffix}",
            'phone_number' => '9999999999',
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]));

        $billerId = (int) (DB::table('billers')->value('id') ?? 1);

        // 2. Prior-period sale for seasonal comparison (45 days ago)
        $priorSaleId = DB::table('sales')->insertGetId([
            'company_id' => $company->id,
            'reference_no' => "POS-PRIOR-{$suffix}",
            'user_id' => $admin->id,
            'biller_id' => $billerId,
            'customer_id' => $customerId,
            'warehouse_id' => $warehouse->id,
            'item' => 1,
            'total_qty' => 2,
            'total_discount' => 0,
            'total_tax' => 0,
            'total_price' => 120,
            'grand_total' => 120,
            'sale_status' => 1,
            'payment_status' => 4,
            'paid_amount' => 120,
            'created_at' => now()->subDays(45),
            'updated_at' => now()->subDays(45),
        ]);
        DB::table('product_sales')->insert([
            'sale_id' => $priorSaleId,
            'product_id' => $seasonalId,
            'qty' => 2,
            'sale_unit_id' => 1,
            'net_unit_price' => 60,
            'discount' => 0,
            'tax_rate' => 0,
            'tax' => 0,
            'total' => 120,
            'created_at' => now()->subDays(45),
            'updated_at' => now()->subDays(45),
        ]);

        // 3. Recent sale today with 2 items + partially due to test Dr/Cr legs & items list
        $saleId = DB::table('sales')->insertGetId([
            'company_id' => $company->id,
            'reference_no' => "POS-NOW-{$suffix}",
            'user_id' => $admin->id,
            'biller_id' => $billerId,
            'customer_id' => $customerId,
            'warehouse_id' => $warehouse->id,
            'item' => 2,
            'total_qty' => 30,
            'total_discount' => 0,
            'total_tax' => 0,
            'total_price' => 1200,
            'grand_total' => 1200,
            'sale_status' => 1,
            'payment_status' => 2,
            'paid_amount' => 800,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        DB::table('product_sales')->insert([
            [
                'sale_id' => $saleId,
                'product_id' => $topId,
                'qty' => 20,
                'sale_unit_id' => 1,
                'net_unit_price' => 30,
                'discount' => 0,
                'tax_rate' => 0,
                'tax' => 0,
                'total' => 600,
                'created_at' => now(),
                'updated_at' => now(),
            ],
            [
                'sale_id' => $saleId,
                'product_id' => $seasonalId,
                'qty' => 10,
                'sale_unit_id' => 1,
                'net_unit_price' => 60,
                'discount' => 0,
                'tax_rate' => 0,
                'tax' => 0,
                'total' => 600,
                'created_at' => now(),
                'updated_at' => now(),
            ],
        ]);

        // 4. Expense for cost-cutting analysis
        $expCatId = (int) (DB::table('expense_categories')->value('id') ?? DB::table('expense_categories')->insertGetId([
            'code' => "FUEL-{$suffix}",
            'name' => 'Fuel & Utilities',
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]));
        $accountId = (int) (DB::table('accounts')->value('id') ?? 1);
        $expData = [
            'company_id' => $company->id,
            'reference_no' => "EXP-INS-{$suffix}",
            'expense_category_id' => $expCatId,
            'warehouse_id' => $warehouse->id,
            'account_id' => $accountId,
            'user_id' => $admin->id,
            'amount' => 650,
            'note' => 'Generator diesel refill',
            'created_at' => now(),
            'updated_at' => now(),
        ];
        if (Schema::hasColumn('expenses', 'payment_account')) {
            $expData['payment_account'] = 'Cash';
        }
        DB::table('expenses')->insert($expData);

        $headers = [
            'Accept' => 'application/json',
            'X-Company-ID' => (string) $company->id,
            'X-Branch-ID' => (string) $branch->id,
            'X-Financial-Year-ID' => (string) $yearId,
        ];

        $res = $this->getJson('/api/v1/mobile/financials?ledger_period=this_month', $headers);
        $res->assertOk()->assertJsonPath('success', true);

        $data = $res->json('data');
        $insights = $data['business_insights'] ?? null;
        $this->assertIsArray($insights);

        $topNames = array_column($insights['top_selling_products'] ?? [], 'name');
        $this->assertContains("Filter Coffee Top {$suffix}", $topNames);

        $slowNames = array_column($insights['slow_or_unsold_products'] ?? [], 'name');
        $this->assertContains("Slow Herbal Tea {$suffix}", $slowNames);

        $seasonalNames = array_column($insights['seasonal_products'] ?? [], 'name');
        $this->assertContains("Mango Cooler Seasonal {$suffix}", $seasonalNames);

        $this->assertNotEmpty($insights['cost_cutting_opportunities']);
        $this->assertNotEmpty($insights['improvement_actions']);

        // Verify detailed journal lines & line items on the sale ledger posting
        $ledgerEntries = $data['ledger_entries'] ?? [];
        $saleEntry = null;
        foreach ($ledgerEntries as $entry) {
            if (($entry['voucher_no'] ?? '') === "POS-NOW-{$suffix}") {
                $saleEntry = $entry;
                break;
            }
        }
        $this->assertNotNull($saleEntry, 'Expected today sale entry in ledger_entries');
        $this->assertNotEmpty($saleEntry['journal_lines'] ?? []);
        $this->assertCount(2, $saleEntry['items'] ?? []);

        $totalDr = array_sum(array_column($saleEntry['journal_lines'], 'debit'));
        $totalCr = array_sum(array_column($saleEntry['journal_lines'], 'credit'));
        $this->assertEqualsWithDelta($totalDr, $totalCr, 0.01);
        $this->assertEqualsWithDelta(1200.0, $totalDr, 0.01);
    }
}
