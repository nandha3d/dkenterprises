<?php

namespace Tests\Feature;

use App\Models\Company;
use App\Models\Employee;
use App\Models\Payroll;
use App\Models\User;
use App\Models\WaterCanDelivery;
use App\Models\WaterTanker;
use App\Models\WaterTankerTrip;
use App\Services\Accounting\AccountingService;
use App\Services\Platform\CompanySetupService;
use App\Services\Water\FleetDispatchService;
use App\Support\StaffIdentityResolver;
use Carbon\Carbon;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\ValidationException;
use Tests\TestCase;

class ErpCompleteAuditAndDispatchWorkflowTest extends TestCase
{
    public function test_complete_erp_audit_and_workflow()
    {
        // 1. Ensure driver roles and owner role exist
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
        $this->assertTrue(DB::table('roles')->whereRaw("LOWER(name) = 'driver'")->exists());

        // 2. Mobile Company Creation
        $setupService = app(CompanySetupService::class);
        $superAdmin = User::first();
        if ($superAdmin) {
            $superAdmin->update(['role_id' => $ownerRoleId, 'is_active' => true, 'is_deleted' => false]);
        } else {
            $superAdmin = User::create([
                'name' => 'Super Admin',
                'email' => 'admin@erp.local',
                'password' => bcrypt('admin123'),
                'role_id' => $ownerRoleId,
                'is_active' => true,
                'is_deleted' => false,
            ]);
        }
        \Illuminate\Support\Facades\Auth::login($superAdmin);
        $this->actingAs($superAdmin);

        $companyPayload = [
            'name' => 'DK Mineral Waters ' . uniqid(),
            'industry' => 'packaged_water',
            'state_code' => '33',
            'tax_registration_status' => 'unregistered',
            'phone' => '9842100099',
            'switch_active' => true,
        ];

        $creationResult = $setupService->createFromInput($superAdmin->id, $companyPayload);
        $this->assertNotNull($creationResult['company']);
        $company = $creationResult['company'];
        $companyId = (int) $company->id;
        $this->assertGreaterThan(0, $companyId);
        $this->assertGreaterThan(0, $creationResult['branch_id']);
        $this->assertGreaterThan(0, $creationResult['financial_year_id']);

        // 3. Driver & Staff Configuration in HRM
        // Create Driver Staff
        $driverUser = StaffIdentityResolver::syncEmployeeUser(
            new Employee(['name' => 'Karthik Driver', 'company_id' => $companyId]),
            $companyId,
            [
                'name' => 'karthik_driver_' . uniqid(),
                'email' => 'karthik_' . uniqid() . '@erp.local',
                'phone' => '9842100010',
                'role_id' => DB::table('roles')->whereRaw("LOWER(name) = 'driver'")->value('id'),
                'create_user' => true,
                'password' => 'driver123',
            ]
        );

        $driverEmployee = StaffIdentityResolver::syncUserEmployee($driverUser, $companyId, [
            'role_id' => $driverUser->role_id,
            'name' => 'Karthik Driver',
            'phone' => '9842100010',
            'assigned_vehicle_type' => 'truck',
            'license_number' => 'TN-28-2020-0012345',
            'license_expiry_date' => Carbon::now()->addYears(3)->toDateString(),
            'basic_salary' => 18000.0,
            'driver_allowance_rate' => 60.0,
            'driver_allowance_type' => 'per_trip',
            'is_active' => true,
        ]);

        $this->assertNotNull($driverEmployee);
        $this->assertTrue($driverEmployee->isDriver());
        $this->assertEquals('truck', $driverEmployee->assigned_vehicle_type);

        // Create Non-Driver Staff (e.g., Accountant / Cashier)
        $cashierRoleId = DB::table('roles')->whereRaw("LOWER(name) NOT LIKE '%driver%' AND LOWER(name) NOT LIKE '%admin%'")->value('id') ?: 4;
        $staffUser = User::create([
            'name' => 'priya_cashier_' . uniqid(),
            'email' => 'priya_' . uniqid() . '@erp.local',
            'phone' => '9842100020',
            'password' => bcrypt('staff123'),
            'role_id' => $cashierRoleId,
            'is_active' => true,
            'is_deleted' => false,
        ]);
        $staffEmployee = StaffIdentityResolver::syncUserEmployee($staffUser, $companyId, [
            'role_id' => $cashierRoleId,
            'name' => 'Priya Cashier',
            'basic_salary' => 15000.0,
            'is_active' => true,
        ]);
        $this->assertFalse($staffEmployee->isDriver());

        // 4. Vehicle Configuration: Truck, Auto, Tanker, Can Vehicle
        $dispatchService = app(FleetDispatchService::class);

        // A) Truck
        $truck = $dispatchService->upsertVehicle([
            'vehicle_number' => 'TN-33-AA-' . rand(1000, 9999),
            'vehicle_type' => 'truck',
            'capacity_value' => 100,
            'capacity_unit' => 'CANS',
            'driver_employee_id' => $driverEmployee->id,
        ], null, $companyId);
        $this->assertEquals('truck', $truck->vehicle_type);
        $this->assertEquals($driverEmployee->id, $truck->driver_employee_id);

        // B) Auto
        $auto = $dispatchService->upsertVehicle([
            'vehicle_number' => 'TN-33-AB-' . rand(1000, 9999),
            'vehicle_type' => 'auto',
            'capacity_value' => 50,
            'capacity_unit' => 'CANS',
        ], null, $companyId);
        $this->assertEquals('auto', $auto->vehicle_type);

        // C) Enforce that assigning a Non-Driver to Truck/Auto throws ValidationException!
        $rejectedNonDriver = false;
        try {
            $dispatchService->upsertVehicle([
                'vehicle_number' => 'TN-33-AC-' . rand(1000, 9999),
                'vehicle_type' => 'truck',
                'driver_employee_id' => $staffEmployee->id, // Non-driver!
            ], null, $companyId);
        } catch (ValidationException $e) {
            $rejectedNonDriver = true;
        }
        $this->assertTrue($rejectedNonDriver, 'Assigning non-driver to truck must be strictly rejected!');

        // 5. Two-Step Order-to-Dispatch Process
        // Create an open order
        $custGroupId = DB::table('customer_groups')->value('id')
            ?? DB::table('customer_groups')->insertGetId(['name' => 'Retail', 'percentage' => '0', 'is_active' => true]);

        $customerId = DB::table('customers')->insertGetId([
            'name' => 'Sri Ram Bakery',
            'phone_number' => '9842100055',
            'customer_group_id' => $custGroupId,
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $orderId = DB::table('water_can_deliveries')->insertGetId([
            'company_id' => $companyId,
            'customer_id' => $customerId,
            'delivery_no' => 'CAN-ORD-' . uniqid(),
            'delivery_date' => now()->toDateString(),
            'cans_delivered' => 20,
            'status' => 'pending',
            'dispatch_stage' => 'pending_vehicle',
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        // STRICT CHECK: Trying to assign Driver BEFORE Vehicle must be REJECTED!
        $driverBeforeVehicleRejected = false;
        try {
            $dispatchService->assignDriverToOrder('can', $orderId, $driverEmployee->id, $superAdmin->id);
        } catch (ValidationException $e) {
            $driverBeforeVehicleRejected = true;
        }
        $this->assertTrue($driverBeforeVehicleRejected, 'Assigning driver before vehicle must be strictly rejected!');

        // STEP 1: Owner / Manager assigns Truck first
        $step1Result = $dispatchService->assignVehicleToOrder('can', $orderId, $truck->id, $superAdmin->id);
        $this->assertEquals(FleetDispatchService::STAGE_VEHICLE_ASSIGNED, $step1Result['dispatch_stage']);
        $this->assertEquals($truck->vehicle_number, $step1Result['vehicle_number']);

        // Check available drivers
        $availDrivers = $dispatchService->getAvailableDrivers('truck', $companyId);
        $this->assertTrue($availDrivers->contains('id', $driverEmployee->id));

        // STEP 2: Owner / Manager assigns Available Driver second
        $step2Result = $dispatchService->assignDriverToOrder('can', $orderId, $driverEmployee->id, $superAdmin->id);
        $this->assertEquals(FleetDispatchService::STAGE_DRIVER_ASSIGNED, $step2Result['dispatch_stage']);
        $this->assertEquals($driverEmployee->name, $step2Result['driver_name']);

        // Verify order record in DB has both vehicle and driver populated
        $orderInDb = DB::table('water_can_deliveries')->where('id', $orderId)->first();
        $this->assertEquals($truck->id, $orderInDb->vehicle_id);
        $this->assertEquals($driverEmployee->id, $orderInDb->driver_employee_id);
        $this->assertEquals($driverUser->id, $orderInDb->driver_user_id);

        // 6. HRM Attendance & Dynamic Payroll Calculation
        // Record 25 Present days, 2 Half days, 3 Lates
        $currentMonth = Carbon::now()->format('Y-m');
        $start = Carbon::parse($currentMonth . '-01')->startOfMonth()->toDateString();

        for ($day = 1; $day <= 25; $day++) {
            $date = Carbon::parse($currentMonth . '-' . str_pad((string) $day, 2, '0', STR_PAD_LEFT))->toDateString();
            DB::table('attendances')->updateOrInsert(
                ['employee_id' => $driverEmployee->id, 'date' => $date],
                [
                    'company_id' => $companyId,
                    'user_id' => $driverUser->id,
                    'status' => 1,
                    'attendance_status' => 'present',
                    'checkin' => '08:30:00',
                    'checkout' => '18:00:00',
                    'is_late' => ($day <= 3),
                    'late_minutes' => ($day <= 3) ? 15 : 0,
                    'worked_minutes' => 570,
                    'updated_at' => now(),
                    'created_at' => now(),
                ]
            );
        }

        // Record 2 Half days
        for ($day = 26; $day <= 27; $day++) {
            $date = Carbon::parse($currentMonth . '-' . str_pad((string) $day, 2, '0', STR_PAD_LEFT))->toDateString();
            DB::table('attendances')->updateOrInsert(
                ['employee_id' => $driverEmployee->id, 'date' => $date],
                [
                    'company_id' => $companyId,
                    'user_id' => $driverUser->id,
                    'status' => 1,
                    'attendance_status' => 'half_day',
                    'checkin' => '08:30:00',
                    'checkout' => '13:00:00',
                    'is_late' => false,
                    'worked_minutes' => 270,
                    'updated_at' => now(),
                    'created_at' => now(),
                ]
            );
        }

        // Record Driver Advance debit (₹1,500)
        DB::table('employee_transactions')->insert([
            'company_id' => $companyId,
            'employee_id' => $driverEmployee->id,
            'date' => now()->toDateString(),
            'amount' => 1500.0,
            'type' => 'debit',
            'category' => 'advance',
            'is_settled' => false,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        // Complete 10 delivery trips during month to earn trip allowances (10 * ₹60 = ₹600)
        for ($t = 1; $t <= 10; $t++) {
            DB::table('water_can_deliveries')->insert([
                'company_id' => $companyId,
                'customer_id' => $customerId,
                'delivery_no' => 'CAN-COMP-' . uniqid(),
                'delivery_date' => now()->toDateString(),
                'driver_employee_id' => $driverEmployee->id,
                'driver_user_id' => $driverUser->id,
                'vehicle_id' => $truck->id,
                'status' => 'completed',
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }

        // Call Payroll Calculation
        $hrmCtrl = app(\App\Http\Controllers\Api\V1\HrmApiController::class);
        $request = \Illuminate\Http\Request::create('/api/v1/hrm/payroll/calculate', 'POST', [
            'employee_id' => $driverEmployee->id,
            'month' => $currentMonth,
        ]);
        $request->headers->set('X-Company-ID', (string) $companyId);

        $previewResp = $hrmCtrl->calculatePayrollPreview($request);
        $previewData = json_decode($previewResp->getContent(), true);

        $this->assertTrue($previewData['success']);
        $b = $previewData['data'];
        $this->assertEquals(25, $b['attendance']['present_days']);
        $this->assertEquals(2, $b['attendance']['half_days']);
        $this->assertGreaterThan(0, $b['earnings']['trip_allowance_amount']);
        $this->assertEquals(1500.0, $b['deductions']['advance_deduction']);
        $this->assertGreaterThan(0, $b['net_payable']);

        // Finalize Payroll & verify Double-Entry Accounting Posting
        $storeReq = \Illuminate\Http\Request::create('/api/v1/hrm/payroll', 'POST', [
            'employee_id' => $driverEmployee->id,
            'month' => $currentMonth,
            'paying_method' => 'Cash',
        ]);
        $storeReq->headers->set('X-Company-ID', (string) $companyId);

        $storeResp = $hrmCtrl->storePayroll($storeReq);
        $storeData = json_decode($storeResp->getContent(), true);

        $this->assertTrue($storeData['success']);
        $payrollRecord = $storeData['data']['payroll'];
        $this->assertNotNull($payrollRecord['id']);
        $this->assertNotNull($storeData['data']['journal_entry_id']);

        // Verify that advance transaction was marked settled!
        $unsettledAdvances = DB::table('employee_transactions')
            ->where('employee_id', $driverEmployee->id)
            ->where('is_settled', false)
            ->count();
        $this->assertEquals(0, $unsettledAdvances, 'Advance transaction must be marked settled upon payroll disbursement');

        echo "\n[PASS] All DK Enterprises ERP modules, vehicle & driver configuration, two-step dispatch, HRM attendance payroll & mobile company creation successfully verified!\n";
    }
}
