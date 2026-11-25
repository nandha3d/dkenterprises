<?php

namespace Tests\Feature;

use App\Models\User;
use App\Services\Platform\CompanySetupService;
use App\Services\Water\FleetDispatchService;
use App\Support\StaffIdentityResolver;
use Carbon\Carbon;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Session;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class OnboardingGuidedTourTest extends TestCase
{
    public function test_beginner_guided_tour_tracks_live_setup_progress_and_persists_state(): void
    {
        StaffIdentityResolver::ensureDriverRoles();
        $ownerRoleId = DB::table('roles')->whereRaw("LOWER(name) in ('owner', 'admin', 'super admin')")->value('id');
        if (!$ownerRoleId) {
            $ownerRoleId = DB::table('roles')->insertGetId([
                'name' => 'Owner',
                'is_active' => true,
                'guard_name' => 'web',
                'description' => 'Business Owner',
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }

        $superAdmin = User::first();
        if ($superAdmin) {
            $superAdmin->update(['role_id' => $ownerRoleId, 'is_active' => true, 'is_deleted' => false]);
        } else {
            $superAdmin = User::create([
                'name' => 'Tour Admin ' . uniqid(),
                'email' => 'tour_admin_' . uniqid() . '@erp.local',
                'password' => bcrypt('admin123'),
                'role_id' => $ownerRoleId,
                'is_active' => true,
                'is_deleted' => false,
            ]);
        }

        // 1. Create a brand new company cleanly
        $setupService = app(CompanySetupService::class);
        $creation = $setupService->createFromInput($superAdmin->id, [
            'name' => 'Tour Test Waters ' . uniqid(),
            'industry' => 'packaged_water',
            'state_code' => '33',
            'tax_registration_status' => 'unregistered',
            'phone' => '9842100088',
            'switch_active' => true,
        ]);
        $companyId = (int) $creation['company']->id;
        $this->assertGreaterThan(0, $companyId);

        // Authenticate via Sanctum for API calls
        Sanctum::actingAs($superAdmin, ['*']);

        // Call GET /api/v1/onboarding/guided-tour on empty fresh company
        $resp1 = $this->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/onboarding/guided-tour');
        $resp1->assertStatus(200);
        $json1 = $resp1->json();
        $this->assertTrue((bool) ($json1['success'] ?? false));

        $data1 = $json1['data'];
        $this->assertSame(10, $data1['total_steps']);
        $steps1 = collect($data1['steps'])->keyBy('key');

        $expectedKeys = [
            'company_profile',
            'warehouses',
            'roles_staff',
            'vehicles',
            'drivers',
            'products',
            'parties',
            'billing_dispatch',
            'expenses_bills',
            'hrm_accounting_gst',
        ];
        foreach ($expectedKeys as $k) {
            $this->assertTrue($steps1->has($k), "Missing expected guided tour step: {$k}");
        }

        $this->assertTrue($steps1->get('company_profile')['auto_completed']);
        $this->assertFalse($steps1->get('vehicles')['auto_completed']);
        $this->assertFalse($steps1->get('drivers')['auto_completed']);
        $this->assertFalse($steps1->get('products')['auto_completed']);

        // 2. Add an HRM Driver & a Truck vehicle -> tour detects both automatically
        $driverRoleId = DB::table('roles')->whereRaw("LOWER(name) = 'driver'")->value('id');
        $driverUser = User::create([
            'name' => 'tour_driver_' . uniqid(),
            'email' => 'tour_driver_' . uniqid() . '@erp.local',
            'phone' => '9842199900',
            'password' => bcrypt('driver123'),
            'role_id' => $driverRoleId,
            'is_active' => true,
            'is_deleted' => false,
        ]);

        $driverEmployee = StaffIdentityResolver::syncUserEmployee($driverUser, $companyId, [
            'role_id' => $driverRoleId,
            'name' => 'Ramesh Driver',
            'phone' => '9842199900',
            'assigned_vehicle_type' => 'truck',
            'license_number' => 'TN-33-2022-998877',
            'license_expiry_date' => Carbon::now()->addYears(2)->toDateString(),
            'basic_salary' => 16000.0,
            'driver_allowance_rate' => 50.0,
            'driver_allowance_type' => 'per_trip',
            'is_active' => true,
        ]);

        $dispatchService = app(FleetDispatchService::class);
        $dispatchService->upsertVehicle([
            'vehicle_number' => 'TN-33-TR-' . rand(1000, 9999),
            'vehicle_type' => 'truck',
            'capacity_value' => 120,
            'capacity_unit' => 'CANS',
            'driver_employee_id' => $driverEmployee->id,
        ], null, $companyId);

        $resp2 = $this->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/onboarding/guided-tour');
        $resp2->assertStatus(200);
        $steps2 = collect($resp2->json('data.steps'))->keyBy('key');

        $this->assertTrue($steps2->get('vehicles')['auto_completed']);
        $this->assertSame(1, $steps2->get('vehicles')['metrics']['trucks']);
        $this->assertSame(1, $steps2->get('vehicles')['metrics']['vehicles_total']);
        $this->assertTrue($steps2->get('drivers')['auto_completed']);
        $this->assertGreaterThanOrEqual(1, $steps2->get('drivers')['metrics']['drivers']);

        // 3. Persist manual review acknowledgment, last_step & dismiss auto-show
        $resp3 = $this->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/onboarding/guided-tour/progress', [
                'acknowledge_step' => 'products',
                'last_step' => 6,
                'dismissed_auto_show' => true,
            ]);
        $resp3->assertStatus(200);
        $data3 = $resp3->json('data');
        $steps3 = collect($data3['steps'])->keyBy('key');

        $this->assertTrue($steps3->get('products')['manual_completed']);
        $this->assertTrue($steps3->get('products')['is_completed']);
        $this->assertSame(6, $data3['last_step']);
        $this->assertTrue($data3['dismissed_auto_show']);
        $this->assertFalse($data3['should_auto_show']);

        // 4. Reset tour progress cleanly
        $resp4 = $this->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/onboarding/guided-tour/progress', [
                'reset' => true,
            ]);
        $resp4->assertStatus(200);
        $data4 = $resp4->json('data');
        $steps4 = collect($data4['steps'])->keyBy('key');

        $this->assertFalse($data4['dismissed_auto_show']);
        $this->assertSame(1, $data4['last_step']);
        $this->assertFalse($steps4->get('products')['manual_completed']);

        // 5. Web session endpoints GET /onboarding/guided-tour & POST /onboarding/guided-tour/progress
        $this->actingAs($superAdmin, 'web');
        Session::put('company_id', $companyId);

        $webGet = $this->withSession(['company_id' => $companyId])
            ->getJson('/onboarding/guided-tour');
        $webGet->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.company_id', $companyId);

        $webPost = $this->withSession(['company_id' => $companyId])
            ->postJson('/onboarding/guided-tour/progress', [
                'acknowledge_step' => 'warehouses',
                'last_step' => 2,
            ]);
        $webPost->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.last_step', 2);

        // 6. Direct Blade rendering check for components.guided-tutorial-modal
        Auth::login($superAdmin);
        $rendered = view('components.guided-tutorial-modal')->render();
        $this->assertNotEmpty($rendered);
        $this->assertStringContainsString('1. Company Profile, GST &amp; Financial Year', $rendered);
        $this->assertStringContainsString('3. User Roles, Permissions &amp; HRM Staff', $rendered);
        $this->assertStringContainsString('4. Vehicle Fleet Setup (Truck, Auto, Tanker)', $rendered);
        $this->assertStringContainsString('5. Driver Setup in Staff / HRM (Role Enforced)', $rendered);
        $this->assertStringContainsString('6. Product Creation, Categories &amp; GST Tax Slabs', $rendered);
        $this->assertStringContainsString('9. Purchase Bills, Expenses &amp; Driver Cash Surrender', $rendered);
        $this->assertStringContainsString('10. Attendance, Payroll &amp; Accounting / GST Reports', $rendered);
    }
}
