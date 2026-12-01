<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('water_can_deliveries') && !Schema::hasColumn('water_can_deliveries', 'items_json')) {
            Schema::table('water_can_deliveries', function (Blueprint $table) {
                $after = Schema::hasColumn('water_can_deliveries', 'item_category') ? 'item_category' : 'can_rate';
                $table->json('items_json')->nullable()->after($after);
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('water_can_deliveries') && Schema::hasColumn('water_can_deliveries', 'items_json')) {
            Schema::table('water_can_deliveries', function (Blueprint $table) {
                $table->dropColumn('items_json');
            });
        }
    }
};
