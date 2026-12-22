<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Kode promo jadi bagian dari tabel promos. code NULL = diskon otomatis. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('promos', function (Blueprint $t) {
            $t->string('code', 30)->nullable()->unique();
        });
    }

    public function down(): void
    {
        Schema::table('promos', function (Blueprint $t) {
            $t->dropUnique(['code']);
            $t->dropColumn('code');
        });
    }
};
