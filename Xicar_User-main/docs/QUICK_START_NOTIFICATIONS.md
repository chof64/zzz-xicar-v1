# Quick Start: Scheduled Booking Notifications

## What's Done ✅

1. **Modal fixed** - Confirmation modal is now compact with visible handle bar
2. **Flow updated** - "Later" bookings show thank you modal, "Now" goes to rider search
3. **Functions ready** - Cloud Functions code written and initialized
4. **Backend ready** - BookingService includes notification fields

## What You Need to Do (5 Steps)

### Step 1: Add Packages (2 minutes)

Add to `pubspec.yaml`:
```yaml
dependencies:
  firebase_messaging: ^14.7.10
  flutter_local_notifications: ^17.0.0
```

Run:
```bash
flutter pub get
```

### Step 2: Update AndroidManifest.xml (2 minutes)

File: `android/app/src/main/AndroidManifest.xml`

Add inside `<application>` tag:
```xml
<meta-data
    android:name="com.google.firebase.messaging.default_notification_channel_id"
    android:value="scheduled_bookings" />
```

### Step 3: Update main.dart (5 minutes)

Copy the complete FCM initialization code from `NOTIFICATION_SETUP.md` (lines 32-195) and add to your `lib/main.dart`.

Key additions:
- Import `firebase_messaging` and `flutter_local_notifications`
- Add background message handler function
- Update `main()` to initialize FCM
- Add helper functions for notifications

### Step 4: Deploy Cloud Functions (3 minutes)

```bash
# Login to Firebase (if not already)
firebase login

# Deploy functions
firebase deploy --only functions

# Check if deployed successfully
firebase functions:list
```

You should see:
- `checkScheduledBookings` (scheduled)
- `testScheduledBookings` (https)

### Step 5: Test! (30+ minutes)

1. Run app: `flutter run`
2. Create "Later" booking with time 30-35 minutes from now
3. Verify thank you modal appears
4. Check Firestore: booking should have `status: 'scheduled'`
5. Wait... ⏰
6. At 30 minutes before time: 📱 Notification should appear!
7. Check Firestore: booking should update to `status: 'pending'`

## Quick Test Commands

```bash
# View Cloud Function logs
firebase functions:log --only checkScheduledBookings

# Manually trigger check (for testing)
curl https://us-central1-xicarv2.cloudfunctions.net/testScheduledBookings

# Run Flutter app
flutter run

# Check Firebase console
# https://console.firebase.google.com/project/xicarv2/functions
```

## Troubleshooting

**No FCM token in Firestore?**
- Check logs for "FCM Token: xxx"
- Make sure user is logged in when app starts
- Verify notification permission was granted

**Function not running?**
- Check Firebase Console > Functions tab
- Verify billing is enabled (Cloud Scheduler needs Blaze plan)
- Check function logs: `firebase functions:log`

**No notification received?**
- Verify FCM token exists in booking document
- Check if booking has correct scheduled time
- Ensure `notificationSent` is false
- Check device notification settings

**Notification sent but status not updated?**
- Check function logs for errors
- Verify Firestore rules allow function to write
- Check if booking document path is correct

## Cost

**Free Tier:**
- Won't work (Cloud Scheduler requires paid plan)

**Blaze Plan (Pay as you go):**
- First 2M function invocations/month: FREE
- Running every minute = ~43,800 invocations/day
- Still well within free tier!
- **Estimated cost: $1-3/month** for moderate usage

## Files Modified

- ✅ `lib/main.dart` - Modal size reduced, scheduled booking flow added
- ✅ `lib/services/booking_service.dart` - FCM fields added
- ✅ `functions/index.js` - Notification functions created
- ✅ `firebase.json` - Functions configuration
- ✅ `.firebaserc` - Project linked

## Files You Need to Modify

- ⏳ `pubspec.yaml` - Add FCM packages
- ⏳ `android/app/src/main/AndroidManifest.xml` - Add notification channel
- ⏳ `lib/main.dart` - Add FCM initialization (see NOTIFICATION_SETUP.md)

## Next Actions

1. **Now**: Add packages and update manifest
2. **Then**: Copy FCM code to main.dart
3. **Deploy**: `firebase deploy --only functions`
4. **Test**: Create scheduled booking and wait for notification
5. **Monitor**: Check Firebase Console for function execution

## Full Documentation

See these files for complete details:
- `NOTIFICATION_SETUP.md` - Complete FCM setup guide
- `IMPLEMENTATION_SUMMARY.md` - Full implementation details
- `functions/index.js` - Cloud Functions source code

---

**Ready to go?** Follow steps 1-5 above, and you'll have scheduled booking notifications working! 🚀

**Questions?** Check `NOTIFICATION_SETUP.md` for detailed explanations.

**Testing later?** That's fine! The modal fixes are already done and working. The notification system is ready to deploy whenever you want.
