<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class BranchSetupVerticalGatingAndGroupChartsTest extends TestCase
{
    use DatabaseTransactions;

    public function test_full_webapp_branch_setup_api_crud_and_warehouse_linking(): void
    {
        $admin = User::where('name', 'admin')->first() ?? User::findOrFail(1);
        $suffix = (string) random_int(1000, 9999);

        // 1. Create a fresh company
        $companyRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/me/companies', [
            'legal_name' => "Branch Setup Logistics {$suffix} Pvt Ltd",
            'trade_name' => "Branch Setup {$suffix}",
            'industry_profile' => 'bulk_water',
            'tax_registration_status' => 'unregistered',
            'state_code' => '33',
            'city' => 'Coimbatore',
            'phone' => '984300' . $suffix,
        ]);
        $companyRes->assertStatus(201)->assertJsonPath('success', true);
        $companyId = (int) ($companyRes->json('data.company.id') ?? $companyRes->json('data.company_id'));
        $this->assertGreaterThan(0, $companyId);

        // 2. Fetch initial company setup summary (GET /api/v1/companies/{id}/setup)
        $setupRes = $this->actingAs($admin, 'sanctum')->getJson("/api/v1/companies/{$companyId}/setup");
        $setupRes->assertStatus(200)->assertJsonPath('success', true);
        $initialBranches = $setupRes->json('data.branches') ?? [];
        $this->assertNotEmpty($initialBranches);

        // 3. Create full-featured branch with custom warehouse and branch_type
        $createBranchRes = $this->actingAs($admin, 'sanctum')->postJson("/api/v1/companies/{$companyId}/branches", [
            'name' => "Peelamedu Depot {$suffix}",
            'code' => "PLM{$suffix}",
            'branch_type' => 'depot',
            'address' => '142 Avinashi Road, Peelamedu, Coimbatore',
            'phone' => '984311' . $suffix,
            'email' => "peelamedu{$suffix}@dkenterprises.test",
            'warehouse_name' => "Peelamedu Main Sump & Tanker Bay {$suffix}",
            'warehouse_address' => 'Bay 4, Peelamedu Yard',
            'grant_all_admins' => true,
        ]);
        $createBranchRes->assertStatus(201)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.branch.branch_type', 'depot')
            ->assertJsonPath('data.branch.address', '142 Avinashi Road, Peelamedu, Coimbatore');

        $newBranchId = (int) ($createBranchRes->json('data.branch.id') ?? $createBranchRes->json('data.id'));
        $this->assertGreaterThan(0, $newBranchId);
        $this->assertNotEmpty($createBranchRes->json('data.document_series_seeded_years'));
        $this->assertGreaterThanOrEqual(2, count($createBranchRes->json('data.branches') ?? []));

        $this->assertDatabaseHas('company_branches', [
            'id' => $newBranchId,
            'company_id' => $companyId,
            'branch_type' => 'depot',
            'phone' => '984311' . $suffix,
        ]);
        $this->assertDatabaseHas('warehouses', [
            'company_id' => $companyId,
            'name' => "Peelamedu Main Sump & Tanker Bay {$suffix}",
        ]);
        $this->assertDatabaseHas('company_user_branches', [
            'company_id' => $companyId,
            'branch_id' => $newBranchId,
            'user_id' => $admin->id,
        ]);

        // 4. Update branch details (PUT /api/v1/companies/{id}/branches/{branch})
        $updateBranchRes = $this->actingAs($admin, 'sanctum')->putJson(
            "/api/v1/companies/{$companyId}/branches/{$newBranchId}",
            [
                'name' => "Peelamedu RO Hub {$suffix}",
                'branch_type' => 'plant',
                'address' => '144 Avinashi Road, Peelamedu',
                'phone' => '984322' . $suffix,
            ]
        );
        $updateBranchRes->assertStatus(200)->assertJsonPath('success', true);
        $this->assertDatabaseHas('company_branches', [
            'id' => $newBranchId,
            'name' => "Peelamedu RO Hub {$suffix}",
            'branch_type' => 'plant',
            'phone' => '984322' . $suffix,
        ]);

        // 5. Add extra linked warehouse directly (POST /api/v1/companies/{id}/warehouses)
        $whRes = $this->actingAs($admin, 'sanctum')->postJson("/api/v1/companies/{$companyId}/warehouses", [
            'branch_id' => $newBranchId,
            'name' => "Neelambur Filling Bay {$suffix}",
            'address' => 'NH-47 Bypass',
            'phone' => '984333' . $suffix,
            'email' => "neelambur{$suffix}@dkenterprises.test",
        ]);
        $whRes->assertStatus(201)->assertJsonPath('success', true);
        $this->assertDatabaseHas('warehouses', [
            'company_id' => $companyId,
            'name' => "Neelambur Filling Bay {$suffix}",
        ]);
    }

    public function test_strict_vertical_gating_isolates_bulk_water_packaged_water_and_cafe(): void
    {
        $admin = User::where('name', 'admin')->first() ?? User::findOrFail(1);
        $suffix = (string) random_int(1000, 9999);

        // Helper to spin up a company in a given vertical
        $makeCompany = function (string $industry) use ($admin, $suffix): array {
            $res = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/me/companies', [
                'legal_name' => ucfirst($industry) . " Co {$suffix} Pvt Ltd",
                'trade_name' => ucfirst($industry) . " {$suffix}",
                'industry_profile' => $industry,
                'tax_registration_status' => 'unregistered',
                'state_code' => '33',
                'city' => 'Chennai',
                'phone' => '984000' . $suffix,
            ]);
            $res->assertStatus(201);
            $cId = (int) ($res->json('data.company.id') ?? $res->json('data.company_id'));
            $bId = (int) ($res->json('data.branch_id')
                ?? $res->json('data.branch.id')
                ?? DB::table('company_branches')->where('company_id', $cId)->orderBy('id')->value('id'));

            return [
                'X-Company-ID' => (string) $cId,
                'X-Branch-ID' => (string) $bId,
                'Accept' => 'application/json',
            ];
        };

        $bulkHeaders = $makeCompany('bulk_water');
        $canHeaders = $makeCompany('packaged_water');
        $cafeHeaders = $makeCompany('cafe_bakery');

        // 1. Metadata gating verification
        $bulkMeta = $this->actingAs($admin, 'sanctum')->getJson('/api/v1/products/metadata', $bulkHeaders);
        $bulkMeta->assertStatus(200)
            ->assertJsonPath('data.company_industry', 'bulk_water')
            ->assertJsonPath('data.allowed_vertical_sections', ['bulk_water']);
        $this->assertNotEmpty($bulkMeta->json('data.bulk_water_config'));
        $this->assertNull($bulkMeta->json('data.packaged_water_config'));
        $this->assertNull($bulkMeta->json('data.cafe_bakery_config'));

        $canMeta = $this->actingAs($admin, 'sanctum')->getJson('/api/v1/products/metadata', $canHeaders);
        $canMeta->assertStatus(200)
            ->assertJsonPath('data.company_industry', 'packaged_water')
            ->assertJsonPath('data.allowed_vertical_sections', ['packaged_water']);
        $this->assertNotEmpty($canMeta->json('data.packaged_water_config'));
        $this->assertNull($canMeta->json('data.bulk_water_config'));
        $this->assertNull($canMeta->json('data.cafe_bakery_config'));

        $cafeMeta = $this->actingAs($admin, 'sanctum')->getJson('/api/v1/products/metadata', $cafeHeaders);
        $cafeMeta->assertStatus(200)
            ->assertJsonPath('data.company_industry', 'cafe_bakery')
            ->assertJsonPath('data.allowed_vertical_sections', ['cafe_bakery']);
        $this->assertNotEmpty($cafeMeta->json('data.cafe_bakery_config'));
        $this->assertNull($cafeMeta->json('data.bulk_water_config'));
        $this->assertNull($cafeMeta->json('data.packaged_water_config'));

        // 2. Reject cross-vertical pollution with HTTP 422
        $bulkRejectCan = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/products', [
            'name' => "20L Mineral Jar {$suffix}",
            'water_vertical_type' => 'packaged_water',
        ], $bulkHeaders);
        $bulkRejectCan->assertStatus(422);

        $bulkRejectCafe = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/products', [
            'name' => "Tea Cup {$suffix}",
            'menu_type' => 'breakfast',
            'kitchen_id' => 'Kitchen-1',
        ], $bulkHeaders);
        $bulkRejectCafe->assertStatus(422);

        $canRejectBulk = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/products', [
            'name' => "20KL Tanker Load {$suffix}",
            'is_water_logistics' => true,
            'water_vertical_type' => 'bulk_water',
            'billing_mode' => 'segment',
            'segments' => [
                ['label' => 'Front', 'volume_kl' => 10, 'price' => 2000],
            ],
        ], $canHeaders);
        $canRejectBulk->assertStatus(422);

        $cafeRejectWater = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/products', [
            'name' => "Illegal Tanker Product {$suffix}",
            'is_water_logistics' => true,
        ], $cafeHeaders);
        $cafeRejectWater->assertStatus(422);

        // 3. Valid vertical-specific product creation succeeds
        $canValid = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/products', [
            'name' => "20L Dispenser Can {$suffix}",
            'is_water_logistics' => true,
            'water_vertical_type' => 'packaged_water',
            'water_capacity_spec' => '20L',
            'price' => 45,
        ], $canHeaders);
        $canValid->assertStatus(201)->assertJsonPath('data.water_vertical_type', 'packaged_water');

        $cafeValid = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/products', [
            'name' => "Filter Coffee {$suffix}",
            'menu_type' => 'evening',
            'kitchen_id' => 'Beverage Counter',
            'price' => 30,
        ], $cafeHeaders);
        $cafeValid->assertStatus(201);
    }

    public function test_group_workspace_insights_returns_14_day_charts_6_month_pnl_and_branches(): void
    {
        $admin = User::where('name', 'admin')->first() ?? User::findOrFail(1);

        $res = $this->actingAs($admin, 'sanctum')->getJson('/api/v1/mobile/workspace?days=14');
        $res->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.charts.days', 14);

        $summary = $res->json('data.summary');
        $this->assertArrayHasKey('net_profit', $summary);
        $this->assertArrayHasKey('margin_percent', $summary);
        $this->assertArrayHasKey('total_expenses', $summary);
        $this->assertArrayHasKey('total_payables', $summary);
        $this->assertArrayHasKey('collection_rate_pct', $summary);
        $this->assertCount(14, $summary['turnover_trend'] ?? []);

        $charts = $res->json('data.charts');
        $this->assertCount(14, $charts['daily_series'] ?? []);
        $this->assertCount(6, $charts['monthly_trend'] ?? []);
        $this->assertArrayHasKey('revenue_distribution', $charts);
        $this->assertArrayHasKey('financial_breakdown', $charts);

        $companies = $res->json('data.companies') ?? [];
        $this->assertNotEmpty($companies);
        $this->assertArrayHasKey('branches', $companies[0]);
        $this->assertCount(14, $companies[0]['metrics']['sparkline'] ?? []);
    }
}
