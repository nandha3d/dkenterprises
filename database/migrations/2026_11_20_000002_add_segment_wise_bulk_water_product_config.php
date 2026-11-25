<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('products')) {
            Schema::table('products', function (Blueprint $table) {
                if (!Schema::hasColumn('products', 'billing_mode')) {
                    $after = Schema::hasColumn('products', 'water_compartment_config') ? 'water_compartment_config' : 'hsn_code';
                    $table->string('billing_mode', 24)->nullable()->default('volume_kl')->after($after);
                }
                if (!Schema::hasColumn('products', 'unload_mode')) {
                    $table->string('unload_mode', 32)->nullable()->after('billing_mode');
                }
                if (!Schema::hasColumn('products', 'total_volume_kl')) {
                    $table->decimal('total_volume_kl', 10, 2)->nullable()->after('unload_mode');
                }
                if (!Schema::hasColumn('products', 'segments_json')) {
                    $table->json('segments_json')->nullable()->after('total_volume_kl');
                }
                if (!Schema::hasColumn('products', 'full_load_price')) {
                    $table->decimal('full_load_price', 12, 2)->nullable()->after('segments_json');
                }
                if (!Schema::hasColumn('products', 'rate_per_kl')) {
                    $table->decimal('rate_per_kl', 12, 2)->nullable()->after('full_load_price');
                }
            });
        }

        if (Schema::hasTable('water_tankers')) {
            Schema::table('water_tankers', function (Blueprint $table) {
                if (!Schema::hasColumn('water_tankers', 'billing_mode')) {
                    $after = Schema::hasColumn('water_tankers', 'unload_mode') ? 'unload_mode' : 'has_compartments';
                    $table->string('billing_mode', 24)->default('volume_kl')->after($after);
                }
            });
        }

        if (Schema::hasTable('water_tanker_trips')) {
            Schema::table('water_tanker_trips', function (Blueprint $table) {
                if (!Schema::hasColumn('water_tanker_trips', 'billing_mode')) {
                    $after = Schema::hasColumn('water_tanker_trips', 'unload_type') ? 'unload_type' : 'water_quantity_kl';
                    $table->string('billing_mode', 24)->default('volume_kl')->after($after);
                }
                if (!Schema::hasColumn('water_tanker_trips', 'segments_count')) {
                    $table->unsignedTinyInteger('segments_count')->nullable()->after('billing_mode');
                }
                if (!Schema::hasColumn('water_tanker_trips', 'billing_summary')) {
                    $table->string('billing_summary', 255)->nullable()->after('segments_count');
                }
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('water_tanker_trips')) {
            Schema::table('water_tanker_trips', function (Blueprint $table) {
                foreach (['billing_summary', 'segments_count', 'billing_mode'] as $col) {
                    if (Schema::hasColumn('water_tanker_trips', $col)) {
                        $table->dropColumn($col);
                    }
                }
            });
        }

        if (Schema::hasTable('water_tankers')) {
            Schema::table('water_tankers', function (Blueprint $table) {
                if (Schema::hasColumn('water_tankers', 'billing_mode')) {
                    $table->dropColumn('billing_mode');
                }
            });
        }

        if (Schema::hasTable('products')) {
            Schema::table('products', function (Blueprint $table) {
                foreach (['rate_per_kl', 'full_load_price', 'segments_json', 'total_volume_kl', 'unload_mode', 'billing_mode'] as $col) {
                    if (Schema::hasColumn('products', $col)) {
                        $table->dropColumn($col);
                    }
                }
            });
        }
    }
};
