const express = require('express');
const router = express.Router();
const xenditService = require('../services/xenditService');

// ==================== ADMIN WITHDRAW ENDPOINT ====================

/**
 * POST /api/admin/withdraw
 * Admin direct withdrawal to GCash, Maya, or Bank
 * 
 * Body:
 * - amount: Amount to withdraw (in PHP)
 * - channelCode: PH_GCASH, PH_PAYMAYA, PH_GRABPAY, or bank code
 * - accountNumber: Phone number or bank account number
 * - accountHolderName: Name on the account
 * - email: Optional email for receipt
 */
router.post('/withdraw', async (req, res) => {
  try {
    const {
      amount,
      channelCode,
      accountNumber,
      accountHolderName,
      email
    } = req.body;

    // Validate required fields
    if (!amount || !channelCode || !accountNumber || !accountHolderName) {
      return res.status(400).json({
        success: false,
        error: 'Missing required fields: amount, channelCode, accountNumber, accountHolderName'
      });
    }

    // Validate amount
    if (amount < 1) {
      return res.status(400).json({
        success: false,
        error: 'Minimum withdrawal amount is ₱1'
      });
    }

    // Check balance first
    const balances = await xenditService.getAllBalances();
    const cashBalance = balances.cash?.balance || 0;
    if (cashBalance < amount) {
      return res.status(400).json({
        success: false,
        error: `Insufficient balance. Available: ₱${cashBalance}`
      });
    }

    const referenceId = `admin-withdraw-${Date.now()}`;

    // Create payout via Xendit
    const payoutResult = await xenditService.createDriverPayout({
      reference_id: referenceId,
      channel_code: channelCode,
      account_number: accountNumber,
      account_holder_name: accountHolderName,
      amount: amount,
      description: `Admin Withdrawal - ${referenceId}`,
      email: email,
      metadata: {
        type: 'admin_withdrawal',
        initiatedBy: 'admin_panel'
      }
    });

    console.log(`✅ Admin withdrawal initiated: ${payoutResult.id}`);

    res.json({
      success: true,
      message: 'Withdrawal initiated successfully',
      payout: {
        id: payoutResult.id,
        status: payoutResult.status,
        amount: payoutResult.amount,
        estimatedArrival: payoutResult.estimated_arrival_time
      }
    });

  } catch (error) {
    console.error('❌ Admin withdrawal error:', error);
    res.status(500).json({
      success: false,
      error: error.message || 'Failed to process withdrawal'
    });
  }
});

// ==================== BALANCE ENDPOINTS ====================

/**
 * GET /api/admin/balance
 * Get Xendit account balance
 */
router.get('/balance', async (req, res) => {
  try {
    const { account_type } = req.query;
    
    if (account_type) {
      // Get specific balance type
      const balance = await xenditService.getBalance(account_type);
      return res.json({
        success: true,
        data: balance
      });
    }
    
    // Get all balances
    const balances = await xenditService.getAllBalances();
    res.json({
      success: true,
      data: balances,
      timestamp: new Date().toISOString()
    });
  } catch (error) {
    console.error('Get balance error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to get balance',
      message: error.message
    });
  }
});

// ==================== TRANSACTIONS ENDPOINTS ====================

/**
 * GET /api/admin/transactions
 * Get Xendit transactions with optional filters
 * 
 * Query params:
 * - types: PAYMENT, DISBURSEMENT, REFUND (comma-separated)
 * - statuses: SUCCESS, PENDING, FAILED (comma-separated)
 * - channel_categories: EWALLET, CARD, DIRECT_DEBIT, QR_CODE, OVER_THE_COUNTER, VIRTUAL_ACCOUNT
 * - start_date: ISO 8601 date (e.g., 2024-01-01T00:00:00Z)
 * - end_date: ISO 8601 date
 * - limit: Number of results (default 50, max 50)
 * - after_id: For pagination
 */
router.get('/transactions', async (req, res) => {
  try {
    const {
      types,
      statuses,
      channel_categories,
      start_date,
      end_date,
      limit,
      after_id
    } = req.query;

    const transactions = await xenditService.getTransactions({
      types,
      statuses,
      channel_categories,
      created_gte: start_date,
      created_lte: end_date,
      limit: limit ? parseInt(limit) : 50,
      after_id
    });

    res.json({
      success: true,
      data: transactions.data || transactions,
      has_more: transactions.has_more,
      timestamp: new Date().toISOString()
    });
  } catch (error) {
    console.error('Get transactions error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to get transactions',
      message: error.message
    });
  }
});

/**
 * GET /api/admin/transactions/all
 * Get ALL transactions (multiple pages) with optional filters
 */
router.get('/transactions/all', async (req, res) => {
  try {
    const {
      types,
      statuses,
      channel_categories,
      start_date,
      end_date,
      max_pages
    } = req.query;

    const transactions = await xenditService.getAllTransactions({
      types,
      statuses,
      channel_categories,
      created_gte: start_date,
      created_lte: end_date
    }, max_pages ? parseInt(max_pages) : 5);

    res.json({
      success: true,
      data: transactions.data,
      total_count: transactions.total_count,
      has_more: transactions.has_more,
      timestamp: new Date().toISOString()
    });
  } catch (error) {
    console.error('Get all transactions error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to get all transactions',
      message: error.message
    });
  }
});

/**
 * GET /api/admin/transactions/:id
 * Get a specific transaction by ID
 */
router.get('/transactions/:id', async (req, res) => {
  try {
    const { id } = req.params;
    const transaction = await xenditService.getTransactionById(id);

    res.json({
      success: true,
      data: transaction
    });
  } catch (error) {
    console.error('Get transaction error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to get transaction',
      message: error.message
    });
  }
});

/**
 * GET /api/admin/transactions/summary
 * Get transaction summary/statistics for a date range
 * 
 * Query params:
 * - start_date: ISO 8601 date (required)
 * - end_date: ISO 8601 date (required)
 */
router.get('/summary', async (req, res) => {
  try {
    const { start_date, end_date } = req.query;

    if (!start_date || !end_date) {
      return res.status(400).json({
        success: false,
        error: 'start_date and end_date are required'
      });
    }

    const summary = await xenditService.getTransactionSummary(start_date, end_date);

    res.json({
      success: true,
      data: summary,
      timestamp: new Date().toISOString()
    });
  } catch (error) {
    console.error('Get summary error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to get transaction summary',
      message: error.message
    });
  }
});

// ==================== PAYOUT CHANNELS ====================

/**
 * GET /api/admin/payout-channels
 * Get available payout channels for driver withdrawals
 */
router.get('/payout-channels', async (req, res) => {
  try {
    const channels = xenditService.getDriverPayoutChannels();
    res.json({
      success: true,
      data: channels
    });
  } catch (error) {
    console.error('Get payout channels error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to get payout channels',
      message: error.message
    });
  }
});

module.exports = router;
