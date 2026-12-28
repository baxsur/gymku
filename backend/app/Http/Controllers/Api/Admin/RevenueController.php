<?php

namespace App\Http\Controllers\Api\Admin;

use App\Http\Controllers\Controller;
use App\Models\Transaction;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;

class RevenueController extends Controller
{
    /** Transaksi lunas pada rentang waktu, plus total periode pembanding. */
    public function index(Request $r): JsonResponse
    {
        $d = $r->validate([
            'from' => 'required|date',
            'to' => 'required|date|after:from',
            'prev_from' => 'required|date|before:from',
        ]);
        $parse = fn (string $v) => Carbon::parse($v)->setTimezone(config('app.timezone'));
        [$from, $to, $prevFrom] = [$parse($d['from']), $parse($d['to']), $parse($d['prev_from'])];

        $paid = fn (Carbon $a, Carbon $b) => Transaction::where('status', 'paid')
            ->where('paid_at', '>=', $a)->where('paid_at', '<', $b);

        $rows = $paid($from, $to)->orderByDesc('paid_at')->limit(2000)->get();
        $users = User::whereIn('id', $rows->pluck('user_id'))->get()->keyBy('id');

        return response()->json([
            'revenue' => (int) $paid($from, $to)->sum('amount'),
            'count' => $paid($from, $to)->count(),
            'prev_revenue' => (int) $paid($prevFrom, $from)->sum('amount'),
            'items' => $rows->map(fn ($t) => $t->toApi() + [
                'user_id' => $t->user_id,
                'member_name' => $users->get($t->user_id)?->name,
                'member_code' => $users->get($t->user_id)?->member_code,
            ])->values(),
        ]);
    }
}