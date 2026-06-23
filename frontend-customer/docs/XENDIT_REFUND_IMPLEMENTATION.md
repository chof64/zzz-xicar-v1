# Xendit Automatic Refund Implementation

## Overview

This document describes the automatic refund system implemented for the Xicar app using Xendit payment gateway.

## Supported Payment Methods for Refund

- **GCash** - E-wallet refunds
- **Maya/PayMaya** - E-wallet refunds  
- **GrabPay** - E-wallet refunds
- **Credit/Debit Cards** - Card refunds
- **In-app Wallet** - Direct wallet balance refund (no Xendit API)

## How Refunds Work

### 1. Manual Cancellation by User

When a user cancels a paid booking from the app:

1. Flutter app calls `BookingService.cancelBooking()`
2. Booking status is updated to 'cancelled' in Firestore
3. If booking was paid with GCash/Maya/Card:
   - App calls `POST /api/payments/refunds/auto` on Xendit backend
   - Backend fetches booking from Firestore
   - Backend calls appropriate Xendit refund API
   - Booking is updated with refund status

**Flutter Code Location:** [lib/services/booking_service.dart](lib/services/booking_service.dart)

### 2. Automatic Expiration

When a booking expires (no driver accepted within 30 minutes):

1. Firebase Function `expirePendingBookings` runs every 5 minutes
2. Finds all pending bookings older than 30 minutes
3. Updates status to 'expired'
4. Sends push notification to user
5. For paid bookings:
   - **Wallet payments**: Refunds directly to user's wallet balance
   - **E-wallet/Card**: Calls Xendit backend API for automatic refund

**Firebase Function Location:** [functions/index.js](functions/index.js) - `expirePendingBookings`

## API Endpoints

### Xendit Backend (hosted on Render)

Base URL: `https://xicar-payment-backend.onrender.com`

#### POST /api/payments/refunds/auto
Automatic refund based on booking ID.

**Request:**
```json
{
  "bookingId": "booking123",
  "reason": "Booking cancelled by user"
}
```

**Response:**
```json
{
  "success": true,
  "refunded": true,
  "refundId": "ref_abc123",
  "amount": 150.00,
  "status": "SUCCEEDED",
  "message": "Refund of ₱150.00 initiated successfully..."
}
```

#### POST /api/payments/refund
Manual refund with charge ID.

**Request:**
```json
{
  "chargeId": "ewc_abc123",
  "amount": 150.00,
  "reason": "REQUESTED_BY_CUSTOMER",
  "paymentType": "ewallet"
}
```

#### GET /api/payments/refund/status/:refundId
Check refund status.

#### GET /api/payments/refunds/:chargeId
List all refunds for a charge.

## Xendit Refund APIs Used

### E-Wallet Refunds (GCash, Maya, GrabPay)
```
POST https://api.xendit.co/ewallets/charges/{chargeId}/refunds
```

### Card Refunds
```
POST https://api.xendit.co/credit_card_charges/{chargeId}/refunds
```

### Invoice Refunds
```
POST https://api.xendit.co/invoices/{invoiceId}/refund!
```

## Refund Status Tracking

Bookings are updated with the following fields after refund:

| Field | Description |
|-------|-------------|
| `refundStatus` | 'refunded', 'pending_manual', 'failed' |
| `refundId` | Xendit refund ID |
| `refundAmount` | Amount refunded |
| `refundedAt` | Timestamp of refund |
| `refundReason` | Reason for refund |
| `refundError` | Error message if failed |

## Deployment

### Deploy Xendit Backend to Render

1. Push changes to GitHub repository
2. Render will auto-deploy from `XenditPaymentGateAway-main/`

Or manually via Render dashboard.

### Deploy Firebase Functions

```bash
cd /path/to/xicar-1
npx firebase deploy --only functions
```

## Testing Refunds

### Test Manual Cancellation
1. Create a booking with GCash/Maya
2. Complete payment
3. Cancel the booking before driver accepts
4. Check booking document for refund status

### Test Automatic Expiration
1. Create a booking with GCash/Maya
2. Complete payment
3. Don't accept with any driver
4. Wait 30+ minutes (or manually trigger function)
5. Check booking document for expired status and refund

## Files Modified

| File | Changes |
|------|---------|
| `XenditPaymentGateAway-main/services/xenditService.js` | Added refund methods |
| `XenditPaymentGateAway-main/routes/payments.js` | Added refund endpoints + Firebase Admin |
| `lib/services/booking_service.dart` | Added auto-refund call on cancel |
| `functions/index.js` | Added Xendit refund API call for expired bookings |

## Important Notes

1. **Refund Processing Time**: E-wallet refunds typically process within 1-3 business days
2. **Partial Refunds**: Not currently supported (full amount only)
3. **Refund Limits**: Subject to Xendit's refund policies and timelines
4. **Cash Payments**: No refund processing needed for cash payments

## Error Handling

If automatic refund fails:
- Booking is marked with `refundRequired: true`
- `refundError` contains the error message
- Admin can manually process via Xendit dashboard
