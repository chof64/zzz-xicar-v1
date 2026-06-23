# Firebase Cloud Messaging & Cloud Functions Setup

## Overview
This document explains how to set up push notifications for scheduled bookings using Firebase Cloud Messaging (FCM) and Cloud Functions.

## What's Already Done ✅

1. **Cloud Functions Initialized**
   - Firebase Functions is set up in the `functions/` directory
   - `functions/index.js` contains the scheduled booking notification logic
   - Function runs every minute to check for bookings within 30 minutes

2. **Booking Service Updated**
   - `lib/services/booking_service.dart` now includes:
     - `userFcmToken` field for storing device tokens
     - `notificationSent` field to track notification status
     - `notificationSentAt` timestamp

3. **Cloud Function Features**
   - `checkScheduledBookings`: Runs every minute automatically
   - `testScheduledBookings`: HTTP endpoint for manual testing
   - Sends notification 30 minutes before scheduled ride
   - Updates booking status from 'scheduled' to 'pending'

## What You Need to Do

### Step 1: Add Firebase Cloud Messaging to Flutter

1. **Add FCM package to `pubspec.yaml`:**
```yaml
dependencies:
  firebase_messaging: ^14.7.10
  flutter_local_notifications: ^17.0.0  # For foreground notifications
```

2. **Run:**
```bash
flutter pub get
```

### Step 2: Configure Android for FCM

1. **Update `android/app/build.gradle`:**
Already has Google Services plugin ✅

2. **Update `android/app/src/main/AndroidManifest.xml`:**
Add these lines inside `<application>` tag:
```xml
<meta-data
    android:name="com.google.firebase.messaging.default_notification_channel_id"
    android:value="scheduled_bookings" />

<!-- For handling notification clicks -->
<intent-filter>
    <action android:name="FLUTTER_NOTIFICATION_CLICK" />
    <category android:name="android.intent.category.DEFAULT" />
</intent-filter>
```

### Step 3: Update Main App to Handle FCM

Add this code to your `lib/main.dart`:

```dart
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

// Global instance for notifications
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

// Background message handler (must be top-level function)
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  print('Handling a background message: ${message.messageId}');
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize Firebase
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  
  // Set background message handler
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  
  // Initialize local notifications
  await _initializeLocalNotifications();
  
  // Request notification permission
  await _requestNotificationPermission();
  
  // Get and save FCM token
  await _initializeFCM();
  
  runApp(MyApp());
}

Future<void> _initializeLocalNotifications() async {
  const AndroidInitializationSettings initializationSettingsAndroid =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  
  const InitializationSettings initializationSettings = InitializationSettings(
    android: initializationSettingsAndroid,
  );
  
  await flutterLocalNotificationsPlugin.initialize(
    initializationSettings,
    onDidReceiveNotificationResponse: (NotificationResponse response) {
      // Handle notification tap
      print('Notification tapped: ${response.payload}');
    },
  );
  
  // Create notification channel for Android
  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'scheduled_bookings',
    'Scheduled Bookings',
    description: 'Notifications for your scheduled rides',
    importance: Importance.high,
  );
  
  await flutterLocalNotificationsPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);
}

Future<void> _requestNotificationPermission() async {
  final messaging = FirebaseMessaging.instance;
  
  NotificationSettings settings = await messaging.requestPermission(
    alert: true,
    announcement: false,
    badge: true,
    carPlay: false,
    criticalAlert: false,
    provisional: false,
    sound: true,
  );
  
  print('User granted permission: ${settings.authorizationStatus}');
}

Future<void> _initializeFCM() async {
  final messaging = FirebaseMessaging.instance;
  
  // Get FCM token
  String? token = await messaging.getToken();
  print('FCM Token: $token');
  
  if (token != null) {
    // Save token to Firestore user profile
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update({'fcmToken': token});
      print('FCM token saved to Firestore');
    }
  }
  
  // Listen for token refresh
  messaging.onTokenRefresh.listen((newToken) {
    print('FCM Token refreshed: $newToken');
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update({'fcmToken': newToken});
    }
  });
  
  // Handle foreground messages
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    print('Got a message whilst in the foreground!');
    print('Message data: ${message.data}');

    if (message.notification != null) {
      print('Message also contained a notification: ${message.notification}');
      
      // Show local notification when app is in foreground
      _showLocalNotification(message);
    }
  });
  
  // Handle notification tap when app is in background
  FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
    print('A new onMessageOpenedApp event was published!');
    // Navigate to booking details
    // Navigator.push(...);
  });
}

Future<void> _showLocalNotification(RemoteMessage message) async {
  const AndroidNotificationDetails androidPlatformChannelSpecifics =
      AndroidNotificationDetails(
    'scheduled_bookings',
    'Scheduled Bookings',
    channelDescription: 'Notifications for your scheduled rides',
    importance: Importance.high,
    priority: Priority.high,
    showWhen: true,
  );
  
  const NotificationDetails platformChannelSpecifics =
      NotificationDetails(android: androidPlatformChannelSpecifics);
  
  await flutterLocalNotificationsPlugin.show(
    message.hashCode,
    message.notification?.title,
    message.notification?.body,
    platformChannelSpecifics,
    payload: message.data['bookingId'],
  );
}
```

### Step 4: Update Auth Service to Save FCM Token

Add this method to `lib/services/auth_service.dart`:

```dart
Future<void> saveFcmToken(String token) async {
  try {
    final user = _auth.currentUser;
    if (user != null) {
      await _firestore.collection('users').doc(user.uid).update({
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      });
    }
  } catch (e) {
    print('Error saving FCM token: $e');
  }
}
```

### Step 5: Deploy Cloud Functions

1. **Login to Firebase:**
```bash
firebase login
```

2. **Deploy functions:**
```bash
firebase deploy --only functions
```

Or deploy specific function:
```bash
firebase deploy --only functions:checkScheduledBookings
```

3. **View logs:**
```bash
firebase functions:log
```

### Step 6: Update Firestore Security Rules

Add FCM token field to security rules in `firestore.rules`:

```javascript
match /users/{userId} {
  allow read: if request.auth != null;
  allow write: if request.auth != null && request.auth.uid == userId;
  
  // Allow updating FCM token
  allow update: if request.auth != null 
    && request.auth.uid == userId
    && request.resource.data.diff(resource.data).affectedKeys()
      .hasOnly(['fcmToken', 'fcmTokenUpdatedAt']);
}
```

## Testing the Notification System

### Test 1: Check FCM Token Registration
1. Run the app
2. Check Firestore console
3. Verify user document has `fcmToken` field

### Test 2: Create Scheduled Booking
1. Select "Later" booking option
2. Choose a date/time 30-35 minutes from now
3. Confirm booking
4. Check Firestore - booking should have:
   - `status: 'scheduled'`
   - `scheduledDateTime: [your selected time]`
   - `notificationSent: false`
   - `userFcmToken: [your device token]`

### Test 3: Wait for Notification
1. Wait until 30 minutes before scheduled time
2. You should receive a push notification
3. Check Firestore - booking should update to:
   - `status: 'pending'`
   - `notificationSent: true`
   - `notificationSentAt: [timestamp]`

### Test 4: Manual Testing (Optional)
Call the HTTP endpoint to manually trigger the check:
```bash
# Get your function URL from Firebase Console
curl https://us-central1-xicarv2.cloudfunctions.net/testScheduledBookings
```

## Troubleshooting

### No notifications received?
1. Check if FCM token is saved in user document
2. Verify Cloud Function is deployed and running
3. Check Firebase Functions logs: `firebase functions:log`
4. Ensure notification permissions are granted on device
5. Check if booking has `userFcmToken` field

### Cloud Function not running?
1. Check Firebase Console > Functions
2. Verify function is deployed
3. Check execution logs for errors
4. Ensure billing is enabled (Cloud Scheduler requires Blaze plan)

### Token not saving?
1. Check if `_initializeFCM()` is called in `main()`
2. Verify user is logged in when token is requested
3. Check Firestore rules allow writing `fcmToken`

## Cost Considerations

**Free Tier (Spark Plan):**
- Cloud Functions: Limited invocations
- FCM: Unlimited free messages

**Paid Tier (Blaze Plan - Required for Scheduled Functions):**
- Cloud Functions: 2M invocations/month free, then $0.40 per million
- Cloud Scheduler: 3 jobs free, then $0.10 per job/month
- FCM: Still unlimited free

**Estimated Cost:**
- Running every minute = 43,200 invocations/day
- Well within free tier for moderate usage
- Estimated: $1-5/month for small-medium app

## Next Steps

1. ✅ Cloud Functions deployed
2. ✅ Booking service updated
3. ⏳ Add FCM package to pubspec.yaml
4. ⏳ Update main.dart with FCM initialization
5. ⏳ Test with real scheduled booking
6. ⏳ Monitor Firebase Console for function execution

## Support

Firebase Documentation:
- FCM: https://firebase.google.com/docs/cloud-messaging/flutter/client
- Cloud Functions: https://firebase.google.com/docs/functions/get-started
- Scheduled Functions: https://firebase.google.com/docs/functions/schedule-functions
