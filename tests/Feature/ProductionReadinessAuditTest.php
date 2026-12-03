<?php

namespace Tests\Feature;

use App\Models\Company;
use App\Models\CompanyBranch;
use App\Models\User;
use Database\Seeders\OptechMasterSeeder;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class ProductionReadinessAuditTest extends TestCase
{
    use DatabaseTransactions;

    public function test_login_page_contains_no_demo_credentials_or_quick_fill_bar(): void
    {
        $res = $this->get('/login');
        $res->assertStatus(200);
        $res->assertDontSee('Quick Fill Credentials', false);
        $res->assertDontSee('demo-btn', false);
        $res->assertDontSee('driver123', false);
        $res->assertDontSee('cashier123', false);
        $res->assertDontSee('agent123', false);

        // Protected web routes redirect cleanly to /login instead of throwing install-step-1 500
        $guestWater = $this->get('/water-logistics');
        $guestWater->assertRedirect(route('login'));
    }

    public function test_optech_master_seeder_uses_dynamic_company_code_not_hardcoded_mj_prefix(): void
    {
        if (!Schema::hasTable('document_series')) {
            $this->markTestSkipped('document_series table absent');
        }

        $suffix = random_int(100, 999);
        $companyId = DB::table('companies')->insertGetId([
            'code' => "AC{$suffix}",
            'legal_name' => "Acme Foods {$suffix}",
            'trade_name' => "Acme {$suffix}",
            'status' => 'active',
            'base_currency_id' => 1,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $branch = CompanyBranch::create([
            'company_id' => $companyId,
            'name' => 'Main Office',
            'code' => 'MAIN',
            'branch_type' => 'main',
            'is_active' => true,
        ]);

        $fyId = DB::table('fiscal_years')->insertGetId([
            'company_id' => $companyId,
            'name' => "FY26-{$suffix}",
            'start_date' => '2026-04-01',
            'end_date' => '2027-03-31',
            'is_closed' => false,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        OptechMasterSeeder::seedSeries($companyId, $branch->id, $fyId);

        $salePrefix = DB::table('document_series')
            ->where('company_id', $companyId)
            ->where('code', 'SALES')
            ->value('prefix');
        $servicePrefix = DB::table('document_series')
            ->where('company_id', $companyId)
            ->where('code', 'Service')
            ->value('prefix');

        $this->assertSame('AC' . substr((string) $suffix, 0, 2) . '-', $salePrefix);
        $this->assertSame('AC' . substr((string) $suffix, 0, 1) . 'S-', $servicePrefix);
        $this->assertStringNotContainsString('MJ-', (string) $salePrefix);
        $this->assertStringNotContainsString('MJC-', (string) $servicePrefix);
    }

    public function test_replace_legacy_mj_document_series_migration_replaces_mj_and_mjc_with_company_code(): void
    {
        if (!Schema::hasTable('document_series')) {
            $this->markTestSkipped('document_series table absent');
        }

        $company = Company::where('status', 'active')->orderBy('id')->firstOrFail();
        $branch = CompanyBranch::where('company_id', $company->id)->orderBy('id')->firstOrFail();
        $fyId = (int) DB::table('fiscal_years')->where('company_id', $company->id)->value('id');
        if ($fyId <= 0) {
            $this->markTestSkipped('No fiscal year available');
        }

        $suffix = random_int(100, 999);
        $saleRowId = DB::table('document_series')->insertGetId([
            'company_id' => $company->id,
            'branch_id' => $branch->id,
            'financial_year_id' => $fyId,
            'document_type' => 'sale',
            'code' => "LEGACY_MJ_{$suffix}",
            'prefix' => 'MJ-BRAN-',
            'suffix' => '',
            'next_number' => 1,
            'padding' => 5,
            'reset_policy' => 'financial_year',
            'is_default' => false,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $migration = require database_path('migrations/2026_12_02_000002_replace_legacy_mj_document_series_prefixes.php');
        $migration->up();

        $updatedPrefix = DB::table('document_series')->where('id', $saleRowId)->value('prefix');
        $expectedCode = substr(preg_replace('/[^A-Z0-9]/', '', strtoupper((string) $company->code)), 0, 4) ?: 'INV';
        $this->assertSame($expectedCode . '-BRAN-', $updatedPrefix);
    }

    public function test_home_dashboard_layout_has_no_empty_database_delete_option(): void
    {
        $mainBlade = file_get_contents(resource_path('views/backend/layout/main.blade.php'));
        $this->assertNotFalse($mainBlade);
        $this->assertStringNotContainsString('empty-database-form', $mainBlade);
        $this->assertStringNotContainsString('DELETE ALL DATA', $mainBlade);
    }

    public function test_mobile_login_authenticates_hashed_password_and_guards_production_fallbacks(): void
    {
        $suffix = random_int(1000, 9999);
        $userId = DB::table('users')->insertGetId([
            'name' => "live_cashier_{$suffix}",
            'email' => "live_cashier_{$suffix}@example.com",
            'phone' => "96666{$suffix}",
            'password' => Hash::make('StrongPass#2026'),
            'role_id' => 1,
            'is_active' => 1,
            'is_deleted' => 0,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $user = User::findOrFail($userId);

        $bad = $this->postJson('/api/v1/mobile/login', [
            'username' => $user->name,
            'password' => 'wrong',
        ]);
        $bad->assertStatus(401);

        $ok = $this->postJson('/api/v1/mobile/login', [
            'username' => $user->name,
            'password' => 'StrongPass#2026',
        ]);
        $ok->assertStatus(200)->assertJsonPath('success', true);
    }

    public function test_web_pos_contains_all_ten_adaptive_layouts_onpage_switcher_and_instant_print(): void
    {
        $blade = file_get_contents(resource_path('views/backend/cafe/quick_pos.blade.php'));
        $this->assertNotFalse($blade);

        $expectedPresets = [
            'smart_auto',
            'left_ticket_right_menu',
            'right_ticket_left_menu',
            'widescreen_three_col',
            'top_tabs_spacious',
            'ultra_dense_keypad',
            'fast_list_rows',
            'bottom_dock_kiosk',
            'barcode_express',
            'large_touch_handheld',
        ];
        foreach ($expectedPresets as $preset) {
            $this->assertStringContainsString($preset, $blade, "Missing POS layout preset: {$preset}");
        }

        $this->assertStringContainsString('detectDisplayProfile', $blade);
        $this->assertStringContainsString('pos-onpage-layout-bar', $blade);
        $this->assertStringContainsString('posLayoutsModal', $blade);
        $this->assertStringContainsString('instantPrintPosReceipt', $blade);
        $this->assertStringContainsString('dk_pos_print_prefs_v1', $blade);
    }

    public function test_user_create_and_edit_reveal_generated_passwords_and_prevent_autofill(): void
    {
        foreach (['views/backend/user/edit.blade.php', 'views/backend/user/create.blade.php'] as $view) {
            $content = file_get_contents(resource_path($view));
            $this->assertNotFalse($content);
            $this->assertStringContainsString('autocomplete="new-password"', $content, "Missing new-password autocomplete in {$view}");
            $this->assertStringContainsString('toggle-password-btn', $content, "Missing show/hide toggle in {$view}");
            $this->assertStringContainsString("attr('type', show ? 'text' : 'password')", $content, "Generated password not revealed in {$view}");
        }
    }
}
