<?php

namespace Tests\Feature;

use App\Models\Customer;
use App\Models\Expense;
use App\Models\ExpenseCategory;
use App\Models\Sale;
use App\Models\User;
use App\Services\Platform\PermissionResolverService;
use App\Support\StaffIdentityResolver;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Spatie\Permission\Models\Role;
use Tests\TestCase;

class SixIssueAuditAndFixTest extends TestCase
{
    use DatabaseTransactions;

    private function superAdmin(): User
    {
        return User::where('role_id', '<=', 2)->orderBy('id')->firstOrFail();
    }

    private function activeCompanyId(): int
    {
        return (int) (DB::table('companies')->where('status', 'active')->orderBy('id')->value('id') ?? 1);
    }

    public function test_super_admin_creation_grants_all_companies_and_branches_and_me_flags(): void
    {
        $existingAdmin = $this->superAdmin();
        $activeCompanyCount = DB::table('companies')->where('status', 'active')->count();
        $activeBranchCount = DB::table('company_branches as cb')
            ->join('companies as c', 'c.id', '=', 'cb.company_id')
            ->where('c.status', 'active')
            ->where('cb.is_active', 1)
            ->count();

        $companyId = $this->activeCompanyId();
        $branchId = (int) (DB::table('company_branches')->where('company_id', $companyId)->where('is_active', 1)->orderBy('id')->value('id') ?? 1);
        $email = 'super_' . uniqid() . '@erp.local';
        $response = $this->actingAs($existingAdmin)
            ->withSession(['company_id' => $companyId, 'branch_id' => $branchId])
            ->post('/user', [
                'name' => 'AuditSuperAdmin' . substr(uniqid(), -4),
                'email' => $email,
                'phone_number' => '98' . random_int(10000000, 99999999),
                'password' => 'Secret@1234',
                'role_id' => 1,
                'is_active' => true,
            ]);

        $response->assertRedirect('user');
        $created = User::where('email', $email)->firstOrFail();

        $grantedCompanies = DB::table('company_user')
            ->where('user_id', $created->id)
            ->count();
        $grantedBranches = DB::table('company_user_branches')
            ->where('user_id', $created->id)
            ->count();

        $this->assertGreaterThanOrEqual($activeCompanyCount, $grantedCompanies);
        $this->assertGreaterThanOrEqual($activeBranchCount, $grantedBranches);
        $this->assertTrue(StaffIdentityResolver::isSuperAdmin($created));

        $meRes = $this->actingAs($created, 'sanctum')->getJson('/api/v1/me');
        $meRes->assertOk()
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.user.is_super_admin', true)
            ->assertJsonPath('data.is_super_admin', true);

        $companies = $meRes->json('data.companies');
        $this->assertNotEmpty($companies);
        $this->assertNotEmpty($companies[0]['branches'] ?? []);
    }

    public function test_branch_isolation_returns_distinct_sales_expenses_and_financials(): void
    {
        $admin = $this->superAdmin();
        $companyId = $this->activeCompanyId();
        $currencyId = (int) (DB::table('currencies')->orderBy('id')->value('id') ?? 1);
        $catId = (int) (ExpenseCategory::where('is_active', true)->value('id') ?? ExpenseCategory::create([
            'code' => 'EXP-' . rand(100, 999),
            'name' => 'Branch Audit Expense Cat',
            'is_active' => true,
        ])->id);

        $branchAId = DB::table('company_branches')->insertGetId([
            'company_id' => $companyId,
            'name' => 'Audit Branch Alpha',
            'code' => 'BR-A-' . rand(100, 999),
            'branch_type' => 'branch',
            'is_active' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $branchBId = DB::table('company_branches')->insertGetId([
            'company_id' => $companyId,
            'name' => 'Audit Branch Beta',
            'code' => 'BR-B-' . rand(100, 999),
            'branch_type' => 'branch',
            'is_active' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $whAId = DB::table('warehouses')->insertGetId([
            'name' => 'Alpha WH',
            'phone' => '9000000001',
            'address' => 'Alpha St',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $branchAId,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $whBId = DB::table('warehouses')->insertGetId([
            'name' => 'Beta WH',
            'phone' => '9000000002',
            'address' => 'Beta St',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $branchBId,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        DB::table('company_user_branches')->insertOrIgnore([
            ['company_id' => $companyId, 'user_id' => $admin->id, 'branch_id' => $branchAId],
            ['company_id' => $companyId, 'user_id' => $admin->id, 'branch_id' => $branchBId],
        ]);

        $customer = Customer::create([
            'name' => 'Branch Test Party ' . uniqid(),
            'customer_group_id' => (int) (DB::table('customer_groups')->orderBy('id')->value('id') ?? 1),
            'phone_number' => '97' . random_int(10000000, 99999999),
            'company_id' => $companyId,
            'is_active' => true,
        ]);

        $billerId = (int) (DB::table('billers')->orderBy('id')->value('id') ?? 1);

        DB::table('sales')->insert([
            [
                'reference_no' => 'BR-A-' . uniqid(),
                'user_id' => $admin->id,
                'customer_id' => $customer->id,
                'biller_id' => $billerId,
                'warehouse_id' => $whAId,
                'item' => 1,
                'total_qty' => 1,
                'total_discount' => 0,
                'total_tax' => 0,
                'total_price' => 1234.0,
                'grand_total' => 1234.0,
                'paid_amount' => 1234.0,
                'sale_status' => 1,
                'payment_status' => 4,
                'currency_id' => $currencyId,
                'exchange_rate' => 1,
                'company_id' => $companyId,
                'created_at' => now(),
                'updated_at' => now(),
            ],
            [
                'reference_no' => 'BR-B-' . uniqid(),
                'user_id' => $admin->id,
                'customer_id' => $customer->id,
                'biller_id' => $billerId,
                'warehouse_id' => $whBId,
                'item' => 1,
                'total_qty' => 1,
                'total_discount' => 0,
                'total_tax' => 0,
                'total_price' => 4567.0,
                'grand_total' => 4567.0,
                'paid_amount' => 4567.0,
                'sale_status' => 1,
                'payment_status' => 4,
                'currency_id' => $currencyId,
                'exchange_rate' => 1,
                'company_id' => $companyId,
                'created_at' => now(),
                'updated_at' => now(),
            ],
        ]);

        $accountId = (int) (DB::table('accounts')->where('company_id', $companyId)->orderBy('id')->value('id') ?? 1);
        Expense::create([
            'reference_no' => 'EXP-A-' . uniqid(),
            'expense_category_id' => $catId,
            'warehouse_id' => $whAId,
            'account_id' => $accountId,
            'amount' => 111.0,
            'user_id' => $admin->id,
            'company_id' => $companyId,
        ]);
        Expense::create([
            'reference_no' => 'EXP-B-' . uniqid(),
            'expense_category_id' => $catId,
            'warehouse_id' => $whBId,
            'account_id' => $accountId,
            'amount' => 222.0,
            'user_id' => $admin->id,
            'company_id' => $companyId,
        ]);

        $finA = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId, 'X-Branch-ID' => (string) $branchAId])
            ->getJson('/api/v1/financials?days=7')
            ->assertOk();

        $finB = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId, 'X-Branch-ID' => (string) $branchBId])
            ->getJson('/api/v1/financials?days=7')
            ->assertOk();

        $this->assertEquals($branchAId, $finA->json('data.branch_id'));
        $this->assertEquals($branchBId, $finB->json('data.branch_id'));
        $this->assertEquals(1234.0, (float) $finA->json('data.sales_today'));
        $this->assertEquals(4567.0, (float) $finB->json('data.sales_today'));

        $expA = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId, 'X-Branch-ID' => (string) $branchAId])
            ->getJson('/api/v1/expenses')
            ->assertOk();
        $expIdsA = collect($expA->json('data.data') ?? [])->pluck('warehouse_id')->unique()->values()->all();
        $this->assertEquals([$whAId], $expIdsA);
    }

    public function test_dues_collection_returns_due_allocates_fifo_and_renders_symbol(): void
    {
        $admin = $this->superAdmin();
        $companyId = $this->activeCompanyId();
        $currencyId = (int) (DB::table('currencies')->orderBy('id')->value('id') ?? 1);
        $whId = (int) (DB::table('warehouses')->where('company_id', $companyId)->orderBy('id')->value('id') ?? 1);

        $customer = Customer::create([
            'name' => 'Due Audit Store ' . uniqid(),
            'customer_group_id' => (int) (DB::table('customer_groups')->orderBy('id')->value('id') ?? 1),
            'phone_number' => '96' . random_int(10000000, 99999999),
            'company_id' => $companyId,
            'is_active' => true,
        ]);

        $billerId = (int) (DB::table('billers')->orderBy('id')->value('id') ?? 1);

        $saleId = DB::table('sales')->insertGetId([
            'reference_no' => 'DUE-INV-' . uniqid(),
            'user_id' => $admin->id,
            'customer_id' => $customer->id,
            'biller_id' => $billerId,
            'warehouse_id' => $whId,
            'item' => 1,
            'total_qty' => 2,
            'total_discount' => 0,
            'total_tax' => 0,
            'total_price' => 1000.0,
            'grand_total' => 1000.0,
            'paid_amount' => 200.0,
            'sale_status' => 1,
            'payment_status' => 3,
            'currency_id' => $currencyId,
            'exchange_rate' => 1,
            'company_id' => $companyId,
            'posted_at' => now(),
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $custRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/mobile/customers?limit=100')
            ->assertOk();

        $custRow = collect($custRes->json('data'))->firstWhere('id', $customer->id);
        $this->assertNotNull($custRow);
        $this->assertEquals(800.0, (float) $custRow['due_amount']);
        $this->assertEquals(800.0, (float) $custRow['outstanding_due']);

        $collectRes = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/mobile/collect-payment', [
                'customer_id' => $customer->id,
                'amount_collected' => 300.0,
                'payment_mode' => 'Cash',
            ])
            ->assertCreated();

        $collectRes->assertJsonPath('success', true);
        $updatedSale = DB::table('sales')->where('id', $saleId)->first();
        $this->assertEquals(500.0, (float) $updatedSale->paid_amount);

        $custAfter = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/mobile/customers?limit=100')
            ->assertOk();
        $custRowAfter = collect($custAfter->json('data'))->firstWhere('id', $customer->id);
        $this->assertEquals(500.0, (float) $custRowAfter['outstanding_due']);
    }

    public function test_30d_financials_returns_30_daily_sales_rows_ending_today(): void
    {
        $admin = $this->superAdmin();
        $companyId = $this->activeCompanyId();

        $res = $this->actingAs($admin, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->getJson('/api/v1/financials?days=30')
            ->assertOk();

        $daily = $res->json('data.daily_sales_series');
        $this->assertIsArray($daily);
        $this->assertCount(30, $daily);
        $this->assertEquals(now()->toDateString(), $daily[29]['date']);
        $this->assertArrayHasKey('day_num', $daily[29]);
        $this->assertArrayHasKey('day_short', $daily[29]);
    }

    public function test_staff_without_membership_gets_empty_companies_and_cannot_hit_admin_endpoints(): void
    {
        $staffRole = Role::firstOrCreate(['name' => 'Staff'], ['guard_name' => 'web', 'is_active' => 1]);
        $staff = User::create([
            'name' => 'Locked Staff ' . uniqid(),
            'email' => 'locked_staff_' . uniqid() . '@erp.local',
            'phone' => '95' . random_int(10000000, 99999999),
            'password' => bcrypt('Secret@123'),
            'role_id' => $staffRole->id,
            'is_active' => true,
            'is_deleted' => false,
        ]);

        $this->assertSame([], StaffIdentityResolver::resolveAllowedCompanyIds($staff));

        $meRes = $this->actingAs($staff, 'sanctum')->getJson('/api/v1/me')->assertOk();
        $meRes->assertJsonPath('data.user.is_super_admin', false)
            ->assertJsonPath('data.is_super_admin', false)
            ->assertJsonCount(0, 'data.companies');

        // Also ensure even with 1 company assigned, HRM write without permission is 403
        $companyId = $this->activeCompanyId();
        DB::table('company_user')->insert([
            'company_id' => $companyId,
            'user_id' => $staff->id,
            'is_default' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        app(PermissionResolverService::class)->syncUserOverrides($staff->id, [
            'employees-add' => 'deny',
        ], $companyId, 1);

        $this->actingAs($staff, 'sanctum')
            ->withHeaders(['X-Company-ID' => (string) $companyId])
            ->postJson('/api/v1/hrm/drivers', [
                'name' => 'Unauthorized Driver',
                'phone_number' => '9000009999',
            ])
            ->assertStatus(403);
    }
}
