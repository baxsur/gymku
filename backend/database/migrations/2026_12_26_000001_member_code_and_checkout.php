<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('checkins', function (Blueprint $t) {
            $t->timestampTz('checked_out_at')->nullable();
        });

        // ID gym = id user, termasuk akun lama.
        DB::table('users')->update(['member_code' => DB::raw('CAST(id AS TEXT)')]);

        // Login pakai email: email huruf kecil, nama boleh kembar.
        DB::table('users')->update(['email' => DB::raw('LOWER(email)')]);
        DB::statement('DROP INDEX IF EXISTS users_name_lower_unique');
    }

    public function down(): void
    {
        Schema::table('checkins', function (Blueprint $t) {
            $t->dropColumn('checked_out_at');
        });
    }
};