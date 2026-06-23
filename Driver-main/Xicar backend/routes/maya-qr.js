/**
 * Maya QRPh — Dynamic QR payment for ride checkout
 *
 * Replaces Xendit's /create-qr-payment for the "Confirm your ride"
 * modal. Creates a one-shot dynamic EMV QR via Maya's Payments API
 * and polls for status until the customer scans + pays from any
 * QRPh-capable banking app.
 *
 * Endpoints
 * ─────────
 *   POST  /create           Create a dynamic QR payment
 *   GET   /status/:id       Get current payment status
 *
 * Returns a shape compatible with the old Xendit route so the
 * Flutter dialog works unchanged:
 *   { success, qr_string, qr_id, status, reference_id, amount }
 */

const express = require('express');
const axios = require('axios');
const maya = require('../config/maya');
const router = express.Router();

const MAYA_BASE_URL = maya.baseUrl;
const MAYA_PUBLIC_KEY = maya.publicKey;
const MAYA_SECRET_KEY = maya.secretKey;

function basic(key) {
  return maya.basicAuth(key);
}

// Maya rejects non-ASCII in user-supplied strings with a misleading
// PY0044. Strip smart quotes / em-dashes / any non-printable char.
function asciiSafe(str, fallback = '') {
  if (!str) return fallback;
  return String(str)
    .replace(/[\u2013\u2014]/g, '-')
    .replace(/[\u2018\u2019]/g, "'")
    .replace(/[\u201C\u201D]/g, '"')
    .replace(/[^\x20-\x7E]/g, '')
    .trim()
    .slice(0, 512) || fallback;
}

// Map Maya's QR payment statuses to the legacy Xendit-style strings
// the Flutter polling loop already understands.
function mapStatus(mayaStatus) {
  const s = (mayaStatus || '').toString().toUpperCase();
  if (s === 'PAYMENT_SUCCESS' || s === 'PAYMENT_SUCCESSFUL' || s === 'SUCCESS') {
    return 'SUCCEEDED';
  }
  if (s === 'PAYMENT_FAILED' || s === 'FAILED' || s === 'PAYMENT_CANCELLED') {
    return 'FAILED';
  }
  if (s === 'PAYMENT_EXPIRED' || s === 'EXPIRED') {
    return 'EXPIRED';
  }
  return 'PENDING';
}

/* ─────────────────────────────────────────────────────────────
 * POST /create — create a dynamic QRPh payment
 * Body: { amount, orderId, description?, userId? }
 * ───────────────────────────────────────────────────────────── */
router.post('/create', async (req, res) => {
  try {
    const { amount, orderId, description, userId } = req.body || {};

    if (!amount || !orderId) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount and orderId are required',
      });
    }
    // Maya QRPh create requires the PUBLIC key (per docs). If Maya
    // returns PY0019 Forbidden here, it means the QRPh product is
    // not yet enabled on this sandbox/prod merchant — email
    // integrations@maya.ph to have it turned on.
    if (!MAYA_PUBLIC_KEY) {
      return res.status(500).json({
        error: 'Maya not configured',
        message: 'MAYA_PUBLIC_KEY is missing',
      });
    }

    // Must be unique per attempt (1–36 chars). `orderId + ms` gives
    // us that without dropping useful context.
    const rrn = `xq-${orderId}-${Date.now()}`.slice(0, 36);

    const body = {
      totalAmount: {
        value: Number(Number(amount).toFixed(2)),
        currency: 'PHP',
      },
      requestReferenceNumber: rrn,
      redirectUrl: {
        success: 'https://apixicar.xicar.net/maya/card/success',
        failure: 'https://apixicar.xicar.net/maya/card/failure',
        cancel: 'https://apixicar.xicar.net/maya/card/cancel',
      },
      metadata: {
        orderId: String(orderId),
        userId: userId ? String(userId) : 'unknown',
        description: asciiSafe(description, 'XICAR Ride Payment'),
        app: 'user',
        type: 'booking',
      },
    };

    console.log('📤 [maya-qr] create:', JSON.stringify(body));

    const resp = await axios.post(
      `${MAYA_BASE_URL}/payments/v1/qr/payments`,
      body,
      {
        headers: {
          'Content-Type': 'application/json',
          Authorization: basic(MAYA_PUBLIC_KEY),
        },
        timeout: 20000,
      }
    );

    const data = resp.data || {};
    console.log('📥 [maya-qr] response:', JSON.stringify(data));

    // Maya returns the EMV QR payload under `qrCodeBody` (per spec)
    // — fall back to a few known aliases just in case.
    const qrString =
      data.qrCodeBody ||
      data.qrCodeString ||
      data.qrCode ||
      data.qrString ||
      '';

    if (!qrString) {
      return res.status(502).json({
        error: 'Maya did not return a QR payload',
        raw: data,
      });
    }

    return res.status(200).json({
      success: true,
      qr_string: qrString,
      qr_id: data.id || data.paymentId || rrn,
      reference_id: data.requestReferenceNumber || rrn,
      amount: data.totalAmount?.value || amount,
      status: mapStatus(data.status),
      expires_at: data.expiresAt || data.expiry || null,
    });
  } catch (error) {
    const errData = error.response?.data;
    console.error('❌ [maya-qr] create error:', errData || error.message);
    const code = errData?.code;
    // PY0019 = Forbidden on this endpoint. For QR this means the
    // Maya merchant account does not have the QRPh product enabled.
    if (code === 'PY0019') {
      return res.status(503).json({
        error: 'QR payment not available',
        message:
          'QRPh is not yet enabled on this Maya merchant. Please contact Maya support (integrations@maya.ph) to activate the QRPh product on your account.',
        code,
      });
    }
    return res.status(500).json({
      error: 'QR payment failed',
      message:
        errData?.message ||
        errData?.error ||
        error.message ||
        'Unable to create QR payment',
      code,
    });
  }
});

/* ─────────────────────────────────────────────────────────────
 * GET /status/:id — poll a QRPh payment
 * ───────────────────────────────────────────────────────────── */
router.get('/status/:id', async (req, res) => {
  try {
    const { id } = req.params;
    if (!id) {
      return res.status(400).json({ error: 'Missing payment id' });
    }
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({
        error: 'Maya not configured',
        message: 'MAYA_SECRET_KEY is missing',
      });
    }

    const resp = await axios.get(
      `${MAYA_BASE_URL}/payments/v1/qr/payments/${encodeURIComponent(id)}`,
      {
        headers: { Authorization: basic(MAYA_SECRET_KEY) },
        timeout: 15000,
      }
    );

    const data = resp.data || {};
    return res.status(200).json({
      success: true,
      status: mapStatus(data.status),
      raw_status: data.status,
      payment_request_id: data.id,
      amount: data.totalAmount?.value,
      reference_id: data.requestReferenceNumber,
    });
  } catch (error) {
    const errData = error.response?.data;
    console.error('❌ [maya-qr] status error:', errData || error.message);
    return res.status(500).json({
      error: 'Failed to get QR payment status',
      message: errData?.message || error.message,
    });
  }
});

module.exports = router;
