<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('expenses')) {
            Schema::table('expenses', function (Blueprint $table) {
                if (! Schema::hasColumn('expenses', 'qty')) {
                    $table->decimal('qty', 12, 3)->nullable()->default(1)->after('amount');
                }
                if (! Schema::hasColumn('expenses', 'unit')) {
                    $table->string('unit', 40)->nullable()->after('qty');
                }
                if (! Schema::hasColumn('expenses', 'unit_id')) {
                    $table->unsignedBigInteger('unit_id')->nullable()->after('unit');
                }
                if (! Schema::hasColumn('expenses', 'unit_price')) {
                    $table->decimal('unit_price', 14, 2)->nullable()->after('unit_id');
                }
                if (! Schema::hasColumn('expenses', 'payment_mode')) {
                    $table->string('payment_mode', 40)->nullable()->after('payment_account');
                }
                if (! Schema::hasColumn('expenses', 'deleted_by')) {
                    $table->unsignedBigInteger('deleted_by')->nullable()->after('note');
                }
                if (! Schema::hasColumn('expenses', 'deleted_at')) {
                    $table->softDeletes();
                }
            });
        }

        if (Schema::hasTable('expense_categories')) {
            Schema::table('expense_categories', function (Blueprint $table) {
                if (! Schema::hasColumn('expense_categories', 'company_id')) {
                    $table->unsignedBigInteger('company_id')->nullable()->index()->after('id');
                }
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('expenses')) {
            Schema::table('expenses', function (Blueprint $table) {
                $cols = ['qty', 'unit', 'unit_id', 'unit_price', 'payment_mode', 'deleted_by', 'deleted_at'];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('expenses', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }

        if (Schema::hasTable('expense_categories')) {
            Schema::table('expense_categories', function (Blueprint $table) {
                if (Schema::hasColumn('expense_categories', 'company_id')) {
                    $table->dropColumn('company_id');
                }
            });
        }
    }
};
