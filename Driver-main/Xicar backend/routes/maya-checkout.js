/**
 * Maya Checkout — hosted checkout page for ride payments.
 *
 * Endpoint: POST /checkout/v1/checkouts
 * Customer is redirected to Maya's hosted page, where enabled merchant
 * channels can include Maya Wallet, cards, QRPh, and other methods.
 * 
 * Routes:
 * - POST /create       → Create single payment
 * - GET /:paymentId    → Get payment status
 */

const express = require('express');
const axios = require('axios');
const crypto = require('crypto');
const admin = require('../config/firebase');
const maya = require('../config/maya');
const router = express.Router();

const MAYA_BASE_URL = maya.baseUrl;
const MAYA_PUBLIC_KEY = maya.publicKey;
const MAYA_SECRET_KEY = maya.secretKey;
const SERVER_URL = 'https://apixicar.xicar.net';

const checkoutStore = new Map();

function getBasicAuth(apiKey) {
  return maya.basicAuth(apiKey);
}

function rejectPublicMutations(req, res, next) {
  if (!req.originalUrl.startsWith('/api/')) {
    return res.status(404).json({ error: 'Endpoint not found' });
  }
  return next();
}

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

function makeReference(seed) {
  const raw = String(seed || `XC-${Date.now()}`);
  if (raw.length <= 36) return raw;
  const hash = crypto.createHash('sha1').update(raw).digest('hex').slice(0, 10);
  return `XC-${hash}-${Date.now()}`.slice(0, 36);
}

function splitName(customerName, firstName, lastName) {
  if (firstName || lastName) {
    return {
      firstName: asciiSafe(firstName, 'XICAR'),
      lastName: asciiSafe(lastName, 'Customer'),
    };
  }
  const parts = asciiSafe(customerName, 'XICAR Customer').split(/\s+/);
  return {
    firstName: parts[0] || 'XICAR',
    lastName: parts.slice(1).join(' ') || 'Customer',
  };
}

function mapStatus(status) {
  const s = String(status || '').toUpperCase();
  if (['PAYMENT_SUCCESS', 'CHECKOUT_SUCCESS', 'ONE_TIME_PAYMENT_SUCCESS', 'SUCCESS'].includes(s)) {
    return 'SUCCEEDED';
  }
  if (['PAYMENT_FAILED', 'CHECKOUT_FAILURE', 'ONE_TIME_PAYMENT_FAILURE', 'FAILED', 'FAILURE'].includes(s)) {
    return 'FAILED';
  }
  if (['PAYMENT_EXPIRED', 'EXPIRED'].includes(s)) return 'EXPIRED';
  if (['CHECKOUT_DROPOUT', 'ONE_TIME_PAYMENT_DROPOUT', 'DROPOUT'].includes(s)) return 'DROPOUT';
  if (s === 'AUTHORIZED') return 'AUTHORIZED';
  return s || 'PENDING';
}

function firstArrayValue(value) {
  return Array.isArray(value) && value.length > 0 ? value[0] : null;
}

function normalizeRequestedChannel(body, forcedChannel) {
  const requestedChannel =
    forcedChannel ||
    body.paymentChannel ||
    body.channelCode ||
    body.paymentMethod ||
    body.selectedMethod ||
    firstArrayValue(body.allowedPaymentMethods) ||
    firstArrayValue(body.paymentMethods);

  const normalized = String(requestedChannel || '').toUpperCase();
  if (normalized === 'PAYMAYA') return 'MAYA';
  if (normalized === 'QR') return 'QRPH';
  if (['GCASH', 'MAYA', 'QRPH'].includes(normalized)) return normalized;
  return '';
}

function allowedMethodsForChannel(normalized) {
  if (normalized === 'GCASH') return ['GCASH'];
  if (normalized === 'MAYA') return ['MAYA', 'PAYMAYA'];
  if (normalized === 'QRPH') return ['QRPH'];
  return [];
}

function buildCheckoutContext(body, forcedChannel) {
  const {
    amount,
    description,
    userId,
    bookingId,
    orderId,
    customerName,
    customerEmail,
    customerPhone,
    firstName,
    lastName,
    app = 'user',
    type = 'booking',
    metadata,
    requestReferenceNumber,
  } = body || {};

  const orderRef = orderId || bookingId || userId || 'anon';
  const refNum = makeReference(
    requestReferenceNumber || `XC-${String(orderRef).slice(0, 12)}-${Date.now()}`,
  );
  const amountStr = Number(amount).toFixed(2);
  const isDriver = app === 'driver';
  const isBooking = type === 'booking' || Boolean(bookingId);
  const successPath = isBooking ? '/payment/booking-success' : (isDriver ? '/driver-payment/success' : '/payment/success');
  const failurePath = isBooking ? '/payment/booking-failed' : (isDriver ? '/driver-payment/failed' : '/payment/failed');
  const cancelPath = isBooking ? '/payment/booking-cancelled' : (isDriver ? '/driver-payment/cancelled' : '/payment/cancelled');
  const names = splitName(customerName, firstName, lastName);
  const cleanDescription = asciiSafe(description, 'XICAR Ride Payment');
  const normalizedChannel = normalizeRequestedChannel(body, forcedChannel);
  const allowedPaymentMethods = allowedMethodsForChannel(normalizedChannel);

  return {
    amount,
    amountStr,
    app,
    bookingId,
    cleanDescription,
    customerEmail,
    customerPhone,
    isBooking,
    metadata,
    names,
    normalizedChannel,
    allowedPaymentMethods,
    orderId,
    orderRef,
    refNum,
    redirectUrl: {
      success: `${SERVER_URL}${successPath}?order_id=${orderRef}&method=maya`,
      failure: `${SERVER_URL}${failurePath}?order_id=${orderRef}&method=maya`,
      cancel: `${SERVER_URL}${cancelPath}?order_id=${orderRef}&method=maya`,
    },
    type,
    userId,
  };
}

async function persistPendingBooking(ctx, paymentId, extra = {}) {
  if (!ctx.bookingId) return;
  try {
    await admin
      .firestore()
      .collection('bookings')
      .doc(ctx.bookingId)
      .set(
        {
          mayaPaymentId: paymentId,
          mayaCheckoutId: paymentId,
          mayaRequestReferenceNumber: ctx.refNum,
          mayaPaymentStatus: 'PENDING',
          paymentProvider: 'maya',
          paymentChannel: ctx.normalizedChannel || 'CHECKOUT',
          mayaCreatedAt: admin.firestore.FieldValue.serverTimestamp(),
          ...extra,
        },
        { merge: true },
      );
  } catch (e) {
    console.warn(`⚠️  Could not persist Maya IDs to booking ${ctx.bookingId}:`, e.message);
  }
}

function rememberPayment(paymentId, ctx, mayaResponse) {
  checkoutStore.set(paymentId, {
    paymentId,
    userId: ctx.userId,
    bookingId: ctx.bookingId,
    amount: ctx.amount,
    requestReferenceNumber: ctx.refNum,
    paymentChannel: ctx.normalizedChannel || 'CHECKOUT',
    status: 'PENDING',
    mayaResponse,
    createdAt: new Date().toISOString(),
  });
}

function logRequestedMethods(req, allowedPaymentMethods) {
  console.log('[MAYA_CHECKOUT_CREATE]', {
    selectedMethod: req.body?.selectedMethod,
    paymentMethod: req.body?.paymentMethod,
    paymentChannel: req.body?.paymentChannel,
    channelCode: req.body?.channelCode,
    allowedPaymentMethods,
  });
}

function baseMetadata(ctx, paymentFlow) {
  return {
    ...(ctx.metadata || {}),
    orderId: String(ctx.orderId || ''),
    bookingId: String(ctx.bookingId || ''),
    userId: String(ctx.userId || ''),
    app: ctx.app,
    type: ctx.isBooking ? 'booking' : 'payment',
    paymentFlow,
    requestedPaymentChannel: ctx.normalizedChannel || '',
    allowedPaymentMethods: ctx.allowedPaymentMethods,
    description: ctx.cleanDescription,
  };
}

async function createHostedCheckout(ctx) {
  const payload = {
    totalAmount: {
      value: Number(ctx.amountStr),
      currency: 'PHP',
    },
    buyer: {
      firstName: ctx.names.firstName,
      lastName: ctx.names.lastName,
      contact: {
        email: asciiSafe(ctx.customerEmail, 'customer@xicar.com'),
        ...(ctx.customerPhone ? { phone: asciiSafe(ctx.customerPhone) } : {}),
      },
    },
    items: [
      {
        name: ctx.isBooking ? 'XICAR Ride Payment' : 'XICAR Wallet Top-up',
        quantity: 1,
        code: ctx.isBooking ? 'XICAR-RIDE' : 'XICAR-TOPUP',
        description: ctx.cleanDescription,
        amount: { value: Number(ctx.amountStr), currency: 'PHP' },
        totalAmount: { value: Number(ctx.amountStr), currency: 'PHP' },
      },
    ],
    requestReferenceNumber: ctx.refNum,
    redirectUrl: ctx.redirectUrl,
    metadata: baseMetadata(ctx, 'HOSTED_CHECKOUT'),
  };

  console.log(`💰 Creating Maya Hosted Checkout — amount: ₱${ctx.amountStr}, ref: ${ctx.refNum}`);
  console.log(`📤 POST ${MAYA_BASE_URL}/checkout/v1/checkouts`);

  const response = await axios.post(`${MAYA_BASE_URL}/checkout/v1/checkouts`, payload, {
    headers: {
      'Content-Type': 'application/json',
      Authorization: getBasicAuth(MAYA_PUBLIC_KEY),
    },
    timeout: 15000,
  });

  const data = response.data || {};
  const paymentId = data.checkoutId || data.paymentId || data.id;
  const redirectUrl = data.redirectUrl;
  rememberPayment(paymentId, ctx, data);
  await persistPendingBooking(ctx, paymentId, { mayaCheckoutId: paymentId });

  return {
    success: true,
    paymentFlow: 'HOSTED_CHECKOUT',
    paymentChannel: ctx.normalizedChannel || 'CHECKOUT',
    allowedPaymentMethods: ctx.allowedPaymentMethods,
    paymentId,
    checkoutId: paymentId,
    redirectUrl,
    payment_url: redirectUrl,
    payment_id: paymentId,
    external_id: ctx.refNum,
    requestReferenceNumber: ctx.refNum,
    amount: Number(ctx.amountStr),
    status: 'PENDING',
    message: 'Redirect the customer to redirectUrl to complete Maya Checkout',
  };
}

async function createMayaWalletPayment(ctx) {
  const payload = {
    totalAmount: {
      value: ctx.amountStr,
      currency: 'PHP',
    },
    requestReferenceNumber: ctx.refNum,
    redirectUrl: ctx.redirectUrl,
    metadata: baseMetadata(ctx, 'MAYA_WALLET'),
  };

  console.log(`💚 Creating Maya Wallet payment — amount: ₱${ctx.amountStr}, ref: ${ctx.refNum}`);
  console.log(`📤 POST ${MAYA_BASE_URL}/payby/v2/paymaya/payments`);

  const response = await axios.post(`${MAYA_BASE_URL}/payby/v2/paymaya/payments`, payload, {
    headers: {
      'Content-Type': 'application/json',
      Authorization: getBasicAuth(MAYA_PUBLIC_KEY),
    },
    timeout: 15000,
  });

  const data = response.data || {};
  const paymentId = data.paymentId || data.id;
  const redirectUrl = data.redirectUrl;
  rememberPayment(paymentId, ctx, data);
  await persistPendingBooking(ctx, paymentId, {
    mayaPaymentId: paymentId,
    mayaCheckoutId: null,
  });

  return {
    success: true,
    paymentFlow: 'MAYA_WALLET',
    paymentChannel: 'MAYA',
    allowedPaymentMethods: ctx.allowedPaymentMethods,
    paymentId,
    redirectUrl,
    payment_url: redirectUrl,
    payment_id: paymentId,
    external_id: ctx.refNum,
    requestReferenceNumber: ctx.refNum,
    amount: Number(ctx.amountStr),
    status: 'PENDING',
    message: 'Redirect the customer to redirectUrl to pay with Maya Wallet',
  };
}

async function createQrPhPayment(ctx) {
  const payload = {
    totalAmount: {
      value: Number(ctx.amountStr),
      currency: 'PHP',
    },
    requestReferenceNumber: ctx.refNum,
    redirectUrl: ctx.redirectUrl,
    metadata: baseMetadata(ctx, ctx.normalizedChannel === 'GCASH' ? 'GCASH_VIA_QRPH' : 'QRPH'),
  };

  console.log(`🔳 Creating Maya QRPh payment — amount: ₱${ctx.amountStr}, ref: ${ctx.refNum}, requested=${ctx.normalizedChannel}`);
  console.log(`📤 POST ${MAYA_BASE_URL}/payments/v1/qr/payments`);

  const response = await axios.post(`${MAYA_BASE_URL}/payments/v1/qr/payments`, payload, {
    headers: {
      'Content-Type': 'application/json',
      Authorization: getBasicAuth(MAYA_PUBLIC_KEY),
    },
    timeout: 20000,
  });

  const data = response.data || {};
  const qrString =
    data.qrCodeBody ||
    data.qrCodeString ||
    data.qrCode ||
    data.qrString ||
    '';
  const paymentId = data.id || data.paymentId || ctx.refNum;

  if (!qrString) {
    const error = new Error('Maya did not return a QR payload');
    error.response = { status: 502, data };
    throw error;
  }

  rememberPayment(paymentId, ctx, data);
  await persistPendingBooking(ctx, paymentId, {
    mayaQrPaymentId: paymentId,
    mayaCheckoutId: null,
  });

  return {
    success: true,
    paymentFlow: ctx.normalizedChannel === 'GCASH' ? 'GCASH_VIA_QRPH' : 'QRPH',
    paymentChannel: ctx.normalizedChannel === 'GCASH' ? 'GCASH' : 'QRPH',
    mayaChannelCode: 'QRPH',
    allowedPaymentMethods: ctx.allowedPaymentMethods,
    qr_string: qrString,
    qr_id: paymentId,
    paymentId,
    payment_id: paymentId,
    external_id: ctx.refNum,
    reference_id: data.requestReferenceNumber || ctx.refNum,
    requestReferenceNumber: data.requestReferenceNumber || ctx.refNum,
    amount: data.totalAmount?.value || Number(ctx.amountStr),
    status: mapStatus(data.status),
    expires_at: data.expiresAt || data.expiry || null,
    message:
      ctx.normalizedChannel === 'GCASH'
        ? 'Present this QRPh code for GCash payment. Maya does not expose a separate direct-GCash-only Checkout endpoint.'
        : 'Present this QRPh code for payment.',
  };
}

async function createChannelPayment(req, res, forcedChannel) {
  try {
    if (!MAYA_PUBLIC_KEY) {
      return res.status(500).json({ error: 'MAYA_PUBLIC_KEY not configured' });
    }

    const { amount } = req.body || {};
    if (!amount || amount <= 0) {
      return res.status(400).json({ error: 'amount must be a positive number' });
    }

    const ctx = buildCheckoutContext(req.body, forcedChannel);
    logRequestedMethods(req, ctx.allowedPaymentMethods);

    let result;
    if (ctx.normalizedChannel === 'MAYA') {
      result = await createMayaWalletPayment(ctx);
    } else if (ctx.normalizedChannel === 'QRPH' || ctx.normalizedChannel === 'GCASH') {
      result = await createQrPhPayment(ctx);
    } else {
      result = await createHostedCheckout(ctx);
    }

    return res.json(result);
  } catch (error) {
    console.error('❌ Maya payment create error:', error.response?.data || error.message);
    console.error('❌ Status:', error.response?.status);
    return res.status(error.response?.status || 500).json({
      error: 'Failed to create Maya payment',
      details: error.response?.data || error.message,
    });
  }
}

/**
 * POST /create — Create a Maya Hosted Checkout payment
 * Uses PUBLIC key
 * Endpoint: POST /checkout/v1/checkouts
 * 
 * Body: {
 *   amount: number,              // Amount in PHP
 *   description?: string,        // Payment description
 *   userId?: string,             // Internal user ID (also used as Maya userId hint)
 *   bookingId?: string,          // Internal booking ID
 *   orderId?: string,            // Client order ID, fallback for bookingId
 *   customerName?: string,
 *   customerEmail?: string,
 *   customerPhone?: string,
 *   app?: 'user'|'driver',
 *   type?: 'booking'|'topup',
 *   requestReferenceNumber?: string,
 * }
 */
router.post('/create', rejectPublicMutations, async (req, res) => {
  return createChannelPayment(req, res);
});

router.post('/create-gcash', rejectPublicMutations, (req, res) =>
  createChannelPayment(req, res, 'GCASH')
);

router.post('/create-maya', rejectPublicMutations, (req, res) =>
  createChannelPayment(req, res, 'MAYA')
);

router.post('/create-qrph', rejectPublicMutations, (req, res) =>
  createChannelPayment(req, res, 'QRPH')
);

// ============ REDIRECT PAGES (browser callbacks from Maya Checkout) ============
// ⚠️ These must be declared BEFORE the /:paymentId route below — Express
// matches in order, and without this the literal paths (/success, /failed,
// /cancel) would fall through to /:paymentId and hit Maya's API with
// paymentId="success" which returns PYBY0009 "Wallet does not exist."

router.get('/success', (req, res) => {
  const { ref, userId } = req.query;
  const deepLink = `xicaruser://maya-payment-success?ref=${ref || ''}&userId=${userId || ''}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Payment Successful</title><style>body{margin:0;padding:0;min-height:100vh;background:#14B8A6;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.container{padding:40px}.message{font-size:28px;font-weight:600;margin-bottom:12px}.sub{font-size:16px;opacity:0.9}</style></head><body><div class="container"><div class="message">✅ Payment Successful!</div><div class="sub">You can now close this page and return to the app.</div></div><script>setTimeout(()=>{window.location.href='${deepLink}'},1500);</script></body></html>`);
});

router.get('/failed', (req, res) => {
  const { ref, userId } = req.query;
  const deepLink = `xicaruser://maya-payment-failed?ref=${ref || ''}&userId=${userId || ''}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Payment Failed</title><style>body{margin:0;padding:0;min-height:100vh;background:#f5576c;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.container{padding:40px}.message{font-size:28px;font-weight:600;margin-bottom:12px}.sub{font-size:16px;opacity:0.9}</style></head><body><div class="container"><div class="message">❌ Payment Failed</div><div class="sub">Please try again from the app.</div></div><script>setTimeout(()=>{window.location.href='${deepLink}'},1500);</script></body></html>`);
});

router.get('/cancel', (req, res) => {
  const { ref, userId } = req.query;
  const deepLink = `xicaruser://maya-payment-cancelled?ref=${ref || ''}&userId=${userId || ''}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Payment Cancelled</title><style>body{margin:0;padding:0;min-height:100vh;background:#ff9800;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.container{padding:40px}.message{font-size:28px;font-weight:600;margin-bottom:12px}.sub{font-size:16px;opacity:0.9}</style></head><body><div class="container"><div class="message">⚠️ Payment Cancelled</div><div class="sub">You can try again anytime from the app.</div></div><script>setTimeout(()=>{window.location.href='${deepLink}'},1500);</script></body></html>`);
});

/**
 * GET /rrn/:requestReferenceNumber — Fallback status lookup by merchant ref.
 */
router.get('/rrn/:requestReferenceNumber', rejectPublicMutations, async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }

    const response = await axios.get(
      `${MAYA_BASE_URL}/payments/v1/payment-rrns/${encodeURIComponent(req.params.requestReferenceNumber)}`,
      {
        headers: { Authorization: getBasicAuth(MAYA_SECRET_KEY) },
        timeout: 15000,
      }
    );

    return res.json({
      success: true,
      status: mapStatus(response.data?.paymentStatus || response.data?.status),
      data: response.data,
    });
  } catch (error) {
    console.error('❌ Get Maya payment by RRN error:', error.response?.data || error.message);
    return res.status(error.response?.status || 500).json({
      error: 'Failed to get Maya payment status by reference',
      details: error.response?.data || error.message,
    });
  }
});

/**
 * GET /:paymentId — Get hosted checkout status
 * Uses SECRET key
 * Endpoint: GET /checkout/v1/checkouts/{checkoutId}
 */
router.get('/:paymentId', rejectPublicMutations, async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }

    const { paymentId } = req.params;

    console.log(`🔍 Getting payment status — paymentId: ${paymentId}`);

    const response = await axios.get(
      `${MAYA_BASE_URL}/checkout/v1/checkouts/${paymentId}`,
      {
        headers: {
          'Authorization': getBasicAuth(MAYA_SECRET_KEY),
        },
        timeout: 15000,
      }
    );

    const paymentData = response.data;
    console.log(`📥 Checkout status:`, JSON.stringify(paymentData, null, 2));

    const stored = checkoutStore.get(paymentId);
    if (stored) {
      stored.status = paymentData.paymentStatus || paymentData.status;
      stored.mayaResponse = paymentData;
    }

    res.json({
      success: true,
      paymentId,
      checkoutId: paymentId,
      status: mapStatus(paymentData.paymentStatus || paymentData.status),
      data: paymentData,
      localRecord: stored || null,
    });

  } catch (error) {
    console.error('❌ Get payment error:', error.response?.data || error.message);
    res.status(error.response?.status || 500).json({
      error: 'Failed to get payment status',
      details: error.response?.data || error.message,
    });
  }
});

/**
 * GET / — List all checkouts (debugging)
 */
router.get('/', rejectPublicMutations, (req, res) => {
  const checkouts = Array.from(checkoutStore.values());
  res.json({ total: checkouts.length, checkouts });
});

module.exports = router;
