<?php
/**
 * PHPMailer Autoloader
 * 
 * Since Hostinger File Manager doesn't support Composer,
 * we include PHPMailer source files directly.
 * 
 * Download PHPMailer from: https://github.com/PHPMailer/PHPMailer/releases
 * Extract and upload the /src folder into /phpmailer/src/
 * 
 * Required files in phpmailer/src/:
 *   - PHPMailer.php
 *   - SMTP.php
 *   - Exception.php
 */

require_once __DIR__ . '/src/Exception.php';
require_once __DIR__ . '/src/PHPMailer.php';
require_once __DIR__ . '/src/SMTP.php';
