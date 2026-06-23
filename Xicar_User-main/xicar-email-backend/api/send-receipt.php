<?php
/**
 * XICAR Email Backend - Send E-Receipt
 * 
 * POST /api/send-receipt.php
 * 
 * Headers:
 *   Content-Type: application/json
 *   x-api-key: <your-api-key>
 * 
 * Body (JSON):
 *   {
 *     "to": "rider@email.com",
 *     "riderName": "John Doe",
 *     "bookingId": "abc123",
 *     "pickupLocation": "SM Mall, Cebu",
 *     "destination": "Ayala Center, Cebu",
 *     "driverName": "Juan Cruz",
 *     "vehicleModel": "Toyota Vios",
 *     "plateNumber": "ABC 1234",
 *     "fare": 150.00,
 *     "tip": 20.00,
 *     "totalAmount": 170.00,
 *     "paymentMethod": "GCash",
 *     "completedAt": "2026-02-12 14:30",
 *     "distance": "5.2 km",
 *     "duration": "15 min"
 *   }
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

// Rate limiting: max 5 emails per IP per 60 seconds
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
$required = ['to', 'bookingId', 'pickupLocation', 'destination', 'fare', 'totalAmount'];
foreach ($required as $field) {
    if (empty($input[$field])) {
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => "Missing required field: $field"]);
        exit;
    }
}

// Load PHPMailer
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
    $mail->addAddress($input['to'], $input['riderName'] ?? $input['driverName'] ?? '');

    // Determine receipt type (user or driver)
    $receiptType = $input['type'] ?? 'user';

    // Email content
    $mail->isHTML(true);
    if ($receiptType === 'driver') {
        $mail->Subject = 'XICAR Driver Earnings Receipt - ' . $input['bookingId'];
        $mail->Body = buildDriverReceiptHtml($input);
        $mail->AltBody = buildDriverReceiptText($input);
    } else {
        $mail->Subject = 'XICAR Ride Receipt - ' . $input['bookingId'];
        $mail->Body = buildReceiptHtml($input);
        $mail->AltBody = buildReceiptText($input);
    }
    $mail->CharSet = 'UTF-8';

    $mail->send();

    echo json_encode([
        'success' => true,
        'message' => 'Receipt sent successfully',
        'to' => $input['to'],
    ]);

} catch (Exception $e) {
    http_response_code(500);
    echo json_encode([
        'success' => false,
        'error' => 'Failed to send email: ' . $mail->ErrorInfo,
    ]);
}

// ============================================================
// HTML Email Template
// ============================================================
function buildReceiptHtml($data) {
    $riderName      = htmlspecialchars($data['riderName'] ?? 'Rider');
    $bookingId      = htmlspecialchars($data['bookingId']);
    $pickup         = htmlspecialchars($data['pickupLocation']);
    $destination    = htmlspecialchars($data['destination']);
    $driverName     = htmlspecialchars($data['driverName'] ?? 'N/A');
    $vehicle        = htmlspecialchars($data['vehicleModel'] ?? 'N/A');
    $plate          = htmlspecialchars($data['plateNumber'] ?? 'N/A');
    $bodyNumber     = htmlspecialchars($data['bodyNumber'] ?? '');
    $fare           = number_format((float)$data['fare'], 0);
    $tip            = number_format((float)($data['tip'] ?? 0), 0);
    $total          = number_format((float)$data['totalAmount'], 0);
    $payment        = htmlspecialchars($data['paymentMethod'] ?? 'Cash');
    $completedAt    = htmlspecialchars($data['completedAt'] ?? date('Y-m-d H:i'));
    $distance       = htmlspecialchars($data['distance'] ?? 'N/A');
    $duration       = htmlspecialchars($data['duration'] ?? 'N/A');
    $hasTip         = (float)($data['tip'] ?? 0) > 0;

    // Fare breakdown details
    $baseFare       = number_format((float)($data['baseFare'] ?? 0), 0);
    $distanceCharge = number_format((float)($data['distanceCharge'] ?? 0), 0);
    $timeCharge     = number_format((float)($data['timeCharge'] ?? 0), 0);
    $commissionFee  = number_format((float)($data['commissionFee'] ?? 0), 0);
    $tollFee        = (float)($data['tollFee'] ?? 0);
    $hasBreakdown   = isset($data['baseFare']) && (float)$data['baseFare'] > 0;
    $hasToll        = $tollFee > 0;
    $tollFeeFormatted = number_format($tollFee, 0);

    // Discounts (voucher + rebate points). Passed in by the user app so the
    // receipt can show the passenger exactly what they saved and what was
    // actually charged to their selected payment method.
    $voucherDiscountRaw = (float)($data['voucherDiscount'] ?? 0);
    $pointsDiscountRaw  = (float)($data['pointsDiscount'] ?? 0);
    $voucherDiscount    = number_format($voucherDiscountRaw, 0);
    $pointsDiscount     = number_format($pointsDiscountRaw, 0);
    $totalDiscountRaw   = $voucherDiscountRaw + $pointsDiscountRaw;
    $totalDiscount      = number_format($totalDiscountRaw, 0);
    $hasVoucher         = $voucherDiscountRaw > 0;
    $hasPoints          = $pointsDiscountRaw > 0;
    $hasDiscount        = $totalDiscountRaw > 0;

    // What the passenger actually paid. Prefer explicit `amountDue` from the
    // app; otherwise compute (totalAmount - discounts), clamped to >= 0.
    $amountDueRaw   = isset($data['amountDue'])
        ? (float)$data['amountDue']
        : max(0.0, (float)$data['totalAmount'] - $totalDiscountRaw);
    $amountDue      = number_format($amountDueRaw, 0);
    $voucherTitle   = htmlspecialchars($data['voucherTitle'] ?? 'Voucher');

    $tipRow = '';
    if ($hasTip) {
        $tipRow = "
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Tip</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$tip}</td>
        </tr>";
    }

    // Discount rows (voucher + rebate points). Each row is shown only if the
    // passenger actually used that benefit on the booking.
    $discountRows = '';
    if ($hasVoucher) {
        $discountRows .= "
        <tr>
            <td style='padding: 8px 16px; color: #166534; font-size: 14px;'>🎟️ Voucher ({$voucherTitle})</td>
            <td style='padding: 8px 16px; text-align: right; color: #166534; font-size: 14px; font-weight: 600;'>-₱{$voucherDiscount}</td>
        </tr>";
    }
    if ($hasPoints) {
        $discountRows .= "
        <tr>
            <td style='padding: 8px 16px; color: #166534; font-size: 14px;'>⭐ Rebate Points</td>
            <td style='padding: 8px 16px; text-align: right; color: #166534; font-size: 14px; font-weight: 600;'>-₱{$pointsDiscount}</td>
        </tr>";
    }

    // Subtotal row appears only when we have line items below it (discounts
    // and/or tip), so the breakdown reads naturally.
    $subtotalRow = '';
    if ($hasDiscount || $hasTip) {
        $subtotalRow = "
        <tr>
            <td style='padding: 10px 16px 6px; color: #666; font-size: 13px; border-top: 1px dashed #e2e8f0;'>Subtotal</td>
            <td style='padding: 10px 16px 6px; text-align: right; color: #333; font-size: 13px; border-top: 1px dashed #e2e8f0;'>₱{$total}</td>
        </tr>";
    }

    // Build detailed breakdown rows or fallback to single ride fare
    $fareRows = '';
    if ($hasBreakdown) {
        $fareRows = "
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Base Fare</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$baseFare}</td>
        </tr>
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Distance ({$distance})</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$distanceCharge}</td>
        </tr>
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Time ({$duration})</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$timeCharge}</td>
        </tr>";
        if ($hasToll) {
            $fareRows .= "
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Toll Fee</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$tollFeeFormatted}</td>
        </tr>";
        }
    } else {
        $fareRows = "
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Ride Fare</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$fare}</td>
        </tr>";
    }

    return "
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
                    <table width='600' cellpadding='0' cellspacing='0' style='background-color: #ffffff; border-radius: 12px; overflow: hidden; box-shadow: 0 2px 8px rgba(0,0,0,0.08);'>
                        
                        <!-- Header -->
                        <tr>
                            <td style='background: linear-gradient(135deg, #1a1a2e 0%, #16213e 100%); padding: 32px 24px; text-align: center;'>
                                <h1 style='margin: 0; color: #ffffff; font-size: 28px; font-weight: 700; letter-spacing: 2px;'>XICAR</h1>
                                <p style='margin: 8px 0 0; color: #8892b0; font-size: 14px;'>E-Receipt</p>
                            </td>
                        </tr>
                        
                        <!-- Success Banner -->
                        <tr>
                            <td style='padding: 24px; text-align: center; background-color: #f0fdf4;'>
                                <div style='display: inline-block; background-color: #dcfce7; border-radius: 50%; padding: 12px; margin-bottom: 8px;'>
                                    <span style='font-size: 32px;'>✅</span>
                                </div>
                                <h2 style='margin: 8px 0 4px; color: #166534; font-size: 20px;'>Ride Completed</h2>
                                <p style='margin: 0; color: #666; font-size: 13px;'>{$completedAt}</p>
                            </td>
                        </tr>
                        
                        <!-- Greeting -->
                        <tr>
                            <td style='padding: 20px 24px 8px;'>
                                <p style='margin: 0; color: #333; font-size: 15px;'>Hi <strong>{$riderName}</strong>, thanks for riding with XICAR!</p>
                            </td>
                        </tr>
                        
                        <!-- Route -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #f8fafc; border-radius: 10px; border: 1px solid #e2e8f0;'>
                                    <tr>
                                        <td style='padding: 16px;'>
                                            <table width='100%' cellpadding='0' cellspacing='0'>
                                                <tr>
                                                    <td width='24' valign='top'>
                                                        <span style='font-size: 16px;'>🟢</span>
                                                    </td>
                                                    <td style='padding-left: 8px;'>
                                                        <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase; letter-spacing: 1px;'>Pickup</p>
                                                        <p style='margin: 4px 0 0; color: #333; font-size: 14px; font-weight: 500;'>{$pickup}</p>
                                                    </td>
                                                </tr>
                                                <tr>
                                                    <td width='24' style='padding: 4px 0;'>
                                                        <span style='color: #ccc; font-size: 12px;'>┃</span>
                                                    </td>
                                                    <td></td>
                                                </tr>
                                                <tr>
                                                    <td width='24' valign='top'>
                                                        <span style='font-size: 16px;'>🔴</span>
                                                    </td>
                                                    <td style='padding-left: 8px;'>
                                                        <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase; letter-spacing: 1px;'>Drop-off</p>
                                                        <p style='margin: 4px 0 0; color: #333; font-size: 14px; font-weight: 500;'>{$destination}</p>
                                                    </td>
                                                </tr>
                                            </table>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Trip Details -->
                        <tr>
                            <td style='padding: 8px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0'>
                                    <tr>
                                        <td width='50%' style='padding: 8px; text-align: center; background-color: #f8fafc; border-radius: 8px;'>
                                            <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase;'>Distance</p>
                                            <p style='margin: 4px 0 0; color: #333; font-size: 16px; font-weight: 600;'>{$distance}</p>
                                        </td>
                                        <td width='8'></td>
                                        <td width='50%' style='padding: 8px; text-align: center; background-color: #f8fafc; border-radius: 8px;'>
                                            <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase;'>Duration</p>
                                            <p style='margin: 4px 0 0; color: #333; font-size: 16px; font-weight: 600;'>{$duration}</p>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Driver Info -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #f8fafc; border-radius: 10px; border: 1px solid #e2e8f0;'>
                                    <tr>
                                        <td style='padding: 14px 16px;'>
                                            <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase; letter-spacing: 1px;'>Your Driver</p>
                                            <p style='margin: 6px 0 2px; color: #333; font-size: 15px; font-weight: 600;'>{$driverName}</p>
                                            <p style='margin: 0; color: #666; font-size: 13px;'>{$vehicle} &bull; {$plate}</p>" . ($bodyNumber ? "
                                            <p style='margin: 4px 0 0; color: #888; font-size: 12px;'>Body No. {$bodyNumber}</p>" : '') . "
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Fare Breakdown -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='border-radius: 10px; border: 1px solid #e2e8f0; overflow: hidden;'>
                                    <tr>
                                        <td colspan='2' style='padding: 14px 16px; background-color: #f8fafc; border-bottom: 1px solid #e2e8f0;'>
                                            <strong style='color: #333; font-size: 14px;'>Fare Breakdown</strong>
                                        </td>
                                    </tr>
                                    {$fareRows}
                                    {$subtotalRow}
                                    {$discountRows}
                                    {$tipRow}
                                    <tr>
                                        <td colspan='2' style='padding: 0 16px;'><hr style='border: none; border-top: 1px solid #e2e8f0;'></td>
                                    </tr>
                                    <tr>
                                        <td style='padding: 12px 16px; color: #333; font-size: 16px; font-weight: 700;'>Amount Paid</td>
                                        <td style='padding: 12px 16px; text-align: right; color: #166534; font-size: 18px; font-weight: 700;'>₱{$amountDue}</td>
                                    </tr>" . ($hasDiscount ? "
                                    <tr>
                                        <td colspan='2' style='padding: 4px 16px 8px;'>
                                            <span style='background-color: #dcfce7; padding: 4px 10px; border-radius: 12px; font-size: 11px; color: #166534; font-weight: 600;'>🎉 You saved ₱{$totalDiscount} on this trip!</span>
                                        </td>
                                    </tr>" : "") . "
                                    <tr>
                                        <td colspan='2' style='padding: 4px 16px 14px;'>
                                            <span style='background-color: #f0f0f0; padding: 4px 10px; border-radius: 12px; font-size: 12px; color: #666;'>Paid via {$payment}</span>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Booking ID -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <p style='margin: 0; color: #999; font-size: 12px; text-align: center;'>Booking ID: <span style='color: #666; font-family: monospace;'>{$bookingId}</span></p>
                            </td>
                        </tr>
                        
                        <!-- Footer -->
                        <tr>
                            <td style='padding: 24px; text-align: center; background-color: #f8fafc; border-top: 1px solid #e2e8f0;'>
                                <p style='margin: 0 0 4px; color: #333; font-size: 14px; font-weight: 600;'>XICAR</p>
                                <p style='margin: 0; color: #999; font-size: 12px;'>Your Trusted Ride</p>
                                <p style='margin: 12px 0 0; color: #bbb; font-size: 11px;'>This is an automated email. Please do not reply.</p>
                            </td>
                        </tr>
                        
                    </table>
                </td>
            </tr>
        </table>
    </body>
    </html>";
}

// ============================================================
// Plain Text Fallback
// ============================================================
function buildReceiptText($data) {
    $riderName   = $data['riderName'] ?? 'Rider';
    $bookingId   = $data['bookingId'];
    $pickup      = $data['pickupLocation'];
    $destination = $data['destination'];
    $driverName  = $data['driverName'] ?? 'N/A';
    $vehicle     = $data['vehicleModel'] ?? 'N/A';
    $plate       = $data['plateNumber'] ?? 'N/A';
    $fare        = number_format((float)$data['fare'], 0);
    $tip         = number_format((float)($data['tip'] ?? 0), 0);
    $total       = number_format((float)$data['totalAmount'], 0);
    $payment     = $data['paymentMethod'] ?? 'Cash';
    $completedAt = $data['completedAt'] ?? date('Y-m-d H:i');
    $distance    = $data['distance'] ?? 'N/A';
    $duration    = $data['duration'] ?? 'N/A';

    $text = "XICAR - E-Receipt\n";
    $text .= "================================\n\n";
    $text .= "Hi {$riderName}, thanks for riding with XICAR!\n\n";
    $text .= "RIDE DETAILS\n";
    $text .= "------------\n";
    $text .= "Pickup:      {$pickup}\n";
    $text .= "Drop-off:    {$destination}\n";
    $text .= "Distance:    {$distance}\n";
    $text .= "Duration:    {$duration}\n";
    $text .= "Completed:   {$completedAt}\n\n";
    $text .= "DRIVER\n";
    $text .= "------\n";
    $text .= "{$driverName}\n";
    $text .= "{$vehicle} ({$plate})\n";
    if (!empty($data['bodyNumber'])) {
        $text .= "Body No. {$data['bodyNumber']}\n";
    }
    $text .= "\n";
    $text .= "FARE BREAKDOWN\n";
    $text .= "--------------\n";
    $hasBreakdown = isset($data['baseFare']) && (float)$data['baseFare'] > 0;
    if ($hasBreakdown) {
        $baseFare       = number_format((float)$data['baseFare'], 0);
        $distanceCharge = number_format((float)($data['distanceCharge'] ?? 0), 0);
        $timeCharge     = number_format((float)($data['timeCharge'] ?? 0), 0);
        $commissionFee  = number_format((float)($data['commissionFee'] ?? 0), 0);
        $tollFee        = (float)($data['tollFee'] ?? 0);
        $text .= "Base Fare:       PHP {$baseFare}\n";
        $text .= "Distance ({$distance}): PHP {$distanceCharge}\n";
        $text .= "Time ({$duration}):     PHP {$timeCharge}\n";
        if ($tollFee > 0) {
            $text .= "Toll Fee:        PHP " . number_format($tollFee, 0) . "\n";
        }
    } else {
        $text .= "Ride Fare:   PHP {$fare}\n";
    }
    if ((float)($data['tip'] ?? 0) > 0) {
        $text .= "Tip:         PHP {$tip}\n";
    }
    $text .= "Total:       PHP {$total}\n";

    // Discounts (voucher + rebate points) if any
    $voucherDiscountRaw = (float)($data['voucherDiscount'] ?? 0);
    $pointsDiscountRaw  = (float)($data['pointsDiscount'] ?? 0);
    $totalDiscountRaw   = $voucherDiscountRaw + $pointsDiscountRaw;
    if ($voucherDiscountRaw > 0) {
        $text .= "Voucher:    -PHP " . number_format($voucherDiscountRaw, 0) . "\n";
    }
    if ($pointsDiscountRaw > 0) {
        $text .= "Points:     -PHP " . number_format($pointsDiscountRaw, 0) . "\n";
    }
    if ($totalDiscountRaw > 0) {
        $amountDueRaw = isset($data['amountDue'])
            ? (float)$data['amountDue']
            : max(0.0, (float)$data['totalAmount'] - $totalDiscountRaw);
        $text .= "------------\n";
        $text .= "Amount Paid: PHP " . number_format($amountDueRaw, 0) . "\n";
        $text .= "(You saved PHP " . number_format($totalDiscountRaw, 0) . "!)\n";
    }
    $text .= "Paid via:    {$payment}\n\n";
    $text .= "Booking ID: {$bookingId}\n\n";
    $text .= "================================\n";
    $text .= "XICAR - Your Trusted Ride\n";
    $text .= "This is an automated email.\n";

    return $text;
}

// ============================================================
// DRIVER Receipt - HTML Email Template
// ============================================================
function buildDriverReceiptHtml($data) {
    $driverName     = htmlspecialchars($data['driverName'] ?? 'Driver');
    $bookingId      = htmlspecialchars($data['bookingId']);
    $pickup         = htmlspecialchars($data['pickupLocation']);
    $destination    = htmlspecialchars($data['destination']);
    $passengerName  = htmlspecialchars($data['passengerName'] ?? 'Passenger');
    $vehicle        = htmlspecialchars($data['vehicleModel'] ?? 'N/A');
    $plate          = htmlspecialchars($data['plateNumber'] ?? 'N/A');
    $bodyNumber     = htmlspecialchars($data['bodyNumber'] ?? '');
    $fare           = number_format((float)$data['fare'], 0);
    $tip            = number_format((float)($data['tip'] ?? 0), 0);
    $total          = number_format((float)$data['totalAmount'], 0);
    $payment        = htmlspecialchars($data['paymentMethod'] ?? 'Cash');
    $completedAt    = htmlspecialchars($data['completedAt'] ?? date('Y-m-d H:i'));
    $distance       = htmlspecialchars($data['distance'] ?? 'N/A');
    $duration       = htmlspecialchars($data['duration'] ?? 'N/A');
    $hasTip         = (float)($data['tip'] ?? 0) > 0;

    // Commission & earnings
    $commissionFee  = number_format((float)($data['commissionFee'] ?? 0), 0);
    // $commissionRate = htmlspecialchars($data['commissionRate'] ?? '10%');
    $netEarnings    = number_format((float)($data['netEarnings'] ?? 0), 0);
    $walletChange   = number_format((float)($data['walletChange'] ?? 0), 0);
    $newBalance     = number_format((float)($data['newBalance'] ?? 0), 0);

    // Fare breakdown details
    $baseFare       = number_format((float)($data['baseFare'] ?? 0), 0);
    $distanceCharge = number_format((float)($data['distanceCharge'] ?? 0), 0);
    $timeCharge     = number_format((float)($data['timeCharge'] ?? 0), 0);
    $tollFee        = (float)($data['tollFee'] ?? 0);
    $hasBreakdown   = isset($data['baseFare']) && (float)$data['baseFare'] > 0;
    $hasToll        = $tollFee > 0;
    $tollFeeFormatted = number_format($tollFee, 0);

    // Passenger discounts (voucher + rebate points). For driver receipts the
    // platform absorbs these so the driver still earns on the original fare —
    // we surface them here purely for transparency so drivers can see why the
    // passenger paid less than the trip total.
    $voucherDiscountRaw = (float)($data['voucherDiscount'] ?? 0);
    $pointsDiscountRaw  = (float)($data['pointsDiscount'] ?? 0);
    $voucherDiscount    = number_format($voucherDiscountRaw, 0);
    $pointsDiscount     = number_format($pointsDiscountRaw, 0);
    $totalDiscountRaw   = $voucherDiscountRaw + $pointsDiscountRaw;
    $totalDiscount      = number_format($totalDiscountRaw, 0);
    $hasDriverDiscount  = $totalDiscountRaw > 0;
    $passengerPaidRaw   = isset($data['amountDue'])
        ? (float)$data['amountDue']
        : max(0.0, (float)$data['totalAmount'] - $totalDiscountRaw);
    $passengerPaid      = number_format($passengerPaidRaw, 0);

    $tipRow = '';
    if ($hasTip) {
        $tipRow = "
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Tip from Passenger</td>
            <td style='padding: 8px 16px; text-align: right; color: #166534; font-size: 14px; font-weight: 600;'>+₱{$tip}</td>
        </tr>";
    }

    // Build fare breakdown rows
    $fareRows = '';
    if ($hasBreakdown) {
        $fareRows = "
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Base Fare</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$baseFare}</td>
        </tr>
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Distance ({$distance})</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$distanceCharge}</td>
        </tr>
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Time ({$duration})</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$timeCharge}</td>
        </tr>";
        if ($hasToll) {
            $fareRows .= "
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Toll Fee</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$tollFeeFormatted}</td>
        </tr>";
        }
    } else {
        $fareRows = "
        <tr>
            <td style='padding: 8px 16px; color: #666; font-size: 14px;'>Ride Fare</td>
            <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$fare}</td>
        </tr>";
    }

    return "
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
                    <table width='600' cellpadding='0' cellspacing='0' style='background-color: #ffffff; border-radius: 12px; overflow: hidden; box-shadow: 0 2px 8px rgba(0,0,0,0.08);'>
                        
                        <!-- Header -->
                        <tr>
                            <td style='background: linear-gradient(135deg, #0f3460 0%, #16213e 100%); padding: 32px 24px; text-align: center;'>
                                <h1 style='margin: 0; color: #ffffff; font-size: 28px; font-weight: 700; letter-spacing: 2px;'>XICAR</h1>
                                <p style='margin: 8px 0 0; color: #a8b2d1; font-size: 14px;'>Driver Earnings Receipt</p>
                            </td>
                        </tr>
                        
                        <!-- Success Banner -->
                        <tr>
                            <td style='padding: 24px; text-align: center; background-color: #f0fdf4;'>
                                <div style='display: inline-block; background-color: #dcfce7; border-radius: 50%; padding: 12px; margin-bottom: 8px;'>
                                    <span style='font-size: 32px;'>💰</span>
                                </div>
                                <h2 style='margin: 8px 0 4px; color: #166534; font-size: 20px;'>Trip Completed!</h2>
                                <p style='margin: 0; color: #666; font-size: 13px;'>{$completedAt}</p>
                            </td>
                        </tr>
                        
                        <!-- Greeting -->
                        <tr>
                            <td style='padding: 20px 24px 8px;'>
                                <p style='margin: 0; color: #333; font-size: 15px;'>Hi <strong>{$driverName}</strong>, here's your earnings summary for this trip.</p>
                            </td>
                        </tr>
                        
                        <!-- Route -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #f8fafc; border-radius: 10px; border: 1px solid #e2e8f0;'>
                                    <tr>
                                        <td style='padding: 16px;'>
                                            <table width='100%' cellpadding='0' cellspacing='0'>
                                                <tr>
                                                    <td width='24' valign='top'>
                                                        <span style='font-size: 16px;'>🟢</span>
                                                    </td>
                                                    <td style='padding-left: 8px;'>
                                                        <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase; letter-spacing: 1px;'>Pickup</p>
                                                        <p style='margin: 4px 0 0; color: #333; font-size: 14px; font-weight: 500;'>{$pickup}</p>
                                                    </td>
                                                </tr>
                                                <tr>
                                                    <td width='24' style='padding: 4px 0;'>
                                                        <span style='color: #ccc; font-size: 12px;'>┃</span>
                                                    </td>
                                                    <td></td>
                                                </tr>
                                                <tr>
                                                    <td width='24' valign='top'>
                                                        <span style='font-size: 16px;'>🔴</span>
                                                    </td>
                                                    <td style='padding-left: 8px;'>
                                                        <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase; letter-spacing: 1px;'>Drop-off</p>
                                                        <p style='margin: 4px 0 0; color: #333; font-size: 14px; font-weight: 500;'>{$destination}</p>
                                                    </td>
                                                </tr>
                                            </table>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Trip Details -->
                        <tr>
                            <td style='padding: 8px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0'>
                                    <tr>
                                        <td width='50%' style='padding: 8px; text-align: center; background-color: #f8fafc; border-radius: 8px;'>
                                            <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase;'>Distance</p>
                                            <p style='margin: 4px 0 0; color: #333; font-size: 16px; font-weight: 600;'>{$distance}</p>
                                        </td>
                                        <td width='8'></td>
                                        <td width='50%' style='padding: 8px; text-align: center; background-color: #f8fafc; border-radius: 8px;'>
                                            <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase;'>Duration</p>
                                            <p style='margin: 4px 0 0; color: #333; font-size: 16px; font-weight: 600;'>{$duration}</p>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Passenger Info -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #f8fafc; border-radius: 10px; border: 1px solid #e2e8f0;'>
                                    <tr>
                                        <td style='padding: 14px 16px;'>
                                            <p style='margin: 0; color: #999; font-size: 11px; text-transform: uppercase; letter-spacing: 1px;'>Passenger</p>
                                            <p style='margin: 6px 0 2px; color: #333; font-size: 15px; font-weight: 600;'>{$passengerName}</p>
                                            <p style='margin: 0; color: #666; font-size: 13px;'>Paid via {$payment}</p>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Fare Breakdown -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='border-radius: 10px; border: 1px solid #e2e8f0; overflow: hidden;'>
                                    <tr>
                                        <td colspan='2' style='padding: 14px 16px; background-color: #f8fafc; border-bottom: 1px solid #e2e8f0;'>
                                            <strong style='color: #333; font-size: 14px;'>Fare Breakdown</strong>
                                        </td>
                                    </tr>
                                    {$fareRows}
                                    <tr>
                                        <td colspan='2' style='padding: 0 16px;'><hr style='border: none; border-top: 1px solid #e2e8f0;'></td>
                                    </tr>
                                    <tr>
                                        <td style='padding: 8px 16px; color: #333; font-size: 14px; font-weight: 600;'>Total Fare</td>
                                        <td style='padding: 8px 16px; text-align: right; color: #333; font-size: 16px; font-weight: 600;'>₱{$total}</td>
                                    </tr>" . ($hasDriverDiscount ? "
                                    <tr>
                                        <td style='padding: 6px 16px 4px; color: #166534; font-size: 12px;'>&nbsp;&nbsp;&nbsp;&#8627; Voucher (covered by platform)</td>
                                        <td style='padding: 6px 16px 4px; text-align: right; color: #166534; font-size: 12px;'>-₱{$voucherDiscount}</td>
                                    </tr>" . ($pointsDiscountRaw > 0 ? "
                                    <tr>
                                        <td style='padding: 4px 16px; color: #166534; font-size: 12px;'>&nbsp;&nbsp;&nbsp;&#8627; Points (covered by platform)</td>
                                        <td style='padding: 4px 16px; text-align: right; color: #166534; font-size: 12px;'>-₱{$pointsDiscount}</td>
                                    </tr>" : "") . "
                                    <tr>
                                        <td colspan='2' style='padding: 4px 16px 10px; color: #92400e; font-size: 12px; font-style: italic;'>&nbsp;&nbsp;&nbsp;&#8627; Passenger paid ₱{$passengerPaid}. You still earn on the full fare.</td>
                                    </tr>" : "") . "
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Commission & Earnings (DRIVER SPECIFIC) -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='border-radius: 10px; border: 2px solid #f59e0b; overflow: hidden;'>
                                    <tr>
                                        <td colspan='2' style='padding: 14px 16px; background-color: #fffbeb; border-bottom: 1px solid #fde68a;'>
                                            <strong style='color: #92400e; font-size: 14px;'>📊 Earnings Summary</strong>
                                        </td>
                                    </tr>
                                    <tr>
                                        <td style='padding: 10px 16px; color: #666; font-size: 14px;'>Total Fare Collected</td>
                                        <td style='padding: 10px 16px; text-align: right; color: #333; font-size: 14px;'>₱{$total}</td>
                                    </tr>
                                    <tr>
                                        <td style='padding: 10px 16px; color: #dc2626; font-size: 14px; font-weight: 500;'>Commission Fee</td>
                                        <td style='padding: 10px 16px; text-align: right; color: #dc2626; font-size: 14px; font-weight: 600;'>₱{$commissionFee}</td>
                                    </tr>
                                    {$tipRow}
                                    <tr>
                                        <td colspan='2' style='padding: 0 16px;'><hr style='border: none; border-top: 2px solid #fde68a;'></td>
                                    </tr>
                                    <tr>
                                        <td style='padding: 14px 16px; color: #166534; font-size: 18px; font-weight: 700;'>Your Net Earnings</td>
                                        <td style='padding: 14px 16px; text-align: right; color: #166534; font-size: 20px; font-weight: 700;'>₱{$netEarnings}</td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Wallet Summary -->
                        <tr>
                            <td style='padding: 8px 24px 16px;'>
                                <table width='100%' cellpadding='0' cellspacing='0' style='background-color: #eff6ff; border-radius: 10px; border: 1px solid #bfdbfe;'>
                                    <tr>
                                        <td style='padding: 14px 16px; text-align: center;'>
                                            <p style='margin: 0; color: #1e40af; font-size: 12px; text-transform: uppercase; letter-spacing: 1px;'>Updated Wallet Balance</p>
                                            <p style='margin: 6px 0 0; color: #1e40af; font-size: 22px; font-weight: 700;'>₱{$newBalance}</p>
                                        </td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Booking ID -->
                        <tr>
                            <td style='padding: 12px 24px;'>
                                <p style='margin: 0; color: #999; font-size: 12px; text-align: center;'>Booking ID: <span style='color: #666; font-family: monospace;'>{$bookingId}</span></p>
                            </td>
                        </tr>
                        
                        <!-- Footer -->
                        <tr>
                            <td style='padding: 24px; text-align: center; background-color: #f8fafc; border-top: 1px solid #e2e8f0;'>
                                <p style='margin: 0 0 4px; color: #333; font-size: 14px; font-weight: 600;'>XICAR</p>
                                <p style='margin: 0; color: #999; font-size: 12px;'>Your Trusted Ride Partner</p>
                                <p style='margin: 12px 0 0; color: #bbb; font-size: 11px;'>This is an automated email. Please do not reply.</p>
                            </td>
                        </tr>
                        
                    </table>
                </td>
            </tr>
        </table>
    </body>
    </html>";
}

// ============================================================
// DRIVER Receipt - Plain Text Fallback
// ============================================================
function buildDriverReceiptText($data) {
    $driverName    = $data['driverName'] ?? 'Driver';
    $bookingId     = $data['bookingId'];
    $pickup        = $data['pickupLocation'];
    $destination   = $data['destination'];
    $passengerName = $data['passengerName'] ?? 'Passenger';
    $fare          = number_format((float)$data['fare'], 0);
    $tip           = number_format((float)($data['tip'] ?? 0), 0);
    $total         = number_format((float)$data['totalAmount'], 0);
    $payment       = $data['paymentMethod'] ?? 'Cash';
    $completedAt   = $data['completedAt'] ?? date('Y-m-d H:i');
    $distance      = $data['distance'] ?? 'N/A';
    $duration      = $data['duration'] ?? 'N/A';
    $commissionFee = number_format((float)($data['commissionFee'] ?? 0), 0);
    $commissionRate = $data['commissionRate'] ?? '10%';
    $netEarnings   = number_format((float)($data['netEarnings'] ?? 0), 0);
    $newBalance    = number_format((float)($data['newBalance'] ?? 0), 0);

    $text = "XICAR - Driver Earnings Receipt\n";
    $text .= "================================\n\n";
    $text .= "Hi {$driverName}, here's your earnings summary.\n\n";
    $text .= "TRIP DETAILS\n";
    $text .= "------------\n";
    $text .= "Pickup:      {$pickup}\n";
    $text .= "Drop-off:    {$destination}\n";
    $text .= "Distance:    {$distance}\n";
    $text .= "Duration:    {$duration}\n";
    $text .= "Completed:   {$completedAt}\n\n";
    $text .= "PASSENGER\n";
    $text .= "---------\n";
    $text .= "{$passengerName}\n";
    $text .= "Paid via: {$payment}\n\n";
    $text .= "FARE BREAKDOWN\n";
    $text .= "--------------\n";
    $hasBreakdown = isset($data['baseFare']) && (float)$data['baseFare'] > 0;
    if ($hasBreakdown) {
        $baseFare       = number_format((float)$data['baseFare'], 0);
        $distanceCharge = number_format((float)($data['distanceCharge'] ?? 0), 0);
        $timeCharge     = number_format((float)($data['timeCharge'] ?? 0), 0);
        $tollFee        = (float)($data['tollFee'] ?? 0);
        $text .= "Base Fare:       PHP {$baseFare}\n";
        $text .= "Distance ({$distance}): PHP {$distanceCharge}\n";
        $text .= "Time ({$duration}):     PHP {$timeCharge}\n";
        if ($tollFee > 0) {
            $text .= "Toll Fee:        PHP " . number_format($tollFee, 0) . "\n";
        }
    } else {
        $text .= "Ride Fare:   PHP {$fare}\n";
    }
    $text .= "Total Fare:  PHP {$total}\n";

    // Passenger discount transparency for driver
    $voucherDiscountRaw = (float)($data['voucherDiscount'] ?? 0);
    $pointsDiscountRaw  = (float)($data['pointsDiscount'] ?? 0);
    $totalDiscountRaw   = $voucherDiscountRaw + $pointsDiscountRaw;
    if ($totalDiscountRaw > 0) {
        if ($voucherDiscountRaw > 0) {
            $text .= "  Voucher:   -PHP " . number_format($voucherDiscountRaw, 0) . " (covered by platform)\n";
        }
        if ($pointsDiscountRaw > 0) {
            $text .= "  Points:    -PHP " . number_format($pointsDiscountRaw, 0) . " (covered by platform)\n";
        }
        $passengerPaidRaw = isset($data['amountDue'])
            ? (float)$data['amountDue']
            : max(0.0, (float)$data['totalAmount'] - $totalDiscountRaw);
        $text .= "Passenger Paid: PHP " . number_format($passengerPaidRaw, 0) . " (you still earn on full fare)\n";
    }
    $text .= "\n";
    $text .= "EARNINGS SUMMARY\n";
    $text .= "----------------\n";
    $text .= "Total Fare:        PHP {$total}\n";
    $text .= "Commission Fee:     {$commissionRate}\n";
    if ((float)($data['tip'] ?? 0) > 0) {
        $text .= "Tip:               +PHP {$tip}\n";
    }
    $text .= "Net Earnings:      PHP {$netEarnings}\n\n";
    $text .= "Wallet Balance:    PHP {$newBalance}\n\n";
    $text .= "Booking ID: {$bookingId}\n\n";
    $text .= "================================\n";
    $text .= "XICAR - Your Trusted Ride Partner\n";
    $text .= "This is an automated email.\n";

    return $text;
}
