<?php

namespace App\Http\Controllers\Api\Admin;

use App\Http\Controllers\Controller;
use App\Models\Announcement;
use App\Models\Booking;
use App\Models\GymClass;
use App\Services\ActivityLogger;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

class ClassController extends Controller
{
    public function index(): JsonResponse
    {
        $rows = GymClass::withCount('bookings')->where('starts_at', '>=', today())
            ->orderBy('starts_at')->limit(200)->get();

        return response()->json(['items' => $rows->map(fn ($c) => $c->toApi($c->bookings_count, false))->values()]);
    }

    public function store(Request $r): JsonResponse
    {
        $d = $this->payload($r);
        abort_if($d['starts_at']->isPast(), 422, 'Waktu kelas harus di masa depan');
        $this->ensureNoClash($d);
        $c = GymClass::create($d);
        ActivityLogger::log('info', 'Admin menambah kelas', $c->title, $r->user()->id);

        return response()->json($c->toApi(0, false), 201);
    }

    public function update(Request $r, int $id): JsonResponse
    {
        $d = $this->payload($r);

        $c = DB::transaction(function () use ($d, $id) {
            $c = GymClass::whereKey($id)->lockForUpdate()->firstOrFail();
            $booked = $c->bookings()->count();
            $moved = !$d['starts_at']->equalTo($c->starts_at);

            abort_if($d['capacity'] < $booked, 422, "Kapasitas tidak boleh kurang dari $booked (sudah booking)");
            abort_if($moved && $booked > 0, 422, 'Jadwal tidak bisa diubah karena sudah ada booking. Hapus kelas lalu buat baru.');
            abort_if($moved && $d['starts_at']->isPast(), 422, 'Waktu kelas harus di masa depan');
            if ($moved || $d['studio'] !== $c->studio || $d['coach'] !== $c->coach) {
                $this->ensureNoClash($d, $c->id);
            }
            $c->update($d);

            return $c;
        });
        ActivityLogger::log('info', 'Admin mengubah kelas', $c->title, $r->user()->id);

        return response()->json($c->toApi($c->bookings()->count(), false));
    }

    public function destroy(Request $r, int $id): JsonResponse
    {
        $c = GymClass::findOrFail($id);

        DB::transaction(function () use ($r, $c) {
            if ($c->starts_at->isFuture()) {
                foreach (Booking::where('gym_class_id', $c->id)->pluck('user_id') as $userId) {
                    Announcement::create([
                        'category' => 'Kelas', 'title' => 'Kelas dibatalkan: ' . $c->title,
                        'body' => 'Kelas ' . $c->starts_at->format('d-m-Y H:i') . ' dibatalkan oleh admin.',
                        'target_user_id' => $userId, 'status' => 'published', 'published_at' => now(),
                        'created_by' => $r->user()->id,
                    ]);
                }
            }
            $c->delete();
        });
        ActivityLogger::log('info', 'Admin menghapus kelas', $c->title, $r->user()->id);

        return response()->json(['message' => 'Kelas dihapus.']);
    }

    private function ensureNoClash(array $d, ?int $ignoreId = null): void
    {
        $clash = GymClass::where('id', '!=', $ignoreId ?? 0)
            ->where('starts_at', '>', $d['starts_at']->copy()->subHour())
            ->where('starts_at', '<', $d['starts_at']->copy()->addHour())
            ->where(fn($q) => $q
                ->whereRaw('lower(studio) = ?', [mb_strtolower(trim($d['studio']))])
                ->orWhereRaw('lower(coach) = ?', [mb_strtolower(trim($d['coach']))]))
            ->first();

        abort_if($clash !== null, 422, 'Bentrok dengan kelas ' . $clash?->title . ' (studio atau coach sama)');
    }

    private function payload(Request $r): array
    {
        $d = $r->validate([
            'title' => 'required|string|max:100',
            'studio' => 'required|string|max:50',
            'coach' => 'required|string|max:80',
            'category' => ['required', Rule::in(['Yoga', 'HIIT', 'Zumba', 'Core'])],
            'starts_at' => 'required|date',
            'capacity' => 'required|integer|min:1|max:500',
        ]);
        $d['starts_at'] = Carbon::parse($d['starts_at'])->setTimezone(config('app.timezone'));

        return $d;
    }
}