// Configuration settings
const config = {
  // Server configuration
  server: {
    port: process.env.PORT || 3000,
    host: process.env.HOST || '0.0.0.0',
    environment: process.env.NODE_ENV || 'development'
  },

  // Xendit configuration
  xendit: {
    secretKey: process.env.XENDIT_SECRET_KEY,
    publicKey: process.env.XENDIT_PUBLIC_KEY,
    webhookToken: process.env.XENDIT_WEBHOOK_TOKEN,
    baseUrl: 'https://api.xendit.co',
    
    // Payment limits
    limits: {
      minAmount: 1, // ₱1
      maxAmount: 100000, // ₱100,000
      invoiceExpiry: 3600 // 1 hour in seconds
    },
    
    // Supported payment methods
    paymentMethods: {
      cards: ['visa', 'mastercard', 'jcb', 'amex'],
      ewallets: ['gcash', 'grabpay', 'paymaya', 'shopeepay'],
      banks: ['bpi', 'bdo', 'unionbank', 'rcbc', 'metrobank'],
      otc: ['7eleven', 'cebuana', 'mlhuillier', 'sm_bills'],
      qr: ['qris', 'promptpay']
    },
    
    // Fees configuration
    fees: {
      processingFeeRate: 0.029, // 2.9%
      fixedFee: 0, // No fixed fee
      currency: 'PHP'
    }
  },

  // Frontend URLs
  frontend: {
    baseUrl: process.env.FRONTEND_URL || 'http://localhost:8081',
    successUrl: process.env.FRONTEND_URL + '/payment-success' || 'http://localhost:8081/payment-success',
    failureUrl: process.env.FRONTEND_URL + '/payment-failed' || 'http://localhost:8081/payment-failed'
  },

  // Rate limiting
  rateLimit: {
    windowMs: 15 * 60 * 1000, // 15 minutes
    max: 100, // requests per window
    message: 'Too many requests from this IP, please try again later.'
  },

  // CORS settings
  cors: {
    origin: process.env.FRONTEND_URL || '*',
    credentials: true,
    optionsSuccessStatus: 200
  },

  // Logging configuration
  logging: {
    level: process.env.LOG_LEVEL || 'info',
    format: process.env.NODE_ENV === 'production' ? 'combined' : 'dev'
  },

  // Security settings
  security: {
    jwtSecret: process.env.JWT_SECRET || 'your-secret-key',
    encryptionKey: process.env.ENCRYPTION_KEY || 'your-encryption-key',
    sessionTimeout: 3600000, // 1 hour in milliseconds
    maxLoginAttempts: 5,
    lockoutTime: 900000 // 15 minutes in milliseconds
  },

  // Database configuration (if using database)
  database: {
    url: process.env.DATABASE_URL,
    connectionTimeout: 30000,
    maxConnections: 10
  },

  // Webhook URLs
  webhooks: {
    paymentSuccess: process.env.PAYMENT_SUCCESS_WEBHOOK_URL,
    paymentFailed: process.env.PAYMENT_FAILED_WEBHOOK_URL,
    retryAttempts: 3,
    retryDelay: 5000 // 5 seconds
  },

  // Notification settings
  notifications: {
    email: {
      enabled: process.env.EMAIL_NOTIFICATIONS === 'true',
      provider: process.env.EMAIL_PROVIDER || 'sendgrid',
      apiKey: process.env.EMAIL_API_KEY
    },
    sms: {
      enabled: process.env.SMS_NOTIFICATIONS === 'true',
      provider: process.env.SMS_PROVIDER || 'movider',
      apiKey: process.env.SMS_API_KEY
    }
  },

  // Cache settings
  cache: {
    ttl: 300, // 5 minutes default TTL
    maxSize: 1000, // Maximum number of cached items
    checkPeriod: 60 // Check for expired items every 60 seconds
  },

  // File upload settings
  upload: {
    maxFileSize: 5 * 1024 * 1024, // 5MB
    allowedTypes: ['image/jpeg', 'image/png', 'application/pdf'],
    uploadDir: './uploads'
  },

  // Business logic settings
  business: {
    currency: 'PHP',
    timezone: 'Asia/Manila',
    supportedCountries: ['PH'],
    defaultLanguage: 'en',
    
    // Ride-specific settings
    ride: {
      maxCancellationTime: 900, // 15 minutes in seconds
      defaultTip: 0.1, // 10%
      maxTip: 0.25 // 25%
    }
  }
};

// Validation function
const validateConfig = () => {
  const requiredEnvVars = [
    'XENDIT_SECRET_KEY'
  ];

  const missing = requiredEnvVars.filter(varName => !process.env[varName]);
  
  if (missing.length > 0) {
    throw new Error(`Missing required environment variables: ${missing.join(', ')}`);
  }

  // Validate Xendit configuration
  if (!config.xendit.secretKey) {
    throw new Error('XENDIT_SECRET_KEY is required');
  }

  console.log('✅ Configuration validated successfully');
};

// Initialize configuration
const initializeConfig = () => {
  try {
    validateConfig();
    console.log(`🔧 Configuration loaded for ${config.server.environment} environment`);
    return config;
  } catch (error) {
    console.error('❌ Configuration validation failed:', error.message);
    process.exit(1);
  }
};

module.exports = {
  config,
  validateConfig,
  initializeConfig
};
