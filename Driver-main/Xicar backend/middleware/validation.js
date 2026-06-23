// Validation middleware
const validatePaymentRequest = (req, res, next) => {
  const { amount, orderId, customerName, customerEmail } = req.body;
  
  // Required fields validation
  if (!amount || !orderId || !customerName || !customerEmail) {
    return res.status(400).json({
      error: 'Validation failed',
      message: 'Missing required fields: amount, orderId, customerName, customerEmail'
    });
  }
  
  // Amount validation
  if (typeof amount !== 'number' || amount <= 0) {
    return res.status(400).json({
      error: 'Validation failed',
      message: 'Amount must be a positive number'
    });
  }
  
  // Email validation
  const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  if (!emailRegex.test(customerEmail)) {
    return res.status(400).json({
      error: 'Validation failed',
      message: 'Invalid email format'
    });
  }
  
  // Amount limits (min 1 PHP, max 100,000 PHP)
  if (amount < 1 || amount > 100000) {
    return res.status(400).json({
      error: 'Validation failed',
      message: 'Amount must be between ₱1 and ₱100,000'
    });
  }
  
  next();
};

// Card payment validation
const validateCardPayment = (req, res, next) => {
  const { cardToken, cvn } = req.body;
  
  if (!cardToken) {
    return res.status(400).json({
      error: 'Validation failed',
      message: 'Card token is required'
    });
  }
  
  // CVN validation (optional but recommended)
  if (cvn && (typeof cvn !== 'string' || cvn.length < 3 || cvn.length > 4)) {
    return res.status(400).json({
      error: 'Validation failed',
      message: 'CVN must be 3 or 4 digits'
    });
  }
  
  next();
};

// Request logging middleware
const logRequest = (req, res, next) => {
  const timestamp = new Date().toISOString();
  const method = req.method;
  const url = req.originalUrl;
  const ip = req.ip || req.connection.remoteAddress;
  
  console.log(`[${timestamp}] ${method} ${url} - IP: ${ip}`);
  
  // Log request body (excluding sensitive data)
  if (req.body && Object.keys(req.body).length > 0) {
    const sanitizedBody = { ...req.body };
    // Remove sensitive fields from logs
    delete sanitizedBody.cardToken;
    delete sanitizedBody.cvn;
    delete sanitizedBody.card_cvn;
    
    console.log('Request body:', JSON.stringify(sanitizedBody, null, 2));
  }
  
  next();
};

// Error handling middleware
const handleError = (error, req, res, next) => {
  console.error('Error occurred:', {
    message: error.message,
    stack: error.stack,
    url: req.originalUrl,
    method: req.method,
    timestamp: new Date().toISOString()
  });
  
  // Xendit specific errors
  if (error.response && error.response.data) {
    return res.status(error.response.status || 500).json({
      error: 'Payment service error',
      message: error.response.data.message || 'Payment processing failed',
      details: process.env.NODE_ENV === 'development' ? error.response.data : undefined
    });
  }
  
  // Generic errors
  res.status(error.status || 500).json({
    error: 'Internal server error',
    message: process.env.NODE_ENV === 'production' ? 'Something went wrong' : error.message
  });
};

// CORS preflight handler
const handleCorsPrelight = (req, res, next) => {
  if (req.method === 'OPTIONS') {
    res.header('Access-Control-Allow-Origin', process.env.FRONTEND_URL || '*');
    res.header('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
    res.header('Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Requested-With, x-api-key');
    res.header('Access-Control-Max-Age', '86400'); // 24 hours
    return res.status(200).send();
  }
  next();
};

module.exports = {
  validatePaymentRequest,
  validateCardPayment,
  logRequest,
  handleError,
  handleCorsPrelight
};
