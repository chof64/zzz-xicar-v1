/**
 * Maya Wallet Linking Routes
 * 
 * Flow:
 * 1. POST /create → Creates wallet link, returns redirectUrl for Maya login
 * 2. Customer authorizes on Maya login page
 * 3. Maya redirects to success/failed/cancel pages
 * 4. GET /:linkId → Check link status
 */

const express = require('express');
const axios = require('axios');
const router = express.Router();

const MAYA_BASE_URL = process.env.MAYA_BASE_URL || 'https://pg-sandbox.paymaya.com';
const MAYA_PUBLIC_KEY = process.env.MAYA_PUBLIC_KEY;
const MAYA_SECRET_KEY = process.env.MAYA_SECRET_KEY;
const SERVER_URL = 'https://apixicar.xicar.net';

// In-memory store (use Firestore in production later)
const linkStore = new Map();

function getBasicAuth(apiKey) {
  return 'Basic ' + Buffer.from(apiKey + ':').toString('base64');
}

/**
 * POST /create — Create a Maya Wallet Link
 * Uses PUBLIC key
 */
router.post('/create', async (req, res) => {
  try {
    if (!MAYA_PUBLIC_KEY) {
      return res.status(500).json({ error: 'MAYA_PUBLIC_KEY not configured' });
    }

    const { userId, requestReferenceNumber } = req.body;

    if (!userId) {
      return res.status(400).json({ error: 'userId is required' });
    }

    const refNum = requestReferenceNumber || `XL-${userId.slice(0, 10)}-${Date.now()}`;

    const payload = {
      requestReferenceNumber: refNum,
      redirectUrl: {
        success: `${SERVER_URL}/maya/link/success?userId=${userId}`,
        failure: `${SERVER_URL}/maya/link/failed?userId=${userId}`,
        cancel: `${SERVER_URL}/maya/link/cancel?userId=${userId}`,
      },
    };

    console.log(`🔗 Creating Maya wallet link for user: ${userId}`);
    console.log(`📤 POST ${MAYA_BASE_URL}/payby/v2/paymaya/link`);
    console.log(`📦 Payload:`, JSON.stringify(payload, null, 2));

    const response = await axios.post(
      `${MAYA_BASE_URL}/payby/v2/paymaya/link`,
      payload,
      {
        headers: {
          'Content-Type': 'application/json',
          'Authorization': getBasicAuth(MAYA_PUBLIC_KEY),
        },
        timeout: 15000,
      }
    );

    const { linkId, redirectUrl } = response.data;

    console.log(`✅ Wallet link created — linkId: ${linkId}`);
    console.log(`🔗 Redirect URL: ${redirectUrl}`);

    linkStore.set(linkId, {
      linkId,
      userId,
      requestReferenceNumber: refNum,
      status: 'PENDING',
      createdAt: new Date().toISOString(),
    });

    res.json({
      success: true,
      linkId,
      redirectUrl,
      requestReferenceNumber: refNum,
      message: 'Redirect the customer to the redirectUrl to authorize Maya wallet linking',
    });

  } catch (error) {
    console.error('❌ Create wallet link error:', error.response?.data || error.message);
    console.error('❌ Status:', error.response?.status);
    res.status(error.response?.status || 500).json({
      error: 'Failed to create Maya wallet link',
      details: error.response?.data || error.message,
    });
  }
});

/**
 * GET /:linkId — Get Maya Wallet Link details
 * Uses SECRET key
 *
 * ⚠️ Must be declared AFTER the literal redirect-page routes below
 * (/success, /failed, /cancel) otherwise Express matches those paths
 * against :linkId (with linkId="success" etc.) and Maya responds with
 * PYBY0009 "Wallet does not exist."
 */

// ============ REDIRECT PAGES (browser callbacks from Maya) ============
// These must come BEFORE the /:linkId route.

router.get('/success', (req, res) => {
  const { userId } = req.query;
  const deepLink = `xicaruser://maya-link-success?userId=${userId || ''}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Maya Linked</title><style>body{margin:0;padding:0;min-height:100vh;background:#14B8A6;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.container{padding:40px}.message{font-size:28px;font-weight:600;margin-bottom:12px}.sub{font-size:16px;opacity:0.9}</style></head><body><div class="container"><div class="message">✅ Maya Wallet Linked!</div><div class="sub">You can now close this page and return to the app.</div></div><script>setTimeout(()=>{window.location.href='${deepLink}'},1500);</script></body></html>`);
});

router.get('/failed', (req, res) => {
  const { userId } = req.query;
  const deepLink = `xicaruser://maya-link-failed?userId=${userId || ''}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Link Failed</title><style>body{margin:0;padding:0;min-height:100vh;background:#f5576c;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.container{padding:40px}.message{font-size:28px;font-weight:600;margin-bottom:12px}.sub{font-size:16px;opacity:0.9}</style></head><body><div class="container"><div class="message">❌ Wallet Link Failed</div><div class="sub">Please try again from the app.</div></div><script>setTimeout(()=>{window.location.href='${deepLink}'},1500);</script></body></html>`);
});

router.get('/cancel', (req, res) => {
  const { userId } = req.query;
  const deepLink = `xicaruser://maya-link-cancelled?userId=${userId || ''}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Link Cancelled</title><style>body{margin:0;padding:0;min-height:100vh;background:#ff9800;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.container{padding:40px}.message{font-size:28px;font-weight:600;margin-bottom:12px}.sub{font-size:16px;opacity:0.9}</style></head><body><div class="container"><div class="message">⚠️ Wallet Link Cancelled</div><div class="sub">You can try again anytime from the app.</div></div><script>setTimeout(()=>{window.location.href='${deepLink}'},1500);</script></body></html>`);
});

/**
 * GET /:linkId — Get Maya Wallet Link details
 * Uses SECRET key
 */
router.get('/:linkId', async (req, res) => {
  try {
    if (!MAYA_SECRET_KEY) {
      return res.status(500).json({ error: 'MAYA_SECRET_KEY not configured' });
    }

    const { linkId } = req.params;

    console.log(`🔍 Getting wallet link status — linkId: ${linkId}`);

    const response = await axios.get(
      `${MAYA_BASE_URL}/payby/v2/paymaya/link/${linkId}`,
      {
        headers: {
          'Authorization': getBasicAuth(MAYA_SECRET_KEY),
        },
        timeout: 15000,
      }
    );

    const linkData = response.data;
    console.log(`📥 Link status:`, JSON.stringify(linkData, null, 2));

    // Maya's link-status response does not expose a top-level status field.
    // A successful link is indicated by `card.state === 'VERIFIED'` (or
    // sometimes `linkData.state`/`linkData.status`). Derive a normalized
    // status so the client can reason about it uniformly.
    const cardState = linkData.card?.state;
    const derivedStatus =
      linkData.status ||
      linkData.state ||
      (cardState === 'VERIFIED' ? 'ACTIVE'
        : cardState === 'EXPIRED' ? 'EXPIRED'
        : cardState === 'FAILED' ? 'FAILED'
        : cardState || 'UNKNOWN');

    const stored = linkStore.get(linkId);
    if (stored) {
      stored.status = derivedStatus;
      stored.linkedAt = linkData.linkedAt || linkData.updatedAt;
      stored.mayaResponse = linkData;
    }

    res.json({
      success: true,
      linkId,
      status: derivedStatus,
      cardState: cardState || null,
      data: linkData,
      localRecord: stored || null,
    });

  } catch (error) {
    console.error('❌ Get wallet link error:', error.response?.data || error.message);
    res.status(error.response?.status || 500).json({
      error: 'Failed to get Maya wallet link',
      details: error.response?.data || error.message,
    });
  }
});

/**
 * GET / — List all stored links (debugging)
 */
router.get('/', (req, res) => {
  const links = Array.from(linkStore.values());
  res.json({ total: links.length, links });
});

module.exports = router;
