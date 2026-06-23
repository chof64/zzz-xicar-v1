const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const morgan = require('morgan');
const rateLimit = require('express-rate-limit');
require('dotenv').config();

// Import routes — Payment (Xendit)
const paymentRoutes = require('./routes/payments');
const directPaymentRoutes = require('./routes/direct-payments');
const webhookRoutes = require('./routes/webhooks');
const scheduledRidesRoutes = require('./routes/scheduled-rides');
const driverPayoutRoutes = require('./routes/driver-payouts');
const adminRoutes = require('./routes/admin');
const ewalletLinkingRoutes = require('./routes/ewallet-linking');

// Import routes — Merged services
const googleMapsRoutes = require('./routes/google-maps');   // Google Maps API proxy
const osmRoutes = require('./routes/osm');                  // OSM/OSRM routing
const vertexAiRoutes = require('./routes/vertex-ai');       // Vertex AI (Gemini + Imagen)
const otpRoutes = require('./routes/otp');                  // OTP/SMS verification
const smsRoutes = require('./routes/sms');                  // Admin custom SMS (Movider)
const qrRedirectRoutes = require('./routes/qr-redirect');   // QR code App Store redirects

// Import routes — Maya Business API
const mayaLinkRoutes = require('./routes/maya-link');        // Maya wallet linking
const mayaChargeRoutes = require('./routes/maya-charge');    // Maya charge linked wallet
const mayaCardRoutes = require('./routes/maya-cards');       // Maya vault card (Pay & Save)
const mayaCheckoutRoutes = require('./routes/maya-checkout'); // Maya one-time payment
const mayaTopupRoutes = require('./routes/maya-topup');      // Maya hosted checkout for wallet top-ups
const mayaQrRoutes = require('./routes/maya-qr');            // Maya dynamic QRPh
const mayaRefundRoutes = require('./routes/maya-refund');     // Maya refund/cancel
const mayaWebhookRoutes = require('./routes/maya-webhooks'); // Maya webhook callbacks

// Import security middleware
const { requireApiKey, verifyWebhookToken } = require('./middleware/apiKeyAuth');

const app = express();
const PORT = process.env.PORT || 3000;

// Trust proxy - Required for reverse proxy (Hostinger/Render) and rate limiting
app.set('trust proxy', 1);

// Security middleware
app.use(helmet({
  contentSecurityPolicy: true,
  crossOriginEmbedderPolicy: true,
  crossOriginOpenerPolicy: true,
  crossOriginResourcePolicy: { policy: "same-origin" },
  dnsPrefetchControl: true,
  frameguard: { action: 'deny' },
  hidePoweredBy: true,
  hsts: { maxAge: 31536000, includeSubDomains: true },
  ieNoOpen: true,
  noSniff: true,
  referrerPolicy: { policy: 'no-referrer' },
  xssFilter: true,
}));

// ============ DDoS / RATE LIMITING ============

// Global rate limit — 100 requests per 15 min per IP
const globalLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 100,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many requests from this IP, please try again later.' },
  keyGenerator: (req) => req.ip,
  skip: (req) => req.path.startsWith('/api/otp'),
});
app.use(globalLimiter);

// Strict limit for auth-sensitive routes (OTP, payments)
const authLimiter = rateLimit({
  windowMs: 5 * 60 * 1000,  // 5 minutes
  max: 15,                    // 15 requests per 5 min
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many attempts. Please wait 5 minutes.' },
  keyGenerator: (req) => req.ip,
});

// AI routes — prevent abuse of expensive Vertex AI calls
const aiLimiter = rateLimit({
  windowMs: 1 * 60 * 1000,  // 1 minute
  max: 10,                    // 10 requests per minute
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'AI rate limit exceeded. Please wait a moment.' },
  keyGenerator: (req) => req.ip,
});

// Block suspicious requests — no valid user-agent
app.use((req, res, next) => {
  // Allow health checks and webhooks without user-agent
  if (req.path === '/health' || req.path.startsWith('/api/webhooks') || req.path.startsWith('/api/maya/webhooks')) {
    return next();
  }
  // Block empty user-agents (most bots/scanners)
  const ua = req.headers['user-agent'] || '';
  if (!ua || ua.length < 5) {
    return res.status(403).json({ error: 'Forbidden' });
  }
  next();
});

// Block oversized payloads early (before body parser)
app.use((req, res, next) => {
  const contentLength = parseInt(req.headers['content-length'] || '0', 10);
  // 25MB max (20MB for AI images + overhead)
  if (contentLength > 25 * 1024 * 1024) {
    return res.status(413).json({ error: 'Payload too large' });
  }
  next();
});

// CORS configuration
app.use(cors({
  origin: process.env.FRONTEND_URL || '*',
  credentials: true,
  allowedHeaders: ['Content-Type', 'Authorization', 'x-api-key', 'X-Requested-With']
}));

// Logging
app.use(morgan('combined'));

// Body parsing middleware
app.use(express.json({ limit: '20mb' }));  // Increased for AI image uploads
app.use(express.urlencoded({ extended: true, limit: '20mb' }));

// ============ UNIVERSAL LINKS / APP LINKS ============
// Apple App Site Association — must be served without auth/rate-limit
app.get('/.well-known/apple-app-site-association', (req, res) => {
  res.set('Content-Type', 'application/json');
  res.json({
    applinks: {
      apps: [],
      details: [
        {
          appID: '8TJ5R4WZPS.com.xicar.userapp',
          paths: ['/payment/success*', '/payment/failed*', '/payment/cancelled*', '/payment/booking-success*', '/payment/booking-failed*', '/payment/booking-cancelled*', '/ewallet/card-link-success*', '/ewallet/card-link-failed*'],
        },
        {
          appID: '8TJ5R4WZPS.com.xicardriver',
          paths: ['/driver-payment/success*', '/driver-payment/failed*', '/driver-payment/cancelled*'],
        },
      ],
    },
  });
});

// Android Asset Links
app.get('/.well-known/assetlinks.json', (req, res) => {
  res.set('Content-Type', 'application/json');
  res.json([
    {
      relation: ['delegate_permission/common.handle_all_urls'],
      target: {
        namespace: 'android_app',
        package_name: 'com.xicartaxi.xicar_user',
        sha256_cert_fingerprints: [
          'DD:76:74:7B:31:49:F9:A5:0A:76:28:4D:36:58:38:AE:0F:E5:CC:C1:31:C1:4E:0F:E5:2E:3F:11:E5:A9:10:7A',
        ],
      },
    },
    {
      relation: ['delegate_permission/common.handle_all_urls'],
      target: {
        namespace: 'android_app',
        package_name: 'com.xicardriver',
        sha256_cert_fingerprints: [
          'DD:76:74:7B:31:49:F9:A5:0A:76:28:4D:36:58:38:AE:0F:E5:CC:C1:31:C1:4E:0F:E5:2E:3F:11:E5:A9:10:7A',
        ],
      },
    },
  ]);
});

// ============ PAYMENT ROUTES (Xendit) — stricter rate limit ============
app.use('/api/payments', authLimiter, requireApiKey, paymentRoutes);
app.use('/api/payments', authLimiter, requireApiKey, directPaymentRoutes);
app.use('/api/scheduled-rides', requireApiKey, scheduledRidesRoutes);
app.use('/api/driver-payouts', authLimiter, requireApiKey, driverPayoutRoutes);
app.use('/api/admin', requireApiKey, adminRoutes);
app.use('/api/ewallet-linking', authLimiter, requireApiKey, ewalletLinkingRoutes);

// Webhooks — split mounting:
//   • GET  /api/webhooks/payment-status/:id  — app polling endpoint.
//       Authenticated with x-api-key (NOT the Xendit callback token).
//       Previously this was rejected with "🚫 no callback token" because
//       the whole router sat behind verifyWebhookToken.
//   • POST receivers (real Xendit events) stay behind verifyWebhookToken.
app.use('/api/webhooks', (req, res, next) => {
  // Route the GET polling path through requireApiKey; everything else
  // (webhook receivers) through verifyWebhookToken.
  if (req.method === 'GET' && req.path.startsWith('/payment-status/')) {
    return authLimiter(req, res, () => requireApiKey(req, res, next));
  }
  return verifyWebhookToken(req, res, next);
}, webhookRoutes);

// Payment redirect handlers (no API key — browser redirects from Xendit)
app.use('/payment', paymentRoutes);
app.use('/ewallet', ewalletLinkingRoutes);

// Driver-specific payment redirect handlers (separate paths so AASA opens driver app, not user app)
const driverPaymentRouter = require('express').Router();

driverPaymentRouter.get('/success', (req, res) => {
  const { order_id } = req.query;
  const deepLink = `xicardriver://payment-success?order_id=${order_id || 'unknown'}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Top-up Successful</title><style>body{margin:0;padding:0;min-height:100vh;background:#2196F3;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.message{font-size:24px;font-weight:600}</style></head><body><div class="message">✅ Top-up Successful!</div><script>window.location.href='${deepLink}';</script></body></html>`);
});

driverPaymentRouter.get('/failed', (req, res) => {
  const { order_id } = req.query;
  const deepLink = `xicardriver://payment-failed?order_id=${order_id || 'unknown'}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Payment Failed</title><style>body{margin:0;padding:0;min-height:100vh;background:#f5576c;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.message{font-size:24px;font-weight:600}</style></head><body><div class="message">❌ Payment Failed</div><script>window.location.href='${deepLink}';</script></body></html>`);
});

driverPaymentRouter.get('/cancelled', (req, res) => {
  const { order_id } = req.query;
  const deepLink = `xicardriver://payment-cancelled?order_id=${order_id || 'unknown'}`;
  res.send(`<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>Payment Cancelled</title><style>body{margin:0;padding:0;min-height:100vh;background:#ff9800;display:flex;justify-content:center;align-items:center;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:white;text-align:center}.message{font-size:24px;font-weight:600}</style></head><body><div class="message">⚠️ Payment Cancelled</div><script>window.location.href='${deepLink}';</script></body></html>`);
});

app.use('/driver-payment', driverPaymentRouter);

// ============ GOOGLE MAPS ROUTES ============
app.use('/api/maps', requireApiKey, googleMapsRoutes);

// ============ OSM/OSRM ROUTES ============
app.use('/api/osm', requireApiKey, osmRoutes);

// ============ AI ROUTES (Vertex AI) — stricter rate limit ============
app.use('/api/ai', aiLimiter, requireApiKey, vertexAiRoutes);

// ============ OTP ROUTES (Movider) — rate limit disabled per request ============
app.use('/api/otp', requireApiKey, otpRoutes);

// ============ SMS ROUTES (Admin custom messaging via Movider) ============
app.use('/api/sms', authLimiter, requireApiKey, smsRoutes);

// ============ MAYA ROUTES (Maya Business API) ============
app.use('/api/maya/link', authLimiter, requireApiKey, mayaLinkRoutes);
app.use('/api/maya/charge', authLimiter, requireApiKey, mayaChargeRoutes);
app.use('/api/maya/cards', authLimiter, requireApiKey, mayaCardRoutes);
app.use('/api/maya/checkout', authLimiter, requireApiKey, mayaCheckoutRoutes);
app.use('/api/maya/topup', authLimiter, requireApiKey, mayaTopupRoutes);
app.use('/api/maya/qr', authLimiter, requireApiKey, mayaQrRoutes);
app.use('/api/maya/refund', authLimiter, requireApiKey, mayaRefundRoutes);
app.use('/api/maya/webhooks', mayaWebhookRoutes);  // No API key — Maya sends webhooks directly

// Maya redirect pages (browser callbacks — no API key needed)
app.use('/maya/link', mayaLinkRoutes);
app.use('/maya/checkout', mayaCheckoutRoutes);
app.use('/maya/card', mayaCardRoutes);

// ============ QR CODE REDIRECTS ============
// Endpoints: /go, /driver (App Store redirects)
app.use('/', qrRedirectRoutes);

// Health check endpoint
app.get('/health', (req, res) => {
  res.status(200).json({
    status: 'OK',
    message: 'XICAR Unified Backend is running',
    timestamp: new Date().toISOString(),
    version: '2.0.0',
    services: {
      payments: 'active',
      googleMaps: 'active',
      osm: 'active',
      ai: 'active',
      otp: 'active',
      maya: 'active',
      qrRedirect: 'active'
    }
  });
});

// Root endpoint
app.get('/', (req, res) => {
  res.json({
    message: 'Welcome to XICAR Unified Backend API',
    version: '2.0.0',
    services: {
      payments: {
        prefix: '/api/payments',
        endpoints: [
          'POST /api/payments/create-payment',
          'POST /api/payments/create-card-payment',
          'POST /api/payments/create-ewallet-payment',
          'POST /api/payments/create-qr-payment',
          'GET  /api/payments/status/:id',
          'POST /api/payments/cancel/:id',
          'GET  /api/payments/methods',
        ]
      },
      webhooks: { prefix: '/api/webhooks', endpoints: ['POST /api/webhooks/xendit'] },
      driverPayouts: { prefix: '/api/driver-payouts' },
      scheduledRides: { prefix: '/api/scheduled-rides' },
      admin: {
        prefix: '/api/admin',
        endpoints: [
          'GET /api/admin/balance',
          'GET /api/admin/transactions',
          'GET /api/admin/summary',
          'GET /api/admin/payout-channels',
        ]
      },
      ewalletLinking: {
        prefix: '/api/ewallet-linking',
        endpoints: [
          'POST /api/ewallet-linking/link',
          'POST /api/ewallet-linking/pay',
          'GET  /api/ewallet-linking/linked/:userId',
          'DELETE /api/ewallet-linking/unlink',
          'POST /api/ewallet-linking/tokenize-and-save-card',
          'POST /api/ewallet-linking/save-card',
          'POST /api/ewallet-linking/pay-card',
        ]
      },
      googleMaps: {
        prefix: '/api/maps',
        endpoints: [
          'GET /api/maps/health',
          'GET /api/maps/places/autocomplete',
          'GET /api/maps/places/details',
          'GET /api/maps/directions',
          'POST /api/maps/directions/multi-stop',
          'GET /api/maps/static-maps',
          'POST /api/maps/static-maps/multi-stop',
        ]
      },
      osm: {
        prefix: '/api/osm',
        endpoints: [
          'GET /api/osm/health',
          'GET /api/osm/directions',
          'GET /api/osm/distance-matrix',
          'GET /api/osm/geocode',
          'POST /api/osm/calculate-fare',
        ]
      },
      ai: {
        prefix: '/api/ai',
        endpoints: [
          'POST /api/ai/chat',
          'POST /api/ai/analyze-image',
          'POST /api/ai/enhance-image',
          'POST /api/ai/validate-image',
          'POST /api/ai/clear',
        ]
      },
      otp: {
        prefix: '/api/otp',
        endpoints: [
          'POST /api/otp/send',
          'POST /api/otp/verify',
          'POST /api/otp/cancel',
        ]
      },
      qrRedirect: {
        endpoints: ['GET /go', 'GET /driver']
      }
    },
    health: '/health'
  });
});

// 404 handler
app.use('*', (req, res) => {
  res.status(404).json({
    error: 'Endpoint not found',
    message: `The requested endpoint ${req.originalUrl} was not found on this server.`
  });
});

// Global error handler
app.use((err, req, res, next) => {
  console.error('Error:', err);
  res.status(err.status || 500).json({
    error: 'Internal Server Error',
    message: process.env.NODE_ENV === 'production' ? 'Something went wrong' : err.message
  });
});

// Start server
app.listen(PORT, '0.0.0.0', () => {
  console.log('\n' + '═'.repeat(60));
  console.log(`🏁 XICAR UNIFIED BACKEND Started!`);
  console.log('═'.repeat(60));
  console.log(`📍 Port: ${PORT}`);
  console.log(`🌍 Environment: ${process.env.NODE_ENV || 'development'}`);
  console.log(`⏰ Server Time: ${new Date().toLocaleString('en-PH', { timeZone: 'Asia/Manila' })}`);
  console.log('');
  console.log(`📦 Merged Services (6 → 1 server):`);
  console.log(`   💳 Xendit Payments    → /api/payments/*`);
  console.log(`   🗺️  Google Maps       → /api/maps/*`);
  console.log(`   🌍 OSM/OSRM          → /api/osm/*`);
  console.log(`   🤖 Vertex AI          → /api/ai/*`);
  console.log(`   📱 OTP (Movider)      → /api/otp/*`);
  console.log(`   📲 QR Redirects       → /go, /driver`);
  console.log(`   💳 E-wallet/Card      → /api/ewallet-linking/*`);
  console.log('');
  console.log(`   ✅ tokenize-and-save-card route registered`);
  console.log('');
  console.log(`🔐 Security:`);
  console.log(`   API Key: ${process.env.API_SECRET_KEY ? '✅ ENABLED' : '❌ DISABLED'}`);
  console.log(`   Webhook Token: ${process.env.XENDIT_WEBHOOK_TOKEN ? '✅ ENABLED' : '❌ DISABLED'}`);
  console.log(`   OTP API Key: ${process.env.OTP_API_KEY ? '✅ ENABLED' : '❌ DISABLED'}`);
  console.log('═'.repeat(60) + '\n');
});

module.exports = app;
