<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('water_tankers')) {
            Schema::table('water_tankers', function (Blueprint $table) {
                if (!Schema::hasColumn('water_tankers', 'default_product_id')) {
                    $table->unsignedBigInteger('default_product_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_tankers', 'unload_mode')) {
                    $table->string('unload_mode', 32)->default('full_load_only')->index();
                }
                if (!Schema::hasColumn('water_tankers', 'compartment_count')) {
                    $table->unsignedSmallInteger('compartment_count')->default(1);
                }
                if (!Schema::hasColumn('water_tankers', 'compartments_json')) {
                    $table->json('compartments_json')->nullable();
                }
                if (!Schema::hasColumn('water_tankers', 'rate_per_kl')) {
                    $table->decimal('rate_per_kl', 12, 2)->nullable();
                }
                if (!Schema::hasColumn('water_tankers', 'full_load_rate')) {
                    $table->decimal('full_load_rate', 12, 2)->nullable();
                }
                if (!Schema::hasColumn('water_tankers', 'allow_custom_qty_override')) {
                    $table->boolean('allow_custom_qty_override')->default(true);
                }
            });
        }

        if (Schema::hasTable('water_tanker_trips')) {
            Schema::table('water_tanker_trips', function (Blueprint $table) {
                if (!Schema::hasColumn('water_tanker_trips', 'product_id')) {
                    $table->unsignedBigInteger('product_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_tanker_trips', 'unload_type')) {
                    $table->string('unload_type', 32)->nullable();
                }
                if (!Schema::hasColumn('water_tanker_trips', 'unloaded_compartments_json')) {
                    $table->json('unloaded_compartments_json')->nullable();
                }
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('water_tanker_trips')) {
            Schema::table('water_tanker_trips', function (Blueprint $table) {
                foreach (['unloaded_compartments_json', 'unload_type', 'product_id'] as $col) {
                    if (Schema::hasColumn('water_tanker_trips', $col)) {
                        $table->dropColumn($col);
                    }
                }
            });
        }

        if (Schema::hasTable('water_tankers')) {
            Schema::table('water_tankers', function (Blueprint $table) {
                foreach ([
                    'allow_custom_qty_override',
                    'full_load_rate',
                    'rate_per_kl',
                    'compartments_json',
                    'compartment_count',
                    'unload_mode',
                    'default_product_id',
                ] as $col) {
                    if (Schema::hasColumn('water_tankers', $col)) {
                        $table->dropColumn($col);
                    }
                }
            });
        }
    }
};
