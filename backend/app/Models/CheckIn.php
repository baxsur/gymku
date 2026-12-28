<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class CheckIn extends Model
{
    protected $table = 'checkins';
    protected $guarded = [];

    protected function casts(): array
    {
        return ['checked_in_at' => 'datetime', 'checked_out_at' => 'datetime'];
    }

    /** Masih di dalam gym. Lewat 12 jam dianggap lupa checkout. */
    public function scopeOpen($query)
    {
        return $query->whereNull('checked_out_at')->where('checked_in_at', '>', now()->subHours(12));
    }

    public function toApi(): array
    {
        return [
            'id' => $this->id,
            'checked_in_at' => $this->checked_in_at->toIso8601String(),
            'checked_out_at' => $this->checked_out_at?->toIso8601String(),
            'area' => $this->area,
            'method' => $this->method,
            'method_label' => $this->method === 'face' ? 'Check-in wajah' : 'Check-in manual',
        ];
    }
}