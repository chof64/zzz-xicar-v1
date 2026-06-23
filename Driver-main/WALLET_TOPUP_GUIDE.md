# 💳 Wallet Top-Up Feature - Xendit Integration Guide

## Overview
The wallet top-up feature allows drivers to add funds to their wallet using Xendit payment gateway with support for:
- **GCash** - Most popular e-wallet in the Philippines
- **PayMaya** - Digital wallet and payment platform
- **QR PH** - QR-based payment system

## 📋 Features Implemented

### 1. Top-Up Button in Wallet Tab
- ✅ Green "Top Up Wallet" button added above "Request Payout"
- ✅ Opens dedicated top-up page with payment options
- ✅ Refreshes wallet balance after successful payment

### 2. Top-Up Page (`wallet_topup_page.dart`)
- ✅ Amount input field with validation (minimum ₱50)
- ✅ Quick amount buttons (₱100, ₱200, ₱500, ₱1000, ₱2000, ₱5000)
- ✅ Payment method selection (GCash, PayMaya, QR PH)
- ✅ Integration with Xendit backend
- ✅ WebView for payment processing
- ✅ Success/failure handling

### 3. Configuration File (`app_config.dart`)
- ✅ Centralized configuration for backend URL
- ✅ Minimum top-up/withdrawal amounts
- ✅ App information and support contact

## 🚀 Setup Instructions

### Step 1: Deploy Xendit Backend

1. **Navigate to backend folder:**
   ```bash
   cd XenditPaymentGateAway-main
   ```

2. **Install dependencies:**
   ```bash
   npm install
   ```

3. **Configure environment variables (`.env`):**
   ```env
   # Xendit Configuration
   XENDIT_SECRET_KEY=xnd_development_your_secret_key_here
   XENDIT_PUBLIC_KEY=xnd_public_development_your_public_key_here
   XENDIT_WEBHOOK_TOKEN=your_webhook_verification_token_here

   # Server Configuration
   NODE_ENV=production
   PORT=3000
   FRONTEND_URL=*
   
   # Firebase (for wallet updates)
   FIREBASE_PROJECT_ID=your-project-id
   ```

4. **Deploy to Render (recommended):**
   - Go to [Render.com](https://render.com)
   - Create new Web Service
   - Connect your GitHub repository
   - Set environment variables
   - Deploy
   - Note your deployment URL (e.g., `https://xicar-xendit.onrender.com`)

   **Alternative deployment options:**
   - Heroku
   - Railway
   - DigitalOcean App Platform
   - Google Cloud Run
   - AWS Elastic Beanstalk

### Step 2: Get Xendit Credentials

1. **Sign up at Xendit:**
   - Go to [Xendit Dashboard](https://dashboard.xendit.co)
   - Complete business verification

2. **Get API Keys:**
   - Navigate to **Settings > API Keys**
   - Copy **Secret Key** (starts with `xnd_development_` or `xnd_production_`)
   - Copy **Public Key** (starts with `xnd_public_`)

3. **Generate Webhook Token:**
   - Go to **Settings > Webhooks**
   - Generate a new verification token
   - Set webhook URL: `https://your-backend-url.com/api/webhooks/xendit`

4. **Enable Payment Methods:**
   - Go to **Settings > Payment Methods**
   - Enable: GCash, PayMaya, QR PH
   - Complete required verifications for each method

### Step 3: Update Flutter App Configuration

1. **Open `lib/app_config.dart`:**
   ```dart
   class AppConfig {
     // Replace with your deployed backend URL
     static const String XENDIT_BACKEND_URL = 'https://xicar-xendit.onrender.com';
     
     static const double MIN_TOPUP_AMOUNT = 50.00;
     static const double MIN_WITHDRAWAL_AMOUNT = 100.00;
   }
   ```

2. **Test the integration:**
   ```bash
   flutter run
   ```

## 🔧 Backend API Endpoints Used

### Create E-Wallet Payment
```http
POST /api/payments/create-ewallet-payment
Content-Type: application/json

{
  "amount": 500.00,
  "orderId": "topup_driver123_1234567890",
  "customerName": "Juan Dela Cruz",
  "customerEmail": "juan@example.com",
  "customerPhone": "+639171234567",
  "description": "Wallet Top-up - XICAR Driver",
  "ewalletType": "GCASH",  // or "PAYMAYA" or "QRPH"
  "userId": "driver123",
  "userType": "driver"
}
```

**Response:**
```json
{
  "id": "ewc_abc123",
  "reference_id": "topup_driver123_1234567890",
  "status": "PENDING",
  "amount": 500,
  "actions": {
    "mobile_web_checkout_url": "https://ewallet-checkout.xendit.co/...",
    "desktop_web_checkout_url": "https://ewallet-checkout.xendit.co/..."
  }
}
```

## 💰 Payment Flow

1. **Driver Opens Wallet Tab**
   - Sees available balance
   - Clicks "Top Up Wallet" button

2. **Top-Up Page**
   - Enters amount (minimum ₱50)
   - Or selects quick amount
   - Chooses payment method (GCash/PayMaya/QR PH)
   - Clicks "Proceed to Payment"

3. **Backend Processing**
   - App sends request to Xendit backend
   - Backend creates payment with Xendit API
   - Returns payment URL

4. **WebView Payment**
   - Opens payment gateway in WebView
   - Driver completes payment in their e-wallet app
   - Redirects back to app

5. **Webhook Updates**
   - Xendit sends webhook to backend
   - Backend updates Firestore `riders/{driverId}/wallet`
   - App refreshes balance automatically

## 📊 Firestore Wallet Structure

```javascript
riders/{driverId}/wallet (subcollection)
└── {transactionId}
    ├── amount: 500.00
    ├── type: "topup"
    ├── paymentMethod: "GCASH"
    ├── status: "completed"
    ├── orderId: "topup_driver123_1234567890"
    ├── xenditId: "ewc_abc123"
    ├── createdAt: Timestamp
    └── completedAt: Timestamp
```

## 🔐 Security Features

1. **Payment Validation:**
   - Minimum amount checks
   - User authentication required
   - Order ID uniqueness

2. **Webhook Verification:**
   - Token-based verification
   - Signature validation
   - Duplicate payment prevention

3. **WebView Security:**
   - JavaScript enabled only for payment
   - URL monitoring for success/failure
   - Timeout handling

## 🧪 Testing

### Test Mode (Development)
```dart
// In app_config.dart
static const String XENDIT_BACKEND_URL = 'http://localhost:3000'; // Local testing
// OR
static const String XENDIT_BACKEND_URL = 'https://your-dev-backend.onrender.com';
```

**Xendit Test Credentials:**
- Use development API keys from dashboard
- Test GCash: Use test phone number from Xendit docs
- Test PayMaya: Use test credentials from Xendit docs

### Production Mode
```dart
// In app_config.dart
static const String XENDIT_BACKEND_URL = 'https://your-production-backend.onrender.com';
```

- Use production API keys
- Real payment processing
- Real money transactions

## ⚠️ Important Notes

1. **Webhook Configuration:**
   - Webhook URL must be publicly accessible
   - Use HTTPS in production
   - Set webhook URL in Xendit dashboard: `https://your-backend.com/api/webhooks/xendit`

2. **Firestore Security Rules:**
   ```javascript
   match /riders/{riderId}/wallet/{transactionId} {
     allow read: if request.auth != null && request.auth.uid == riderId;
     allow write: if false; // Only backend can write via Admin SDK
   }
   ```

3. **Payment Method Availability:**
   - GCash: Available 24/7
   - PayMaya: Available 24/7
   - QR PH: Requires merchant verification

4. **Transaction Limits:**
   - Check Xendit documentation for payment limits
   - GCash: ₱50 - ₱50,000 per transaction
   - PayMaya: ₱1 - ₱50,000 per transaction

## 📱 User Experience

### Success Flow:
1. Payment completed in e-wallet
2. Webhook updates wallet balance
3. WebView shows success message
4. Returns to wallet tab
5. Balance updated automatically
6. Success toast notification

### Failure Flow:
1. Payment cancelled or failed
2. WebView shows error message
3. Returns to top-up page
4. Can retry with different amount/method

## 🐛 Troubleshooting

### Issue: Payment URL not loading
**Solution:** Check backend logs, verify Xendit API keys

### Issue: Webhook not updating balance
**Solution:** 
- Verify webhook URL in Xendit dashboard
- Check backend webhook logs
- Ensure Firebase Admin SDK is configured

### Issue: WebView blank screen
**Solution:**
- Enable JavaScript mode
- Check internet connection
- Verify payment URL format

## 📞 Support

For Xendit-related issues:
- Xendit Support: support@xendit.co
- Documentation: https://docs.xendit.co
- Dashboard: https://dashboard.xendit.co

For app issues:
- Check backend logs
- Review Firestore console
- Test with Xendit test mode

## 🔄 Future Enhancements

- [ ] Add credit card payments
- [ ] Add bank transfer option
- [ ] Add transaction history in app
- [ ] Add email receipts
- [ ] Add promo code support
- [ ] Add auto top-up feature
- [ ] Add payment method saved preferences
