const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const morgan = require('morgan');
const rateLimit = require('express-rate-limit');
require('dotenv').config();

// Import routes
const paymentRoutes = require('./routes/payments');
const directPaymentRoutes = require('./routes/direct-payments');
const webhookRoutes = require('./routes/webhooks');
const scheduledRidesRoutes = require('./routes/scheduled-rides');
const driverPayoutRoutes = require('./routes/driver-payouts'); // NEW: Driver withdrawal payouts
const adminRoutes = require('./routes/admin'); // NEW: Admin balance & transactions

const app = express();
const PORT = process.env.PORT || 3000;

// Trust proxy - Required for Render.com and rate limiting
app.set('trust proxy', 1);

// Security middleware
app.use(helmet());

// Rate limiting
const limiter = rateLimit({
  windowMs: 15 * 60 * 1000, // 15 minutes
  max: 100, // limit each IP to 100 requests per windowMs
  message: 'Too many requests from this IP, please try again later.'
});
app.use(limiter);

// CORS configuration
app.use(cors({
  origin: process.env.FRONTEND_URL || '*',
  credentials: true
}));

// Logging
app.use(morgan('combined'));

// Body parsing middleware
app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));

// Routes
app.use('/api/payments', paymentRoutes);
app.use('/api/payments', directPaymentRoutes); // Add direct payment routes
app.use('/api/webhooks', webhookRoutes);
app.use('/api/scheduled-rides', scheduledRidesRoutes);
app.use('/api/driver-payouts', driverPayoutRoutes); // NEW: Driver withdrawal payouts
app.use('/api/admin', adminRoutes); // NEW: Admin balance & transactions

// Payment redirect handlers (must be at root level, not under /api)
app.use('/payment', paymentRoutes);

// Health check endpoint
app.get('/health', (req, res) => {
  res.status(200).json({
    status: 'OK',
    message: 'XICAR Backend is running',
    timestamp: new Date().toISOString(),
    version: '1.0.0'
  });
});

// Root endpoint
app.get('/', (req, res) => {
  res.json({
    message: 'Welcome to XICAR Backend API',
    version: '1.0.0',
    endpoints: {
      health: '/health',
      payments: '/api/payments',
      webhooks: '/api/webhooks',
      driverPayouts: '/api/driver-payouts',
      scheduledRides: '/api/scheduled-rides',
      admin: {
        balance: '/api/admin/balance',
        transactions: '/api/admin/transactions',
        transactionsAll: '/api/admin/transactions/all',
        summary: '/api/admin/summary',
        payoutChannels: '/api/admin/payout-channels'
      }
    }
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
app.listen(PORT, () => {
  console.log('\n' + '🚀'.repeat(50));
  console.log(`🏁 XICAR Payment Server Started! [UPDATED]`);
  console.log(`📍 Port: ${PORT}`);
  console.log(`🌍 Environment: ${process.env.NODE_ENV || 'development'}`);
  console.log(`⏰ Server Time: ${new Date().toLocaleString('en-PH', { timeZone: 'Asia/Manila' })}`);
  console.log(`\n📋 Available Payment Endpoints:`);
  console.log(`   💳 POST /api/payments/create-payment           - Create invoice payment link`);
  console.log(`   💳 POST /api/payments/create-card-payment      - Process credit/debit card`);
  console.log(`   📱 POST /api/payments/create-ewallet-payment   - GCash, Maya (PayMaya) payments`);
  console.log(`   📲 POST /api/payments/create-qr-payment        - QRPH dynamic QR codes`);
  console.log(`   🔍 GET  /api/payments/status/:id               - Check payment status`);
  console.log(`   � POST /api/payments/cancel/:id               - Cancel/expire payment`);
  console.log(`   📋 GET  /api/payments/methods                  - Get available payment methods`);
  console.log(`\n�🔔 Webhook & Other Endpoints:`);
  console.log(`   🔔 POST /api/webhooks/xendit                   - Xendit webhook receiver`);
  console.log(`   🧪 GET  /api/webhooks/test                     - Test webhook endpoint`);
  console.log(`   🗓️  GET  /api/scheduled-rides                  - Scheduled rides management`);
  console.log(`   ❤️  GET  /health                               - Health check`);
  console.log(`\n🔗 Integration URLs:`);
  console.log(`   Webhook: http://localhost:${PORT}/api/webhooks/xendit`);
  console.log(`   Scheduled Rides: http://localhost:${PORT}/api/scheduled-rides`);
  console.log(`\n💰 Supported Payment Methods:`);
  console.log(`   ✅ GCash (PH_GCASH)`);
  console.log(`   ✅ Maya/PayMaya (PH_PAYMAYA)`);
  console.log(`   ✅ QRPH (QR Code)`);
  console.log(`   ✅ Credit/Debit Cards`);
  console.log(`   ✅ Invoice Payment Links`);
  console.log('🚀'.repeat(50) + '\n');
  
  if (process.env.NODE_ENV === 'development') {
    console.log('💡 Development Tips:');
    console.log('   - Test webhooks at: http://localhost:' + PORT + '/api/webhooks/test');
    console.log('   - All webhook data will be logged to console');
    console.log('   - Set XENDIT_WEBHOOK_TOKEN in .env for webhook verification\n');
  }
});

module.exports = app;
