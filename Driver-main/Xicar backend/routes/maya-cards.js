/**
 * Maya Vault — Pay & Save a Card
 *
 * Endpoints
 * ─────────
 *   POST   /customer                 Create / reuse a Maya customer for a user
 *   POST   /token                    Tokenize a card (PUBLIC key)
 *   POST   /customer/:cid/card       Bind a paymentTokenId to the customer
 *   POST   /customer/:cid/card/:ct/pay   Charge a vaulted card
 *   GET    /list/:userId             List the user's vaulted cards
 *   DELETE /customer/:cid/card/:ct   Unlink / delete a vaulted card
 *
 * Firestore shape
 * ───────────────
 *   users/{uid}.mayaCustomerId = "<customer id>"
 *   users/{uid}/mayaCards/{cardTokenId} = {
 *     cardTokenId, scheme, maskedPan, last4, expiryMonth, expiryYear,
 *     state, linkedAt
 *   }
 */

const express = require('express');
const axios = require('axios');
const admin = require('../config/firebase');
const router = express.Router();

const db = admin.firestore();

const MAYA_BASE_URL = process.env.MAYA_BASE_URL || 'https://pg-sandbox.paymaya.com';
const MAYA_PUBLIC_KEY = process.env.MAYA_PUBLIC_KEY;
const MAYA_SECRET_KEY = process.env.MAYA_SECRET_KEY;

function basic(key) {
  return 'Basic ' + Buffer.from(key + ':').toString('base64');
}

function clean(str) {
  return (str || '').toString().trim();
}

/* ────────────────────────────────────────────────────────────────
 * Browser-facing 3DS callback pages.
 *
 * Maya redirects to these after the cardholder completes / fails /
 * cancels the 3DS challenge. The Flutter WebView intercepts these
 * URLs before navigation, but if for any reason the page actually
 * loads (iOS sometimes finishes the navigation before we can
 * prevent it), we serve a small auto-closing page so the user
 * doesn't see a raw 404.
 * ──────────────────────────────────────────────────────────────── */
function callbackPage(status, title, emoji, color) {
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1"/>
<title>${title}</title>
<style>
  :root{color-scheme:light}
  *{box-sizing:border-box;margin:0;padding:0}
  body{font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;background:#f5f6fa;color:#1a1a1a;min-height:100vh;display:flex;align-items:center;justify-content:center;padding:24px}
  .card{background:#fff;border-radius:24px;padding:40px 28px;max-width:420px;width:100%;text-align:center;box-shadow:0 18px 48px rgba(0,0,0,.08)}
  .icon{width:96px;height:96px;border-radius:50%;margin:0 auto 20px;display:flex;align-items:center;justify-content:center;font-size:48px;background:${color}15;color:${color}}
  h1{font-size:22px;font-weight:700;margin-bottom:10px;letter-spacing:-.3px}
  p{color:#6b7280;font-size:14.5px;line-height:1.5;margin-bottom:24px}
  .tag{display:inline-block;padding:8px 14px;background:#f3f4f6;border-radius:12px;font-size:12px;color:#6b7280;font-weight:600;letter-spacing:.3px}
</style></head><body>
<div class="card">
  <div class="icon">${emoji}</div>
  <h1>${title}</h1>
  <p>You can safely close this window and return to the XICAR app.</p>
  <span class="tag">XICAR · Maya Vault · ${status}</span>
</div>
</body></html>`;
}

router.get('/success', (_req, res) => {
  res.set('Content-Type', 'text/html; charset=utf-8');
  res.send(callbackPage('SUCCESS', 'Payment Confirmed', '✓', '#16a34a'));
});
router.get('/failure', (_req, res) => {
  res.set('Content-Type', 'text/html; charset=utf-8');
  res.send(callbackPage('FAILED', 'Payment Failed', '✕', '#dc2626'));
});
router.get('/cancel', (_req, res) => {
  res.set('Content-Type', 'text/html; charset=utf-8');
  res.send(callbackPage('CANCELLED', 'Payment Cancelled', '◐', '#6b7280'));
});

/* ────────────────────────────────────────────────────────────────
 * POST /customer — create (or reuse) a Maya customer for a user.
 * Body: { userId, firstName, lastName, email, phone }
 * Returns: { customerId }
 * ──────────────────────────────────────────────────────────────── */
router.post('/customer', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }
    const { userId, firstName, lastName, email, phone } = req.body || {};
    if (!userId) return res.status(400).json({ error: 'userId required' });

    // Reuse if we already have one — but verify it still exists on Maya
    // (after a merchant key rotation the stored customer id may be stale).
    const userRef = db.collection('users').doc(userId);
    const userSnap = await userRef.get();
    const existing = userSnap.get('mayaCustomerId');
    if (existing) {
      try {
        await axios.get(
          `${MAYA_BASE_URL}/payments/v1/customers/${existing}`,
          {
            headers: { Authorization: basic(MAYA_SECRET_KEY) },
            timeout: 10000,
          }
        );
        return res.json({ success: true, customerId: existing, reused: true });
      } catch (verifyErr) {
        const code = verifyErr.response?.data?.code;
        if (code === 'PY0023' || verifyErr.response?.status === 404) {
          console.warn(`🧾 [maya/cards] stale customer ${existing} for user=${userId} — recreating`);
          // Clear stale id + any vaulted cards tied to old merchant
          await userRef.set({ mayaCustomerId: admin.firestore.FieldValue.delete() }, { merge: true });
          try {
            const oldCards = await userRef.collection('mayaCards').get();
            const batch = db.batch();
            oldCards.forEach(d => batch.delete(d.ref));
            if (!oldCards.empty) await batch.commit();
            console.warn(`🧾 [maya/cards] cleared ${oldCards.size} stale card(s) for user=${userId}`);
          } catch (_) {}
          // fall through to create a fresh one below
        } else {
          throw verifyErr;
        }
      }
    }

    const payload = {
      firstName: clean(firstName) || 'XICAR',
      lastName: clean(lastName) || 'User',
      contact: {
        email: clean(email) || `xicar+${userId}@xicar.ph`,
        phone: phone ? clean(phone) : undefined,
      },
    };

    const resp = await axios.post(
      `${MAYA_BASE_URL}/payments/v1/customers`,
      payload,
      {
        headers: {
          'Content-Type': 'application/json',
          Authorization: basic(MAYA_SECRET_KEY),
        },
        timeout: 15000,
      }
    );

    const customerId = resp.data?.id;
    if (!customerId) {
      return res
        .status(502)
        .json({ error: 'Maya did not return a customer id', details: resp.data });
    }

    await userRef.set({ mayaCustomerId: customerId }, { merge: true });
    res.json({ success: true, customerId, reused: false, data: resp.data });
  } catch (err) {
    console.error('❌ /maya/cards/customer:', err.response?.data || err.message);
    res.status(err.response?.status || 500).json({
      error: 'Failed to create Maya customer',
      details: err.response?.data || err.message,
    });
  }
});

/* ────────────────────────────────────────────────────────────────
 * POST /token — tokenize card details with Maya Vault.
 *
 * ⚠️  This endpoint proxies raw PAN to Maya using the PUBLIC key.
 *      The request body stays encrypted in transit (HTTPS) and the
 *      card is never persisted server-side. Only the resulting
 *      paymentTokenId is kept by the client.
 *
 * Body: { card: { number, expMonth, expYear, cvc } }
 * ──────────────────────────────────────────────────────────────── */
router.post('/token', async (req, res) => {
  try {
    if (!MAYA_PUBLIC_KEY) {
      return res.status(500).json({ error: 'MAYA_PUBLIC_KEY not configured' });
    }
    const { card } = req.body || {};
    if (!card || !card.number || !card.expMonth || !card.expYear || !card.cvc) {
      return res
        .status(400)
        .json({ error: 'card.{number, expMonth, expYear, cvc} required' });
    }

    const payload = {
      card: {
        number: clean(card.number).replace(/\s+/g, ''),
        expMonth: clean(card.expMonth),
        expYear: clean(card.expYear),
        cvc: clean(card.cvc),
      },
    };

    const resp = await axios.post(
      `${MAYA_BASE_URL}/payments/v1/payment-tokens`,
      payload,
      {
        headers: {
          'Content-Type': 'application/json',
          Authorization: basic(MAYA_PUBLIC_KEY),
        },
        timeout: 15000,
      }
    );

    res.json({ success: true, data: resp.data });
  } catch (err) {
    console.error('❌ /maya/cards/token:', err.response?.data || err.message);
    res.status(err.response?.status || 500).json({
      error: 'Failed to tokenize card',
      details: err.response?.data || err.message,
    });
  }
});

/* ────────────────────────────────────────────────────────────────
 * POST /customer/:cid/card — bind a paymentTokenId to the customer.
 * Body: { userId, paymentTokenId, redirectUrl, isDefault }
 * Persists the card to Firestore on success.
 * ──────────────────────────────────────────────────────────────── */
router.post('/customer/:cid/card', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }
    const { cid } = req.params;
    console.log(`🧾 [maya/cards] bind card → customer=${cid} user=${req.body?.userId || 'n/a'}`);
    const {
      userId,
      paymentTokenId,
      isDefault = true,
      redirectSuccessUrl = 'https://apixicar.xicar.net/maya/card/success',
      redirectFailureUrl = 'https://apixicar.xicar.net/maya/card/failure',
      redirectCancelUrl = 'https://apixicar.xicar.net/maya/card/cancel',
      // Hints from client so we can persist last4/scheme even if Maya's
      // bind response doesn't include them.
      last4: clientLast4,
      scheme: clientScheme,
      expMonth: clientExpMonth,
      expYear: clientExpYear,
    } = req.body || {};
    if (!cid || !paymentTokenId) {
      return res
        .status(400)
        .json({ error: 'customerId + paymentTokenId required' });
    }

    // Server-side duplicate guard: if the user already has a vaulted
    // card with the same last4, short-circuit before asking Maya to
    // vault another copy.
    if (userId && clientLast4) {
      try {
        const existingSnap = await db
          .collection('users')
          .doc(userId)
          .collection('mayaCards')
          .where('last4', '==', String(clientLast4))
          .limit(1)
          .get();
        if (!existingSnap.empty) {
          const doc = existingSnap.docs[0];
          const d = doc.data() || {};
          console.log(`🧾 [maya/cards] duplicate last4=${clientLast4} existing=${doc.id}`);
          return res.json({
            success: true,
            duplicate: true,
            cardTokenId: doc.id,
            data: { card: d },
          });
        }
      } catch (e) {
        console.warn('⚠️  [maya/cards] duplicate lookup failed:', e.message);
      }
    }

    const payload = {
      paymentTokenId,
      isDefault: !!isDefault,
      redirectUrl: {
        success: redirectSuccessUrl,
        failure: redirectFailureUrl,
        cancel: redirectCancelUrl,
      },
    };

    const resp = await axios.post(
      `${MAYA_BASE_URL}/payments/v1/customers/${cid}/cards`,
      payload,
      {
        headers: {
          'Content-Type': 'application/json',
          Authorization: basic(MAYA_SECRET_KEY),
        },
        timeout: 20000,
      }
    );

    const data = resp.data || {};
    const cardTokenId = data.cardTokenId || data.id;
    // Log the shape once so we can confirm which fields Maya returns.
    console.log('🧾 [maya/cards] bind response keys:', Object.keys(data), 'card keys:', data.card ? Object.keys(data.card) : 'n/a');

    if (userId && cardTokenId) {
      const c = data.card || {};
      // Maya's bind response can use several different field names — we
      // check all of them and fall back to the client-provided hints.
      const maskedPan =
        c.maskedPan ||
        c.number ||
        c.cardNumber ||
        c.pan ||
        null;
      const rawLast4 =
        (maskedPan && maskedPan.replace(/\D/g, '').slice(-4)) ||
        String(clientLast4 || '').slice(-4) ||
        null;
      const rawScheme =
        c.scheme ||
        c.cardType ||
        c.brand ||
        c.type ||
        (clientScheme ? String(clientScheme).toUpperCase() : null);
      await db
        .collection('users')
        .doc(userId)
        .collection('mayaCards')
        .doc(cardTokenId)
        .set(
          {
            cardTokenId,
            customerId: cid,
            scheme: rawScheme || 'CARD',
            maskedPan: maskedPan || (rawLast4 ? `•••• •••• •••• ${rawLast4}` : null),
            last4: rawLast4,
            expiryMonth: c.expiryMonth || clientExpMonth || null,
            expiryYear: c.expiryYear || clientExpYear || null,
            state: data.state || 'VERIFIED',
            isDefault: !!isDefault,
            linkedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      console.log(`🧾 [maya/cards] persisted users/${userId}/mayaCards/${cardTokenId} scheme=${rawScheme} last4=${rawLast4}`);
    } else {
      console.warn(`⚠️  [maya/cards] bind succeeded but NOT persisted — userId=${userId} cardTokenId=${cardTokenId}`);
    }

    res.json({ success: true, cardTokenId, data });
  } catch (err) {
    const errData = err.response?.data;
    console.error(
      '❌ /maya/cards/customer/:cid/card:',
      errData || err.message
    );
    // PY0023 = customer doesn't exist on Maya (common after merchant key rotation).
    // Clear the stale mayaCustomerId so next /customer call recreates it.
    if (errData?.code === 'PY0023' && req.body?.userId) {
      try {
        await db
          .collection('users')
          .doc(req.body.userId)
          .set({ mayaCustomerId: admin.firestore.FieldValue.delete() }, { merge: true });
        // Also wipe any orphaned cards from the old merchant
        const oldCards = await db
          .collection('users')
          .doc(req.body.userId)
          .collection('mayaCards')
          .get();
        if (!oldCards.empty) {
          const batch = db.batch();
          oldCards.forEach(d => batch.delete(d.ref));
          await batch.commit();
        }
        console.warn(`🧾 [maya/cards] cleared stale customer+cards for user=${req.body.userId}`);
      } catch (_) {}
      return res.status(409).json({
        error: 'Customer not found on current merchant — cleared. Please retry linking.',
        code: 'CUSTOMER_STALE',
        details: errData,
      });
    }
    res.status(err.response?.status || 500).json({
      error: 'Failed to link card to customer',
      details: errData || err.message,
    });
  }
});

/* ────────────────────────────────────────────────────────────────
 * POST /customer/:cid/card/:ct/pay — charge a vaulted card.
 * Body: { amount, bookingId, requestReferenceNumber, userId }
 * ──────────────────────────────────────────────────────────────── */
router.post('/customer/:cid/card/:ct/pay', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }
    const { cid, ct } = req.params;
    const { amount, bookingId, requestReferenceNumber, userId } = req.body || {};
    console.log(`🧾 [maya/cards] charge → customer=${cid} cardToken=${ct?.slice(0, 12)}… user=${userId} amount=${amount} bookingId=${bookingId}`);
    if (!cid || !ct) {
      return res
        .status(400)
        .json({ error: 'customerId + cardTokenId required in path' });
    }
    if (!amount || amount <= 0) {
      return res.status(400).json({ error: 'amount must be positive' });
    }

    const refNum =
      requestReferenceNumber ||
      `XC-${(bookingId || userId || 'card').toString().slice(0, 10)}-${Date.now()}`;

    const payload = {
      totalAmount: {
        amount: parseFloat(amount).toFixed(2),
        currency: 'PHP',
      },
      requestReferenceNumber: refNum,
      metadata: bookingId ? { bookingId } : undefined,
      redirectUrl: {
        success: 'https://apixicar.xicar.net/maya/card/success',
        failure: 'https://apixicar.xicar.net/maya/card/failure',
        cancel: 'https://apixicar.xicar.net/maya/card/cancel',
      },
    };
    console.log(`🧾 [maya/cards] charge payload ref=${refNum} amount=${payload.totalAmount.amount} PHP`);

    const resp = await axios.post(
      `${MAYA_BASE_URL}/payments/v1/customers/${cid}/cards/${ct}/payments`,
      payload,
      {
        headers: {
          'Content-Type': 'application/json',
          Authorization: basic(MAYA_SECRET_KEY),
        },
        timeout: 30000,
      }
    );

    const data = resp.data || {};
    const paymentId = data.id || data.paymentId;
    const statusLabel = (data.status || data.paymentStatus || 'PENDING').toString();
    console.log(`🧾 [maya/cards] charge response status=${resp.status} paymentId=${paymentId} mayaStatus=${statusLabel} keys=${Object.keys(data).join(',')}`);

    if (bookingId) {
      try {
        await db.collection('bookings').doc(bookingId).set(
          {
            mayaPaymentId: paymentId || null,
            mayaRequestReferenceNumber: refNum,
            mayaChargeType: 'vaulted_card',
            mayaPaymentStatus: statusLabel.toUpperCase(),
            paymentProvider: 'maya',
            mayaCreatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        console.log(`🧾 [maya/cards] mirrored paymentId=${paymentId} → bookings/${bookingId}`);
      } catch (e) {
        console.warn(`⚠️  booking mirror failed: ${e.message}`);
      }
    }

    res.json({
      success: true,
      paymentId,
      status: statusLabel,
      amount,
      requestReferenceNumber: refNum,
      data,
    });
  } catch (err) {
    console.error('❌ /maya/cards/pay:', err.response?.data || err.message);
    res.status(err.response?.status || 500).json({
      error: 'Failed to charge vaulted card',
      details: err.response?.data || err.message,
    });
  }
});

/* ────────────────────────────────────────────────────────────────
 * GET /payment/:paymentId — poll a Maya payment's current status.
 * Used by the client after 3DS completes to confirm PAYMENT_SUCCESS.
 * ──────────────────────────────────────────────────────────────── */
router.get('/payment/:paymentId', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }
    const { paymentId } = req.params;
    if (!paymentId) return res.status(400).json({ error: 'paymentId required' });
    const resp = await axios.get(
      `${MAYA_BASE_URL}/payments/v1/payments/${paymentId}`,
      {
        headers: {
          Authorization: basic(MAYA_SECRET_KEY),
        },
        timeout: 15000,
      }
    );
    const data = resp.data || {};
    const statusLabel = (data.status || data.paymentStatus || 'PENDING').toString();
    console.log(`🧾 [maya/cards] poll paymentId=${paymentId} status=${statusLabel} isPaid=${data.isPaid}`);
    res.json({
      success: true,
      paymentId,
      status: statusLabel,
      isPaid: data.isPaid === true,
      data,
    });
  } catch (err) {
    console.error('❌ /maya/cards/payment poll:', err.response?.data || err.message);
    res.status(err.response?.status || 500).json({
      error: 'Failed to fetch payment status',
      details: err.response?.data || err.message,
    });
  }
});

/* ────────────────────────────────────────────────────────────────
 * POST /payment/:paymentId/void — void a Maya vault payment.
 *
 * Mirrors exactly what /api/maya/refund/void does on ride cancel
 * (which works): POST /payments/v1/payments/{id}/voids with an
 * ASCII `reason` and the secret key. No multi-attempt fallback —
 * Maya chokes on non-ASCII (em-dash etc.) with a misleading PY0044.
 *
 * Body: { reason?: string }
 * ──────────────────────────────────────────────────────────────── */
router.post('/payment/:paymentId/void', async (req, res) => {
  if (!MAYA_SECRET_KEY) {
    return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
  }
  const { paymentId } = req.params;
  if (!paymentId) return res.status(400).json({ error: 'paymentId required' });

  // Sanitize: strip non-ASCII (Maya rejects em-dashes / smart quotes
  // with PY0044 "Payment is invalid") and clamp to 512 chars.
  const rawReason = (req.body?.reason || 'Card verification auto refund').toString();
  const reason = rawReason
    .replace(/[\u2013\u2014]/g, '-')   // en/em dashes → hyphen
    .replace(/[\u2018\u2019]/g, "'")   // smart quotes
    .replace(/[\u201C\u201D]/g, '"')
    .replace(/[^\x20-\x7E]/g, '')      // strip anything else non-ASCII
    .trim()
    .slice(0, 512) || 'Card verification auto refund';

  console.log(`🧾 [maya/cards] void → paymentId=${paymentId} reason="${reason}"`);

  try {
    const resp = await axios.post(
      `${MAYA_BASE_URL}/payments/v1/payments/${paymentId}/voids`,
      { reason },
      {
        headers: {
          'Content-Type': 'application/json',
          Authorization: basic(MAYA_SECRET_KEY),
        },
        timeout: 15000,
      }
    );
    const data = resp.data || {};
    console.log(`✅ [maya/cards] void OK id=${data.id} status=${data.status}`);
    return res.json({
      success: true,
      method: 'voids',
      paymentId,
      voidId: data.id || null,
      status: (data.status || 'SUCCESS').toString(),
      data,
    });
  } catch (err) {
    const details = err.response?.data || err.message;
    console.error('❌ /maya/cards/void:', details);
    return res.status(err.response?.status || 500).json({
      success: false,
      error: 'Failed to void payment',
      details,
    });
  }
});

/* ────────────────────────────────────────────────────────────────
 * GET /list/:userId — list a user's vaulted cards (Firestore).
 * ──────────────────────────────────────────────────────────────── */
router.get('/list/:userId', async (req, res) => {
  try {
    const { userId } = req.params;
    if (!userId) return res.status(400).json({ error: 'userId required' });

    const snap = await db
      .collection('users')
      .doc(userId)
      .collection('mayaCards')
      .orderBy('linkedAt', 'desc')
      .get();

    const cards = snap.docs.map((d) => d.data());
    res.json({ success: true, total: cards.length, cards });
  } catch (err) {
    console.error('❌ /maya/cards/list:', err.message);
    res.status(500).json({ error: err.message });
  }
});

/* ────────────────────────────────────────────────────────────────
 * DELETE /customer/:cid/card/:ct — unlink a vaulted card.
 * Body: { userId }
 * ──────────────────────────────────────────────────────────────── */
router.delete('/customer/:cid/card/:ct', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }
    const { cid, ct } = req.params;
    const { userId } = req.body || {};

    // Maya delete endpoint (best-effort; some environments 404 this).
    try {
      await axios.delete(
        `${MAYA_BASE_URL}/payments/v1/customers/${cid}/cards/${ct}`,
        {
          headers: { Authorization: basic(MAYA_SECRET_KEY) },
          timeout: 10000,
        }
      );
    } catch (e) {
      console.warn('⚠️  Maya delete card failed (continuing):', e.response?.status);
    }

    if (userId) {
      try {
        await db
          .collection('users')
          .doc(userId)
          .collection('mayaCards')
          .doc(ct)
          .delete();
      } catch (_) {}
    }

    res.json({ success: true });
  } catch (err) {
    console.error('❌ /maya/cards delete:', err.message);
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;
