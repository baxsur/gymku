<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration
{
    public function up(): void
    {
        DB::transaction(function () {
            // Kosongkan dulu agar tidak bentrok dengan kode lama (kolomnya unik).
            DB::table('users')->update(['member_code' => null]);

            foreach (DB::table('users')->pluck('id') as $id) {
                DB::table('users')->where('id', $id)
                    ->update(['member_code' => sprintf('GYM-%06d', $id)]);
            }
        });
    }

    public function down(): void
    {
        // Kode lama tidak disimpan, jadi tidak bisa dikembalikan.
    }
};