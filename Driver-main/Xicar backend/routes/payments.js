const express = require('express');
const router = express.Router();
const xenditService = require('../services/xenditService');
const { v4: uuidv4 } = require('uuid');
const admin = require('../config/firebase');

const db = admin.firestore();

// Create payment link for ride
router.post('/create-payment', async (req, res) => {
  try {
    const {
      amount,
      orderId,
      customerName,
      customerEmail,
      customerPhone,
      description,
      rideDetails,
      app, // 'user' or 'driver' - determines redirect deep link scheme
      type // 'booking' or 'topup' - determines redirect page
    } = req.body;

    // Validation
    if (!amount || !orderId || !customerName || !customerEmail) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount, orderId, customerName, and customerEmail are required'
      });
    }

    // Create payment link using Xendit
    const baseUrl = process.env.FRONTEND_URL || 'https://apixicar.xicar.net';
    const isDriver = app === 'driver';
    const successPath = type === 'booking' ? '/payment/booking-success' : (isDriver ? '/driver-payment/success' : '/payment/success');
    const failedPath = type === 'booking' ? '/payment/booking-failed' : (isDriver ? '/driver-payment/failed' : '/payment/failed');
    const paymentData = {
      external_id: `xicar-${orderId}-${uuidv4()}`,
      amount: amount,
      payer_email: customerEmail,
      description: description || `XICAR Ride Payment - Order #${orderId}`,
      invoice_duration: 3600, // 1 hour expiry
      success_redirect_url: `${baseUrl}${successPath}?order_id=${orderId}`,
      failure_redirect_url: `${baseUrl}${failedPath}?order_id=${orderId}`,
      customer: {
        given_names: customerName,
        email: customerEmail,
        mobile_number: customerPhone || ''
      },
      items: [
        {
          name: 'XICAR Ride Service',
          quantity: 1,
          price: amount,
          category: 'Transportation'
        }
      ],
      fees: [{
        type: 'Convenience Fee',
        value: Math.round(amount * 0.029) // 2.9% processing fee
      }]
    };

    const result = await xenditService.createInvoice(paymentData);

    res.status(200).json({
      success: true,
      payment_url: result.invoice_url,
      payment_id: result.id,
      external_id: result.external_id,
      amount: result.amount,
      expiry_date: result.expiry_date,
      status: result.status
    });

  } catch (error) {
    console.error('Payment creation error:', error);
    res.status(500).json({
      error: 'Payment creation failed',
      message: error.message || 'Unable to create payment link'
    });
  }
});

// Create credit card payment
router.post('/create-card-payment', async (req, res) => {
  try {
    const {
      amount,
      orderId,
      cardToken,
      customerName,
      customerEmail,
      cvn,
      description
    } = req.body;

    // Validation
    if (!amount || !orderId || !cardToken || !customerName || !customerEmail) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount, orderId, cardToken, customerName, and customerEmail are required'
      });
    }

    const chargeData = {
      token_id: cardToken,
      external_id: `xicar-topup-${orderId.uid}-${Date.now()}`,
      amount: amount,
      card_cvn: cvn,
      capture: true,
      description: description || `XICAR Wallet Top-up`,
      customer: {
        reference_id: `customer-${orderId.uid}`,
        given_names: customerName,
        email: customerEmail
      }
    };

    const result = await xenditService.createCardCharge(chargeData);

    res.status(200).json({
      success: true,
      charge_id: result.id,
      external_id: result.external_id,
      amount: result.amount,
      status: result.status,
      created: result.created
    });

  } catch (error) {
    console.error('Card payment error:', error);
    res.status(500).json({
      error: 'Card payment failed',
      message: error.message || 'Unable to process card payment'
    });
  }
});

// 🔥 UPDATED: Create card payment via Xendit Invoice (PCI compliant)
// Opens Xendit's secure card payment page - no need to handle raw card data
router.post('/create-card-charge', async (req, res) => {
  try {
    const {
      amount,
      orderId,
      cardHolderName,
      customerEmail,
      description,
      metadata,
      app // 'user' or 'driver' - determines redirect deep link scheme
    } = req.body;

    // Validation
    if (!amount || !orderId) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount and orderId are required'
      });
    }

    const baseUrl = process.env.FRONTEND_URL || 'https://apixicar.xicar.net';
    const externalId = `xicar-card-${orderId}-${Date.now()}`;

    console.log('💳 Creating card payment invoice...');
    
    // Use Invoice API with CREDIT_CARD only - this opens Xendit's secure card page
    const invoiceData = {
      external_id: externalId,
      amount: amount,
      payer_email: customerEmail || 'customer@xicar.com',
      description: description || 'XICAR Wallet Top-up',
      invoice_duration: 1800, // 30 minutes
      success_redirect_url: `${baseUrl}/${app === 'driver' ? 'driver-payment' : 'payment'}/success?order_id=${orderId}&method=card`,
      failure_redirect_url: `${baseUrl}/${app === 'driver' ? 'driver-payment' : 'payment'}/failed?order_id=${orderId}&method=card`,
      customer: {
        given_names: cardHolderName || 'Customer',
        email: customerEmail || 'customer@xicar.com'
      },
      payment_methods: ['CREDIT_CARD'], // Card payments only
      should_send_email: false,
      currency: 'PHP',
      items: [{
        name: 'Wallet Top-up',
        quantity: 1,
        price: amount,
        category: 'Top-up'
      }],
      metadata: metadata || {
        order_id: orderId,
        payment_method: 'card'
      }
    };

    const result = await xenditService.createInvoice(invoiceData);
    console.log('✅ Card invoice created:', result.id);

    res.status(200).json({
      success: true,
      requires_3ds: true,
      authentication_url: result.invoice_url,
      payment_url: result.invoice_url,
      payment_id: result.id,
      external_id: result.external_id,
      amount: result.amount,
      status: result.status
    });

  } catch (error) {
    console.error('Card charge creation error:', error);
    res.status(500).json({
      error: 'Card charge creation failed',
      message: error.message || 'Unable to create card charge'
    });
  }
});

// 🔥 NEW: Complete 3DS authentication and charge
router.post('/complete-card-charge', async (req, res) => {
  try {
    const {
      tokenId,
      amount,
      orderId,
      cardCvn,
      customerEmail,
      cardHolderName,
      metadata
    } = req.body;

    if (!tokenId || !amount) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'tokenId and amount are required'
      });
    }

    const externalId = `xicar-card-${orderId}-${Date.now()}`;

    console.log('💳 Completing charge with authenticated token:', tokenId);

    const chargeData = {
      token_id: tokenId,
      external_id: externalId,
      amount: amount,
      card_cvn: cardCvn,
      capture: true,
      descriptor: 'XICAR TOPUP',
      currency: 'PHP',
      metadata: metadata || {
        order_id: orderId,
        user_email: customerEmail,
        cardholder_name: cardHolderName
      }
    };

    const chargeResult = await xenditService.createCardCharge(chargeData);
    console.log('✅ Charge result:', chargeResult.id, 'Status:', chargeResult.status);

    if (chargeResult.status === 'CAPTURED' || chargeResult.status === 'AUTHORIZED') {
      return res.status(200).json({
        success: true,
        status: chargeResult.status,
        charge_id: chargeResult.id,
        external_id: externalId,
        amount: chargeResult.capture_amount || amount,
        message: 'Payment successful!'
      });
    } else {
      return res.status(400).json({
        error: 'Payment failed',
        status: chargeResult.status,
        message: chargeResult.failure_reason || 'Payment was not successful'
      });
    }

  } catch (error) {
    console.error('Complete card charge error:', error);
    res.status(500).json({
      error: 'Card charge completion failed',
      message: error.message || 'Unable to complete card charge'
    });
  }
});

// Get payment status
router.get('/status/:paymentId', async (req, res) => {
  try {
    const { paymentId } = req.params;
    
    const result = await xenditService.getInvoiceStatus(paymentId);
    
    res.status(200).json({
      success: true,
      payment_id: result.id,
      external_id: result.external_id,
      status: result.status,
      amount: result.amount,
      paid_amount: result.paid_amount,
      payment_method: result.payment_method,
      paid_at: result.paid_at
    });

  } catch (error) {
    console.error('Payment status error:', error);
    res.status(500).json({
      error: 'Failed to get payment status',
      message: error.message || 'Unable to retrieve payment status'
    });
  }
});

// Expire/cancel payment
router.post('/cancel/:paymentId', async (req, res) => {
  try {
    const { paymentId } = req.params;
    
    const result = await xenditService.expireInvoice(paymentId);
    
    res.status(200).json({
      success: true,
      payment_id: result.id,
      status: result.status,
      message: 'Payment cancelled successfully'
    });

  } catch (error) {
    console.error('Payment cancellation error:', error);
    res.status(500).json({
      error: 'Failed to cancel payment',
      message: error.message || 'Unable to cancel payment'
    });
  }
});

// Get available payment methods
router.get('/methods', async (req, res) => {
  try {
    const paymentMethods = await xenditService.getPaymentMethods();
    
    res.status(200).json({
      success: true,
      payment_methods: paymentMethods
    });

  } catch (error) {
    console.error('Payment methods error:', error);
    res.status(500).json({
      error: 'Failed to get payment methods',
      message: error.message || 'Unable to retrieve payment methods'
    });
  }
});

// Create E-Wallet Payment (Maya/PayMaya, GrabPay)
router.post('/create-ewallet-payment', async (req, res) => {
  try {
    const {
      amount,
      orderId,
      customerName,
      customerEmail,
      customerPhone,
      ewalletType, // 'PAYMAYA', 'GRABPAY'
      description,
      userId,
      metadata, // Accept metadata from request
      app, // 'user' or 'driver' - determines redirect deep link scheme
      type // 'booking' or 'topup' - determines redirect page
    } = req.body;

    // Validation
    if (!amount || !orderId || !ewalletType) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount, orderId, and ewalletType are required'
      });
    }

    // Validate ewallet type and map to Xendit channel codes
    // Only GCash, PayMaya (Maya), and QRPH supported
    const validEwallets = ['GCASH', 'PAYMAYA'];
    if (!validEwallets.includes(ewalletType.toUpperCase())) {
      return res.status(400).json({
        error: 'Invalid ewallet type',
        message: 'ewalletType must be GCASH or PAYMAYA'
      });
    }

    // Map to Xendit channel codes (they use PH_ prefix)
    const channelCodeMap = {
      'GCASH': 'PH_GCASH',
      'PAYMAYA': 'PH_PAYMAYA'
    };

    const baseUrl = process.env.FRONTEND_URL || 'https://apixicar.xicar.net';
    const externalId = `xicar-${orderId}-${Date.now()}`;
    const isDriver = app === 'driver';
    const prefix = isDriver ? '/driver-payment' : '/payment';
    const successPath = type === 'booking' ? '/payment/booking-success' : `${prefix}/success`;
    const failedPath = type === 'booking' ? '/payment/booking-failed' : `${prefix}/failed`;
    const cancelledPath = type === 'booking' ? '/payment/booking-cancelled' : `${prefix}/cancelled`;

    const ewalletData = {
      reference_id: externalId,
      currency: 'PHP',
      amount: amount,
      checkout_method: 'ONE_TIME_PAYMENT',
      channel_code: channelCodeMap[ewalletType.toUpperCase()],
      channel_properties: {
        success_redirect_url: `${baseUrl}${successPath}?order_id=${orderId}`,
        failure_redirect_url: `${baseUrl}${failedPath}?order_id=${orderId}`,
        cancel_redirect_url: `${baseUrl}${cancelledPath}?order_id=${orderId}`,
      },
      metadata: metadata || {
        order_id: orderId,
        user_id: userId || 'unknown',
        description: description || `XICAR Payment - ${ewalletType}`
      }
    };

    // Add customer info if available
    if (customerName || customerEmail || customerPhone) {
      ewalletData.customer = {};
      if (customerName) ewalletData.customer.given_names = customerName;
      if (customerEmail) ewalletData.customer.email = customerEmail;
      if (customerPhone) ewalletData.customer.mobile_number = customerPhone;
    }

    const result = await xenditService.createEWalletCharge(ewalletData);

    res.status(200).json({
      success: true,
      payment_url: result.actions?.desktop_web_checkout_url || result.actions?.mobile_web_checkout_url,
      payment_id: result.id,
      reference_id: result.reference_id,
      channel_code: result.channel_code,
      amount: result.charge_amount,
      status: result.status,
      ewallet_type: ewalletType
    });

  } catch (error) {
    console.error('E-wallet payment error:', error);
    res.status(500).json({
      error: 'E-wallet payment failed',
      message: error.message || 'Unable to create e-wallet payment'
    });
  }
});

// Create QR Code Payment (QRPH)
router.post('/create-qr-payment', async (req, res) => {
  console.log('✅ QRPH v3 endpoint hit — QRPH is ready!');
  try {
    const {
      amount,
      orderId,
      description,
      userId
    } = req.body;

    // Validation
    if (!amount || !orderId) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount and orderId are required'
      });
    }

    const referenceId = `xicar-qr-${orderId}-${Date.now()}`;

    const qrData = {
      reference_id: referenceId,
      type: 'PAY',
      country: 'PH',
      currency: 'PHP',
      request_amount: amount,
      capture_method: 'AUTOMATIC',
      channel_code: 'QRPH',
      metadata: {
        order_id: orderId,
        user_id: userId || 'unknown',
        description: description || 'XICAR QR Payment'
      }
    };

    console.log('📤 QRPH v3 request body:', JSON.stringify(qrData, null, 2));
    const result = await xenditService.createQRCode(qrData);
    console.log('📥 QRPH v3 response:', JSON.stringify(result, null, 2));

    // v3 returns qr_string in actions array with descriptor "QR_STRING"
    const qrAction = result.actions?.find(a => a.descriptor === 'QR_STRING');
    const qrString = qrAction?.value;

    res.status(200).json({
      success: true,
      qr_string: qrString,
      qr_id: result.payment_request_id || result.id,
      reference_id: result.reference_id,
      amount: result.request_amount || result.amount,
      status: result.status,
      expires_at: result.channel_properties?.expires_at
    });

  } catch (error) {
    console.error('QR payment error:', error);
    res.status(500).json({
      error: 'QR payment failed',
      message: error.message || 'Unable to create QR payment'
    });
  }
});

// Check QRPH payment status (v3)
router.get('/qr-payment-status/:paymentRequestId', async (req, res) => {
  try {
    const { paymentRequestId } = req.params;
    const result = await xenditService.getPaymentRequestStatus(paymentRequestId);
    
    res.status(200).json({
      success: true,
      status: result.status,
      payment_request_id: result.payment_request_id,
      amount: result.request_amount,
      reference_id: result.reference_id,
    });
  } catch (error) {
    console.error('QR payment status error:', error);
    res.status(500).json({
      error: 'Failed to get QR payment status',
      message: error.message
    });
  }
});

// Payment redirect handlers - these handle HTTP(S) callbacks and redirect to app
router.get('/success', (req, res) => {
  const { order_id, app } = req.query;
  const scheme = app === 'driver' ? 'xicardriver' : 'xicar';
  const deepLink = `${scheme}://payment-success?order_id=${order_id || 'unknown'}`;
  
  // Send HTML with blue background only, auto-redirect
  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Top-up Successful</title>
      <style>
        body {
          margin: 0;
          padding: 0;
          min-height: 100vh;
          background: #2196F3;
          display: flex;
          justify-content: center;
          align-items: center;
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
          color: white;
          text-align: center;
        }
        .message {
          font-size: 24px;
          font-weight: 600;
          animation: fadeIn 0.5s ease-in;
        }
        @keyframes fadeIn {
          from { opacity: 0; transform: scale(0.9); }
          to { opacity: 1; transform: scale(1); }
        }
      </style>
    </head>
    <body>
      <div class="message">✅ Top-up Successful!</div>
      <script>
        // Try custom scheme immediately — AASA universal links should have
        // already intercepted this page load, but if not, redirect via scheme.
        window.location.href = '${deepLink}';
      </script>
    </body>
    </html>
  `);
});

router.get('/failed', (req, res) => {
  const { order_id, app } = req.query;
  const scheme = app === 'driver' ? 'xicardriver' : 'xicar';
  const deepLink = `${scheme}://payment-failed?order_id=${order_id || 'unknown'}`;
  
  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Payment Failed</title>
      <style>
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Oxygen, Ubuntu, Cantarell, sans-serif;
          display: flex;
          justify-content: center;
          align-items: center;
          min-height: 100vh;
          margin: 0;
          background: linear-gradient(135deg, #f093fb 0%, #f5576c 100%);
          color: white;
          text-align: center;
          padding: 20px;
        }
        .container {
          max-width: 400px;
        }
        .error-icon {
          font-size: 64px;
          margin-bottom: 20px;
        }
        h1 {
          font-size: 28px;
          margin-bottom: 10px;
        }
        p {
          font-size: 16px;
          opacity: 0.9;
          margin-bottom: 30px;
        }
        .button {
          display: inline-block;
          padding: 12px 30px;
          background: white;
          color: #f5576c;
          text-decoration: none;
          border-radius: 25px;
          font-weight: 600;
          transition: transform 0.2s;
        }
        .button:hover {
          transform: scale(1.05);
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div class="error-icon">❌</div>
        <h1>Payment Failed</h1>
        <p>We couldn't process your payment. Please try again.</p>
        <a href="${deepLink}" class="button">Return to XICAR App</a>
      </div>
      <script>
        window.location.href = '${deepLink}';
      </script>
    </body>
    </html>
  `);
});

router.get('/cancelled', (req, res) => {
  const { order_id, app } = req.query;
  const scheme = app === 'driver' ? 'xicardriver' : 'xicar';
  const deepLink = `${scheme}://payment-cancelled?order_id=${order_id || 'unknown'}`;
  
  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Payment Cancelled</title>
      <style>
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Oxygen, Ubuntu, Cantarell, sans-serif;
          display: flex;
          justify-content: center;
          align-items: center;
          min-height: 100vh;
          margin: 0;
          background: linear-gradient(135deg, #ffecd2 0%, #fcb69f 100%);
          color: #333;
          text-align: center;
          padding: 20px;
        }
        .container {
          max-width: 400px;
        }
        .warning-icon {
          font-size: 64px;
          margin-bottom: 20px;
        }
        h1 {
          font-size: 28px;
          margin-bottom: 10px;
        }
        p {
          font-size: 16px;
          opacity: 0.8;
          margin-bottom: 30px;
        }
        .button {
          display: inline-block;
          padding: 12px 30px;
          background: #333;
          color: white;
          text-decoration: none;
          border-radius: 25px;
          font-weight: 600;
          transition: transform 0.2s;
        }
        .button:hover {
          transform: scale(1.05);
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div class="warning-icon">⚠️</div>
        <h1>Payment Cancelled</h1>
        <p>You cancelled the payment process.</p>
        <a href="${deepLink}" class="button">Return to XICAR App</a>
      </div>
      <script>
        window.location.href = '${deepLink}';
      </script>
    </body>
    </html>
  `);
});

// Booking-specific payment redirect handlers
router.get('/booking-success', (req, res) => {
  const { order_id, app } = req.query;
  const scheme = app === 'driver' ? 'xicardriver' : 'xicar';
  const deepLink = `${scheme}://booking-payment-success?order_id=${order_id || 'unknown'}`;
  
  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Payment Confirmed</title>
      <style>
        body {
          margin: 0;
          padding: 0;
          min-height: 100vh;
          background: linear-gradient(135deg, #43e97b 0%, #38f9d7 100%);
          display: flex;
          justify-content: center;
          align-items: center;
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
          color: white;
          text-align: center;
          padding: 20px;
        }
        .container { max-width: 400px; }
        .icon { font-size: 64px; margin-bottom: 20px; animation: fadeIn 0.5s ease-in; }
        h1 { font-size: 28px; margin-bottom: 10px; }
        p { font-size: 16px; opacity: 0.9; margin-bottom: 30px; }
        @keyframes fadeIn {
          from { opacity: 0; transform: scale(0.9); }
          to { opacity: 1; transform: scale(1); }
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div class="icon">✅</div>
        <h1>Payment Confirmed!</h1>
        <p>Returning to your ride...</p>
      </div>
      <script>
        window.location.href = '${deepLink}';
      </script>
    </body>
    </html>
  `);
});

router.get('/booking-failed', (req, res) => {
  const { order_id, app } = req.query;
  const scheme = app === 'driver' ? 'xicardriver' : 'xicar';
  const deepLink = `${scheme}://booking-payment-failed?order_id=${order_id || 'unknown'}`;
  
  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Booking Payment Failed</title>
      <style>
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
          display: flex;
          justify-content: center;
          align-items: center;
          min-height: 100vh;
          margin: 0;
          background: linear-gradient(135deg, #f093fb 0%, #f5576c 100%);
          color: white;
          text-align: center;
          padding: 20px;
        }
        .container { max-width: 400px; }
        .icon { font-size: 64px; margin-bottom: 20px; }
        h1 { font-size: 28px; margin-bottom: 10px; }
        p { font-size: 16px; opacity: 0.9; margin-bottom: 30px; }
        .button {
          display: inline-block;
          padding: 12px 30px;
          background: white;
          color: #f5576c;
          text-decoration: none;
          border-radius: 25px;
          font-weight: 600;
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div class="icon">❌</div>
        <h1>Booking Payment Failed</h1>
        <p>We couldn't process your ride payment. Please try again in the app.</p>
        <a href="${deepLink}" class="button">Return to XICAR App</a>
      </div>
      <script>
        window.location.href = '${deepLink}';
      </script>
    </body>
    </html>
  `);
});

router.get('/booking-cancelled', (req, res) => {
  const { order_id, app } = req.query;
  const scheme = app === 'driver' ? 'xicardriver' : 'xicar';
  const deepLink = `${scheme}://booking-payment-cancelled?order_id=${order_id || 'unknown'}`;
  
  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Booking Payment Cancelled</title>
      <style>
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
          display: flex;
          justify-content: center;
          align-items: center;
          min-height: 100vh;
          margin: 0;
          background: linear-gradient(135deg, #ffecd2 0%, #fcb69f 100%);
          color: #333;
          text-align: center;
          padding: 20px;
        }
        .container { max-width: 400px; }
        .icon { font-size: 64px; margin-bottom: 20px; }
        h1 { font-size: 28px; margin-bottom: 10px; }
        p { font-size: 16px; opacity: 0.8; margin-bottom: 30px; }
        .button {
          display: inline-block;
          padding: 12px 30px;
          background: #333;
          color: white;
          text-decoration: none;
          border-radius: 25px;
          font-weight: 600;
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div class="icon">⚠️</div>
        <h1>Booking Payment Cancelled</h1>
        <p>You cancelled the ride payment. You can try again in the app.</p>
        <a href="${deepLink}" class="button">Return to XICAR App</a>
      </div>
      <script>
        window.location.href = '${deepLink}';
      </script>
    </body>
    </html>
  `);
});

// ==================== REFUND ENDPOINTS ====================

// Create refund for a booking
router.post('/refund', async (req, res) => {
  try {
    const {
      chargeId,        // The original payment charge ID
      invoiceId,       // The original invoice ID (if invoice payment)
      paymentMethod,   // 'gcash', 'maya', 'card', 'invoice'
      amount,          // Amount to refund (can be partial)
      reason,          // Reason for refund
      bookingId        // XICAR booking ID for reference
    } = req.body;

    // Validation
    if (!amount || (!chargeId && !invoiceId)) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount and either chargeId or invoiceId are required'
      });
    }

    let result;
    const refundData = {
      amount: amount,
      reason: reason || 'REQUESTED_BY_CUSTOMER',
      external_id: `refund-${bookingId || 'booking'}-${Date.now()}`
    };

    // Determine refund method based on payment type
    if (paymentMethod === 'maya' || paymentMethod === 'paymaya') {
      // Maya wallet — completed payments cannot be refunded via API, only manually
      console.log(`📱 Maya payment ${chargeId} — manual refund required via Maya Business Manager`);
      return res.status(200).json({
        success: true,
        refunded: false,
        requiresManualRefund: true,
        paymentId: chargeId,
        amount: amount,
        message: `Maya refund of ₱${amount.toFixed(2)} must be processed manually via Maya Business Manager.`
      });
    } else if (paymentMethod === 'gcash' || paymentMethod === 'grabpay') {
      // E-Wallet refund (GCash, GrabPay via Xendit)
      result = await xenditService.createEWalletRefund(chargeId, refundData);
      console.log(`✅ E-Wallet refund created for ${paymentMethod}:`, result.id);
    } else if (paymentMethod === 'card' || paymentMethod?.startsWith('card_')) {
      // Credit card refund
      result = await xenditService.createCardRefund(chargeId, refundData);
      console.log('✅ Card refund created:', result.id);
    } else if (invoiceId) {
      // Invoice refund (generic payment link)
      result = await xenditService.createInvoiceRefund(invoiceId, refundData);
      console.log('✅ Invoice refund created:', result.id);
    } else {
      return res.status(400).json({
        error: 'Invalid payment method',
        message: 'Could not determine refund method. Provide valid paymentMethod or invoiceId'
      });
    }

    res.status(200).json({
      success: true,
      refund_id: result.id,
      charge_id: result.charge_id || chargeId,
      amount: result.amount || amount,
      status: result.status,
      reason: result.reason || reason,
      created: result.created || new Date().toISOString(),
      message: 'Refund initiated successfully. Funds will be returned within 1-3 business days.'
    });

  } catch (error) {
    console.error('❌ Refund creation error:', error);
    res.status(500).json({
      error: 'Refund failed',
      message: error.message || 'Unable to process refund'
    });
  }
});

// Get refund status
router.get('/refund/status/:refundId', async (req, res) => {
  try {
    const { refundId } = req.params;
    
    const result = await xenditService.getRefundStatus(refundId);
    
    res.status(200).json({
      success: true,
      refund_id: result.id,
      charge_id: result.charge_id,
      amount: result.amount,
      status: result.status,
      reason: result.reason,
      created: result.created,
      updated: result.updated
    });

  } catch (error) {
    console.error('Get refund status error:', error);
    res.status(500).json({
      error: 'Failed to get refund status',
      message: error.message
    });
  }
});

// List all refunds for a charge
router.get('/refunds/:chargeId', async (req, res) => {
  try {
    const { chargeId } = req.params;
    
    const result = await xenditService.listRefunds(chargeId);
    
    res.status(200).json({
      success: true,
      charge_id: chargeId,
      refunds: result.data || result,
      total_refunded: (result.data || result).reduce((sum, r) => sum + (r.amount || 0), 0)
    });

  } catch (error) {
    console.error('List refunds error:', error);
    res.status(500).json({
      error: 'Failed to list refunds',
      message: error.message
    });
  }
});

// Automatic refund based on booking ID (fetches booking data from Firestore)
router.post('/refunds/auto', async (req, res) => {
  try {
    const { bookingId, reason } = req.body;

    if (!bookingId) {
      return res.status(400).json({
        error: 'Missing required field',
        message: 'bookingId is required'
      });
    }

    console.log(`🔄 Processing automatic refund for booking: ${bookingId}`);

    // Fetch booking data from Firestore
    const bookingDoc = await db.collection('bookings').doc(bookingId).get();

    if (!bookingDoc.exists) {
      return res.status(404).json({
        error: 'Booking not found',
        message: `No booking found with ID: ${bookingId}`
      });
    }

    const bookingData = bookingDoc.data();
    const {
      chargeId,
      invoiceId,
      paymentMethod,
      fare,
      isPaid,
      refundStatus
    } = bookingData;

    // Check if already refunded
    if (refundStatus === 'refunded') {
      return res.status(400).json({
        error: 'Already refunded',
        message: 'This booking has already been refunded',
        refunded: false
      });
    }

    // Check if payment was made
    if (!isPaid) {
      return res.status(400).json({
        error: 'Not paid',
        message: 'This booking was not paid, no refund needed',
        refunded: false
      });
    }

    // Check if we have the necessary IDs for refund
    if (!chargeId && !invoiceId) {
      console.log('⚠️ No chargeId or invoiceId found, marking for manual refund');
      
      // Update booking to indicate manual refund needed
      await db.collection('bookings').doc(bookingId).update({
        refundStatus: 'pending_manual',
        refundReason: reason || 'Booking cancelled',
        refundRequestedAt: admin.firestore.FieldValue.serverTimestamp()
      });

      return res.status(200).json({
        refunded: false,
        message: 'Refund marked for manual processing (no charge ID found)',
        requiresManualRefund: true
      });
    }

    let refundResult;
    const refundAmount = fare || bookingData.amount || 0;
    const refundData = {
      amount: refundAmount,
      reason: reason || 'REQUESTED_BY_CUSTOMER',
      external_id: `refund-${bookingId}-${Date.now()}`
    };

    console.log(`💰 Refund details: Method=${paymentMethod}, ChargeID=${chargeId}, Amount=₱${refundAmount}`);

    // Process refund based on payment method
    if (paymentMethod === 'maya' || paymentMethod === 'paymaya' ||
        paymentMethod === 'gcash' || paymentMethod === 'grabpay') {
      // E-Wallet refund (GCash, Maya/PayMaya, GrabPay) — all routed through
      // Xendit's unified refund API. We no longer use Maya's direct API for
      // top-ups or bookings, so the chargeId is always an `ewc_*` (legacy
      // E-Wallet Charge) or `pr-*` (Payment Request). Both flow through
      // xenditService.createEWalletRefund, which picks the correct API.
      console.log(`📱 Processing ${paymentMethod.toUpperCase()} e-wallet refund via Xendit...`);
      refundResult = await xenditService.createEWalletRefund(chargeId, refundData);

      // Check if manual refund is required (rare — Xendit returned a
      // requires_manual flag, e.g. fully captured + outside refund window).
      if (refundResult.requires_manual) {
        // Fallback: credit the user's in-app wallet instead of leaving them
        // hanging. This matches our card / expired-booking refund policy.
        const userId = bookingData.userId;
        if (userId) {
          const userRef = db.collection('users').doc(userId);
          await userRef.update({
            walletBalance: admin.firestore.FieldValue.increment(refundAmount),
          });
          await userRef.collection('transactions').add({
            type: 'refund',
            amount: refundAmount,
            description: `${paymentMethod.toUpperCase()} payment refunded to wallet — booking ${bookingId}`,
            bookingId: bookingId,
            originalPaymentMethod: paymentMethod,
            timestamp: admin.firestore.FieldValue.serverTimestamp(),
            method: 'wallet_credit',
          });
          await db.collection('bookings').doc(bookingId).update({
            refundStatus: 'refunded',
            refundedTo: 'wallet',
            refundAmount: refundAmount,
            refundedAt: admin.firestore.FieldValue.serverTimestamp(),
            refundReason: reason || 'Booking cancelled'
          });
          return res.status(200).json({
            success: true,
            refunded: true,
            refundedTo: 'wallet',
            amount: refundAmount,
            message: `Refund of ₱${refundAmount.toFixed(2)} credited to your XICAR wallet.`
          });
        }
        // No userId — last-resort manual flag.
        await db.collection('bookings').doc(bookingId).update({
          refundStatus: 'pending_manual',
          refundAmount: refundAmount,
          refundReason: reason || 'Booking cancelled',
          refundNote: 'E-wallet refund requires manual processing via Xendit dashboard',
          refundRequestedAt: admin.firestore.FieldValue.serverTimestamp()
        });
        return res.status(200).json({
          success: true,
          refunded: false,
          requiresManualRefund: true,
          amount: refundAmount,
          message: `Refund of ₱${refundAmount.toFixed(2)} marked for manual processing.`
        });
      }
    } else if (paymentMethod === 'card' || (paymentMethod && paymentMethod.startsWith('card_'))) {
      // Card refund — credit the user's in-app wallet instantly instead of
      // calling Xendit's invoice/card refund API. Card-to-card refunds take
      // 1-3 business days via Xendit and depend on gateway support; crediting
      // the XICAR wallet is instant and matches our wallet-refund policy for
      // expired bookings (see expirePendingBookings cloud function).
      console.log('💳 Card payment — refunding to XICAR wallet for booking', bookingId);

      const userId = bookingData.userId;
      if (!userId) {
        return res.status(400).json({
          error: 'Missing userId',
          message: 'Cannot refund card payment to wallet without userId on booking',
          refunded: false
        });
      }

      const userRef = db.collection('users').doc(userId);
      await userRef.update({
        walletBalance: admin.firestore.FieldValue.increment(refundAmount),
      });
      await userRef.collection('transactions').add({
        type: 'refund',
        amount: refundAmount,
        description: `Card payment refunded to wallet — booking ${bookingId}`,
        bookingId: bookingId,
        originalPaymentMethod: paymentMethod,
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
        method: 'wallet_credit',
      });

      await db.collection('bookings').doc(bookingId).update({
        refundStatus: 'refunded',
        refundedTo: 'wallet',
        refundAmount: refundAmount,
        refundedAt: admin.firestore.FieldValue.serverTimestamp(),
        refundReason: reason || 'Booking cancelled'
      });

      return res.status(200).json({
        success: true,
        refunded: true,
        refundedTo: 'wallet',
        amount: refundAmount,
        message: `Card payment of ₱${refundAmount.toFixed(2)} has been refunded to your XICAR wallet.`
      });
    } else if (invoiceId) {
      // Invoice refund
      console.log('🧾 Processing invoice refund...');
      refundResult = await xenditService.createInvoiceRefund(invoiceId, refundData);
    } else {
      return res.status(400).json({
        error: 'Unsupported payment method',
        message: `Cannot process refund for payment method: ${paymentMethod}`,
        refunded: false
      });
    }

    // Update booking with refund info
    await db.collection('bookings').doc(bookingId).update({
      refundStatus: 'refunded',
      refundId: refundResult.id,
      refundAmount: refundAmount,
      refundedAt: admin.firestore.FieldValue.serverTimestamp(),
      refundReason: reason || 'Booking cancelled'
    });

    console.log(`✅ Refund successful! ID: ${refundResult.id}, Amount: ₱${refundAmount}`);

    res.status(200).json({
      success: true,
      refunded: true,
      refundId: refundResult.id,
      amount: refundAmount,
      status: refundResult.status,
      message: `Refund of ₱${refundAmount.toFixed(2)} initiated successfully. Funds will be returned to your ${paymentMethod} within 1-3 business days.`
    });

  } catch (error) {
    console.error('❌ Automatic refund error:', error);
    
    // Update booking to indicate refund failed
    if (req.body.bookingId) {
      try {
        await db.collection('bookings').doc(req.body.bookingId).update({
          refundStatus: 'failed',
          refundError: error.message,
          refundAttemptedAt: admin.firestore.FieldValue.serverTimestamp()
        });
      } catch (updateError) {
        console.error('Failed to update booking refund status:', updateError);
      }
    }

    res.status(500).json({
      error: 'Refund failed',
      message: error.message || 'Unable to process refund',
      refunded: false
    });
  }
});

// ==================== END REFUND ENDPOINTS ====================

module.exports = router;
