/**
 * Maya Top-Up Routes — Hosted Checkout for wallet top-ups
 *
 * Uses Maya Hosted Checkout (`/checkout/v1/checkouts`). Maya's hosted page
 * presents Maya Wallet + Credit/Debit Card options. No card linking needed.
 *
 * Request reference number prefix: `XCT-` (XICAR Topup) so the webhook
 * handler can distinguish top-ups from booking payments.
 *
 * Routes:
 * - POST /create        → Create top-up checkout
 * - GET  /status/:id    → Get checkout status
 */

const express = require('express');
const axios = require('axios');
const admin = require('../config/firebase');
const maya = require('../config/maya');
const router = express.Router();

const MAYA_BASE_URL = maya.baseUrl;
const MAYA_PUBLIC_KEY = maya.publicKey;
const MAYA_SECRET_KEY = maya.secretKey;

const SERVER_URL = 'https://apixicar.xicar.net';

console.log(
  `[maya-topup] env=${maya.isSandbox ? 'SANDBOX' : 'PRODUCTION'}  base=${MAYA_BASE_URL}  pk=${maya.safeLogKey(MAYA_PUBLIC_KEY)}`,
);

function basicAuth(key) {
  return maya.basicAuth(key);
}

/**
 * POST /create — Create a Maya Hosted Checkout for wallet top-up
 *
 * Body: {
 *   amount: number,           // ₱ amount
 *   userId: string,           // Firebase UID
 *   userType: 'user'|'driver',
 *   email?: string,
 *   firstName?: string,
 *   lastName?: string,
 *   description?: string,
 * }
 */
router.post('/create', async (req, res) => {
  try {
    if (!MAYA_PUBLIC_KEY) {
      return res.status(500).json({ error: 'MAYA_PUBLIC_KEY not configured' });
    }

    const {
      amount,
      userId,
      userType = 'user',
      email,
      firstName,
      lastName,
      description,
    } = req.body;

    if (!amount || amount <= 0) {
      return res.status(400).json({ error: 'amount must be a positive number' });
    }
    if (!userId) {
      return res.status(400).json({ error: 'userId is required' });
    }
    if (userType !== 'user' && userType !== 'driver') {
      return res.status(400).json({ error: 'userType must be "user" or "driver"' });
    }

    // requestReferenceNumber max 36 chars. Format: XCT-<uid[:10]>-<ts>
    // 4 (XCT-) + 10 (uid prefix) + 1 (-) + 13 (ts) = 28 chars → fits
    const ts = Date.now();
    const uidPrefix = String(userId).slice(0, 10);
    const refNum = `XCT-${uidPrefix}-${ts}`;

    const amountStr = parseFloat(amount).toFixed(2);
    const isDriver = userType === 'driver';
    const successPath = isDriver ? '/driver-payment/success' : '/payment/success';
    const failurePath = isDriver ? '/driver-payment/failed' : '/payment/failed';
    const cancelPath = isDriver ? '/driver-payment/failed' : '/payment/failed';

    const payload = {
      totalAmount: {
        value: amountStr,
        currency: 'PHP',
      },
      buyer: {
        firstName: firstName || 'XICAR',
        lastName: lastName || 'Customer',
        contact: {
          email: email || 'customer@xicar.com',
        },
      },
      items: [
        {
          name: 'XICAR Wallet Top-up',
          quantity: 1,
          code: 'XICAR-TOPUP',
          description: description || `Wallet top-up of ₱${amountStr}`,
          amount: { value: amountStr, currency: 'PHP' },
          totalAmount: { value: amountStr, currency: 'PHP' },
        },
      ],
      redirectUrl: {
        success: `${SERVER_URL}${successPath}?order_id=${refNum}&method=maya`,
        failure: `${SERVER_URL}${failurePath}?order_id=${refNum}&method=maya`,
        cancel: `${SERVER_URL}${cancelPath}?order_id=${refNum}&method=maya`,
      },
      requestReferenceNumber: refNum,
      metadata: {
        type: 'wallet_topup',
        userId,
        userType,
        amount: amountStr,
      },
    };

    console.log(`💳 Creating Maya top-up checkout: ${refNum} (${userType} ${userId}) ₱${amountStr}`);

    const response = await axios.post(
      `${MAYA_BASE_URL}/checkout/v1/checkouts`,
      payload,
      {
        headers: {
          Authorization: basicAuth(MAYA_PUBLIC_KEY),
          'Content-Type': 'application/json',
        },
        timeout: 15000,
      },
    );

    const { checkoutId, redirectUrl } = response.data || {};

    if (!checkoutId || !redirectUrl) {
      console.error('⚠️  Maya checkout returned unexpected response:', response.data);
      return res.status(502).json({
        error: 'Invalid Maya response',
        raw: response.data,
      });
    }

    // Persist a pending top-up record so webhook can correlate even if the
    // user kills the app mid-flow.
    try {
      await admin.firestore().collection('mayaTopups').doc(refNum).set({
        refNum,
        checkoutId,
        userId,
        userType,
        amount: parseFloat(amountStr),
        status: 'PENDING',
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (e) {
      console.warn('⚠️  Failed to persist mayaTopups record:', e.message);
    }

    return res.json({
      success: true,
      checkoutId,
      redirectUrl,
      payment_url: redirectUrl, // Backwards-compat for Flutter clients
      payment_id: checkoutId,
      external_id: refNum,
      requestReferenceNumber: refNum,
      amount: parseFloat(amountStr),
    });
  } catch (err) {
    const status = err.response?.status || 500;
    const data = err.response?.data;
    console.error('❌ Maya top-up create error:', status, data || err.message);
    return res.status(500).json({
      error: 'Maya top-up creation failed',
      message: err.message,
      mayaStatus: status,
      mayaError: data,
    });
  }
});

/**
 * GET /status/:checkoutId — Fetch checkout status from Maya
 */
router.get('/status/:checkoutId', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }
    const { checkoutId } = req.params;
    const response = await axios.get(
      `${MAYA_BASE_URL}/checkout/v1/checkouts/${checkoutId}`,
      {
        headers: { Authorization: basicAuth(MAYA_SECRET_KEY) },
        timeout: 15000,
      },
    );
    return res.json({ success: true, ...response.data });
  } catch (err) {
    const status = err.response?.status || 500;
    return res.status(status).json({
      error: 'Status lookup failed',
      message: err.message,
      mayaError: err.response?.data,
    });
  }
});

module.exports = router;
