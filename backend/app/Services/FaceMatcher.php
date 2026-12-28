<?php

namespace App\Services;

use App\Models\FaceTemplate;
use App\Models\User;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Http\Client\Response;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Http;

/**
 * Penghubung ke layanan Python (folder face_service/).
 * Bila FACE_SERVICE_URL dikosongkan (dipakai saat test), pencocokan dimatikan.
 */
class FaceMatcher
{
    /** Ambang dari tim data science; harus sama dengan face_service/app.py. */
    public const THRESHOLD = 0.3704783767461777;

    public const ALGORITHM = 'mobilefacenet-w600k';

    public function enabled(): bool
    {
        return (bool) config('services.face.url');
    }

    /**
     * Rata-rata embedding dari beberapa foto.
     *
     * @param  UploadedFile[]  $photos
     */
    public function enroll(array $photos): ?array
    {
        if (!$this->enabled()) {
            return null;
        }

        return $this->call(function (PendingRequest $http) use ($photos) {
            foreach ($photos as $i => $photo) {
                $http->attach('photos', $photo->get(), "foto{$i}.jpg");
            }

            return $http->post('/enroll');
        })['embedding'];
    }

    /** Skor kemiripan foto dengan wajah milik satu user; null = pencocokan dimatikan. */
    public function match(UploadedFile $photo, FaceTemplate $template): ?float
    {
        if (!$this->enabled()) {
            return null;
        }
        abort_unless($template->embedding, 422, 'Daftarkan ulang wajah dulu');

        return $this->identifyAmong($photo, [['id' => $template->user_id, 'embedding' => $template->embedding]])['similarity'];
    }

    /** Cari member yang wajahnya cocok (layar Scan admin). */
    public function identify(UploadedFile $photo): ?User
    {
        if (!$this->enabled()) {
            return null;
        }

        $candidates = FaceTemplate::query()
            ->where('algorithm', self::ALGORITHM)
            ->whereNotNull('embedding')
            ->whereIn('user_id', User::where('role', 'member')->select('id'))
            ->get()
            ->map(fn (FaceTemplate $t) => ['id' => $t->user_id, 'embedding' => $t->embedding])
            ->all();
        if (!$candidates) {
            return null;
        }

        $result = $this->identifyAmong($photo, $candidates);

        return $result['matched'] ? User::find($result['id']) : null;
    }

    private function identifyAmong(UploadedFile $photo, array $candidates): array
    {
        return $this->call(fn (PendingRequest $http) => $http
            ->attach('photo', $photo->get(), 'scan.jpg')
            ->attach('candidates', json_encode($candidates), 'candidates.json')
            ->post('/identify'));
    }

    /** @param  callable(PendingRequest): Response  $send */
    private function call(callable $send): array
    {
        try {
            $res = $send(Http::baseUrl(config('services.face.url'))->timeout(60)->acceptJson());
        } catch (ConnectionException) {
            abort(503, 'Layanan pengenalan wajah belum berjalan');
        }
        if ($res->status() === 422 && is_string($res->json('detail'))) {
            abort(422, $res->json('detail'));
        }
        abort_if($res->failed(), 503, 'Layanan pengenalan wajah bermasalah');

        return $res->json();
    }
}
