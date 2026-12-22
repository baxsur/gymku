<?php

namespace App\Services;

use App\Models\Plan;
use App\Models\Promo;
use Illuminate\Validation\ValidationException;

/** Semua perhitungan harga/diskon dilakukan di server (bukan di aplikasi). */
class Pricing
{
    /** Promo otomatis terbaik untuk paket ini (diskon terbesar). */
    public static function bestPromo(Plan $plan, bool $isRenewal): ?Promo
    {
        $best = null;
        foreach (Promo::whereNull('code')->whereHas('plans', fn ($q) => $q->where('plans.id', $plan->id))->get() as $p) {
            if (!$p->isRunning()) continue;
            if ($p->renewal_only && !$isRenewal) continue;
            if ($best === null || $p->discountFor($plan->price) > $best->discountFor($plan->price)) {
                $best = $p;
            }
        }
        return $best;
    }

    /**
     * Hitung harga. Kode promo (jika diisi) menggantikan promo otomatis,
     * sama seperti perilaku di aplikasi.
     *
     * @return array{promo: ?Promo, label: ?string, discount: int, amount: int}
     */
    public static function quote(Plan $plan, bool $isRenewal, ?string $code = null): array
    {
        $promo = null;
        $label = null;
        $discount = 0;

        if ($code !== null && trim($code) !== '') {
            $promo = Promo::where('code', strtoupper(trim($code)))->first();
            $why = match (true) {
                !$promo || !$promo->isRunning() => 'Kode promo tidak valid',
                !$promo->plans()->where('plans.id', $plan->id)->exists() => 'Kode promo tidak berlaku untuk paket ini',
                $promo->renewal_only && !$isRenewal => 'Kode promo hanya untuk perpanjangan',
                default => null,
            };
            if ($why) {
                throw ValidationException::withMessages(['promo_code' => $why]);
            }
            $discount = min($plan->price, $promo->discountFor($plan->price));
            $label = $promo->code;
        } elseif ($promo = self::bestPromo($plan, $isRenewal)) {
            $discount = $promo->discountFor($plan->price);
            $label = $promo->name;
        }

        return [
            'promo' => $promo,
            'label' => $discount > 0 ? $label : null,
            'discount' => $discount,
            'amount' => $plan->price - $discount,
        ];
    }
}
