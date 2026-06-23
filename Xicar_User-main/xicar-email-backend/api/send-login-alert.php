<?php
/**
 * XICAR Email Backend - Send Login Alert
 * 
 * Sends an email alert when a user logs in from a new/different device.
 * 
 * POST /api/send-login-alert.php
 * 
 * Headers:
 *   Content-Type: application/json
 *   x-api-key: <your-api-key>
 * 
 * Body (JSON):
 *   {
 *     "to": "user@email.com",
 *     "userName": "John Doe",
 *     "deviceName": "iPhone 15 Pro",
 *     "deviceModel": "iPhone",
 *     "osVersion": "iOS 17.2",
 *     "platform": "iOS"
 *   }
 * 
 * Response:
 *   { "success": true, "message": "Login alert sent" }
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

// Rate limiting: max 5 alerts per IP per 60 seconds
require_once __DIR__ . '/rate_limiter.php';
$limiter = new RateLimiter(5, 60);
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

$userName    = htmlspecialchars($input['userName'] ?? 'User');
$deviceName  = htmlspecialchars($input['deviceName'] ?? 'Unknown Device');
$deviceModel = htmlspecialchars($input['deviceModel'] ?? 'Unknown');
$osVersion   = htmlspecialchars($input['osVersion'] ?? 'Unknown');
$platform    = htmlspecialchars($input['platform'] ?? 'Unknown');
$loginTime   = date('F j, Y \a\t g:i A T');

// Send login alert email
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
    $mail->addAddress($email, $userName);

    // Email content
    $mail->isHTML(true);
    $mail->Subject = 'XICAR - New Login Detected on Your Account';
    $mail->CharSet = 'UTF-8';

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
                                <p style='margin: 8px 0 0; color: #8892b0; font-size: 14px;'>Security Alert</p>
                            </td>
                        </tr>

                        <!-- Alert Icon -->
                        <tr>
                            <td style='padding: 32px 24px 8px; text-align: center;'>
                                <div style='display: inline-block; background-color: #fef3c7; border-radius: 50%; padding: 16px; margin-bottom: 8px;'>
                                    <span style='font-size: 40px;'>🔔</span>
                                </div>
                            </td>
                        </tr>

                        <!-- Greeting -->
                        <tr>
                            <td style='padding: 8px 24px; text-align: center;'>
                                <p style='margin: 0; color: #333; font-size: 18px; font-weight: 600;'>New Login Detected</p>
                                <p style='margin: 8px 0 0; color: #666; font-size: 14px; line-height: 1.5;'>
                                    Hi <strong>{$userName}</strong>, your XICAR account was just signed in to from a new device.
                                </p>
                            </td>
                        </tr>

                        <!-- Device Details Card -->
                        <tr>
                            <td style='padding: 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #f8fafc; border-radius: 12px; border: 1px solid #e2e8f0;'>
                                    <tr>
                                        <td style='padding: 20px;'>
                                            <p style='margin: 0 0 16px; color: #1a1a2e; font-size: 15px; font-weight: 600;'>📱 Device Details</p>
                                            
                                            <table width='100%' cellpadding='0' cellspacing='0'>
                                                <tr>
                                                    <td style='padding: 8px 0; color: #666; font-size: 13px; width: 120px;'>Device</td>
                                                    <td style='padding: 8px 0; color: #333; font-size: 13px; font-weight: 500;'>{$deviceName}</td>
                                                </tr>
                                                <tr>
                                                    <td style='padding: 8px 0; color: #666; font-size: 13px; border-top: 1px solid #e2e8f0;'>Model</td>
                                                    <td style='padding: 8px 0; color: #333; font-size: 13px; font-weight: 500; border-top: 1px solid #e2e8f0;'>{$deviceModel}</td>
                                                </tr>
                                                <tr>
                                                    <td style='padding: 8px 0; color: #666; font-size: 13px; border-top: 1px solid #e2e8f0;'>Operating System</td>
                                                    <td style='padding: 8px 0; color: #333; font-size: 13px; font-weight: 500; border-top: 1px solid #e2e8f0;'>{$osVersion}</td>
                                                </tr>
                                                <tr>
                                                    <td style='padding: 8px 0; color: #666; font-size: 13px; border-top: 1px solid #e2e8f0;'>Platform</td>
                                                    <td style='padding: 8px 0; color: #333; font-size: 13px; font-weight: 500; border-top: 1px solid #e2e8f0;'>{$platform}</td>
                                                </tr>
                                                <tr>
                                                    <td style='padding: 8px 0; color: #666; font-size: 13px; border-top: 1px solid #e2e8f0;'>Time</td>
                                                    <td style='padding: 8px 0; color: #333; font-size: 13px; font-weight: 500; border-top: 1px solid #e2e8f0;'>{$loginTime}</td>
                                                </tr>
                                            </table>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>

                        <!-- Warning -->
                        <tr>
                            <td style='padding: 0 24px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #fef2f2; border-radius: 8px; border: 1px solid #fca5a5;'>
                                    <tr>
                                        <td style='padding: 12px 16px;'>
                                            <p style='margin: 0; color: #991b1b; font-size: 12px; line-height: 1.5;'>
                                                🚨 <strong>Wasn't you?</strong> If you didn't log in from this device, please change your password immediately to secure your account.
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
                                    This is an automated security alert from XICAR.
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
    $mail->AltBody = "XICAR - Security Alert: New Login Detected\n\n"
        . "Hi {$userName},\n\n"
        . "Your XICAR account was just signed in to from a new device.\n\n"
        . "Device Details:\n"
        . "  Device: {$deviceName}\n"
        . "  Model: {$deviceModel}\n"
        . "  OS: {$osVersion}\n"
        . "  Platform: {$platform}\n"
        . "  Time: {$loginTime}\n\n"
        . "If this wasn't you, please change your password immediately.\n\n"
        . "- XICAR Security Team";

    $mail->send();

    echo json_encode([
        'success' => true,
        'message' => 'Login alert sent successfully',
    ]);

} catch (Exception $e) {
    http_response_code(500);
    echo json_encode([
        'success' => false,
        'error'   => 'Failed to send login alert: ' . $mail->ErrorInfo,
    ]);
}
