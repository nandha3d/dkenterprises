<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('attendances')) {
            Schema::table('attendances', function (Blueprint $table) {
                if (! Schema::hasColumn('attendances', 'marked_by_user_id')) {
                    $table->unsignedBigInteger('marked_by_user_id')->nullable()->index()->after('user_id');
                }
                if (! Schema::hasColumn('attendances', 'auto_geofence_checkin')) {
                    $table->boolean('auto_geofence_checkin')->default(false)->after('within_geofence');
                }
                if (! Schema::hasColumn('attendances', 'auto_geofence_checkout')) {
                    $table->boolean('auto_geofence_checkout')->default(false)->after('checkout_within_geofence');
                }
                if (! Schema::hasColumn('attendances', 'geofence_exit_detected_at')) {
                    $table->timestamp('geofence_exit_detected_at')->nullable()->after('auto_geofence_checkout');
                }
            });
        }

        if (! Schema::hasTable('company_attendance_delegates')) {
            Schema::create('company_attendance_delegates', function (Blueprint $table) {
                $table->id();
                $table->unsignedBigInteger('company_id')->index();
                $table->unsignedBigInteger('branch_id')->nullable()->index();
                $table->unsignedBigInteger('user_id')->index();
                $table->boolean('can_mark_all')->default(true);
                $table->unsignedBigInteger('assigned_by')->nullable();
                $table->timestamps();

                $table->unique(['company_id', 'branch_id', 'user_id'], 'cad_company_branch_user_unique');
            });
        }

        if (Schema::hasTable('company_branches')) {
            Schema::table('company_branches', function (Blueprint $table) {
                if (! Schema::hasColumn('company_branches', 'auto_geofence_checkin')) {
                    $table->boolean('auto_geofence_checkin')->default(false)->after('geofence_strict_mode');
                }
                if (! Schema::hasColumn('company_branches', 'auto_geofence_checkout')) {
                    $table->boolean('auto_geofence_checkout')->default(false)->after('auto_geofence_checkin');
                }
                if (! Schema::hasColumn('company_branches', 'geofence_exit_dwell_minutes')) {
                    $table->unsignedSmallInteger('geofence_exit_dwell_minutes')->default(10)->after('auto_geofence_checkout');
                }
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('attendances')) {
            Schema::table('attendances', function (Blueprint $table) {
                $cols = [
                    'marked_by_user_id',
                    'auto_geofence_checkin',
                    'auto_geofence_checkout',
                    'geofence_exit_detected_at',
                ];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('attendances', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }

        Schema::dropIfExists('company_attendance_delegates');

        if (Schema::hasTable('company_branches')) {
            Schema::table('company_branches', function (Blueprint $table) {
                $cols = ['auto_geofence_checkin', 'auto_geofence_checkout', 'geofence_exit_dwell_minutes'];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('company_branches', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }
    }
};
