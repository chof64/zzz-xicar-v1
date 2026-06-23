# 📋 TODO: Webhook Setup Checklist

**Created:** October 9, 2025  
**Status:** ⏳ PENDING - Come back to this later

---

## 🎯 CRITICAL TASKS (Must Complete for Payments to Work)

### ✅ **What's Already Done:**
- ✅ Updated `webhooks.js` with Firebase integration
- ✅ Code supports environment variables for Render.com
- ✅ Automatic wallet balance updates implemented
- ✅ Payment status tracking added
- ✅ Firebase Admin SDK already in package.json

---

## 🔴 **WHAT YOU NEED TO DO:**

### **TASK 1: Get Firebase Service Account Key** ⏱️ 5 minutes

**Steps:**
1. Go to: https://console.firebase.google.com
2. Select your **XICAR project**
3. Click **⚙️ Settings** → **Project Settings**
4. Go to **Service Accounts** tab
5. Click **"Generate New Private Key"** button
6. Download the JSON file (save it somewhere safe)

**⚠️ IMPORTANT:** 
- Keep this file SECRET
- Do NOT commit to GitHub
- Do NOT share publicly

**Status:** ⬜ Not Started

---

### **TASK 2: Upload to Render.com** ⏱️ 3 minutes

**Steps:**
1. Go to: https://dashboard.render.com
2. Find your service: **`xenditpaymentgateawaywebhook-1`** (or whatever it's called)
3. Click on the service
4. Go to **Environment** tab
5. Click **Add Environment Variable**
6. Add:
   - **Key:** `FIREBASE_SERVICE_ACCOUNT`
   - **Value:** Copy and paste the **ENTIRE contents** of the JSON file from Task 1
7. Click **Save Changes**
8. Wait for Render to auto-redeploy (takes ~2 minutes)

**Example of what to paste:**
```json
{
  "type": "service_account",
  "project_id": "your-project-id",
  "private_key_id": "abc123...",
  "private_key": "-----BEGIN PRIVATE KEY-----\n...",
  "client_email": "firebase-adminsdk-xxx@...",
  "client_id": "...",
  "auth_uri": "https://accounts.google.com/o/oauth2/auth",
  "token_uri": "https://oauth2.googleapis.com/token",
  ...
}
```

**Status:** ⬜ Not Started

---

### **TASK 3: Configure Xendit Webhook** ⏱️ 3 minutes

**Steps:**
1. Go to: https://dashboard.xendit.co
2. Log in to your account
3. Navigate to **Settings** → **Webhooks** (or **Developers** → **Webhooks**)
4. Click **Add Webhook** or **Create New Webhook**
5. Configure:
   - **Webhook URL:** `https://xenditpaymentgateawaywebhook-1.onrender.com/api/webhooks/xendit`
   - **Events to Enable:**
     - ✅ `invoice.paid`
     - ✅ `invoice.expired`
     - ✅ `invoice.failed`
     - ✅ `payment.paid` (if available)
6. Click **Save** or **Create**

**Status:** ⬜ Not Started

---

### **TASK 4: Test the Webhook** ⏱️ 2 minutes

**Step 1: Test Endpoint**
1. Open your browser
2. Go to: `https://xenditpaymentgateawaywebhook-1.onrender.com/api/webhooks/test`
3. You should see:
   ```json
   {
     "message": "Webhook endpoint is working!",
     "timestamp": "2025-10-09T...",
     "firebaseConnected": true
   }
   ```

**Expected Result:**
- ✅ `firebaseConnected: true` → **SUCCESS! You're done!**
- ❌ `firebaseConnected: false` → **Go back to Task 2 and check environment variable**

**Step 2: Test with Real Payment (Optional)**
1. Open your XICAR app
2. Go to Top Up screen
3. Try topping up with ₱50 or ₱100
4. Complete the payment
5. Check:
   - Wallet balance should update automatically
   - Check Firestore → `payments` collection → status should be `paid`

**Status:** ⬜ Not Started

---

## 📊 **PROGRESS TRACKER**

- [ ] Task 1: Downloaded Firebase Service Account Key
- [ ] Task 2: Uploaded to Render.com as environment variable
- [ ] Task 3: Configured Xendit webhook URL
- [ ] Task 4: Tested and confirmed working

**Overall Progress:** 0/4 tasks complete

---

## 🆘 **TROUBLESHOOTING GUIDE**

### Problem: `firebaseConnected: false`
**Solution:** 
- Check Task 2 - make sure you pasted the ENTIRE JSON (not just part of it)
- Check Render logs for initialization errors
- Make sure service redeployed after adding env variable

### Problem: Webhook not receiving events
**Solution:**
- Check Task 3 - verify webhook URL in Xendit dashboard
- Make sure events are enabled (`invoice.paid`, etc.)
- Check Xendit webhook activity logs

### Problem: Wallet balance not updating
**Solution:**
- Check Render logs for webhook processing errors
- Verify payment record exists in Firestore before payment
- Check `external_id` format (should be `topup_userId_timestamp`)

### Problem: Can't find Firebase service account
**Solution:**
- Go back to Task 1
- Make sure you're in the correct Firebase project
- Service Accounts tab is under Project Settings

---

## 📖 **REFERENCE DOCUMENTS**

For detailed instructions, see:
- 📄 `WEBHOOK_SETUP_GUIDE.md` - Full detailed guide
- 📄 `WEBHOOK_QUICK_SETUP.md` - Quick summary

---

## ⏰ **ESTIMATED TIME**

**Total Time:** ~15 minutes

- Task 1: 5 minutes
- Task 2: 3 minutes
- Task 3: 3 minutes
- Task 4: 2 minutes
- Buffer: 2 minutes

---

## 🎯 **WHY THIS MATTERS**

**Without Webhook (Current State):**
- ❌ Payments may not be confirmed
- ❌ Wallet balance may not update
- ❌ User closes browser = payment lost
- ❌ Unreliable payment system

**With Webhook (After Setup):**
- ✅ Automatic payment confirmation
- ✅ Instant wallet balance updates
- ✅ Works even if user closes browser
- ✅ Production-ready payment system

---

## 🚀 **WHEN TO COME BACK:**

Come back to this when:
- ✅ You're ready to deploy to production
- ✅ You want to test real payments
- ✅ You have 15 minutes free
- ✅ You want a bulletproof payment system

---

## 📝 **NOTES**

- Firebase Service Account Key is CRITICAL - without it, webhook won't work
- Render.com environment variable method is recommended (most secure)
- Test endpoint first before doing real payment tests
- Keep this checklist open while working through tasks

---

**Last Updated:** October 9, 2025  
**Next Action:** Start with Task 1 when ready  
**Priority:** 🔴 HIGH (Required for production)
