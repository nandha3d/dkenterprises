<?php

namespace Tests\Feature;

use App\Models\Company;
use App\Models\Customer;
use App\Models\User;
use App\Models\VehicleGpsTrack;
use App\Models\WaterCanRoute;
use App\Models\WaterTanker;
use App\Support\StaffIdentityResolver;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class VehicleRouteTrackAuditTest extends TestCase
{
    use DatabaseTransactions;

    private function resolveWaterCompany(): Company
    {
        $companyId = (int) (DB::table('company_industry_settings')
            ->whereIn('profile_key', ['packaged_water', 'bulk_water'])
            ->value('company_id') ?? 0);

        $company = $companyId > 0
            ? Company::where('id', $companyId)->where('status', 'active')->first()
            : null;

        if (! $company) {
            $company = Company::query()->where('status', 'active')->orderBy('id')->first();
        }

        if (! $company) {
            $this->markTestSkipped('No active company available.');
        }

        return $company;
    }

    public function test_fleet_ping_and_batch_record_movements_stops_compliance_events_and_audit_trail(): void
    {
        if (! Schema::hasTable('vehicle_gps_tracks') || ! Schema::hasTable('water_tankers')) {
            $this->markTestSkipped('Required fleet tracking tables missing.');
        }

        StaffIdentityResolver::ensureCanonicalMobileUsers();
        $company = $this->resolveWaterCompany();
        $driver = User::whereRaw('LOWER(name) = ?', ['driver'])->where('is_deleted', false)->firstOrFail();
        $token = $driver->createToken('track-audit-token')->plainTextToken;

        $tanker = WaterTanker::create([
            'company_id' => $company->id,
            'vehicle_number' => 'TN-67-TR-9988',
            'model_type' => '12KL Tanker',
            'capacity_kl' => 12.0,
            'driver_name' => 'S. Karthik',
            'driver_phone' => '9876543210',
            'is_active' => true,
        ]);

        $customerGroupId = DB::table('customer_groups')->value('id') ?? 1;
        $customer = Customer::create([
            'company_id' => $company->id,
            'customer_group_id' => $customerGroupId,
            'name' => 'Sri Murugan Hotel',
            'phone_number' => '9876500011',
            'latitude' => 9.9300,
            'longitude' => 78.1200,
            'geofence_radius' => 150,
            'is_active' => true,
        ]);

        $today = date('Y-m-d');

        // 1. Single live ping at origin
        $p1 = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/mobile/fleet/ping', [
                'vehicle_type' => 'tanker',
                'vehicle_id' => $tanker->id,
                'recorded_at' => "{$today} 09:00:00",
                'latitude' => 9.9200,
                'longitude' => 78.1200,
                'speed' => 35.0,
                'heading' => 45.0,
                'gps_enabled' => true,
                'background_gps_enabled' => true,
            ]);
        $p1->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.movement_state', 'moving');

        // 2. Batch ingestion with chronological movement + idle customer stop + gps_off alert
        $batchPoints = [
            [
                'vehicle_type' => 'tanker',
                'vehicle_id' => $tanker->id,
                'recorded_at' => "{$today} 09:10:00",
                'latitude' => 9.9301,
                'longitude' => 78.1200,
                'speed' => 1.2,
                'gps_enabled' => true,
                'background_gps_enabled' => true,
            ],
            [
                'vehicle_type' => 'tanker',
                'vehicle_id' => $tanker->id,
                'recorded_at' => "{$today} 09:15:00",
                'latitude' => 9.9301,
                'longitude' => 78.1200,
                'speed' => 0.0,
                'gps_enabled' => true,
                'background_gps_enabled' => true,
            ],
            [
                'vehicle_type' => 'tanker',
                'vehicle_id' => $tanker->id,
                'recorded_at' => "{$today} 09:18:00",
                'gps_enabled' => false,
                'background_gps_enabled' => false,
            ],
        ];

        $batchRes = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/mobile/fleet/ping/batch', ['points' => $batchPoints]);
        $batchRes->assertStatus(200)
            ->assertJsonPath('data.recorded_count', 3);

        // Re-posting same batch is idempotent (no duplicate tracks created)
        $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->postJson('/api/v1/mobile/fleet/ping/batch', ['points' => $batchPoints])
            ->assertStatus(200);

        $rowCount = VehicleGpsTrack::where('vehicle_type', 'tanker')
            ->where('vehicle_id', $tanker->id)
            ->where('track_date', $today)
            ->count();
        $this->assertEquals(4, $rowCount);

        // 3. Query GET /api/v1/mobile/fleet/tracks
        $tracksRes = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->getJson("/api/v1/mobile/fleet/tracks?vehicle_type=tanker&vehicle_id={$tanker->id}&date={$today}");
        $tracksRes->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.summary.total_points', 4)
            ->assertJsonPath('data.summary.gps_off_events', 1);

        $distanceKm = (float) $tracksRes->json('data.summary.total_distance_km');
        $this->assertGreaterThan(0.9, $distanceKm); // ~1.12km from 9.9200 to 9.9301

        $stops = $tracksRes->json('data.stops');
        $this->assertNotEmpty($stops);
        $this->assertEquals($customer->id, $stops[0]['customer_id']);
        $this->assertEquals('Sri Murugan Hotel', $stops[0]['customer_name']);

        // 4. Query summary endpoint
        $summaryRes = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $company->id)
            ->getJson("/api/v1/mobile/fleet/tracks/summary?date={$today}");
        $summaryRes->assertStatus(200);
        $vehicles = collect($summaryRes->json('data.vehicles'));
        $matchedVehicle = $vehicles->firstWhere('vehicle_id', $tanker->id);
        $this->assertNotNull($matchedVehicle);
        $this->assertEquals('TN-67-TR-9988', $matchedVehicle['vehicle_number']);

        // 5. Web CSV export
        $this->flushHeaders();
        $this->app['auth']->forgetGuards();
        $admin = User::whereRaw('LOWER(name) = ?', ['admin'])->where('is_deleted', false)->firstOrFail();
        if (Schema::hasTable('company_user')) {
            DB::table('company_user')->updateOrInsert(
                ['company_id' => $company->id, 'user_id' => $admin->id],
                ['is_default' => false, 'created_at' => now(), 'updated_at' => now()]
            );
        }
        $branchId = (int) (DB::table('company_branches')
            ->where('company_id', $company->id)
            ->where('is_active', true)
            ->value('id') ?? 0);
        $fyId = (int) (DB::table('fiscal_years')
            ->where('company_id', $company->id)
            ->value('id') ?? 0);
        if ($branchId > 0 && Schema::hasTable('company_user_branches')) {
            DB::table('company_user_branches')->updateOrInsert(
                ['company_id' => $company->id, 'user_id' => $admin->id, 'branch_id' => $branchId],
                ['created_at' => now(), 'updated_at' => now()]
            );
        }

        $csvRes = $this->actingAs($admin, 'web')
            ->withHeaders([
                'X-Company-ID' => (string) $company->id,
                'X-Branch-ID' => (string) $branchId,
                'X-Financial-Year-ID' => (string) $fyId,
            ])
            ->withSession([
                'company_id' => $company->id,
                'branch_id' => $branchId,
                'financial_year_id' => $fyId,
            ])
            ->get("/fleet/tracks/export?vehicle_type=tanker&vehicle_id={$tanker->id}&date={$today}");
        $csvRes->assertStatus(200);
        $this->assertStringContainsString('text/csv', (string) $csvRes->headers->get('content-type'));
        $csvBody = $csvRes->streamedContent();
        $this->assertStringContainsString('TN-67-TR-9988', $csvBody);
        $this->assertStringContainsString('Sri Murugan Hotel', $csvBody);
    }
}
