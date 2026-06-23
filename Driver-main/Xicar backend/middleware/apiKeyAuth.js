/**
 * API Key Authentication Middleware
 * 
 * Validates that incoming requests contain a valid API key in the headers.
 * Only your app should know this key — set it in your .env file and in your app's HTTP headers.
 * 
 * Header format: x-api-key: your_secret_api_key_here
 */

const API_KEY = process.env.API_SECRET_KEY;

/**
 * Middleware: Require valid API key for all protected routes
 */
const requireApiKey = (req, res, next) => {
  // Skip API key check if not configured (warn in console)
  if (!API_KEY) {
    console.warn('⚠️  WARNING: API_SECRET_KEY is not set in environment variables! All requests are being allowed without authentication.');
    return next();
  }

  const clientApiKey = req.headers['x-api-key'];

  if (!clientApiKey) {
    console.warn(`🚫 Rejected request (no API key): ${req.method} ${req.originalUrl} from ${req.ip}`);
    return res.status(401).json({
      error: 'Unauthorized',
      message: 'Missing API key. Include x-api-key header in your request.'
    });
  }

  if (clientApiKey !== API_KEY) {
    console.warn(`🚫 Rejected request (invalid API key): ${req.method} ${req.originalUrl} from ${req.ip}`);
    return res.status(403).json({
      error: 'Forbidden',
      message: 'Invalid API key.'
    });
  }

  // API key is valid — proceed
  next();
};

/**
 * Middleware: Verify Xendit webhook token
 * Xendit sends the webhook verification token in the x-callback-token header.
 * This ensures only real Xendit webhooks are processed.
 */
const verifyWebhookToken = (req, res, next) => {
  const webhookToken = process.env.XENDIT_WEBHOOK_TOKEN;

  if (!webhookToken) {
    console.warn('⚠️  WARNING: XENDIT_WEBHOOK_TOKEN is not set! Webhook verification is disabled.');
    return next();
  }

  const callbackToken = req.headers['x-callback-token'];

  if (!callbackToken) {
    console.warn(`🚫 Rejected webhook (no callback token): ${req.method} ${req.originalUrl} from ${req.ip}`);
    return res.status(401).json({
      error: 'Unauthorized',
      message: 'Missing webhook verification token.'
    });
  }

  if (callbackToken !== webhookToken) {
    console.warn(`🚫 Rejected webhook (invalid token): ${req.method} ${req.originalUrl} from ${req.ip}`);
    return res.status(403).json({
      error: 'Forbidden',
      message: 'Invalid webhook verification token.'
    });
  }

  // Webhook token is valid
  next();
};

module.exports = {
  requireApiKey,
  verifyWebhookToken
};
