<?php

namespace Tests\Feature;

use App\Models\Area;
use App\Models\Company;
use App\Models\Customer;
use App\Models\CustomerGroup;
use App\Models\User;
use App\Models\WaterCanRoute;
use App\Models\WaterTanker;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class TenPointFixesVerificationTest extends TestCase
{
    use DatabaseTransactions;

    protected function setUp(): void
    {
        parent::setUp();
        Cache::forget('general_setting');
        Cache::forget('currency');
        if (DB::table('general_settings')->count() === 0) {
            $currencyId = (int) (DB::table('currencies')->value('id') ?: 1);
            DB::table('general_settings')->insert([
                'site_title' => 'DK ERP',
                'currency' => (string) $currencyId,
                'staff_access' => 'own',
                'date_format' => 'd-m-Y',
                'decimal' => 2,
                'theme' => 'default.css',
                'currency_position' => 'prefix',
                'timezone' => 'Asia/Kolkata',
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }
    }

    public function test_water_logistics_index_and_area_assignment_work_without_503_or_double_escaped_entities(): void
    {
        $admin = User::findOrFail(1);
        $company = Company::where('status', 'active')->orderBy('id')->firstOrFail();

        $this->actingAs($admin);

        // #4 Water Logistics page must load with HTTP 200 (never 503 due to missing employees.role_type / companies.industry)
        $waterRes = $this->withSession(['company_id' => $company->id])->get('/water-logistics');
        $waterRes->assertStatus(200);

        // #3 & #6 Area store persists assigned_for & index renders without literal &amp; in command bar
        $suffix = random_int(1000, 9999);
        $areaPost = $this->withSession(['company_id' => $company->id])->post('/area', [
            'name' => "Perundurai Route {$suffix}",
            'code' => "PR{$suffix}",
            'city' => 'Erode',
            'state' => 'Tamil Nadu',
            'assigned_for' => 'Can Van Delivery',
            'description' => 'Morning 20L jar route',
        ]);
        $areaPost->assertRedirect();

        $createdArea = Area::where('name', "Perundurai Route {$suffix}")->first();
        $this->assertNotNull($createdArea);
        if (Schema::hasColumn('areas', 'assigned_for')) {
            $this->assertSame('Can Van Delivery', $createdArea->assigned_for);
        }

        $areaIndex = $this->withSession(['company_id' => $company->id])->get('/area');
        $areaIndex->assertStatus(200);
        $areaIndex->assertSee('Area / Route Master', false);
        $areaIndex->assertDontSee('&amp;amp;', false);
        $areaIndex->assertDontSee('Markets &amp;amp; Delivery Routes', false);
    }

    public function test_customers_list_returns_active_customers_for_admin_can_driver_and_tanker_driver(): void
    {
        $company = Company::where('status', 'active')->orderBy('id')->firstOrFail();
        $groupId = (int) (CustomerGroup::where('is_active', true)->value('id') ?? 1);
        $suffix = random_int(1000, 9999);

        Customer::create([
            'customer_group_id' => $groupId,
            'company_id' => $company->id,
            'name' => "Fresh Route Customer {$suffix}",
            'phone_number' => "98765{$suffix}",
            'address' => '12 Kovai Road',
            'city' => 'Erode',
            'is_active' => true,
        ]);

        // Test Admin, Can Driver, and Tanker Driver
        foreach (['admin', 'driver', 'tanker_driver'] as $username) {
            $user = User::where('name', $username)->first();
            if (!$user) {
                continue;
            }
            Sanctum::actingAs($user, ['*']);
            $res = $this->withHeader('X-Company-ID', (string) $company->id)
                ->getJson('/api/v1/mobile/customers');
            $res->assertStatus(200)->assertJsonPath('success', true);
            $names = collect($res->json('data'))->pluck('name')->all();
            $this->assertContains("Fresh Route Customer {$suffix}", $names, "Failed for user {$username}");
        }
    }

    public function test_customer_create_persists_area_and_pinned_gps_location(): void
    {
        $admin = User::findOrFail(1);
        $company = Company::where('status', 'active')->orderBy('id')->firstOrFail();
        $groupId = (int) (CustomerGroup::where('is_active', true)->value('id') ?? 1);
        $suffix = random_int(1000, 9999);

        $area = Area::create([
            'company_id' => $company->id,
            'name' => "Erode Bypass {$suffix}",
            'is_active' => true,
        ]);

        $this->actingAs($admin);
        $res = $this->withSession(['company_id' => $company->id])->post('/customer', [
            'customer_group_id' => $groupId,
            'customer_name' => "Pinned Cafe Buyer {$suffix}",
            'phone_number' => "94433{$suffix}",
            'address' => '88 Ring Road',
            'city' => 'Erode',
            'area_id' => $area->id,
            'latitude' => 11.341036,
            'longitude' => 77.717164,
            'geofence_radius' => 150,
            'opening_balance' => 0,
        ]);
        $res->assertRedirect();

        $cust = Customer::where('name', "Pinned Cafe Buyer {$suffix}")->first();
        $this->assertNotNull($cust);
        $this->assertSame((int) $area->id, (int) $cust->area_id);
        $this->assertEqualsWithDelta(11.341036, (float) $cust->latitude, 0.0001);
        $this->assertEqualsWithDelta(77.717164, (float) $cust->longitude, 0.0001);
        $this->assertEqualsWithDelta(150.0, (float) $cust->geofence_radius, 0.1);
    }

    public function test_can_and_bulk_tanker_credit_billing_reflects_due_on_customer_portal(): void
    {
        $admin = User::findOrFail(1);
        $company = Company::where('status', 'active')->orderBy('id')->firstOrFail();
        $groupId = (int) (CustomerGroup::where('is_active', true)->value('id') ?? 1);
        $suffix = random_int(1000, 9999);

        // Create portal user (role_id = 5) linked to a customer
        $portalUserId = DB::table('users')->insertGetId([
            'name' => "cust_portal_{$suffix}",
            'email' => "cust_portal_{$suffix}@example.com",
            'phone' => "91234{$suffix}",
            'password' => bcrypt('secret123'),
            'role_id' => 5,
            'is_active' => 1,
            'is_deleted' => 0,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $customer = Customer::create([
            'customer_group_id' => $groupId,
            'company_id' => $company->id,
            'user_id' => $portalUserId,
            'name' => "Credit Portal Buyer {$suffix}",
            'phone_number' => "91234{$suffix}",
            'is_active' => true,
            'opening_balance' => 100.00,
        ]);

        $route = WaterCanRoute::first() ?? WaterCanRoute::create([
            'company_id' => $company->id,
            'route_name' => "Route {$suffix}",
            'vehicle_no' => "TN-33-{$suffix}",
            'daily_avg_cans' => 50,
            'is_active' => true,
        ]);
        $tanker = WaterTanker::first() ?? WaterTanker::create([
            'company_id' => $company->id,
            'vehicle_number' => "TN-99-{$suffix}",
            'capacity_kl' => 12,
            'is_active' => true,
        ]);

        $this->actingAs($admin);

        // Credit Can Delivery (10 cans * 35 = 350 due)
        $canRes = $this->withSession(['company_id' => $company->id])->post('/water-logistics/can', [
            'route_id' => $route->id,
            'customer_id' => $customer->id,
            'cans_delivered' => 10,
            'empty_cans_returned' => 10,
            'can_rate' => 35,
            'payment_mode' => 'Credit',
        ]);
        $canRes->assertRedirect();

        // Credit Bulk Tanker Trip ('Account / Credit', 2400 due)
        $tankerRes = $this->withSession(['company_id' => $company->id])->post('/water-logistics/trip', [
            'tanker_id' => $tanker->id,
            'customer_id' => $customer->id,
            'destination_site' => 'Perundurai Dyeing Unit',
            'water_quantity_kl' => 12,
            'trip_rate' => 2400,
            'payment_mode' => 'Account / Credit',
        ]);
        $tankerRes->assertRedirect();

        $canRow = DB::table('water_can_deliveries')
            ->where('customer_id', $customer->id)
            ->orderByDesc('id')
            ->first();
        $this->assertNotNull($canRow);
        $this->assertEquals(0.0, (float) $canRow->paid_amount);

        $tripRow = DB::table('water_tanker_trips')
            ->where('customer_id', $customer->id)
            ->orderByDesc('id')
            ->first();
        $this->assertNotNull($tripRow);
        if (Schema::hasColumn('water_tanker_trips', 'paid_amount')) {
            $this->assertEquals(0.0, (float) $tripRow->paid_amount);
        }

        // Login as Customer Portal user and confirm total due = 100 + 350 + 2400 = 2850.00
        $branchId = (int) (DB::table('company_branches')->where('company_id', $company->id)->where('is_active', true)->value('id') ?: 1);
        $yearId = (int) (DB::table('fiscal_years')->where('company_id', $company->id)->where('is_closed', false)->value('id') ?: 1);
        DB::table('company_user')->insert([
            'company_id' => $company->id,
            'user_id' => $portalUserId,
            'is_default' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        if (Schema::hasTable('company_user_branches')) {
            DB::table('company_user_branches')->insert([
                'company_id' => $company->id,
                'user_id' => $portalUserId,
                'branch_id' => $branchId,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }
        $portalUser = User::findOrFail($portalUserId);
        $this->actingAs($portalUser);
        $portalRes = $this->withSession([
            'company_id' => $company->id,
            'branch_id' => $branchId,
            'financial_year_id' => $yearId,
        ])->get('/dashboard');
        $portalRes->assertStatus(200);
        $portalRes->assertSee('customer-portal-total-due', false);
        $portalRes->assertSee('2,850.00', false);
        $portalRes->assertSee('Water Can &amp; Bulk Tanker Bills', false);
    }

    public function test_mobile_can_order_accepts_multiple_products(): void
    {
        $driver = User::where('name', 'driver')->first() ?? User::findOrFail(1);
        Sanctum::actingAs($driver, ['*']);
        $company = Company::where('status', 'active')->orderBy('id')->firstOrFail();
        $groupId = (int) (CustomerGroup::where('is_active', true)->value('id') ?? 1);
        $suffix = random_int(1000, 9999);

        $customer = Customer::create([
            'customer_group_id' => $groupId,
            'company_id' => $company->id,
            'name' => "Multi Product Buyer {$suffix}",
            'phone_number' => "97777{$suffix}",
            'is_active' => true,
        ]);

        $res = $this->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/water/can-orders', [
                'customer_id' => $customer->id,
                'customer_name' => $customer->name,
                'ordered_cans' => 15,
                'can_rate' => 35,
                'payment_mode' => 'Credit',
                'is_mock_gps' => false,
                'items' => [
                    ['name' => '20L Can', 'can_size' => '20L Can', 'qty' => 10, 'unit_price' => 35],
                    ['name' => '1L Case (12 Bottles)', 'can_size' => '1L Box', 'qty' => 5, 'unit_price' => 120],
                ],
            ]);

        $this->assertTrue(in_array($res->getStatusCode(), [200, 201], true), 'Unexpected status: ' . $res->getStatusCode() . ' body: ' . $res->getContent());
        $res->assertJsonPath('success', true);
    }
}
