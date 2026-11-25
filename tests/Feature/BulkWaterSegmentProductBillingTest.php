<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class BulkWaterSegmentProductBillingTest extends TestCase
{
    use DatabaseTransactions;

    public function test_configurable_segment_wise_bulk_water_product_and_billing_flows(): void
    {
        $admin = User::where('name', 'admin')->first() ?? User::findOrFail(1);
        $suffix = (string) random_int(1000, 9999);

        // 1. Create a fresh bulk_water company via mobile setup endpoint
        $companyRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/me/companies', [
            'legal_name' => "Segment Bulk Tankers {$suffix} Pvt Ltd",
            'trade_name' => "Segment Tankers {$suffix}",
            'industry_profile' => 'bulk_water',
            'tax_registration_status' => 'unregistered',
            'state_code' => '33',
            'city' => 'Madurai',
            'phone' => '984210' . $suffix,
        ]);
        $companyRes->assertStatus(201)->assertJsonPath('success', true);

        $createdData = $companyRes->json('data');
        $companyId = (int) ($createdData['company']['id'] ?? $createdData['company_id'] ?? 0);
        $branchId = (int) ($createdData['branch_id']
            ?? $createdData['branch']['id']
            ?? DB::table('company_branches')->where('company_id', $companyId)->orderBy('id')->value('id'));
        $this->assertGreaterThan(0, $companyId);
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
            'name' => "Spinning Mill Sump {$suffix}",
            'phone_number' => '984211' . $suffix,
            'address' => 'Kappalur Industrial Estate',
            'city' => 'Madurai',
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        // 2. Verify product metadata for bulk_water exposes SEG / LOAD / KL units & config
        $metaRes = $this->actingAs($admin, 'sanctum')
            ->getJson('/api/v1/products/metadata', $headers);
        $metaRes->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.company_industry', 'bulk_water');
        $unitCodes = collect($metaRes->json('data.units'))->pluck('unit_code')->map(fn ($c) => strtoupper((string) $c))->all();
        $this->assertContains('SEG', $unitCodes);
        $this->assertContains('LOAD', $unitCodes);
        $this->assertContains('KL', $unitCodes);
        $this->assertNotEmpty($metaRes->json('data.bulk_water_config.billing_modes'));

        // 3. Create Configurable Segment-Wise Bulk Water Product (Front 4KL ₹1200 + Middle 6KL ₹1650 + Rear 10KL ₹2500)
        $productRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/products', [
            'name' => "20KL RO Multi-Segment Tanker {$suffix}",
            'is_water_logistics' => true,
            'water_vertical_type' => 'bulk_water',
            'billing_mode' => 'segment',
            'unload_mode' => 'compartment_partial',
            'full_load_price' => 4800,
            'rate_per_kl' => 250,
            'segments' => [
                ['label' => 'Front', 'volume_kl' => 4, 'price' => 1200],
                ['label' => 'Middle', 'volume_kl' => 6, 'price' => 1650],
                ['label' => 'Rear', 'volume_kl' => 10, 'price' => 2500],
            ],
        ], $headers);
        $productRes->assertStatus(201)->assertJsonPath('success', true);
        $prodData = $productRes->json('data');
        $productId = (int) $prodData['id'];

        $this->assertSame('segment', $prodData['billing_mode']);
        $this->assertEqualsWithDelta(20.0, (float) $prodData['total_volume_kl'], 0.01);
        $this->assertSame('20KL', $prodData['water_capacity_spec']);
        $this->assertSame([4.0, 6.0, 10.0, 14.0, 16.0, 20.0], array_map('floatval', $prodData['supported_capacities']));

        $showProdRes = $this->actingAs($admin, 'sanctum')
            ->getJson("/api/v1/products/{$productId}", $headers);
        $showProdRes->assertStatus(200)->assertJsonCount(3, 'data.segments');
        $this->assertEqualsWithDelta(1200.0, (float) $showProdRes->json('data.segments.0.price'), 0.01);
        $this->assertEqualsWithDelta(1650.0, (float) $showProdRes->json('data.segments.1.price'), 0.01);
        $this->assertEqualsWithDelta(2500.0, (float) $showProdRes->json('data.segments.2.price'), 0.01);

        // 4. Truck A inherits segments & billing_mode directly from linked product
        $truckARes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/vehicles', [
            'vehicle_type' => 'tanker',
            'vehicle_number' => "TN-58-SA-{$suffix}",
            'default_product_id' => $productId,
        ], $headers);
        $truckARes->assertStatus(201)->assertJsonPath('success', true);
        $truckAData = $truckARes->json('data');
        $truckAId = (int) $truckAData['id'];
        $this->assertSame('segment', $truckAData['billing_mode']);
        $this->assertEqualsWithDelta(20.0, (float) $truckAData['capacity_kl'], 0.01);
        $this->assertCount(3, $truckAData['compartments']);
        $this->assertEqualsWithDelta(1200.0, (float) $truckAData['compartments'][0]['price'], 0.01);

        // 5. Truck B links same product with DIFFERENT volume (14 KL) & custom segments
        $truckBRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/vehicles', [
            'vehicle_type' => 'tanker',
            'vehicle_number' => "TN-58-SB-{$suffix}",
            'default_product_id' => $productId,
            'unload_mode' => 'compartment_partial',
            'billing_mode' => 'segment',
            'full_load_rate' => 3400,
            'compartments' => [
                ['label' => 'Front', 'volume_kl' => 5, 'price' => 1400],
                ['label' => 'Rear', 'volume_kl' => 9, 'price' => 2300],
            ],
        ], $headers);
        $truckBRes->assertStatus(201)->assertJsonPath('success', true);
        $truckBData = $truckBRes->json('data');
        $truckBId = (int) $truckBData['id'];
        $this->assertEqualsWithDelta(14.0, (float) $truckBData['capacity_kl'], 0.01);
        $this->assertSame([5.0, 9.0, 14.0], array_map('floatval', $truckBData['supported_capacities']));

        // 6. Truck C: single chamber 12 KL, full-load-only flat price ₹3000
        $truckCRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/vehicles', [
            'vehicle_type' => 'tanker',
            'vehicle_number' => "TN-58-SC-{$suffix}",
            'default_product_id' => $productId,
            'unload_mode' => 'full_load_only',
            'billing_mode' => 'full_load',
            'allow_custom_qty_override' => false,
            'capacity_value' => 12,
            'capacity_unit' => 'KL',
            'full_load_rate' => 3000,
        ], $headers);
        $truckCRes->assertStatus(201)->assertJsonPath('success', true);
        $truckCId = (int) $truckCRes->json('data.id');

        // 7. Segment-wise order on Truck A (selected_segments [1, 3] -> 4KL + 10KL = 14KL, ₹1200 + ₹2500 = ₹3700)
        $orderSegRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/tanker-orders', [
            'tanker_id' => $truckAId,
            'customer_id' => $customerId,
            'selected_segments' => [1, 3],
            'destination_site' => 'Mill Tank 1',
        ], $headers);
        $orderSegRes->assertStatus(201)->assertJsonPath('success', true);
        $this->assertEqualsWithDelta(14.0, (float) $orderSegRes->json('data.water_quantity_kl'), 0.01);
        $this->assertEqualsWithDelta(3700.0, (float) $orderSegRes->json('data.trip_rate'), 0.01);
        $this->assertSame('segment', $orderSegRes->json('data.billing_mode'));
        $this->assertSame(2, (int) $orderSegRes->json('data.segments_count'));
        $this->assertSame('partial_compartment', $orderSegRes->json('data.unload_type'));

        // 8. Full-load package discount on Truck A when all 3 segments selected ([1, 2, 3] -> 20KL, ₹4800)
        $orderAllRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/tanker-orders', [
            'tanker_id' => $truckAId,
            'customer_id' => $customerId,
            'selected_segments' => [1, 2, 3],
            'destination_site' => 'Mill Main Sump',
        ], $headers);
        $orderAllRes->assertStatus(201)->assertJsonPath('success', true);
        $this->assertEqualsWithDelta(20.0, (float) $orderAllRes->json('data.water_quantity_kl'), 0.01);
        $this->assertEqualsWithDelta(4800.0, (float) $orderAllRes->json('data.trip_rate'), 0.01);
        $this->assertSame('full_load', $orderAllRes->json('data.unload_type'));

        // 9. Single segment completed trip on Truck B (segment 2 = Rear 9KL @ ₹2300) -> ERP Sale has qty = 1 (segment, NOT 9 KL!)
        $tripSegBRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/trip-sheets', [
            'tanker_id' => $truckBId,
            'customer_id' => $customerId,
            'trip_date' => now()->toDateString(),
            'source_plant' => 'Melur RO Plant',
            'destination_site' => 'Dyeing Sump B',
            'selected_segments' => [2],
            'payment_mode' => 'Credit',
            'paid_amount' => 0,
            'status' => 'completed',
        ], $headers);
        $tripSegBRes->assertStatus(201)->assertJsonPath('success', true);
        $tripSegBId = (int) $tripSegBRes->json('data.id');
        $tripSegBRow = DB::table('water_tanker_trips')->where('id', $tripSegBId)->first();
        $this->assertNotNull($tripSegBRow);
        $this->assertEqualsWithDelta(9.0, (float) $tripSegBRow->water_quantity_kl, 0.01);
        $this->assertEqualsWithDelta(2300.0, (float) $tripSegBRow->trip_rate, 0.01);
        $this->assertSame('segment', $tripSegBRow->billing_mode);
        $this->assertSame(1, (int) $tripSegBRow->segments_count);
        $this->assertNotNull($tripSegBRow->sale_id);

        $saleBRow = DB::table('sales')->where('id', $tripSegBRow->sale_id)->first();
        $this->assertEqualsWithDelta(1.0, (float) $saleBRow->total_qty, 0.01);
        $this->assertEqualsWithDelta(2300.0, (float) $saleBRow->grand_total, 0.01);
        $saleBLines = DB::table('product_sales')->where('sale_id', $tripSegBRow->sale_id)->get();
        $this->assertCount(1, $saleBLines);
        $this->assertEqualsWithDelta(1.0, (float) $saleBLines[0]->qty, 0.01);
        $this->assertEqualsWithDelta(2300.0, (float) $saleBLines[0]->net_unit_price, 0.01);

        // 10. Multi-segment completed trip on Truck A (segments 1 & 3 -> 2 lines on ERP invoice: ₹1200 + ₹2500 = ₹3700)
        $tripMultiRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/trip-sheets', [
            'tanker_id' => $truckAId,
            'customer_id' => $customerId,
            'trip_date' => now()->toDateString(),
            'source_plant' => 'Melur RO Plant',
            'destination_site' => 'Mill Multi-Drop',
            'selected_segments' => [1, 3],
            'payment_mode' => 'Cash',
            'paid_amount' => 3700,
            'status' => 'completed',
        ], $headers);
        $tripMultiRes->assertStatus(201)->assertJsonPath('success', true);
        $tripMultiRow = DB::table('water_tanker_trips')->where('id', (int) $tripMultiRes->json('data.id'))->first();
        $this->assertNotNull($tripMultiRow->sale_id);

        $saleMultiRow = DB::table('sales')->where('id', $tripMultiRow->sale_id)->first();
        $this->assertEqualsWithDelta(2.0, (float) $saleMultiRow->total_qty, 0.01);
        $this->assertEqualsWithDelta(3700.0, (float) $saleMultiRow->grand_total, 0.01);
        $multiLines = DB::table('product_sales')->where('sale_id', $tripMultiRow->sale_id)->orderBy('id')->get();
        $this->assertCount(2, $multiLines);
        $this->assertEqualsWithDelta(1.0, (float) $multiLines[0]->qty, 0.01);
        $this->assertEqualsWithDelta(1200.0, (float) $multiLines[0]->net_unit_price, 0.01);
        $this->assertEqualsWithDelta(1.0, (float) $multiLines[1]->qty, 0.01);
        $this->assertEqualsWithDelta(2500.0, (float) $multiLines[1]->net_unit_price, 0.01);

        // 11. Truck C full-load enforcement + full-load flat billing trip
        $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/tanker-orders', [
            'tanker_id' => $truckCId,
            'customer_id' => $customerId,
            'water_quantity_kl' => 6,
            'destination_site' => 'Reject Partial Sump',
        ], $headers)->assertStatus(422);

        $tripCRes = $this->actingAs($admin, 'sanctum')->postJson('/api/v1/water/trip-sheets', [
            'tanker_id' => $truckCId,
            'customer_id' => $customerId,
            'trip_date' => now()->toDateString(),
            'source_plant' => 'Melur RO Plant',
            'destination_site' => 'Full Load Sump C',
            'payment_mode' => 'Cash',
            'paid_amount' => 3000,
            'status' => 'completed',
        ], $headers);
        $tripCRes->assertStatus(201)->assertJsonPath('success', true);
        $tripCRow = DB::table('water_tanker_trips')->where('id', (int) $tripCRes->json('data.id'))->first();
        $this->assertEqualsWithDelta(12.0, (float) $tripCRow->water_quantity_kl, 0.01);
        $this->assertEqualsWithDelta(3000.0, (float) $tripCRow->trip_rate, 0.01);
        $this->assertSame('full_load', $tripCRow->billing_mode);

        $saleCRow = DB::table('sales')->where('id', $tripCRow->sale_id)->first();
        $this->assertEqualsWithDelta(1.0, (float) $saleCRow->total_qty, 0.01);
        $this->assertEqualsWithDelta(3000.0, (float) $saleCRow->grand_total, 0.01);
    }
}
