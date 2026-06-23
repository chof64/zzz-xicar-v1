# 🔔 Xendit Webhook Setup Guide

## ✅ What Was Updated

The webhook handler (`routes/webhooks.js`) now:
- ✅ **Connects to Firebase** using Admin SDK
- ✅ **Updates payment status** in Firestore
- ✅ **Adds wallet balance** automatically when payment succeeds
- ✅ **Handles multiple payment scenarios** (paid, failed, expired, pending)
- ✅ **Supports multiple environments** (local, production, Render.com)

---

## 🔐 Step 1: Get Firebase Service Account Key

1. Go to [Firebase Console](https://console.firebase.google.com)
2. Select your **XICAR project**
3. Click **⚙️ Settings** → **Project Settings**
4. Go to **Service Accounts** tab
5. Click **"Generate New Private Key"** button
6. Download the JSON file (save it as `firebase-admin-key.json`)

⚠️ **IMPORTANT:** Keep this file SECRET! Never commit to Git!

---

## 📦 Step 2: Upload to Render.com

### **Option A: Environment Variable (Recommended)**

1. Go to your [Render Dashboard](https://dashboard.render.com)
2. Select your **backend service**
3. Go to **Environment** tab
4. Click **Add Environment Variable**
5. Add:
   - **Key:** `FIREBASE_SERVICE_ACCOUNT`
   - **Value:** Copy and paste the **ENTIRE contents** of your `firebase-admin-key.json` file
   
   Example:
   ```json
   {
     "type": "service_account",
     "project_id": "your-project-id",
     "private_key_id": "abc123...",
     "private_key": "-----BEGIN PRIVATE KEY-----\n...",
     "client_email": "firebase-adminsdk-xxx@your-project.iam.gserviceaccount.com",
     ...
   }
   ```

6. Click **Save Changes**
7. Render will **automatically redeploy** your service

### **Option B: Secret Files (Alternative)**

1. In Render Dashboard → Your service
2. Go to **Secret Files** tab
3. Click **Add Secret File**
4. Set filename: `/etc/secrets/firebase-admin-key.json`
5. Paste your JSON content
6. Save and redeploy

---

## 🌐 Step 3: Configure Xendit Dashboard

1. Log in to [Xendit Dashboard](https://dashboard.xendit.co)
2. Go to **Settings** → **Webhooks** (or **Developers** → **Webhooks**)
3. Click **Add Webhook** or **Create New Webhook**
4. Configure:

   **Webhook URL:**
   ```
   https://xenditpaymentgateawaywebhook-1.onrender.com/api/webhooks/xendit
   ```

   **Events to Subscribe:**
   - ✅ `invoice.paid` (Payment successful)
   - ✅ `invoice.expired` (Payment expired)
   - ✅ `invoice.failed` (Payment failed)
   - ✅ `payment.paid` (Alternative payment success event)

5. Click **Save** or **Create**

---

## 🧪 Step 4: Test the Webhook

### **Test 1: Check Endpoint is Live**

Visit this URL in your browser:
```
https://xenditpaymentgateawaywebhook-1.onrender.com/api/webhooks/test
```

**Expected Response:**
```json
{
  "message": "Webhook endpoint is working!",
  "timestamp": "2025-10-09T...",
  "firebaseConnected": true
}
```

✅ If `firebaseConnected: true`, Firebase Admin is working!
❌ If `firebaseConnected: false`, check your environment variable

### **Test 2: Simulate a Payment**

Use this cURL command (replace with your actual data):

```bash
curl -X POST https://xenditpaymentgateawaywebhook-1.onrender.com/api/webhooks/xendit \
  -H "Content-Type: application/json" \
  -d '{
    "event": "invoice.paid",
    "data": {
      "id": "test_payment_123",
      "external_id": "topup_YOUR_USER_ID_1234567890",
      "amount": 100,
      "status": "PAID",
      "payment_method": "CREDIT_CARD",
      "paid_at": "2025-10-09T10:00:00.000Z"
    }
  }'
```

**Replace:**
- `YOUR_USER_ID` with an actual Firebase user ID from your database

**Check:**
1. Check Render logs for webhook processing
2. Check Firebase Firestore → `users` collection → wallet balance should increase by ₱100
3. Check Firebase Firestore → `payments` collection → status should be `paid`

---

## 🔍 Step 5: Monitor & Debug

### **View Webhook Logs in Render:**

1. Go to Render Dashboard
2. Select your backend service
3. Click **Logs** tab
4. Look for:
   - `🔔 Webhook received from Xendit:`
   - `✅ Payment SUCCESS:`
   - `✅ Wallet balance updated:`

### **View Xendit Webhook Logs:**

1. Go to Xendit Dashboard
2. **Webhooks** → **Activity/Logs**
3. Check for successful deliveries (200 status code)

### **Common Issues:**

| Issue | Solution |
|-------|----------|
| `firebaseConnected: false` | Environment variable not set correctly |
| `Payment record not found` | Payment wasn't created in Firestore before webhook |
| `Could not extract userId` | Check `external_id` format (should be `topup_userId_timestamp`) |
| Webhook not receiving events | Check Xendit dashboard webhook configuration |
| 500 errors | Check Render logs for error details |

---

## 📊 How It Works

```
┌─────────────────────────────────────────────────────────┐
│  PAYMENT FLOW WITH WEBHOOK                              │
├─────────────────────────────────────────────────────────┤
│  1. User clicks "Top Up" in app                         │
│  2. App creates payment in Firestore (status: pending)  │
│  3. App calls backend → creates Xendit invoice          │
│  4. User pays via Xendit payment page                   │
│  5. Xendit processes payment ✅                         │
│  6. Xendit sends webhook to your backend ⚡             │
│  7. Backend receives webhook                            │
│  8. Backend updates Firestore:                          │
│     - Payment status: "paid"                            │
│     - Wallet balance: +amount                           │
│  9. App shows success (real-time via Firestore)         │
└─────────────────────────────────────────────────────────┘
```

---

## ✅ Checklist

Before going live, make sure:

- [ ] Firebase Service Account Key uploaded to Render
- [ ] Render environment variable `FIREBASE_SERVICE_ACCOUNT` is set
- [ ] Render service redeployed after adding env variable
- [ ] Test endpoint returns `firebaseConnected: true`
- [ ] Xendit webhook URL configured in dashboard
- [ ] Webhook events enabled: `invoice.paid`, `invoice.expired`, `invoice.failed`
- [ ] Test payment processed successfully
- [ ] Wallet balance updated in Firebase
- [ ] Payment status updated to "paid" in Firebase

---

## 🚀 You're Ready!

Once all checkboxes are complete, your payment webhook system is **LIVE and WORKING**!

Users can now:
- ✅ Top up their wallet
- ✅ Payment automatically confirmed via webhook
- ✅ Wallet balance updated in real-time
- ✅ No need to manually check payment status!

---

## 📞 Need Help?

If you encounter issues:
1. Check Render logs first
2. Check Xendit webhook activity logs
3. Verify Firebase service account permissions
4. Test with the `/api/webhooks/test` endpoint

Good luck! 🎉
