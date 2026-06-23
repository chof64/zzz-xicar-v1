# Cash vs Online Payment System - November 22, 2025

## Complete System Overview

### The Problem
- Drivers saw deducted fare (₱111) for BOTH cash and online payments
- No differentiation between cash (driver collects) and online (platform already has money)
- Booking fees not properly tracked for cash rides
- Earnings page didn't show payment types

### The Solution

## 💵 Cash Payment Flow

### What Driver Sees:
```
Payment Type: 💵 Cash Payment
Original Fare: ₱131
Booking Fee (pay later): ₱20
───────────────────────
You'll Collect: ₱131  ← FULL AMOUNT
+ Tip: ₱50
═══════════════════════
Total to Collect: ₱181
```

### What Happens:
1. Driver accepts cash booking
2. Driver sees FULL FARE (₱131) - no deduction
3. Driver collects ₱131 (+ tip if any) from customer
4. At completion:
   - ₱131 → Total Cash Earned
   - ₱20 → Booking Fees Owed (tracked separately)
   - Driver keeps ₱111 after paying booking fee to platform

### Database Records:
```javascript
earnings: {
  totalFare: 131,
  driverEarnings: 131,
  platformFee: 20,  // Booking fee owed
  paymentType: 'cash',
  isPaid: false,
  bookingFee: 20
}

rider: {
  cashEarnings: 131,  // Full amount collected
  bookingFeesOwed: 20,  // Must pay this to platform
  availableBalance: 0  // Cash not withdrawable
}
```

---

## 💳 Online Payment Flow

### What Driver Sees:
```
Payment Type: 💳 Online Payment
Original Fare: ₱131
Booking Fee: -₱20
───────────────────────
You'll Earn: ₱111  ← DEDUCTED AMOUNT
+ Tip: ₱50
═══════════════════════
Total Earnings: ₱161
```

### What Happens:
1. Driver accepts online booking
2. Driver sees DEDUCTED FARE (₱111) - ₱20 already taken
3. Customer already paid ₱131 online
4. At completion:
   - ₱111 → Total Online Earned
   - ₱111 → Withdrawable Balance (can request payout)
   - No booking fee to pay (already deducted)

### Database Records:
```javascript
earnings: {
  totalFare: 111,  // Already deducted
  driverEarnings: 111,
  platformFee: 0,  // Already taken
  paymentType: 'online',
  isPaid: true,
  bookingFee: 0
}

rider: {
  onlineEarnings: 111,
  availableBalance: 111,  // Can withdraw this
  bookingFeesOwed: 0  // Nothing owed
}
```

---

## 📱 Code Changes

### 1. Navigation Modal Display (`lib/navigation_page_complete.dart`)

**Added Payment Type Badge:**
```dart
Container(
  child: Row(
    children: [
      Icon(isCash ? Icons.money : Icons.credit_card),
      Text(isCash ? '💵 Cash Payment' : '💳 Online Payment'),
    ],
  ),
),
```

**Updated Fare Display:**
```dart
// Cash shows "You'll Collect" with full fare
// Online shows "You'll Earn" with deducted fare
Text(isCash ? 'You\'ll Collect:' : 'You\'ll Earn:'),
Text(isCash ? '₱$originalFare' : '₱$deductedFare'),
```

**Updated Booking Fee Display:**
```dart
if (isCash) {
  // Shows as "pay later"
  Text('Booking Fee (pay later): ₱20'),
} else {
  // Shows as already deducted
  Text('Booking Fee: -₱20'),
}
```

---

### 2. Earnings Recording (`lib/earnings_service.dart`)

**Updated recordEarnings Function:**
```dart
static Future<void> recordEarnings({
  required double fare,  // Full for cash, deducted for online
  double bookingFee = 0.0,  // 🔥 NEW: ₱20 for cash, ₱0 for online
}) async {
  final driverEarnings = fare;  // Driver gets 100%
  final platformFee = bookingFee;  // Either ₱20 (cash) or ₱0 (online)
  
  await _firestore.collection('earnings').add({
    'driverEarnings': driverEarnings,
    'platformFee': platformFee,
    'bookingFee': bookingFee,  // Track booking fee
    'paymentType': isPaid ? 'online' : 'cash',
  });
  
  await _updateDriverTotalEarnings(
    driverId, 
    driverEarnings,
    isCash: !isPaid,
    bookingFee: bookingFee,  // Pass booking fee
  );
}
```

**Updated Driver Balance Tracking:**
```dart
if (isCash) {
  // Cash: Add to cashEarnings, track booking fee
  updateData['cashEarnings'] = currentCashEarnings + earnings;
  updateData['bookingFeesOwed'] = currentBookingFees + bookingFee;
  // Don't add to availableBalance (cash not withdrawable)
} else {
  // Online: Add to onlineEarnings AND availableBalance
  updateData['onlineEarnings'] = currentOnlineEarnings + earnings;
  updateData['availableBalance'] = currentAvailableBalance + earnings;
}
```

---

### 3. Earnings Page (`lib/earnings_page.dart`)

**Added Payment Type Badges:**
```dart
Container(
  decoration: BoxDecoration(
    color: isCash ? Colors.green : Colors.blue,
  ),
  child: Text(
    isCash ? '💵 Cash' : '💳 Online',
  ),
),
```

**Added Booking Fees Section:**
```dart
if (_bookingFeesOwed > 0) ...[
  Container(
    padding: EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.orange.withOpacity(0.2),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Icon(Icons.warning_amber_rounded, color: Colors.orange[300]),
        Column(
          children: [
            Text('Booking Fees Owed'),
            Text('From cash rides (₱20 each)'),
          ],
        ),
        Text('₱${_bookingFeesOwed.toStringAsFixed(2)}'),
      ],
    ),
  ),
],
```

**Wallet Display Now Shows:**
- 💵 Cash Earned (non-withdrawable)
- 💳 Withdrawable Balance (online payments only)
- ⚠️ Booking Fees Owed (from cash rides)

---

### 4. Completion Dialog (`lib/navigation_page_complete.dart`)

**Updated to Show Correct Amounts:**
```dart
Builder(
  builder: (context) {
    final isCash = !isPaid || paymentMethod == 'cash';
    final originalFare = widget.booking['fare'];
    final deductedFare = widget.booking['deductedFare'];
    final tipAmount = widget.booking['tipAmount'] ?? 0;
    final totalEarnings = isCash 
      ? (originalFare + tipAmount)  // Cash: full + tip
      : (deductedFare + tipAmount);  // Online: deducted + tip
    
    return Column(
      children: [
        Text('₱${totalEarnings.toStringAsFixed(2)}'),
        Text(isCash 
          ? 'Collected: ₱${originalFare.toStringAsFixed(2)}'
          : 'Earned: ₱${deductedFare.toStringAsFixed(2)}'
        ),
        Text(isCash
          ? '(₱20 booking fee to pay later)'
          : '(₱20 booking fee already deducted)'
        ),
      ],
    );
  },
),
```

---

## 📊 Example Scenarios

### Scenario 1: Cash Ride with Tip
```
Booking Details:
- Original Fare: ₱131
- Payment: Cash
- Tip: ₱50

Driver Sees in Modal:
💵 Cash Payment
You'll Collect: ₱131
+ Tip: ₱50
Total to Collect: ₱181

At Completion:
- Driver collects ₱181 from customer
- ₱131 added to Cash Earned
- ₱20 added to Booking Fees Owed
- Driver net: ₱161 (after paying ₱20 to platform)

Earnings Page Shows:
💵 Cash Earned: ₱131
⚠️ Booking Fees Owed: ₱20
💳 Withdrawable: ₱0
```

### Scenario 2: Online Ride with Tip
```
Booking Details:
- Original Fare: ₱131
- Payment: Online (customer paid via app)
- Tip: ₱50

Driver Sees in Modal:
💳 Online Payment
You'll Earn: ₱111
+ Tip: ₱50
Total Earnings: ₱161

At Completion:
- Customer already paid ₱131 online
- Platform already took ₱20 booking fee
- ₱161 added to Online Earned
- ₱161 added to Withdrawable Balance

Earnings Page Shows:
💵 Cash Earned: ₱0
💳 Withdrawable: ₱161
⚠️ Booking Fees Owed: ₱0
```

### Scenario 3: Mixed Day (2 Cash + 1 Online)
```
Cash Ride 1: ₱131 (₱20 fee owed)
Cash Ride 2: ₱95 (₱20 fee owed)
Online Ride: ₱111 (already deducted)

End of Day:
💵 Total Cash Collected: ₱226
💳 Total Online Earned: ₱111
⚠️ Total Booking Fees Owed: ₱40

Available to Withdraw: ₱111 (online only)
Cash in Hand: ₱186 (₱226 - ₱40 owed)
```

---

## 🗄️ Database Structure

### riders collection:
```javascript
{
  uid: "driver_123",
  totalEarnings: 337,  // All earnings combined
  cashEarnings: 226,  // Cash collected
  onlineEarnings: 111,  // Online payments
  availableBalance: 111,  // Only online (withdrawable)
  bookingFeesOwed: 40,  // Must pay to platform
  completedTrips: 3
}
```

### earnings collection:
```javascript
{
  bookingId: "booking_123",
  driverId: "driver_123",
  totalFare: 131,  // Full for cash, deducted for online
  driverEarnings: 131,
  platformFee: 20,  // For cash; 0 for online
  bookingFee: 20,  // Tracking
  paymentType: "cash",  // or "online"
  isPaid: false,  // false = cash, true = online
  paymentMethod: "cash",
  completedAt: "..."
}
```

---

## ✅ What's Fixed

1. **✅ Fare Display**
   - Cash: Shows FULL fare (₱131)
   - Online: Shows DEDUCTED fare (₱111)

2. **✅ Earnings Recording**
   - Cash: Records full amount + tracks booking fee owed
   - Online: Records deducted amount, no booking fee

3. **✅ Earnings Page**
   - Shows payment type badges (💵/💳)
   - Displays booking fees owed separately
   - Clear distinction between cash and withdrawable

4. **✅ Completion Dialog**
   - Shows correct total based on payment type
   - Explains booking fee status

5. **✅ Wallet Management**
   - Cash earned: Not withdrawable (driver already has it)
   - Online earned: Withdrawable
   - Booking fees: Tracked separately

---

## 🚀 Testing Checklist

### Test Cash Payment:
- [ ] Accept cash booking
- [ ] Verify shows FULL fare (₱131)
- [ ] Verify shows "Booking Fee (pay later): ₱20"
- [ ] Complete ride
- [ ] Check earnings page shows 💵 Cash badge
- [ ] Verify ₱20 added to "Booking Fees Owed"
- [ ] Verify NOT added to withdrawable balance

### Test Online Payment:
- [ ] Accept online booking
- [ ] Verify shows DEDUCTED fare (₱111)
- [ ] Verify shows "Booking Fee: -₱20"
- [ ] Complete ride
- [ ] Check earnings page shows 💳 Online badge
- [ ] Verify ₱111 added to withdrawable balance
- [ ] Verify NO booking fee owed

### Test Tips:
- [ ] Cash ride + tip: Shows full fare + tip
- [ ] Online ride + tip: Shows deducted fare + tip
- [ ] Completion dialog shows correct total

---

## 📌 Summary

**Cash Payments:**
- Driver sees & collects FULL amount
- Owes ₱20 booking fee to platform
- Cash not withdrawable (already in pocket)

**Online Payments:**
- Driver sees DEDUCTED amount
- Platform already took ₱20
- Fully withdrawable

**Earnings Page:**
- Clear 💵/💳 badges on each transaction
- Booking fees section shows what's owed
- Separate tracking of cash vs online

All money flows are now transparent and accurate!
