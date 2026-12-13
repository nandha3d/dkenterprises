<?php

namespace Tests\Feature;

use App\Models\Attendance;
use App\Models\Company;
use App\Models\CompanyBranch;
use App\Models\Customer;
use App\Models\Employee;
use App\Models\Expense;
use App\Models\ExpenseCategory;
use App\Models\Product;
use App\Models\Sale;
use App\Models\User;
use App\Models\Warehouse;
use App\Services\Hrm\DailyAttendanceSummaryService;
use App\Services\Hrm\GeofenceAttendanceService;
use App\Services\Platform\PermissionResolverService;
use App\Support\StaffIdentityResolver;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Spatie\Permission\Models\Role;
use Tests\TestCase;

class SixteenItemUpgradeVerificationTest extends TestCase
{
    use DatabaseTransactions;

    private function adminUser(): User
    {
        return User::where('role_id', '<=', 2)->orderBy('id')->firstOrFail();
    }

    private function activeCompanyId(): int
    {
        return (int) (DB::table('companies')->where('status', 'active')->orderBy('id')->value('id') ?? 1);
    }

    public function test_permission_matrix_role_and_user_allow_deny_overrides(): void
    {
        $admin = $this->adminUser();
        $companyId = $this->activeCompanyId();
        $role = Role::firstOrCreate(['id' => 4], ['name' => 'Staff', 'guard_name' => 'web']);

        $staffUser = User::create([
            'name' => 'Matrix Test Cashier',
            'email' => 'matrix_test_' . uniqid() . '@erp.local',
            'phone' => '9' . random_int(100000000, 999999999),
            'password' => bcrypt('secret123'),
            'role_id' => $role->id,
            'is_active' => true,
            'is_deleted' => false,
        ]);
        DB::table('company_user')->insertOrIgnore([
            'company_id' => $companyId,
            'user_id' => $staffUser->id,
            'is_default' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $resolver = app(PermissionResolverService::class);
        $resolver->ensureCatalogPermissionsExist();
        $resolver->syncRolePermissions($role->id, ['expenses-index', 'expenses-add']);

        $this->assertTrue($resolver->userHasPermission($staffUser, 'expenses-index', $companyId));
        $this->assertFalse($resolver->userHasPermission($staffUser, 'expenses-delete', $companyId));

        // Per-user explicit allow + deny override
        $this->actingAs($admin, 'sanctum')
            ->putJson("/api/v1/permissions/users/{$staffUser->id}", [
                'overrides' => [
                    'expenses-delete' => 'allow',
                    'expenses-add' => 'deny',
                ],
            ])
            ->assertStatus(200)
            ->assertJsonPath('success', true);

        $this->assertTrue($resolver->userHasPermission($staffUser, 'expenses-delete', $companyId));
        $this->assertFalse($resolver->userHasPermission($staffUser, 'expenses-add', $companyId));

        // Verify /api/v1/me returns effective resolved permissions
        $meRes = $this->actingAs($staffUser, 'sanctum')->getJson('/api/v1/me');
        $meRes->assertStatus(200);
        $perms = $meRes->json('data.permissions') ?? [];
        $this->assertContains('expenses-delete', $perms);
        $this->assertNotContains('expenses-add', $perms);
    }

    public function test_expense_qty_unit_instant_category_and_safe_delete(): void
    {
        $admin = $this->adminUser();
        $companyId = $this->activeCompanyId();

        // 1. Instant category creation
        $catRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/expenses/categories', [
                'name' => 'Packaging Film ' . uniqid(),
            ]);
        $catRes->assertStatus(201);
        $catId = (int) $catRes->json('data.id');
        $this->assertGreaterThan(0, $catId);

        // 2. Store expense with qty + unit
        $expRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/expenses', [
                'expense_category_id' => $catId,
                'qty' => 5,
                'unit' => 'Case',
                'unit_price' => 120,
                'amount' => 600,
                'note' => 'Packaging stock purchase',
            ]);
        $expRes->assertStatus(201);
        $expId = (int) $expRes->json('data.id');
        $saved = Expense::findOrFail($expId);
        $this->assertEquals(5.0, (float) $saved->qty);
        $this->assertSame('Case', $saved->unit);
        $this->assertEquals(600.0, (float) $saved->amount);

        // 3. Safe delete (soft delete + deleted_by)
        $delRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->deleteJson("/api/v1/expenses/{$expId}");
        $delRes->assertStatus(200)->assertJsonPath('data.deleted', true);
        $this->assertSoftDeleted('expenses', ['id' => $expId]);
    }

    public function test_pos_colors_save_and_reset_plus_bootstrap_branch_gating(): void
    {
        $admin = $this->adminUser();
        $companyId = $this->activeCompanyId();
        $branchId = (int) (DB::table('company_branches')->where('company_id', $companyId)->orderBy('id')->value('id') ?? 1);

        $saveRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId, 'X-Branch-ID' => (string) $branchId])
            ->postJson('/api/v1/pos/colors', [
                'pos_colors' => [
                    'header_bg' => '#123456',
                    'canvas_bg' => '#F8FAFC',
                    'primary_btn' => '#D97706',
                ],
            ]);
        $saveRes->assertStatus(200)
            ->assertJsonPath('data.pos_colors.header_bg', '#123456');

        $boot = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId, 'X-Branch-ID' => (string) $branchId])
            ->getJson('/api/v1/pos/bootstrap');
        $boot->assertStatus(200)
            ->assertJsonPath('data.branch_id', $branchId)
            ->assertJsonPath('data.pos_colors.header_bg', '#123456');

        $resetRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId, 'X-Branch-ID' => (string) $branchId])
            ->postJson('/api/v1/pos/colors', ['reset' => true]);
        $resetRes->assertStatus(200)->assertJsonPath('data.reset', true);
    }

    public function test_water_driver_ledger_vehicles_and_settlements_date_range(): void
    {
        $admin = $this->adminUser();
        $companyId = $this->activeCompanyId();

        $vehRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/water/vehicles');
        $vehRes->assertStatus(200)->assertJsonPath('success', true);

        $ledgerRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/mobile/driver/ledger?period=today');
        $ledgerRes->assertStatus(200)
            ->assertJsonStructure(['success', 'data' => ['range', 'summary', 'item_breakdown', 'entries', 'settlements']]);

        $settleRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/water/driver-settlements?period=custom&date_from=' . now()->subDays(7)->toDateString() . '&date_to=' . now()->toDateString());
        $settleRes->assertStatus(200)
            ->assertJsonStructure(['success', 'data' => ['range', 'summary', 'activities']]);
    }

    public function test_delegated_attendance_auto_geofence_and_daily_summary(): void
    {
        $companyId = $this->activeCompanyId();
        $branch = CompanyBranch::where('company_id', $companyId)->orderBy('id')->first();
        $branchId = $branch?->id;

        $admin = User::create([
            'name' => 'Matrix Test Admin',
            'email' => 'matrix_admin_' . uniqid() . '@erp.local',
            'phone' => '9' . random_int(100000000, 999999999),
            'password' => bcrypt('secret123'),
            'role_id' => 1,
            'is_active' => true,
            'is_deleted' => false,
        ]);
        DB::table('company_user')->insertOrIgnore([
            'company_id' => $companyId,
            'user_id' => $admin->id,
            'is_default' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $cashier = User::create([
            'name' => 'Delegated Cashier Test',
            'email' => 'delegate_cashier_' . uniqid() . '@erp.local',
            'phone' => '9' . random_int(100000000, 999999999),
            'password' => bcrypt('secret123'),
            'role_id' => 4,
            'is_active' => true,
            'is_deleted' => false,
        ]);
        DB::table('company_user')->insertOrIgnore([
            'company_id' => $companyId,
            'user_id' => $cashier->id,
            'is_default' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        // Assign delegate & enable auto-geofence with 1 min dwell
        $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/hrm/attendance/delegates', [
                'user_ids' => [$cashier->id],
                'auto_geofence_checkin' => true,
                'auto_geofence_checkout' => true,
                'geofence_exit_dwell_minutes' => 1,
            ])
            ->assertStatus(200);

        $geoService = app(GeofenceAttendanceService::class);
        $this->assertTrue($geoService->canUserTakeTeamAttendance($cashier, $companyId, $branchId));

        $emp = StaffIdentityResolver::syncUserEmployee($cashier, $companyId);
        $this->assertNotNull($emp);

        // Delegated bulk attendance mark
        $this->actingAs($cashier, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/hrm/attendance/bulk-mark', [
                'date' => now()->toDateString(),
                'entries' => [
                    ['employee_id' => $emp->id, 'status' => 'late', 'note' => 'Marked by cashier'],
                ],
            ])
            ->assertStatus(200)
            ->assertJsonPath('data.saved_count', 1);

        // Daily summary normalizes both late mobile/delegated rows
        $summaryRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/hrm/attendance/daily-summary?date=' . now()->toDateString());
        $summaryRes->assertStatus(200)
            ->assertJsonStructure(['success', 'data' => ['counts', 'present', 'late', 'on_leave', 'absent']]);
        $this->assertGreaterThanOrEqual(1, (int) $summaryRes->json('data.counts.late_count'));

        // Test auto-geofence entry check-in for a fresh user inside the fence
        $geoUser = User::create([
            'name' => 'Auto Geofence Staff',
            'email' => 'autogeo_' . uniqid() . '@erp.local',
            'phone' => '9' . random_int(100000000, 999999999),
            'password' => bcrypt('secret123'),
            'role_id' => 4,
            'is_active' => true,
            'is_deleted' => false,
        ]);
        DB::table('company_user')->insertOrIgnore([
            'company_id' => $companyId,
            'user_id' => $geoUser->id,
            'is_default' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $cfg = $geoService->getConfig($companyId, $branchId);
        $hbIn = $this->actingAs($geoUser, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/hrm/attendance/geofence-heartbeat', [
                'latitude' => $cfg['latitude'],
                'longitude' => $cfg['longitude'],
            ]);
        $hbIn->assertStatus(200)->assertJsonPath('data.action', 'auto_checked_in');

        // Outside geofence triggers dwell timer
        $hbOut = $this->actingAs($geoUser, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/hrm/attendance/geofence-heartbeat', [
                'latitude' => (float) $cfg['latitude'] + 0.5,
                'longitude' => (float) $cfg['longitude'] + 0.5,
            ]);
        $hbOut->assertStatus(200)->assertJsonPath('data.action', 'exit_dwell_started');
    }

    public function test_credit_sale_and_safe_unposted_sale_delete(): void
    {
        $admin = $this->adminUser();
        $companyId = $this->activeCompanyId();
        $branchId = (int) (DB::table('company_branches')->where('company_id', $companyId)->orderBy('id')->value('id') ?? 1);
        $whId = (int) (Warehouse::query()->accessibleInBranch($companyId, $branchId)->where('is_active', 1)->value('id')
            ?? Warehouse::createBranchDefault($companyId, $branchId)->id);
        $custId = (int) (DB::table('customers')->where('company_id', $companyId)->where('is_active', 1)->value('id') ?? 0);
        if ($custId === 0) {
            $groupId = (int) (DB::table('customer_groups')->orderBy('id')->value('id') ?? 1);
            $custId = (int) DB::table('customers')->insertGetId([
                'company_id' => $companyId,
                'customer_group_id' => $groupId,
                'name' => 'Test Credit Customer',
                'phone_number' => '9876543211',
                'is_active' => 1,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }
        $billerId = (int) (DB::table('billers')->where('company_id', $companyId)->where('is_active', 1)->value('id') ?? 0);
        if ($billerId === 0) {
            $billerId = (int) DB::table('billers')->insertGetId([
                'company_id' => $companyId,
                'name' => 'Test Biller',
                'company_name' => 'Test Co',
                'email' => 'biller_' . uniqid() . '@erp.local',
                'phone_number' => '9876543210',
                'address' => 'Test Street',
                'city' => 'Chennai',
                'is_active' => 1,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }

        $sale = new Sale();
        $sale->forceFill([
            'company_id' => $companyId,
            'branch_id' => $branchId,
            'reference_no' => 'POS-CREDIT-' . strtoupper(substr(uniqid(), -6)),
            'user_id' => $admin->id,
            'customer_id' => $custId,
            'warehouse_id' => $whId,
            'biller_id' => $billerId,
            'item' => 1,
            'total_qty' => 2,
            'total_discount' => 0,
            'total_tax' => 0,
            'total_price' => 200,
            'grand_total' => 200,
            'sale_status' => 1,
            'payment_status' => 2,
            'paid_amount' => 0,
        ]);
        $sale->save();

        $delRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId, 'X-Branch-ID' => (string) $branchId])
            ->deleteJson("/api/v1/sales/{$sale->id}");
        $delRes->assertStatus(200)->assertJsonPath('data.action', 'deleted');
        $this->assertSoftDeleted('sales', ['id' => $sale->id]);
    }
}
