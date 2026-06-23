# 📱 Push Notification Implementation Guide for XICAR Mobile App

This guide explains how to implement push notification receiving in your Flutter/React Native mobile app to receive notifications sent from the XICAR Admin Panel.

---

## 📋 Table of Contents

1. [Overview](#overview)
2. [Prerequisites](#prerequisites)
3. [Flutter Implementation](#flutter-implementation)
4. [React Native Implementation](#react-native-implementation)
5. [FCM Token Storage](#fcm-token-storage)
6. [Handling Notifications](#handling-notifications)
7. [Testing](#testing)
8. [Troubleshooting](#troubleshooting)

---

## Overview

The push notification system works as follows:

```
┌─────────────────┐     ┌──────────────────┐     ┌─────────────────┐
│  Admin Panel    │────▶│  Firebase Cloud  │────▶│   Mobile App    │
│  (Send Notif)   │     │  Functions (FCM) │     │  (Receive)      │
└─────────────────┘     └──────────────────┘     └─────────────────┘
                                │
                                ▼
                        ┌──────────────────┐
                        │    Firestore     │
                        │  (FCM Tokens)    │
                        └──────────────────┘
```

**Key Points:**
- Admin sends notification from web panel
- Cloud Function fetches FCM tokens from Firestore (`bookers` or `riders` collection)
- FCM sends push notification to all devices with valid tokens
- Users receive notification even if app is closed

---

## Prerequisites

### Firebase Project Setup
- Your app must be connected to the same Firebase project: `xicarv2`
- Enable Cloud Messaging in Firebase Console
- Download and add the config files:
  - **Android**: `google-services.json` → `android/app/`
  - **iOS**: `GoogleService-Info.plist` → `ios/Runner/`

### Required Permissions
- **Android**: Notification permission (Android 13+)
- **iOS**: Push notification permission + APNs certificate

---

## Flutter Implementation

### Step 1: Add Dependencies

Add to `pubspec.yaml`:

```yaml
dependencies:
  firebase_core: ^2.24.2
  firebase_messaging: ^14.7.10
  flutter_local_notifications: ^16.3.0
  cloud_firestore: ^4.13.6
  firebase_auth: ^4.16.0
```

Run:
```bash
flutter pub get
```

### Step 2: Initialize Firebase & FCM

Create `lib/services/push_notification_service.dart`:

```dart
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class PushNotificationService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  /// Initialize push notifications
  static Future<void> initialize() async {
    // Request permission
    await _requestPermission();

    // Initialize local notifications for foreground
    await _initializeLocalNotifications();

    // Get and save FCM token
    await _getAndSaveToken();

    // Listen for token refresh
    _messaging.onTokenRefresh.listen(_saveTokenToFirestore);

    // Handle foreground messages
    FirebaseMessaging.onMessage.listen(_handleForegroundMessage);

    // Handle background/terminated message taps
    FirebaseMessaging.onMessageOpenedApp.listen(_handleMessageTap);

    // Check if app was opened from a notification
    RemoteMessage? initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      _handleMessageTap(initialMessage);
    }
  }

  /// Request notification permissions
  static Future<void> _requestPermission() async {
    NotificationSettings settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
      announcement: true,
      carPlay: false,
      criticalAlert: false,
    );

    print('🔔 Notification permission: ${settings.authorizationStatus}');

    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      print('✅ User granted notification permission');
    } else if (settings.authorizationStatus == AuthorizationStatus.provisional) {
      print('⚠️ User granted provisional permission');
    } else {
      print('❌ User declined notification permission');
    }
  }

  /// Initialize local notifications for foreground display
  static Future<void> _initializeLocalNotifications() async {
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        // Handle notification tap
        print('📱 Local notification tapped: ${response.payload}');
      },
    );

    // Create notification channel for Android
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'admin_notifications', // Must match the channelId in Cloud Function
      'Admin Notifications',
      description: 'Notifications from XICAR Admin',
      importance: Importance.high,
      playSound: true,
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  /// Get FCM token and save to Firestore
  static Future<void> _getAndSaveToken() async {
    try {
      String? token = await _messaging.getToken();
      if (token != null) {
        print('📱 FCM Token: $token');
        await _saveTokenToFirestore(token);
      }
    } catch (e) {
      print('❌ Error getting FCM token: $e');
    }
  }

  /// Save FCM token to Firestore
  static Future<void> _saveTokenToFirestore(String token) async {
    try {
      User? user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        print('⚠️ No authenticated user, cannot save FCM token');
        return;
      }

      String collectionName = _getCollectionName(); // 'bookers' or 'riders'
      
      await FirebaseFirestore.instance
          .collection(collectionName)
          .doc(user.uid)
          .update({
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        'platform': Platform.isIOS ? 'ios' : 'android',
      });

      print('✅ FCM token saved to Firestore ($collectionName/${user.uid})');
    } catch (e) {
      print('❌ Error saving FCM token: $e');
    }
  }

  /// Determine if user is a booker or rider
  static String _getCollectionName() {
    // CUSTOMIZE THIS based on your app logic
    // Option 1: Use a global variable/provider
    // Option 2: Check user role from shared preferences
    // Option 3: Check which collection the user exists in
    
    // For booker/customer app:
    return 'bookers';
    
    // For rider/driver app:
    // return 'riders';
  }

  /// Handle foreground messages
  static Future<void> _handleForegroundMessage(RemoteMessage message) async {
    print('📩 Foreground message received:');
    print('   Title: ${message.notification?.title}');
    print('   Body: ${message.notification?.body}');
    print('   Data: ${message.data}');

    // Show local notification
    RemoteNotification? notification = message.notification;
    if (notification != null) {
      await _localNotifications.show(
        notification.hashCode,
        notification.title,
        notification.body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'admin_notifications',
            'Admin Notifications',
            channelDescription: 'Notifications from XICAR Admin',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: message.data['type'],
      );
    }
  }

  /// Handle notification tap (background/terminated)
  static void _handleMessageTap(RemoteMessage message) {
    print('📱 Notification tapped:');
    print('   Type: ${message.data['type']}');

    String? type = message.data['type'];
    
    // Navigate based on notification type
    switch (type) {
      case 'update_reminder':
        // Open app store / play store
        _openAppStore();
        break;
      case 'promotion':
        // Navigate to promotions page
        // Navigator.pushNamed(context, '/promotions');
        break;
      case 'announcement':
      case 'maintenance':
      case 'general':
      default:
        // Just open the app (default behavior)
        break;
    }
  }

  static void _openAppStore() {
    // Implement app store redirect
    // Use url_launcher package
  }

  /// Clear FCM token on logout
  static Future<void> clearToken() async {
    try {
      User? user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        String collectionName = _getCollectionName();
        
        await FirebaseFirestore.instance
            .collection(collectionName)
            .doc(user.uid)
            .update({
          'fcmToken': FieldValue.delete(),
        });
        
        print('✅ FCM token cleared from Firestore');
      }
      
      await _messaging.deleteToken();
      print('✅ FCM token deleted');
    } catch (e) {
      print('❌ Error clearing FCM token: $e');
    }
  }
}

/// Background message handler (must be top-level function)
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  print('📩 Background message: ${message.notification?.title}');
}
```

### Step 3: Initialize in main.dart

```dart
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'services/push_notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize Firebase
  await Firebase.initializeApp();
  
  // Set background message handler
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  
  // Initialize push notifications
  await PushNotificationService.initialize();
  
  runApp(MyApp());
}
```

### Step 4: Android Configuration

**android/app/build.gradle:**
```gradle
android {
    defaultConfig {
        // Required for Firebase
        multiDexEnabled true
    }
}

dependencies {
    implementation 'com.google.firebase:firebase-messaging'
}
```

**android/app/src/main/AndroidManifest.xml:**
```xml
<manifest>
    <!-- Notification permission for Android 13+ -->
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    
    <application>
        <!-- FCM Default Channel -->
        <meta-data
            android:name="com.google.firebase.messaging.default_notification_channel_id"
            android:value="admin_notifications" />
            
        <!-- Notification Icon -->
        <meta-data
            android:name="com.google.firebase.messaging.default_notification_icon"
            android:resource="@mipmap/ic_launcher" />
    </application>
</manifest>
```

### Step 5: iOS Configuration

**ios/Runner/AppDelegate.swift:**
```swift
import UIKit
import Flutter
import FirebaseCore
import FirebaseMessaging

@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    FirebaseApp.configure()
    
    // Register for remote notifications
    UNUserNotificationCenter.current().delegate = self
    application.registerForRemoteNotifications()
    
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
  
  override func application(_ application: UIApplication,
                          didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    Messaging.messaging().apnsToken = deviceToken
  }
}
```

**Enable Push Notifications capability in Xcode:**
1. Open `ios/Runner.xcworkspace` in Xcode
2. Select Runner target → Signing & Capabilities
3. Click "+ Capability" → Add "Push Notifications"
4. Add "Background Modes" → Check "Remote notifications"

---

## React Native Implementation

### Step 1: Install Dependencies

```bash
npm install @react-native-firebase/app @react-native-firebase/messaging
# or
yarn add @react-native-firebase/app @react-native-firebase/messaging
```

### Step 2: Create Notification Service

```javascript
// src/services/PushNotificationService.js
import messaging from '@react-native-firebase/messaging';
import firestore from '@react-native-firebase/firestore';
import auth from '@react-native-firebase/auth';
import { Platform } from 'react-native';

class PushNotificationService {
  
  async initialize() {
    // Request permission
    await this.requestPermission();
    
    // Get and save token
    await this.getAndSaveToken();
    
    // Listen for token refresh
    messaging().onTokenRefresh(token => this.saveTokenToFirestore(token));
    
    // Handle foreground messages
    messaging().onMessage(async remoteMessage => {
      console.log('📩 Foreground message:', remoteMessage);
      // Show local notification or in-app alert
    });
    
    // Handle background message tap
    messaging().onNotificationOpenedApp(remoteMessage => {
      console.log('📱 Notification opened app:', remoteMessage);
      this.handleNotificationTap(remoteMessage);
    });
    
    // Check if app was opened from notification (killed state)
    const initialNotification = await messaging().getInitialNotification();
    if (initialNotification) {
      console.log('📱 App opened from notification:', initialNotification);
      this.handleNotificationTap(initialNotification);
    }
  }
  
  async requestPermission() {
    const authStatus = await messaging().requestPermission();
    const enabled =
      authStatus === messaging.AuthorizationStatus.AUTHORIZED ||
      authStatus === messaging.AuthorizationStatus.PROVISIONAL;
    
    if (enabled) {
      console.log('✅ Notification permission granted');
    } else {
      console.log('❌ Notification permission denied');
    }
    
    return enabled;
  }
  
  async getAndSaveToken() {
    try {
      const token = await messaging().getToken();
      console.log('📱 FCM Token:', token);
      await this.saveTokenToFirestore(token);
    } catch (error) {
      console.error('❌ Error getting FCM token:', error);
    }
  }
  
  async saveTokenToFirestore(token) {
    try {
      const user = auth().currentUser;
      if (!user) {
        console.warn('⚠️ No authenticated user');
        return;
      }
      
      const collectionName = this.getCollectionName(); // 'bookers' or 'riders'
      
      await firestore()
        .collection(collectionName)
        .doc(user.uid)
        .update({
          fcmToken: token,
          fcmTokenUpdatedAt: firestore.FieldValue.serverTimestamp(),
          platform: Platform.OS,
        });
      
      console.log('✅ FCM token saved');
    } catch (error) {
      console.error('❌ Error saving FCM token:', error);
    }
  }
  
  getCollectionName() {
    // Customize based on your app type
    return 'bookers'; // or 'riders' for driver app
  }
  
  handleNotificationTap(remoteMessage) {
    const type = remoteMessage.data?.type;
    
    switch (type) {
      case 'update_reminder':
        // Open app store
        break;
      case 'promotion':
        // Navigate to promotions
        break;
      default:
        // Default behavior
        break;
    }
  }
  
  async clearToken() {
    try {
      const user = auth().currentUser;
      if (user) {
        const collectionName = this.getCollectionName();
        await firestore()
          .collection(collectionName)
          .doc(user.uid)
          .update({
            fcmToken: firestore.FieldValue.delete(),
          });
      }
      await messaging().deleteToken();
      console.log('✅ FCM token cleared');
    } catch (error) {
      console.error('❌ Error clearing token:', error);
    }
  }
}

export default new PushNotificationService();
```

### Step 3: Initialize in App.js

```javascript
import React, { useEffect } from 'react';
import PushNotificationService from './services/PushNotificationService';

function App() {
  useEffect(() => {
    PushNotificationService.initialize();
  }, []);
  
  return (
    // Your app content
  );
}

export default App;
```

---

## FCM Token Storage

The Cloud Functions expect FCM tokens in these Firestore locations:

### For Bookers (Customers)
```
/bookers/{userId}
  └── fcmToken: "token_string"
```

### For Riders (Drivers)
```
/riders/{userId}
  └── fcmToken: "token_string"
```

### Required Fields
| Field | Type | Description |
|-------|------|-------------|
| `fcmToken` | string | The FCM registration token |
| `fcmTokenUpdatedAt` | timestamp | When token was last updated (optional) |
| `platform` | string | 'ios' or 'android' (optional) |

---

## Handling Notifications

### Notification Types
The admin panel can send these notification types:

| Type | Description | Suggested Action |
|------|-------------|------------------|
| `update_reminder` | App update available | Open Play Store / App Store |
| `promotion` | Promotional offer | Navigate to promotions page |
| `announcement` | General announcement | Show in-app banner |
| `maintenance` | Scheduled maintenance | Show maintenance notice |
| `general` | General notification | Default behavior |

### Data Payload
Each notification includes a data payload:
```json
{
  "type": "update_reminder",
  "timestamp": "2026-01-25T10:30:00.000Z"
}
```

---

## Testing

### 1. Test from Admin Panel
1. Login to XICAR Admin Panel
2. Go to **Communication** → **Push Notifications**
3. Compose a test notification
4. Select target audience
5. Click Send

### 2. Test with Firebase Console
1. Go to [Firebase Console](https://console.firebase.google.com)
2. Select your project (xicarv2)
3. Go to **Engage** → **Messaging**
4. Click **Create your first campaign**
5. Send a test message to your device token

### 3. Verify Token Storage
Check Firestore to ensure tokens are saved:
```
Firebase Console → Firestore → bookers/{userId} → fcmToken
```

---

## Troubleshooting

### Token not saving
- Ensure user is authenticated before calling `saveTokenToFirestore`
- Check Firestore rules allow writes to the `fcmToken` field
- Verify the collection name matches (`bookers` or `riders`)

### Notifications not received
- Check FCM token is valid and saved in Firestore
- Ensure notification permissions are granted
- For iOS: Verify APNs certificate is configured
- Check Cloud Function logs in Firebase Console

### Notifications not showing on iOS
- Enable Push Notifications capability in Xcode
- Add Background Modes → Remote notifications
- Ensure APNs token is being set

### Notifications not showing when app is open
- Implement local notification display for foreground messages
- The `onMessage` handler runs but doesn't show system notification by default

### Debug Logs
```dart
// Flutter
FirebaseMessaging.instance.getToken().then((token) => print('Token: $token'));
```

```javascript
// React Native
messaging().getToken().then(token => console.log('Token:', token));
```

---

## Quick Checklist

- [ ] Firebase project configured (`google-services.json` / `GoogleService-Info.plist`)
- [ ] Push notification dependencies installed
- [ ] Permission request implemented
- [ ] FCM token retrieval working
- [ ] Token saved to Firestore (`bookers/{uid}/fcmToken` or `riders/{uid}/fcmToken`)
- [ ] Token refresh listener added
- [ ] Foreground message handler implemented
- [ ] Background/terminated message handler implemented
- [ ] Android notification channel created (`admin_notifications`)
- [ ] iOS Push Notifications capability enabled
- [ ] iOS Background Modes enabled
- [ ] Tested with real device (not simulator for iOS)

---

## Support

If you have issues:
1. Check Firebase Console → Functions → Logs for errors
2. Verify FCM token exists in Firestore
3. Test with Firebase Cloud Messaging test tool
4. Check device notification settings

**Admin Panel Push Notification URLs:**
- Send: `https://us-central1-xicarv2.cloudfunctions.net/sendAdminPushNotification`
- History: `https://us-central1-xicarv2.cloudfunctions.net/getPushNotificationHistory`
- Stats: `https://us-central1-xicarv2.cloudfunctions.net/getFcmTokenStats`
