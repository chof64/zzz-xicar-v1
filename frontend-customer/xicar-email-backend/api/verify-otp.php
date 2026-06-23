<?php
/**
 * XICAR Email Backend - Verify OTP
 * 
 * POST /api/verify-otp.php
 * 
 * Headers:
 *   Content-Type: application/json
 *   x-api-key: <your-api-key>
 * 
 * Body (JSON):
 *   {
 *     "email": "user@email.com",
 *     "code":  "123456"
 *   }
 * 
 * Response:
 *   { "success": true, "verified": true }
 */

header('Content-Type: application/json');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, x-api-key');

// Handle preflight
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

// Only POST
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    http_response_code(405);
    echo json_encode(['success' => false, 'error' => 'Method not allowed']);
    exit;
}

// Rate limiting: max 10 verify attempts per IP per 60 seconds
require_once __DIR__ . '/rate_limiter.php';
$limiter = new RateLimiter(10, 60);
$rateCheck = $limiter->check();

if (!$rateCheck['allowed']) {
    http_response_code(429);
    header('Retry-After: ' . $rateCheck['retryAfter']);
    echo json_encode([
        'success' => false,
        'error' => 'Too many attempts. Try again in ' . $rateCheck['retryAfter'] . ' seconds.',
    ]);
    exit;
}

// Load config
$config = require __DIR__ . '/../config.php';

// Verify API key
$apiKey = $_SERVER['HTTP_X_API_KEY'] ?? '';
if ($apiKey !== $config['api_key']) {
    http_response_code(401);
    echo json_encode(['success' => false, 'error' => 'Unauthorized']);
    exit;
}

// Parse JSON body
$input = json_decode(file_get_contents('php://input'), true);
if (!$input) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Invalid JSON body']);
    exit;
}

// Validate required fields
if (empty($input['email']) || empty($input['code'])) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Missing required fields: email, code']);
    exit;
}

$email = strtolower(trim($input['email']));
$code  = trim($input['code']);

// Validate code format
if (!preg_match('/^\d{6}$/', $code)) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Invalid code format. Must be 6 digits.']);
    exit;
}

// Load stored OTP
$otpStorageDir = sys_get_temp_dir() . '/xicar_otp';
$otpFile = $otpStorageDir . '/' . md5($email) . '.json';

if (!file_exists($otpFile)) {
    http_response_code(400);
    echo json_encode([
        'success'  => false,
        'verified' => false,
        'error'    => 'No OTP found for this email. Please request a new code.',
    ]);
    exit;
}

$otpData = json_decode(file_get_contents($otpFile), true);

if (!$otpData) {
    @unlink($otpFile);
    http_response_code(400);
    echo json_encode([
        'success'  => false,
        'verified' => false,
        'error'    => 'Corrupted OTP data. Please request a new code.',
    ]);
    exit;
}

// Check expiry
if (time() > $otpData['expiresAt']) {
    @unlink($otpFile);
    echo json_encode([
        'success'  => false,
        'verified' => false,
        'error'    => 'OTP has expired. Please request a new code.',
    ]);
    exit;
}

// Check max attempts (5 wrong attempts = invalidate)
if ($otpData['attempts'] >= 5) {
    @unlink($otpFile);
    echo json_encode([
        'success'  => false,
        'verified' => false,
        'error'    => 'Too many failed attempts. Please request a new code.',
    ]);
    exit;
}

// Verify the code
if (password_hash_verify($code, $otpData['code'])) {
    // OTP is valid - delete the file (one-time use)
    @unlink($otpFile);

    echo json_encode([
        'success'  => true,
        'verified' => true,
        'message'  => 'Email verified successfully',
    ]);
} else {
    // Wrong code - increment attempts
    $otpData['attempts'] += 1;
    file_put_contents($otpFile, json_encode($otpData));

    $remaining = 5 - $otpData['attempts'];
    echo json_encode([
        'success'    => false,
        'verified'   => false,
        'error'      => "Invalid code. {$remaining} attempt(s) remaining.",
    ]);
}

/**
 * Verify password hash (wrapper for readability)
 */
function password_hash_verify($plain, $hash) {
    return password_verify($plain, $hash);
}
