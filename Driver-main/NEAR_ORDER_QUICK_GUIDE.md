# Quick Reference: Near Order Feature

## 🎯 What Changed?

### **Before:**
- Driver with active booking = **NO popups at all** for new bookings

### **After:**
- Driver with active booking = **Shows popup ONLY if new booking pickup is ≤3.5km from current destination**

---

## 🖼️ Visual Comparison

### **Regular Booking Popup**
```
┌─────────────────────────────────────────┐
│ 🔔 New Booking              ⏱️ 30s     │
├─────────────────────────────────────────┤
│  👤  [Photo]  Customer Name             │
│               📱 +639075916275          │
├─────────────────────────────────────────┤
│ 💵 Estimated Fare      ₱93.00 • 2km    │
├─────────────────────────────────────────┤
│ 📍 Pickup: Location A                   │
│ 📍 Destination: Location B              │
├─────────────────────────────────────────┤
│ [PREVIEW] [DECLINE] [ACCEPT]            │
└─────────────────────────────────────────┘
```

### **Near Order Popup** (NEW!)
```
┌─────────────────────────────────────────┐
│ 📍 Near Order in Your Area  ⏱️ 30s     │
├─────────────────────────────────────────┤
│ ┌─────────────────────────────────────┐ │
│ │ 📍 Pickup near your current         │ │
│ │    destination (≤3.5km)             │ │
│ └─────────────────────────────────────┘ │
│                                         │
│  👤  [Photo]  Customer Name             │
│               📱 +639075916275          │
├─────────────────────────────────────────┤
│ 💵 Estimated Fare      ₱93.00 • 2km    │
├─────────────────────────────────────────┤
│ 📍 Pickup: Location C                   │
│ 📍 Destination: Location D              │
├─────────────────────────────────────────┤
│ [PREVIEW] [DECLINE] [ACCEPT]            │
└─────────────────────────────────────────┘
```

---

## 🔄 Logic Flow

```
New Booking Arrives
       ↓
Is driver busy? → NO → Show normal popup
       ↓ YES
Calculate distance from 
current destination to new pickup
       ↓
   ≤3.5km? → YES → Show "Near Order" popup
       ↓ NO
   Don't show popup
```

---

## 🧮 Distance Examples

| Current Destination → New Pickup | Distance | Result |
|----------------------------------|----------|--------|
| Mall A → Mall B (same complex) | 0.4km | ✅ SHOW |
| Downtown → Uptown | 2.8km | ✅ SHOW |
| City Center → Suburbs | 3.5km | ✅ SHOW |
| North → South side of city | 4.2km | ❌ HIDE |
| City A → City B | 12km | ❌ HIDE |

---

## 📋 Quick Test

### **Test 1: Near Order**
1. Accept any booking
2. Create new booking with pickup ≤3.5km from your current destination
3. **Expected:** See "Near Order in Your Area" popup with green badge

### **Test 2: Far Order**
1. Accept any booking
2. Create new booking with pickup >3.5km from your current destination
3. **Expected:** No popup appears at all

### **Test 3: No Active Booking**
1. Don't accept any booking (or complete all bookings)
2. Create new booking
3. **Expected:** See regular "New Booking" popup (no green badge)

---

## 🎨 Color Coding

| Element | Regular Booking | Near Order |
|---------|----------------|------------|
| Header Icon | 🔔 Amber | 📍 Light Green |
| Header Text | "New Booking" | "Near Order in Your Area" |
| Special Badge | None | Green gradient with location icon |
| Urgency | Standard | **High** (nearby opportunity!) |

---

## 💡 Pro Tips

### **For Drivers:**
- ✅ Accept near orders for back-to-back rides
- ✅ Plan your route to high-demand areas
- ✅ Reduce empty miles between pickups

### **For Admins:**
- Adjust threshold based on city size
- Monitor acceptance rates for near orders
- Track driver efficiency improvements

---

## 🔧 Configuration

**File:** `lib/global_booking_notifier.dart`  
**Line:** ~285

```dart
if (distance <= 3.5) {  // ← Adjust this threshold
  isNearOrder = true;
}
```

**Recommended Settings:**
- **Dense Urban:** 2.0 - 3.0km
- **Standard City:** 3.5 - 4.5km (default: 3.5km)
- **Suburban:** 5.0 - 7.0km
- **Rural:** 8.0 - 10.0km

---

## ✅ Feature Complete!

**Status:** 🟢 Fully Implemented  
**Testing:** Ready  
**Documentation:** Complete  
**Date:** October 21, 2025

---

**Any questions?** Check `NEAR_ORDER_FEATURE.md` for full technical details!
