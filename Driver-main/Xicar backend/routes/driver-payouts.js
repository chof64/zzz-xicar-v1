  const express = require('express');
const router = express.Router();
const xenditService = require('../services/xenditService');
const admin = require('../config/firebase');

const db = admin.firestore();

/**
 * GET /api/driver-payouts/channels
 * Get available payout channels (GCash, Maya, Banks)
 */
router.get('/channels', (req, res) => {
  try {
    const channels = xenditService.getDriverPayoutChannels();
    res.json({
      success: true,
      channels
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      error: error.message
    });
  }
});

/**
 * POST /api/driver-payouts/withdraw
 * Process a driver OR passenger withdrawal request
 * 
 * Body:
 * - driverId OR userId: User's Firebase UID (supports both driver and passenger apps)
 * - withdrawalId: ID of the withdrawal request in Firestore
 * - amount: Amount to withdraw (in PHP)
 * - channelCode: PH_GCASH, PH_PAYMAYA, or bank code
 * - accountNumber: Phone number or bank account number
 * - accountHolderName: Name on the account
 * - email: Optional email for receipt
 */
router.post('/withdraw', async (req, res) => {
  try {
    const {
      driverId,
      userId, // Support passenger app
      withdrawalId,
      amount,
      channelCode,
      accountNumber,
      accountHolderName,
      email
    } = req.body;

    // Support both driverId (driver app) and userId (passenger app)
    const requesterId = driverId || userId;

    // Validate required fields
    if (!requesterId || !withdrawalId || !amount || !channelCode || !accountNumber || !accountHolderName) {
      return res.status(400).json({
        success: false,
        error: 'Missing required fields: driverId/userId, withdrawalId, amount, channelCode, accountNumber, accountHolderName'
      });
    }

    // Validate amount
    if (amount < 1) {
      return res.status(400).json({
        success: false,
        error: 'Minimum withdrawal amount is ₱1'
      });
    }

    // Check Xendit balance before proceeding
    try {
      const balances = await xenditService.getAllBalances();
      const cashBalance = balances.cash?.balance || 0;
      if (cashBalance < amount) {
        console.log(`⚠️ Xendit balance too low for withdrawal: ₱${cashBalance} < ₱${amount}`);
        return res.status(400).json({
          success: false,
          error: `Payout system temporarily unavailable. Please try again later.`,
          code: 'INSUFFICIENT_PLATFORM_BALANCE'
        });
      }
    } catch (balanceError) {
      console.error('⚠️ Failed to check Xendit balance:', balanceError.message);
      // Don't block the withdrawal if balance check fails — let Xendit handle it
    }

    // Get the withdrawal request from Firestore
    const withdrawalRef = db.collection('payoutRequest').doc(withdrawalId);
    const withdrawalDoc = await withdrawalRef.get();

    if (!withdrawalDoc.exists) {
      return res.status(404).json({
        success: false,
        error: 'Withdrawal request not found'
      });
    }

    const withdrawalData = withdrawalDoc.data();

    // Verify the user owns this withdrawal request (support both driverId and userId fields)
    const ownerMatch = (withdrawalData.driverId === requesterId) || (withdrawalData.userId === requesterId);
    if (!ownerMatch) {
      return res.status(403).json({
        success: false,
        error: 'Unauthorized: This withdrawal request belongs to another user'
      });
    }

    // Check if already processed
    if (withdrawalData.status === 'completed') {
      return res.status(400).json({
        success: false,
        error: 'This withdrawal has already been processed'
      });
    }

    if (withdrawalData.status === 'processing') {
      return res.status(400).json({
        success: false,
        error: 'This withdrawal is currently being processed'
      });
    }

    // Update status to processing
    await withdrawalRef.update({
      status: 'processing',
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      channelCode: channelCode,
      accountNumber: accountNumber,
      accountHolderName: accountHolderName
    });

    // Calculate processing fee server-side (source of truth)
    // Fee: ₱10 disbursement + ₱1.20 VAT + 2.3% Xendit fee
    const DISBURSEMENT_FEE = 10.0;
    const VAT_FEE = 1.2;
    const XENDIT_FEE_PERCENT = 2.3;
    const flatFee = DISBURSEMENT_FEE + VAT_FEE; // ₱11.20
    const percentFee = amount * (XENDIT_FEE_PERCENT / 100);
    const totalFee = flatFee + percentFee;
    const payoutAmount = Math.round((amount - totalFee) * 100) / 100; // Round to 2 decimals

    if (payoutAmount <= 0) {
      await withdrawalRef.update({
        status: 'failed',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        lastError: 'Amount too small after fees'
      });
      return res.status(400).json({
        success: false,
        error: 'Amount is too small after processing fees'
      });
    }

    console.log(`💰 Withdrawal: ₱${amount} → Fee: ₱${totalFee.toFixed(2)} → Payout: ₱${payoutAmount.toFixed(2)}`);

    // Update Firestore with server-calculated fee
    await withdrawalRef.update({
      processingFee: totalFee,
      netAmount: payoutAmount,
      feeType: 'flat_plus_percent',
      feeBreakdown: {
        disbursementFee: DISBURSEMENT_FEE,
        vatFee: VAT_FEE,
        xenditFeePercent: XENDIT_FEE_PERCENT,
        xenditFeeAmount: percentFee,
        totalFee: totalFee
      }
    });

    // Create payout via Xendit v2 API — send NET amount (after fee deduction)
    const payoutResult = await xenditService.createDriverPayout({
      reference_id: withdrawalId,
      channel_code: channelCode,
      account_number: accountNumber,
      account_holder_name: accountHolderName,
      amount: payoutAmount,
      description: `XICAR Withdrawal - ${withdrawalId}`,
      email: email,
      metadata: {
        userId: requesterId,
        driverId: driverId || null,
        withdrawalId: withdrawalId,
        userName: withdrawalData.driverName || withdrawalData.userName || 'Unknown',
        originalAmount: amount,
        fee: totalFee
      }
    });

    // Update withdrawal request with Xendit payout ID
    await withdrawalRef.update({
      xenditPayoutId: payoutResult.id,
      xenditStatus: payoutResult.status,
      xenditEstimatedArrival: payoutResult.estimated_arrival_time,
      updatedAt: admin.firestore.FieldValue.serverTimestamp()
    });

    console.log(`✅ Driver payout initiated: ${payoutResult.id} for driver ${driverId}`);

    res.json({
      success: true,
      message: 'Withdrawal request submitted successfully',
      payout: {
        id: payoutResult.id,
        status: payoutResult.status,
        amount: payoutResult.amount,
        estimatedArrival: payoutResult.estimated_arrival_time
      }
    });

  } catch (error) {
    console.error('❌ Driver withdrawal error:', error);

    // If there's an error, revert status to pending
    if (req.body.withdrawalId) {
      try {
        await db.collection('payoutRequest').doc(req.body.withdrawalId).update({
          status: 'pending',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          lastError: error.message
        });
      } catch (revertError) {
        console.error('Failed to revert withdrawal status:', revertError);
      }
    }

    res.status(500).json({
      success: false,
      error: error.message || 'Failed to process withdrawal'
    });
  }
});

/**
 * GET /api/driver-payouts/status/:payoutId
 * Get the status of a payout
 */
router.get('/status/:payoutId', async (req, res) => {
  try {
    const { payoutId } = req.params;

    const payout = await xenditService.getDriverPayoutById(payoutId);

    res.json({
      success: true,
      payout: {
        id: payout.id,
        status: payout.status,
        amount: payout.amount,
        channelCode: payout.channel_code,
        estimatedArrival: payout.estimated_arrival_time,
        created: payout.created,
        updated: payout.updated,
        failureCode: payout.failure_code || null
      }
    });

  } catch (error) {
    console.error('Get payout status error:', error);
    res.status(500).json({
      success: false,
      error: error.message
    });
  }
});

/**
 * POST /api/driver-payouts/cancel/:payoutId
 * Cancel a pending payout (only if status is ACCEPTED)
 */
router.post('/cancel/:payoutId', async (req, res) => {
  try {
    const { payoutId } = req.params;
    const { withdrawalId } = req.body;

    const payout = await xenditService.cancelDriverPayout(payoutId);

    // Update Firestore if withdrawalId provided
    if (withdrawalId) {
      const withdrawalRef = db.collection('payoutRequest').doc(withdrawalId);
      const withdrawalDoc = await withdrawalRef.get();

      if (withdrawalDoc.exists) {
        const withdrawalData = withdrawalDoc.data();

        // Refund the amount back to the correct collection
        if (withdrawalData.userId && !withdrawalData.driverId) {
          // User/passenger withdrawal — refund to users collection
          await db.collection('users').doc(withdrawalData.userId).update({
            walletBalance: admin.firestore.FieldValue.increment(withdrawalData.amount),
            pendingWithdrawal: admin.firestore.FieldValue.increment(-withdrawalData.amount)
          });
        } else {
          // Driver withdrawal — refund to riders collection
          await db.collection('riders').doc(withdrawalData.driverId).update({
            availableBalance: admin.firestore.FieldValue.increment(withdrawalData.amount),
            pendingWithdrawal: admin.firestore.FieldValue.increment(-withdrawalData.amount)
          });
        }

        // Update withdrawal request
        await withdrawalRef.update({
          status: 'cancelled',
          xenditStatus: 'CANCELLED',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          cancelledAt: admin.firestore.FieldValue.serverTimestamp()
        });
      }
    }

    res.json({
      success: true,
      message: 'Payout cancelled successfully',
      payout: {
        id: payout.id,
        status: payout.status
      }
    });

  } catch (error) {
    console.error('Cancel payout error:', error);
    res.status(500).json({
      success: false,
      error: error.message
    });
  }
});

module.exports = router;
