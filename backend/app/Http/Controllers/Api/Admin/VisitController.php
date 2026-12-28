<?php

namespace App\Http\Controllers\Api\Admin;

use App\Http\Controllers\Controller;
use App\Models\CheckIn;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;

class VisitController extends Controller
{
    /** Kunjungan (check-in + check-out) pada rentang waktu. */
    public function index(Request $r): JsonResponse
    {
        $d = $r->validate(['from' => 'required|date', 'to' => 'required|date|after:from']);
        $tz = config('app.timezone');

        $rows = CheckIn::where('checked_in_at', '>=', Carbon::parse($d['from'])->setTimezone($tz))
            ->where('checked_in_at', '<', Carbon::parse($d['to'])->setTimezone($tz))
            ->orderByDesc('checked_in_at')
            ->limit(501)
            ->get();
        $users = User::whereIn('id', $rows->pluck('user_id'))->get()->keyBy('id');
        $openSince = now()->subHours(12);

        return response()->json([
            'truncated' => $rows->count() > 500,
            'items' => $rows->take(500)->map(fn (CheckIn $c) => $c->toApi() + [
                'user_id' => $c->user_id,
                'name' => $users->get($c->user_id)?->name,
                'member_code' => $users->get($c->user_id)?->member_code,
                'state' => $c->checked_out_at ? 'done'
                    : ($c->checked_in_at->gt($openSince) ? 'inside' : 'forgot'),
            ])->values(),
        ]);
    }
}