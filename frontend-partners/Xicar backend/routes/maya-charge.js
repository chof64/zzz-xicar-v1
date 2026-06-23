/**
 * Maya Charge Routes — Pay using a Linked Maya Wallet
 * 
 * Endpoints:
 * - POST /create       → Charge a linked Maya wallet
 * - GET /:chargeId     → Get charge status
 */

const express = require('express');
const axios = require('axios');
const admin = require('../config/firebase');
const router = express.Router();

const db = admin.firestore();

const MAYA_BASE_URL = process.env.MAYA_BASE_URL || 'https://pg-sandbox.paymaya.com';
const MAYA_SECRET_KEY = process.env.MAYA_SECRET_KEY;

const chargeStore = new Map();

function getBasicAuth(apiKey) {
  return 'Basic ' + Buffer.from(apiKey + ':').toString('base64');
}

/**
 * POST /create — Charge a linked Maya wallet
 * Uses SECRET key
 */
router.post('/create', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }

    const { linkId, amount, description, requestReferenceNumber, userId, bookingId } = req.body;

    if (!linkId) {
      return res.status(400).json({ error: 'linkId is required' });
    }
    if (!amount || amount <= 0) {
      return res.status(400).json({ error: 'amount must be a positive number' });
    }

    const refNum = requestReferenceNumber || `XP-${(bookingId || userId || 'test').slice(0, 10)}-${Date.now()}`;

    // Maya PayBy link/execute expects `totalAmount.value` (NOT `amount`,
    // which is what Checkout v2 uses). PYBY0001 "totalAmount.value is
    // required" surfaces here if the wrong field name is sent.
    const amountStr = parseFloat(amount).toFixed(2);
    const payload = {
      totalAmount: {
        value: amountStr,
        currency: 'PHP',
      },
      requestReferenceNumber: refNum,
    };

    console.log(`💳 Charging linked Maya wallet — linkId: ${linkId}, amount: ₱${amount}`);
    console.log(`📤 POST ${MAYA_BASE_URL}/payby/v2/paymaya/link/${linkId}/execute`);

    const response = await axios.post(
      `${MAYA_BASE_URL}/payby/v2/paymaya/link/${linkId}/execute`,
      payload,
      {
        headers: {
          'Content-Type': 'application/json',
          'Authorization': getBasicAuth(MAYA_SECRET_KEY),
        },
        timeout: 15000,
      }
    );

    const chargeData = response.data;
    const chargeId = chargeData.id || chargeData.paymentId || refNum;

    console.log(`✅ Charge created — chargeId: ${chargeId}`);
    console.log(`📥 Response:`, JSON.stringify(chargeData, null, 2));

    chargeStore.set(chargeId, {
      chargeId,
      linkId,
      userId,
      bookingId,
      amount,
      requestReferenceNumber: refNum,
      status: chargeData.status || chargeData.paymentStatus,
      createdAt: new Date().toISOString(),
      mayaResponse: chargeData,
    });

    // Persist Maya identifiers on the booking doc (so the refund /
    // void flow can resolve them later). Best-effort; non-fatal.
    if (bookingId) {
      try {
        await db.collection('bookings').doc(bookingId).set({
          mayaPaymentId: chargeId,
          mayaRequestReferenceNumber: refNum,
          mayaChargeType: 'linked',
          paymentProvider: 'maya',
          mayaPaymentStatus:
            (chargeData.status || chargeData.paymentStatus || 'PENDING'),
          mayaCreatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      } catch (e) {
        console.warn(`⚠️  Could not mirror Maya charge to booking ${bookingId}:`, e.message);
      }
    }

    res.json({
      success: true,
      chargeId,
      status: chargeData.status || chargeData.paymentStatus,
      amount,
      requestReferenceNumber: refNum,
      data: chargeData,
    });

  } catch (error) {
    console.error('❌ Charge error:', error.response?.data || error.message);
    console.error('❌ Status:', error.response?.status);
    res.status(error.response?.status || 500).json({
      error: 'Failed to charge linked Maya wallet',
      details: error.response?.data || error.message,
    });
  }
});

/**
 * GET /:chargeId — Get charge status
 */
router.get('/:chargeId', async (req, res) => {
  const { chargeId } = req.params;
  const stored = chargeStore.get(chargeId);

  if (!stored) {
    return res.status(404).json({ error: 'Charge not found in local store' });
  }

  res.json({ success: true, ...stored });
});

/**
 * GET / — List all charges (debugging)
 */
router.get('/', (req, res) => {
  const charges = Array.from(chargeStore.values());
  res.json({ total: charges.length, charges });
});

module.exports = router;
