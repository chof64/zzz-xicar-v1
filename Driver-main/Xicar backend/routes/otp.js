/**
 * OTP/SMS Routes
 *
 * SMS OTP verification via Movider's **Verify** API (sole provider).
 * Switched from the generic /v1/sms endpoint so traffic shows up under
 * the "Verify" category in the Movider dashboard (better deliverability
 * + OTP-tuned pricing). Movider now generates AND validates the code on
 * their side; we just keep the request_id they hand back so we can hit
 * /verify/check with the user-typed code later.
 *
 * Endpoints:
 * - POST /send     → Acquire a verify request_id (sends the SMS)
 * - POST /verify   → Check the user-typed code against the request_id
 * - POST /cancel   → Clear any pending request locally
 */

const express = require('express');
const axios = require('axios');
const router = express.Router();

// Movider credentials from env
const MOVIDER_API_KEY = process.env.MOVIDER_API_KEY;
const MOVIDER_API_SECRET = process.env.MOVIDER_API_SECRET;
const MOVIDER_SENDER = process.env.MOVIDER_SENDER || 'XICAR';
// Movider Verify endpoints. Distinct from /v1/sms — these route SMS
// through Movider's Verify product, surfacing under the "Verify"
// section in the dashboard instead of "API".
const MOVIDER_VERIFY_SEND = 'https://api.movider.co/v1/verify';
const MOVIDER_VERIFY_CHECK = 'https://api.movider.co/v1/verify/acknowledge';

const OTP_API_KEY = process.env.OTP_API_KEY;

// Demo accounts for App Store / Play Store review
const DEMO_PHONES = ['+639171234567', '+639390870362'];
const DEMO_OTP = '123456';

// In-memory OTP store
const otpStore = new Map();

// OTP cleanup every 5 minutes
setInterval(() => {
  const now = Date.now();
  for (const [key, data] of otpStore) {
    if (now > data.expiresAt) {
      otpStore.delete(key);
    }
  }
}, 5 * 60 * 1000);

// API Key auth middleware for OTP routes
function authenticateOtpApiKey(req, res, next) {
  const apiKey = req.headers['x-api-key'];

  if (!OTP_API_KEY) {
    console.warn('⚠️ OTP_API_KEY not set - running without authentication');
    return next();
  }

  if (!apiKey || apiKey !== OTP_API_KEY) {
    return res.status(401).json({ error: 'Unauthorized: Invalid API key' });
  }

  next();
}

// Helpers
function formatPhone(phone) {
  return phone.replace(/[^0-9]/g, '');
}

// ============ SEND OTP ============
router.post('/send', async (req, res) => {
  try {
    const { phoneNumber } = req.body;

    if (!phoneNumber) {
      return res.status(400).json({ success: false, error: 'Phone number is required' });
    }

    // Demo account bypass — doesn't talk to Movider so we mark the
    // entry with a sentinel request_id so /verify can recognise it.
    if (DEMO_PHONES.includes(phoneNumber)) {
      otpStore.set(phoneNumber, {
        requestId: 'DEMO',
        expiresAt: Date.now() + 120 * 1000,
        attempts: 0,
      });
      console.log('✅ [OTP] Demo account OTP stored (123456)');
      return res.json({ success: true, debug_code: DEMO_OTP });
    }

    if (!MOVIDER_API_KEY || !MOVIDER_API_SECRET) {
      return res.status(500).json({
        success: false,
        error: 'SMS provider not configured',
      });
    }

    const formattedPhone = formatPhone(phoneNumber);

    // Acquire a verify request from Movider. They generate the code,
    // send it via their Verify product (categorised as "Verify" in
    // the dashboard), and return a request_id we'll use for /check.
    const response = await axios.post(
      MOVIDER_VERIFY_SEND,
      new URLSearchParams({
        api_key: MOVIDER_API_KEY,
        api_secret: MOVIDER_API_SECRET,
        to: formattedPhone,
        from: MOVIDER_SENDER,
        code_length: '6',
        pin_expire: '120',
        language: 'en-us',
      }).toString(),
      {
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        timeout: 10000,
      }
    );

    const data = response.data || {};
    const requestId = data.request_id || data.requestId;

    if (!requestId) {
      console.error('❌ [OTP] Movider Verify acquire missing request_id:', data);
      return res.status(502).json({
        success: false,
        error: data.error_text || data.message || 'Verify provider did not return a request_id',
      });
    }

    otpStore.set(phoneNumber, {
      requestId,
      expiresAt: Date.now() + 120 * 1000,
      attempts: 0,
    });
    console.log(`✅ [OTP] Movider Verify acquired (request_id=${requestId}) for ${phoneNumber}`);
    return res.json({ success: true });
  } catch (error) {
    const detail = error.response?.data || error.message;
    console.error('❌ [OTP] Send error:', detail);
    res.status(500).json({
      success: false,
      error: error.response?.data?.error_text || error.response?.data?.message || error.message || 'Failed to send OTP',
    });
  }
});

// ============ VERIFY OTP ============
router.post('/verify', async (req, res) => {
  try {
    const { phoneNumber, code } = req.body;

    if (!phoneNumber || !code) {
      return res.status(400).json({ success: false, error: 'Phone number and code are required' });
    }

    // Demo account
    if (DEMO_PHONES.includes(phoneNumber) && code === DEMO_OTP) {
      otpStore.delete(phoneNumber);
      console.log('✅ [OTP] Demo account verified');
      return res.json({ success: true, verified: true });
    }

    const stored = otpStore.get(phoneNumber);

    if (!stored) {
      return res.json({ success: true, verified: false, error: 'No OTP found. Please request a new code.' });
    }

    if (Date.now() > stored.expiresAt) {
      otpStore.delete(phoneNumber);
      return res.json({ success: true, verified: false, error: 'OTP expired. Please request a new code.' });
    }

    if (stored.attempts >= 5) {
      otpStore.delete(phoneNumber);
      return res.json({ success: true, verified: false, error: 'Too many attempts. Please request a new code.' });
    }

    // Hand the code to Movider Verify for validation. They own the
    // code itself (we never see it), attempt-counting, and expiry; we
    // keep a soft local cap so a runaway client can't spam /check.
    try {
      const response = await axios.post(
        MOVIDER_VERIFY_CHECK,
        new URLSearchParams({
          api_key: MOVIDER_API_KEY,
          api_secret: MOVIDER_API_SECRET,
          request_id: stored.requestId,
          code,
        }).toString(),
        {
          headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
          timeout: 10000,
        }
      );

      const data = response.data || {};
      // Movider's /verify/acknowledge returns { request_id, price } on
      // success (no error_code field at all). Errors come back either
      // as { error: { code, name, description } } or as a top-level
      // error_code. Treat "no error envelope" as success. Also treat
      // 426 ERR_VERIFY_SMS_ALREADY_VERIFIED as success — that means
      // the code WAS correct on a previous call (idempotent retry).
      const errCode = data?.error?.code ?? data?.error_code;
      const ok =
        (errCode === undefined || errCode === null) ||
        errCode === 0 || errCode === '0' ||
        errCode === 426 || errCode === '426';
      if (ok) {
        otpStore.delete(phoneNumber);
        console.log(`✅ [OTP] Verified via Movider Verify for ${phoneNumber}`);
        return res.json({ success: true, verified: true });
      }
      stored.attempts++;
      console.log(`❌ [OTP] Movider Verify rejected code for ${phoneNumber}:`, data);
      return res.json({
        success: true,
        verified: false,
        error: data?.error?.description || data?.error_text || 'Invalid code',
      });
    } catch (verifyErr) {
      const detail = verifyErr.response?.data || verifyErr.message;
      // Movider returns HTTP 4xx for ERR_VERIFY_SMS_ALREADY_VERIFIED.
      // Treat that as success (idempotent retry of a code that already
      // worked) instead of bubbling it up as a 502.
      const errCode = detail?.error?.code;
      if (errCode === 426 || errCode === '426') {
        otpStore.delete(phoneNumber);
        console.log(`✅ [OTP] Already verified (idempotent) for ${phoneNumber}`);
        return res.json({ success: true, verified: true });
      }
      console.error('❌ [OTP] Movider Verify error:', detail);
      stored.attempts++;
      return res.status(502).json({
        success: false,
        error: detail?.error?.description || verifyErr.response?.data?.error_text || verifyErr.message || 'Verify request failed',
      });
    }
  } catch (error) {
    console.error('❌ [OTP] Verify error:', error.message);
    res.status(500).json({ success: false, error: 'Verification failed' });
  }
});

// ============ CANCEL OTP ============
router.post('/cancel', (req, res) => {
  const { phoneNumber } = req.body;
  if (phoneNumber) {
    otpStore.delete(phoneNumber);
  }
  res.json({ success: true });
});

module.exports = router;
