# 🔔 Complete Notification System Overview

## 📱 All Notification Types in Xicar User App

### **1. Order Acceptance Notification** ✨ NEW!
**Trigger:** Driver accepts user's booking  
**When:** Immediately when driver taps "Accept"  
**Works:** Even if app is closed  
**Channel:** `booking_updates`  
**Function:** `notifyUserOrderAccepted`

**Example:**
```
🎉 Your Order Has Been Accepted!
Rickciel has accepted your ride! They're 
driving a Minivan (vajajw). Get ready for pickup!
```

---

### **2. New Ride Available (Driver Notification)**
**Trigger:** User creates a booking  
**When:** Immediately when user confirms booking  
**Target:** All online drivers  
**Channel:** `booking_channel`  
**Function:** `notifyDriversNewBooking`

**Example:**
```
🚗 New Ride Available!
A new order is available! Hurry up and take it 
before others do!
From: Lapu-Lapu
To: Palmera Homes Road, Mandaue
Fare: ₱178.00
```

---

### **3. Scheduled Booking - 30 Min Reminder**
**Trigger:** Scheduled booking is 30 minutes away  
**When:** Runs every minute, checks upcoming rides  
**Target:** Users with scheduled bookings  
**Channel:** `scheduled_bookings`  
**Function:** `checkScheduledBookings`

**Example:**
```
🚗 Your Ride is Coming Up!
Your scheduled ride to Palmera Homes Road is in 
30 minutes. We're finding a driver for you.
```

---

### **4. Scheduled Booking - Ride Ready**
**Trigger:** Scheduled time has arrived  
**When:** Runs every minute, checks current time  
**Target:** Users whose scheduled ride time is now  
**Channel:** `scheduled_bookings`  
**Function:** `notifyRideReady`

**Example:**
```
🚕 Your Ride is Ready!
Your scheduled ride to Palmera Homes Road is ready! 
We're finding a driver for you now.
```

---

### **5. Driver Scheduled Ride Reminders**
**Trigger:** Multiple intervals before scheduled ride  
**When:** 35, 15, 5, and 1 minute before ride time  
**Target:** Drivers assigned to scheduled bookings  
**Channel:** `rider_scheduled`  
**Function:** `notifyRidersScheduledBookings`

**Example (15 min):**
```
🚗 Scheduled Ride Reminder
Your scheduled ride to Palmera Homes Road starts 
in 15 minutes. Please be ready to pick up the passenger.
```

---

## 🔥 Notification Flow Diagram

### **"Now" Booking Flow:**

```
User Creates Booking
        ↓
   Status: pending
        ↓
[Cloud Function] notifyDriversNewBooking
        ↓
   All Online Drivers Get Notification
        ↓
   Driver Accepts Booking
        ↓
   Status: accepted
   riderId: driver_123
   acceptedAt: timestamp
        ↓
[Cloud Function] notifyUserOrderAccepted ← NEW!
        ↓
   User Gets Notification
        ↓
   "Rider Found" Modal Appears
        ↓
   Driver Picks Up User
        ↓
   Status: picked_up ← NOW SHOWS "Live - Picked Up"
        ↓
   Status: on_the_way
        ↓
   Status: completed
```

---

### **"Later" (Scheduled) Booking Flow:**

```
User Creates Scheduled Booking
        ↓
   Status: scheduled
   scheduledDateTime: future time
        ↓
[30 minutes before]
[Cloud Function] checkScheduledBookings
        ↓
   User Gets Notification
   Status: pending
        ↓
[At scheduled time]
[Cloud Function] notifyRideReady
        ↓
   User Gets "Ride Ready" Notification
        ↓
   Drivers can now see booking
        ↓
   Driver Accepts
        ↓
   Status: scheduled_accepted
        ↓
[35/15/5/1 min before]
[Cloud Function] notifyRidersScheduledBookings
        ↓
   Driver Gets Reminders
        ↓
   Driver Starts Trip
        ↓
   Status: started → picked_up → completed
```

---

## 📊 Status Transitions & Notifications

| From Status | To Status | Notification Sent | Recipient |
|-------------|-----------|-------------------|-----------|
| `null` | `pending` | "New Ride Available" | All Online Drivers |
| `pending` | `accepted` | **"Order Accepted"** ✨ | **User** |
| `accepted` | `picked_up` | *(none yet)* | - |
| `picked_up` | `on_the_way` | *(none yet)* | - |
| `on_the_way` | `completed` | *(none yet)* | - |
| `scheduled` | `pending` | "Ride Coming Up" | User |
| `pending` | `pending` | "Ride Ready" | User |
| `scheduled` | `scheduled_accepted` | *(none)* | - |
| `scheduled_accepted` | - | "Reminders" (4x) | Driver |

---

## 🎯 Cloud Functions Summary

### **Functions Deployed:**

1. ✅ `notifyDriversNewBooking` - Alerts drivers about new bookings
2. ✅ `checkScheduledBookings` - Sends 30-min reminders for scheduled rides
3. ✅ `notifyRideReady` - Alerts when scheduled ride time arrives
4. ✅ `notifyRidersScheduledBookings` - Sends 4 reminders to drivers
5. ✅ `notifyUserOrderAccepted` - **NEW!** Alerts user when driver accepts
6. ✅ `sendTestNotification` - Testing utility function

### **Function Triggers:**

| Function | Trigger Type | Schedule/Event |
|----------|--------------|----------------|
| `notifyDriversNewBooking` | Firestore | Document created in `bookings` |
| `notifyUserOrderAccepted` | Firestore | Document updated in `bookings` |
| `checkScheduledBookings` | Scheduled | Every 1 minute |
| `notifyRideReady` | Scheduled | Every 1 minute |
| `notifyRidersScheduledBookings` | Scheduled | Every 1 minute |
| `sendTestNotification` | HTTP | Manual call |

---

## 🔔 Notification Channels (Android)

### **booking_updates** ✨ NEW!
- **Purpose:** Real-time booking status updates
- **Importance:** High
- **Sound:** Default
- **Vibration:** Enabled
- **Examples:** 
  - Order accepted by driver
  - Driver arriving soon
  - Trip started

### **booking_channel**
- **Purpose:** New ride requests for drivers
- **Importance:** High
- **Sound:** Default
- **Vibration:** Enabled
- **Examples:** 
  - New booking available

### **scheduled_bookings**
- **Purpose:** Scheduled ride reminders
- **Importance:** High
- **Sound:** Default
- **Vibration:** Default
- **Examples:** 
  - 30-min reminder
  - Ride ready now

### **rider_scheduled**
- **Purpose:** Driver reminders for scheduled rides
- **Importance:** High (for 15/5/1 min), Default (for 35 min)
- **Sound:** Default
- **Vibration:** Default
- **Examples:** 
  - 35/15/5/1 minute reminders

---

## 🚀 Future Notification Enhancements

### **Potential New Notifications:**

1. **Driver Arriving Soon**
   - Trigger: Driver is 1-2 minutes away
   - Benefit: User prepares to go outside

2. **Trip Started**
   - Trigger: Status changes to `started`
   - Benefit: User knows they're on the way

3. **Trip Completed**
   - Trigger: Status changes to `completed`
   - Benefit: Prompt for rating

4. **Payment Reminder**
   - Trigger: Completed trip with unpaid status
   - Benefit: Remind user to pay

5. **Driver Message**
   - Trigger: Driver sends in-app message
   - Benefit: Communication without calling

6. **Booking Cancelled**
   - Trigger: Driver cancels booking
   - Benefit: User knows to book again

---

## 📱 App State Handling

### **Foreground (App Open):**
- Notification appears as overlay at top
- Local notification plugin used
- Immediate UI updates via Firestore listeners
- Modal/dialog can appear automatically

### **Background (App Minimized):**
- Push notification in notification shade
- Sound and vibration play
- Tap notification → App opens to last screen
- Badge count can increase (future)

### **Terminated (App Closed):**
- Push notification on lock screen
- Can wake up screen
- Tap notification → App launches
- Can navigate to specific screen (future)

---

## 🔐 Security & Privacy

### **FCM Tokens:**
- Stored in user/driver Firestore documents
- Updated on token refresh
- Used only for that specific user/driver
- Never shared with other users

### **Notification Data:**
- Only booking-related info sent
- No sensitive personal data in payload
- Driver info only sent to booking owner
- User info only sent to assigned driver

### **Cloud Functions:**
- Run in secure Firebase environment
- Admin SDK has full Firestore access
- Validated trigger conditions prevent spam
- Error handling prevents infinite loops

---

## 📊 Monitoring & Debugging

### **View Function Logs:**
```bash
# All functions
firebase functions:log

# Specific function
firebase functions:log --only notifyUserOrderAccepted

# Live tail
firebase functions:log --only notifyUserOrderAccepted --tail
```

### **Firebase Console:**
- Functions → Logs tab
- Filter by function name
- View execution time and errors
- Check invocation count

### **Test Notification:**
```bash
# Using HTTP function
curl -X POST https://us-central1-xicarv2.cloudfunctions.net/sendTestNotification \
  -H "Content-Type: application/json" \
  -d '{"fcmToken":"YOUR_TOKEN","title":"Test","body":"Testing!"}'
```

---

## ✅ Checklist for New Notifications

When adding a new notification type:

- [ ] Define trigger condition clearly
- [ ] Choose appropriate channel
- [ ] Write Cloud Function
- [ ] Add notification handler in app
- [ ] Test in all app states
- [ ] Add to this documentation
- [ ] Deploy function
- [ ] Monitor logs for errors
- [ ] Get user feedback

---

**Status:** ✅ **ALL SYSTEMS OPERATIONAL**  
**Last Updated:** October 8, 2025  
**Active Functions:** 6  
**Notification Types:** 5  
**Latest Addition:** Order Acceptance Notification 🎉
