// Response helpers
const sendSuccess = (res, data, message = 'Success', statusCode = 200) => {
  res.status(statusCode).json({
    success: true,
    message,
    data,
    timestamp: new Date().toISOString()
  });
};

const sendError = (res, message, statusCode = 500, details = null) => {
  res.status(statusCode).json({
    success: false,
    error: message,
    details: process.env.NODE_ENV === 'development' ? details : undefined,
    timestamp: new Date().toISOString()
  });
};

// Payment helpers
const generateExternalId = (prefix = 'xicar', orderId, suffix = null) => {
  const timestamp = Date.now();
  const random = Math.random().toString(36).substring(2, 8);
  const parts = [prefix, orderId, timestamp, random];
  
  if (suffix) {
    parts.push(suffix);
  }
  
  return parts.join('-');
};

const extractOrderIdFromExternalId = (externalId) => {
  // Pattern: xicar-{orderId}-{timestamp}-{random}
  const parts = externalId.split('-');
  if (parts.length >= 2 && parts[0] === 'xicar') {
    return parts[1];
  }
  return null;
};

// Currency helpers
const formatCurrency = (amount, currency = 'PHP') => {
  return new Intl.NumberFormat('en-PH', {
    style: 'currency',
    currency: currency,
    minimumFractionDigits: 2
  }).format(amount);
};

const convertToXenditAmount = (amount) => {
  // Xendit expects amounts in the smallest currency unit (centavos for PHP)
  return Math.round(amount * 100);
};

const convertFromXenditAmount = (amount) => {
  // Convert from centavos back to pesos
  return amount / 100;
};

// Validation helpers
const isValidEmail = (email) => {
  const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  return emailRegex.test(email);
};

const isValidPhoneNumber = (phone) => {
  // Philippine phone number validation
  const phoneRegex = /^(\+63|63|0)?[0-9]{10}$/;
  return phoneRegex.test(phone.replace(/[\s-]/g, ''));
};

const sanitizePhoneNumber = (phone) => {
  // Clean and format Philippine phone number
  const cleaned = phone.replace(/[\s-]/g, '');
  
  if (cleaned.startsWith('+63')) {
    return cleaned;
  } else if (cleaned.startsWith('63')) {
    return '+' + cleaned;
  } else if (cleaned.startsWith('0')) {
    return '+63' + cleaned.substring(1);
  } else if (cleaned.length === 10) {
    return '+63' + cleaned;
  }
  
  return phone; // Return original if can't format
};

// Date helpers
const formatDate = (date, locale = 'en-PH', options = {}) => {
  const defaultOptions = {
    year: 'numeric',
    month: 'long',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    timeZone: 'Asia/Manila'
  };
  
  return new Intl.DateTimeFormat(locale, { ...defaultOptions, ...options }).format(new Date(date));
};

const addMinutes = (date, minutes) => {
  const result = new Date(date);
  result.setMinutes(result.getMinutes() + minutes);
  return result;
};

// Logging helpers
const logPayment = (action, data) => {
  const logData = {
    timestamp: new Date().toISOString(),
    action,
    ...data
  };
  
  console.log(`[PAYMENT] ${action}:`, JSON.stringify(logData, null, 2));
};

const logWebhook = (event, data) => {
  const logData = {
    timestamp: new Date().toISOString(),
    event,
    ...data
  };
  
  console.log(`[WEBHOOK] ${event}:`, JSON.stringify(logData, null, 2));
};

// Security helpers
const maskCardNumber = (cardNumber) => {
  if (!cardNumber || cardNumber.length < 4) return cardNumber;
  const last4 = cardNumber.slice(-4);
  const masked = '*'.repeat(cardNumber.length - 4);
  return masked + last4;
};

const generateSecureToken = (length = 32) => {
  const crypto = require('crypto');
  return crypto.randomBytes(length).toString('hex');
};

// Error helpers
const createError = (message, statusCode = 500, details = null) => {
  const error = new Error(message);
  error.status = statusCode;
  error.details = details;
  return error;
};

const isXenditError = (error) => {
  return error.response && error.response.data && error.response.data.error_code;
};

const parseXenditError = (error) => {
  if (isXenditError(error)) {
    return {
      code: error.response.data.error_code,
      message: error.response.data.message,
      details: error.response.data
    };
  }
  
  return {
    code: 'UNKNOWN_ERROR',
    message: error.message || 'Unknown error occurred',
    details: null
  };
};

module.exports = {
  sendSuccess,
  sendError,
  generateExternalId,
  extractOrderIdFromExternalId,
  formatCurrency,
  convertToXenditAmount,
  convertFromXenditAmount,
  isValidEmail,
  isValidPhoneNumber,
  sanitizePhoneNumber,
  formatDate,
  addMinutes,
  logPayment,
  logWebhook,
  maskCardNumber,
  generateSecureToken,
  createError,
  isXenditError,
  parseXenditError
};
