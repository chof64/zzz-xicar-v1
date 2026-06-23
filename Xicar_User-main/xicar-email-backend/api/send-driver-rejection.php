<?php
/**
 * XICAR Email Backend - Send Driver Rejection Email
 *
 * POST /api/send-driver-rejection.php
 *
 * Headers:
 *   Content-Type: application/json
 *   x-api-key: <your-api-key>
 *
 * Body (JSON):
 *   {
 *     "to": "driver@email.com",
 *     "driverName": "Juan dela Cruz",
 *     "reason": "Incomplete documents submitted."   // optional
 *   }
 *
 * Response:
 *   { "success": true, "message": "Rejection email sent" }
 */

header('Content-Type: application/json');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, x-api-key');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    http_response_code(405);
    echo json_encode(['success' => false, 'error' => 'Method not allowed']);
    exit;
}

require_once __DIR__ . '/rate_limiter.php';
$limiter = new RateLimiter(10, 60);
$rateCheck = $limiter->check();
if (!$rateCheck['allowed']) {
    http_response_code(429);
    header('Retry-After: ' . $rateCheck['retryAfter']);
    echo json_encode(['success' => false, 'error' => 'Too many requests.']);
    exit;
}

$config = require __DIR__ . '/../config.php';

$apiKey = $_SERVER['HTTP_X_API_KEY'] ?? '';
if ($apiKey !== $config['api_key']) {
    http_response_code(401);
    echo json_encode(['success' => false, 'error' => 'Unauthorized']);
    exit;
}

$input = json_decode(file_get_contents('php://input'), true);
if (!$input) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Invalid JSON body']);
    exit;
}

if (empty($input['to'])) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Missing required field: to']);
    exit;
}

$email      = strtolower(trim($input['to']));
if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Invalid email address']);
    exit;
}

$driverName = htmlspecialchars($input['driverName'] ?? 'Driver');
$reason     = htmlspecialchars($input['reason'] ?? '');

$reasonBlock = $reason
    ? "<tr>
        <td style='padding:0 24px 24px;'>
            <table width='100%' cellpadding='0' cellspacing='0' style='background-color:#fef2f2;border-radius:12px;border:1px solid #fca5a5;'>
                <tr>
                    <td style='padding:20px;'>
                        <p style='margin:0 0 8px;color:#991b1b;font-size:14px;font-weight:600;'>📋 Reason for Rejection</p>
                        <p style='margin:0;color:#b91c1c;font-size:13px;line-height:1.6;'>{$reason}</p>
                    </td>
                </tr>
            </table>
        </td>
       </tr>"
    : '';

$reasonText = $reason ? "Reason: {$reason}\n\n" : '';

require_once __DIR__ . '/../phpmailer/autoload.php';
use PHPMailer\PHPMailer\PHPMailer;
use PHPMailer\PHPMailer\Exception;

try {
    $mail = new PHPMailer(true);
    $mail->isSMTP();
    $mail->Host       = $config['smtp_host'];
    $mail->SMTPAuth   = true;
    $mail->Username   = $config['smtp_username'];
    $mail->Password   = $config['smtp_password'];
    $mail->SMTPSecure = $config['smtp_secure'];
    $mail->Port       = $config['smtp_port'];

    $mail->setFrom($config['from_email'], $config['from_name']);
    $mail->addAddress($email, $driverName);

    $mail->isHTML(true);
    $mail->Subject = 'Update on Your Xicar Driver Application';
    $mail->CharSet = 'UTF-8';

    $mail->Body = "
    <!DOCTYPE html>
    <html>
    <head>
        <meta charset='UTF-8'>
        <meta name='viewport' content='width=device-width, initial-scale=1.0'>
    </head>
    <body style='margin:0;padding:0;background-color:#f5f5f5;font-family:-apple-system,BlinkMacSystemFont,\"Segoe UI\",Roboto,Arial,sans-serif;'>
        <table width='100%' cellpadding='0' cellspacing='0' style='background-color:#f5f5f5;padding:20px 0;'>
            <tr>
                <td align='center'>
                    <table width='500' cellpadding='0' cellspacing='0' style='background-color:#ffffff;border-radius:12px;overflow:hidden;box-shadow:0 2px 8px rgba(0,0,0,0.08);'>

                        <!-- Header -->
                        <tr>
                            <td style='background:linear-gradient(135deg,#1a1a2e 0%,#16213e 100%);padding:32px 24px;text-align:center;'>
                                <h1 style='margin:0;color:#ffffff;font-size:28px;font-weight:700;letter-spacing:2px;'>XICAR</h1>
                                <p style='margin:8px 0 0;color:#8892b0;font-size:14px;'>Driver Portal</p>
                            </td>
                        </tr>

                        <!-- Icon -->
                        <tr>
                            <td style='padding:32px 24px 8px;text-align:center;'>
                                <span style='font-size:56px;'>📋</span>
                            </td>
                        </tr>

                        <!-- Greeting -->
                        <tr>
                            <td style='padding:8px 32px 24px;text-align:center;'>
                                <p style='margin:0;color:#1a1a2e;font-size:20px;font-weight:700;'>Application Update</p>
                                <p style='margin:12px 0 0;color:#555;font-size:15px;line-height:1.6;'>
                                    Hi <strong>{$driverName}</strong>, thank you for applying to be a Xicar driver.
                                    After reviewing your application, we are unable to approve it at this time.
                                </p>
                            </td>
                        </tr>

                        <!-- Reason block (only if reason provided) -->
                        {$reasonBlock}

                        <!-- Reapply info -->
                        <tr>
                            <td style='padding:0 24px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color:#eff6ff;border-radius:12px;border:1px solid #bfdbfe;'>
                                    <tr>
                                        <td style='padding:20px;'>
                                            <p style='margin:0 0 8px;color:#1e40af;font-size:14px;font-weight:600;'>💡 What you can do</p>
                                            <p style='margin:0;color:#1d4ed8;font-size:13px;line-height:1.6;'>
                                                Please address the concerns above and resubmit your application through the Xicar Driver app.
                                                Our team will review your updated application as soon as possible.
                                            </p>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>

                        <!-- Footer -->
                        <tr>
                            <td style='padding:16px 24px;background-color:#f8fafc;border-top:1px solid #e2e8f0;text-align:center;'>
                                <p style='margin:0;color:#999;font-size:11px;'>This is an automated message from XICAR Admin System.</p>
                                <p style='margin:6px 0 0;color:#bbb;font-size:10px;'>&copy; " . date('Y') . " XICAR. All rights reserved.</p>
                            </td>
                        </tr>

                    </table>
                </td>
            </tr>
        </table>
    </body>
    </html>";

    $mail->AltBody = "Hi {$driverName},\n\n"
        . "Thank you for applying to become a Xicar driver.\n"
        . "After reviewing your application, we are unable to approve it at this time.\n\n"
        . $reasonText
        . "Please address the concerns and resubmit through the Xicar Driver app.\n\n"
        . "- The XICAR Team";

    $mail->send();

    echo json_encode(['success' => true, 'message' => 'Rejection email sent']);

} catch (Exception $e) {
    http_response_code(500);
    echo json_encode(['success' => false, 'error' => 'Email failed: ' . $mail->ErrorInfo]);
}
