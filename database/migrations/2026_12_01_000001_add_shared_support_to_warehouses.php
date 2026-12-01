<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('warehouses') && !Schema::hasColumn('warehouses', 'is_shared')) {
            Schema::table('warehouses', function (Blueprint $table) {
                $after = Schema::hasColumn('warehouses', 'branch_id') ? 'branch_id' : 'id';
                $table->boolean('is_shared')->default(false)->after($after);
            });
        }

        if (!Schema::hasTable('branch_warehouse')) {
            Schema::create('branch_warehouse', function (Blueprint $table) {
                $table->id();
                $table->unsignedBigInteger('company_id')->nullable()->index();
                $table->unsignedBigInteger('branch_id')->index();
                $table->unsignedInteger('warehouse_id')->index();
                $table->timestamps();
                $table->unique(['warehouse_id', 'branch_id'], 'branch_warehouse_unique');
            });
        }

        // Backfill a default warehouse for every active branch that lacks one.
        if (Schema::hasTable('company_branches') && Schema::hasTable('warehouses')
            && Schema::hasColumn('warehouses', 'branch_id') && Schema::hasColumn('warehouses', 'company_id')) {
            $branches = DB::table('company_branches')
                ->where('is_active', true)
                ->orderBy('id')
                ->get(['id', 'company_id', 'name', 'address', 'phone', 'email']);

            foreach ($branches as $branch) {
                $exists = DB::table('warehouses')
                    ->where('company_id', $branch->company_id)
                    ->where('branch_id', $branch->id)
                    ->exists();
                if ($exists) {
                    continue;
                }
                $company = DB::table('companies')->where('id', $branch->company_id)->first(['address', 'phone', 'email']);
                DB::table('warehouses')->insert([
                    'company_id' => $branch->company_id,
                    'branch_id' => $branch->id,
                    'name' => trim((string) $branch->name) !== '' ? ($branch->name . ' Warehouse') : ("Branch {$branch->id} Warehouse"),
                    'phone' => $branch->phone ?: ($company->phone ?? '0000000000'),
                    'email' => $branch->email ?: ($company->email ?? null),
                    'address' => $branch->address ?: ($company->address ?? $branch->name ?? 'Branch Location'),
                    'is_active' => true,
                    'is_shared' => false,
                    'created_at' => now(),
                    'updated_at' => now(),
                ]);
            }
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('branch_warehouse')) {
            Schema::dropIfExists('branch_warehouse');
        }
        if (Schema::hasTable('warehouses') && Schema::hasColumn('warehouses', 'is_shared')) {
            Schema::table('warehouses', function (Blueprint $table) {
                $table->dropColumn('is_shared');
            });
        }
    }
};
