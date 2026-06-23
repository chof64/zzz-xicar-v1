# 🧪 Testing Guide: Order Acceptance Notifications

## ✅ Pre-Testing Checklist

1. ✅ Cloud Function `notifyUserOrderAccepted` deployed
2. ✅ User app has FCM token saved to Firestore
3. ✅ Firebase Cloud Messaging enabled
4. ✅ App has notification permissions

---

## 🔬 Test 1: Manual Firestore Update (Easiest)

### **Purpose:** Test notification without driver app

### **Steps:**

1. **Create a booking from user app**
   - Open user app
   - Set pickup and destination
   - Book a ride
   - Note the booking ID from Firestore Console

2. **Open Firebase Console**
   - Go to: https://console.firebase.google.com/project/xicarv2/firestore
   - Navigate to: `bookings` collection
   - Find your booking document

3. **Check current values:**
   ```
   riderId: null
   riderName: null
   acceptedAt: null
   status: "pending"
   userFcmToken: "cnxuSFbGTq240oF8XvCyqX..." (should exist)
   ```

4. **Update the document with these fields:**
   ```
   Click "Edit" on the document
   
   Add/Update these fields:
   - riderId: "test_driver_123" (string)
   - riderName: "Test Driver" (string)
   - riderCarModel: "Toyota Vios" (string)
   - riderPlateNumber: "TEST 123" (string)
   - riderRating: 4.8 (number)
   - acceptedAt: [Click "Add field" → Select "timestamp" → Click "Now"]
   - status: "accepted" (string)
   
   Click "Update"
   ```

5. **Expected Results (within 1-2 seconds):**
   - ✅ Notification appears on user's phone
   - ✅ Title: "🎉 Your Order Has Been Accepted!"
   - ✅ Body: "Test Driver has accepted your ride! They're driving a Toyota Vios (TEST 123). Get ready for pickup!"
   - ✅ Notification sound plays
   - ✅ Phone vibrates

6. **Check User App:**
   - If app is open on booking flow screen → "Rider Found" modal appears
   - If app is on booking history → Status changes to "Driver Assigned" (Blue)
   - Tap booking → Opens live tracking map

7. **Check Firebase Logs:**
   - Open: https://console.firebase.google.com/project/xicarv2/functions/logs
   - Look for: `Driver accepted booking {bookingId}`
   - Look for: `Order accepted notification sent to user for booking {bookingId}`

---

## 🔬 Test 2: With Real Driver App

### **Purpose:** Test full end-to-end flow

### **Steps:**

1. **User creates booking**
   - Open user app
   - Create a "Now" booking
   - Wait on booking flow screen (searching for driver)

2. **Driver accepts booking**
   - Open driver app
   - See the new booking notification
   - Accept the booking

3. **Expected Results:**
   - ✅ User receives push notification (even if app is closed)
   - ✅ Notification shows driver's actual name and car info
   - ✅ User app shows "Rider Found" modal
   - ✅ Map updates to show driver location

---

## 🔬 Test 3: App States

### **Test 3A: App in Foreground**

1. Create booking
2. Stay on booking flow screen
3. Update Firestore (or have driver accept)
4. **Expected:**
   - Local notification appears at top of screen
   - "Rider Found" modal appears
   - Can dismiss notification and continue

### **Test 3B: App in Background**

1. Create booking
2. Press home button (app goes to background)
3. Update Firestore (or have driver accept)
4. **Expected:**
   - Push notification appears in notification shade
   - Notification has sound and vibration
   - Tap notification → App opens to booking

### **Test 3C: App Completely Closed**

1. Create booking
2. Close app completely (swipe away from recent apps)
3. Update Firestore (or have driver accept)
4. **Expected:**
   - Push notification appears on lock screen
   - Notification wakes up screen (if phone is locked)
   - Tap notification → App opens

---

## 🔬 Test 4: Booking History Status Display

### **Test different statuses:**

1. **Create booking** → Status: `pending`
   - Booking history shows: "Pending" (🟠 Orange)

2. **Driver accepts** → Status: `accepted`
   - Booking history shows: "Driver Assigned" (🔵 Blue)

3. **Driver picks up user** → Status: `picked_up`
   - Booking history shows: "Live - Picked Up" (🔵 Blue)
   - **THIS WAS THE BUG - NOW FIXED!**

4. **Driver on the way** → Status: `on_the_way`
   - Booking history shows: "Live - On The Way" (🔵 Blue)

5. **Trip completes** → Status: `completed`
   - Booking history shows: "Completed" (🟢 Green)

### **Test filter:**

1. Go to Booking History
2. Select "On Progress" filter
3. **Should show bookings with statuses:**
   - `accepted`
   - `picked_up`
   - `on_the_way`
   - `started`
   - `on-going`

---

## 🔬 Test 5: Notification Channel

### **Android only:**

1. Receive notification
2. Long-press the notification
3. Tap "Settings" or info icon (ⓘ)
4. **Expected:**
   - Channel name: "Booking Updates"
   - Importance: High
   - Sound: Enabled
   - Vibration: Enabled

---

## 🐛 Troubleshooting

### **❌ No notification received**

**Check:**
1. User has FCM token in Firestore?
   - Go to: `bookings/{bookingId}`
   - Check: `userFcmToken` field exists and is not empty

2. Cloud Function executed?
   - Go to: Firebase Console → Functions → Logs
   - Search for: booking ID
   - Look for errors

3. App has notification permission?
   - Android: Settings → Apps → Xicar → Permissions → Notifications
   - Should be "Allowed"

4. FCM token is valid?
   - Token might expire - have user logout and login again

### **❌ Notification received but no driver info**

**Check:**
1. Firestore has driver data?
   - `riderName` should not be null
   - `riderCarModel` should not be null
   - `riderPlateNumber` should not be null

2. Cloud Function logs?
   - Check if there are any warnings about missing data

### **❌ Status still shows "Unknown"**

**Check:**
1. App updated?
   - Hot reload the app: `r` in terminal
   - Or hot restart: `R` in terminal
   - Or rebuild: Stop and run again

2. Status value correct?
   - Open booking document in Firestore
   - Check `status` field
   - Should be one of: `pending`, `accepted`, `picked_up`, `on_the_way`, `started`, `on-going`, `completed`, `cancelled`

### **❌ "Rider Found" modal doesn't appear**

**Check:**
1. Booking listener active?
   - User should be on booking flow screen
   - Screen listens to Firestore changes

2. Firestore fields correct?
   - `acceptedAt` should not be null
   - `riderId` should not be null

---

## 📊 Success Criteria

✅ **Notification:**
- Appears within 2 seconds of driver accepting
- Contains correct driver name and car info
- Works in all app states (foreground, background, closed)
- Has sound and vibration

✅ **Booking History:**
- No more "Unknown" status for `picked_up`
- Shows "Live - Picked Up" with blue color
- Can tap to open live map
- Filter works correctly

✅ **Cloud Function:**
- Executes without errors
- Logs success message
- Handles missing FCM tokens gracefully

---

## 🔥 Quick Test Commands

### **View Cloud Function Logs:**
```bash
firebase functions:log --only notifyUserOrderAccepted
```

### **Test FCM token:**
```bash
# In Firebase Console
# Functions → sendTestNotification → Run
# Body: {"fcmToken": "YOUR_TOKEN_HERE"}
```

### **Check Firestore:**
```bash
# Open browser
https://console.firebase.google.com/project/xicarv2/firestore/data/bookings
```

---

## 📝 Test Report Template

```
Date: __________
Tester: __________

[ ] Test 1: Manual Firestore Update
    [ ] Notification received
    [ ] Correct driver info shown
    [ ] Sound/vibration worked

[ ] Test 2: Real Driver App
    [ ] End-to-end flow worked
    [ ] Real-time updates working

[ ] Test 3A: Foreground State
    [ ] Local notification appeared
    [ ] Modal appeared

[ ] Test 3B: Background State
    [ ] Push notification appeared
    [ ] Can tap to open app

[ ] Test 3C: Closed State
    [ ] Push notification appeared
    [ ] App opened from notification

[ ] Test 4: Booking History
    [ ] "picked_up" shows as "Live - Picked Up"
    [ ] Blue color displayed
    [ ] Filter includes picked_up status

[ ] Test 5: Notification Channel
    [ ] Channel name correct
    [ ] High importance set

Issues Found:
___________________________________
___________________________________

Overall Result: [ ] PASS  [ ] FAIL
```

---

**Ready to test!** 🚀
