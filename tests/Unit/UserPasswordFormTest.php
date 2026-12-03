<?php

namespace Tests\Unit;

use Illuminate\Support\Facades\Blade;
use Tests\TestCase;

class UserPasswordFormTest extends TestCase
{
    public function test_user_create_and_edit_reveal_generated_passwords_and_prevent_autofill(): void
    {
        foreach (['views/backend/user/edit.blade.php', 'views/backend/user/create.blade.php'] as $view) {
            $content = file_get_contents(resource_path($view));
            $this->assertNotFalse($content);
            $this->assertStringContainsString('autocomplete="new-password"', $content, "Missing new-password autocomplete in {$view}");
            $this->assertStringContainsString('toggle-password-btn', $content, "Missing show/hide toggle in {$view}");
            $this->assertStringContainsString('toggleUserPasswordVisibility(true)', $content, "Generated password not revealed in {$view}");

            $compiled = Blade::compileString($content);
            $this->assertNotEmpty($compiled);
        }
    }
}
