# 🎨 Payment Methods UI Guide

## Visual Changes in the App

### Payment Method Dropdown (Before vs After)

#### BEFORE (2 options):
```
┌─────────────────────────────────┐
│ Payment Method                  │
│                                 │
│ [💵] Cash Payment              │
│ [💳] Online Payment            │
│                                 │
└─────────────────────────────────┘
```

#### AFTER (5 options):
```
┌─────────────────────────────────┐
│ Payment Method                  │
│                                 │
│ [💵] Cash Payment              │
│ [💳] Online Payment            │
│ [👛] Maya / PayMaya           │
│ [👛] GrabPay                   │
│ [📱] QRPH                      │
│                                 │
└─────────────────────────────────┘
```

---

## Payment Flow UI Changes

### 1. Cash Payment (No Change)
```
Select "Cash Payment"
        ↓
    [Booking Modal]
        ↓
  Click "Book Now"
        ↓
   Booking Created
        ↓
  Go to Booking Flow
```

### 2. Online Payment (Existing)
```
Select "Online Payment"
        ↓
    [Booking Modal]
        ↓
  Click "Book Now"
        ↓
 [Xendit Webview Opens]
┌────────────────────────┐
│ Complete Payment       │
│ ───────────────────── │
│                        │
│  [Card Payment Form]   │
│                        │
│  Card Number:          │
│  ▢▢▢▢ ▢▢▢▢ ▢▢▢▢ ▢▢▢▢ │
│                        │
│  Expiry:    CVV:       │
│  ▢▢/▢▢     ▢▢▢        │
│                        │
│  [Pay ₱150.00]        │
│                        │
└────────────────────────┘
        ↓
   Payment Success
        ↓
   Booking Created
```

### 3. Maya / PayMaya (NEW!)
```
Select "Maya / PayMaya"
        ↓
    [Booking Modal]
        ↓
  Click "Book Now"
        ↓
[Maya Checkout Webview Opens]
┌────────────────────────┐
│ Complete Payment       │
│ ───────────────────── │
│                        │
│  [Maya Logo]           │
│                        │
│  Amount: ₱150.00      │
│                        │
│  Redirecting to        │
│  Maya app...           │
│                        │
│  [Continue]            │
│                        │
└────────────────────────┘
        ↓
   Maya App Opens
        ↓
   Complete Payment
        ↓
 Redirect to XICAR
        ↓
   Booking Created
```

### 4. GrabPay (NEW!)
```
Select "GrabPay"
        ↓
    [Booking Modal]
        ↓
  Click "Book Now"
        ↓
[GrabPay Checkout Webview]
┌────────────────────────┐
│ Complete Payment       │
│ ───────────────────── │
│                        │
│  [Grab Logo]           │
│                        │
│  Amount: ₱150.00      │
│                        │
│  Redirecting to        │
│  Grab app...           │
│                        │
│  [Continue]            │
│                        │
└────────────────────────┘
        ↓
   Grab App Opens
        ↓
   Complete Payment
        ↓
 Redirect to XICAR
        ↓
   Booking Created
```

### 5. QRPH (NEW!)
```
Select "QRPH"
        ↓
    [Booking Modal]
        ↓
  Click "Book Now"
        ↓
  [QR Code Dialog Opens]
┌────────────────────────┐
│ 📱 Scan to Pay      ✕ │
│ ───────────────────── │
│                        │
│  Amount to Pay         │
│  ─────────────         │
│    ₱150.00            │
│                        │
│  ┌──────────────┐     │
│  │              │     │
│  │  [QR CODE]   │     │
│  │              │     │
│  │  ████ ██ ███ │     │
│  │  ██ ████ ██  │     │
│  │  ███ ██ ████ │     │
│  │              │     │
│  └──────────────┘     │
│                        │
│  Scan this QR code     │
│  with your banking app │
│  or any QRPH-supported │
│  app                   │
│                        │
│ [I've Completed Payment]│
│                        │
└────────────────────────┘
        ↓
User scans QR with bank app
        ↓
User completes payment
        ↓
Clicks "I've Completed Payment"
        ↓
   Booking Created
```

---

## Color Scheme

### Payment Method Colors:

```dart
// Cash Payment
Icon: Icons.money
Color: Colors.green[600]

// Online Payment
Icon: Icons.credit_card
Color: Colors.blue[600]

// Maya / PayMaya
Icon: Icons.account_balance_wallet
Color: Colors.green[700]

// GrabPay
Icon: Icons.account_balance_wallet
Color: Colors.green[800]

// QRPH
Icon: Icons.qr_code
Color: Colors.purple[600]
```

---

## QR Dialog Detailed Design

```
╔══════════════════════════════════╗
║ 📱 Scan to Pay              ✕   ║
╠══════════════════════════════════╣
║                                  ║
║  ┌────────────────────────────┐ ║
║  │ Amount to Pay              │ ║
║  │ ────────────               │ ║
║  │      ₱150.00              │ ║
║  │                            │ ║
║  └────────────────────────────┘ ║
║                                  ║
║  ╔════════════════════════════╗ ║
║  ║                            ║ ║
║  ║                            ║ ║
║  ║      ████ ██ ███ ████     ║ ║
║  ║      ██ ████ ██ ██ ██     ║ ║
║  ║      ███ ██ ████ ██ ██    ║ ║
║  ║      ██ ████ ██ ████ █    ║ ║
║  ║      ████ ██ ███ ████     ║ ║
║  ║                            ║ ║
║  ║                            ║ ║
║  ╚════════════════════════════╝ ║
║                                  ║
║  Scan this QR code with your    ║
║  banking app or any QRPH-       ║
║  supported app                  ║
║                                  ║
║  ┌──────────────────────────┐  ║
║  │ I've Completed Payment   │  ║
║  └──────────────────────────┘  ║
║                                  ║
╚══════════════════════════════════╝
```

### QR Dialog Specs:
- **Width**: 300px
- **QR Code Size**: 200x200px
- **QR Background**: White
- **QR Border**: 2px solid grey[300]
- **Amount Background**: purple[50]
- **Amount Text Color**: purple[700]
- **Amount Font Size**: 28px
- **Button Color**: purple[600]
- **Button Text**: White, 16px

---

## E-Wallet Webview Design

```
╔══════════════════════════════════╗
║ Complete Payment            ✕   ║
╠══════════════════════════════════╣
║                                  ║
║  [WEBVIEW CONTAINER]             ║
║  ┌────────────────────────────┐ ║
║  │                            │ ║
║  │  Maya / GrabPay Logo       │ ║
║  │                            │ ║
║  │  Amount: ₱150.00          │ ║
║  │                            │ ║
║  │  XICAR Ride Payment        │ ║
║  │  From: Pickup Location     │ ║
║  │  To: Destination           │ ║
║  │                            │ ║
║  │  [Continue to Pay]         │ ║
║  │                            │ ║
║  │  Powered by Xendit         │ ║
║  │                            │ ║
║  └────────────────────────────┘ ║
║                                  ║
╚══════════════════════════════════╝
```

### Webview Specs:
- **Height**: 90% of screen
- **Background**: White
- **Border Radius**: 20px (top corners)
- **Header Color**: blue[600]
- **Header Text**: White, 18px bold
- **Close Button**: White X icon

---

## Booking Confirmation Screen

### Payment Method Display:

```
╔══════════════════════════════════╗
║ Booking Details                  ║
╠══════════════════════════════════╣
║                                  ║
║  Pickup:    Location A           ║
║  Drop-off:  Location B           ║
║  Fare:      ₱150.00             ║
║  Payment:   Maya / PayMaya      ║ ← Shows selected method
║  Status:    Paid                ║
║                                  ║
╚══════════════════════════════════╝
```

---

## Firestore Data Structure

### Payment Record:
```javascript
payments/payment_id_123
{
  userId: "user_abc",
  orderId: "booking_user_abc_1234567890",
  amount: 150.00,
  paymentMethod: "maya",  ← Stored value
  status: "paid",
  paymentId: "ewc_xyz789",
  description: "XICAR Ride Payment - Loc A to Loc B",
  createdAt: Timestamp,
  updatedAt: Timestamp
}
```

### Booking Record:
```javascript
bookings/booking_id_456
{
  // ... other fields
  paymentMethod: "maya",  ← Stored value
  paymentStatus: "paid",
  fare: 150.00,
  // ... other fields
}
```

---

## User Flow Summary

### Complete User Journey (Maya Example):

```
1. User opens app
   └─ Sees map with current location

2. User enters destination
   └─ "Where to?" field

3. User gets fare estimate
   └─ Shows: "₱150.00"

4. User clicks "Book Now"
   └─ Opens booking modal

5. User selects payment method
   └─ Dropdown shows 5 options
   └─ Selects "Maya / PayMaya"

6. User clicks "Confirm Booking"
   └─ Processing indicator appears
   └─ "Processing Payment..."

7. Maya checkout opens
   └─ Webview modal appears
   └─ Shows Maya payment page
   └─ Amount: ₱150.00

8. User redirected to Maya app
   └─ External app opens
   └─ User logs in to Maya
   └─ Confirms payment

9. User redirected back to XICAR
   └─ Webview closes
   └─ Success message appears
   └─ "Payment successful! Booking confirmed."

10. Booking created
    └─ Navigates to booking flow screen
    └─ Shows driver search UI
    └─ Payment marked as "Paid"
```

---

## Testing UI Checklist

- [ ] All 5 payment methods visible in dropdown
- [ ] Icons display correctly for each method
- [ ] Colors match specification
- [ ] Payment dropdown is responsive
- [ ] Webview opens fullscreen (90%)
- [ ] QR dialog centers on screen
- [ ] QR code is scannable
- [ ] Amount displays with ₱ symbol
- [ ] Close buttons work
- [ ] Success messages appear
- [ ] Error messages styled correctly
- [ ] Loading states show properly
- [ ] UI looks good on small screens
- [ ] UI looks good on large screens
- [ ] Dark mode compatible (if applicable)

---

## Screenshots to Capture

When testing, capture screenshots of:

1. **Payment dropdown** - Showing all 5 options
2. **Maya webview** - Payment page
3. **GrabPay webview** - Payment page
4. **QRPH dialog** - With QR code
5. **Success message** - After payment
6. **Booking details** - Showing payment method
7. **Error state** - If payment fails

---

## 🎯 UI Complete!

All UI elements have been designed and implemented. The app now provides a clean, intuitive interface for all 5 payment methods.

**Status**: ✅ UI IMPLEMENTATION COMPLETE
