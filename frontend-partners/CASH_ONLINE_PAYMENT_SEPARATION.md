# Cash vs Online Payment Separation Feature

## Overview
The driver app now separates **Cash Earnings** (non-withdrawable) from **Online Earnings** (withdrawable) to accurately track what drivers can withdraw digitally vs what they've already collected in cash.

---

## How It Works

### 1. **Payment Detection**
When a trip is completed, the app reads two fields from the booking:
- `paymentMethod`: "cash" or "online"
- `isPaid`: `true` if customer paid online, `false` if paying cash

### 2. **Earnings Recording**
The `EarningsService.recordEarnings()` function now accepts:
```dart
await EarningsService.recordEarnings(
  bookingId: booking['id'],
  fare: booking['fare'],
  customerId: booking['userId'],
  pickupLocation: booking['pickupLocation'],
  destination: booking['destination'],
  completedAt: DateTime.now(),
  paymentMethod: 'cash', // or 'online'
  isPaid: false, // true if online payment
);
```

### 3. **Firestore Storage**
Earnings are stored in `earnings` collection with:
```json
{
  "earnings": 100.0,
  "paymentMethod": "cash",
  "isPaid": false,
  "completedAt": Timestamp,
  "driverId": "driver123",
  ...
}
```

### 4. **Driver Document Update**
The `riders` collection driver document now has:
```json
{
  "totalEarnings": 500.0,
  "cashEarnings": 300.0,    // Cash collected (non-withdrawable)
  "onlineEarnings": 200.0,  // Digital payments (withdrawable)
  "availableBalance": 200.0 // Same as onlineEarnings
}
```

---

## UI Display

### Wallet Card (Top)
Shows three main balances:

1. **Total Earned**: `₱500.00` (All Time)
   - Total from all trips (cash + online)

2. **Cash Earned**: `₱300.00` (Non-withdrawable)
   - Cash collected by driver
   - Marked with 🟠 orange icon
   - Shows "(Non-withdrawable)"

3. **Withdrawable Balance**: `₱200.00` (Online payments)
   - Only online payments
   - Marked with 🟢 green icon
   - Shows "(Online payments)"
   - Used for payout requests

### Period Breakdown Cards
Each tab (Today/Week/Month/All Time) shows:

- **Total Earned**: Combined cash + online
- **Trips**: Number of completed trips
- **Cash**: Cash earnings for this period (🟠 orange)
- **Online**: Online earnings for this period (🟢 green)
- **Average/Trip**: Average earnings per trip
- **Status**: Active/Inactive based on trip count

---

## Withdrawal Logic

### Minimum Payout
- Drivers can request payout when `availableBalance >= ₱100.00`
- Only **online earnings** are withdrawable
- Cash earnings are excluded (already in driver's pocket)

### Payout Button States
- **Enabled**: When `availableBalance >= 100`
- **Disabled**: When `availableBalance < 100`
- Shows message: "Minimum payout: ₱100.00"

---

## Modified Files

### Backend
1. **lib/earnings_service.dart**
   - Added `paymentMethod` and `isPaid` parameters to `recordEarnings()`
   - Modified `_updateDriverTotalEarnings()` to separate `cashEarnings` and `onlineEarnings`
   - Updated `getEarningsSummary()` to return cash/online breakdown

### Navigation Pages
2. **lib/navigation_page_complete.dart**
   - Extracts `paymentMethod` and `isPaid` from booking
   - Passes to `recordEarnings()` when trip completes
   - Shows payment type in success message

3. **lib/navigation_page.dart**
   - Same updates as navigation_page_complete.dart
   - Ensures both navigation flows track payment correctly

### Frontend
4. **lib/earnings_page.dart**
   - Added state variables: `_todayCash`, `_weeklyOnline`, etc.
   - Updated wallet card to show 3-section layout:
     * Total Earned (all time)
     * Cash Earned (non-withdrawable)
     * Withdrawable Balance (online only)
   - Added Cash/Online breakdown cards for each period
   - Changed color scheme: Orange for cash, Green for online

---

## Data Flow Example

### Scenario 1: Cash Trip
```
1. Customer books ride
2. Trip completes, fare = ₱150
3. Booking has: paymentMethod="cash", isPaid=false
4. EarningsService records:
   - earnings += 150
   - cashEarnings += 150
   - availableBalance unchanged (no online payment)
5. Driver UI shows:
   - Total Earned: +₱150
   - Cash Earned: +₱150
   - Withdrawable: unchanged
```

### Scenario 2: Online Trip
```
1. Customer books ride and pays online
2. Trip completes, fare = ₱200
3. Booking has: paymentMethod="online", isPaid=true
4. EarningsService records:
   - earnings += 200
   - onlineEarnings += 200
   - availableBalance += 200
5. Driver UI shows:
   - Total Earned: +₱200
   - Cash Earned: unchanged
   - Withdrawable: +₱200 (can request payout)
```

---

## Testing Checklist

### ✅ Complete a Cash Trip
- [ ] `paymentMethod` should be "cash"
- [ ] `isPaid` should be `false`
- [ ] `cashEarnings` increments
- [ ] `availableBalance` stays same
- [ ] UI shows cash increase

### ✅ Complete an Online Trip
- [ ] `paymentMethod` should be "online"
- [ ] `isPaid` should be `true`
- [ ] `onlineEarnings` increments
- [ ] `availableBalance` increments
- [ ] UI shows withdrawable increase

### ✅ Request Payout
- [ ] Button disabled when balance < ₱100
- [ ] Button enabled when balance >= ₱100
- [ ] Only withdraws from `availableBalance`
- [ ] Cash earnings remain unchanged

### ✅ Firestore Validation
```javascript
// Check driver document
db.collection('riders').doc('driverId').get()
// Should have:
{
  totalEarnings: 500,
  cashEarnings: 300,
  onlineEarnings: 200,
  availableBalance: 200 (or less if withdrawals made)
}

// Check earnings documents
db.collection('earnings')
  .where('driverId', '==', 'driverId')
  .get()
// Each doc should have:
{
  earnings: 150,
  paymentMethod: "cash" | "online",
  isPaid: true | false
}
```

---

## Customer App Requirements

The **customer app** must set these fields when creating bookings:

### For Cash Payments
```dart
await FirebaseFirestore.instance.collection('bookings').add({
  // ... other booking fields
  'paymentMethod': 'cash',
  'isPaid': false, // Customer will pay cash to driver
});
```

### For Online Payments
```dart
await FirebaseFirestore.instance.collection('bookings').add({
  // ... other booking fields
  'paymentMethod': 'online',
  'isPaid': true, // Customer already paid online
});
```

---

## Benefits

### For Drivers
1. **Clear Visibility**: See exactly how much is in hand vs digital
2. **Accurate Withdrawals**: Only withdraw what's actually available online
3. **Better Accounting**: Track cash vs online revenue separately

### For Platform
1. **Fraud Prevention**: Can't withdraw cash that was never paid online
2. **Financial Accuracy**: Separate tracking of payment methods
3. **Reconciliation**: Easy to match driver payouts with online payments

---

## Troubleshooting

### Issue: All earnings showing as Cash
**Cause**: Customer app not setting `isPaid=true` for online payments
**Fix**: Update customer app to set `isPaid: true` when payment is processed online

### Issue: Withdrawable balance is 0 but driver completed trips
**Cause**: All trips were cash-based
**Solution**: This is correct behavior - only online payments are withdrawable

### Issue: Old earnings not showing cash/online breakdown
**Cause**: Existing earnings documents lack `paymentMethod` field
**Fix**: Run migration script to backfill old earnings (optional)
```javascript
// Example migration
const earnings = await db.collection('earnings').get();
earnings.forEach(async (doc) => {
  if (!doc.data().paymentMethod) {
    await doc.ref.update({
      paymentMethod: 'cash', // Default old trips to cash
      isPaid: false
    });
  }
});
```

---

## Future Enhancements

1. **Payment Method Filter**: Filter earnings page by cash/online
2. **Charts**: Visual breakdown of cash vs online over time
3. **Reports**: Export CSV with payment method column
4. **Notifications**: Alert driver when withdrawable balance reaches ₱500
5. **Auto-withdrawal**: Option to auto-withdraw when threshold reached

---

## Summary

The cash/online payment separation ensures drivers can only withdraw funds that were actually paid online, while still tracking total earnings including cash. The UI clearly shows:

- 🟠 **Cash Earned**: Already in driver's pocket (non-withdrawable)
- 🟢 **Withdrawable**: From online payments (can request payout)
- 🔵 **Total Earned**: Combined revenue (cash + online)

This prevents confusion and ensures accurate financial tracking for both drivers and the platform.
