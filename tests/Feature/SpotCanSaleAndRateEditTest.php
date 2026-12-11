<?php

namespace Tests\Feature;

use App\Models\User;
use App\Support\StaffIdentityResolver;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class SpotCanSaleAndRateEditTest extends TestCase
{
    use DatabaseTransactions;

    private function resolvePackagedWaterCompanyId(): int
    {
        $companyId = (int) (DB::table('company_industry_settings')
            ->where('profile_key', 'packaged_water')
            ->orderBy('company_id')
            ->value('company_id') ?? 0);

        if ($companyId <= 0) {
            $companyId = (int) (DB::table('companies')->where('id', 3)->value('id')
                ?? DB::table('companies')->orderBy('id')->value('id')
                ?? 0);
        }

        if ($companyId <= 0) {
            $this->markTestSkipped('No packaged_water company available in database.');
        }

        return $companyId;
    }

    private function createNonAdminDeliveryDriver(int $companyId): User
    {
        $canDriverRoleId = (int) (DB::table('roles')
            ->whereIn('name', ['Can Driver', 'Delivery Driver', 'Driver'])
            ->where('id', '!=', 1)
            ->orderBy('id')
            ->value('id') ?? 2);

        $user = User::create([
            'name' => 'spot_driver_' . uniqid(),
            'email' => 'spot_driver_' . uniqid() . '@example.test',
            'password' => bcrypt('secret123'),
            'phone' => '9842100001',
            'role_id' => $canDriverRoleId,
            'is_active' => true,
            'is_deleted' => false,
        ]);

        if (Schema::hasTable('company_user')) {
            DB::table('company_user')->insert([
                'user_id' => $user->id,
                'company_id' => $companyId,
                'is_default' => 1,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }

        if (Schema::hasTable('company_user_branches')) {
            $branchId = (int) (DB::table('company_branches')
                ->where('company_id', $companyId)
                ->where('is_active', 1)
                ->orderBy('id')
                ->value('id') ?? 0);
            if ($branchId > 0) {
                DB::table('company_user_branches')->insert([
                    'company_id' => $companyId,
                    'user_id' => $user->id,
                    'branch_id' => $branchId,
                    'created_at' => now(),
                    'updated_at' => now(),
                ]);
            }
        }

        $roleName = DB::table('roles')->where('id', $canDriverRoleId)->value('name');
        if ($roleName) {
            try {
                $user->assignRole($roleName);
            } catch (\Throwable $e) {
                // Ignore if Spatie guard mismatch in test harness
            }
        }

        $this->assertFalse(StaffIdentityResolver::isSuperAdmin($user));
        $this->assertSame('deliveryDriver', StaffIdentityResolver::resolveRoleSlug($user));

        return $user;
    }

    private function ensureCanRoute(int $companyId): int
    {
        $routeQuery = DB::table('water_can_routes')->where('is_active', true);
        if (Schema::hasColumn('water_can_routes', 'company_id')) {
            $routeQuery->where('company_id', $companyId);
        }
        $routeId = (int) ($routeQuery->value('id') ?? 0);
        if ($routeId > 0) {
            return $routeId;
        }

        $data = [
            'route_name' => 'Spot Test Route',
            'vehicle_no' => 'TN-33-SPOT-01',
            'driver_name' => 'Test Spot Driver',
            'driver_phone' => '9842100002',
            'daily_avg_cans' => 80,
            'is_active' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ];
        if (Schema::hasColumn('water_can_routes', 'company_id')) {
            $data['company_id'] = $companyId;
        }

        return (int) DB::table('water_can_routes')->insertGetId($data);
    }

    private function createCustomer(int $companyId, string $name): int
    {
        $custGroupId = (int) (DB::table('customer_groups')->value('id') ?? 1);

        return (int) DB::table('customers')->insertGetId([
            'company_id' => $companyId,
            'customer_group_id' => $custGroupId,
            'name' => $name . ' ' . uniqid(),
            'phone_number' => '98421' . random_int(10000, 99999),
            'is_active' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
    }

    public function test_direct_spot_can_sale_allows_editable_rates_20_and_25_and_partial_empty_credit_without_errors(): void
    {
        $companyId = $this->resolvePackagedWaterCompanyId();
        $driver = $this->createNonAdminDeliveryDriver($companyId);
        $this->ensureCanRoute($companyId);
        $token = $driver->createToken('test-spot-rates')->plainTextToken;

        $customerId = $this->createCustomer($companyId, 'Spot Tea Shop');

        // 1. Direct Spot Sale @ ₹20 (edited down from ₹35) without prior order_id -> succeeds with 201
        $res20 = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/water/can-deliveries', [
                'customer_id' => $customerId,
                'cans_delivered' => 8,
                'empty_cans_returned' => 8,
                'can_rate' => 20,
                'payment_mode' => 'Cash',
                'paid_amount' => 160,
                'spot_sale' => true,
                'enforce_anti_cheat' => false,
            ]);

        $res20->assertStatus(201)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.cans_delivered', 8)
            ->assertJsonPath('data.empty_cans_returned', 8);

        $this->assertEqualsWithDelta(20.0, (float) $res20->json('data.can_rate'), 0.01);
        $this->assertEqualsWithDelta(160.0, (float) $res20->json('data.total_amount'), 0.01);
        $this->assertDatabaseHas('water_can_deliveries', [
            'id' => (int) $res20->json('data.order_id'),
            'order_source' => 'mobile_spot_sale',
        ]);

        // 2. Direct Spot Sale @ ₹25 with partial empty return (10 full, 7 empty -> +3 held) & Credit (no PIN) -> succeeds
        $res25 = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/water/can-deliveries', [
                'customer_id' => $customerId,
                'cans_delivered' => 10,
                'empty_cans_returned' => 7,
                'can_rate' => 25,
                'payment_mode' => 'Credit',
                'paid_amount' => 0,
                'spot_sale' => true,
                'enforce_anti_cheat' => false,
            ]);

        $res25->assertStatus(201)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.cans_delivered', 10)
            ->assertJsonPath('data.empty_cans_returned', 7);

        $this->assertEqualsWithDelta(25.0, (float) $res25->json('data.can_rate'), 0.01);
        $this->assertEqualsWithDelta(250.0, (float) $res25->json('data.total_amount'), 0.01);

        if (Schema::hasTable('water_can_inventories')) {
            $this->assertDatabaseHas('water_can_inventories', [
                'customer_id' => $customerId,
                'total_cans_held' => 3,
            ]);
        }

        // 3. Manifest exposes non-strict defaults & updates customer's master_can_rate to 25.0
        $manifestRes = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->getJson('/api/v1/mobile/driver/manifest');

        $manifestRes->assertStatus(200)
            ->assertJsonPath('data.strict_anti_cheat', false)
            ->assertJsonPath('data.require_order_first', false);

        $matchedCustomer = collect($manifestRes->json('data.customers'))->firstWhere('id', $customerId);
        if ($matchedCustomer !== null) {
            $this->assertEqualsWithDelta(25.0, (float) ($matchedCustomer['master_can_rate'] ?? 0), 0.01);
        }
    }

    public function test_pre_booked_order_with_custom_rate_20_closes_cleanly_without_pin_block(): void
    {
        $companyId = $this->resolvePackagedWaterCompanyId();
        $driver = $this->createNonAdminDeliveryDriver($companyId);
        $this->ensureCanRoute($companyId);
        $token = $driver->createToken('test-order-rate-20')->plainTextToken;

        $customerId = $this->createCustomer($companyId, 'PreOrder Shop');

        $orderRes = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/water/can-orders', [
                'customer_id' => $customerId,
                'ordered_cans' => 7,
                'can_rate' => 20,
                'payment_mode' => 'Cash',
            ]);

        $orderRes->assertStatus(201)->assertJsonPath('data.ordered_cans', 7);
        $orderId = (int) $orderRes->json('data.order_id');

        $closeRes = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson("/api/v1/water/can-orders/{$orderId}/close", [
                'cans_delivered' => 7,
                'empty_cans_returned' => 7,
                'can_rate' => 20,
                'payment_mode' => 'Cash',
                'paid_amount' => 140,
                'enforce_anti_cheat' => false,
            ]);

        $closeRes->assertStatus(200)
            ->assertJsonPath('data.status', 'completed')
            ->assertJsonPath('data.cans_delivered', 7);

        $this->assertEqualsWithDelta(20.0, (float) $closeRes->json('data.can_rate'), 0.01);
        $this->assertEqualsWithDelta(140.0, (float) $closeRes->json('data.total_amount'), 0.01);
    }

    public function test_opt_in_order_first_and_strict_anti_cheat_guards_still_enforce_422(): void
    {
        $companyId = $this->resolvePackagedWaterCompanyId();
        $driver = $this->createNonAdminDeliveryDriver($companyId);
        $this->ensureCanRoute($companyId);
        $token = $driver->createToken('test-strict-guards')->plainTextToken;

        $customerId = $this->createCustomer($companyId, 'Strict Guard Shop');

        // 1. Opt-in enforce_order_first -> 422 ORDER_FIRST_REQUIRED
        $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/water/can-deliveries', [
                'customer_id' => $customerId,
                'cans_delivered' => 5,
                'empty_cans_returned' => 5,
                'can_rate' => 35,
                'payment_mode' => 'Cash',
                'enforce_order_first' => true,
            ])
            ->assertStatus(422)
            ->assertJsonPath('errors.order_id.0', 'ORDER_FIRST_REQUIRED');

        // 2. Mock GPS always blocked -> 422
        $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/water/can-deliveries', [
                'customer_id' => $customerId,
                'cans_delivered' => 5,
                'empty_cans_returned' => 5,
                'can_rate' => 35,
                'payment_mode' => 'Cash',
                'is_mock_gps' => true,
            ])
            ->assertStatus(422);

        // 3. Strict anti-cheat + rate drop without override_pin -> 422 MANAGER_OVERRIDE_PIN_REQUIRED
        $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/water/can-deliveries', [
                'customer_id' => $customerId,
                'cans_delivered' => 5,
                'empty_cans_returned' => 5,
                'can_rate' => 20,
                'master_rate' => 35,
                'payment_mode' => 'Cash',
                'enforce_anti_cheat' => true,
            ])
            ->assertStatus(422)
            ->assertJsonPath('errors.override_pin.0', 'MANAGER_OVERRIDE_PIN_REQUIRED');

        // 4. Strict anti-cheat + Credit without PIN -> 422 CREDIT_PIN_REQUIRED
        $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/water/can-deliveries', [
                'customer_id' => $customerId,
                'cans_delivered' => 5,
                'empty_cans_returned' => 5,
                'can_rate' => 35,
                'payment_mode' => 'Credit',
                'enforce_anti_cheat' => true,
            ])
            ->assertStatus(422)
            ->assertJsonPath('errors.credit_pin.0', 'CREDIT_PIN_REQUIRED');

        // 5. Strict anti-cheat + empty deficit without photo -> 422 EMPTY_JAR_PHOTO_REQUIRED
        $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/water/can-deliveries', [
                'customer_id' => $customerId,
                'cans_delivered' => 5,
                'empty_cans_returned' => 2,
                'can_rate' => 35,
                'payment_mode' => 'Cash',
                'enforce_anti_cheat' => true,
            ])
            ->assertStatus(422)
            ->assertJsonPath('errors.refill_photo.0', 'EMPTY_JAR_PHOTO_REQUIRED');
    }
}
