<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (!Schema::hasTable('areas')) {
            return;
        }
        Schema::table('areas', function (Blueprint $table) {
            if (!Schema::hasColumn('areas', 'assigned_for')) {
                $table->string('assigned_for', 120)->nullable()->after('pincode');
            }
            if (!Schema::hasColumn('areas', 'assigned_employee_id')) {
                $table->unsignedBigInteger('assigned_employee_id')->nullable()->after('assigned_for');
            }
            if (!Schema::hasColumn('areas', 'description')) {
                $table->text('description')->nullable()->after('assigned_employee_id');
            }
        });
    }

    public function down(): void
    {
        if (!Schema::hasTable('areas')) {
            return;
        }
        Schema::table('areas', function (Blueprint $table) {
            foreach (['assigned_for', 'assigned_employee_id', 'description'] as $col) {
                if (Schema::hasColumn('areas', $col)) {
                    $table->dropColumn($col);
                }
            }
        });
    }
};
