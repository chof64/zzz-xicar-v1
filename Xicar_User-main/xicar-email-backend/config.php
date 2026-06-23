<?php
/**
 * XICAR Email Backend - Configuration
 * 
 * Upload this to Hostinger via File Manager.
 * Update credentials below with your Hostinger email settings.
 */

return [
    // ============================================================
    // HOSTINGER EMAIL (SMTP) SETTINGS
    // ============================================================
    'smtp_host'     => 'smtp.hostinger.com',
    'smtp_port'     => 465,
    'smtp_secure'   => 'ssl',          // 'ssl' for port 465, 'tls' for port 587
    'smtp_username' => 'no-reply@xicar.net',
    'smtp_password' => 'Akora43214321!',

    // ============================================================
    // SENDER INFO
    // ============================================================
    'from_email'    => 'no-reply@xicar.net',
    'from_name'     => 'XICAR',

    // ============================================================
    // API KEY - Must match the key sent from Flutter app
    // Generate one: php -r "echo bin2hex(random_bytes(32));"
    // ============================================================
    'api_key'       => '9465d08c976c8a5b6dd7097d1edbc374b304a537c900b7a44f2c2fdf7ed83372',

    // ============================================================
    // ALLOWED ORIGINS (CORS)
    // ============================================================
    'allowed_origins' => [
        '*',  // Allow all for mobile app requests
    ],
];
