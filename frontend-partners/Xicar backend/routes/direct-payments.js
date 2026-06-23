const express = require('express');
const router = express.Router();
const { Xendit } = require('xendit-node');
const { v4: uuidv4 } = require('uuid');

// Initialize Xendit
const xendit = new Xendit({
  secretKey: process.env.XENDIT_SECRET_KEY
});

// Direct E-Wallet Payment (In-App)
router.post('/create-direct-ewallet', async (req, res) => {
  try {
    const {
      amount,
      orderId,
      customerName,
      customerEmail,
      customerPhone,
      description,
      walletType,
      mobileNumber
    } = req.body;

    console.log(`🔄 Creating direct ${walletType} payment for ${amount}`);

    // Validation
    if (!amount || !orderId || !customerName || !customerEmail || !walletType || !mobileNumber) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount, orderId, customerName, customerEmail, walletType, and mobileNumber are required'
      });
    }

    // Create direct e-wallet charge
    const chargeData = {
      token_id: `${walletType.toLowerCase()}_${uuidv4()}`,
      external_id: `direct-${walletType.toLowerCase()}-${orderId}-${uuidv4()}`,
      amount: amount,
      payment_method: {
        id: walletType.toLowerCase(),
        type: 'EWALLET',
        ewallet: {
          channel_code: walletType.toUpperCase(),
          channel_properties: {
            mobile_number: mobileNumber
          }
        }
      },
      currency: 'PHP',
      description: description || `XICAR Wallet Top-up via ${walletType} - ₱${amount}`,
      customer: {
        reference_id: orderId,
        given_names: customerName,
        email: customerEmail,
        mobile_number: mobileNumber
      },
      metadata: {
        orderId: orderId,
        directIntegration: true,
        inApp: true
      }
    };

    // Create actual Xendit e-wallet payment
    const charge = await xendit.EWallet.createPayment(chargeData);

    console.log(`✅ Direct ${walletType} payment created:`, charge.id);

    res.json({
      success: true,
      payment_id: charge.id,
      status: charge.status,
      amount: charge.amount,
      currency: charge.currency,
      created_at: charge.created,
      payment_url: charge.actions?.desktop_web_checkout_url || charge.actions?.mobile_web_checkout_url,
      qr_string: charge.actions?.qr_checkout_string,
      message: `${walletType} payment created successfully`
    });

  } catch (error) {
    console.error(`❌ Direct ${walletType} payment error:`, error);
    res.status(500).json({
      error: 'Payment creation failed',
      message: error.message
    });
  }
});

// Direct QR Payment (In-App)
router.post('/create-direct-qr', async (req, res) => {
  try {
    const {
      amount,
      orderId,
      customerName,
      customerEmail,
      description
    } = req.body;

    console.log(`🔄 Creating direct QR payment for ${amount}`);

    // Validation
    if (!amount || !orderId || !customerName || !customerEmail) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount, orderId, customerName, and customerEmail are required'
      });
    }

    // Create QR payment
    const qrData = {
      external_id: `direct-qr-${orderId}-${uuidv4()}`,
      type: 'DYNAMIC',
      callback_url: `${process.env.BACKEND_URL}/api/webhooks/xendit`,
      amount: amount,
      currency: 'PHP',
      description: description || `XICAR Wallet Top-up via QR - ₱${amount}`,
      customer: {
        reference_id: orderId,
        given_names: customerName,
        email: customerEmail
      },
      metadata: {
        orderId: orderId,
        directIntegration: true,
        inApp: true
      }
    };

    // Create actual Xendit QR payment
    const qrCode = await xendit.QRCode.createCode(qrData);

    console.log(`✅ Direct QR payment created:`, qrCode.id);

    res.json({
      success: true,
      payment_id: qrCode.id,
      qr_string: qrCode.qr_string,
      status: qrCode.status,
      amount: qrCode.amount,
      currency: qrCode.currency,
      created_at: qrCode.created,
      callback_url: qrCode.callback_url,
      message: 'QR payment created successfully'
    });

  } catch (error) {
    console.error('❌ Direct QR payment error:', error);
    res.status(500).json({
      error: 'QR payment creation failed',
      message: error.message
    });
  }
});

// Direct OTC Payment (In-App)
router.post('/create-direct-otc', async (req, res) => {
  try {
    const {
      amount,
      orderId,
      customerName,
      customerEmail,
      otcType,
      description
    } = req.body;

    console.log(`🔄 Creating direct ${otcType} payment for ${amount}`);

    // Validation
    if (!amount || !orderId || !customerName || !customerEmail || !otcType) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'amount, orderId, customerName, customerEmail, and otcType are required'
      });
    }

    // Create OTC payment
    const otcData = {
      external_id: `direct-${otcType.toLowerCase()}-${orderId}-${uuidv4()}`,
      retail_outlet_name: otcType.toUpperCase(),
      name: customerName,
      amount: amount,
      currency: 'PHP',
      description: description || `XICAR Wallet Top-up via ${otcType.toUpperCase()} - ₱${amount}`,
      customer: {
        reference_id: orderId,
        given_names: customerName,
        email: customerEmail
      },
      expected_amount: amount,
      expiration_date: new Date(Date.now() + 24 * 60 * 60 * 1000).toISOString(), // 24 hours
      metadata: {
        orderId: orderId,
        directIntegration: true,
        inApp: true
      }
    };

    // Create actual Xendit OTC payment
    const otcPayment = await xendit.RetailOutlet.createFixedPaymentCode(otcData);

    console.log(`✅ Direct ${otcType} payment created:`, otcPayment.id);

    res.json({
      success: true,
      payment_id: otcPayment.id,
      payment_code: otcPayment.payment_code,
      retail_outlet: otcPayment.retail_outlet_name,
      expiration_date: otcPayment.expiration_date,
      amount: otcPayment.expected_amount,
      currency: otcPayment.currency,
      created_at: otcPayment.created,
      message: `${otcType.toUpperCase()} payment reference created successfully`
    });

  } catch (error) {
    console.error(`❌ Direct ${otcType} payment error:`, error);
    res.status(500).json({
      error: 'OTC payment creation failed',
      message: error.message
    });
  }
});

module.exports = router;
