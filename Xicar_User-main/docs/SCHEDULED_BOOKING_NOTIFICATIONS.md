# Scheduled Booking Notifications System

## Overview
This document explains how to implement push notifications for scheduled bookings using Firebase Cloud Functions and Firebase Cloud Messaging (FCM).

## System Architecture

### 1. Scheduled Booking Flow
When a user books a ride for later:
1. User selects "Later" option in confirmation modal
2. User picks date and time
3. Booking is saved to Firestore with:
   - `bookingType: 'later'`
   - `scheduledDateTime: DateTime`
   - `status: 'scheduled'`
4. User sees thank you modal: "We will notify you when your order is booked"
5. User returns to home screen

### 2. Notification Trigger System
We need Cloud Functions to monitor scheduled bookings and send notifications at the right time.

## Implementation Steps

### Step 1: Set Up Cloud Functions

1. Install Firebase CLI (if not already installed):
```bash
npm install -g firebase-tools
```

2. Initialize Cloud Functions in your project:
```bash
firebase login
firebase init functions
```
- Choose TypeScript or JavaScript
- Select your Firebase project (xicarv2)
- Install dependencies

### Step 2: Create Scheduled Function

Create a function that runs every minute to check for upcoming bookings:

**functions/src/index.ts** (or index.js):
```typescript
import * as functions from 'firebase-functions';
import * as admin from 'firebase-admin';

admin.initializeApp();

// Runs every minute to check for scheduled bookings
export const checkScheduledBookings = functions.pubsub
  .schedule('every 1 minutes')
  .onRun(async (context) => {
    const now = admin.firestore.Timestamp.now();
    const thirtyMinutesFromNow = new Date(Date.now() + 30 * 60 * 1000);

    try {
      // Find all scheduled bookings that are due in the next 30 minutes
      const bookingsSnapshot = await admin.firestore()
        .collection('bookings')
        .where('status', '==', 'scheduled')
        .where('bookingType', '==', 'later')
        .where('scheduledDateTime', '<=', admin.firestore.Timestamp.fromDate(thirtyMinutesFromNow))
        .where('scheduledDateTime', '>=', now)
        .get();

      const notifications: Promise<any>[] = [];

      for (const doc of bookingsSnapshot.docs) {
        const booking = doc.data();
        const bookingId = doc.id;

        // Get user's FCM token
        const userDoc = await admin.firestore()
          .collection('users')
          .doc(booking.userId)
          .get();

        const userData = userDoc.data();
        if (!userData?.fcmToken) {
          console.log(`No FCM token for user ${booking.userId}`);
          continue;
        }

        // Send notification
        const message = {
          notification: {
            title: 'Your Ride is Coming Soon!',
            body: `Your scheduled ride to ${booking.destination} is in 30 minutes. We're finding a driver for you.`,
          },
          data: {
            bookingId: bookingId,
            type: 'scheduled_booking',
            scheduledDateTime: booking.scheduledDateTime.toDate().toISOString(),
          },
          token: userData.fcmToken,
        };

        notifications.push(
          admin.messaging().send(message)
            .then(() => {
              console.log(`Notification sent for booking ${bookingId}`);
              // Update booking status to 'pending' to start rider search
              return admin.firestore()
                .collection('bookings')
                .doc(bookingId)
                .update({
                  status: 'pending',
                  notificationSentAt: admin.firestore.FieldValue.serverTimestamp(),
                });
            })
            .catch((error) => {
              console.error(`Error sending notification for booking ${bookingId}:`, error);
            })
        );
      }

      await Promise.all(notifications);
      console.log(`Processed ${notifications.length} scheduled bookings`);
    } catch (error) {
      console.error('Error checking scheduled bookings:', error);
    }

    return null;
  });

// Alternative: Trigger notification at exact scheduled time
export const sendScheduledBookingNotification = functions.firestore
  .document('bookings/{bookingId}')
  .onCreate(async (snap, context) => {
    const booking = snap.data();

    // Only process scheduled bookings
    if (booking.bookingType !== 'later' || !booking.scheduledDateTime) {
      return null;
    }

    const bookingId = context.params.bookingId;
    const scheduledTime = booking.scheduledDateTime.toDate();
    const notificationTime = new Date(scheduledTime.getTime() - 30 * 60 * 1000); // 30 min before

    // Calculate delay
    const delay = notificationTime.getTime() - Date.now();
    
    if (delay > 0 && delay < 30 * 24 * 60 * 60 * 1000) { // Max 30 days
      // Schedule the notification using Cloud Tasks or Pub/Sub
      console.log(`Booking ${bookingId} scheduled for ${scheduledTime}, notification at ${notificationTime}`);
    }

    return null;
  });
```

### Step 3: Update Flutter App for FCM

1. Add FCM dependencies to `pubspec.yaml`:
```yaml
dependencies:
  firebase_messaging: ^14.7.0
```

2. Configure FCM token storage in `lib/services/auth_service.dart`:
```dart
import 'package:firebase_messaging/firebase_messaging.dart';

class AuthService {
  // ... existing code ...

  // Save FCM token when user logs in
  Future<void> saveFCMToken() async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      // Get FCM token
      final fcmToken = await FirebaseMessaging.instance.getToken();
      if (fcmToken == null) return;

      // Save to Firestore
      await _firestore.collection('users').doc(user.uid).update({
        'fcmToken': fcmToken,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      });

      print('FCM token saved: $fcmToken');
    } catch (e) {
      print('Error saving FCM token: $e');
    }
  }

  // Listen for token refresh
  void setupFCMTokenListener() {
    FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
      final user = _auth.currentUser;
      if (user != null) {
        await _firestore.collection('users').doc(user.uid).update({
          'fcmToken': newToken,
          'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }
}
```

3. Initialize FCM in `lib/main.dart`:
```dart
// At the top of your file
import 'package:firebase_messaging/firebase_messaging.dart';

// Background message handler (must be top-level function)
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  print('Handling background message: ${message.messageId}');
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  
  // Set up FCM background handler
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  
  runApp(MyApp());
}

class MyApp extends StatefulWidget {
  // ... existing code ...
}

class _MyAppState extends State<MyApp> {
  @override
  void initState() {
    super.initState();
    _setupFCM();
  }

  void _setupFCM() async {
    final authService = AuthService();
    
    // Request permission (iOS)
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    
    print('Permission status: ${settings.authorizationStatus}');
    
    // Save FCM token
    await authService.saveFCMToken();
    authService.setupFCMTokenListener();
    
    // Handle foreground messages
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      print('Foreground message: ${message.notification?.title}');
      
      // Show notification
      if (message.notification != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message.notification!.body ?? ''),
            backgroundColor: Colors.blue,
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 5),
          ),
        );
      }
    });
    
    // Handle notification taps
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      print('Notification tapped: ${message.data}');
      
      // Navigate to appropriate screen based on message data
      if (message.data['type'] == 'scheduled_booking') {
        // Navigate to orders screen or booking details
      }
    });
  }

  // ... rest of the code ...
}
```

### Step 4: Update Firestore Security Rules

Add FCM token field to user document rules:

```javascript
match /users/{userId} {
  allow read: if request.auth != null;
  allow write: if request.auth != null && request.auth.uid == userId;
  
  // Allow updates to fcmToken field
  allow update: if request.auth != null 
    && request.auth.uid == userId
    && request.resource.data.keys().hasOnly(['fcmToken', 'fcmTokenUpdatedAt']);
}
```

### Step 5: Deploy Cloud Functions

```bash
cd functions
npm install
npm run build  # If using TypeScript
cd ..
firebase deploy --only functions
```

## Testing

### Test Scheduled Booking Notifications:

1. Create a scheduled booking 31 minutes in the future
2. Wait for the Cloud Function to run (runs every minute)
3. You should receive a notification 30 minutes before the scheduled time
4. The booking status should change from 'scheduled' to 'pending'

### Debug Logs:
```bash
firebase functions:log --only checkScheduledBookings
```

## Configuration Options

### Notification Timing
Change when notifications are sent by modifying this line:
```typescript
const thirtyMinutesFromNow = new Date(Date.now() + 30 * 60 * 1000);
```

Options:
- 15 minutes: `15 * 60 * 1000`
- 1 hour: `60 * 60 * 1000`
- 5 minutes: `5 * 60 * 1000`

### Function Schedule
Change how often the function checks:
```typescript
.schedule('every 5 minutes')  // Check every 5 minutes
.schedule('every 1 hours')    // Check every hour
```

## Cost Considerations

- Cloud Functions: Free tier includes 2M invocations/month
- Running every minute = ~43,800 invocations/month (well within free tier)
- FCM: Completely free
- Pub/Sub: First 10GB free per month

## Alternative: Cloud Scheduler + Pub/Sub

For more precise timing, use Cloud Scheduler to trigger notifications at exact times:

```typescript
export const scheduleBookingNotification = functions.firestore
  .document('bookings/{bookingId}')
  .onCreate(async (snap, context) => {
    const booking = snap.data();
    if (booking.bookingType !== 'later') return null;

    const scheduledTime = booking.scheduledDateTime.toDate();
    const notificationTime = new Date(scheduledTime.getTime() - 30 * 60 * 1000);

    // Create Cloud Scheduler job
    // This requires additional setup with Cloud Scheduler API
    // See: https://cloud.google.com/scheduler/docs
  });
```

## Security Considerations

1. **Token Storage**: FCM tokens are stored in Firestore user documents
2. **Token Refresh**: Tokens are updated when they expire
3. **User Privacy**: Only send notifications to users who own the booking
4. **Rate Limiting**: Cloud Functions automatically rate-limit

## Next Steps

1. ✅ Reduce confirmation modal size
2. ✅ Implement scheduled booking flow with thank you modal
3. 🔄 Install Firebase CLI and initialize Cloud Functions
4. 🔄 Add FCM package to Flutter app
5. 🔄 Implement FCM token storage
6. 🔄 Create Cloud Function for scheduled notifications
7. 🔄 Deploy and test

## Troubleshooting

### No notifications received:
- Check FCM token is saved in Firestore
- Verify notification permissions granted
- Check Cloud Function logs
- Ensure booking has `status: 'scheduled'` and `bookingType: 'later'`

### Function not running:
- Check deployment: `firebase functions:list`
- View logs: `firebase functions:log`
- Verify Pub/Sub schedule is active in Google Cloud Console

### Android notification not showing:
- Configure notification channel in `AndroidManifest.xml`
- Add FCM service to `AndroidManifest.xml`

### iOS notification not showing:
- Configure APNs in Firebase Console
- Request notification permissions
- Add notification capabilities in Xcode
