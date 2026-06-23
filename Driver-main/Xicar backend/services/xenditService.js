const axios = require('axios');

class XenditService {
  constructor() {
    this.secretKey = process.env.XENDIT_SECRET_KEY;
    this.publicKey = process.env.XENDIT_PUBLIC_KEY; // For card tokenization
    this.baseURL = 'https://api.xendit.co';
    
    if (!this.secretKey) {
      throw new Error('XENDIT_SECRET_KEY is required');
    }

    // Create axios instance with SECRET key for most operations
    this.api = axios.create({
      baseURL: this.baseURL,
      headers: {
        'Authorization': `Basic ${Buffer.from(this.secretKey + ':').toString('base64')}`,
        'Content-Type': 'application/json'
      }
    });
    
    // Create axios instance with PUBLIC key for tokenization
    if (this.publicKey) {
      this.publicApi = axios.create({
        baseURL: this.baseURL,
        headers: {
          'Authorization': `Basic ${Buffer.from(this.publicKey + ':').toString('base64')}`,
          'Content-Type': 'application/json'
        }
      });
    }
  }

  // Create payment invoice
  async createInvoice(invoiceData) {
    try {
      const response = await this.api.post('/v2/invoices', invoiceData);
      return response.data;
    } catch (error) {
      console.error('Xendit create invoice error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create invoice');
    }
  }

  // 🔥 Create credit card token (tokenize card details) - USES PUBLIC KEY
  async createCardToken(tokenData) {
    try {
      // Card tokenization requires PUBLIC API key
      const apiToUse = this.publicApi || this.api;
      const response = await apiToUse.post('/credit_card_tokens', tokenData);
      return response.data;
    } catch (error) {
      console.error('Xendit card token error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create card token');
    }
  }

  // Create credit card charge
  async createCardCharge(chargeData) {
    try {
      const response = await this.api.post('/credit_card_charges', chargeData);
      return response.data;
    } catch (error) {
      console.error('Xendit card charge error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create card charge');
    }
  }

  // Get card charge status
  async getCardChargeStatus(chargeId) {
    try {
      const response = await this.api.get(`/credit_card_charges/${chargeId}`);
      return response.data;
    } catch (error) {
      console.error('Xendit get charge error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get charge status');
    }
  }

  // Get invoice status
  async getInvoiceStatus(invoiceId) {
    try {
      const response = await this.api.get(`/v2/invoices/${invoiceId}`);
      return response.data;
    } catch (error) {
      console.error('Xendit get invoice error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get invoice status');
    }
  }

  // Expire invoice
  async expireInvoice(invoiceId) {
    try {
      const response = await this.api.post(`/v2/invoices/${invoiceId}/expire`);
      return response.data;
    } catch (error) {
      console.error('Xendit expire invoice error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to expire invoice');
    }
  }

  // Get payment methods
  async getPaymentMethods() {
    try {
      // Return available payment methods for Philippines
      return {
        cards: ['visa', 'mastercard', 'jcb'],
        ewallets: ['gcash', 'grabpay', 'paymaya'],
        banks: ['bpi', 'bdo', 'unionbank', 'rcbc'],
        otc: ['7eleven', 'cebuana', 'mlhuillier'],
        qr_codes: ['qrph']
      };
    } catch (error) {
      console.error('Xendit get payment methods error:', error);
      throw new Error('Failed to get payment methods');
    }
  }

  // Create E-Wallet Payment (Maya/PayMaya, GrabPay)
  async createEWalletCharge(ewalletData) {
    try {
      const response = await this.api.post('/ewallets/charges', ewalletData);
      return response.data;
    } catch (error) {
      console.error('Xendit e-wallet charge error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create e-wallet charge');
    }
  }

  // Get E-Wallet Charge Status (for Maya/GCash)
  async getEWalletChargeStatus(chargeId) {
    try {
      const response = await this.api.get(`/ewallets/charges/${chargeId}`);
      return response.data;
    } catch (error) {
      console.error('Xendit get e-wallet charge error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get e-wallet charge status');
    }
  }

  // Create QR Code Payment (QRPH) via v3 Payment Requests API
  async createQRCode(qrData) {
    try {
      const response = await this.api.post('/v3/payment_requests', qrData, {
        headers: {
          'api-version': '2024-11-11'
        }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit QR code error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create QR code');
    }
  }

  // Get Payment Request status (v3)
  async getPaymentRequestStatus(paymentRequestId) {
    try {
      const response = await this.api.get(`/v3/payment_requests/${paymentRequestId}`, {
        headers: {
          'api-version': '2024-11-11'
        }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit payment request status error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get payment request status');
    }
  }

  // Create payment method (for saved cards)
  async createPaymentMethod(paymentMethodData) {
    try {
      const response = await this.api.post('/payment_methods', paymentMethodData);
      return response.data;
    } catch (error) {
      console.error('Xendit create payment method error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create payment method');
    }
  }

  // Get customer payment methods
  async getCustomerPaymentMethods(customerId) {
    try {
      const response = await this.api.get('/payment_methods', {
        params: { customer_id: customerId }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit get customer payment methods error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get customer payment methods');
    }
  }

  // Create customer
  async createCustomer(customerData) {
    try {
      const response = await this.api.post('/customers', customerData);
      return response.data;
    } catch (error) {
      console.error('Xendit create customer error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create customer');
    }
  }

  // Get customer
  async getCustomer(customerId) {
    try {
      const response = await this.api.get(`/customers/${customerId}`);
      return response.data;
    } catch (error) {
      console.error('Xendit get customer error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get customer');
    }
  }

  // Create payout (for driver payments)
  async createPayout(payoutData) {
    try {
      const response = await this.api.post('/payouts', payoutData);
      return response.data;
    } catch (error) {
      console.error('Xendit create payout error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create payout');
    }
  }

  // ==================== DRIVER PAYOUT V2 METHODS ====================
  // NEW: For automatic driver withdrawals to GCash, Maya, Banks

  /**
   * Create a payout using Xendit Payouts v2 API
   * Supports: GCash (PH_GCASH), Maya (PH_PAYMAYA), Banks (PH_BDO, PH_BPI, etc.)
   * 
   * @param {Object} payoutData
   * @param {string} payoutData.reference_id - Unique reference ID (e.g., withdrawal request ID)
   * @param {string} payoutData.channel_code - PH_GCASH, PH_PAYMAYA, PH_BDO, PH_BPI, etc.
   * @param {string} payoutData.account_number - Phone number (GCash/Maya) or bank account number
   * @param {string} payoutData.account_holder_name - Name on the account
   * @param {number} payoutData.amount - Amount in PHP
   * @param {string} payoutData.description - Description for the transaction
   * @param {Object} payoutData.metadata - Optional metadata (driverId, etc.)
   */
  async createDriverPayout(payoutData) {
    try {
      const idempotencyKey = `driver-payout-${payoutData.reference_id}-${Date.now()}`;
      
      const response = await this.api.post('/v2/payouts', {
        reference_id: payoutData.reference_id,
        channel_code: payoutData.channel_code,
        channel_properties: {
          account_number: payoutData.account_number,
          account_holder_name: payoutData.account_holder_name
        },
        amount: payoutData.amount,
        description: payoutData.description || 'XICAR Driver Withdrawal',
        currency: 'PHP',
        receipt_notification: payoutData.email ? {
          email_to: [payoutData.email]
        } : undefined,
        metadata: payoutData.metadata || {}
      }, {
        headers: {
          'Idempotency-key': idempotencyKey
        }
      });
      
      console.log('✅ Driver payout created:', response.data.id, 'Status:', response.data.status);
      return response.data;
    } catch (error) {
      console.error('❌ Xendit driver payout error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create driver payout');
    }
  }

  /**
   * Get payout status by ID (v2 API)
   */
  async getDriverPayoutById(payoutId) {
    try {
      const response = await this.api.get(`/v2/payouts/${payoutId}`);
      return response.data;
    } catch (error) {
      console.error('Xendit get driver payout error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get driver payout');
    }
  }

  /**
   * Get payout by reference ID (v2 API)
   * Can return multiple payouts with same reference_id
   */
  async getDriverPayoutByReferenceId(referenceId) {
    try {
      const response = await this.api.get('/v2/payouts', {
        params: { reference_id: referenceId }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit get driver payout by ref error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get driver payout by reference');
    }
  }

  /**
   * Cancel a payout (only if status is ACCEPTED)
   */
  async cancelDriverPayout(payoutId) {
    try {
      const response = await this.api.post(`/v2/payouts/${payoutId}/cancel`);
      console.log('✅ Driver payout cancelled:', payoutId);
      return response.data;
    } catch (error) {
      console.error('Xendit cancel driver payout error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to cancel driver payout');
    }
  }

  /**
   * Get available payout channels for Philippines
   */
  getDriverPayoutChannels() {
    return {
      ewallets: [
        { code: 'PH_GCASH', name: 'GCash', min: 1, max: 50000 },
        { code: 'PH_PAYMAYA', name: 'Maya', min: 1, max: 50000 },
        { code: 'PH_GRABPAY', name: 'GrabPay', min: 1, max: 50000 }
      ],
      banks: [
        { code: 'PH_BDO', name: 'BDO', min: 1, max: 500000 },
        { code: 'PH_BPI', name: 'BPI', min: 1, max: 500000 },
        { code: 'PH_UNIONBANK', name: 'UnionBank', min: 1, max: 500000 },
        { code: 'PH_RCBC', name: 'RCBC', min: 1, max: 500000 },
        { code: 'PH_METROBANK', name: 'Metrobank', min: 1, max: 500000 },
        { code: 'PH_CHINABANK', name: 'Chinabank', min: 1, max: 500000 },
        { code: 'PH_PNB', name: 'PNB', min: 1, max: 500000 },
        { code: 'PH_LANDBANK', name: 'Landbank', min: 1, max: 500000 },
        { code: 'PH_SECURITYBANK', name: 'Security Bank', min: 1, max: 500000 },
        { code: 'PH_EASTWEST', name: 'EastWest Bank', min: 1, max: 500000 }
      ]
    };
  }

  // ==================== END DRIVER PAYOUT V2 METHODS ====================

  // Create refund for Invoice payment
  async createInvoiceRefund(invoiceId, refundData) {
    try {
      const response = await this.api.post(`/v2/invoices/${invoiceId}/refunds`, {
        reason: refundData.reason || 'REQUESTED_BY_CUSTOMER',
        invoice_id: invoiceId,
        amount: refundData.amount // Optional: partial refund amount
      });
      return response.data;
    } catch (error) {
      console.error('Xendit invoice refund error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create invoice refund');
    }
  }

  // Create refund for E-Wallet charge (GCash, Maya, GrabPay)
  // Supports both old e-wallet API (ewc_ charges) and new Payment Request API (pr_ IDs)
  async createEWalletRefund(chargeId, refundData) {
    try {
      let response;
      
      // Check if it's a Payment Request ID (new API) or E-Wallet Charge ID (old API)
      if (chargeId.startsWith('pr-') || chargeId.startsWith('pr_')) {
        // New unified Refund API
        console.log('Using new Xendit Refund API for payment_request_id:', chargeId);
        response = await this.api.post('/refunds', {
          payment_request_id: chargeId,
          amount: refundData.amount,
          reason: refundData.reason || 'REQUESTED_BY_CUSTOMER',
          reference_id: refundData.external_id || `refund-${Date.now()}`,
          currency: 'PHP'
        });
      } else if (chargeId.startsWith('ewc_') || chargeId.startsWith('ewc-')) {
        // Old E-Wallet Charge API - use void/cancel instead of refund
        // E-wallet charges can only be voided, not refunded
        console.log('Using E-Wallet void API for charge_id:', chargeId);
        response = await this.api.post(`/ewallets/charges/${chargeId}/void`, {
          // Void doesn't require additional parameters
        });
      } else {
        // Try the new refund API as fallback
        console.log('Using new Xendit Refund API (fallback) for ID:', chargeId);
        response = await this.api.post('/refunds', {
          payment_request_id: chargeId,
          amount: refundData.amount,
          reason: refundData.reason || 'REQUESTED_BY_CUSTOMER',
          reference_id: refundData.external_id || `refund-${Date.now()}`,
          currency: 'PHP'
        });
      }
      
      return response.data;
    } catch (error) {
      console.error('Xendit e-wallet refund error:', error.response?.status, error.response?.data || error.message);
      
      // If void fails, the charge might already be captured - mark for manual refund
      if (error.response?.status === 400 || error.response?.status === 405) {
        console.log('E-wallet charge cannot be voided/refunded automatically. May need manual processing.');
        return {
          id: null,
          status: 'PENDING_MANUAL',
          message: 'E-wallet refund requires manual processing via Xendit dashboard',
          requires_manual: true
        };
      }
      
      throw new Error(error.response?.data?.message || 'Failed to create e-wallet refund');
    }
  }

  // Create refund for Credit Card charge
  async createCardRefund(chargeId, refundData) {
    try {
      const response = await this.api.post(`/credit_card_charges/${chargeId}/refunds`, {
        amount: refundData.amount,
        external_id: refundData.external_id || `refund-${chargeId}-${Date.now()}`
      });
      return response.data;
    } catch (error) {
      console.error('Xendit card refund error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create card refund');
    }
  }

  // Get refund status
  async getRefundStatus(refundId) {
    try {
      const response = await this.api.get(`/refunds/${refundId}`);
      return response.data;
    } catch (error) {
      console.error('Xendit get refund status error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get refund status');
    }
  }

  // List refunds for a charge
  async listRefunds(chargeId) {
    try {
      const response = await this.api.get('/refunds', {
        params: { charge_id: chargeId }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit list refunds error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to list refunds');
    }
  }

  // ==================== END REFUND METHODS ====================

  // ==================== BALANCE & TRANSACTIONS API ====================
  
  /**
   * Get Xendit account balance
   * Returns the current balance in the Xendit account
   */
  async getBalance(accountType = 'CASH') {
    try {
      const response = await this.api.get('/balance', {
        params: { account_type: accountType }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit get balance error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get balance');
    }
  }

  /**
   * Get all available balances (CASH, HOLDING, TAX)
   */
  async getAllBalances() {
    try {
      const [cash, holding, tax] = await Promise.all([
        this.getBalance('CASH').catch(() => ({ balance: 0 })),
        this.getBalance('HOLDING').catch(() => ({ balance: 0 })),
        this.getBalance('TAX').catch(() => ({ balance: 0 }))
      ]);
      
      return {
        cash: cash,
        holding: holding,
        tax: tax,
        total: (cash.balance || 0) + (holding.balance || 0)
      };
    } catch (error) {
      console.error('Xendit get all balances error:', error.message);
      throw new Error('Failed to get all balances');
    }
  }

  /**
   * Get transactions list from Xendit
   * @param {Object} params - Query parameters
   * @param {string} params.types - Transaction types (comma-separated): PAYMENT, DISBURSEMENT, REFUND, etc.
   * @param {string} params.statuses - Statuses (comma-separated): SUCCESS, PENDING, FAILED
   * @param {string} params.channel_categories - Channel categories: EWALLET, DIRECT_DEBIT, CARD, etc.
   * @param {string} params.created_gte - Created date greater than or equal (ISO 8601)
   * @param {string} params.created_lte - Created date less than or equal (ISO 8601)
   * @param {number} params.limit - Number of results (default 10, max 50)
   * @param {string} params.after_id - For pagination, ID of last transaction
   */
  async getTransactions(params = {}) {
    try {
      const response = await this.api.get('/transactions', {
        params: {
          types: params.types,
          statuses: params.statuses,
          channel_categories: params.channel_categories,
          created: params.created_gte ? `gte:${params.created_gte}` : undefined,
          limit: params.limit || 50,
          after_id: params.after_id,
          currency: 'PHP'
        }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit get transactions error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get transactions');
    }
  }

  /**
   * Get transaction by ID
   */
  async getTransactionById(transactionId) {
    try {
      const response = await this.api.get(`/transactions/${transactionId}`);
      return response.data;
    } catch (error) {
      console.error('Xendit get transaction error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get transaction');
    }
  }

  /**
   * Get all transactions with pagination support (fetches multiple pages)
   * @param {Object} params - Query parameters
   * @param {number} maxPages - Maximum pages to fetch (default 5)
   */
  async getAllTransactions(params = {}, maxPages = 5) {
    try {
      let allTransactions = [];
      let afterId = null;
      let pageCount = 0;
      let hasMore = true;

      while (hasMore && pageCount < maxPages) {
        const response = await this.getTransactions({
          ...params,
          limit: 50,
          after_id: afterId
        });

        if (response.data && response.data.length > 0) {
          allTransactions = allTransactions.concat(response.data);
          afterId = response.data[response.data.length - 1].id;
          hasMore = response.has_more || response.data.length === 50;
        } else {
          hasMore = false;
        }
        
        pageCount++;
      }

      return {
        data: allTransactions,
        total_count: allTransactions.length,
        has_more: hasMore
      };
    } catch (error) {
      console.error('Xendit get all transactions error:', error.message);
      throw new Error('Failed to get all transactions');
    }
  }

  /**
   * Get transaction summary/statistics
   * @param {string} startDate - Start date (ISO 8601)
   * @param {string} endDate - End date (ISO 8601)
   */
  async getTransactionSummary(startDate, endDate) {
    try {
      const transactions = await this.getAllTransactions({
        created_gte: startDate,
        created_lte: endDate
      }, 10);

      // Calculate summary
      const summary = {
        total_transactions: transactions.data.length,
        total_amount: 0,
        by_type: {},
        by_status: {},
        by_channel: {}
      };

      transactions.data.forEach(txn => {
        // Total amount (only successful)
        if (txn.status === 'SUCCESS') {
          summary.total_amount += txn.amount || 0;
        }

        // By type
        const type = txn.type || 'UNKNOWN';
        if (!summary.by_type[type]) {
          summary.by_type[type] = { count: 0, amount: 0 };
        }
        summary.by_type[type].count++;
        summary.by_type[type].amount += txn.amount || 0;

        // By status
        const status = txn.status || 'UNKNOWN';
        if (!summary.by_status[status]) {
          summary.by_status[status] = { count: 0, amount: 0 };
        }
        summary.by_status[status].count++;
        summary.by_status[status].amount += txn.amount || 0;

        // By channel
        const channel = txn.channel_category || txn.channel_code || 'UNKNOWN';
        if (!summary.by_channel[channel]) {
          summary.by_channel[channel] = { count: 0, amount: 0 };
        }
        summary.by_channel[channel].count++;
        summary.by_channel[channel].amount += txn.amount || 0;
      });

      return {
        summary,
        transactions: transactions.data
      };
    } catch (error) {
      console.error('Xendit transaction summary error:', error.message);
      throw new Error('Failed to get transaction summary');
    }
  }

  // ==================== END BALANCE & TRANSACTIONS API ====================

  // Validate webhook signature
  validateWebhookSignature(rawBody, signature, webhookToken) {
    try {
      const crypto = require('crypto');
      const computedSignature = crypto
        .createHmac('sha256', webhookToken)
        .update(rawBody)
        .digest('hex');
      
      return signature === computedSignature;
    } catch (error) {
      console.error('Webhook signature validation error:', error);
      return false;
    }
  }

  // ==================== E-WALLET LINKING (TOKENIZED PAYMENTS) ====================

  /**
   * Link an e-wallet account (GCash/Maya) for tokenized payments.
   * Creates a payment method with reusable = true so the user only authorizes once.
   */
  async linkEWallet({ customerId, channelCode, successRedirectUrl, failureRedirectUrl, cancelRedirectUrl, mobileNumber }) {
    try {
      const channelProperties = {
        success_return_url: successRedirectUrl,
        failure_return_url: failureRedirectUrl,
        ...(mobileNumber ? { mobile_number: mobileNumber } : {})
      };

      // Maya/PayMaya requires cancel_return_url
      if (channelCode === 'PAYMAYA') {
        channelProperties.cancel_return_url = cancelRedirectUrl || failureRedirectUrl;
      }

      const response = await this.api.post('/v2/payment_methods', {
        type: 'EWALLET',
        reusability: 'MULTIPLE_USE',
        customer_id: customerId,
        ewallet: {
          channel_code: channelCode,
          channel_properties: channelProperties
        }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit link e-wallet error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to link e-wallet');
    }
  }

  /**
   * Create a tokenized e-wallet payment using a linked payment method.
   * No redirect needed — charges the linked e-wallet directly.
   */
  async createTokenizedEWalletPayment({ paymentMethodId, referenceId, amount, currency, metadata }) {
    try {
      const response = await this.api.post('/payment_requests', {
        payment_method_id: paymentMethodId,
        reference_id: referenceId,
        amount: amount,
        currency: currency || 'PHP',
        metadata: metadata || {}
      });
      return response.data;
    } catch (error) {
      console.error('Xendit tokenized payment error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create tokenized payment');
    }
  }

  /**
   * Get a payment method by ID (check linking status)
   */
  async getPaymentMethodById(paymentMethodId) {
    try {
      const response = await this.api.get(`/v2/payment_methods/${paymentMethodId}`);
      return response.data;
    } catch (error) {
      console.error('Xendit get payment method error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to get payment method');
    }
  }

  /**
   * List all payment methods for a customer (linked e-wallets + cards)
   */
  async listPaymentMethods(customerId) {
    try {
      const response = await this.api.get('/v2/payment_methods', {
        params: { customer_id: customerId }
      });
      return response.data;
    } catch (error) {
      console.error('Xendit list payment methods error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to list payment methods');
    }
  }

  /**
   * Expire/unlink a payment method
   */
  async expirePaymentMethod(paymentMethodId) {
    try {
      const response = await this.api.post(`/v2/payment_methods/${paymentMethodId}/expire`);
      return response.data;
    } catch (error) {
      console.error('Xendit expire payment method error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to expire payment method');
    }
  }

  // ==================== END E-WALLET LINKING ====================

  // ==================== CARD LINKING (TOKENIZATION) ====================

  /**
   * Link a card for tokenized payments.
   * Creates a CARD payment method with MULTIPLE_USE reusability.
   * User will be redirected to 3DS authentication page.
   */
  async linkCard({ customerId, tokenId, successRedirectUrl, failureRedirectUrl, cancelRedirectUrl }) {
    try {
      const payload = {
        type: 'CARD',
        reusability: 'MULTIPLE_USE',
        customer_id: customerId,
        card: {
          currency: 'PHP',
          channel_properties: {
            success_return_url: successRedirectUrl,
            failure_return_url: failureRedirectUrl,
            cancel_return_url: cancelRedirectUrl || failureRedirectUrl,
          }
        }
      };

      // If we have a token from Xendit.js, include it
      if (tokenId) {
        payload.card.card_information = { token_id: tokenId };
      }

      const response = await this.api.post('/v2/payment_methods', payload);
      return response.data;
    } catch (error) {
      console.error('Xendit link card error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to link card');
    }
  }

  /**
   * Create a tokenized card payment using a linked card.
   * May require 3DS for certain transactions.
   */
  async createTokenizedCardPayment({ paymentMethodId, referenceId, amount, currency, metadata }) {
    try {
      const response = await this.api.post('/payment_requests', {
        payment_method_id: paymentMethodId,
        reference_id: referenceId,
        amount: amount,
        currency: currency || 'PHP',
        metadata: metadata || {}
      });
      return response.data;
    } catch (error) {
      console.error('Xendit tokenized card payment error:', error.response?.data || error.message);
      throw new Error(error.response?.data?.message || 'Failed to create tokenized card payment');
    }
  }

  // ==================== END CARD LINKING ====================

  // Format amount to Xendit format (in smallest currency unit)
  formatAmount(amount) {
    return Math.round(amount * 100); // Convert to cents/centavos
  }

  // Format amount from Xendit format
  parseAmount(amount) {
    return amount / 100; // Convert from cents/centavos
  }
}

module.exports = new XenditService();
