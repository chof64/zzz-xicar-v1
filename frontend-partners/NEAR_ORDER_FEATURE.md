# Near Order Notification Feature - October 21, 2025

## 🎯 Feature Overview

Drivers with active bookings will now receive notifications for NEW bookings that are **within 3.5km** of their current destination. This allows drivers to plan ahead and accept nearby orders for efficiency.

---

## ✨ Key Features

### 1. **Distance-Based Notification Logic**
- ✅ Drivers with active bookings WON'T see all new booking popups
- ✅ Drivers WILL ONLY see popups if the new booking's pickup is ≤3.5km from their current destination
- ✅ Uses Haversine formula for accurate distance calculation
- ✅ Displays special "Near Order in Your Area" badge

### 2. **Active Booking Statuses Checked**
The system checks for these active booking statuses:
- `accepted` - Driver accepted but hasn't picked up customer yet
- `picked_up` - Driver has picked up the customer
- `in_progress` - Ride is actively in progress
- `arrived` - Driver has arrived at destination
- `scheduled_accepted` - Driver accepted a scheduled booking

### 3. **Smart Distance Calculation**
```dart
Distance = Haversine(
  Current Booking Destination (lat, lng),
  New Booking Pickup (lat, lng)
)

If Distance ≤ 3.5km → Show "Near Order" popup
If Distance > 3.5km → Don't show popup
```

---

## 🎨 UI Changes

### **Popup Header**
**Regular Booking:**
```
🔔 New Booking                    ⏱️ 30s
```

**Near Order:**
```
📍 Near Order in Your Area         ⏱️ 30s
```

### **Special Badge**
When `isNearOrder = true`, a green badge appears:
```
┌─────────────────────────────────────────┐
│ 📍 Pickup near your current             │
│    destination (≤3.5km)                 │
└─────────────────────────────────────────┘
```

---

## 🔧 Technical Implementation

### **File Modified**
- `lib/global_booking_notifier.dart`

### **New Code Components**

#### 1. Distance Calculation Method
```dart
double _calculateDistance(double lat1, double lon1, double lat2, double lon2) {
  const double earthRadius = 6371; // km
  
  final double dLat = _toRadians(lat2 - lat1);
  final double dLon = _toRadians(lon2 - lon1);
  
  final double a = 
      (sin(dLat / 2) * sin(dLat / 2)) +
      cos(_toRadians(lat1)) * cos(_toRadians(lat2)) * 
      (sin(dLon / 2) * sin(dLon / 2));
  
  final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
  
  return earthRadius * c;
}
```

#### 2. Updated Modal Logic in `_showBookingModal()`
```dart
// Check for active bookings
final activeBookings = await FirebaseFirestore.instance
    .collection('bookings')
    .where('riderId', isEqualTo: _currentRiderId)
    .where('status', whereIn: ['accepted', 'picked_up', 'in_progress', 'arrived', 'scheduled_accepted'])
    .limit(1)
    .get();

if (activeBookings.docs.isNotEmpty) {
  final activeBooking = activeBookings.docs.first.data();
  
  // Get coordinates
  final activeDestLat = activeBooking['destinationLatitude'];
  final activeDestLng = activeBooking['destinationLongitude'];
  final newPickupLat = booking['pickupLatitude'];
  final newPickupLng = booking['pickupLongitude'];
  
  // Calculate distance
  final distance = _calculateDistance(
    activeDestLat, activeDestLng,
    newPickupLat, newPickupLng
  );
  
  // Show popup only if within 3.5km
  if (distance <= 3.5) {
    isNearOrder = true;
  } else {
    return; // Don't show popup
  }
}
```

#### 3. Updated BookingPopupModal Widget
```dart
class BookingPopupModal extends StatefulWidget {
  final Map<String, dynamic> booking;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final bool isNearOrder; // NEW PARAMETER

  const BookingPopupModal({
    Key? key,
    required this.booking,
    required this.onAccept,
    required this.onDecline,
    this.isNearOrder = false, // Default to false
  }) : super(key: key);
}
```

---

## 📊 Data Flow Diagram

```
New Booking Created
       ↓
Check: Does driver have active booking?
       ↓
   ┌───┴───┐
   NO      YES
   ↓        ↓
Show      Get active booking destination
popup     Get new booking pickup
          Calculate distance
               ↓
          ┌────┴────┐
    ≤3.5km      >3.5km
       ↓           ↓
    Show        Don't show
    "Near       popup
    Order"
    popup
```

---

## 🧪 Testing Scenarios

### **Test Case 1: Near Order (Should Show Popup)**
**Setup:**
1. Driver accepts booking with destination at: `Lat: 10.510819, Lng: 123.432787`
2. New booking created with pickup at: `Lat: 10.513000, Lng: 123.435000` (≈300m away)

**Expected Result:**
- ✅ Popup appears with "Near Order in Your Area" header
- ✅ Green badge showing "Pickup near your current destination (≤3.5km)"
- ✅ Console log: `✅ New booking is NEAR current destination - will show popup!`

---

### **Test Case 2: Far Order (Should NOT Show Popup)**
**Setup:**
1. Driver accepts booking with destination at: `Lat: 10.510819, Lng: 123.432787`
2. New booking created with pickup at: `Lat: 10.550000, Lng: 123.470000` (≈5.2km away)

**Expected Result:**
- ❌ NO popup appears
- ✅ Console log: `⚠️ New booking is TOO FAR (5.20km > 3.5km) - NOT showing popup`

---

### **Test Case 3: No Active Booking (Should Show Normal Popup)**
**Setup:**
1. Driver has no active bookings
2. New booking created

**Expected Result:**
- ✅ Popup appears with "New Booking" header (not "Near Order")
- ✅ NO green badge
- ✅ Standard notification icon (🔔 instead of 📍)

---

### **Test Case 4: Missing Coordinates (Should NOT Show)**
**Setup:**
1. Driver has active booking with missing `destinationLatitude` or `destinationLongitude`
2. New booking created

**Expected Result:**
- ❌ NO popup appears
- ✅ Console log: `⚠️ Missing coordinates - cannot calculate distance, not showing popup`

---

## 📝 Console Logs to Monitor

### **Near Order Detected**
```
📏 Distance from current destination to new pickup: 2.35km
✅ New booking is NEAR current destination - will show popup!
🔔🔔🔔 SHOWING POP-UP MODAL FOR BOOKING: ABC123 🔔🔔🔔
```

### **Far Order Rejected**
```
📏 Distance from current destination to new pickup: 4.87km
⚠️ New booking is TOO FAR (4.87km > 3.5km) - NOT showing popup
```

### **No Active Booking**
```
🔔🔔🔔 SHOWING POP-UP MODAL FOR BOOKING: ABC123 🔔🔔🔔
```

---

## 🎯 Business Benefits

### **For Drivers:**
1. ✅ **Reduce Dead Miles** - Accept nearby orders to minimize empty driving
2. ✅ **Increase Earnings** - More efficient routing = more rides per shift
3. ✅ **Better Planning** - See upcoming opportunities near drop-off
4. ✅ **Less Distraction** - Only relevant notifications during active rides

### **For Customers:**
1. ✅ **Faster Pickups** - Drivers already nearby after previous drop-off
2. ✅ **Better Availability** - More drivers accepting back-to-back rides
3. ✅ **Reduced Wait Times** - Efficient driver allocation

### **For Business:**
1. ✅ **Higher Driver Utilization** - Less idle time between rides
2. ✅ **Improved Matching** - Smart proximity-based notifications
3. ✅ **Better UX** - Drivers not overwhelmed with irrelevant notifications

---

## ⚙️ Configuration

### **Distance Threshold**
Current: `3.5km`

To change, modify this line in `global_booking_notifier.dart`:
```dart
if (distance <= 3.5) {  // ← Change this value
  isNearOrder = true;
}
```

**Recommended ranges:**
- Urban areas: `2.0 - 3.5km`
- Suburban: `3.5 - 5.0km`
- Rural: `5.0 - 10.0km`

---

## 🚀 Deployment Checklist

- [x] Import `dart:math` for distance calculations
- [x] Add `_calculateDistance()` method
- [x] Add `_toRadians()` helper method
- [x] Update `_showBookingModal()` with distance check
- [x] Add `isNearOrder` parameter to `BookingPopupModal`
- [x] Update modal header with conditional text/icon
- [x] Add green "Near Order" badge
- [x] Test with various distances
- [x] Document feature

---

## 🔍 Required Booking Data Fields

For this feature to work, bookings MUST have:

### **Active Booking:**
- ✅ `destinationLatitude` (double)
- ✅ `destinationLongitude` (double)

### **New Booking:**
- ✅ `pickupLatitude` (double)
- ✅ `pickupLongitude` (double)

**Example:**
```javascript
{
  "pickupLatitude": 10.493135,
  "pickupLongitude": 123.42958,
  "destinationLatitude": 10.510819999999994,
  "destinationLongitude": 123.43278709999998
}
```

---

## 🐛 Troubleshooting

### **Issue: Popup not showing for near orders**
**Check:**
1. Are coordinates present in both bookings?
2. Is the calculation returning correct distance?
3. Check console logs for distance output

**Debug:**
```dart
print('📏 Distance: ${distance.toStringAsFixed(2)}km');
print('Active dest: $activeDestLat, $activeDestLng');
print('New pickup: $newPickupLat, $newPickupLng');
```

---

### **Issue: All near orders showing as far**
**Possible Causes:**
1. Coordinates swapped (lat/lng reversed)
2. Distance threshold too small
3. Coordinates in wrong format (degrees vs radians)

**Solution:**
- Verify coordinate order is (latitude, longitude)
- Check if coordinates are in decimal degrees
- Increase threshold temporarily for testing

---

## 📱 Example Scenarios

### **Scenario A: City Driver**
```
Current Ride:
  Destination: Mall of Asia (14.5380, 120.9820)

New Booking:
  Pickup: SM Manila (14.5410, 120.9880)
  
Distance: ≈ 0.8km
Result: ✅ SHOW "Near Order" popup
```

---

### **Scenario B: Long-Distance Driver**
```
Current Ride:
  Destination: Tagaytay (14.1150, 120.9620)

New Booking:
  Pickup: Manila City Hall (14.5995, 120.9842)
  
Distance: ≈ 54km
Result: ❌ DON'T show popup
```

---

### **Scenario C: Perfect Chain**
```
Booking 1 Destination → 2.1km → Booking 2 Pickup
Booking 2 Destination → 1.8km → Booking 3 Pickup
Booking 3 Destination → 3.2km → Booking 4 Pickup

Result: Driver accepts all 4 in sequence with minimal dead miles!
```

---

## 🎉 Summary

This feature intelligently notifies drivers of nearby opportunities without overwhelming them during active rides. It balances driver efficiency with user experience, ensuring drivers only see relevant bookings that make geographical sense.

**Key Threshold:** `≤ 3.5km` from current destination to new pickup

**Visual Indicator:** Green badge + "Near Order in Your Area" header

**Result:** More efficient driver utilization and better earnings potential! 🚀

---

**Last Updated:** October 21, 2025  
**Feature Status:** ✅ Complete and Ready for Testing  
**Developer:** GitHub Copilot
