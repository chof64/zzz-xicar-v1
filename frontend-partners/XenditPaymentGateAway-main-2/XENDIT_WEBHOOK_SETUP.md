# 🔗 Xendit Webhook Setup Guide

## Your Webhook URL
```
https://xicar-payment-backend.onrender.com/api/webhooks/xendit
```

---

## 📋 Step-by-Step Setup Instructions

### Step 1: Login to Xendit Dashboard
1. Go to https://dashboard.xendit.co/
2. Login with your credentials
3. Switch to **Live Mode** or **Test Mode** (depending on which environment you're setting up)

---

### Step 2: Navigate to Webhooks Settings
1. Click on **Settings** in the left sidebar
2. Click on **Webhooks** or **Developers** → **Webhooks**

---

### Step 3: Add Webhook URL

You need to add your webhook URL for these payment events:

#### ✅ Required Webhooks:

| Event Type | Webhook URL | Description |
|------------|-------------|-------------|
| **Invoice Paid** | `https://xicar-payment-backend.onrender.com/api/webhooks/xendit` | When card payment succeeds |
| **Invoice Expired** | `https://xicar-payment-backend.onrender.com/api/webhooks/xendit` | When payment expires |
| **E-Wallet Payment** | `https://xicar-payment-backend.onrender.com/api/webhooks/xendit` | For Maya/GrabPay |
| **QR Code Payment** | `https://xicar-payment-backend.onrender.com/api/webhooks/xendit` | For QRPH |
| **Virtual Account Payment** | `https://xicar-payment-backend.onrender.com/api/webhooks/xendit` | (Optional) |

#### How to Add:
1. Click **"+ Add Webhook"** or **"Create Webhook"**
2. Enter webhook URL: `https://xicar-payment-backend.onrender.com/api/webhooks/xendit`
3. Select the event types listed above
4. Click **"Create"** or **"Save"**

---

### Step 4: Test Your Webhook

#### Option 1: Use Xendit Test Feature
1. In Xendit Dashboard → Webhooks
2. Find your webhook URL
3. Click **"Test"** or **"Send Test Event"**
4. You should see a success response

#### Option 2: Manual Test via Browser
Open this URL in your browser:
```
https://xicar-payment-backend.onrender.com/api/webhooks/test
```

**Expected Response:**
```json
{
  "message": "Webhook endpoint is working!",
  "timestamp": "2025-10-10T...",
  "firebaseConnected": true
}
```

If you see this, your webhook is working! ✅

---

### Step 5: Verify Webhook Configuration

After setup, your Xendit webhook settings should look like this:

```
Webhook URL: https://xicar-payment-backend.onrender.com/api/webhooks/xendit
Status: Active ✅
Events:
  ✓ Invoice Paid
  ✓ Invoice Expired
  ✓ E-Wallet Payment
  ✓ QR Code Payment
```

---

## 🔐 Webhook Security (Optional but Recommended)

### Add Webhook Token Verification

1. In Xendit Dashboard → Webhooks, look for **"Webhook Verification Token"**
2. Copy the token
3. Go to Render.com → Your Service → Environment Variables
4. Add new variable:
   - **Key**: `XENDIT_WEBHOOK_TOKEN`
   - **Value**: `[paste the token here]`
5. Save and redeploy

---

## 🧪 Testing Payment Flow

### Test with Xendit Test Mode:

#### 1. Card Payment Test
- Use test card: `4000000000000002`
- CVV: any 3 digits
- Expiry: any future date
- This will trigger the webhook

#### 2. E-Wallet Test (Maya/GrabPay)
- Amount: any
- Will redirect to test payment page
- Complete the test payment
- Webhook will be called automatically

#### 3. QR Code Test (QRPH)
- Generate QR code
- Scan with test QR scanner
- Webhook fires when scanned

---

## 📊 Monitor Webhook Activity

### Check Xendit Dashboard
1. Go to **Settings** → **Webhooks**
2. Click on your webhook URL
3. View **"Webhook Logs"** or **"Recent Activity"**
4. See all webhook calls, status codes, and responses

### Check Render Logs
1. Go to https://render.com
2. Select your service: `xicar-payment-backend`
3. Click **"Logs"** tab
4. Look for these messages:
   ```
   ✅ Webhook received: invoice.paid
   ✅ Payment updated successfully
   ```

---

## 🔍 Troubleshooting

### Webhook Not Receiving Events?

**Check 1: Verify URL is correct**
```bash
# Should return 200 OK
curl https://xicar-payment-backend.onrender.com/api/webhooks/test
```

**Check 2: Check Render service is running**
- Go to Render dashboard
- Service status should be **"Live"** (green)

**Check 3: Check Firebase is connected**
- Test endpoint should show `"firebaseConnected": true`

**Check 4: Review Xendit webhook logs**
- Look for failed deliveries
- Check error messages

### Common Issues:

| Issue | Solution |
|-------|----------|
| 404 Not Found | Double-check webhook URL spelling |
| 500 Server Error | Check Render logs for errors |
| Webhook not triggered | Verify event types are selected |
| Firebase errors | Check Firebase credentials are correct |

---

## 📱 What Happens When Payment Succeeds?

1. User completes payment (Card/Maya/GrabPay/QRPH)
2. Xendit sends webhook to your backend
3. Your backend receives webhook at: `/api/webhooks/xendit`
4. Backend updates Firestore:
   ```
   Collection: payments
   Document: {paymentId}
   Updates:
     - status: "completed"
     - paidAt: [timestamp]
     - paymentMethod: "card" | "ewallet" | "qr_code"
   ```
5. User sees payment success in app

---

## ✅ Final Checklist

- [ ] Webhook URL added to Xendit Dashboard
- [ ] Test endpoint returns success: `/api/webhooks/test`
- [ ] All payment event types selected (Invoice, E-Wallet, QR)
- [ ] Test payment successfully triggers webhook
- [ ] Firebase credentials are configured correctly
- [ ] Render service is running and healthy
- [ ] Webhook logs show successful deliveries

---

## 🆘 Need Help?

If webhook still not working:

1. **Check Render Logs:**
   ```
   https://dashboard.render.com → Your Service → Logs
   ```

2. **Check Xendit Webhook Logs:**
   ```
   Xendit Dashboard → Settings → Webhooks → View Logs
   ```

3. **Test manually:**
   ```bash
   curl -X POST https://xicar-payment-backend.onrender.com/api/webhooks/xendit \
     -H "Content-Type: application/json" \
     -d '{"event":"invoice.paid","id":"test-123"}'
   ```

---

**Your webhook is ready to receive payment notifications!** 🚀

After setup, every payment will automatically update in your Firebase database.
