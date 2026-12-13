<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasTable('user_permission_overrides')) {
            Schema::create('user_permission_overrides', function (Blueprint $table) {
                $table->id();
                $table->unsignedBigInteger('company_id')->nullable()->index();
                $table->unsignedBigInteger('user_id')->index();
                $table->unsignedBigInteger('permission_id')->index();
                $table->string('effect', 16)->default('allow');
                $table->unsignedBigInteger('granted_by')->nullable();
                $table->timestamps();

                $table->unique(['company_id', 'user_id', 'permission_id'], 'upo_company_user_perm_unique');
            });
        }

        if (Schema::hasTable('categories')) {
            Schema::table('categories', function (Blueprint $table) {
                if (! Schema::hasColumn('categories', 'color_hex')) {
                    $table->string('color_hex', 16)->nullable()->after('image');
                }
                if (! Schema::hasColumn('categories', 'text_color_hex')) {
                    $table->string('text_color_hex', 16)->nullable()->after('color_hex');
                }
            });
        }

        if (Schema::hasTable('products')) {
            Schema::table('products', function (Blueprint $table) {
                if (! Schema::hasColumn('products', 'pos_color_hex')) {
                    $table->string('pos_color_hex', 16)->nullable()->after('image');
                }
            });
        }

        if (Schema::hasTable('pos_setting')) {
            Schema::table('pos_setting', function (Blueprint $table) {
                if (! Schema::hasColumn('pos_setting', 'invoice_option')) {
                    $table->string('invoice_option', 32)->nullable()->default('thermal')->after('show_print_invoice');
                }
                if (! Schema::hasColumn('pos_setting', 'thermal_invoice_size')) {
                    $table->string('thermal_invoice_size', 16)->nullable()->default('80mm')->after('invoice_option');
                }
                if (! Schema::hasColumn('pos_setting', 'default_print_transport')) {
                    $table->string('default_print_transport', 24)->nullable()->default('auto')->after('thermal_invoice_size');
                }
            });
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('user_permission_overrides');

        if (Schema::hasTable('categories')) {
            Schema::table('categories', function (Blueprint $table) {
                $cols = ['color_hex', 'text_color_hex'];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('categories', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }

        if (Schema::hasTable('products')) {
            Schema::table('products', function (Blueprint $table) {
                if (Schema::hasColumn('products', 'pos_color_hex')) {
                    $table->dropColumn('pos_color_hex');
                }
            });
        }

        if (Schema::hasTable('pos_setting')) {
            Schema::table('pos_setting', function (Blueprint $table) {
                $cols = ['invoice_option', 'thermal_invoice_size', 'default_print_transport'];
                $toDrop = array_values(array_filter($cols, fn (string $c) => Schema::hasColumn('pos_setting', $c)));
                if ($toDrop !== []) {
                    $table->dropColumn($toDrop);
                }
            });
        }
    }
};
