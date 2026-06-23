/**
 * Maya Refund / Cancel Payment
 * 
 * For PayBy wallet payments, use the Cancel Payment API:
 * POST /payments/v1/payments/{paymentId}/cancel
 * Uses SECRET key with Basic Auth
 * 
 * Routes:
 * - POST /cancel   → Cancel/refund a Maya payment
 */

const express = require('express');
const axios = require('axios');
const admin = require('../config/firebase');
const maya = require('../config/maya');
const router = express.Router();

const MAYA_BASE_URL = maya.baseUrl;
const MAYA_SECRET_KEY = maya.secretKey;

function getBasicAuth(apiKey) {
  return maya.basicAuth(apiKey);
}

/**
 * POST /cancel — Cancel/Refund a Maya Payment
 * Uses SECRET key
 * Endpoint: POST /payments/v1/payments/{paymentId}/cancel
 * 
 * Body: {
 *   paymentId: string,     // Maya payment ID
 *   reason?: string,       // Reason for refund
 *   bookingId?: string,    // Internal booking ID (for logging)
 * }
 */
router.post('/cancel', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }

    const { paymentId, reason, bookingId } = req.body;

    if (!paymentId) {
      return res.status(400).json({ error: 'paymentId is required' });
    }

    console.log(`🔄 Maya Refund — paymentId: ${paymentId}, bookingId: ${bookingId || 'N/A'}, reason: ${reason || 'N/A'}`);
    console.log(`📤 POST ${MAYA_BASE_URL}/payments/v1/payments/${paymentId}/cancel`);

    const response = await axios.post(
      `${MAYA_BASE_URL}/payments/v1/payments/${paymentId}/cancel`,
      {},
      {
        headers: {
          'Content-Type': 'application/json',
          'Authorization': getBasicAuth(MAYA_SECRET_KEY),
        },
        timeout: 15000,
      }
    );

    const data = response.data;
    console.log(`✅ Maya payment cancelled — paymentId: ${paymentId}`, JSON.stringify(data, null, 2));

    res.json({
      success: true,
      paymentId,
      status: 'cancelled',
      data,
      message: 'Maya payment cancelled/refunded successfully',
    });

  } catch (error) {
    const errData = error.response?.data || error.message;
    const errStatus = error.response?.status;
    console.error(`❌ Maya refund error — paymentId: ${req.body?.paymentId}, status: ${errStatus}`, errData);

    // If payment is already completed/captured, it may not be cancellable
    // In that case, mark for manual refund via Maya Business Manager
    if (errStatus === 400 || errStatus === 422) {
      console.log(`⚠️ Maya payment ${req.body?.paymentId} cannot be cancelled — may already be captured. Requires manual refund via Maya Business Manager.`);
      res.status(200).json({
        success: false,
        paymentId: req.body?.paymentId,
        status: 'requires_manual',
        requires_manual: true,
        message: 'Payment cannot be cancelled automatically. Refund must be processed manually via Maya Business Manager.',
        error: errData,
      });
    } else {
      res.status(errStatus || 500).json({
        error: 'Failed to cancel Maya payment',
        details: errData,
      });
    }
  }
});

/**
 * POST /void — Void a Maya card/checkout transaction (P3 API)
 *
 * Endpoint: POST {MAYA_P3_URL}/void
 * Docs: https://developers.maya.ph/reference/void
 *
 * Use this for CARD and MAYA CHECKOUT payments that have NOT yet settled
 * (i.e. same-business-day cancel). It is instant and fee-free — perfect for
 * the "user cancelled before a driver was assigned" flow.
 *
 * For PayBy wallet payments (linked wallet charge) this will typically fail
 * with 4xx; on failure we automatically fall back to POST /cancel which hits
 * the PayBy cancellation endpoint. If that also fails (already captured /
 * settled) we return `requires_manual: true` so the client can credit the
 * XICAR wallet instead and the ops team can process a manual refund.
 *
 * Body: {
 *   transactionReferenceNo: string, // required — from original Maya txn
 *   paymentId?: string,             // optional — PayBy paymentId for fallback
 *   reason?: string,                // human-readable, ≤ 512 chars
 *   reasonCode?: string,            // "00"..."04", default "00"
 *   bookingId?: string,             // internal — for logs / reconciliation
 *   requestReferenceNo?: string,    // 12–36 chars, auto-generated if missing
 * }
 */
router.post('/void', async (req, res) => {
  let {
    transactionReferenceNo,
    paymentId,
    reason,
    reasonCode,
    bookingId,
    requestReferenceNo,
    amount,
  } = req.body || {};

  if (!MAYA_SECRET_KEY) {
    return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
  }

  // ── Resolve Maya IDs from the booking doc if only bookingId was given ──
  // This lets the Flutter client call /void with just {bookingId, reason} and
  // the server will fetch the stored Maya payment identifiers written by the
  // Maya webhook when the payment originally succeeded.
  if (bookingId) {
    try {
      const snap = await admin
        .firestore()
        .collection('bookings')
        .doc(bookingId)
        .get();
      if (snap.exists) {
        const b = snap.data() || {};
        transactionReferenceNo =
          transactionReferenceNo ||
          b.mayaTransactionReferenceNo ||
          b.mayaRequestReferenceNumber;
        paymentId = paymentId || b.mayaPaymentId;
        // Maya PayBy /refunds requires totalAmount. Pull it from the booking
        // doc (falls back to the request-supplied amount) so a successful
        // cancel/refund never blocks waiting for the client to send it.
        amount = amount || b.fare || b.totalFare || b.amount;
      }
    } catch (e) {
      console.warn(`⚠️  Could not read booking ${bookingId} for Maya void:`, e.message);
    }
  }

  if (!transactionReferenceNo && !paymentId) {
    return res.status(400).json({
      error:
        'Unable to void: no transactionReferenceNo, paymentId or resolvable bookingId provided',
    });
  }

  // Validate reasonCode against Maya's allowed enum
  const allowedCodes = ['00', '01', '02', '03', '04'];
  const code = allowedCodes.includes(reasonCode) ? reasonCode : '00';

  // Build a unique reference tag for P3
  const refNo =
    requestReferenceNo ||
    `XC-VOID-${(bookingId || transactionReferenceNo || paymentId || 'n')
      .toString()
      .slice(0, 12)}-${Date.now()}`.slice(0, 36);

  // Maya P3 URL — separate from the PG base (uses pg-sandbox for sandbox)
  const P3_BASE =
    process.env.MAYA_P3_URL ||
    (MAYA_BASE_URL.includes('sandbox')
      ? 'https://pg-sandbox.paymaya.com/p3'
      : 'https://pg.paymaya.com/p3');

  // ────────────────────────────────────────────────────────────────────
  // Strategy:
  //
  //   Current Maya Checkout payments are hosted checkout transactions, while
  //   older records may still be PayBy wallet payments. Try the safest path
  //   first, then fall back for legacy payment shapes:
  //
  //     1. Payments /voids → same-day void for eligible checkout/card charges
  //     2. PayBy /cancel   → legacy PayBy, only if PENDING/AUTHORIZED
  //     3. PayBy /refunds  → legacy captured PayBy payments
  //     4. P3 /void        → alternate checkout/card path (different
  //                          product, requires a key with P3 scope — we attempt
  //                          it as a last resort; if the key doesn't have
  //                          scope Maya returns K007 and we surface the
  //                          requires_manual flag).
  //
  //   Error codes we key off:
  //     PY0010  — "Failed to process payment" (not cancellable — already captured)
  //     K007    — "Invalid key scope" (key lacks P3 permissions)
  //   In both cases we try the next strategy rather than giving up.
  // ────────────────────────────────────────────────────────────────────

  const attempts = [];

  // ── Attempt 0: Payments /voids (Vault cards before cutoff — uses secret key) ──
  // This is the correct endpoint for Maya Vault (saved card) charges. The
  // Maya payment object's `canVoid: true` flag is set on captured same-day
  // card payments. /cancel and /refunds don't work for this shape.
  if (paymentId) {
    try {
      console.log(`🔄 Maya refund step 0 — /payments/${paymentId}/voids (secret key)`);
      const voidsResp = await axios.post(
        `${MAYA_BASE_URL}/payments/v1/payments/${paymentId}/voids`,
        {
          reason: (reason || 'User cancelled').toString().slice(0, 512),
        },
        {
          headers: {
            'Content-Type': 'application/json',
            Authorization: getBasicAuth(MAYA_SECRET_KEY),
          },
          timeout: 15000,
        },
      );
      console.log(`✅ Maya /voids ok`, JSON.stringify(voidsResp.data, null, 2));

      if (bookingId) {
        try {
          await admin
            .firestore()
            .collection('bookings')
            .doc(bookingId)
            .update({
              refundStatus: 'refunded',
              refundMethod: 'maya_voids',
              refundedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
        } catch (e) {
          console.warn(`⚠️  Could not mark booking ${bookingId} as refunded:`, e.message);
        }
      }

      return res.json({
        success: true,
        refunded: true,
        method: 'maya_voids',
        paymentId,
        status: 'voided',
        data: voidsResp.data,
        message: 'Maya payment voided successfully',
      });
    } catch (error) {
      const errStatus = error.response?.status;
      const errData = error.response?.data || error.message;
      attempts.push({ step: 'maya_voids', status: errStatus, error: errData });
      console.warn(`⚠️  Maya /voids failed — status ${errStatus}`, errData);
      // Fall through to /cancel.
    }
  }

  // ── Attempt 1: PayBy /cancel (works only on non-captured payments) ──
  if (paymentId) {
    try {
      console.log(`🔄 Maya refund step 1/3 — PayBy /cancel (paymentId: ${paymentId})`);
      const cancelResp = await axios.post(
        `${MAYA_BASE_URL}/payments/v1/payments/${paymentId}/cancel`,
        {},
        {
          headers: {
            'Content-Type': 'application/json',
            Authorization: getBasicAuth(MAYA_SECRET_KEY),
          },
          timeout: 15000,
        },
      );
      console.log(`✅ PayBy cancel ok`, JSON.stringify(cancelResp.data, null, 2));

      if (bookingId) {
        try {
          await admin
            .firestore()
            .collection('bookings')
            .doc(bookingId)
            .update({
              refundStatus: 'refunded',
              refundMethod: 'maya_payby_cancel',
              refundedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
        } catch (e) {
          console.warn(`⚠️  Could not mark booking ${bookingId} as refunded:`, e.message);
        }
      }

      return res.json({
        success: true,
        refunded: true,
        method: 'payby_cancel',
        paymentId,
        status: 'cancelled',
        data: cancelResp.data,
        message: 'Maya PayBy payment cancelled successfully',
      });
    } catch (error) {
      const errStatus = error.response?.status;
      const errData = error.response?.data || error.message;
      attempts.push({ step: 'payby_cancel', status: errStatus, error: errData });
      console.warn(`⚠️  PayBy cancel failed — status ${errStatus}`, errData);
      // Fall through to /refunds (the payment is already captured).
    }
  }

  // ── Attempt 2: PayBy /refunds (captured / PAYMENT_SUCCESS payments) ──
  if (paymentId) {
    try {
      // Maya requires totalAmount on refunds. If we still don't have it
      // (e.g. booking doc didn't have `fare`), fetch the original payment
      // from Maya to get the authoritative amount.
      if (!amount) {
        try {
          const pay = await axios.get(
            `${MAYA_BASE_URL}/payments/v1/payments/${paymentId}`,
            {
              headers: { Authorization: getBasicAuth(MAYA_SECRET_KEY) },
              timeout: 10000,
            },
          );
          amount =
            pay.data?.amount ||
            pay.data?.totalAmount?.value ||
            pay.data?.totalAmount?.amount;
          console.log(`ℹ️  Fetched Maya payment amount: ₱${amount}`);
        } catch (e) {
          console.warn(`⚠️  Could not fetch Maya payment ${paymentId}:`, e.message);
        }
      }

      if (!amount) {
        attempts.push({
          step: 'payby_refund',
          status: 'skipped',
          error: 'no amount resolvable for refund',
        });
        throw new Error('SKIP_REFUND');
      }

      console.log(
        `🔄 Maya refund step 2/3 — PayBy /refunds (paymentId: ${paymentId}, amount: ₱${amount})`,
      );
      const refundRef = `XC-RF-${(bookingId || paymentId).toString().slice(0, 10)}-${Date.now()}`.slice(0, 36);
      const refundResp = await axios.post(
        `${MAYA_BASE_URL}/payments/v1/payments/${paymentId}/refunds`,
        {
          totalAmount: {
            amount: parseFloat(amount).toFixed(2),
            currency: 'PHP',
          },
          reason: (reason || 'User cancelled').toString().slice(0, 512),
          requestReferenceNumber: refundRef,
        },
        {
          headers: {
            'Content-Type': 'application/json',
            Authorization: getBasicAuth(MAYA_SECRET_KEY),
          },
          timeout: 20000,
        },
      );
      console.log(`✅ PayBy refund ok`, JSON.stringify(refundResp.data, null, 2));

      if (bookingId) {
        try {
          await admin
            .firestore()
            .collection('bookings')
            .doc(bookingId)
            .update({
              refundStatus: 'refunded',
              refundMethod: 'maya_payby_refund',
              refundedAt: admin.firestore.FieldValue.serverTimestamp(),
              mayaRefundRef: refundRef,
              mayaRefundId: refundResp.data?.refundId || refundResp.data?.id || null,
            });
        } catch (e) {
          console.warn(`⚠️  Could not mark booking ${bookingId} as refunded:`, e.message);
        }
      }

      return res.json({
        success: true,
        refunded: true,
        method: 'payby_refund',
        paymentId,
        status: 'refunded',
        requestReferenceNo: refundRef,
        data: refundResp.data,
        message: 'Maya PayBy payment refunded successfully',
      });
    } catch (error) {
      if (error.message !== 'SKIP_REFUND') {
        const errStatus = error.response?.status;
        const errData = error.response?.data || error.message;
        attempts.push({ step: 'payby_refund', status: errStatus, error: errData });
        console.warn(`⚠️  PayBy refund failed — status ${errStatus}`, errData);
      }
      // Fall through to P3 /void (last resort).
    }
  }

  // ── Attempt 3: P3 /void (card / checkout pre-settlement — needs P3 key scope) ──
  if (transactionReferenceNo) {
    try {
      console.log(
        `🔄 Maya refund step 3/3 — P3 /void (txnRef: ${transactionReferenceNo}, ref: ${refNo})`,
      );
      const voidResp = await axios.post(
        `${P3_BASE}/void`,
        {
          transactionReferenceNo,
          reason: (reason || 'User cancelled').toString().slice(0, 512),
          reasonCode: code,
        },
        {
          headers: {
            'Content-Type': 'application/json',
            Accept: 'application/json',
            Authorization: getBasicAuth(MAYA_SECRET_KEY),
            'Request-Reference-No': refNo,
            'X-Idempotency-Key': refNo,
          },
          timeout: 15000,
          validateStatus: (s) => s === 200 || s === 202,
        },
      );
      console.log(
        `✅ Maya P3 void ok — status ${voidResp.status}`,
        JSON.stringify(voidResp.data, null, 2),
      );

      if (bookingId) {
        try {
          await admin
            .firestore()
            .collection('bookings')
            .doc(bookingId)
            .update({
              refundStatus: 'refunded',
              refundMethod: 'maya_void',
              refundedAt: admin.firestore.FieldValue.serverTimestamp(),
              mayaVoidRef: refNo,
            });
        } catch (e) {
          console.warn(`⚠️  Could not mark booking ${bookingId} as refunded:`, e.message);
        }
      }

      return res.json({
        success: true,
        refunded: true,
        method: 'p3_void',
        transactionReferenceNo,
        status: voidResp.status === 202 ? 'pending' : 'voided',
        requestReferenceNo: refNo,
        data: voidResp.data,
        message:
          voidResp.status === 202
            ? 'Maya void accepted and is being processed'
            : 'Maya payment voided successfully',
      });
    } catch (error) {
      const errStatus = error.response?.status;
      const errData = error.response?.data || error.message;
      attempts.push({ step: 'p3_void', status: errStatus, error: errData });
      console.warn(`⚠️  Maya P3 /void failed — status ${errStatus}`, errData);
    }
  }

  // ── All three strategies exhausted → manual refund required ──
  console.warn(
    `❌ Maya auto-refund failed for booking ${bookingId || 'N/A'}, paymentId ${paymentId ||
      'N/A'} — manual refund required. Attempts:`,
    JSON.stringify(attempts, null, 2),
  );

  if (bookingId) {
    try {
      await admin
        .firestore()
        .collection('bookings')
        .doc(bookingId)
        .update({
          refundStatus: 'requires_manual',
          refundAttempts: attempts,
          refundFailedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    } catch (_) {}
  }

  return res.status(200).json({
    success: false,
    requires_manual: true,
    paymentId,
    transactionReferenceNo,
    attempts,
    message:
      'Unable to auto-refund Maya payment. Please process a manual refund via Maya Business Manager.',
  });
});

module.exports = router;
