<?php

namespace Database\Seeders;

use App\Models\Announcement;
use App\Models\BlockRecord;
use App\Models\Booking;
use App\Models\CheckIn;
use App\Models\Freeze;
use App\Models\FreezeRequest;
use App\Models\GymClass;
use App\Models\Membership;
use App\Models\Plan;
use App\Models\Promo;
use App\Models\Target;
use App\Models\Transaction;
use App\Models\User;
use Illuminate\Database\Seeder;
use Illuminate\Support\Carbon;

/**
 * SATU-SATUNYA seeder GYMKU: semua data dummy ada di file ini.
 *
 *   php artisan db:seed                 (lewat DatabaseSeeder)
 *   php artisan db:seed --class=Seed    (langsung)
 *
 * Aman dijalankan berulang: data diperbarui, bukan digandakan. Jadwal kelas dibuat
 * untuk 7 hari ke depan dari hari ini, jadi jalankan ulang bila jadwalnya sudah lewat.
 *
 * Akun (password): admin / admin123 · semua member / Gymku123
 *   Naufal Badu   naufal@gmail.com   member aktif, ada riwayat check-in, target, booking
 *   Tamu Baru     baru@gymku.id      member TANPA paket (untuk uji beli paket)
 */
class Seed extends Seeder
{
    public function run(): void
    {
        $this->plans();
        $this->promos();
        $u = $this->users();
        $this->classes();
        $this->bookings($u);
        $this->checkIns($u);
        $this->transactions($u);
        $this->announcements();
        $this->adminTestData();
    }

    // ------------------------------------------------------------- paket & promo
    private function plans(): void
    {
        foreach ([
            ['1m', '1 Bulan', 30, 350000, null, false],
            ['3m', '3 Bulan', 90, 900000, null, true],
            ['6m', '6 Bulan', 180, 1700000, null, false],
            ['12m', '1 Tahun', 360, 2999000, 3299000, false],
        ] as [$code, $name, $days, $price, $orig, $pop]) {
            Plan::updateOrCreate(['code' => $code], [
                'name' => $name, 'days' => $days, 'price' => $price,
                'original_price' => $orig, 'is_popular' => $pop, 'is_enabled' => true,
            ]);
        }
    }

    private function promos(): void
    {
        foreach (['GYMKU20' => 20, 'PROMO10' => 10] as $code => $percent) {
            $p = Promo::updateOrCreate(['code' => $code], [
                'name' => "Kode {$code}, diskon {$percent}%", 'type' => 'percent', 'value' => $percent,
                'quota' => 1000, 'renewal_only' => false,
                'starts_on' => today()->subDay(), 'ends_on' => today()->addYear(),
            ]);
            $p->plans()->sync(Plan::pluck('id'));
        }

        $p1 = Promo::updateOrCreate(['name' => 'Perpanjang member, diskon 20%'], [
            'type' => 'percent', 'value' => 20, 'quota' => 100, 'used' => 38,
            'renewal_only' => true, 'starts_on' => today()->subDays(5), 'ends_on' => today()->addDays(25),
        ]);
        $p1->plans()->sync(Plan::whereIn('code', ['3m', '6m', '12m'])->pluck('id'));

        $p2 = Promo::updateOrCreate(['name' => 'Promo Tahun Baru, potongan Rp 100.000'], [
            'type' => 'nominal', 'value' => 100000, 'quota' => 50, 'used' => 0,
            'renewal_only' => false, 'starts_on' => today()->addDays(60), 'ends_on' => today()->addDays(67),
        ]);
        $p2->plans()->sync(Plan::pluck('id'));
    }

    // ------------------------------------------------------------------- akun
    private function users(): array
    {
        $this->user('admin', 'admin@gymku.id', 'admin123', 'ADMIN-001', 'admin');

        // Akun demo utama: member aktif 6 bulan
        $naufal = $this->user('Naufal Badu', 'naufal@gmail.com', 'Gymku123', 'GYM-002145', 'member', [
            'phone' => '+62 831-7079-6020', 'gender' => 'Laki-laki', 'birth_date' => '2001-05-14', 'best_streak' => 8,
        ]);
        Membership::updateOrCreate(['user_id' => $naufal->id], [
            'plan_name' => 'Premium', 'starts_on' => today()->subDays(38), 'ends_on' => today()->addDays(142),
            'total_days' => 180, 'freeze_days_used' => 0,
        ]);
        Target::updateOrCreate(['user_id' => $naufal->id, 'name' => 'Latihan rutin pagi'],
            ['period' => 'weekly', 'count' => 4, 'days' => [1, 3, 5, 6], 'reminder' => false]);
        Target::updateOrCreate(['user_id' => $naufal->id, 'name' => 'Target bulanan'],
            ['period' => 'monthly', 'count' => 16, 'days' => [], 'reminder' => false]);

        // Pengguna baru tanpa paket
        $baru = $this->user('Tamu Baru', 'baru@gymku.id', 'Gymku123', 'GYM-002200', 'member');

        // Member aktif lainnya (untuk daftar admin, kelas, dan check-in)
        $members = [];
        foreach ([
            ['Naufal Hakim', 'GYM-000359', 'Laki-laki', '2004-03-02'],
            ['Naufalia Putri', 'GYM-000211', 'Perempuan', '1999-11-21'],
            ['Andi Rahman', 'GYM-000511', 'Laki-laki', '1995-07-09'],
            ['Naufal Yaw', 'GYM-111111', 'Laki-laki', '2000-01-15'],
        ] as [$n, $code, $gender, $born]) {
            $m = $this->user($n, $this->slug($n) . '@gymku.id', 'Gymku123', $code, 'member',
                ['gender' => $gender, 'birth_date' => $born]);
            $this->membership($m, 30 + crc32($code) % 60);
            $members[] = $m;
        }

        // Member diblokir
        foreach ([
            ['Agus Setiawan', 'GYM-001204', 'Meminjamkan akun ke orang lain', 'Laki-laki', '1992-02-11'],
            ['Lukman Maulana', 'GYM-000932', 'Pelanggaran aturan gym', 'Laki-laki', '1988-09-30'],
        ] as [$n, $code, $why, $gender, $born]) {
            $b = $this->user($n, $this->slug($n) . '@gymku.id', 'Gymku123', $code, 'member',
                ['is_blocked' => true, 'gender' => $gender, 'birth_date' => $born]);
            $this->membership($b, 60);
            BlockRecord::firstOrCreate(['user_id' => $b->id], ['reason' => $why, 'active' => true]);
        }

        // Member yang sedang dibekukan
        foreach ([
            ['Dewi Sartika', 'GYM-000774', 'Perempuan', '1997-06-18'],
            ['Fajar Hidayat', 'GYM-001102', 'Laki-laki', '1993-12-05'],
        ] as [$n, $code, $gender, $born]) {
            $f = $this->user($n, $this->slug($n) . '@gymku.id', 'Gymku123', $code, 'member',
                ['gender' => $gender, 'birth_date' => $born]);
            $m = $this->membership($f, 90);
            Freeze::firstOrCreate(['membership_id' => $m->id], [
                'starts_on' => today()->subDays(3), 'ends_on' => today()->addDays(11),
                'reason' => 'Sakit', 'remaining_at_start' => 87,
            ]);
            $m->update(['freeze_days_used' => 15]);
        }

        return ['naufal' => $naufal, 'baru' => $baru, 'members' => $members];
    }

    // ------------------------------------------------------------------ kelas
    private function classes(): void
    {
        $rows = [
            ['Morning Yoga', 'Studio A', 'Coach Rina', 'Yoga', 7],
            ['Core & Abs', 'Studio B', 'Coach Dimas', 'Core', 12],
            ['Yoga Flow', 'Studio A', 'Coach Rina', 'Yoga', 17],
            ['HIIT Burn', 'Studio B', 'Coach Dimas', 'HIIT', 19],
            ['Zumba Night', 'Studio A', 'Coach Sari', 'Zumba', 20],
        ];
        for ($d = 0; $d < 7; $d++) {
            foreach ($rows as [$title, $studio, $coach, $cat, $hour]) {
                GymClass::updateOrCreate(
                    ['title' => $title, 'starts_at' => today()->addDays($d)->setHour($hour)],
                    [
                        'studio' => $studio, 'coach' => $coach, 'category' => $cat,
                        // HIIT Burn hari ini sengaja penuh (kapasitas 4, diisi 4 member di bawah)
                        'capacity' => ($title === 'HIIT Burn' && $d === 0) ? 4 : 10,
                    ],
                );
            }
        }
    }

    private function bookings(array $u): void
    {
        $find = fn (string $title, int $offset) => GymClass::where('title', $title)
            ->where('starts_at', '>=', today()->addDays($offset))
            ->where('starts_at', '<', today()->addDays($offset + 1))
            ->first();
        $book = function (?GymClass $c, User $user): void {
            if ($c) {
                Booking::firstOrCreate(['user_id' => $user->id, 'gym_class_id' => $c->id]);
            }
        };

        $book($find('Yoga Flow', 0), $u['naufal']);
        $book($find('Core & Abs', 1), $u['naufal']);

        foreach ($u['members'] as $m) {
            $book($find('HIIT Burn', 0), $m); // memenuhi kapasitas 4
        }
        $book($find('Zumba Night', 0), $u['members'][0]);
        $book($find('Zumba Night', 0), $u['members'][1]);
        $book($find('Morning Yoga', 1), $u['members'][2]);
    }

    // --------------------------------------------------------------- check-in
    private function checkIns(array $u): void
    {
        $ws = today()->startOfWeek(); // Senin

        // Naufal: 5 minggu lalu masing-masing 4x, minggu ini hanya yang sudah lewat
        $times = [];
        for ($w = 1; $w <= 5; $w++) {
            foreach ([1, 3, 5, 6] as $wd) {
                $times[] = $ws->copy()->subWeeks($w)->addDays($wd - 1)
                    ->setTime(7 + ($w + $wd) % 10, ($w * 13 + $wd * 7) % 60);
            }
        }
        foreach ([1, 4, 6] as $wd) {
            $d = $ws->copy()->addDays($wd - 1)->setTime(8, 15);
            if ($d->lte(now())) {
                $times[] = $d;
            }
        }
        $this->replaceCheckIns($u['naufal'], $times);

        foreach ($u['members'] as $i => $m) {
            $mine = [];
            for ($k = 0; $k < 3 + $i; $k++) {
                $mine[] = today()->subDays($k * 2 + $i)->setTime(9 + $i, 10 * $k);
            }
            $this->replaceCheckIns($m, $mine);
        }
    }

    private function replaceCheckIns(User $user, array $times): void
    {
        CheckIn::where('user_id', $user->id)->delete();
        foreach ($times as $t) {
            CheckIn::create([
                'user_id' => $user->id, 'checked_in_at' => $t, 'area' => 'Lantai Beban', 'method' => 'face',
            ]);
        }
    }

    // -------------------------------------------------------------- transaksi
    private function transactions(array $u): void
    {
        $plan = Plan::where('code', '6m')->firstOrFail();

        $this->txn('TRX-0001', $u['naufal'], $plan, 'QRIS', today()->subDays(38), today()->addDays(142), 0);

        foreach ($u['members'] as $i => $m) {
            $mem = $m->membership;
            $this->txn(
                sprintf('TRX-%04d', 100 + $i), $m, $plan,
                ['QRIS', 'Transfer Bank', 'E-Wallet', 'QRIS'][$i % 4],
                $mem->starts_on, $mem->ends_on,
                $i === 2 ? 340000 : 0, // 20% dari Rp 1.700.000
            );
        }
    }

    private function txn(string $code, User $user, Plan $plan, string $method, Carbon $start, Carbon $end, int $discount): void
    {
        Transaction::updateOrCreate(['code' => $code], [
            'user_id' => $user->id, 'plan_id' => $plan->id, 'plan_name' => 'Premium ' . $plan->name,
            'plan_days' => $plan->days, 'method' => $method, 'base_price' => $plan->price,
            'discount' => $discount, 'amount' => $plan->price - $discount,
            'promo_label' => $discount > 0 ? 'GYMKU20' : null, 'status' => 'paid',
            'period_start' => $start, 'period_end' => $end,
            'paid_at' => $start->copy()->setTime(10, 30),
        ]);
    }

    // ------------------------------------------------------------ pengumuman
    private function announcements(): void
    {
        $admin = User::where('role', 'admin')->first();
        foreach ([
            ['Pengumuman', 'Jadwal Operasional Gym saat Libur Nasional', 'Gym tetap buka pukul 08.00–16.00 pada hari libur nasional.', false, 1000, 7],
            ['Kelas', 'Kelas baru: Zumba Night setiap malam', 'Zumba Night hadir setiap malam pukul 20.00 di Studio A bersama Coach Sari.', false, 640, 3],
            ['Promo', 'Perpanjang Member, Diskon 20%', 'Gunakan kode GYMKU20 saat pembayaran', true, 2300, 1],
        ] as [$cat, $title, $body, $banner, $views, $daysAgo]) {
            Announcement::updateOrCreate(['title' => $title], [
                'category' => $cat, 'body' => $body, 'is_banner' => $banner, 'views' => $views,
                'status' => 'published', 'published_at' => now()->subDays($daysAgo), 'created_by' => $admin?->id,
            ]);
        }
    }

    // ------------------------------------------------- data uji halaman admin
    private function adminTestData(): void
    {
        // nama, kode, gender, lahir, sisa hari paket, hari sejak datang terakhir
        foreach ([
            ['Siti Aisyah', 'GYM-000215', 'Perempuan', '2003-04-12', 3, 1],    // akan berakhir
            ['Rizky Pratama', 'GYM-000388', 'Laki-laki', '2001-08-25', -5, 9], // sudah berakhir
            ['Dimas Prakoso', 'GYM-000640', 'Laki-laki', '1994-01-30', 100, 40], // lama tidak datang
        ] as [$n, $code, $gender, $born, $remaining, $ago]) {
            $u = $this->user($n, $this->slug($n) . '@gymku.id', 'Gymku123', $code, 'member',
                ['gender' => $gender, 'birth_date' => $born]);
            $this->membership($u, $remaining);
            $this->replaceCheckIns($u, [today()->subDays($ago)->setTime(9, 0)]);
        }

        // Permintaan yang menunggu keputusan admin (tidak dibuat ulang bila sudah ada).
        $pending = function (string $code, string $type, int $days, string $reason, Carbon $since): void {
            $u = User::where('member_code', $code)->firstOrFail();
            FreezeRequest::updateOrCreate(
                ['user_id' => $u->id, 'type' => $type, 'status' => 'pending'],
                ['days' => $days, 'reason' => $reason, 'since' => $since],
            );
        };
        $pending('GYM-000511', 'freeze', 7, 'Perjalanan dinas', today()->addDays(2));
        $pending('GYM-000774', 'unfreeze', 0, 'Sudah sembuh', today()->subDays(3));
    }

    // ----------------------------------------------------------------- helper
    private function user(string $name, string $email, string $pw, string $code, string $role, array $extra = []): User
    {
        return User::updateOrCreate(['email' => $email], [
            'name' => $name, 'password' => $pw, 'role' => $role, 'member_code' => $code,
            'joined_at' => today()->subDays(60),
        ] + $extra);
    }

    private function membership(User $u, int $remaining): Membership
    {
        return Membership::updateOrCreate(['user_id' => $u->id], [
            'plan_name' => 'Premium', 'starts_on' => today()->subDays(180 - $remaining),
            'ends_on' => today()->addDays($remaining), 'total_days' => 180,
        ]);
    }

    private function slug(string $s): string
    {
        return str_replace(' ', '.', strtolower($s));
    }
}