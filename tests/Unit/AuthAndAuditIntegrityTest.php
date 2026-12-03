<?php

namespace Tests\Unit;

use App\Http\Controllers\Api\V1\AuthController;
use App\Http\Controllers\Api\V1\HrmApiController;
use App\Http\Controllers\InstallmentPlanController;
use App\Traits\MailInfo;
use Illuminate\Support\Facades\Blade;
use Tests\TestCase;

class AuthAndAuditIntegrityTest extends TestCase
{
    public function test_mail_config_supports_laravel_10_mailers_and_mail_info_trait(): void
    {
        $mailConfig = require base_path('config/mail.php');
        $this->assertArrayHasKey('default', $mailConfig);
        $this->assertArrayHasKey('mailers', $mailConfig);
        $this->assertArrayHasKey('smtp', $mailConfig['mailers']);
        $this->assertSame('smtp', $mailConfig['mailers']['smtp']['transport']);

        $helper = new class {
            use MailInfo;
        };

        $helper->setMailInfo((object) [
            'driver' => 'smtp',
            'host' => 'smtp.example.com',
            'port' => '465',
            'from_address' => 'noreply@example.com',
            'from_name' => 'DK Test',
            'username' => 'user@example.com',
            'password' => 'secret',
            'encryption' => 'ssl',
        ]);

        $this->assertSame('smtp', config('mail.default'));
        $this->assertSame('smtp.example.com', config('mail.mailers.smtp.host'));
        $this->assertSame(465, config('mail.mailers.smtp.port'));
        $this->assertSame('ssl', config('mail.mailers.smtp.encryption'));
        $this->assertSame('noreply@example.com', config('mail.from.address'));
    }

    public function test_password_reset_and_forgot_password_views_are_clean_and_compile(): void
    {
        $emailView = file_get_contents(resource_path('views/backend/auth/passwords/email.blade.php'));
        $resetView = file_get_contents(resource_path('views/backend/auth/passwords/reset.blade.php'));
        $verifyView = file_get_contents(resource_path('views/backend/auth/verify.blade.php'));

        $this->assertNotFalse($emailView);
        $this->assertNotFalse($resetView);
        $this->assertNotFalse($verifyView);

        $this->assertStringContainsString("session('status')", $emailView);
        $this->assertStringNotContainsString('zolo_erp_logo_dark.png', $emailView);
        $this->assertStringContainsString("route('login')", $emailView);

        $this->assertStringContainsString("route('password.update')", $resetView);
        $this->assertStringNotContainsString("route('password.request')", $resetView);
        $this->assertStringNotContainsString("@extends('backend.layouts.app')", $resetView);
        $this->assertStringContainsString('toggle-reset-password', $resetView);

        $this->assertStringNotContainsString("@extends('layouts.app')", $verifyView);
        $this->assertStringContainsString("@extends('backend.layouts.app')", $verifyView);

        foreach ([$emailView, $resetView, $verifyView] as $blade) {
            $this->assertNotEmpty(Blade::compileString($blade));
        }
    }

    public function test_auth_controllers_enforce_signup_and_profile_mass_assignment_guards(): void
    {
        $registerCode = file_get_contents(app_path('Http/Controllers/Auth/RegisterController.php'));
        $userControllerCode = file_get_contents(app_path('Http/Controllers/UserController.php'));

        $this->assertStringContainsString("'role_id' => 'required|integer|gt:2'", $registerCode);
        $this->assertStringContainsString('isSignupDisabled', $registerCode);
        $this->assertStringNotContainsString('$this->guard()->login($user)', $registerCode);

        $this->assertStringNotContainsString('$input = $request->all();' . "\n        " . '$lims_user_data = User::findOrFail($id);', $userControllerCode);
        $this->assertStringContainsString('Auth::id() !== (int) $id', $userControllerCode);
    }

    public function test_prelaunch_audit_fixes_are_present(): void
    {
        $this->assertTrue(method_exists(AuthController::class, 'forgotPassword'));
        $this->assertTrue(method_exists(AuthController::class, 'changePassword'));
        $this->assertTrue(method_exists(HrmApiController::class, 'updateEmployee'));
        $this->assertTrue(method_exists(InstallmentPlanController::class, 'store'));

        $this->assertFileDoesNotExist(app_path('StockCount/.php'));

        $dashboardView = file_get_contents(resource_path('views/backend/index.blade.php'));
        $this->assertNotFalse($dashboardView);
        $this->assertStringContainsString("Route::has('kitchen.dashboard')", $dashboardView);
        $this->assertStringNotContainsString("cache()->get('general_setting')->modules", $dashboardView);
        $this->assertNotEmpty(Blade::compileString($dashboardView));
    }

    public function test_repo_map_rule_and_lightweight_skills_exist(): void
    {
        $this->assertFileExists(base_path('REPO_MAP.md'));
        $this->assertLessThanOrEqual(150, count(file(base_path('REPO_MAP.md'))));
        $this->assertFileExists(base_path('.agents/rules/repo-map.md'));

        foreach (['dk-erp-deploy', 'dk-erp-prelaunch-audit', 'dk-erp-multitenant-auth'] as $skill) {
            $path = base_path(".agents/skills/{$skill}/SKILL.md");
            $this->assertFileExists($path);
            $content = file_get_contents($path);
            $this->assertStringContainsString("name: {$skill}", $content);
            $this->assertStringContainsString('description:', $content);
        }
    }
}
