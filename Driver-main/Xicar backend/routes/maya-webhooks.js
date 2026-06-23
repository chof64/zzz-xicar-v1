/**
 * Maya Webhook Routes
 * 
 * Handles callbacks from Maya Manager for:
 * - Checkout: success, failure, dropout
 * - Payment: success, failed, expired
 * - One-time payment: success, failure, dropout
 * - Authorized
 * 
 * Webhook URL to register in Maya Manager:
 *   https://apixicar.xicar.net/api/maya/webhooks
 */

const express = require('express');
const admin = require('../config/firebase');
const router = express.Router();

const db = admin.firestore();

/**
 * Detect whether this Maya event is a wallet top-up by inspecting the
 * requestReferenceNumber prefix or metadata.type. Top-ups created by
 * `/api/maya/topup/create` always start with `XCT-`.
 */
function isTopUpEvent(event) {
  const ref = event?.requestReferenceNumber || '';
  if (ref.startsWith('XCT-')) return true;
  const metaType = event?.metadata?.type;
  if (metaType === 'wallet_topup') return true;
  return false;
}

/**
 * Credit a passenger or driver wallet for a successful Maya top-up.
 * Also writes a transactions record (for users) or DriversWallet entries
 * (for drivers) so the in-app history shows the top-up.
 */
async function creditTopUpWallet(event) {
  const refNum = event?.requestReferenceNumber || null;
  const amountRaw =
    event?.totalAmount?.value ??
    event?.totalAmount?.amount ??
    event?.amount ??
    null;
  const amount = parseFloat(amountRaw);
  if (!refNum || !amount || amount <= 0) {
    console.warn('⚠️  Top-up webhook missing refNum/amount, skipping credit');
    return;
  }

  // Idempotency: only credit once per refNum.
  const topupRef = db.collection('mayaTopups').doc(refNum);
  const topupDoc = await topupRef.get();

  let userId = topupDoc.exists ? topupDoc.data().userId : event?.metadata?.userId;
  let userType = topupDoc.exists
    ? topupDoc.data().userType
    : event?.metadata?.userType || 'user';

  if (!userId) {
    console.warn(`⚠️  Top-up ${refNum}: cannot resolve userId, skipping credit`);
    return;
  }

  if (topupDoc.exists && topupDoc.data().status === 'SUCCESS') {
    console.log(`↪️  Top-up ${refNum} already credited, skipping`);
    return;
  }

  const paymentMethod = (event?.fundSource?.type || 'Maya').toUpperCase();

  try {
    if (userType === 'driver') {
      const riderRef = db.collection('riders').doc(userId);
      const riderDoc = await riderRef.get();
      if (!riderDoc.exists) {
        console.warn(`⚠️  driver ${userId} not found for top-up ${refNum}`);
        return;
      }
      const data = riderDoc.data();
      const prevBal = Number(data.walletBalance || 0);
      const driverName = data.fullName || data.name || 'Unknown Driver';

      await riderRef.update({
        walletBalance: admin.firestore.FieldValue.increment(amount),
        availableBalance: admin.firestore.FieldValue.increment(amount),
        lastTopUp: admin.firestore.FieldValue.serverTimestamp(),
        lastTopUpAmount: amount,
      });

      const txn = {
        type: 'topup',
        amount,
        description: `Wallet Top-up via ${paymentMethod}`,
        paymentMethod,
        paymentId: event.paymentId || event.id || null,
        orderId: refNum,
        previousBalance: prevBal,
        newBalance: prevBal + amount,
        timestamp: new Date().toISOString(),
        createdAt: new Date().toISOString(),
        status: 'completed',
      };
      await db.collection('DriversWallet').doc(userId).set(
        {
          driverId: userId,
          driverName,
          currentBalance: prevBal + amount,
          totalTopUps: admin.firestore.FieldValue.increment(amount),
          lastTopUpAmount: amount,
          lastTopUpDate: admin.firestore.FieldValue.serverTimestamp(),
          transactions: admin.firestore.FieldValue.arrayUnion(txn),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      await db.collection('DriversWalletTransactions').add({
        driverId: userId,
        driverName,
        ...txn,
        timestamp: admin.firestore.Timestamp.now(),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      await db.collection('Revenue').add({
        type: 'driver_topup',
        amount,
        driverId: userId,
        driverName,
        description: `Driver Wallet Top-up via ${paymentMethod}`,
        paymentMethod,
        paymentId: event.paymentId || event.id || null,
        orderId: refNum,
        previousBalance: prevBal,
        newBalance: prevBal + amount,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
        status: 'completed',
      });
      console.log(`💰 Driver wallet credited via Maya top-up: ${userId} +₱${amount}`);
    } else {
      const userRef = db.collection('users').doc(userId);
      await userRef.update({
        walletBalance: admin.firestore.FieldValue.increment(amount),
        lastTopUp: admin.firestore.FieldValue.serverTimestamp(),
        lastTopUpAmount: amount,
      });
      await userRef.collection('transactions').add({
        type: 'topup',
        amount,
        description: `Wallet Top-up via ${paymentMethod}`,
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
        method: paymentMethod,
        orderId: refNum,
      });
      console.log(`💰 User wallet credited via Maya top-up: ${userId} +₱${amount}`);
    }

    await topupRef.set(
      {
        refNum,
        userId,
        userType,
        amount,
        status: 'SUCCESS',
        paymentMethod,
        paymentId: event.paymentId || event.id || null,
        completedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
  } catch (e) {
    console.error(`❌ Failed to credit top-up ${refNum}:`, e);
  }
}

/**
 * Try to resolve the internal bookingId from a Maya event.
 * Our requestReferenceNumber format is `XC-<bookingId[:10]>-<timestamp>`,
 * so we search bookings whose id starts with the encoded prefix.
 */
async function resolveBookingId(event) {
  // If we ever start sending `metadata.bookingId`, prefer that.
  const metaId =
    event?.metadata?.bookingId ||
    event?.metadata?.internalBookingId ||
    null;
  if (metaId) return metaId;

  const ref = event?.requestReferenceNumber || '';
  // Pattern: XC-<first10OfBookingId>-<ts>
  const m = /^XC-([A-Za-z0-9_-]{1,12})-/.exec(ref);
  if (!m) return null;
  const prefix = m[1];

  try {
    // Firestore doesn't support prefix search on doc IDs directly, but since
    // bookings use auto IDs, we look by the `mayaRequestReferenceNumber`
    // field if it was stored at create time. Fall back to a narrow scan.
    const byRef = await admin
      .firestore()
      .collection('bookings')
      .where('mayaRequestReferenceNumber', '==', ref)
      .limit(1)
      .get();
    if (!byRef.empty) return byRef.docs[0].id;

    // Last resort: scan recent bookings and match doc-id prefix.
    const recent = await admin
      .firestore()
      .collection('bookings')
      .orderBy('createdAt', 'desc')
      .limit(50)
      .get();
    const hit = recent.docs.find((d) => d.id.startsWith(prefix));
    return hit ? hit.id : null;
  } catch (e) {
    console.warn('⚠️  resolveBookingId failed:', e.message);
    return null;
  }
}

async function persistMayaPayment(event, bookingId, statusLabel) {
  if (!bookingId) return;
  const update = {
    mayaPaymentId: event.paymentId || event.id || null,
    mayaTransactionReferenceNo:
      event.transactionReferenceNumber ||
      event.transactionReferenceNo ||
      event.id ||
      null,
    mayaRequestReferenceNumber: event.requestReferenceNumber || null,
    mayaPaymentStatus: statusLabel,
    mayaUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  if (statusLabel === 'SUCCESS') {
    update.isPaid = true;
    update.paidAt = admin.firestore.FieldValue.serverTimestamp();
  }
  try {
    await admin
      .firestore()
      .collection('bookings')
      .doc(bookingId)
      .set(update, { merge: true });
    console.log(`📝 Booking ${bookingId} updated with Maya status ${statusLabel}`);
  } catch (e) {
    console.warn(`⚠️  Failed to persist Maya event to booking ${bookingId}:`, e.message);
  }
}

/**
 * POST / — Universal Maya webhook handler
 * Maya sends webhook events here for all configured event types.
 */
router.post('/', async (req, res) => {
  const event = req.body;

  console.log('📩 Maya Webhook received:');
  console.log(`   Event ID: ${event.id || 'N/A'}`);
  console.log(`   Status: ${event.status || event.paymentStatus || 'N/A'}`);
  console.log(`   Reference: ${event.requestReferenceNumber || 'N/A'}`);
  console.log(`   Amount: ${event.totalAmount?.value || event.totalAmount?.amount || event.amount || 'N/A'}`);
  console.log(`   Full payload:`, JSON.stringify(event, null, 2));

  // Determine event type from status
  const status = (event.status || event.paymentStatus || '').toUpperCase();
  const topUp = isTopUpEvent(event);
  const bookingId = topUp ? null : await resolveBookingId(event);

  switch (status) {
    case 'CHECKOUT_SUCCESS':
    case 'ONE_TIME_PAYMENT_SUCCESS':
    case 'PAYMENT_SUCCESS':
    case 'SUCCESS':
      console.log('✅ Maya Payment SUCCESS');
      if (topUp) {
        await creditTopUpWallet(event);
      } else {
        await persistMayaPayment(event, bookingId, 'SUCCESS');
      }
      break;

    case 'CHECKOUT_FAILURE':
    case 'ONE_TIME_PAYMENT_FAILURE':
    case 'PAYMENT_FAILED':
    case 'FAILED':
    case 'FAILURE':
      console.log('❌ Maya Payment FAILED');
      if (topUp) {
        try {
          await db.collection('mayaTopups').doc(event.requestReferenceNumber).set(
            { status: 'FAILED', failedAt: admin.firestore.FieldValue.serverTimestamp() },
            { merge: true },
          );
        } catch (_) {}
      } else {
        await persistMayaPayment(event, bookingId, 'FAILED');
      }
      break;

    case 'PAYMENT_EXPIRED':
    case 'EXPIRED':
      console.log('⏰ Maya Payment EXPIRED');
      if (topUp) {
        try {
          await db.collection('mayaTopups').doc(event.requestReferenceNumber).set(
            { status: 'EXPIRED', expiredAt: admin.firestore.FieldValue.serverTimestamp() },
            { merge: true },
          );
        } catch (_) {}
      } else {
        await persistMayaPayment(event, bookingId, 'EXPIRED');
      }
      break;

    case 'AUTHORIZED':
      console.log('🔐 Maya Payment AUTHORIZED');
      if (!topUp) await persistMayaPayment(event, bookingId, 'AUTHORIZED');
      break;

    case 'CHECKOUT_DROPOUT':
    case 'ONE_TIME_PAYMENT_DROPOUT':
    case 'DROPOUT':
      console.log('🚪 Maya Checkout DROPOUT');
      if (topUp) {
        try {
          await db.collection('mayaTopups').doc(event.requestReferenceNumber).set(
            { status: 'DROPOUT', droppedAt: admin.firestore.FieldValue.serverTimestamp() },
            { merge: true },
          );
        } catch (_) {}
      } else {
        await persistMayaPayment(event, bookingId, 'DROPOUT');
      }
      break;

    default:
      console.log(`⚠️ Unknown Maya webhook status: ${status}`);
      break;
  }

  // Always respond 200 to acknowledge receipt
  res.status(200).json({ received: true, status, bookingId });
});

/**
 * GET / — Verify webhook endpoint is active
 */
router.get('/', (req, res) => {
  res.json({
    service: 'Maya Webhooks',
    status: 'active',
    url: 'https://apixicar.xicar.net/api/maya/webhooks',
    supportedEvents: [
      'CHECKOUT_SUCCESS', 'CHECKOUT_FAILURE', 'CHECKOUT_DROPOUT',
      'PAYMENT_SUCCESS', 'PAYMENT_FAILED', 'PAYMENT_EXPIRED',
      'ONE_TIME_PAYMENT_SUCCESS', 'ONE_TIME_PAYMENT_FAILURE', 'ONE_TIME_PAYMENT_DROPOUT',
      'AUTHORIZED',
    ],
  });
});

module.exports = router;
