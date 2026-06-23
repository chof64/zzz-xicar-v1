<?php
/**
 * XICAR Email Backend - Send OTP via Email
 * 
 * POST /api/send-otp.php
 * 
 * Headers:
 *   Content-Type: application/json
 *   x-api-key: <your-api-key>
 * 
 * Body (JSON):
 *   {
 *     "to": "user@email.com",
 *     "userName": "John Doe"    (optional)
 *   }
 * 
 * Response:
 *   { "success": true, "message": "OTP sent", "expiresIn": 300 }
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

// Rate limiting: max 3 OTP sends per IP per 60 seconds
require_once __DIR__ . '/rate_limiter.php';
$limiter = new RateLimiter(3, 60);
$rateCheck = $limiter->check();

if (!$rateCheck['allowed']) {
    http_response_code(429);
    header('Retry-After: ' . $rateCheck['retryAfter']);
    echo json_encode([
        'success' => false,
        'error' => 'Too many requests. Try again in ' . $rateCheck['retryAfter'] . ' seconds.',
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
if (empty($input['to'])) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Missing required field: to (email address)']);
    exit;
}

$email = strtolower(trim($input['to']));
if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Invalid email address']);
    exit;
}

// Generate 6-digit OTP
$otp = str_pad(random_int(100000, 999999), 6, '0', STR_PAD_LEFT);
$expiresAt = time() + 300; // 5 minutes

// Store OTP (file-based, keyed by email hash)
$otpStorageDir = sys_get_temp_dir() . '/xicar_otp';
if (!is_dir($otpStorageDir)) {
    @mkdir($otpStorageDir, 0755, true);
}

$otpFile = $otpStorageDir . '/' . md5($email) . '.json';
$otpData = [
    'code'       => password_hash($otp, PASSWORD_DEFAULT), // Store hashed
    'email'      => $email,
    'expiresAt'  => $expiresAt,
    'attempts'   => 0,
    'createdAt'  => time(),
];
file_put_contents($otpFile, json_encode($otpData));

// Send OTP email
require_once __DIR__ . '/../phpmailer/autoload.php';

use PHPMailer\PHPMailer\PHPMailer;
use PHPMailer\PHPMailer\SMTP;
use PHPMailer\PHPMailer\Exception;

try {
    $mail = new PHPMailer(true);

    // SMTP settings
    $mail->isSMTP();
    $mail->Host       = $config['smtp_host'];
    $mail->SMTPAuth   = true;
    $mail->Username   = $config['smtp_username'];
    $mail->Password   = $config['smtp_password'];
    $mail->SMTPSecure = $config['smtp_secure'];
    $mail->Port       = $config['smtp_port'];

    // Sender / Recipient
    $mail->setFrom($config['from_email'], $config['from_name']);
    $mail->addAddress($email, $input['userName'] ?? '');

    // Email content
    $mail->isHTML(true);
    $mail->Subject = 'XICAR - Your Verification Code';
    $mail->CharSet = 'UTF-8';

    $userName = htmlspecialchars($input['userName'] ?? 'User');

    // HTML body
    $mail->Body = "
    <!DOCTYPE html>
    <html>
    <head>
        <meta charset='UTF-8'>
        <meta name='viewport' content='width=device-width, initial-scale=1.0'>
    </head>
    <body style='margin: 0; padding: 0; background-color: #f5f5f5; font-family: -apple-system, BlinkMacSystemFont, \"Segoe UI\", Roboto, Arial, sans-serif;'>
        <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #f5f5f5; padding: 20px 0;'>
            <tr>
                <td align='center'>
                    <table width='500' cellpadding='0' cellspacing='0' style='background-color: #ffffff; border-radius: 12px; overflow: hidden; box-shadow: 0 2px 8px rgba(0,0,0,0.08);'>
                        
                        <!-- Header -->
                        <tr>
                            <td style='background: linear-gradient(135deg, #1a1a2e 0%, #16213e 100%); padding: 32px 24px; text-align: center;'>
                                <h1 style='margin: 0; color: #ffffff; font-size: 28px; font-weight: 700; letter-spacing: 2px;'>XICAR</h1>
                                <p style='margin: 8px 0 0; color: #8892b0; font-size: 14px;'>Email Verification</p>
                            </td>
                        </tr>

                        <!-- Security Icon -->
                        <tr>
                            <td style='padding: 32px 24px 8px; text-align: center;'>
                                <div style='display: inline-block; background-color: #e8f4fd; border-radius: 50%; padding: 16px; margin-bottom: 8px;'>
                                    <span style='font-size: 40px;'>🔐</span>
                                </div>
                            </td>
                        </tr>

                        <!-- Greeting -->
                        <tr>
                            <td style='padding: 8px 24px; text-align: center;'>
                                <p style='margin: 0; color: #333; font-size: 16px;'>Hi <strong>{$userName}</strong>,</p>
                                <p style='margin: 8px 0 0; color: #666; font-size: 14px; line-height: 1.5;'>
                                    Use the verification code below to complete your identity verification on XICAR.
                                </p>
                            </td>
                        </tr>

                        <!-- OTP Code -->
                        <tr>
                            <td style='padding: 24px; text-align: center;'>
                                <div style='display: inline-block; background-color: #f0f7ff; border: 2px dashed #3b82f6; border-radius: 12px; padding: 20px 40px;'>
                                    <p style='margin: 0 0 4px; color: #999; font-size: 12px; text-transform: uppercase; letter-spacing: 2px;'>Your Code</p>
                                    <p style='margin: 0; color: #1a1a2e; font-size: 36px; font-weight: 700; letter-spacing: 8px; font-family: monospace;'>{$otp}</p>
                                </div>
                            </td>
                        </tr>

                        <!-- Expiry Notice -->
                        <tr>
                            <td style='padding: 0 24px 24px; text-align: center;'>
                                <p style='margin: 0; color: #ef4444; font-size: 13px; font-weight: 500;'>
                                    ⏱ This code expires in 5 minutes
                                </p>
                            </td>
                        </tr>

                        <!-- Warning -->
                        <tr>
                            <td style='padding: 0 24px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #fef3c7; border-radius: 8px; border: 1px solid #f59e0b;'>
                                    <tr>
                                        <td style='padding: 12px 16px;'>
                                            <p style='margin: 0; color: #92400e; font-size: 12px; line-height: 1.5;'>
                                                ⚠️ <strong>Never share this code with anyone.</strong> XICAR will never ask for your verification code via call or message.
                                            </p>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>

                        <!-- Footer -->
                        <tr>
                            <td style='padding: 16px 24px; background-color: #f8fafc; border-top: 1px solid #e2e8f0; text-align: center;'>
                                <p style='margin: 0; color: #999; font-size: 11px;'>
                                    If you didn't request this code, you can safely ignore this email.
                                </p>
                                <p style='margin: 8px 0 0; color: #bbb; font-size: 10px;'>
                                    &copy; " . date('Y') . " XICAR. All rights reserved.
                                </p>
                            </td>
                        </tr>

                    </table>
                </td>
            </tr>
        </table>
    </body>
    </html>";

    // Plain text fallback
    $mail->AltBody = "XICAR - Email Verification\n\n"
        . "Hi {$userName},\n\n"
        . "Your verification code is: {$otp}\n\n"
        . "This code expires in 5 minutes.\n\n"
        . "Never share this code with anyone. XICAR will never ask for your verification code.\n\n"
        . "If you didn't request this code, please ignore this email.\n\n"
        . "- XICAR Team";

    $mail->send();

    echo json_encode([
        'success'   => true,
        'message'   => 'OTP sent successfully',
        'expiresIn' => 300,
    ]);

} catch (Exception $e) {
    // Clean up OTP file on mail failure
    @unlink($otpFile);

    http_response_code(500);
    echo json_encode([
        'success' => false,
        'error'   => 'Failed to send OTP email: ' . $mail->ErrorInfo,
    ]);
}
