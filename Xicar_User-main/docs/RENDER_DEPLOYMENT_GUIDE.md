# 🚀 Render URL Configuration & Deployment Guide

## Current Render URLs in Use

### ✅ Backend URLs Configured:

1. **Main Xendit Payment Gateway (NEW ENDPOINTS)**
   - URL: `https://xenditpaymentgateawaywebhook-1.onrender.com`
   - Used for: Maya, GrabPay, QRPH payments + Webhooks
   - Endpoints:
     - `/api/payments/create-ewallet-payment` (NEW)
     - `/api/payments/create-qr-payment` (NEW)
     - `/api/webhooks/xendit`

2. **Standard Payment Backend**
   - URL: `https://xicar-payment-backend.onrender.com`
   - Used for: Online card payments
   - Endpoints:
     - `/api/payments/create-payment`

---

## 📍 Where URLs Are Used

### In Flutter App (`lib/main.dart`):

```dart
// Line 2326: E-Wallet Payment (Maya/GrabPay)
Uri.parse('https://xenditpaymentgateawaywebhook-1.onrender.com/api/payments/create-ewallet-payment')

// Line 2351: QR Payment (QRPH)
Uri.parse('https://xenditpaymentgateawaywebhook-1.onrender.com/api/payments/create-qr-payment')

// Line 2372: Standard Online Payment (Cards)
Uri.parse('https://xicar-payment-backend.onrender.com/api/payments/create-payment')
```

### In Top Up Screen (`lib/screens/top_up_screen.dart`):

```dart
// Line 25-26
static const String BACKEND_URL = 'https://xicar-payment-backend.onrender.com';
static const String WEBHOOK_URL = 'https://xenditpaymentgateawaywebhook-1.onrender.com';
```

---

## 🔄 What You Need to Deploy to Render

### **Deploy: XenditPaymentGateAway-main folder**

This is your **main backend** that handles all Xendit payments. You need to deploy the updated code from:

```
📁 d:\xicar\Rickciels Files\xicar_user\XenditPaymentGateAway-main\
```

#### Files That Were Updated:
1. ✅ `services/xenditService.js` - Added e-wallet and QR code methods
2. ✅ `routes/payments.js` - Added new endpoints

#### Deploy to Render Service:
- **Service Name**: `xenditpaymentgateawaywebhook-1`
- **URL**: `https://xenditpaymentgateawaywebhook-1.onrender.com`

---

## 📋 Deployment Checklist

### Step 1: Push Updated Backend to GitHub

```bash
# Navigate to XenditPaymentGateAway-main folder
cd "d:\xicar\Rickciels Files\xicar_user\XenditPaymentGateAway-main"

# Check what changed
git status

# Add all changes
git add .

# Commit changes
git commit -m "Added Maya, GrabPay, and QRPH payment methods support"

# Push to GitHub
git push origin main
```

### Step 2: Deploy to Render

**Option A: Automatic Deployment (Recommended)**
- If connected to GitHub, Render will auto-deploy when you push
- Wait 2-3 minutes for deployment to complete
- Check logs in Render dashboard

**Option B: Manual Deployment**
1. Go to: https://dashboard.render.com
2. Find service: `xenditpaymentgateawaywebhook-1`
3. Click "Manual Deploy" → "Deploy latest commit"
4. Wait for deployment to complete

### Step 3: Verify Deployment

Test the new endpoints:

```bash
# Test E-Wallet Endpoint (Maya/GrabPay)
curl -X POST https://xenditpaymentgateawaywebhook-1.onrender.com/api/payments/create-ewallet-payment \
  -H "Content-Type: application/json" \
  -d '{
    "amount": 100,
    "orderId": "test_123",
    "ewalletType": "PAYMAYA",
    "userId": "test_user"
  }'

# Expected: {"success": true, "payment_url": "https://...", ...}
```

```bash
# Test QR Payment Endpoint (QRPH)
curl -X POST https://xenditpaymentgateawaywebhook-1.onrender.com/api/payments/create-qr-payment \
  -H "Content-Type: application/json" \
  -d '{
    "amount": 100,
    "orderId": "test_456",
    "userId": "test_user"
  }'

# Expected: {"success": true, "qr_string": "00020101021...", ...}
```

---

## 🔐 Environment Variables on Render

Make sure these are set in Render dashboard for `xenditpaymentgateawaywebhook-1`:

```
XENDIT_SECRET_KEY=xnd_development_... (or xnd_production_...)
FIREBASE_PROJECT_ID=your-project-id
FIREBASE_CLIENT_EMAIL=...
FIREBASE_PRIVATE_KEY=...
PORT=10000
NODE_ENV=production
FRONTEND_URL=https://xicar.app (or your app URL)
```

---

## 📊 Backend Service Architecture

```
┌─────────────────────────────────────────┐
│  Flutter App (XICAR User)               │
└─────────────────────────────────────────┘
                  │
                  │ Makes API Calls
                  │
        ┌─────────┴──────────┐
        │                    │
        ▼                    ▼
┌───────────────┐   ┌─────────────────────────────┐
│ xicar-payment │   │ xenditpaymentgateawaywebhook│
│ backend       │   │ -1                          │
│               │   │                             │
│ Handles:      │   │ Handles:                    │
│ • Card        │   │ • Maya/PayMaya             │
│   payments    │   │ • GrabPay                  │
│               │   │ • QRPH                     │
│               │   │ • Webhooks                 │
│               │   │ • Scheduled rides          │
└───────────────┘   └─────────────────────────────┘
        │                    │
        └─────────┬──────────┘
                  │
                  ▼
        ┌──────────────────┐
        │  Xendit API      │
        │  (Payment Gateway)│
        └──────────────────┘
```

---

## 🚀 Deployment Commands Summary

### For Backend (XenditPaymentGateAway-main):

```bash
# 1. Navigate to backend folder
cd "d:\xicar\Rickciels Files\xicar_user\XenditPaymentGateAway-main"

# 2. Check status
git status

# 3. Stage all changes
git add services/xenditService.js
git add routes/payments.js

# 4. Commit
git commit -m "Add Maya, GrabPay, and QRPH payment methods

- Added createEWalletCharge() method in xenditService.js
- Added createQRCode() method in xenditService.js
- Added /api/payments/create-ewallet-payment endpoint
- Added /api/payments/create-qr-payment endpoint
- Updated payment methods list with QRPH"

# 5. Push to GitHub
git push origin main
```

### For Flutter App (Main Project):

```bash
# 1. Navigate to app folder
cd "d:\xicar\Rickciels Files\xicar_user"

# 2. Check status
git status

# 3. Stage changes
git add lib/main.dart
git add pubspec.yaml
git add NEW_PAYMENT_METHODS.md
git add PAYMENT_METHODS_QUICK_TEST.md
git add PAYMENT_METHODS_UI_GUIDE.md
git add IMPLEMENTATION_COMPLETE.md
git add RENDER_DEPLOYMENT_GUIDE.md

# 4. Commit
git commit -m "Add Maya, GrabPay, and QRPH payment methods to app

- Updated payment dropdown with 3 new options
- Added QR code payment dialog
- Added e-wallet payment handling
- Added qr_flutter package
- Updated payment routing logic
- Complete documentation"

# 5. Push to GitHub
git push origin main
```

---

## 🔍 Verify Render Services

### Check Service Status:

1. Go to: https://dashboard.render.com
2. Check these services:

**Service 1: xenditpaymentgateawaywebhook-1**
- Status: Should be "Live" (green)
- Last Deploy: Should show recent timestamp
- URL: https://xenditpaymentgateawaywebhook-1.onrender.com
- Branch: main
- Auto-Deploy: ✅ Enabled

**Service 2: xicar-payment-backend** (if separate)
- Status: Should be "Live" (green)
- URL: https://xicar-payment-backend.onrender.com

---

## ⚠️ Important Notes

### Before Deploying:

1. **Backup**: Make sure your GitHub repo is backed up
2. **Test Locally**: Verify changes work in development
3. **Environment Variables**: Ensure all env vars are set in Render
4. **Xendit API Key**: Verify you have the correct key (dev/production)

### After Deploying:

1. **Test Endpoints**: Use curl commands above
2. **Check Logs**: Monitor Render logs for errors
3. **Test App**: Try all payment methods in the app
4. **Monitor**: Watch for webhook events in Xendit dashboard

---

## 🐛 Troubleshooting

### If deployment fails:

```bash
# Check Render logs
# Go to Render dashboard → Service → Logs tab
# Look for errors

# Common issues:
# - Missing environment variables
# - Syntax errors in code
# - Package installation errors
```

### If endpoints don't respond:

1. Check service is "Live" in Render
2. Verify URL is correct
3. Check Render logs for errors
4. Test with curl commands
5. Verify environment variables

### If payments fail:

1. Check Xendit API key is valid
2. Verify Xendit account has test/live mode correct
3. Check webhook configuration in Xendit
4. Monitor Xendit dashboard for payment attempts

---

## ✅ Deployment Status

### Current Configuration:

| Service | URL | Status | New Endpoints |
|---------|-----|--------|---------------|
| xenditpaymentgateawaywebhook-1 | https://xenditpaymentgateawaywebhook-1.onrender.com | 🟡 Needs Update | `/api/payments/create-ewallet-payment`<br>`/api/payments/create-qr-payment` |
| xicar-payment-backend | https://xicar-payment-backend.onrender.com | ✅ Current | `/api/payments/create-payment` |

### Files to Deploy:

From `XenditPaymentGateAway-main`:
- ✅ `services/xenditService.js` (Modified)
- ✅ `routes/payments.js` (Modified)

### Next Steps:

1. ⏭️ Push backend changes to GitHub
2. ⏭️ Deploy to Render (auto or manual)
3. ⏭️ Test new endpoints
4. ⏭️ Test in Flutter app
5. ⏭️ Push Flutter app changes to GitHub

---

## 📝 Quick Reference

### Render Service:
- **Name**: xenditpaymentgateawaywebhook-1
- **URL**: https://xenditpaymentgateawaywebhook-1.onrender.com
- **Repo**: Your GitHub repo (XenditPaymentGateAway-main)
- **Branch**: main

### New Endpoints Added:
1. `POST /api/payments/create-ewallet-payment`
2. `POST /api/payments/create-qr-payment`

### Payment Methods Supported:
1. ✅ Cash
2. ✅ Online (Cards)
3. ✅ Maya / PayMaya (NEW)
4. ✅ GrabPay (NEW)
5. ✅ QRPH (NEW)

---

## 🎯 Summary

**You need to deploy the `XenditPaymentGateAway-main` folder to Render.**

The Render URL `https://xenditpaymentgateawaywebhook-1.onrender.com` is already configured in your Flutter app, so once you deploy the updated backend, the new payment methods will work!

**Status**: Ready to deploy! 🚀
