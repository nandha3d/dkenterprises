<?php

namespace Tests\Feature;

use App\Models\Attendance;
use App\Models\Company;
use App\Models\CompanyBranch;
use App\Models\User;
use App\Services\Hrm\GeofenceAttendanceService;
use App\Support\StaffIdentityResolver;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class GeofenceAttendanceConfigAndEnforcementTest extends TestCase
{
    use DatabaseTransactions;

    private function createFreshCompany(): Company
    {
        $template = Company::query()->where('status', 'active')->orderBy('id')->first();
        if ($template) {
            return Company::create([
                'company_group_id' => $template->company_group_id,
                'code' => 'GEOTEST' . rand(1000, 9999),
                'legal_name' => 'Geo Test Water Plant Pvt Ltd',
                'trade_name' => 'Geo Test Plant',
                'country_code' => $template->country_code ?? 'IN',
                'base_currency_id' => $template->base_currency_id,
                'state_code' => $template->state_code ?? 'TN',
                'timezone' => $template->timezone ?? 'Asia/Kolkata',
                'status' => 'active',
                'settings_json' => [],
            ]);
        }

        $this->markTestSkipped('No template active company available for FK setup.');
    }

    public function test_admin_can_configure_company_and_branch_geofence_and_non_admin_gets_403(): void
    {
        if (! Schema::hasTable('companies') || ! Schema::hasTable('users')) {
            $this->markTestSkipped('Database tables unavailable.');
        }

        StaffIdentityResolver::ensureCanonicalMobileUsers();
        $company = $this->createFreshCompany();
        $admin = User::whereRaw('LOWER(name) = ?', ['admin'])->where('is_deleted', false)->firstOrFail();
        $adminToken = $admin->createToken('geo-admin-token')->plainTextToken;

        $driver = User::whereRaw('LOWER(name) = ?', ['driver'])->where('is_deleted', false)->firstOrFail();
        $driverToken = $driver->createToken('geo-driver-token')->plainTextToken;

        // 1. Non-admin gets 403 when attempting to save geofence configuration
        $forbidden = $this->withHeader('Authorization', "Bearer {$driverToken}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/geofence', [
                'scope' => 'company',
                'depot_name' => 'Blocked Override',
                'latitude' => 11.3410,
                'longitude' => 77.7172,
                'radius_meters' => 100,
                'geofence_enabled' => true,
                'strict_mode' => true,
            ]);
        $forbidden->assertStatus(403);
        $this->app['auth']->forgetGuards();

        // 2. Admin configures company fence
        $saveCompany = $this->withHeader('Authorization', "Bearer {$adminToken}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/geofence', [
                'scope' => 'company',
                'depot_name' => 'HQ Main Gate',
                'latitude' => 11.341000,
                'longitude' => 77.717200,
                'radius_meters' => 120,
                'geofence_enabled' => true,
                'strict_mode' => true,
                'block_mock_gps' => true,
            ]);
        $saveCompany->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.is_configured', true)
            ->assertJsonPath('data.depot_name', 'HQ Main Gate')
            ->assertJsonPath('data.radius_meters', 120)
            ->assertJsonPath('data.strict_mode', true);

        // 3. Admin configures branch fence
        $branch = CompanyBranch::create([
            'company_id' => $company->id,
            'code' => 'BR-NORTH',
            'name' => 'North Branch Yard',
            'branch_type' => 'depot',
            'is_active' => true,
        ]);

        $saveBranch = $this->withHeader('Authorization', "Bearer {$adminToken}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/geofence', [
                'scope' => 'branch',
                'branch_id' => $branch->id,
                'latitude' => 13.082700,
                'longitude' => 80.270700,
                'radius_meters' => 200,
                'geofence_enabled' => true,
                'strict_mode' => true,
            ]);
        $saveBranch->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.scope', 'branch')
            ->assertJsonPath('data.branch_id', $branch->id)
            ->assertJsonPath('data.radius_meters', 200);

        // 4. GET geofence config returns both company and branch zones
        $getCfg = $this->withHeader('Authorization', "Bearer {$adminToken}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->getJson('/api/v1/hrm/attendance/geofence');
        $getCfg->assertStatus(200)
            ->assertJsonPath('data.can_manage', true);
        $zones = $getCfg->json('data.zones');
        $this->assertGreaterThanOrEqual(2, count($zones));
    }

    public function test_strict_mode_blocks_outside_checkin_and_checkout_and_rejects_mock_gps(): void
    {
        if (! Schema::hasTable('companies') || ! Schema::hasTable('attendances')) {
            $this->markTestSkipped('Database tables unavailable.');
        }

        StaffIdentityResolver::ensureCanonicalMobileUsers();
        $company = $this->createFreshCompany();
        $admin = User::whereRaw('LOWER(name) = ?', ['admin'])->where('is_deleted', false)->firstOrFail();
        $token = $admin->createToken('geo-strict-token')->plainTextToken;

        // Configure strict geofence at (11.3410, 77.7172) radius 100m
        app(GeofenceAttendanceService::class)->saveConfig($company->id, [
            'scope' => 'company',
            'depot_name' => 'Strict Plant',
            'latitude' => 11.3410,
            'longitude' => 77.7172,
            'radius_meters' => 100,
            'geofence_enabled' => true,
            'strict_mode' => true,
            'block_mock_gps' => true,
        ], $admin->id);

        // 1. Outside geofence (~550m away) -> blocked 422
        $outsideCheckIn = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/check-in', [
                'latitude' => 11.3460,
                'longitude' => 77.7172,
            ]);
        $outsideCheckIn->assertStatus(422)->assertJsonPath('success', false);

        // 2. Mock GPS inside radius -> blocked 422
        $mockCheckIn = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/check-in', [
                'latitude' => 11.3411,
                'longitude' => 77.7173,
                'is_mock_gps' => true,
            ]);
        $mockCheckIn->assertStatus(422)->assertJsonPath('success', false);

        // 3. Valid inside fence check-in -> 201 and audit fields stored
        $validCheckIn = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/check-in', [
                'latitude' => 11.3411,
                'longitude' => 77.7173,
                'note' => 'Inside strict zone',
            ]);
        $validCheckIn->assertStatus(201)
            ->assertJsonPath('data.within_geofence', true)
            ->assertJsonPath('data.geofence_zone_name', 'Strict Plant');

        $attId = (int) $validCheckIn->json('data.attendance_id');
        $record = Attendance::withoutGlobalScopes()->findOrFail($attId);
        $this->assertTrue((bool) $record->within_geofence);
        $this->assertEquals('Strict Plant', $record->geofence_zone_name);
        $this->assertNotNull($record->distance_meters);

        // 4. Outside check-out in strict mode -> 422
        $outsideCheckOut = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/check-out', [
                'latitude' => 11.3500,
                'longitude' => 77.7300,
            ]);
        $outsideCheckOut->assertStatus(422);

        // 5. Inside check-out -> 200 and checkout audit stored
        $validCheckOut = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/check-out', [
                'latitude' => 11.3412,
                'longitude' => 77.7173,
            ]);
        $validCheckOut->assertStatus(200)
            ->assertJsonPath('data.checkout_within_geofence', true);

        $record->refresh();
        $this->assertTrue((bool) $record->checkout_within_geofence);
        $this->assertNotNull($record->checkout_distance_meters);
    }

    public function test_soft_mode_allows_outside_checkin_with_audit_flag(): void
    {
        if (! Schema::hasTable('companies') || ! Schema::hasTable('attendances')) {
            $this->markTestSkipped('Database tables unavailable.');
        }

        StaffIdentityResolver::ensureCanonicalMobileUsers();
        $company = $this->createFreshCompany();
        $admin = User::whereRaw('LOWER(name) = ?', ['admin'])->where('is_deleted', false)->firstOrFail();
        $token = $admin->createToken('geo-soft-token')->plainTextToken;

        app(GeofenceAttendanceService::class)->saveConfig($company->id, [
            'scope' => 'company',
            'depot_name' => 'Soft Warning Yard',
            'latitude' => 11.3410,
            'longitude' => 77.7172,
            'radius_meters' => 100,
            'geofence_enabled' => true,
            'strict_mode' => false,
            'block_mock_gps' => true,
        ], $admin->id);

        $softCheckIn = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/hrm/attendance/check-in', [
                'latitude' => 11.3500,
                'longitude' => 77.7200,
            ]);

        $softCheckIn->assertStatus(201)
            ->assertJsonPath('data.within_geofence', false);
        $this->assertGreaterThan(500, (int) $softCheckIn->json('data.distance_meters'));
    }
}
