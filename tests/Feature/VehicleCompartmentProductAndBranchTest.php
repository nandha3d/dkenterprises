<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class VehicleCompartmentProductAndBranchTest extends TestCase
{
    use DatabaseTransactions;

    public function test_vehicle_types_inline_crud_compartment_product_links_and_mobile_branch_creation(): void
    {
        $admin = User::where('name', 'admin')->first() ?? User::findOrFail(1);
        $suffix = (string) random_int(1000, 9999);

        // Create a fresh bulk_water company via the mobile creation endpoint
        $companyRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/me/companies', [
            'legal_name' => "DK Bulk Tankers {$suffix} Pvt Ltd",
            'trade_name' => "DK Bulk Tankers {$suffix}",
            'industry_profile' => 'bulk_water',
            'tax_registration_status' => 'unregistered',
            'state_code' => '33',
            'city' => 'Madurai',
            'phone' => '9842100001',
        ]);
        $companyRes->assertStatus(201)->assertJsonPath('success', true);

        $createdData = $companyRes->json('data');
        $companyId = (int) ($createdData['company']['id'] ?? $createdData['company_id'] ?? 0);
        $this->assertGreaterThan(0, $companyId);

        $branchId = (int) ($createdData['branch_id']
            ?? $createdData['branch']['id']
            ?? DB::table('company_branches')->where('company_id', $companyId)->orderBy('id')->value('id'));
        $this->assertGreaterThan(0, $branchId);

        $headers = [
            'X-Company-ID' => (string) $companyId,
            'X-Branch-ID' => (string) $branchId,
            'Accept' => 'application/json',
        ];

        $custGroupId = (int) (DB::table('customer_groups')->orderBy('id')->value('id') ?? 1);
        $customerId = (int) DB::table('customers')->insertGetId([
            'company_id' => $companyId,
            'customer_group_id' => $custGroupId,
            'name' => "Madurai Textile Sump {$suffix}",
            'phone_number' => '984210' . $suffix,
            'address' => ' Bypass Road',
            'city' => 'Madurai',
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        // ---------------------------------------------------------------------
        // A. Inline Vehicle Types CRUD & Active-Usage Guard
        // ---------------------------------------------------------------------
        $typesRes = $this->actingAs($admin, 'sanctum')
            ->getJson('/api/v1/water/vehicle-types', $headers);
        $typesRes->assertStatus(200)->assertJsonPath('success', true);
        $defaultCodes = collect($typesRes->json('data'))->pluck('code')->all();
        foreach (['tanker', 'truck', 'auto', 'can_vehicle'] as $expectedCode) {
            $this->assertContains($expectedCode, $defaultCodes);
        }

        $addTypeRes = $this->actingAs($admin, 'sanctum')
            ->postJson('/api/v1/water/vehicle-types', [
                'label' => 'Tractor Tanker',
                'code' => 'tractor_tanker',
                'default_unit' => 'KL',
                'is_bulk_water' => true,
                'supports_compartments' => true,
            ], $headers);
        $addTypeRes->assertStatus(201)->assertJsonPath('success', true);
        $this->assertContains(
            'tractor_tanker',
            collect($addTypeRes->json('data.types'))->pluck('code')->all()
        );

        $tractorRes = $this->actingAs($admin, 'sanctum')
            ->postJson('/api/v1/water/vehicles', [
                'vehicle_type' => 'tractor_tanker',
                'vehicle_number' => "TN-58-TR-{$suffix}",
                'capacity_value' => 8,
                'capacity_unit' => 'KL',
                'unload_mode' => 'full_load_only',
            ], $headers);
        $tractorRes->assertStatus(201)->assertJsonPath('success', true);
        $tractorVehicleId = (int) $tractorRes->json('data.id');

        // Blocking deletion while an active vehicle still uses the type
        $blockedDeleteRes = $this->actingAs($admin, 'sanctum')
            ->deleteJson('/api/v1/water/vehicle-types/tractor_tanker', [], $headers);
        $blockedDeleteRes->assertStatus(422)->assertJsonPath('success', false);

        // Remove the vehicle first, then delete the vehicle type cleanly
        $this->actingAs($admin, 'sanctum')
            ->deleteJson("/api/v1/water/vehicles/{$tractorVehicleId}", [], $headers)
            ->assertStatus(200)
            ->assertJsonPath('success', true);

        $deleteTypeRes = $this->actingAs($admin, 'sanctum')
            ->deleteJson('/api/v1/water/vehicle-types/tractor_tanker', [], $headers);
        $deleteTypeRes->assertStatus(200)->assertJsonPath('success', true);
        $this->assertNotContains(
            'tractor_tanker',
            collect($deleteTypeRes->json('data.types'))->pluck('code')->all()
        );

        // ---------------------------------------------------------------------
        // B. No-Compartment (full_load_only) Truck + Inline Product Creation + Partial Rejection
        // ---------------------------------------------------------------------
        $fullTankerRes = $this->actingAs($admin, 'sanctum')
            ->postJson('/api/v1/water/vehicles', [
                'vehicle_type' => 'tanker',
                'vehicle_number' => "TN-58-BW-{$suffix}",
                'capacity_value' => 20,
                'capacity_unit' => 'KL',
                'unload_mode' => 'full_load_only',
                'allow_custom_qty_override' => false,
                'rate_per_kl' => 200,
                'full_load_rate' => 4000,
                'new_product' => [
                    'name' => "RO Bulk Water 20KL {$suffix}",
                    'price' => 200,
                    'hsn_code' => '22019090',
                ],
            ], $headers);
        $fullTankerRes->assertStatus(201)->assertJsonPath('success', true);
        $fullTankerData = $fullTankerRes->json('data');
        $fullTankerId = (int) $fullTankerData['id'];
        $linkedProductId = (int) ($fullTankerData['default_product_id'] ?? 0);

        $this->assertSame('full_load_only', $fullTankerData['unload_mode']);
        $this->assertFalse((bool) $fullTankerData['has_compartments']);
        $this->assertSame([20.0], array_map('floatval', $fullTankerData['supported_capacities']));
        $this->assertGreaterThan(0, $linkedProductId);
        $this->assertDatabaseHas('products', [
            'id' => $linkedProductId,
            'company_id' => $companyId,
            'name' => "RO Bulk Water 20KL {$suffix}",
        ]);

        // Partial unload quantity must be rejected (422) for full-load-only vehicle
        $partialRejectedRes = $this->actingAs($admin, 'sanctum')
            ->postJson('/api/v1/water/tanker-orders', [
                'tanker_id' => $fullTankerId,
                'customer_id' => $customerId,
                'water_quantity_kl' => 10,
                'destination_site' => 'Factory Sump',
            ], $headers);
        $partialRejectedRes->assertStatus(422)->assertJsonPath('success', false);

        // Full 20 KL order succeeds and links product_id + unload_type = full_load
        $fullOrderRes = $this->actingAs($admin, 'sanctum')
            ->postJson('/api/v1/water/tanker-orders', [
                'tanker_id' => $fullTankerId,
                'customer_id' => $customerId,
                'water_quantity_kl' => 20,
                'destination_site' => 'Factory Sump',
            ], $headers);
        $fullOrderRes->assertStatus(201)->assertJsonPath('success', true);
        $fullOrderTripId = (int) $fullOrderRes->json('data.id');

        $fullOrderRow = DB::table('water_tanker_trips')->where('id', $fullOrderTripId)->first();
        $this->assertNotNull($fullOrderRow);
        $this->assertSame($linkedProductId, (int) $fullOrderRow->product_id);
        $this->assertSame('full_load', $fullOrderRow->unload_type);

        // ---------------------------------------------------------------------
        // C. Multi-Compartment Truck (3 -> 2 Compartments Live Customization) & Partial Unload Trip
        // ---------------------------------------------------------------------
        $compTankerRes = $this->actingAs($admin, 'sanctum')
            ->postJson('/api/v1/water/vehicles', [
                'vehicle_type' => 'tanker',
                'vehicle_number' => "TN-58-CP-{$suffix}",
                'capacity_unit' => 'KL',
                'unload_mode' => 'compartment_partial',
                'compartments' => [
                    ['label' => 'Front', 'capacity_kl' => 5],
                    ['label' => 'Middle', 'capacity_kl' => 5],
                    ['label' => 'Rear', 'capacity_kl' => 10],
                ],
                'default_product_id' => $linkedProductId,
                'rate_per_kl' => 210,
            ], $headers);
        $compTankerRes->assertStatus(201)->assertJsonPath('success', true);
        $compTankerData = $compTankerRes->json('data');
        $compTankerId = (int) $compTankerData['id'];

        $this->assertEqualsWithDelta(20.0, (float) $compTankerData['capacity_kl'], 0.01);
        $this->assertSame(3, (int) $compTankerData['compartment_count']);
        $this->assertSame([5.0, 10.0, 15.0, 20.0], array_map('floatval', $compTankerData['supported_capacities']));

        // Customize anytime to 2 compartments (6 + 6 = 12 KL) and updated per-KL rate
        $updateCompRes = $this->actingAs($admin, 'sanctum')
            ->putJson("/api/v1/water/vehicles/{$compTankerId}", [
                'unload_mode' => 'compartment_partial',
                'compartments' => [
                    ['label' => 'Comp 1', 'capacity_kl' => 6],
                    ['label' => 'Comp 2', 'capacity_kl' => 6],
                ],
                'rate_per_kl' => 225,
            ], $headers);
        $updateCompRes->assertStatus(200)->assertJsonPath('success', true);
        $updatedCompData = $updateCompRes->json('data');

        $this->assertEqualsWithDelta(12.0, (float) $updatedCompData['capacity_kl'], 0.01);
        $this->assertSame(2, (int) $updatedCompData['compartment_count']);
        $this->assertSame([6.0, 12.0], array_map('floatval', $updatedCompData['supported_capacities']));

        // Complete a partial 6 KL unload trip sheet using Comp 1
        $partialTripRes = $this->actingAs($admin, 'sanctum')
            ->postJson('/api/v1/water/trip-sheets', [
                'tanker_id' => $compTankerId,
                'customer_id' => $customerId,
                'trip_date' => now()->toDateString(),
                'source_plant' => 'Melur RO Plant',
                'destination_site' => 'Textile Dyeing Unit',
                'water_quantity_kl' => 6,
                'unloaded_compartments' => [
                    ['index' => 1, 'label' => 'Comp 1', 'capacity_kl' => 6],
                ],
                'payment_mode' => 'Credit',
                'paid_amount' => 0,
                'status' => 'completed',
            ], $headers);
        $partialTripRes->assertStatus(201)->assertJsonPath('success', true);
        $partialTripId = (int) $partialTripRes->json('data.id');

        $partialTripRow = DB::table('water_tanker_trips')->where('id', $partialTripId)->first();
        $this->assertNotNull($partialTripRow);
        $this->assertSame($linkedProductId, (int) $partialTripRow->product_id);
        $this->assertSame('partial_compartment', $partialTripRow->unload_type);
        $this->assertNotEmpty(json_decode((string) $partialTripRow->unloaded_compartments_json, true));
        $this->assertNotNull($partialTripRow->sale_id);

        // ---------------------------------------------------------------------
        // D. Mobile Branch Creation & Default Warehouse Provisioning
        // ---------------------------------------------------------------------
        $branchRes = $this->actingAs($admin, 'sanctum')
            ->postJson("/api/v1/companies/{$companyId}/branches", [
                'name' => 'Coimbatore Depot',
                'address' => 'Avinashi Road, Coimbatore',
                'phone' => '9842100077',
                'create_warehouse' => true,
            ], $headers);
        $branchRes->assertStatus(201)->assertJsonPath('success', true);
        $this->assertSame('Coimbatore Depot', $branchRes->json('data.branch.name'));
        $this->assertSame('COIMBATORE_DEPOT', $branchRes->json('data.branch.code'));
        $this->assertNotNull($branchRes->json('data.warehouse'));
        $this->assertSame('Coimbatore Depot Warehouse', $branchRes->json('data.warehouse.name'));

        $listBranchesRes = $this->actingAs($admin, 'sanctum')
            ->getJson("/api/v1/companies/{$companyId}/branches", $headers);
        $listBranchesRes->assertStatus(200)->assertJsonPath('success', true);
        $this->assertContains(
            'Coimbatore Depot',
            collect($listBranchesRes->json('data'))->pluck('name')->all()
        );

        $meRes = $this->actingAs($admin, 'sanctum')
            ->getJson('/api/v1/me', $headers);
        $meRes->assertStatus(200)->assertJsonPath('success', true);
        $meCompany = collect($meRes->json('data.companies'))->firstWhere('id', $companyId);
        $this->assertNotNull($meCompany);
        $this->assertContains(
            'Coimbatore Depot',
            collect($meCompany['branches'] ?? [])->pluck('name')->all()
        );
    }
}
