<?php
/**
 * XICAR Rate Limiter
 * 
 * File-based rate limiting per IP address.
 * Stores request counts in /tmp to avoid filling hosting storage.
 */

class RateLimiter {
    private $storageDir;
    private $maxRequests;
    private $windowSeconds;

    /**
     * @param int $maxRequests  Max requests per window
     * @param int $windowSeconds  Time window in seconds
     */
    public function __construct($maxRequests = 10, $windowSeconds = 60) {
        $this->storageDir = sys_get_temp_dir() . '/xicar_ratelimit';
        $this->maxRequests = $maxRequests;
        $this->windowSeconds = $windowSeconds;

        if (!is_dir($this->storageDir)) {
            @mkdir($this->storageDir, 0755, true);
        }

        // Clean old files every ~100 requests (1% chance)
        if (mt_rand(1, 100) === 1) {
            $this->cleanup();
        }
    }

    /**
     * Check if IP is allowed to make a request
     * @param string|null $ip  Client IP (auto-detected if null)
     * @return array ['allowed' => bool, 'remaining' => int, 'retryAfter' => int]
     */
    public function check($ip = null) {
        $ip = $ip ?? $this->getClientIp();
        $file = $this->storageDir . '/' . md5($ip) . '.json';

        $now = time();
        $data = ['requests' => [], 'blocked_until' => 0];

        if (file_exists($file)) {
            $content = @file_get_contents($file);
            if ($content) {
                $data = json_decode($content, true) ?: $data;
            }
        }

        // Check if IP is temporarily blocked (burst protection)
        if ($data['blocked_until'] > $now) {
            return [
                'allowed' => false,
                'remaining' => 0,
                'retryAfter' => $data['blocked_until'] - $now,
            ];
        }

        // Remove expired requests outside the window
        $data['requests'] = array_values(array_filter(
            $data['requests'],
            function ($timestamp) use ($now) {
                return $timestamp > ($now - $this->windowSeconds);
            }
        ));

        $count = count($data['requests']);

        if ($count >= $this->maxRequests) {
            // Block for the remaining window time
            $oldestInWindow = min($data['requests']);
            $retryAfter = $oldestInWindow + $this->windowSeconds - $now;
            $data['blocked_until'] = $now + $retryAfter;

            @file_put_contents($file, json_encode($data), LOCK_EX);

            return [
                'allowed' => false,
                'remaining' => 0,
                'retryAfter' => max(1, $retryAfter),
            ];
        }

        // Record this request
        $data['requests'][] = $now;
        $data['blocked_until'] = 0;
        @file_put_contents($file, json_encode($data), LOCK_EX);

        return [
            'allowed' => true,
            'remaining' => $this->maxRequests - $count - 1,
            'retryAfter' => 0,
        ];
    }

    /**
     * Get the real client IP (handles proxies)
     */
    private function getClientIp() {
        $headers = [
            'HTTP_CF_CONNECTING_IP',   // Cloudflare
            'HTTP_X_FORWARDED_FOR',
            'HTTP_X_REAL_IP',
            'REMOTE_ADDR',
        ];

        foreach ($headers as $header) {
            if (!empty($_SERVER[$header])) {
                $ip = $_SERVER[$header];
                // X-Forwarded-For can have multiple IPs, take the first
                if (strpos($ip, ',') !== false) {
                    $ip = trim(explode(',', $ip)[0]);
                }
                if (filter_var($ip, FILTER_VALIDATE_IP)) {
                    return $ip;
                }
            }
        }

        return '0.0.0.0';
    }

    /**
     * Remove rate limit files older than 2x the window
     */
    private function cleanup() {
        $maxAge = $this->windowSeconds * 2;
        $now = time();

        foreach (glob($this->storageDir . '/*.json') as $file) {
            if ($now - filemtime($file) > $maxAge) {
                @unlink($file);
            }
        }
    }
}
