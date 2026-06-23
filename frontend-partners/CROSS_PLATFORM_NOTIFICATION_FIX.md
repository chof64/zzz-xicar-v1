# Cross-Platform Notification Bug Fix

## 🐛 Problem
When a user books from iOS app, drivers on Android don't receive push notifications (and vice versa).

## 🔍 Root Cause Analysis

The Cloud Function `notifyDriversNewBooking` **IS working correctly** and sends to both iOS and Android. The issue is likely one of these:

### Possible Causes:

1. **FCM Token Not Updated**
   - Driver's device FCM token might not be saved to Firestore
   - Token might be expired/invalid

2. **Driver Status**
   - Driver must have `isOnline: true` AND `status: "approved"`
   - Check if these are set correctly

3. **Location Missing**
   - Cloud Function filters by distance (3.5km radius)
   - If driver has no location data, they won't get notified

4. **APNs Certificate Issues (iOS)**
   - iOS requires APNs certificates configured in Firebase
   - Android only needs google-services.json

## ✅ Diagnostic Steps

### Step 1: Check Firebase Cloud Messaging Setup

**For Android:**
1. Go to: https://console.firebase.google.com/project/xicarv2/settings/cloudmessaging
2. Verify **Server Key** exists
3. Verify `google-services.json` is in `android/app/`

**For iOS:**
1. Go to: https://console.firebase.google.com/project/xicarv2/settings/cloudmessaging
2. Click **Apple app configuration**
3. Verify **APNs Authentication Key** or **APNs Certificate** is uploaded
4. If missing, you need to:
   - Go to Apple Developer Portal
   - Create APNs Key or Certificate
   - Upload to Firebase

### Step 2: Check Driver's Firestore Document

1. Go to Firebase Console → Firestore
2. Open `riders` collection
3. Find the Android driver's document
4. Verify these fields exist:
   ```
   fcmToken: "..." (long string starting with something like "f3hR...")
   isOnline: true
   status: "approved"
   location: {
     latitude: (number)
     longitude: (number)
   }
   ```

### Step 3: Check Cloud Function Logs

1. Go to: https://console.firebase.google.com/project/xicarv2/functions
2. Click on `notifyDriversNewBooking`
3. Click **Logs** tab
4. Create a test booking from iOS
5. Check logs for:
   - ✅ "Found X online driver(s) to check"
   - ✅ "Driver [ID] is within radius - SENDING NOTIFICATION"
   - ✅ "Notification sent to driver [ID]"
   - ❌ Any error messages

### Step 4: Test FCM Token Manually

Create a test to verify the driver's FCM token works:

1. Get driver's FCM token from Firestore
2. Use Firebase Console to send test notification:
   - Go to: https://console.firebase.google.com/project/xicarv2/notification
   - Click **Send your first message**
   - Title: "Test"
   - Body: "Testing notification"
   - Click **Send test message**
   - Paste driver's FCM token
   - Click **Test**

If this works, the token is valid. If not, the app needs to regenerate it.

## 🔧 Fix: Force FCM Token Refresh

Add this code to ensure FCM token is always fresh when driver goes online:

**File**: `lib/home_page.dart`

Find the `_setDriverOnline` function and add FCM token refresh:

```dart
Future<void> _setDriverOnline() async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // 🔥 REFRESH FCM TOKEN EVERY TIME DRIVER GOES ONLINE
    await FirebaseMessaging.instance.deleteToken(); // Delete old token
    final newFcmToken = await FirebaseMessaging.instance.getToken(); // Get fresh token
    
    print('🔔 New FCM Token: $newFcmToken');

    await FirebaseFirestore.instance
        .collection('riders')
        .doc(user.uid)
        .update({
      'isOnline': true,
      'fcmToken': newFcmToken,  // Update with fresh token
      'tokenUpdatedAt': FieldValue.serverTimestamp(),
      'lastOnlineAt': FieldValue.serverTimestamp(),
    });

    setState(() {
      isOnline = true;
    });
    
    print('✅ Driver set online with fresh FCM token');
  } catch (e) {
    print('❌ Error setting driver online: $e');
  }
}
```

## 🚨 Common Issues & Solutions

### Issue 1: iOS Not Receiving Notifications

**Solution**: Upload APNs Certificate/Key to Firebase

1. Go to Apple Developer Portal: https://developer.apple.com/account/
2. Go to **Certificates, Identifiers & Profiles**
3. Click **Keys** → **+** (Create new key)
4. Name: "Xicar APNs Key"
5. Check **Apple Push Notifications service (APNs)**
6. Click **Continue** → **Register**
7. **Download** the `.p8` file
8. Note the **Key ID** and **Team ID**
9. Go to Firebase Console → Project Settings → Cloud Messaging
10. Upload the key with Team ID and Key ID

### Issue 2: Android Not Receiving Notifications

**Solution**: Verify `google-services.json` is correct

1. Check file exists: `android/app/google-services.json`
2. Verify it matches your Firebase project
3. If wrong, download fresh one from Firebase Console
4. Rebuild app: `flutter clean && flutter run`

### Issue 3: Notifications Work Sometimes But Not Always

**Solution**: Drivers outside 3.5km radius won't get notified

The Cloud Function only notifies drivers within **3.5km** of pickup location.

To change this:
1. Go to Firestore → `riderBookingSettings` → `RiderSettings`
2. Update field: `pickupRadiusKm: 10` (or whatever you want)
3. Cloud Function will use new radius

### Issue 4: Driver Shows Online But Gets No Notifications

**Solution**: Check driver's location is being updated

The driver app must update location to Firestore:

```dart
// This should run periodically when driver is online
await FirebaseFirestore.instance
    .collection('riders')
    .doc(userId)
    .update({
  'location': {
    'latitude': currentLat,
    'longitude': currentLng,
    'city': currentCity,
  },
  'locationUpdatedAt': FieldValue.serverTimestamp(),
});
```

## ✅ Quick Test Checklist

Test this scenario:

1. **Setup**:
   - Driver on Android phone goes online
   - Driver on iOS phone (if available) goes online
   - Both drivers in same area (within 3.5km)

2. **Test**:
   - User books ride from iOS user app
   - **Expected**: Both Android and iOS drivers get notification
   
3. **Verify**:
   - Check Cloud Function logs
   - Check both driver phones
   - If only one receives: FCM token issue on the other

4. **Test Reverse**:
   - User books ride from Android user app
   - **Expected**: Both drivers get notification

## 📊 Monitoring

Check these regularly:

1. **Cloud Function Logs**:
   ```
   Go to: Firebase Console → Functions → Logs
   Look for: "✅ Notification sent to driver"
   ```

2. **Firestore Data**:
   ```
   Collection: riders
   Check: fcmToken, isOnline, status, location
   ```

3. **FCM Console**:
   ```
   Go to: Firebase Console → Cloud Messaging
   Check: Recent messages sent
   ```

---

**Summary**: The Cloud Function code is correct and supports both iOS/Android. The issue is likely:
- APNs not configured for iOS
- FCM tokens not being saved/updated properly
- Driver location missing or too far away

Follow the diagnostic steps above to identify which specific issue you're facing! 🎯
