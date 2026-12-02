<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (!Schema::hasTable('document_series') || !Schema::hasTable('companies')) {
            return;
        }

        $companyCodes = DB::table('companies')
            ->pluck('code', 'id')
            ->all();

        $legacyRows = DB::table('document_series')
            ->where(function ($q) {
                $q->where('prefix', 'like', 'MJ-%')
                    ->orWhere('prefix', 'like', 'MJC-%');
            })
            ->get();

        foreach ($legacyRows as $row) {
            $rawCode = (string) ($companyCodes[$row->company_id] ?? '');
            $cleanCode = substr(preg_replace('/[^A-Z0-9]/', '', strtoupper($rawCode)), 0, 4);
            $prefix = (string) ($row->prefix ?? '');

            if (str_starts_with($prefix, 'MJC-')) {
                $newBase = ($cleanCode !== '' ? substr($cleanCode, 0, 3) . 'S' : 'SRV') . '-';
                $newPrefix = $newBase . substr($prefix, 4);
            } elseif (str_starts_with($prefix, 'MJ-')) {
                $newBase = ($cleanCode !== '' ? $cleanCode : 'INV') . '-';
                $newPrefix = $newBase . substr($prefix, 3);
            } else {
                continue;
            }

            DB::table('document_series')
                ->where('id', $row->id)
                ->update([
                    'prefix' => $newPrefix,
                    'updated_at' => now(),
                ]);
        }
    }

    public function down(): void
    {
        // Non-destructive data cleanup migration; leave existing numbering intact.
    }
};
