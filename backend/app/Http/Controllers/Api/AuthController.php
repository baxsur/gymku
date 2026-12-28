<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rules\Password;
use Illuminate\Validation\ValidationException;

class AuthController extends Controller
{
    public function register(Request $r): JsonResponse
    {
        if (is_string($r->input('email'))) {
            $r->merge(['email' => strtolower(trim($r->input('email')))]);
        }

        $data = $r->validate([
            'name' => ['required', 'string', 'max:100'],
            'email' => ['required', 'email', 'max:150', 'unique:users,email'],
            'password' => ['required', 'confirmed', Password::min(8)->letters()->numbers()],
        ]);

        $user = User::create($data + [
            'role' => 'member',
            'joined_at' => today(),
        ]);

        return response()->json([
            'token' => $user->createToken('mobile')->plainTextToken,
            'user' => $user->fresh()->toApi(),
        ], 201);
    }

    public function login(Request $r): JsonResponse
    {
        $r->validate(['email' => 'required|email', 'password' => 'required|string']);

        $user = User::where('email', strtolower(trim($r->email)))->first();
        if (!$user || !Hash::check($r->password, $user->password)) {
            throw ValidationException::withMessages(['email' => 'Email atau kata sandi salah.']);
        }
        if ($user->is_blocked) {
            return response()->json(['message' => 'Akun Anda diblokir. Hubungi admin.'], 403);
        }

        return response()->json([
            'token' => $user->createToken('mobile')->plainTextToken,
            'user' => $user->toApi(),
        ]);
    }

    public function logout(Request $r): JsonResponse
    {
        $r->user()->currentAccessToken()->delete();
        return response()->json(['message' => 'Berhasil keluar.']);
    }

    public function me(Request $r): JsonResponse
    {
        $u = $r->user();
        return response()->json([
            'user' => $u->toApi(),
            'membership' => $u->membership?->toApi(),
        ]);
    }

    public function update(Request $r): JsonResponse
    {
        if (is_string($r->input('email'))) {
            $r->merge(['email' => strtolower(trim($r->input('email')))]);
        }

        $data = $r->validate([
            'name' => ['sometimes', 'string', 'max:100'],
            'email' => ['sometimes', 'email', 'max:150', 'unique:users,email,' . $r->user()->id],
            'phone' => ['sometimes', 'nullable', 'string', 'max:30'],
            'gender' => ['sometimes', 'nullable', 'in:Laki-laki,Perempuan'],
            'birth_date' => ['sometimes', 'nullable', 'date', 'before:today'],
        ]);
        $r->user()->update($data);
        return response()->json(['user' => $r->user()->fresh()->toApi()]);
    }

    public function changePassword(Request $r): JsonResponse
    {
        $r->validate([
            'current_password' => 'required|string',
            'password' => ['required', 'confirmed', Password::min(8)->letters()->numbers(), 'different:current_password'],
        ]);
        if (!Hash::check($r->current_password, $r->user()->password)) {
            throw ValidationException::withMessages(['current_password' => 'Kata sandi saat ini salah.']);
        }
        $r->user()->tokens()->where('id', '!=', $r->user()->currentAccessToken()->id)->delete();
        $r->user()->update(['password' => $r->password]);
        return response()->json(['message' => 'Kata sandi diperbarui.']);
    }
}