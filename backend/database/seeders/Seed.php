<?php

namespace Database\Seeders;

use App\Models\ActivityLog;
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
use Illuminate\Support\Facades\DB;

/**
 * SATU-SATUNYA seeder GYMKU. Rentang data: 3 bulan ke belakang s.d. 3 bulan ke depan.
 * Kunjungan & transaksi hanya sampai hari ini; kelas, booking, masa paket,
 * promo, dan pengumuman terjadwal mencakup 3 bulan ke depan.
 *
 *   php artisan db:seed
 *
 * Aman diulang, tetapi kunjungan & transaksi AKUN CONTOH dibuat ulang.
 * ID gym (GYM-000009) otomatis dari id user. Login memakai email.
 *
 * admin@gymku.id / admin123 · semua member / Gymku123
 *   naufal@gmail.com   member aktif, riwayat lengkap
 *   baru@gymku.id      member TANPA paket
 */
class Seed extends Seeder
{
    private Carbon $from;
    private Carbon $to;
    private User $admin;

    public function run(): void
    {
        $this->from = today()->subMonths(3);
        $this->to = today()->addMonths(3);

        DB::transaction(function () {
            $this->plans();
            $this->promos();
            $u = $this->users();
            $this->memberships($u);
            $this->classes();
            $this->bookings($u);
            $this->checkIns($u);
            $this->transactions($u);
            $this->freezes($u);
            $this->blocks($u);
            $this->announcements($u);
            $this->adminLogs($u);
        });
    }

    // ------------------------------------------------------------- paket & promo
    private function plans(): void
    {
        foreach ([
            ['1m', '1 Bulan', 30, 350000, null, false],
            ['3m', '3 Bulan', 90, 900000, null, true],
            ['6m', '6 Bulan', 180, 1700000, null, false],
            ['12m', '1 Tahun', 360, 2999000, 3299000, false],
        ] as [$code, $name, $days, $price, $orig, $popular]) {
            Plan::updateOrCreate(['code' => $code], [
                'name' => $name, 'days' => $days, 'price' => $price,
                'original_price' => $orig, 'is_popular' => $popular, 'is_enabled' => true,
            ]);
        }
    }

    private function promos(): void
    {
        $all = Plan::pluck('id');

        // Promo berkode: hanya berlaku bila member memasukkan kodenya.
        foreach (['GYMKU20' => 20, 'PROMO10' => 10] as $code => $percent) {
            Promo::updateOrCreate(['code' => $code], [
                'name' => "Kode {$code}, diskon {$percent}%", 'type' => 'percent', 'value' => $percent,
                'quota' => 1000, 'renewal_only' => false,
                'starts_on' => $this->from, 'ends_on' => $this->to,
            ])->plans()->sync($all);
        }

        // Promo otomatis (tanpa kode): berjalan, akan datang, dan sudah selesai.
        Promo::updateOrCreate(['name' => 'Perpanjang member, diskon 20%'], [
            'type' => 'percent', 'value' => 20, 'quota' => 100, 'used' => 38,
            'renewal_only' => true, 'starts_on' => today()->subDays(5), 'ends_on' => today()->addDays(25),
        ])->plans()->sync(Plan::whereIn('code', ['3m', '6m', '12m'])->pluck('id'));

        Promo::updateOrCreate(['name' => 'Promo Tahun Baru, potongan Rp 100.000'], [
            'type' => 'nominal', 'value' => 100000, 'quota' => 50, 'used' => 0,
            'renewal_only' => false, 'starts_on' => today()->addDays(60), 'ends_on' => today()->addDays(67),
        ])->plans()->sync($all);

        Promo::updateOrCreate(['name' => 'Promo Pembukaan, diskon 15%'], [
            'type' => 'percent', 'value' => 15, 'quota' => 40, 'used' => 27,
            'renewal_only' => false, 'starts_on' => $this->from, 'ends_on' => $this->from->copy()->addDays(30),
        ])->plans()->sync($all);
    }

    // ------------------------------------------------------------------- akun
    private function users(): array
    {
        $this->admin = $this->user('admin', 'admin@gymku.id', 'admin123', 'admin');

        $u = [];
        $u['naufal'] = $this->user('Naufal Badu', 'naufal@gmail.com', 'Gymku123', 'member', [
            'phone' => '+62 831-7079-6020', 'gender' => 'Laki-laki',
            'birth_date' => '2001-05-14', 'best_streak' => 8,
        ]);
        $u['baru'] = $this->user('Tamu Baru', 'baru@gymku.id', 'Gymku123', 'member');

        foreach ([
            'hakim' => ['Naufal Hakim', 'Laki-laki', '2004-03-02'],
            'putri' => ['Naufalia Putri', 'Perempuan', '1999-11-21'],
            'andi' => ['Andi Rahman', 'Laki-laki', '1995-07-09'],
            'yaw' => ['Naufal Yaw', 'Laki-laki', '2000-01-15'],
            'agus' => ['Agus Setiawan', 'Laki-laki', '1992-02-11'],
            'lukman' => ['Lukman Maulana', 'Laki-laki', '1988-09-30'],
            'dewi' => ['Dewi Sartika', 'Perempuan', '1997-06-18'],
            'fajar' => ['Fajar Hidayat', 'Laki-laki', '1993-12-05'],
            'siti' => ['Siti Aisyah', 'Perempuan', '2003-04-12'],
            'rizky' => ['Rizky Pratama', 'Laki-laki', '2001-08-25'],
            'dimas' => ['Dimas Prakoso', 'Laki-laki', '1994-01-30'],
        ] as $key => [$name, $gender, $born]) {
            $email = str_replace(' ', '.', strtolower($name)) . '@gymku.id';
            $u[$key] = $this->user($name, $email, 'Gymku123', 'member', [
                'gender' => $gender, 'birth_date' => $born,
                'phone' => '+62 812-' . substr((string) crc32($email), 0, 4) . '-' . substr((string) crc32($name), 0, 4),
                'is_blocked' => in_array($key, ['agus', 'lukman'], true),
            ]);
        }

        return $u;
    }

    /** [kode paket, mulai (hari dari sekarang), berakhir (hari dari sekarang)] */
    private function packages(): array
    {
        $back = -(int) $this->from->diffInDays(today());
        $ahead = (int) today()->diffInDays($this->to);

        return [
            'naufal' => ['6m', $back, $ahead],
            'hakim' => ['3m', -55, 35],
            'putri' => ['3m', -60, 30],
            'andi' => ['3m', -45, 45],
            'yaw' => ['3m', -20, 70],
            'agus' => ['3m', -75, 15],
            'lukman' => ['3m', -50, 40],
            'dewi' => ['6m', $back, $ahead],
            'fajar' => ['6m', $back + 10, $ahead],
            'siti' => ['3m', -87, 3],     // akan berakhir
            'rizky' => ['1m', -35, -5],   // sudah berakhir
            'dimas' => ['6m', -55, $ahead], // lama tidak datang
        ];
    }

    private function memberships(array $u): void
    {
        foreach ($this->packages() as $key => [, $start, $end]) {
            Membership::updateOrCreate(['user_id' => $u[$key]->id], [
                'plan_name' => 'Premium',
                'starts_on' => today()->addDays($start),
                'ends_on' => today()->addDays($end),
                'total_days' => $end - $start,
                'freeze_days_used' => 0,
            ]);
        }

        foreach ([['weekly', 'Latihan rutin pagi', 4, [1, 3, 5, 6]], ['monthly', 'Target bulanan', 16, []]] as [$period, $name, $count, $days]) {
            Target::updateOrCreate(['user_id' => $u['naufal']->id, 'name' => $name],
                ['period' => $period, 'count' => $count, 'days' => $days, 'reminder' => false]);
        }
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
        for ($day = $this->from->copy(); $day->lte($this->to); $day->addDay()) {
            foreach ($rows as [$title, $studio, $coach, $category, $hour]) {
                GymClass::updateOrCreate(
                    ['title' => $title, 'starts_at' => $day->copy()->setTime($hour, 0)],
                    [
                        'studio' => $studio, 'coach' => $coach, 'category' => $category,
                        // HIIT Burn hari ini sengaja penuh.
                        'capacity' => ($title === 'HIIT Burn' && $day->isToday()) ? 4 : 10,
                    ],
                );
            }
        }
    }

    private function bookings(array $u): void
    {
        $book = function (string $title, Carbon $day, User $user): void {
            $class = GymClass::where('title', $title)
                ->where('starts_at', '>=', $day->copy()->startOfDay())
                ->where('starts_at', '<', $day->copy()->startOfDay()->addDay())
                ->first();
            if ($class) {
                Booking::firstOrCreate(['user_id' => $user->id, 'gym_class_id' => $class->id]);
            }
        };

        // Naufal ikut satu kelas tiap minggu sepanjang rentang.
        for ($day = $this->from->copy(); $day->lte($this->to); $day->addWeek()) {
            $book('Yoga Flow', $day, $u['naufal']);
        }
        $book('Yoga Flow', today(), $u['naufal']);
        $book('Core & Abs', today()->addDay(), $u['naufal']);

        foreach (['hakim', 'putri', 'andi', 'yaw'] as $key) {
            $book('HIIT Burn', today(), $u[$key]);
        }
        $book('Zumba Night', today(), $u['hakim']);
        $book('Zumba Night', today(), $u['putri']);
        $book('Morning Yoga', today()->addDay(), $u['andi']);
    }

    // ------------------------------------------------------ check-in & check-out
    private function checkIns(array $u): void
    {
        // hari latihan (1 = Senin), jam datang, hari terakhir datang (dari sekarang)
        $habits = [
            'naufal' => [[1, 3, 5, 6], 8, -1],
            'hakim' => [[1, 4], 17, -1],
            'putri' => [[2, 4, 6], 9, -1],
            'andi' => [[1, 2, 4], 19, -2],
            'yaw' => [[3, 6], 7, -1],
            'agus' => [[1, 5], 16, -14],   // sebelum diblokir
            'lukman' => [[2, 4], 18, -20], // sebelum diblokir
            'dewi' => [[1, 3, 5], 10, -4], // sebelum dibekukan
            'fajar' => [[2, 6], 15, -4],
            'siti' => [[1, 3, 5], 6, -1],
            'rizky' => [[2, 5], 20, -6],
            'dimas' => [[1, 3], 12, -40],
        ];
        $packages = $this->packages();

        foreach ($habits as $key => [$weekdays, $hour, $last]) {
            $user = $u[$key];
            CheckIn::where('user_id', $user->id)->delete();

            $day = today()->addDays($packages[$key][1]);
            $end = today()->addDays($last);
            for (; $day->lte($end); $day->addDay()) {
                if (!in_array($day->dayOfWeekIso, $weekdays, true)) {
                    continue;
                }
                $n = crc32($user->email . $day->toDateString()); // acak tapi tetap
                $in = $day->copy()->setTime($hour + $n % 2, $n % 60);
                $this->visit($user, $in,
                    $n % 23 === 0 ? null : $in->copy()->addMinutes(60 + $n % 60), // sesekali lupa checkout
                    $n % 9 === 0 ? 'manual' : 'face');
            }
        }

        // Dua member sedang berada di gym.
        $this->visit($u['hakim'], Carbon::now()->subMinutes(45), null, 'face');
        $this->visit($u['siti'], Carbon::now()->subMinutes(20), null, 'manual');
    }

    private function visit(User $user, Carbon $in, ?Carbon $out, string $method): void
    {
        CheckIn::create([
            'user_id' => $user->id, 'area' => 'Lantai Beban', 'method' => $method,
            'checked_in_at' => $in, 'checked_out_at' => $out,
            'recorded_by' => $this->admin->id,
        ]);
    }

    // -------------------------------------------------------------- transaksi
    private function transactions(array $u): void
    {
        $ids = collect($u)->pluck('id');
        Transaction::whereIn('user_id', $ids)
            ->where(fn ($q) => $q->where('code', 'like', 'SEED-%')
                ->orWhereIn('code', ['TRX-0001', 'TRX-0100', 'TRX-0101', 'TRX-0102', 'TRX-0103']))
            ->delete();
        // Log pembayaran contoh dibuat ulang bersama transaksinya.
        ActivityLog::where('kind', 'payment')->where('detail', 'like', '%SEED-%')->delete();

        $methods = ['QRIS', 'Transfer Bank', 'E-Wallet'];
        $plans = Plan::all()->keyBy('code');
        $no = 0;

        foreach ($this->packages() as $key => [$code, $start, $end]) {
            $purchases = [[$plans[$code], today()->addDays($start), today()->addDays($end)]];

            // Langganan sebulan sebelumnya, bila masih dalam rentang 3 bulan.
            $previous = today()->addDays($start - 30);
            if ($previous->gte($this->from)) {
                $purchases[] = [$plans['1m'], $previous, today()->addDays($start)];
            }

            foreach ($purchases as [$plan, $begin, $finish]) {
                $no++;
                $invoice = sprintf('SEED-%03d', $no);
                $method = $methods[$no % 3];
                $discount = $no % 4 === 0 ? (int) round($plan->price * 0.2) : 0;
                $paidAt = $begin->copy()->setTime(9 + $no % 9, ($no * 7) % 60);
                if ($paidAt->isFuture()) {
                    $paidAt = now();
                }

                Transaction::create([
                    'code' => $invoice, 'user_id' => $u[$key]->id,
                    'plan_id' => $plan->id, 'plan_name' => 'Premium ' . $plan->name,
                    'plan_days' => $plan->days, 'method' => $method, 'base_price' => $plan->price,
                    'discount' => $discount, 'amount' => $plan->price - $discount,
                    'promo_label' => $discount > 0 ? 'GYMKU20' : null, 'status' => 'paid',
                    'period_start' => $begin, 'period_end' => $finish, 'paid_at' => $paidAt,
                ]);

                $this->log('payment', 'Sistem mencatat pembayaran ' . $method,
                    "{$u[$key]->name} · Premium {$plan->name} · {$invoice}", $u[$key], $paidAt);
            }
        }
    }

    // ------------------------------------------------------------- pembekuan
    private function freezes(array $u): void
    {
        // Sedang dibekukan.
        foreach (['dewi', 'fajar'] as $key) {
            $m = Membership::where('user_id', $u[$key]->id)->firstOrFail();
            Freeze::where('membership_id', $m->id)->delete();
            Freeze::create([
                'membership_id' => $m->id, 'reason' => 'Sakit',
                'starts_on' => today()->subDays(3), 'ends_on' => today()->addDays(11),
                'remaining_at_start' => (int) today()->subDays(3)->diffInDays($m->ends_on),
            ]);
            $m->update(['freeze_days_used' => 15]);
        }

        // Permintaan: dua menunggu keputusan, dua sudah diputuskan.
        $this->freezeRequest($u['andi'], 'freeze', 'pending', 7, 'Perjalanan dinas', today()->addDays(2));
        $this->freezeRequest($u['dewi'], 'unfreeze', 'pending', 0, 'Sudah sembuh', today()->subDays(3));
        $this->freezeRequest($u['putri'], 'freeze', 'rejected', 14, 'Liburan', today()->subDays(30));
        $this->freezeRequest($u['fajar'], 'freeze', 'approved', 15, 'Sakit', today()->subDays(3));
    }

    private function freezeRequest(User $user, string $type, string $status, int $days, string $reason, Carbon $since): void
    {
        $decided = $status !== 'pending';
        FreezeRequest::updateOrCreate(
            ['user_id' => $user->id, 'type' => $type, 'status' => $status],
            [
                'days' => $days, 'reason' => $reason, 'since' => $since,
                'decided_by' => $decided ? $this->admin->id : null,
                'decided_at' => $decided ? $since->copy()->setTime(9, 0) : null,
            ],
        );
    }

    // ---------------------------------------------------------------- blokir
    private function blocks(array $u): void
    {
        foreach ([
            'agus' => ['Meminjamkan akun ke orang lain', 13],
            'lukman' => ['Pelanggaran aturan gym', 19],
        ] as $key => [$reason, $ago]) {
            BlockRecord::updateOrCreate(['user_id' => $u[$key]->id, 'active' => true],
                ['reason' => $reason, 'blocked_by' => $this->admin->id])
                ->forceFill(['created_at' => today()->subDays($ago)->setTime(14, 0)])->save();
        }

        // Riwayat blokir yang sudah dibuka.
        BlockRecord::updateOrCreate(['user_id' => $u['yaw']->id, 'active' => false], [
            'reason' => 'Tidak mengembalikan kunci loker', 'blocked_by' => $this->admin->id,
            'unblock_note' => 'Kunci sudah dikembalikan', 'unblocked_at' => today()->subDays(48),
        ])->forceFill(['created_at' => today()->subDays(50)])->save();
    }

    // ------------------------------------------------------------ pengumuman
    private function announcements(array $u): void
    {
        // kategori, judul, isi, banner, dilihat, terbit (hari dari sekarang), lain-lain
        foreach ([
            ['Pengumuman', 'Jadwal Operasional Gym saat Libur Nasional', 'Gym tetap buka pukul 08.00–16.00 pada hari libur nasional.', false, 1000, -7, []],
            ['Kelas', 'Kelas baru: Zumba Night setiap malam', 'Zumba Night hadir setiap malam pukul 20.00 di Studio A bersama Coach Sari.', false, 640, -3, []],
            ['Promo', 'Perpanjang Member, Diskon 20%', 'Gunakan kode GYMKU20 saat pembayaran', true, 2300, -1, []],
            ['Promo', 'Promo Pembukaan', 'Diskon 15% untuk semua paket.', false, 870, -85, ['valid_until' => today()->subDays(55)]],
            ['Pengumuman', 'Perbaikan AC Lantai Beban', 'Perbaikan AC sudah selesai.', false, 310, -45, ['status' => 'archived']],
            ['Pengumuman', 'Perpanjangan paketmu segera dibuka', 'Halo Naufal, paketmu bisa diperpanjang kapan saja.', false, 0, -2, ['target_user_id' => $u['naufal']->id]],
            ['Promo', 'Promo Tahun Baru', 'Potongan Rp 100.000 untuk semua paket.', true, 0, 60, []],
            ['Kelas', 'Jadwal kelas 3 bulan ke depan', 'Jadwal kelas baru sudah bisa dipesan.', false, 0, 14, []],
        ] as [$category, $title, $body, $banner, $views, $offset, $extra]) {
            Announcement::updateOrCreate(['title' => $title], $extra + [
                'category' => $category, 'body' => $body, 'is_banner' => $banner, 'views' => $views,
                'status' => 'published', 'published_at' => now()->addDays($offset),
                'created_by' => $this->admin->id,
            ]);
        }
    }

    // ------------------------------------------------------------- log admin
    private function adminLogs(array $u): void
    {
        $who = fn (string $k) => "{$u[$k]->member_code} · {$u[$k]->name}";

        foreach ([
            ['price', 'Admin mengubah harga paket', 'Premium 1 Bulan', 75],
            ['block', 'Admin memblokir member', $who('yaw'), 50],
            ['unblock', 'Admin membuka blokir member', $who('yaw'), 48],
            ['info', 'Admin menerbitkan informasi', 'Perbaikan AC Lantai Beban', 45],
            ['freeze', 'Admin menolak pembekuan', $who('putri'), 30],
            ['block', 'Admin memblokir member', $who('lukman'), 19],
            ['block', 'Admin memblokir member', $who('agus'), 13],
            ['promo', 'Admin membuat promo', 'Perpanjang member, diskon 20%', 5],
            ['freeze', 'Admin menyetujui pembekuan', $who('fajar'), 3],
        ] as [$kind, $text, $detail, $ago]) {
            $this->log($kind, $text, $detail, $this->admin, today()->subDays($ago)->setTime(10, 0));
        }
    }

    // ----------------------------------------------------------------- helper
    private function log(string $kind, string $text, string $detail, User $actor, Carbon $at): void
    {
        ActivityLog::updateOrCreate(
            ['kind' => $kind, 'text' => $text, 'detail' => $detail],
            ['actor_id' => $actor->id, 'created_at' => $at],
        );
    }

    private function user(string $name, string $email, string $password, string $role, array $extra = []): User
    {
        return User::updateOrCreate(['email' => $email], [
            'name' => $name, 'password' => $password, 'role' => $role,
            'joined_at' => $this->from,
        ] + $extra);
    }
}