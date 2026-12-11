<?php

namespace Tests\Unit;

use Illuminate\Support\Facades\Blade;
use Tests\TestCase;

class PosCustomizationAndLocalCafeTest extends TestCase
{
    public function test_quick_pos_blade_compiles_and_exposes_custom_layout_dimensions_and_element_builder(): void
    {
        $content = file_get_contents(resource_path('views/backend/cafe/quick_pos.blade.php'));
        $this->assertNotFalse($content);

        // Compile Blade template without syntax errors
        $compiled = Blade::compileString($content);
        $this->assertNotEmpty($compiled);

        // Per-layout width / height CSS custom properties & drag resizer
        $this->assertStringContainsString('--pos-ticket-w', $content);
        $this->assertStringContainsString('--pos-dock-h', $content);
        $this->assertStringContainsString('--pos-cat-w', $content);
        $this->assertStringContainsString('--pos-card-w', $content);
        $this->assertStringContainsString('--pos-card-h', $content);
        $this->assertStringContainsString('pos-pane-resizer', $content);
        $this->assertStringContainsString('pos-height-auto', $content);

        // Collapsible charges drawer & individually arrangeable/toggleable cart & header elements
        $this->assertStringContainsString('pos-cart-charges-group', $content);
        $this->assertStringContainsString('toggleCartChargesCollapse()', $content);
        $this->assertStringContainsString('collapseCharges: true', $content);
        $this->assertStringContainsString('retractToolbarBar: true', $content);
        $this->assertStringContainsString('syncWorkspaceViewportHeight()', $content);
        $this->assertStringContainsString('updateCardScale(', $content);
        $this->assertStringContainsString('btn-tender-credit', $content);
        $this->assertStringContainsString('toggleToolbarRetract()', $content);
        $this->assertStringContainsString('pos-bill-tabs-bar', $content);
        $this->assertStringContainsString('createNewBillTab()', $content);
        $this->assertStringContainsString('stitch-rush-action-row', $content);
        $this->assertStringContainsString('DEFAULT_CART_ELEMENTS', $content);
        $this->assertStringContainsString('DEFAULT_HEADER_ELEMENTS', $content);
        $this->assertStringContainsString('movePosElement(', $content);
        $this->assertStringContainsString('togglePosElementVisibility(', $content);
        $this->assertStringContainsString('updateCurrentLayoutDim(', $content);
    }

    public function test_local_cafe_seeder_command_refuses_non_local_environment_and_defines_50_products(): void
    {
        $commandPath = app_path('Console/Commands/SeedLocalCafeCommand.php');
        $this->assertFileExists($commandPath);

        $source = file_get_contents($commandPath);
        $this->assertNotFalse($source);
        $this->assertStringContainsString("app()->environment('local')", $source);
        $this->assertStringContainsString('cafe_bakery', $source);
        $this->assertStringContainsString("'CAF-050'", $source);

        // Running the artisan command in non-local ('testing') environment must abort cleanly
        $this->artisan('dk:seed-local-cafe')->assertFailed();
    }
}
