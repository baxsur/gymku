<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\FaceTemplate;
use App\Services\FaceMatcher;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;

/** Pendaftaran wajah member (3 foto). */
class FaceController extends Controller
{
    public function enroll(Request $r, FaceMatcher $matcher): JsonResponse
    {
        $r->validate([
            'photos' => 'required|array|size:3',
            'photos.*' => 'required|image|max:4096',
        ]);
        abort_if($r->user()->faceTemplate?->embedding, 422, 'Wajah sudah terdaftar. Minta admin untuk meresetnya.');
        $photos = $r->file('photos');

        // Hitung dulu: bila foto ditolak, data lama tidak berubah.
        $embedding = $matcher->enroll($photos);
        // Tolak wajah yang sudah terdaftar di akun lain.
        if ($embedding) {
            $duplicate = FaceTemplate::where('user_id', '!=', $r->user()->id)
                ->where('algorithm', FaceMatcher::ALGORITHM)
                ->whereNotNull('embedding')
                ->get()
                ->contains(fn(FaceTemplate $t) => array_sum(
                    array_map(fn($a, $b) => $a * $b, $embedding, $t->embedding)
                ) >= FaceMatcher::THRESHOLD);

            abort_if($duplicate, 422, 'Wajah ini sudah terdaftar di akun lain. Hubungi admin.');
        }

        $dir = 'faces/' . $r->user()->id;
        Storage::deleteDirectory($dir);
        FaceTemplate::updateOrCreate(
            ['user_id' => $r->user()->id],
            [
                'image_path' => $photos[0]->store($dir),
                'embedding' => $embedding,
                'algorithm' => $embedding ? FaceMatcher::ALGORITHM : null,
                'enrolled_at' => now(),
            ],
        );

        return response()->json(['message' => 'Wajah terdaftar.', 'has_face' => true]);
    }
}
