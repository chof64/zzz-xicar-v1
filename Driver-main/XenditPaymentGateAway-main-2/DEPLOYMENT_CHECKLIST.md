# 🚀 Deployment Checklist - XICAR Payment Backend

## ⚠️ CRITICAL - Before Pushing to GitHub

### 1. **SECURITY - Firebase Admin Credentials**
- [ ] **DELETE the exposed service account** from Firebase Console
- [ ] **Create a new service account** with fresh credentials
- [ ] **Replace hardcoded credentials** in:
  - `routes/webhooks.js` (lines 6-23)
  - `routes/scheduled-rides.js` (lines 8-25)

**Why?** Your private key was exposed publicly. Anyone can access your entire Firebase database with admin privileges!

**How to fix:**
1. Go to Firebase Console → Project Settings → Service Accounts
2. Delete service account: `firebase-adminsdk-fbsvc@xicarv2.iam.gserviceaccount.com`
3. Generate new private key
4. Replace the `serviceAccount` object in both files above

---

## 🔧 Xendit Webhook Configuration

### Webhook URL
```
https://xenditpaymentgateawaywebhook-1.onrender.com/api/webhooks/xendit
```

### Steps to Configure in Xendit Dashboard:

1. Login to https://dashboard.xendit.co/
2. Navigate to **Settings** → **Webhooks**
3. Add webhook URL for these events:
   - ✅ **Invoice Paid**
   - ✅ **Invoice Expired**
   - ✅ **QR Code Payment**
   - ✅ **E-Wallet Payment**
   - ✅ **Virtual Account Payment**
   - ✅ **Card Payment**

4. Webhook URL for all events:
   ```
   https://xenditpaymentgateawaywebhook-1.onrender.com/api/webhooks/xendit
   ```

5. **Save** the webhook verification token (if provided by Xendit)

---

## 📋 Deployment Steps

### Option A: Push to GitHub (Auto-Deploy to Render)

1. **FIRST - Replace Firebase credentials!**
2. Commit and push:
   ```bash
   cd XenditPaymentGateAway-main
   git add .
   git commit -m "Update payment methods with Maya, GrabPay, QRPH"
   git push origin main
   ```
3. Render will auto-deploy (if webhook is set up)

### Option B: Manual Deploy on Render

1. Go to https://render.com
2. Select your service: `xenditpaymentgateawaywebhook-1`
3. Click **Manual Deploy** → **Deploy latest commit**

---

## 🧪 Testing Payment Methods

### 1. Cash Payment
- No backend required
- Works offline

### 2. Online Payment (Credit/Debit Card)
- Endpoint: `/api/payments/create-payment`
- Requires Xendit API key

### 3. Maya/PayMaya
- Endpoint: `/api/payments/create-ewallet-payment`
- Test with Xendit test mode

### 4. GrabPay
- Endpoint: `/api/payments/create-ewallet-payment`
- Test with Xendit test mode

### 5. QRPH
- Endpoint: `/api/payments/create-qr-payment`
- Generates QR code for scanning

---

## 📱 Flutter App Payment Flow

### Payment Dropdown Options:
1. 💵 Cash
2. 💳 Online (Cards)
3. 💙 Maya/PayMaya
4. 🟢 GrabPay
5. 📱 QRPH

### Saved Cards Feature:
- Stored in Firestore: `users/{uid}/saved_cards`
- Shows in dropdown as: "Visa •••• 1234"
- Can scan cards with camera using `card_scanner` package

---

## 🔐 Environment Variables on Render

If you want to use environment variables instead of hardcoded credentials:

1. Go to Render Dashboard → Your Service → Environment
2. Add these variables:
   ```
   XENDIT_SECRET_KEY=your_xendit_secret_key
   XENDIT_PUBLIC_KEY=your_xendit_public_key
   NODE_ENV=production
   PORT=3000
   ```

3. For Firebase, add as JSON string:
   ```
   FIREBASE_SERVICE_ACCOUNT={"type":"service_account","project_id":"xicarv2",...}
   ```

4. Then update code to use `process.env.FIREBASE_SERVICE_ACCOUNT`

---

## ✅ Verification Steps

After deployment:

- [ ] Test webhook: `curl https://xenditpaymentgateawaywebhook-1.onrender.com/api/webhooks/xendit`
- [ ] Check logs on Render dashboard
- [ ] Test each payment method in the app
- [ ] Verify payments appear in Firestore
- [ ] Check Xendit dashboard for transactions

---

## 📞 Support

If you encounter issues:
1. Check Render logs for errors
2. Verify Xendit API keys are correct
3. Ensure webhook URL is configured in Xendit
4. Check Firebase rules allow writes to `payments` collection

---

**Remember:** Change those Firebase credentials before pushing! 🔥
