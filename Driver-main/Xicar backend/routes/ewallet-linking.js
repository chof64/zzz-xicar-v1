const express = require('express');
const router = express.Router();
const xenditService = require('../services/xenditService');
const admin = require('../config/firebase');

const db = admin.firestore();

// ==================== E-WALLET LINKING ROUTES ====================

/**
 * POST /api/ewallet-linking/link
 * Start linking a GCash/Maya account. Returns an authorization URL
 * the user must open to approve the link.
 * 
 * Body: { userId, channelCode: "PH_GCASH" | "PH_PAYMAYA", mobileNumber? }
 */
router.post('/link', async (req, res) => {
  try {
    const { userId, channelCode, mobileNumber } = req.body;

    if (!userId || !channelCode) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'userId and channelCode are required'
      });
    }

    const validChannels = ['PH_GCASH', 'PH_PAYMAYA'];
    if (!validChannels.includes(channelCode)) {
      return res.status(400).json({
        error: 'Invalid channel code',
        message: 'channelCode must be PH_GCASH or PH_PAYMAYA'
      });
    }

    // Check if user already has this e-wallet linked
    const existingSnap = await db.collection('users').doc(userId)
      .collection('linkedEwallets')
      .where('channelCode', '==', channelCode)
      .where('status', '==', 'ACTIVE')
      .limit(1)
      .get();

    if (!existingSnap.empty) {
      const existing = existingSnap.docs[0].data();
      return res.status(409).json({
        error: 'Already linked',
        message: `This ${channelCode === 'PH_GCASH' ? 'GCash' : 'Maya'} account is already linked`,
        paymentMethodId: existing.paymentMethodId
      });
    }

    // Get or create Xendit customer for this user
    const userDoc = await db.collection('users').doc(userId).get();
    const userData = userDoc.exists ? userDoc.data() : {};
    let xenditCustomerId = userData.xenditCustomerId;

    if (!xenditCustomerId) {
      // Create a Xendit customer (Xendit v2 API requires individual_detail)
      const givenNames = userData.fullName || userData.name || 'User';
      const customerPayload = {
        reference_id: userId,
        type: 'INDIVIDUAL',
        individual_detail: {
          given_names: givenNames,
        },
      };
      if (userData.email) customerPayload.email = userData.email;
      if (userData.phone || mobileNumber) {
        customerPayload.mobile_number = userData.phone || mobileNumber;
      }
      const customer = await xenditService.createCustomer(customerPayload);
      xenditCustomerId = customer.id;

      // Save Xendit customer ID to user doc
      await db.collection('users').doc(userId).update({
        xenditCustomerId: xenditCustomerId
      });
    }

    const baseUrl = process.env.FRONTEND_URL || 'https://apixicar.xicar.net';

    // Xendit Payment Method API uses GCASH/PAYMAYA (no PH_ prefix)
    const xenditChannelCode = channelCode.replace('PH_', '');

    // Create the linked payment method
    const result = await xenditService.linkEWallet({
      customerId: xenditCustomerId,
      channelCode: xenditChannelCode,
      successRedirectUrl: `${baseUrl}/ewallet/link-success?user_id=${userId}&channel=${channelCode}`,
      failureRedirectUrl: `${baseUrl}/ewallet/link-failed?user_id=${userId}&channel=${channelCode}`,
      cancelRedirectUrl: `${baseUrl}/ewallet/link-failed?user_id=${userId}&channel=${channelCode}`,
      mobileNumber: mobileNumber || undefined
    });

    // Save the pending link in Firestore
    await db.collection('users').doc(userId)
      .collection('linkedEwallets')
      .doc(result.id)
      .set({
        paymentMethodId: result.id,
        channelCode: channelCode,
        channelName: channelCode === 'PH_GCASH' ? 'GCash' : 'Maya',
        status: result.status, // REQUIRES_ACTION initially
        xenditCustomerId: xenditCustomerId,
        mobileNumber: mobileNumber || null,
        createdAt: admin.firestore.FieldValue.serverTimestamp()
      });

    // The user needs to open this URL to authorize the link
    // Xendit v2 returns actions as an array: [{url_type, method, url}, ...]
    // or as an object with named keys depending on the API version
    console.log('Xendit linkEWallet result.actions:', JSON.stringify(result.actions, null, 2));

    let authorizeUrl = null;
    if (Array.isArray(result.actions)) {
      // v2 format: array of action objects
      const webAction = result.actions.find(a =>
        a.url_type === 'WEB' || a.url_type === 'MOBILE' || a.url_type === 'DEEPLINK'
      );
      authorizeUrl = webAction?.url || result.actions[0]?.url;
    } else if (result.actions) {
      // Legacy format: object with named keys
      authorizeUrl = result.actions.authorize_url
        || result.actions.mobile_web_checkout_url
        || result.actions.desktop_web_checkout_url;
    }

    console.log('Resolved authorizeUrl:', authorizeUrl);

    res.status(200).json({
      success: true,
      paymentMethodId: result.id,
      status: result.status,
      authorizeUrl: authorizeUrl,
      channelCode: channelCode
    });

  } catch (error) {
    console.error('E-wallet link error:', error);
    res.status(500).json({
      error: 'E-wallet linking failed',
      message: error.message || 'Unable to link e-wallet'
    });
  }
});

/**
 * POST /api/ewallet-linking/pay
 * Create a payment using a linked e-wallet. No redirect needed.
 * 
 * Body: { userId, paymentMethodId, amount, orderId, metadata? }
 */
router.post('/pay', async (req, res) => {
  try {
    const { userId, paymentMethodId, amount, orderId, description, metadata } = req.body;

    if (!userId || !paymentMethodId || !amount || !orderId) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'userId, paymentMethodId, amount, and orderId are required'
      });
    }

    // Verify the payment method belongs to this user and is active
    const linkDoc = await db.collection('users').doc(userId)
      .collection('linkedEwallets')
      .doc(paymentMethodId)
      .get();

    if (!linkDoc.exists || linkDoc.data().status !== 'ACTIVE') {
      return res.status(400).json({
        error: 'Invalid payment method',
        message: 'This e-wallet is not linked or has expired. Please re-link.'
      });
    }

    const referenceId = `xicar-${orderId}-${Date.now()}`;

    const result = await xenditService.createTokenizedEWalletPayment({
      paymentMethodId: paymentMethodId,
      referenceId: referenceId,
      amount: amount,
      currency: 'PHP',
      metadata: {
        order_id: orderId,
        user_id: userId,
        description: description || 'XICAR Ride Payment',
        ...(metadata || {})
      }
    });

    // Save payment record
    await db.collection('payments').doc(result.id).set({
      paymentId: result.id,
      referenceId: referenceId,
      userId: userId,
      amount: amount,
      status: result.status,
      paymentMethodId: paymentMethodId,
      channelCode: linkDoc.data().channelCode,
      type: 'tokenized_ewallet',
      orderId: orderId,
      createdAt: admin.firestore.FieldValue.serverTimestamp()
    });

    res.status(200).json({
      success: true,
      paymentId: result.id,
      referenceId: referenceId,
      status: result.status,
      amount: amount
    });

  } catch (error) {
    console.error('Tokenized payment error:', error);
    res.status(500).json({
      error: 'Payment failed',
      message: error.message || 'Unable to process linked e-wallet payment'
    });
  }
});

/**
 * GET /api/ewallet-linking/linked/:userId
 * Get all linked e-wallets for a user.
 */
router.get('/linked/:userId', async (req, res) => {
  try {
    const { userId } = req.params;

    if (!userId) {
      return res.status(400).json({ error: 'userId is required' });
    }

    const snapshot = await db.collection('users').doc(userId)
      .collection('linkedEwallets')
      .where('status', '==', 'ACTIVE')
      .get();

    const linkedEwallets = snapshot.docs.map(doc => ({
      id: doc.id,
      ...doc.data()
    }));

    res.status(200).json({
      success: true,
      linkedEwallets: linkedEwallets
    });

  } catch (error) {
    console.error('Get linked e-wallets error:', error);
    res.status(500).json({
      error: 'Failed to get linked e-wallets',
      message: error.message
    });
  }
});

/**
 * GET /api/ewallet-linking/status/:paymentMethodId
 * Check the linking status of a payment method.
 */
router.get('/status/:paymentMethodId', async (req, res) => {
  try {
    const { paymentMethodId } = req.params;
    const result = await xenditService.getPaymentMethodById(paymentMethodId);

    res.status(200).json({
      success: true,
      paymentMethodId: result.id,
      status: result.status,
      type: result.type,
      channelCode: result.ewallet?.channel_code,
      reusability: result.reusability
    });

  } catch (error) {
    console.error('Get linking status error:', error);
    res.status(500).json({
      error: 'Failed to get linking status',
      message: error.message
    });
  }
});

/**
 * POST /api/ewallet-linking/unlink
 * Unlink an e-wallet account.
 * 
 * Body: { userId, paymentMethodId }
 */
router.post('/unlink', async (req, res) => {
  try {
    const { userId, paymentMethodId } = req.body;

    if (!userId || !paymentMethodId) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'userId and paymentMethodId are required'
      });
    }

    // Expire the payment method on Xendit
    await xenditService.expirePaymentMethod(paymentMethodId);

    // Update Firestore
    await db.collection('users').doc(userId)
      .collection('linkedEwallets')
      .doc(paymentMethodId)
      .update({
        status: 'EXPIRED',
        unlinkedAt: admin.firestore.FieldValue.serverTimestamp()
      });

    res.status(200).json({
      success: true,
      message: 'E-wallet unlinked successfully'
    });

  } catch (error) {
    console.error('Unlink e-wallet error:', error);
    res.status(500).json({
      error: 'Failed to unlink e-wallet',
      message: error.message
    });
  }
});

// ==================== REDIRECT PAGES ====================

// Link success page — redirects user back to the app
router.get('/link-success', (req, res) => {
  const { user_id, channel } = req.query;
  const channelName = channel === 'PH_GCASH' ? 'GCash' : 'Maya';

  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>E-Wallet Linked!</title>
      <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; display: flex; justify-content: center; align-items: center; min-height: 100vh; margin: 0; background: linear-gradient(135deg, #dbeafe, #bfdbfe); }
        .card { background: white; border-radius: 16px; padding: 40px; text-align: center; box-shadow: 0 4px 24px rgba(0,0,0,0.1); max-width: 400px; }
        .icon { font-size: 60px; margin-bottom: 16px; }
        h1 { color: #1e40af; font-size: 24px; margin-bottom: 8px; }
        p { color: #6b7280; font-size: 14px; }
        a { display: inline-block; margin-top: 20px; padding: 12px 32px; background: #1e40af; color: white; text-decoration: none; border-radius: 8px; font-weight: 600; }
      </style>
    </head>
    <body>
      <div class="card">
        <div class="icon">✅</div>
        <h1>${channelName} Linked!</h1>
        <p>Your ${channelName} account has been successfully linked. You can now pay with one tap.</p>
        <a href="xicar://ewallet-linked?channel=${channel}">Return to App</a>
      </div>
      <script>
        setTimeout(() => { window.location.href = 'xicar://ewallet-linked?channel=${encodeURIComponent(channel || '')}'; }, 2000);
      </script>
    </body>
    </html>
  `);
});

// Link failure page
router.get('/link-failed', (req, res) => {
  const { channel } = req.query;
  const channelName = channel === 'PH_GCASH' ? 'GCash' : 'Maya';

  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Linking Failed</title>
      <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; display: flex; justify-content: center; align-items: center; min-height: 100vh; margin: 0; background: linear-gradient(135deg, #fee2e2, #fecaca); }
        .card { background: white; border-radius: 16px; padding: 40px; text-align: center; box-shadow: 0 4px 24px rgba(0,0,0,0.1); max-width: 400px; }
        .icon { font-size: 60px; margin-bottom: 16px; }
        h1 { color: #dc2626; font-size: 24px; margin-bottom: 8px; }
        p { color: #6b7280; font-size: 14px; }
        a { display: inline-block; margin-top: 20px; padding: 12px 32px; background: #dc2626; color: white; text-decoration: none; border-radius: 8px; font-weight: 600; }
      </style>
    </head>
    <body>
      <div class="card">
        <div class="icon">❌</div>
        <h1>Linking Failed</h1>
        <p>We couldn't link your ${channelName} account. Please try again from the app.</p>
        <a href="xicar://ewallet-link-failed?channel=${encodeURIComponent(channel || '')}">Return to App</a>
      </div>
      <script>
        setTimeout(() => { window.location.href = 'xicar://ewallet-link-failed?channel=${encodeURIComponent(channel || '')}'; }, 2000);
      </script>
    </body>
    </html>
  `);
});

// ==================== CARD LINKING ROUTES ====================

/**
 * POST /api/ewallet-linking/link-card
 * Start card linking process. Returns a URL to a hosted card form page.
 * The hosted page uses Xendit.js to securely tokenize the card.
 * 
 * Body: { userId }
 */
router.post('/link-card', async (req, res) => {
  try {
    const { userId } = req.body;

    if (!userId) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'userId is required'
      });
    }

    // Check if user exists
    const userDoc = await db.collection('users').doc(userId).get();
    if (!userDoc.exists) {
      return res.status(404).json({
        error: 'User not found',
        message: 'The specified user does not exist'
      });
    }

    const baseUrl = process.env.FRONTEND_URL || 'https://apixicar.xicar.net';

    // Get the API key from the request header to pass to the card form
    const apiKey = req.headers['x-api-key'] || '';

    // Return URL to the hosted card form
    res.status(200).json({
      success: true,
      authorizeUrl: `${baseUrl}/ewallet/card-form?user_id=${userId}&api_key=${encodeURIComponent(apiKey)}`,
      type: 'CARD'
    });

  } catch (error) {
    console.error('Card link error:', error);
    res.status(500).json({
      error: 'Card linking failed',
      message: error.message || 'Unable to link card'
    });
  }
});

/**
 * POST /api/ewallet-linking/tokenize-and-save-card
 * Full card linking via Xendit v3 Payment Tokens API.
 * Tokenizes card and saves payment token in one call.
 *
 * Body: { userId, cardNumber, expMonth, expYear, cvn }
 */
router.post('/tokenize-and-save-card', async (req, res) => {
  try {
    const { userId, cardNumber, expMonth, expYear, cvn, firstName, lastName } = req.body;

    if (!userId || !cardNumber || !expMonth || !expYear || !cvn || !firstName || !lastName) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'userId, cardNumber, expMonth, expYear, cvn, firstName, and lastName are required'
      });
    }

    // Get or create Xendit customer
    const userDoc = await db.collection('users').doc(userId).get();
    const userData = userDoc.exists ? userDoc.data() : {};
    let xenditCustomerId = userData.xenditCustomerId;

    if (!xenditCustomerId) {
      const givenNames = userData.fullName || userData.name || 'User';
      const customerPayload = {
        reference_id: userId,
        type: 'INDIVIDUAL',
        individual_detail: { given_names: givenNames },
      };
      if (userData.email) customerPayload.email = userData.email;
      if (userData.phone) customerPayload.mobile_number = userData.phone;
      const customer = await xenditService.createCustomer(customerPayload);
      xenditCustomerId = customer.id;
      await db.collection('users').doc(userId).update({ xenditCustomerId });
    }

    const baseUrl = process.env.FRONTEND_URL || 'https://apixicar.xicar.net';
    const referenceId = `card_link_${userId}_${Date.now()}`;

    // Call Xendit v3 Payment Tokens API
    const axios = require('axios');
    const secretKey = process.env.XENDIT_SECRET_KEY;
    const authToken = Buffer.from(`${secretKey}:`).toString('base64');

    const tokenResponse = await axios.post('https://api.xendit.co/v3/payment_tokens', {
      reference_id: referenceId,
      customer_id: xenditCustomerId,
      country: 'PH',
      currency: 'PHP',
      channel_code: 'CARDS',
      channel_properties: {
        card_details: {
          card_number: cardNumber,
          expiry_month: expMonth,
          expiry_year: expYear,
          cvn: cvn,
          cardholder_first_name: firstName,
          cardholder_last_name: lastName,
          cardholder_email: userData.email || `${userId}@xicar.net`,
          cardholder_phone_number: userData.phone || undefined,
        },
        skip_three_ds: false,
        success_return_url: `${baseUrl}/ewallet/card-link-success?user_id=${userId}`,
        failure_return_url: `${baseUrl}/ewallet/card-link-failed?user_id=${userId}`,
      },
      description: 'Save card for Xicar payments',
    }, {
      headers: {
        'Content-Type': 'application/json',
        'Authorization': `Basic ${authToken}`,
        'api-version': '2024-11-11',
      },
    });

    const tokenData = tokenResponse.data;
    console.log('🎫 Payment token created:', tokenData.payment_token_id, 'status:', tokenData.status);

    // Extract card info from token_details
    const tokenDetails = tokenData.token_details || {};
    const maskedNumber = tokenDetails.masked_card_number || cardNumber.slice(-4);
    const cardNetwork = tokenDetails.network || tokenDetails.card_brand || 'CARD';
    const last4 = typeof maskedNumber === 'string' ? maskedNumber.slice(-4) : cardNumber.slice(-4);

    // Save to Firestore
    await db.collection('users').doc(userId)
      .collection('linkedEwallets')
      .doc(tokenData.payment_token_id)
      .set({
        paymentMethodId: tokenData.payment_token_id,
        channelCode: 'CARD',
        channelName: `${cardNetwork} ••••${last4}`,
        type: 'CARD',
        status: tokenData.status === 'ACTIVE' ? 'ACTIVE' : tokenData.status,
        maskedCardNumber: maskedNumber,
        cardNetwork: cardNetwork,
        xenditCustomerId: xenditCustomerId,
        referenceId: referenceId,
        createdAt: admin.firestore.FieldValue.serverTimestamp()
      });

    // Check if 3DS is required
    let authorizeUrl = null;
    if (tokenData.status === 'REQUIRES_ACTION' && tokenData.actions) {
      if (Array.isArray(tokenData.actions)) {
        const webAction = tokenData.actions.find(a => a.url_type === 'WEB' || a.url_type === 'AUTH');
        authorizeUrl = webAction?.url || tokenData.actions[0]?.url;
      }
    }

    res.status(200).json({
      success: true,
      paymentTokenId: tokenData.payment_token_id,
      status: tokenData.status,
      authorizeUrl: authorizeUrl,
      cardNetwork: cardNetwork,
      maskedNumber: maskedNumber,
    });

  } catch (error) {
    console.error('Tokenize and save card error:', error.response?.data || error.message);
    res.status(500).json({
      error: 'Card tokenization failed',
      message: error.response?.data?.message || error.message || 'Unable to tokenize card'
    });
  }
});

/**
 * POST /api/ewallet-linking/save-card
 * Called by the hosted card form after Xendit.js tokenizes the card.
 * Creates a MULTIPLE_USE payment method from the token.
 * 
 * Body: { userId, tokenId, cardInfo }
 */
router.post('/save-card', async (req, res) => {
  try {
    const { userId, tokenId, cardInfo } = req.body;

    if (!userId || !tokenId) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'userId and tokenId are required'
      });
    }

    // Get or create Xendit customer
    const userDoc = await db.collection('users').doc(userId).get();
    const userData = userDoc.exists ? userDoc.data() : {};
    let xenditCustomerId = userData.xenditCustomerId;

    if (!xenditCustomerId) {
      const givenNames = userData.fullName || userData.name || 'User';
      const customerPayload = {
        reference_id: userId,
        type: 'INDIVIDUAL',
        individual_detail: { given_names: givenNames },
      };
      if (userData.email) customerPayload.email = userData.email;
      if (userData.phone) customerPayload.mobile_number = userData.phone;
      const customer = await xenditService.createCustomer(customerPayload);
      xenditCustomerId = customer.id;
      await db.collection('users').doc(userId).update({ xenditCustomerId });
    }

    const baseUrl = process.env.FRONTEND_URL || 'https://apixicar.xicar.net';

    // Create a MULTIPLE_USE payment method using the token
    const result = await xenditService.linkCard({
      customerId: xenditCustomerId,
      tokenId: tokenId,
      successRedirectUrl: `${baseUrl}/ewallet/card-link-success?user_id=${userId}`,
      failureRedirectUrl: `${baseUrl}/ewallet/card-link-failed?user_id=${userId}`,
    });

    // Extract last 4 digits and card network from cardInfo or result
    const maskedNumber = cardInfo?.masked_card_number || result?.card?.channel_properties?.card_last_four || '****';
    const cardNetwork = cardInfo?.card_brand || result?.card?.network || 'CARD';

    // Save to Firestore
    await db.collection('users').doc(userId)
      .collection('linkedEwallets')
      .doc(result.id)
      .set({
        paymentMethodId: result.id,
        channelCode: 'CARD',
        channelName: `${cardNetwork} ••••${maskedNumber.slice(-4)}`,
        type: 'CARD',
        status: result.status,
        maskedCardNumber: maskedNumber,
        cardNetwork: cardNetwork,
        xenditCustomerId: xenditCustomerId,
        createdAt: admin.firestore.FieldValue.serverTimestamp()
      });

    // Check if 3DS is required
    let authorizeUrl = null;
    if (result.status === 'REQUIRES_ACTION' && result.actions) {
      if (Array.isArray(result.actions)) {
        const webAction = result.actions.find(a => a.url_type === 'WEB' || a.url_type === 'AUTH');
        authorizeUrl = webAction?.url || result.actions[0]?.url;
      }
    }

    res.status(200).json({
      success: true,
      paymentMethodId: result.id,
      status: result.status,
      authorizeUrl: authorizeUrl,
      cardNetwork: cardNetwork,
      maskedNumber: maskedNumber,
    });

  } catch (error) {
    console.error('Save card error:', error);
    res.status(500).json({
      error: 'Card saving failed',
      message: error.message || 'Unable to save card'
    });
  }
});

/**
 * POST /api/ewallet-linking/pay-card
 * Create a payment using a linked card.
 * 
 * Body: { userId, paymentMethodId, amount, orderId, description?, metadata? }
 */
router.post('/pay-card', async (req, res) => {
  try {
    const { userId, paymentMethodId, amount, orderId, description, metadata } = req.body;

    if (!userId || !paymentMethodId || !amount || !orderId) {
      return res.status(400).json({
        error: 'Missing required fields',
        message: 'userId, paymentMethodId, amount, and orderId are required'
      });
    }

    const linkDoc = await db.collection('users').doc(userId)
      .collection('linkedEwallets')
      .doc(paymentMethodId)
      .get();

    if (!linkDoc.exists || linkDoc.data().status !== 'ACTIVE') {
      return res.status(400).json({
        error: 'Invalid payment method',
        message: 'This card is not linked or has expired. Please re-link.'
      });
    }

    const referenceId = `xicar-card-${orderId}-${Date.now()}`;

    const result = await xenditService.createTokenizedCardPayment({
      paymentMethodId: paymentMethodId,
      referenceId: referenceId,
      amount: amount,
      currency: 'PHP',
      metadata: {
        order_id: orderId,
        user_id: userId,
        description: description || 'XICAR Payment',
        ...(metadata || {})
      }
    });

    await db.collection('payments').doc(result.id).set({
      paymentId: result.id,
      referenceId: referenceId,
      userId: userId,
      amount: amount,
      status: result.status,
      paymentMethodId: paymentMethodId,
      channelCode: 'CARD',
      type: 'tokenized_card',
      orderId: orderId,
      createdAt: admin.firestore.FieldValue.serverTimestamp()
    });

    res.status(200).json({
      success: true,
      paymentId: result.id,
      referenceId: referenceId,
      status: result.status,
      amount: amount
    });

  } catch (error) {
    console.error('Tokenized card payment error:', error);
    res.status(500).json({
      error: 'Payment failed',
      message: error.message || 'Unable to process linked card payment'
    });
  }
});

// ==================== HOSTED CARD FORM ====================

// Hosted card form page — uses Xendit.js to securely tokenize card
router.get('/card-form', (req, res) => {
  const { user_id } = req.query;
  const publicKey = process.env.XENDIT_PUBLIC_KEY;
  const baseUrl = process.env.FRONTEND_URL || 'https://apixicar.xicar.net';

  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
      <title>Link Your Card</title>
      <script src="https://js.xendit.co/v1/xendit.min.js"><\/script>
      <style>
        * { box-sizing: border-box; margin: 0; padding: 0; }
        body {
          font-family: -apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Segoe UI', sans-serif;
          min-height: 100vh;
          background: #f5f6fa;
          -webkit-font-smoothing: antialiased;
        }
        .container { padding: 20px 16px 40px; max-width: 440px; margin: 0 auto; }

        /* Card Preview */
        .card-preview {
          background: linear-gradient(135deg, #1a1a2e 0%, #16213e 50%, #0f3460 100%);
          border-radius: 16px;
          padding: 24px;
          color: white;
          margin-bottom: 24px;
          position: relative;
          overflow: hidden;
          min-height: 180px;
          box-shadow: 0 8px 32px rgba(15, 52, 96, 0.35);
        }
        .card-preview::before {
          content: '';
          position: absolute;
          top: -50%; right: -30%;
          width: 200px; height: 200px;
          background: radial-gradient(circle, rgba(255,255,255,0.08) 0%, transparent 70%);
          border-radius: 50%;
        }
        .card-preview::after {
          content: '';
          position: absolute;
          bottom: -40%; left: -20%;
          width: 180px; height: 180px;
          background: radial-gradient(circle, rgba(255,255,255,0.05) 0%, transparent 70%);
          border-radius: 50%;
        }
        .card-chip {
          width: 40px; height: 30px;
          background: linear-gradient(135deg, #d4af37, #f2d06b);
          border-radius: 6px;
          margin-bottom: 20px;
          position: relative;
        }
        .card-chip::after {
          content: '';
          position: absolute;
          top: 50%; left: 4px; right: 4px;
          height: 1px;
          background: rgba(0,0,0,0.15);
        }
        .card-number-preview {
          font-size: 20px;
          letter-spacing: 3px;
          font-weight: 500;
          margin-bottom: 16px;
          font-variant-numeric: tabular-nums;
          position: relative;
          z-index: 1;
        }
        .card-bottom {
          display: flex;
          justify-content: space-between;
          align-items: flex-end;
          position: relative;
          z-index: 1;
        }
        .card-label {
          font-size: 9px;
          text-transform: uppercase;
          letter-spacing: 1.5px;
          opacity: 0.5;
          margin-bottom: 4px;
        }
        .card-value {
          font-size: 14px;
          font-weight: 500;
          letter-spacing: 1px;
        }
        .card-brand {
          font-size: 22px;
          font-weight: 700;
          opacity: 0.9;
          letter-spacing: 1px;
        }

        /* Form */
        .form-card {
          background: white;
          border-radius: 16px;
          padding: 24px;
          box-shadow: 0 2px 12px rgba(0,0,0,0.04);
        }
        .input-group {
          margin-bottom: 20px;
          position: relative;
        }
        .input-group label {
          display: block;
          font-size: 12px;
          font-weight: 600;
          color: #8e8e93;
          text-transform: uppercase;
          letter-spacing: 0.8px;
          margin-bottom: 8px;
        }
        .input-wrapper {
          position: relative;
          display: flex;
          align-items: center;
        }
        .input-wrapper .input-icon {
          position: absolute;
          left: 14px;
          width: 20px;
          height: 20px;
          display: flex;
          align-items: center;
          justify-content: center;
          color: #c7c7cc;
          pointer-events: none;
          transition: color 0.2s;
        }
        .input-wrapper input {
          width: 100%;
          padding: 14px 14px 14px 44px;
          border: 1.5px solid #e5e5ea;
          border-radius: 12px;
          font-size: 16px;
          font-weight: 500;
          color: #1c1c1e;
          outline: none;
          transition: all 0.2s;
          background: #fafafa;
          -webkit-appearance: none;
        }
        .input-wrapper input:focus {
          border-color: #007aff;
          background: white;
          box-shadow: 0 0 0 3px rgba(0, 122, 255, 0.1);
        }
        .input-wrapper input:focus + .input-icon,
        .input-wrapper input:focus ~ .input-icon {
          color: #007aff;
        }
        .input-wrapper input::placeholder {
          color: #c7c7cc;
          font-weight: 400;
        }
        .input-row {
          display: flex;
          gap: 12px;
        }
        .input-row .input-group { flex: 1; }

        .brand-badge {
          position: absolute;
          right: 14px;
          top: 50%;
          transform: translateY(-50%);
          font-size: 12px;
          font-weight: 700;
          padding: 3px 8px;
          border-radius: 4px;
          background: #f2f2f7;
          color: #8e8e93;
          transition: all 0.3s;
          opacity: 0;
        }
        .brand-badge.visible {
          opacity: 1;
        }
        .brand-badge.visa { background: #1a1f71; color: white; }
        .brand-badge.mastercard { background: #eb001b; color: white; }
        .brand-badge.jcb { background: #0e4c96; color: white; }
        .brand-badge.amex { background: #006fcf; color: white; }

        .error-msg {
          background: #fff2f2;
          border: 1px solid #ffcdd2;
          color: #c62828;
          padding: 12px 16px;
          border-radius: 10px;
          font-size: 13px;
          margin-bottom: 16px;
          display: none;
          text-align: center;
        }

        .submit-btn {
          width: 100%;
          padding: 16px;
          background: #007aff;
          color: white;
          border: none;
          border-radius: 14px;
          font-size: 17px;
          font-weight: 600;
          cursor: pointer;
          transition: all 0.2s;
          position: relative;
          overflow: hidden;
        }
        .submit-btn:active { transform: scale(0.98); }
        .submit-btn:disabled {
          background: #b0d4ff;
          cursor: not-allowed;
          transform: none;
        }
        .submit-btn .spinner {
          display: none;
          width: 20px; height: 20px;
          border: 2.5px solid rgba(255,255,255,0.3);
          border-top-color: white;
          border-radius: 50%;
          animation: spin 0.6s linear infinite;
          margin: 0 auto;
        }
        .submit-btn.loading .btn-text { display: none; }
        .submit-btn.loading .spinner { display: block; }
        @keyframes spin { to { transform: rotate(360deg); } }

        .secure-badge {
          display: flex;
          align-items: center;
          justify-content: center;
          gap: 6px;
          margin-top: 16px;
          font-size: 11px;
          color: #aeaeb2;
        }
        .secure-badge svg { width: 12px; height: 12px; fill: #34c759; }

        /* Success State */
        .success-section {
          display: none;
          text-align: center;
          padding: 20px 0;
        }
        .success-checkmark {
          width: 72px; height: 72px;
          border-radius: 50%;
          background: #34c759;
          margin: 0 auto 20px;
          display: flex;
          align-items: center;
          justify-content: center;
          animation: popIn 0.4s cubic-bezier(0.175, 0.885, 0.32, 1.275);
        }
        .success-checkmark svg { width: 36px; height: 36px; fill: white; }
        @keyframes popIn {
          0% { transform: scale(0); opacity: 0; }
          100% { transform: scale(1); opacity: 1; }
        }
        .success-section h2 {
          font-size: 22px;
          font-weight: 700;
          color: #1c1c1e;
          margin-bottom: 6px;
        }
        .success-section p {
          font-size: 14px;
          color: #8e8e93;
          margin-bottom: 24px;
        }
        .success-section .return-btn {
          display: inline-block;
          padding: 14px 40px;
          background: #007aff;
          color: white;
          text-decoration: none;
          border-radius: 14px;
          font-weight: 600;
          font-size: 16px;
        }
      </style>
    </head>
    <body>
      <div class="container">
        <div id="form-section">
          <!-- Card Preview -->
          <div class="card-preview">
            <div class="card-chip"></div>
            <div class="card-number-preview" id="card-preview-number">•••• •••• •••• ••••</div>
            <div class="card-bottom">
              <div>
                <div class="card-label">Expiry</div>
                <div class="card-value" id="card-preview-expiry">MM/YY</div>
              </div>
              <div class="card-brand" id="card-preview-brand"></div>
            </div>
          </div>

          <!-- Form -->
          <div class="form-card">
            <form id="card-form" onsubmit="return handleSubmit(event)">
              <div class="input-group">
                <label>Card Number</label>
                <div class="input-wrapper">
                  <input type="text" id="card-number" placeholder="0000 0000 0000 0000" maxlength="19" inputmode="numeric" required autocomplete="cc-number">
                  <div class="input-icon">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="1" y="4" width="22" height="16" rx="3"/><line x1="1" y1="10" x2="23" y2="10"/></svg>
                  </div>
                  <div class="brand-badge" id="brand-badge"></div>
                </div>
              </div>

              <div class="input-row">
                <div class="input-group">
                  <label>Expiry Date</label>
                  <div class="input-wrapper">
                    <input type="text" id="card-expiry" placeholder="MM / YY" maxlength="5" inputmode="numeric" required autocomplete="cc-exp">
                    <div class="input-icon">
                      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="4" width="18" height="18" rx="2"/><line x1="16" y1="2" x2="16" y2="6"/><line x1="8" y1="2" x2="8" y2="6"/><line x1="3" y1="10" x2="21" y2="10"/></svg>
                    </div>
                  </div>
                </div>
                <div class="input-group">
                  <label>CVV</label>
                  <div class="input-wrapper">
                    <input type="password" id="card-cvv" placeholder="•••" maxlength="4" inputmode="numeric" required autocomplete="cc-csc">
                    <div class="input-icon">
                      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0110 0v4"/></svg>
                    </div>
                  </div>
                </div>
              </div>

              <div class="error-msg" id="error-msg"></div>

              <button type="submit" class="submit-btn" id="submit-btn">
                <span class="btn-text">Link Card</span>
                <div class="spinner"></div>
              </button>
            </form>

            <div class="secure-badge">
              <svg viewBox="0 0 24 24"><path d="M12 1L3 5v6c0 5.55 3.84 10.74 9 12 5.16-1.26 9-6.45 9-12V5l-9-4z"/></svg>
              <span>Secured by Xendit — your card details are encrypted</span>
            </div>
          </div>
        </div>

        <div class="success-section" id="success-section">
          <div class="success-checkmark">
            <svg viewBox="0 0 24 24"><path d="M9 16.17L4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41L9 16.17z"/></svg>
          </div>
          <h2>Card Linked!</h2>
          <p>Your card has been saved securely for future payments.</p>
          <a href="xicar://card-linked" class="return-btn">Done</a>
        </div>
      </div>

      <script>
        console.log('🔗 Card form loaded for user: ${user_id}');
        console.log('🔑 Xendit public key:', '${publicKey}'.substring(0, 20) + '...');
        
        Xendit.setPublishableKey('${publicKey}');

        var cardNumInput = document.getElementById('card-number');
        var expiryInput = document.getElementById('card-expiry');
        var previewNum = document.getElementById('card-preview-number');
        var previewExpiry = document.getElementById('card-preview-expiry');
        var previewBrand = document.getElementById('card-preview-brand');
        var brandBadge = document.getElementById('brand-badge');

        console.log('📋 Elements found:', {
          cardNum: !!cardNumInput,
          expiry: !!expiryInput,
          previewNum: !!previewNum,
          previewExpiry: !!previewExpiry
        });

        function detectBrand(num) {
          if (/^4/.test(num)) return 'VISA';
          if (/^5[1-5]/.test(num) || /^2[2-7]/.test(num)) return 'Mastercard';
          if (/^3[47]/.test(num)) return 'AMEX';
          if (/^35/.test(num)) return 'JCB';
          return '';
        }

        function formatCardNumber(val) {
          var digits = val.replace(/[^0-9]/g, '').substring(0, 16);
          var parts = [];
          for (var i = 0; i < digits.length; i += 4) {
            parts.push(digits.substring(i, i + 4));
          }
          return parts.join(' ');
        }

        function formatExpiry(val) {
          var digits = val.replace(/[^0-9]/g, '').substring(0, 4);
          if (digits.length >= 2) {
            return digits.substring(0, 2) + '/' + digits.substring(2);
          }
          return digits;
        }

        // Card number formatting
        cardNumInput.addEventListener('input', function() {
          var raw = cardNumInput.value;
          var formatted = formatCardNumber(raw);
          console.log('💳 Card input:', raw, '->', formatted);
          cardNumInput.value = formatted;

          var digits = formatted.replace(/[^0-9]/g, '');
          var display = formatted || '•••• •••• •••• ••••';
          previewNum.textContent = display;

          var brand = detectBrand(digits);
          previewBrand.textContent = brand;
          brandBadge.textContent = brand;
          brandBadge.className = 'brand-badge' + (brand ? ' visible ' + brand.toLowerCase() : '');
        });

        // Expiry formatting
        expiryInput.addEventListener('input', function() {
          var raw = expiryInput.value;
          var formatted = formatExpiry(raw);
          console.log('📅 Expiry input:', raw, '->', formatted);
          expiryInput.value = formatted;
          previewExpiry.textContent = formatted || 'MM/YY';
        });

        function showError(msg) {
          const el = document.getElementById('error-msg');
          el.textContent = msg;
          el.style.display = 'block';
        }

        function setLoading(loading) {
          const btn = document.getElementById('submit-btn');
          btn.disabled = loading;
          if (loading) {
            btn.classList.add('loading');
          } else {
            btn.classList.remove('loading');
          }
        }

        function handleSubmit(e) {
          e.preventDefault();
          setLoading(true);
          document.getElementById('error-msg').style.display = 'none';

          var cardNum = cardNumInput.value.replace(/[^0-9]/g, '');
          var expiry = expiryInput.value.split('/');
          var cvv = document.getElementById('card-cvv').value;
          console.log('📤 Submitting card:', cardNum.substring(0,6) + '...', 'exp:', expiry, 'cvv:', cvv.length + ' chars');

          if (cardNum.length < 13) { showError('Please enter a valid card number'); setLoading(false); return false; }
          if (!expiry[0] || !expiry[1]) { showError('Please enter expiry date'); setLoading(false); return false; }
          if (cvv.length < 3) { showError('Please enter CVV'); setLoading(false); return false; }

          var month = expiry[0];
          var year = '20' + (expiry[1] || '');

          console.log('🔐 Creating Xendit token... month:', month, 'year:', year);
          Xendit.card.createToken({
            amount: 10000,
            card_number: cardNum,
            card_exp_month: month,
            card_exp_year: year,
            card_cvn: cvv,
            is_multiple_use: true,
            should_authenticate: true,
          }, function(err, token) {
            if (err) {
              console.error('❌ Xendit tokenize error:', err);
              showError(err.message || 'Failed to tokenize card');
              setLoading(false);
              return;
            }
            console.log('✅ Token created:', token.id, 'status:', token.status, 'brand:', token.card_brand);

            if (token.status === 'IN_REVIEW') {
              window.location.href = token.payer_authentication_url;
              return;
            }

            if (token.status === 'VERIFIED' || token.status === 'FAILED') {
              saveCard(token);
            }
          });

          return false;
        }

        async function saveCard(token) {
          console.log('💾 Saving card to backend... tokenId:', token.id);
          try {
            const response = await fetch('${baseUrl}/api/ewallet-linking/save-card', {
              method: 'POST',
              headers: {
                'Content-Type': 'application/json',
                'x-api-key': new URLSearchParams(window.location.search).get('api_key') || ''
              },
              body: JSON.stringify({
                userId: '${user_id}',
                tokenId: token.id,
                cardInfo: {
                  masked_card_number: token.masked_card_number,
                  card_brand: token.card_brand,
                }
              })
            });

            const data = await response.json();
            console.log('📦 Save card response:', JSON.stringify(data));

            if (data.success) {
              if (data.authorizeUrl) {
                window.location.href = data.authorizeUrl;
              } else {
                document.getElementById('form-section').style.display = 'none';
                const success = document.getElementById('success-section');
                success.style.display = 'block';
                setTimeout(() => { window.location.href = 'xicar://card-linked'; }, 2500);
              }
            } else {
              showError(data.message || 'Failed to save card');
              setLoading(false);
            }
          } catch (err) {
            showError('Network error. Please try again.');
            setLoading(false);
          }
        }
      <\/script>
    </body>
    </html>
  `);
});

// Card link success page
router.get('/card-link-success', (req, res) => {
  const userId = req.query.user_id || '';
  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Card Linked!</title>
      <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; display: flex; justify-content: center; align-items: center; min-height: 100vh; margin: 0; background: linear-gradient(135deg, #dbeafe, #bfdbfe); }
        .card { background: white; border-radius: 16px; padding: 40px; text-align: center; box-shadow: 0 4px 24px rgba(0,0,0,0.1); max-width: 400px; }
        .icon { font-size: 60px; margin-bottom: 16px; }
        h1 { color: #1e40af; font-size: 24px; margin-bottom: 8px; }
        p { color: #6b7280; font-size: 14px; }
        a { display: inline-block; margin-top: 20px; padding: 12px 32px; background: #1e40af; color: white; text-decoration: none; border-radius: 8px; font-weight: 600; }
      </style>
    </head>
    <body>
      <div class="card">
        <div class="icon">💳</div>
        <h1>Card Linked!</h1>
        <p>Your card has been saved securely. You can now pay with one tap.</p>
        <p style="font-size:12px;color:#9ca3af;margin-top:12px;">Redirecting to app...</p>
        <a href="xicar://card-linked">Return to App</a>
      </div>
      <script>
        // Try custom scheme immediately to trigger app open + close browser
        window.location.href = 'xicar://card-linked';
        // Fallback: try again after a short delay
        setTimeout(function() { window.location.href = 'xicar://card-linked'; }, 1500);
      </script>
    </body>
    </html>
  `);
});

// Card link failure page
router.get('/card-link-failed', (req, res) => {
  res.send(`
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Card Linking Failed</title>
      <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; display: flex; justify-content: center; align-items: center; min-height: 100vh; margin: 0; background: linear-gradient(135deg, #fee2e2, #fecaca); }
        .card { background: white; border-radius: 16px; padding: 40px; text-align: center; box-shadow: 0 4px 24px rgba(0,0,0,0.1); max-width: 400px; }
        .icon { font-size: 60px; margin-bottom: 16px; }
        h1 { color: #dc2626; font-size: 24px; margin-bottom: 8px; }
        p { color: #6b7280; font-size: 14px; }
        a { display: inline-block; margin-top: 20px; padding: 12px 32px; background: #dc2626; color: white; text-decoration: none; border-radius: 8px; font-weight: 600; }
      </style>
    </head>
    <body>
      <div class="card">
        <div class="icon">❌</div>
        <h1>Card Linking Failed</h1>
        <p>We couldn't save your card. Please try again from the app.</p>
        <a href="xicar://card-link-failed">Return to App</a>
      </div>
      <script>
        setTimeout(() => { window.location.href = 'xicar://card-link-failed'; }, 2000);
      </script>
    </body>
    </html>
  `);
});

module.exports = router;
