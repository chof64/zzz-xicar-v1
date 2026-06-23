# ✅ DEPLOYMENT CHECKLIST - Complete This in Order

## 📦 What to Deploy

You have **2 backends** using Render URLs:

### 1. Main Backend (NEEDS UPDATE) ⚠️
- **Folder**: `XenditPaymentGateAway-main`
- **Render Service**: `xenditpaymentgateawaywebhook-1`
- **URL**: `https://xenditpaymentgateawaywebhook-1.onrender.com`
- **Status**: ⏳ Has new code, needs deployment
- **What's New**: Maya, GrabPay, QRPH endpoints

### 2. Standard Payment Backend (No changes needed) ✅
- **Render Service**: `xicar-payment-backend`
- **URL**: `https://xicar-payment-backend.onrender.com`
- **Status**: ✅ No changes needed

---

## 🚀 Step-by-Step Deployment

### ✅ Step 1: Deploy Backend (XenditPaymentGateAway-main)

**Option A: If XenditPaymentGateAway-main is a separate GitHub repo**

```bash
cd "d:\xicar\Rickciels Files\xicar_user\XenditPaymentGateAway-main"
git status
git add .
git commit -m "Add Maya, GrabPay, and QRPH payment support"
git push origin main
```

**Option B: If it's part of your main XICARS repo**

The files are already in your repo, so Render will auto-deploy when you push the main project!

---

### ✅ Step 2: Push Flutter App Changes

```bash
cd "d:\xicar\Rickciels Files\xicar_user"
git status
git add lib/main.dart
git add pubspec.yaml
git add *.md
git commit -m "Add Maya, GrabPay, and QRPH payment methods"
git push origin main
```

---

### ✅ Step 3: Verify Render Deployment

1. Go to https://dashboard.render.com
2. Find: `xenditpaymentgateawaywebhook-1`
3. Check status shows "Live" (green)
4. Check "Latest Deploy" timestamp

---

### ✅ Step 4: Test Endpoints

```bash
# Test Maya/GrabPay endpoint
curl -X POST https://xenditpaymentgateawaywebhook-1.onrender.com/api/payments/create-ewallet-payment \
  -H "Content-Type: application/json" \
  -d '{"amount":100,"orderId":"test","ewalletType":"PAYMAYA","userId":"test"}'

# Expected: {"success":true,"payment_url":"https://..."}
```

```bash
# Test QRPH endpoint
curl -X POST https://xenditpaymentgateawaywebhook-1.onrender.com/api/payments/create-qr-payment \
  -H "Content-Type: application/json" \
  -d '{"amount":100,"orderId":"test","userId":"test"}'

# Expected: {"success":true,"qr_string":"000201010..."}
```

---

### ✅ Step 5: Test in App

1. Run Flutter app: `flutter run`
2. Try booking a ride
3. Test each payment method:
   - [ ] Cash Payment
   - [ ] Online Payment
   - [ ] Maya / PayMaya
   - [ ] GrabPay
   - [ ] QRPH

---

## 📍 Current URLs Summary

| What | URL |
|------|-----|
| **E-Wallet & QR** | https://xenditpaymentgateawaywebhook-1.onrender.com |
| **Card Payments** | https://xicar-payment-backend.onrender.com |

These URLs are already configured in:
- ✅ `lib/main.dart` (lines 2326, 2351, 2372)
- ✅ `lib/screens/top_up_screen.dart` (lines 25-26)

---

## 🎯 Quick Answer to Your Question

**Q: What Render URL are we using?**

**A: You're using:**
- `https://xenditpaymentgateawaywebhook-1.onrender.com` ← **This needs the new code deployed**
- `https://xicar-payment-backend.onrender.com` ← No changes needed

**Q: Do I need to upload to GitHub?**

**A: Yes!** Upload both:
1. ✅ Your Flutter app changes (lib/main.dart, pubspec.yaml, etc.)
2. ✅ Your backend changes (XenditPaymentGateAway-main folder)

---

## 🔄 Is XenditPaymentGateAway-main Connected to Render?

Check your Render dashboard to see if `xenditpaymentgateawaywebhook-1` service is connected to:

**Option 1: Same repo as Flutter app**
- Repo: `elliethethirdwilliamsJr/XICARS`
- Path: `XenditPaymentGateAway-main/`
- When you push to GitHub, Render auto-deploys

**Option 2: Separate repo**
- Repo: `elliethethirdwilliamsJr/XenditPaymentGateAway`
- You need to push that repo separately

---

## ✅ Complete Checklist

### Before Deployment:
- [x] Backend code updated (services/xenditService.js) ✅
- [x] Backend routes updated (routes/payments.js) ✅
- [x] Flutter app updated (lib/main.dart) ✅
- [x] Package installed (qr_flutter) ✅
- [x] Documentation created ✅

### Deployment:
- [ ] Push backend to GitHub
- [ ] Verify Render auto-deployment
- [ ] Test new endpoints with curl
- [ ] Push Flutter app to GitHub

### Testing:
- [ ] Test Maya payment in app
- [ ] Test GrabPay payment in app
- [ ] Test QRPH payment in app
- [ ] Verify bookings created
- [ ] Check Firestore data

### Production:
- [ ] Switch Xendit to production mode
- [ ] Update environment variables
- [ ] Build release APK/AAB
- [ ] Deploy to Play Store

---

## 🚨 Important

**The Render URL is already configured in your app!**

You just need to:
1. Deploy the updated `XenditPaymentGateAway-main` code to Render
2. The app will automatically use the new endpoints

**No URL changes needed in the Flutter app!** ✅

---

## 📞 Need Help?

If Render isn't auto-deploying:
1. Check Render dashboard → Service settings
2. Verify "Auto-Deploy" is enabled
3. Click "Manual Deploy" if needed
4. Check logs for errors

---

**Ready to deploy?** Follow the steps above in order! 🚀
