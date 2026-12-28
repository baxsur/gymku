<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    |
    | This file is for storing the credentials for third party services such
    | as Mailgun, Postmark, AWS and more. This file provides the de facto
    | location for this type of information, allowing packages to have
    | a conventional file to locate the various service credentials.
    |
    */

    'postmark' => [
        'token' => env('POSTMARK_TOKEN'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'resend' => [
        'key' => env('RESEND_KEY'),
    ],

    'gymku' => [
        // Pembayaran QRIS simulasi hanya aktif di local/testing, kecuali dinyalakan eksplisit.
        'simulate_pay' => (bool) env('GYMKU_SIMULATE_PAY', in_array(env('APP_ENV', 'production'), ['local', 'testing'], true)),
        'self_checkin' => (bool) env('GYMKU_SELF_CHECKIN', env('APP_ENV') === 'testing'),
    ],

    'face' => [
        'url' => env('FACE_SERVICE_URL', 'http://127.0.0.1:8001'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

];
