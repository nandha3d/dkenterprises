<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('water_can_plant_intakes')) {
            Schema::table('water_can_plant_intakes', function (Blueprint $table) {
                if (! Schema::hasColumn('water_can_plant_intakes', 'company_id')) {
                    $table->unsignedBigInteger('company_id')->nullable()->index()->after('id');
                }
                if (! Schema::hasColumn('water_can_plant_intakes', 'branch_id')) {
                    $table->unsignedBigInteger('branch_id')->nullable()->after('company_id');
                }
                if (! Schema::hasColumn('water_can_plant_intakes', 'vehicle_id')) {
                    $table->unsignedBigInteger('vehicle_id')->nullable()->index()->after('route_id');
                }
                if (! Schema::hasColumn('water_can_plant_intakes', 'vehicle_no')) {
                    $table->string('vehicle_no', 64)->nullable()->after('vehicle_id');
                }
                if (! Schema::hasColumn('water_can_plant_intakes', 'can_size')) {
                    $table->string('can_size', 40)->nullable()->default('20L Can')->after('cans_loaded');
                }
                if (! Schema::hasColumn('water_can_plant_intakes', 'empty_cans_handed_over')) {
                    $table->unsignedInteger('empty_cans_handed_over')->default(0)->after('can_size');
                }
                if (! Schema::hasColumn('water_can_plant_intakes', 'damaged_cans')) {
                    $table->unsignedInteger('damaged_cans')->default(0)->after('empty_cans_handed_over');
                }
                if (! Schema::hasColumn('water_can_plant_intakes', 'total_items_loaded')) {
                    $table->unsignedInteger('total_items_loaded')->default(0)->after('damaged_cans');
                }
                if (! Schema::hasColumn('water_can_plant_intakes', 'items_json')) {
                    $table->json('items_json')->nullable()->after('total_items_loaded');
                }
            });
        }

        if (Schema::hasTable('water_can_driver_surrenders')) {
            Schema::table('water_can_driver_surrenders', function (Blueprint $table) {
                if (! Schema::hasColumn('water_can_driver_surrenders', 'vehicle_id')) {
                    $table->unsignedBigInteger('vehicle_id')->nullable()->index()->after('route_id');
                }
                if (! Schema::hasColumn('water_can_driver_surrenders', 'surrender_mode')) {
                    $table->string('surrender_mode', 24)->default('manual')->after('status');
                }
                if (! Schema::hasColumn('water_can_driver_surrenders', 'expected_cash')) {
                    $table->decimal('expected_cash', 14, 2)->nullable()->after('cash_surrendered');
                }
                if (! Schema::hasColumn('water_can_driver_surrenders', 'variance_amount')) {
                    $table->decimal('variance_amount', 14, 2)->default(0)->after('expected_cash');
                }
                if (! Schema::hasColumn('water_can_driver_surrenders', 'settlement_type')) {
                    $table->string('settlement_type', 32)->default('can_route')->after('surrender_mode');
                }
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('water_can_plant_intakes')) {
            Schema::table('water_can_plant_intakes', function (Blueprint $table) {
                $cols = [
                    'company_id',
                    'branch_id',
                    'vehicle_id',
                    'vehicle_no',
                    'can_size',
                    'empty_cans_handed_over',
                    'damaged_cans',
                    'total_items_loaded',
                    'items_json',
                ];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('water_can_plant_intakes', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }

        if (Schema::hasTable('water_can_driver_surrenders')) {
            Schema::table('water_can_driver_surrenders', function (Blueprint $table) {
                $cols = [
                    'vehicle_id',
                    'surrender_mode',
                    'expected_cash',
                    'variance_amount',
                    'settlement_type',
                ];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('water_can_driver_surrenders', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }
    }
};
