# Queued Bookings System - Near Order Queue

## 🎯 Feature Overview

Drivers can now accept **near orders** while they have an active booking. These orders are marked as "queued" and will be ready to navigate to after completing the current trip.

---

## 🆕 New Booking Status: `queued`

### **Booking Statuses Flow:**

```
Normal Booking Flow:
pending → accepted → picked_up → in_progress → arrived → completed

Near Order Flow (when driver is busy):
pending → queued → accepted → picked_up → in_progress → arrived → completed
              ↑
              └── Driver accepts while busy
```

---

## 🔧 How It Works

### **1. Accepting Near Orders**

**Scenario:** Driver has active booking + new near order arrives

**Old Behavior:**
```
❌ "Finish Current Booking" popup
❌ Cannot accept
```

**New Behavior:**
```
✅ Accepts booking with status: "queued"
✅ Shows: "Near order accepted! Will navigate after current trip."
✅ Stores reference to current booking in: queuedAfterBooking
```

### **2. Database Structure**

**Queued Booking Document:**
```javascript
{
  "status": "queued",  // 🆕 NEW STATUS
  "riderId": "driver123",
  "acceptedAt": Timestamp,
  "queuedAfterBooking": "currentBookingId",  // 🆕 Reference to active booking
  
  // All other normal booking fields
  "pickupLatitude": 10.530000,
  "pickupLongitude": 123.445000,
  "destinationLatitude": 10.540000,
  "destinationLongitude": 123.450000,
  "fare": 85,
  "userName": "Next Customer",
  "userPhone": "+639123456789",
  // ... etc
}
```

---

## 📱 User Experience Flow

### **Step 1: Driver Accepts Current Booking**
```
Current Trip Status: "accepted" or "in_progress"
Location: Taking Customer A to Mall
```

### **Step 2: Near Order Appears**
```
┌─────────────────────────────────────────┐
│ 📍 Near Order in Your Area  ⏱️ 28s     │
├─────────────────────────────────────────┤
│ ┌─────────────────────────────────────┐ │
│ │ 📍 Pickup near your current         │ │
│ │    destination                      │ │
│ └─────────────────────────────────────┘ │
│  👤  Customer B  📱 +639...             │
│  💵 ₱85.00                              │
│  [PREVIEW] [DECLINE] [ACCEPT]           │
└─────────────────────────────────────────┘
```

### **Step 3: Driver Accepts Near Order**
```
✅ Popup closes
✅ Green snackbar: "Near order accepted! Will navigate after current trip."
✅ Booking saved as "queued"
```

### **Step 4: Floating Indicator Appears (TO BE IMPLEMENTED)**
```
┌─────────────────────────────────────┐
│         [MAP VIEW]                  │
│                                     │
│  📍 Current Location                │
│  🚗 Navigating to Customer A dest.  │
│                                     │
│                          ┌────────┐ │
│                          │ 📋 1   │ │ ← Queued order indicator
│                          │ QUEUED │ │
│                          └────────┘ │
└─────────────────────────────────────┘
```

### **Step 5: Complete Current Trip**
```
┌─────────────────────────────────────────┐
│ ✅ Trip Completed!                      │
│                                         │
│ Total Fare: ₱120.00                     │
│ Distance: 5.2km                         │
│ Duration: 15 mins                       │
│                                         │
│ [FINISH] [NAVIGATE TO NEXT ORDER] ←NEW │
└─────────────────────────────────────────┘
```

### **Step 6: Navigate to Next Order**
```
✅ Queued booking status: queued → accepted
✅ Automatically opens navigation to next pickup
✅ Driver continues with minimal downtime
```

---

## 🎨 Features to Implement

### **1. Floating Queue Indicator** ✅ PLANNED

**Location:** Top-right corner of navigation map  
**Design:**
```dart
Container(
  decoration: BoxDecoration(
    gradient: LinearGradient([Colors.blue, Colors.purple]),
    borderRadius: BorderRadius.circular(12),
    boxShadow: [BoxShadow(...)],
  ),
  child: Column(
    children: [
      Icon(Icons.queue),
      Text('1 QUEUED'),
    ],
  ),
)
```

**Behavior:**
- Shows count of queued bookings
- Tappable to see queued order details
- Pulses/glows to attract attention
- Dismissible or minimizable

---

### **2. Trip Completed Modal - New Button** ✅ PLANNED

**Current Modal:**
```
┌─────────────────────────────────────┐
│ ✅ Trip Completed!                  │
│ Total Fare: ₱120.00                 │
│ [FINISH]                            │
└─────────────────────────────────────┘
```

**New Modal:**
```
┌─────────────────────────────────────┐
│ ✅ Trip Completed!                  │
│ Total Fare: ₱120.00                 │
│                                     │
│ 📋 You have 1 queued order nearby   │
│                                     │
│ [FINISH]  [NAVIGATE TO NEXT] ←NEW  │
└─────────────────────────────────────┘
```

**Button Behavior:**
1. Updates queued booking: `queued → accepted`
2. Opens `NavigationPage` with queued booking data
3. Shows route to next customer's pickup location
4. Seamless transition

---

### **3. Queue Management** ✅ PLANNED

**Features:**
- View all queued bookings
- Reorder queue if needed
- Cancel queued bookings
- Auto-promote: `queued → accepted` on trip completion

---

## 🗄️ Firestore Queries

### **Get Queued Bookings for Driver**
```dart
FirebaseFirestore.instance
  .collection('bookings')
  .where('riderId', isEqualTo: driverId)
  .where('status', isEqualTo: 'queued')
  .orderBy('acceptedAt', descending: false)
  .get();
```

### **Get Next Queued Booking**
```dart
final nextQueued = await FirebaseFirestore.instance
  .collection('bookings')
  .where('riderId', isEqualTo: driverId)
  .where('status', isEqualTo: 'queued')
  .orderBy('acceptedAt', descending: false)
  .limit(1)
  .get();

if (nextQueued.docs.isNotEmpty) {
  final booking = nextQueued.docs.first.data();
  // Promote to accepted
  await FirebaseFirestore.instance
    .collection('bookings')
    .doc(nextQueued.docs.first.id)
    .update({'status': 'accepted'});
}
```

### **Check for Queued Orders After Current Booking**
```dart
final queuedAfterCurrent = await FirebaseFirestore.instance
  .collection('bookings')
  .where('riderId', isEqualTo: driverId)
  .where('status', isEqualTo: 'queued')
  .where('queuedAfterBooking', isEqualTo: currentBookingId)
  .get();
```

---

## 🔄 Status Transitions

### **Accepting Near Order While Busy**
```
Before: status = "pending"
After:  status = "queued"
        riderId = current driver
        acceptedAt = now
        queuedAfterBooking = active booking ID
```

### **Completing Current Trip with Queued Order**
```
Option 1: Driver taps "Navigate to Next"
  → queued booking: status = "queued" → "accepted"
  → Open NavigationPage

Option 2: Driver taps "Finish"
  → Queued booking remains "queued"
  → Driver can accept from queue later
```

### **Manual Queue Acceptance**
```
Driver opens queue list → Taps booking
  → queued booking: status = "queued" → "accepted"
  → Open NavigationPage
```

---

## ⚠️ Edge Cases

### **Multiple Queued Orders**
```
Problem: Driver accepts 2+ near orders
Solution: Queue them all, show count badge
Example:  "2 QUEUED" indicator
```

### **Cancelling Active Booking with Queued Orders**
```
Problem: Active booking cancelled, queued orders stuck
Solution: Check queuedAfterBooking reference
Action:  Promote oldest queued to "accepted"
         Or notify driver to accept manually
```

### **Customer Cancels Queued Booking**
```
Problem: Customer cancels while queued
Solution: Set status to "cancelled"
Action:  Remove from queue, update indicator count
```

---

## 🧪 Testing Scenarios

### **Test 1: Accept Near Order While Busy**
**Steps:**
1. Accept booking A (status: "accepted")
2. New near order B appears (within 3.5km)
3. Accept booking B

**Expected:**
- ✅ Booking B saved with status: "queued"
- ✅ Green snackbar shown
- ✅ No blocking popup
- ✅ queuedAfterBooking = Booking A's ID

---

### **Test 2: Complete Trip with Queued Order**
**Steps:**
1. Have active booking + 1 queued
2. Complete active trip
3. Trip completed modal appears

**Expected:**
- ✅ Modal shows "1 queued order nearby"
- ✅ "Navigate to Next" button visible
- ✅ Tapping button opens NavigationPage
- ✅ Queued booking status: "queued" → "accepted"

---

### **Test 3: Multiple Queued Orders**
**Steps:**
1. Accept booking A
2. Accept near order B (queued)
3. Accept near order C (queued)
4. Complete booking A

**Expected:**
- ✅ Indicator shows "2 QUEUED"
- ✅ Modal shows "2 queued orders"
- ✅ Tapping "Navigate to Next" loads oldest queued

---

## 📊 Benefits

### **For Drivers:**
- ✅ **Zero Dead Miles** - Accept back-to-back near orders
- ✅ **Higher Earnings** - More rides per hour
- ✅ **Better Planning** - See what's next before finishing current trip
- ✅ **Efficiency** - No waiting between rides

### **For Customers:**
- ✅ **Faster Pickups** - Drivers already nearby
- ✅ **Better Availability** - More drivers accepting sequential rides
- ✅ **Shorter Wait Times** - Efficient driver allocation

### **For Business:**
- ✅ **Higher Utilization** - Drivers stay busy
- ✅ **Better Matching** - Geographic efficiency
- ✅ **Increased Revenue** - More completed rides
- ✅ **Lower Cancellations** - Committed next bookings

---

## 🚀 Next Implementation Steps

### **Phase 1: Core Queue System** ✅ COMPLETE
- [x] Add "queued" status
- [x] Allow accepting near orders while busy
- [x] Save queuedAfterBooking reference
- [x] Show success message

### **Phase 2: UI Indicators** 🔄 IN PROGRESS
- [ ] Add floating queue indicator on map
- [ ] Show queue count badge
- [ ] Make indicator tappable for details

### **Phase 3: Trip Completion Flow** 📋 PLANNED
- [ ] Detect queued orders on trip completion
- [ ] Add "Navigate to Next" button
- [ ] Auto-promote queued → accepted
- [ ] Open navigation to next pickup

### **Phase 4: Queue Management** 📋 PLANNED
- [ ] Queue list/detail view
- [ ] Reorder queue
- [ ] Cancel queued bookings
- [ ] Handle edge cases

---

## 📝 Code Changes Made

**File:** `lib/global_booking_notifier.dart`

### **Modified `_acceptBooking()` Method**
```dart
Future<void> _acceptBooking(BuildContext context, Map<String, dynamic> booking, 
    {bool isNearOrder = false}) async {
  
  // NEW: Check for active bookings
  final activeBookings = await FirebaseFirestore.instance
    .collection('bookings')
    .where('riderId', isEqualTo: _currentRiderId)
    .where('status', whereIn: ['accepted', 'picked_up', 'in_progress', 'arrived'])
    .limit(1)
    .get();
  
  // NEW: If busy AND near order, accept as "queued"
  if (activeBookings.docs.isNotEmpty && isNearOrder) {
    await FirebaseFirestore.instance
      .collection('bookings')
      .doc(booking['id'])
      .update({
        'status': 'queued',  // 🆕 NEW STATUS
        'riderId': _currentRiderId,
        'acceptedAt': FieldValue.serverTimestamp(),
        'queuedAfterBooking': activeBookings.docs.first.id,  // 🆕 REFERENCE
      });
    
    // Show success message
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✅ Near order accepted! Will navigate after current trip.'),
        backgroundColor: Colors.green,
      ),
    );
    return;
  }
  
  // Continue with normal acceptance...
}
```

---

**Last Updated:** October 21, 2025  
**Status:** ✅ Phase 1 Complete - Queue System Working  
**Next:** Implement floating indicator and trip completion flow
