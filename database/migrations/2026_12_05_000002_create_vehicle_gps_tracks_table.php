<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasTable('vehicle_gps_tracks')) {
            Schema::create('vehicle_gps_tracks', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->unsignedBigInteger('company_id')->index();
                $table->string('vehicle_type', 20);
                $table->unsignedBigInteger('vehicle_id');
                $table->string('vehicle_number', 64)->nullable();
                $table->string('route_name', 120)->nullable();
                $table->unsignedBigInteger('driver_user_id')->nullable();
                $table->string('driver_name', 120)->nullable();
                $table->unsignedBigInteger('trip_id')->nullable();
                $table->timestamp('recorded_at')->index();
                $table->date('track_date')->index();
                $table->decimal('latitude', 10, 7)->nullable();
                $table->decimal('longitude', 10, 7)->nullable();
                $table->decimal('speed_kmh', 7, 2)->default(0);
                $table->decimal('heading_deg', 6, 2)->nullable();
                $table->decimal('accuracy_meters', 8, 2)->nullable();
                $table->decimal('odometer_km', 12, 2)->nullable();
                $table->decimal('distance_from_prev_meters', 10, 2)->default(0);
                $table->string('movement_state', 24)->default('moving');
                $table->boolean('gps_enabled')->default(true);
                $table->boolean('background_gps_enabled')->default(true);
                $table->boolean('is_mocked')->default(false);
                $table->unsignedSmallInteger('battery_level')->nullable();
                $table->unsignedBigInteger('customer_id')->nullable();
                $table->string('customer_name', 150)->nullable();
                $table->string('source', 24)->default('mobile');
                $table->timestamps();

                $table->index(
                    ['company_id', 'vehicle_type', 'vehicle_id', 'track_date', 'recorded_at'],
                    'idx_vgt_vehicle_day'
                );
                $table->index(
                    ['company_id', 'track_date', 'driver_user_id'],
                    'idx_vgt_company_day_driver'
                );
            });
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('vehicle_gps_tracks');
    }
};
