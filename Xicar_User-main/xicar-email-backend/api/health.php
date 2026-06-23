<?php
/**
 * XICAR Email Backend - Health Check
 * 
 * GET /api/health.php
 * Returns server status
 */

header('Content-Type: application/json');
header('Access-Control-Allow-Origin: *');

// Rate limiting: max 30 health checks per IP per 60 seconds
require_once __DIR__ . '/rate_limiter.php';
$limiter = new RateLimiter(30, 60);
$rateCheck = $limiter->check();

if (!$rateCheck['allowed']) {
    http_response_code(429);
    header('Retry-After: ' . $rateCheck['retryAfter']);
    echo json_encode(['status' => 'rate_limited', 'retryAfter' => $rateCheck['retryAfter']]);
    exit;
}

echo json_encode([
    'status' => 'ok',
    'service' => 'xicar-email-backend',
    'timestamp' => date('c'),
    'php_version' => PHP_VERSION,
]);
