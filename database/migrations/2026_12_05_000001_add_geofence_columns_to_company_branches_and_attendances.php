<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('company_branches')) {
            Schema::table('company_branches', function (Blueprint $table) {
                if (! Schema::hasColumn('company_branches', 'latitude')) {
                    $table->decimal('latitude', 10, 7)->nullable()->after('email');
                }
                if (! Schema::hasColumn('company_branches', 'longitude')) {
                    $table->decimal('longitude', 10, 7)->nullable()->after('latitude');
                }
                if (! Schema::hasColumn('company_branches', 'radius_meters')) {
                    $table->unsignedInteger('radius_meters')->default(150)->after('longitude');
                }
                if (! Schema::hasColumn('company_branches', 'geofence_enabled')) {
                    $table->boolean('geofence_enabled')->default(true)->after('radius_meters');
                }
                if (! Schema::hasColumn('company_branches', 'geofence_strict_mode')) {
                    $table->boolean('geofence_strict_mode')->default(false)->after('geofence_enabled');
                }
            });
        }

        if (Schema::hasTable('attendances')) {
            Schema::table('attendances', function (Blueprint $table) {
                if (! Schema::hasColumn('attendances', 'branch_id')) {
                    $table->unsignedBigInteger('branch_id')->nullable()->after('company_id');
                }
                if (! Schema::hasColumn('attendances', 'distance_meters')) {
                    $table->decimal('distance_meters', 10, 2)->nullable()->after('within_geofence');
                }
                if (! Schema::hasColumn('attendances', 'geofence_zone_name')) {
                    $table->string('geofence_zone_name', 120)->nullable()->after('distance_meters');
                }
                if (! Schema::hasColumn('attendances', 'checkout_latitude')) {
                    $table->decimal('checkout_latitude', 10, 7)->nullable()->after('geofence_zone_name');
                }
                if (! Schema::hasColumn('attendances', 'checkout_longitude')) {
                    $table->decimal('checkout_longitude', 10, 7)->nullable()->after('checkout_latitude');
                }
                if (! Schema::hasColumn('attendances', 'checkout_distance_meters')) {
                    $table->decimal('checkout_distance_meters', 10, 2)->nullable()->after('checkout_longitude');
                }
                if (! Schema::hasColumn('attendances', 'checkout_within_geofence')) {
                    $table->boolean('checkout_within_geofence')->nullable()->after('checkout_distance_meters');
                }
                if (! Schema::hasColumn('attendances', 'is_mock_gps')) {
                    $table->boolean('is_mock_gps')->default(false)->after('checkout_within_geofence');
                }
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('company_branches')) {
            Schema::table('company_branches', function (Blueprint $table) {
                $cols = ['latitude', 'longitude', 'radius_meters', 'geofence_enabled', 'geofence_strict_mode'];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('company_branches', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }

        if (Schema::hasTable('attendances')) {
            Schema::table('attendances', function (Blueprint $table) {
                $cols = [
                    'branch_id',
                    'distance_meters',
                    'geofence_zone_name',
                    'checkout_latitude',
                    'checkout_longitude',
                    'checkout_distance_meters',
                    'checkout_within_geofence',
                    'is_mock_gps',
                ];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('attendances', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }
    }
};
