# 🚀 Quick Test Guide - New Payment Methods

## Prerequisites
✅ Backend deployed: `https://xenditpaymentgateawaywebhook-1.onrender.com`
✅ Flutter packages installed: `flutter pub get` (DONE)
✅ Xendit API configured

---

## 🧪 Quick Test Commands

### 1. Run the App
```bash
cd "d:\xicar\Rickciels Files\xicar_user"
flutter run
```

### 2. Test Each Payment Method

#### Test Cash Payment:
1. Open app → Search for destination
2. Click "Book Now" 
3. Select **"Cash Payment"** from dropdown
4. Complete booking
5. ✅ Verify booking created without payment URL

#### Test Online Payment (Cards):
1. Open app → Search for destination
2. Click "Book Now"
3. Select **"Online Payment"** from dropdown
4. Complete booking
5. ✅ Verify Xendit webview opens
6. Use test card: `4000000000000002`
7. ✅ Verify payment success

#### Test Maya / PayMaya:
1. Open app → Search for destination
2. Click "Book Now"
3. Select **"Maya / PayMaya"** from dropdown
4. Complete booking
5. ✅ Verify Maya checkout webview opens
6. Complete payment in test mode
7. ✅ Verify redirect and booking created

#### Test GrabPay:
1. Open app → Search for destination
2. Click "Book Now"
3. Select **"GrabPay"** from dropdown
4. Complete booking
5. ✅ Verify GrabPay checkout webview opens
6. Complete payment in test mode
7. ✅ Verify redirect and booking created

#### Test QRPH:
1. Open app → Search for destination
2. Click "Book Now"
3. Select **"QRPH"** from dropdown
4. Complete booking
5. ✅ Verify QR code dialog appears
6. ✅ Verify QR code displays with amount
7. Click "I've Completed Payment"
8. ✅ Verify booking created

---

## 🔍 What to Check

### For All Payment Methods:
- [ ] Payment method appears in dropdown
- [ ] Icon displays correctly
- [ ] Payment flow initiates
- [ ] Booking created on success
- [ ] Payment status saved in Firestore
- [ ] No console errors

### For E-Wallet Methods (Maya, GrabPay):
- [ ] Webview opens with payment page
- [ ] Can complete payment
- [ ] Redirect works correctly
- [ ] Payment URL generated

### For QRPH:
- [ ] QR code dialog appears
- [ ] QR code is readable
- [ ] Amount displays correctly
- [ ] Button works to confirm payment

---

## 🐛 Common Issues & Fixes

### Issue: QR Code not showing
**Fix:** 
```bash
flutter clean
flutter pub get
flutter run
```

### Issue: E-wallet webview blank
**Check:**
- Backend is running
- API endpoint returns payment_url
- Network connection active

### Issue: Payment method not in dropdown
**Check:**
- Changes saved in `main.dart`
- App restarted after changes
- No compilation errors

---

## 📱 Backend API Test

### Test E-Wallet Endpoint:
```bash
curl -X POST https://xenditpaymentgateawaywebhook-1.onrender.com/api/payments/create-ewallet-payment \
-H "Content-Type: application/json" \
-d '{
  "amount": 100,
  "orderId": "test_123",
  "ewalletType": "PAYMAYA",
  "userId": "test_user"
}'
```

**Expected Response:**
```json
{
  "success": true,
  "payment_url": "https://...",
  "payment_id": "ewc_...",
  "ewallet_type": "PAYMAYA"
}
```

### Test QR Endpoint:
```bash
curl -X POST https://xenditpaymentgateawaywebhook-1.onrender.com/api/payments/create-qr-payment \
-H "Content-Type: application/json" \
-d '{
  "amount": 100,
  "orderId": "test_123",
  "userId": "test_user"
}'
```

**Expected Response:**
```json
{
  "success": true,
  "qr_string": "00020101021...",
  "qr_id": "qr_...",
  "amount": 100
}
```

---

## ✅ Success Criteria

All payment methods should:
- ✅ Appear in dropdown with correct icons
- ✅ Initiate payment flow without errors
- ✅ Create booking on successful payment
- ✅ Save payment method in Firestore
- ✅ Show appropriate UI (webview or QR dialog)
- ✅ Handle payment success/failure gracefully

---

## 📊 Payment Method Icons Reference

| Method | Icon | Color |
|--------|------|-------|
| Cash | `Icons.money` | Green |
| Online | `Icons.credit_card` | Blue |
| Maya | `Icons.account_balance_wallet` | Dark Green |
| GrabPay | `Icons.account_balance_wallet` | Darker Green |
| QRPH | `Icons.qr_code` | Purple |

---

## 🎯 Test Completion Checklist

- [ ] All 5 payment methods visible
- [ ] Cash payment creates booking
- [ ] Online payment opens Xendit webview
- [ ] Maya opens e-wallet checkout
- [ ] GrabPay opens e-wallet checkout
- [ ] QRPH shows QR code dialog
- [ ] All payments save to Firestore
- [ ] No errors in console
- [ ] App doesn't crash
- [ ] UI looks good on all screens

---

## 🚀 Ready to Test!

Run the app and test each payment method following the steps above. All changes have been implemented and dependencies installed.

**Status**: ✅ READY FOR TESTING
