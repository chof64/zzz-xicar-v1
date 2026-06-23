import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'utils/app_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:app_links/app_links.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:animated_splash_screen/animated_splash_screen.dart';
import 'package:lottie/lottie.dart' hide Marker;
import 'screens/video_splash_screen.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'firebase_options.dart';
import 'map_screen.dart';
import 'route_preview_screen.dart';
import 'booking_flow_screen.dart';
import 'auth_wrapper.dart';
import 'screens/auth_screen.dart';
import 'services/auth_service.dart';
import 'services/booking_service.dart';
import 'services/payment_service.dart';
import 'services/fare_calculation_service.dart';
import 'services/rebate_points_service.dart';
import 'services/maya_link_service.dart';
import 'services/maya_card_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/payment_method_page.dart';
import 'screens/settings/linked_ewallets_screen.dart';
import 'screens/settings/vouchers_screen.dart';
import 'screens/settings/theme_screen.dart';
import 'screens/settings/safety_settings_screen.dart';
import 'services/theme_service.dart';
import 'screens/settings/contact_us_screen.dart';
import 'screens/settings/about_us_screen.dart';
import 'screens/settings/privacy_policy_screen.dart';
import 'screens/settings/terms_of_service_screen.dart';
import 'screens/settings/update_password_screen.dart';
import 'screens/settings/language_screen.dart';
import 'screens/settings/edit_profile_screen.dart';
import 'services/global_trip_tracker.dart';
import 'widgets/active_booking_cards.dart';
import 'screens/settings/delete_account_screen.dart';
import 'screens/settings/invite_friends_screen.dart';
import 'screens/verification/email_verification_screen.dart';
import 'screens/booking_history_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/top_up_screen.dart';
import 'services/voucher_service.dart';
import 'screens/withdrawal_request_screen.dart';
import 'screens/withdrawal_history_screen.dart';
import 'config/api_config.dart';
import 'screens/all_transactions_screen.dart';
import 'screens/settings/live_chat_screen.dart';
import 'services/app_security_service.dart';
import 'services/referral_service.dart';
import 'services/referral_wallet_service.dart';
import 'services/app_update_service.dart';
import 'widgets/referral_result_modal.dart';
import 'services/gift_card_service.dart';
import 'widgets/gift_card_modal.dart';
import 'widgets/update_modal.dart';
import 'services/payment_recovery_service.dart';

// Global instance for local notifications
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

// Global navigator key for navigation from notification handlers
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

StreamSubscription<QuerySnapshot>? _compensationDebugSubscription;
StreamSubscription<User?>? _compensationAuthSubscription;
String? _compensationDebugUserId;
final Set<String> _seenCompensationDebugIds = <String>{};
bool _compensationDebugInitialSnapshotComplete = false;

// Background message handler (must be top-level function)
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    // Firebase may already be initialized by FirebaseInitProvider on some devices
  }
  
  if (message.notification != null) {
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock the app to portrait orientation only (prevents landscape rotation)
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  
  // Suppress all print() output in release builds (prevents ADB log leaks)
  AppLogger.runGuarded(() async {
    // Initialize freeRASP app integrity monitoring (Play Integrity / App Attest)
    try {
      await AppSecurityService.initializeAppIntegrity().timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Security init warning: $e');
    }
    
    try {
      // Initialize Firebase
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      
      // Set up background message handler
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
      
      // Initialize local notifications + request permissions (non-blocking)
      // These run in the background while the splash video plays
      _initializeLocalNotifications().then((_) => _requestNotificationPermission());
      
      // Initialize FCM in background (will be called again when user logs in)
      _initializeFCM();
      
      // Initialize theme service
      await ThemeService.instance.init();
      
    } catch (e) {
    }
    
    runApp(const XicarApp());
  });
}

/// Shown when a rooted/jailbroken/emulated device is detected.
class _CompromisedDeviceApp extends StatelessWidget {
  const _CompromisedDeviceApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.security, color: Colors.redAccent, size: 64),
                const SizedBox(height: 24),
                const Text(
                  'Security Alert',
                  style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'This app cannot run on rooted or jailbroken devices for your safety. '
                  'Please use a standard device to continue.',
                  style: TextStyle(color: Colors.white70, fontSize: 16),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Initialize local notifications for foreground messages
Future<void> _initializeLocalNotifications() async {
  const AndroidInitializationSettings initializationSettingsAndroid =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  
  // iOS initialization settings
  const DarwinInitializationSettings initializationSettingsDarwin =
      DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: true,
    requestSoundPermission: true,
    defaultPresentAlert: true,
    defaultPresentBadge: true,
    defaultPresentSound: true,
  );
  
  const InitializationSettings initializationSettings = InitializationSettings(
    android: initializationSettingsAndroid,
    iOS: initializationSettingsDarwin,
  );
  
  await flutterLocalNotificationsPlugin.initialize(
    initializationSettings,
    onDidReceiveNotificationResponse: (NotificationResponse response) {
      if (response.payload != null && response.payload!.isNotEmpty) {
        _navigateFromNotification(response.payload!);
      }
    },
  );
  
  // Create notification channel for Android - Scheduled Bookings
  const AndroidNotificationChannel scheduledChannel = AndroidNotificationChannel(
    'scheduled_bookings',
    'Scheduled Bookings',
    description: 'Notifications for your scheduled rides',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );
  
  // Create notification channel for Android - Admin Notifications
  const AndroidNotificationChannel adminChannel = AndroidNotificationChannel(
    'admin_notifications',
    'Admin Notifications',
    description: 'Notifications from XICAR Admin',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );
  
  // Create notification channel for Android - Booking Updates
  const AndroidNotificationChannel bookingChannel = AndroidNotificationChannel(
    'booking_updates',
    'Booking Updates',
    description: 'Real-time updates about your bookings',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );
  
  final androidPlugin = flutterLocalNotificationsPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  
  await androidPlugin?.createNotificationChannel(scheduledChannel);
  await androidPlugin?.createNotificationChannel(adminChannel);
  await androidPlugin?.createNotificationChannel(bookingChannel);
  
  // Create notification channel for Android - Chat Messages
  const AndroidNotificationChannel chatChannel = AndroidNotificationChannel(
    'chat_messages',
    'Chat Messages',
    description: 'Notifications for in-ride chat messages',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );

  await androidPlugin?.createNotificationChannel(chatChannel);

}

// Request notification permissions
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
  
  
  if (settings.authorizationStatus == AuthorizationStatus.authorized) {
  } else if (settings.authorizationStatus == AuthorizationStatus.provisional) {
  } else {
  }
  
  // IMPORTANT: Disable iOS auto-display of foreground notifications
  // We handle notification display ourselves via _showLocalNotification()
  // Having alert:true here causes DUPLICATE notifications (iOS shows one + our code shows one)
  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: false,
    badge: true,
    sound: false,
  );
}
// Initialize Firebase Cloud Messaging
Future<void> _initializeFCM() async {
  final messaging = FirebaseMessaging.instance;
  debugPrint('[FCM] 🔥 Initializing FCM for user app...');
  
  try {
    // For iOS: Get APNs token first (required before FCM token)
    print('[FCM] Getting APNS token for iOS...');
    try {
      String? apnsToken = await messaging.getAPNSToken();
      print('[FCM] APNS token: ${apnsToken != null ? '✅ Got token' : '⚠️ Null'}');
      
      // If APNs token is null on iOS, wait and retry
      if (apnsToken == null) {
        print('[FCM] ⏳ Retrying APNS token after 2 seconds...');
        await Future.delayed(const Duration(seconds: 2));
        apnsToken = await messaging.getAPNSToken();
        print('[FCM] APNS token retry: ${apnsToken != null ? '✅ Got token' : '⚠️ Still null'}');
      }
    } catch (apnsErr) {
      print('[FCM] ⚠️ APNS error (expected on simulators): $apnsErr');
    }
    
    // Wait a moment before requesting FCM token
    print('[FCM] Waiting 500ms before FCM token request...');
    await Future.delayed(const Duration(milliseconds: 500));
    
    // Get FCM token (retry if null)
    print('[FCM] Attempting to get FCM token...');
    String? token;
    try {
      token = await messaging.getToken();
      print('[FCM] Initial FCM token attempt: ${token != null ? '✅ SUCCESS' : '⚠️ NULL'}');
    } catch (getTokenErr) {
      print('[FCM] ❌ getToken() error: $getTokenErr');
      print('[FCM] Error type: ${getTokenErr.runtimeType}');
      token = null;
    }
    
    // Retry a few times if token is null (common on simulators)
    if (token == null) {
      print('[FCM] ⏳ Token is null, retrying 3 times...');
      for (int i = 0; i < 3; i++) {
        try {
          await Future.delayed(const Duration(seconds: 1));
          print('[FCM] Retry ${i + 1}/3: calling getToken()...');
          token = await messaging.getToken();
          print('[FCM] Retry ${i + 1}/3: ${token != null ? '✅ SUCCESS' : '⚠️ Still null'}');
          if (token != null) break;
        } catch (retryErr) {
          print('[FCM] Retry ${i + 1}/3 error: $retryErr');
        }
      }
    }
    
    // For development/simulator: generate a test token from user UID
    final currentUser = FirebaseAuth.instance.currentUser;
    if (token == null && currentUser != null) {
      token = 'test_token_${currentUser.uid.substring(0, 8)}_dev_user';
      print('[FCM] Generated test token (simulator mode): $token');
    }

    // Subscribe to topic
    print('[FCM] Subscribing to all_users topic...');
    try {
      await messaging.subscribeToTopic('all_users');
      print('[FCM] ✅ Subscribed to all_users topic');
    } catch (e) {
      print('[FCM] ❌ Topic subscription failed: $e');
    }

    if (token != null) {
      debugPrint('[FCM] Token available ending=${token.length > 12 ? token.substring(token.length - 12) : token}');
      // Save token to Firestore if user is logged in
      if (currentUser != null) {
        print('[FCM] 💾 Saving FCM token to Firestore for user ${currentUser.uid}');
        await FirebaseFirestore.instance
            .collection('users')
            .doc(currentUser.uid)
            .update({
          'fcmToken': token,
          'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        });
        print('[FCM] ✅ Token saved to users/${currentUser.uid}');
        print('[FCM] 📍 Token preview: ${token.substring(0, 20)}...');
      } else {
        debugPrint('[FCM] Token available but no signed-in user yet');
        print('[FCM] ⚠️ Token obtained but user not logged in yet');
      }
    } else {
      debugPrint('[FCM] Token is null - using generated test token');
      print('[FCM] ⚠️ Could not obtain FCM token - using test token');
    }
  } catch (e) {
    debugPrint('[FCM] Initialization error: $e');
    print('[FCM] ❌ FCM initialization error: $e');
  }

  _startCompensationDebugListener(FirebaseAuth.instance.currentUser);
  _compensationAuthSubscription ??=
      FirebaseAuth.instance.authStateChanges().listen(_startCompensationDebugListener);
  
  // Listen for token refresh
  messaging.onTokenRefresh.listen((newToken) {
    debugPrint('[FCM] Token refreshed ending=${newToken.length > 12 ? newToken.substring(newToken.length - 12) : newToken}');
    print('[FCM] 🔄 Token refreshed: ${newToken.substring(0, 20)}...');
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      print('[FCM] 💾 Updating refreshed token in Firestore...');
      FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update({
        'fcmToken': newToken,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      }).then((_) {
        print('[FCM] ✅ Refreshed token saved');
      }).catchError((e) {
        print('[FCM] ❌ Failed to save refreshed token: $e');
      });
    }
  });
  
  // Handle foreground messages
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {

    final notificationType = message.data['type'];
    debugPrint(
      '[FCM] Foreground message received type=$notificationType '
      'hasNotification=${message.notification != null} '
      'dataKeys=${message.data.keys.join(',')}',
    );
    if (notificationType == 'user_compensation') {
      debugPrint(
        '[COMPENSATION_PUSH] Foreground FCM received '
        'compensationId=${message.data['compensationId']} '
        'amount=${message.data['amount']} '
        'title=${message.notification?.title ?? message.data['title']}',
      );
    }

    // Handle data-only messages (no notification key) like chat_reply, booking_expired
    if (message.notification == null && notificationType != null) {
      final isChatNotification = notificationType == 'chat_reply' ||
          notificationType == 'chat_message' ||
          notificationType == 'live_chat_reply';

      if (isChatNotification) {
        if (LiveChatScreen.isOpen) {
        } else {
          _showDataOnlyNotification(message);
        }
      } else {
        // All other data-only messages (booking_expired, etc.)
        _showDataOnlyNotification(message);
      }
      return;
    }

    if (message.notification != null) {

      // Skip ride-status FCM notifications when GlobalTripTracker is already
      // showing them via its Firestore listener (avoids duplicate notifications)
      final isRideStatusNotification = notificationType == 'order_accepted' ||
          notificationType == 'picked_up' ||
          notificationType == 'ride_completed' ||
          notificationType == 'ride_ready' ||
          notificationType == 'ride_cancelled_no_show' ||
          notificationType == 'scheduled_ride_active' ||
          notificationType == 'arrived' ||
          notificationType == 'started' ||
          notificationType == 'in_progress' ||
          notificationType == 'cancelled';

      // Skip chat notifications when ChatNotificationService is already listening
      final isChatNotification = notificationType == 'chat_reply' ||
          notificationType == 'chat_message' ||
          notificationType == 'live_chat_reply';

      if (isRideStatusNotification && GlobalTripTracker.instance.isTracking) {
      } else if (isChatNotification) {
        // Skip if live chat screen is already open (user is reading messages)
        if (LiveChatScreen.isOpen) {
        } else {
          _showLocalNotification(message);
        }
      } else {
        // Show local notification when app is in foreground
        _showLocalNotification(message);
      }

      if (notificationType == 'order_accepted') {
        // The booking flow screen will automatically update via real-time listener
      } else if (notificationType == 'update_reminder') {
      } else if (notificationType == 'promotion') {
      } else if (notificationType == 'announcement') {
      } else if (notificationType == 'maintenance') {
      } else if (notificationType == 'general' || notificationType == 'admin') {
      }
    }
  });
  
  // Handle notification tap when app is in background (not terminated)
  FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
    if (message.data['type'] == 'user_compensation') {
      debugPrint(
        '[COMPENSATION_PUSH] App opened from compensation notification '
        'compensationId=${message.data['compensationId']} '
        'amount=${message.data['amount']}',
      );
    }
    
    _handleNotificationTap(message.data);
  });
  
  // Check if app was opened from a notification (when app was terminated)
  RemoteMessage? initialMessage = await messaging.getInitialMessage();
  if (initialMessage != null) {
    if (initialMessage.data['type'] == 'user_compensation') {
      debugPrint(
        '[COMPENSATION_PUSH] Cold start from compensation notification '
        'compensationId=${initialMessage.data['compensationId']} '
        'amount=${initialMessage.data['amount']}',
      );
    }
    
    _handleNotificationTap(initialMessage.data);
  }
  
}

void _startCompensationDebugListener(User? user) {
  if (user == null) {
    if (_compensationDebugUserId != null) {
      debugPrint('[COMPENSATION_DEBUG] Stopping listener: user signed out');
    }
    _compensationDebugSubscription?.cancel();
    _compensationDebugSubscription = null;
    _compensationDebugUserId = null;
    _seenCompensationDebugIds.clear();
    _compensationDebugInitialSnapshotComplete = false;
    return;
  }

  if (_compensationDebugUserId == user.uid && _compensationDebugSubscription != null) {
    return;
  }

  _compensationDebugSubscription?.cancel();
  _compensationDebugUserId = user.uid;
  _seenCompensationDebugIds.clear();
  _compensationDebugInitialSnapshotComplete = false;
  debugPrint('[COMPENSATION_DEBUG] Listening to UserCompensations for userId=${user.uid}');

  _compensationDebugSubscription = FirebaseFirestore.instance
      .collection('UserCompensations')
      .where('userId', isEqualTo: user.uid)
      .snapshots()
      .listen((snapshot) {
    debugPrint('[COMPENSATION_DEBUG] Snapshot docs=${snapshot.docs.length} changes=${snapshot.docChanges.length}');
    for (final change in snapshot.docChanges) {
      if (change.type != DocumentChangeType.added) continue;
      final docId = change.doc.id;
      if (_seenCompensationDebugIds.contains(docId)) continue;
      _seenCompensationDebugIds.add(docId);
      final data = change.doc.data() ?? <String, dynamic>{};
      debugPrint(
        '[COMPENSATION_DEBUG] Compensation doc seen '
        'id=$docId amount=${data['amount']} type=${data['type']} '
        'pushSent=${data['pushSent']} emailSent=${data['emailSent']} '
        'createdAt=${data['createdAt']}',
      );
      if (_compensationDebugInitialSnapshotComplete) {
        _showCompensationLocalNotificationFromDoc(docId, data);
      } else {
        debugPrint('[COMPENSATION_DEBUG] Skipping local notification for existing compensation id=$docId');
      }
    }
    _compensationDebugInitialSnapshotComplete = true;
  }, onError: (error) {
    debugPrint('[COMPENSATION_DEBUG] Listener error: $error');
  });
}

Future<void> _showCompensationLocalNotificationFromDoc(
  String compensationId,
  Map<String, dynamic> data,
) async {
  final amount = (data['amount'] as num?)?.toDouble() ?? 0.0;
  final reason = (data['reason'] ?? data['description'] ?? '').toString().trim();
  final title = 'Compensation received';
  final body = reason.isNotEmpty
      ? '₱${amount.toStringAsFixed(2)} was credited to your XICAR wallet. Reason: $reason'
      : '₱${amount.toStringAsFixed(2)} was credited to your XICAR wallet.';

  const androidDetails = AndroidNotificationDetails(
    'admin_notifications',
    'Admin Notifications',
    channelDescription: 'Notifications from XICAR Admin',
    importance: Importance.high,
    priority: Priority.high,
    showWhen: true,
    playSound: true,
    enableVibration: true,
    icon: '@mipmap/ic_launcher',
  );

  const iosDetails = DarwinNotificationDetails(
    presentAlert: true,
    presentBadge: true,
    presentSound: true,
    sound: 'default',
  );

  const details = NotificationDetails(
    android: androidDetails,
    iOS: iosDetails,
  );

  debugPrint('[COMPENSATION_DEBUG] Showing Firestore fallback local notification id=$compensationId amount=$amount');
  await flutterLocalNotificationsPlugin.show(
    compensationId.hashCode,
    title,
    body,
    details,
    payload: 'compensation:$compensationId',
  );
  debugPrint('[COMPENSATION_DEBUG] Firestore fallback local notification show() completed id=$compensationId');
}

// Handle notification tap - navigate based on notification type
void _handleNotificationTap(Map<String, dynamic> data) {
  final notificationType = data['type'];
  if (notificationType == 'user_compensation') {
    debugPrint(
      '[COMPENSATION_PUSH] Compensation notification tap handled '
      'compensationId=${data['compensationId']} amount=${data['amount']}',
    );
    return;
  }
  
  // Handle booking-related notifications
  if (data['bookingId'] != null) {
    final bookingId = data['bookingId'];
    // Booking flow navigation is handled by the app's real-time listeners
  }
  
  // Handle admin notification types
  switch (notificationType) {
    case 'update_reminder':
      break;
    case 'promotion':
      break;
    case 'announcement':
    case 'maintenance':
    case 'general':
    case 'admin':
      break;
    default:
      break;
  }
}

/// Navigate from local notification tap
/// Payload format: 'chat:bookingId' or 'ride:bookingId'
void _navigateFromNotification(String payload) async {
  try {
    String type = 'ride';
    String bookingId = payload;
    
    if (payload.contains(':')) {
      type = payload.split(':')[0];
      bookingId = payload.split(':')[1];
    }

    if (type == 'compensation') {
      debugPrint('[COMPENSATION_PUSH] Local compensation notification tapped compensationId=$bookingId');
      return;
    }
    
    final bookingDoc = await FirebaseFirestore.instance
        .collection('bookings')
        .doc(bookingId)
        .get();
    
    if (!bookingDoc.exists) return;
    final booking = {'id': bookingDoc.id, ...bookingDoc.data()!};
    
    if (type == 'chat') {
      // Chat notification → open MessagesScreen
      final riderId = booking['riderId'];
      Map<String, dynamic> riderData = {};
      if (riderId != null) {
        final riderDoc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(riderId)
            .get();
        if (riderDoc.exists) {
          riderData = {'id': riderDoc.id, ...riderDoc.data()!};
        }
      }
      navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => MessagesScreen(
            booking: booking,
            riderData: riderData,
          ),
        ),
      );
    } else {
      // Ride status notification → open BookingFlowScreen
      final pickupLat = (booking['pickupLat'] ?? booking['pickupLatitude'] ?? 14.5995).toDouble();
      final pickupLng = (booking['pickupLng'] ?? booking['pickupLongitude'] ?? 120.9842).toDouble();
      final destLat = (booking['destLat'] ?? booking['destLatitude'] ?? booking['destinationLatitude'] ?? 14.6042).toDouble();
      final destLng = (booking['destLng'] ?? booking['destLongitude'] ?? booking['destinationLongitude'] ?? 120.9822).toDouble();
      final fare = (booking['fare'] ?? 0.0).toDouble();

      // If a BookingFlowScreen for this same booking is already on the stack
      // (e.g. user tapped Book Now and is already on the live tracking screen),
      // don't push another one — that's what was making the back button look
      // like it was "opening a new homepage" (because there were two stacked
      // booking screens above the actual home).
      bool alreadyOpen = false;
      navigatorKey.currentState?.popUntil((route) {
        if (route.settings.name == 'booking_flow_$bookingId') {
          alreadyOpen = true;
        }
        return true; // never actually pop
      });
      if (alreadyOpen) return;

      navigatorKey.currentState?.push(
        MaterialPageRoute(
          settings: RouteSettings(name: 'booking_flow_$bookingId'),
          builder: (_) => BookingFlowScreen(
            bookingId: bookingId,
            pickupLocation: booking['pickupLocation']?.toString() ?? 'Pickup',
            destination: booking['destination']?.toString() ?? 'Destination',
            pickupLat: pickupLat,
            pickupLng: pickupLng,
            destLat: destLat,
            destLng: destLng,
            fare: fare,
            estimatedTime: booking['estimatedTime']?.toString() ?? '',
          ),
        ),
      );
    }
  } catch (e) {
  }
}

// Show local notification for foreground messages
Future<void> _showLocalNotification(RemoteMessage message) async {
  // Determine channel based on notification type
  final notificationType = message.data['type'] ?? 'default';
  String channelId = 'scheduled_bookings';
  String channelName = 'Scheduled Bookings';
  String channelDescription = 'Notifications for your scheduled rides';
  
  if (notificationType == 'order_accepted' || notificationType == 'new_booking') {
    channelId = 'booking_updates';
    channelName = 'Booking Updates';
    channelDescription = 'Real-time updates about your bookings';
  } else if (notificationType == 'update_reminder' || 
             notificationType == 'promotion' || 
             notificationType == 'announcement' ||
             notificationType == 'maintenance' ||
             notificationType == 'user_compensation' ||
             notificationType == 'general' ||
             notificationType == 'admin') {
    // Admin notifications from admin panel
    channelId = 'admin_notifications';
    channelName = 'Admin Notifications';
    channelDescription = 'Notifications from XICAR Admin';
  }
  
  final AndroidNotificationDetails androidPlatformChannelSpecifics =
      AndroidNotificationDetails(
    channelId,
    channelName,
    channelDescription: channelDescription,
    importance: Importance.high,
    priority: Priority.high,
    showWhen: true,
    playSound: true,
    enableVibration: true,
    icon: '@mipmap/ic_launcher',
  );
  
  // iOS notification settings
  const DarwinNotificationDetails iOSPlatformChannelSpecifics =
      DarwinNotificationDetails(
    presentAlert: true,
    presentBadge: true,
    presentSound: true,
    sound: 'default',
  );
  
  final NotificationDetails platformChannelSpecifics =
      NotificationDetails(
        android: androidPlatformChannelSpecifics,
        iOS: iOSPlatformChannelSpecifics,
      );
  
  final localPayload = notificationType == 'user_compensation'
      ? 'compensation:${message.data['compensationId'] ?? ''}'
      : message.data['bookingId'];

  if (notificationType == 'user_compensation') {
    debugPrint(
      '[COMPENSATION_PUSH] Showing local notification '
      'channel=$channelId compensationId=${message.data['compensationId']} '
      'amount=${message.data['amount']}',
    );
  }

  await flutterLocalNotificationsPlugin.show(
    message.hashCode,
    message.notification?.title ?? 'Xicar',
    message.notification?.body ?? 'You have a new notification',
    platformChannelSpecifics,
    payload: localPayload,
  );

  if (notificationType == 'user_compensation') {
    debugPrint('[COMPENSATION_PUSH] Local notification show() completed');
  }
}

// Show notification from data-only FCM messages (no notification key)
Future<void> _showDataOnlyNotification(RemoteMessage message) async {
  final title = message.data['title'] ?? 'Xicar';
  final body = message.data['body'] ?? 'You have a new message';

  const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
    'chat_channel',
    'Chat Messages',
    channelDescription: 'Live chat and support messages',
    importance: Importance.high,
    priority: Priority.high,
    showWhen: true,
    playSound: true,
    enableVibration: true,
    icon: '@mipmap/ic_launcher',
  );

  const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
    presentAlert: true,
    presentBadge: true,
    presentSound: true,
    sound: 'default',
  );

  const NotificationDetails details = NotificationDetails(
    android: androidDetails,
    iOS: iosDetails,
  );

  await flutterLocalNotificationsPlugin.show(
    message.hashCode,
    title,
    body,
    details,
    payload: message.data['chatId'],
  );
}

class XicarApp extends StatefulWidget {
  const XicarApp({super.key});

  @override
  State<XicarApp> createState() => _XicarAppState();
}

class _XicarAppState extends State<XicarApp> {
  bool _blocked = false;
  static AppLinks? _appLinks;
  static StreamSubscription? _deepLinkSub;
  // Store deep link URI received during cold start for MainScreen to pick up
  static Uri? pendingDeepLink;

  @override
  void initState() {
    super.initState();
    _initAppLevelDeepLinks();
    // Check for threats after a short delay to let freeRASP callbacks fire
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && AppSecurityService.hasCriticalThreat) {
        setState(() => _blocked = true);
      }
    });
  }

  /// Initialize deep link listener at the app level so it's ready before
  /// MainScreen exists. Referral/payment links are saved and processed
  /// once MainScreen is mounted.
  void _initAppLevelDeepLinks() {
    try {
      _appLinks ??= AppLinks();

      // getInitialLink for cold-start
      _appLinks!.getInitialLink().then((uri) {
        if (uri != null) {
          pendingDeepLink = uri;
          debugPrint('[DEEPLINK] Cold-start URI saved: $uri');
        }
      }).catchError((_) {});

      // Stream for warm-start / background links
      _deepLinkSub?.cancel();
      _deepLinkSub = _appLinks!.uriLinkStream.listen((uri) {
        pendingDeepLink = uri;
        debugPrint('[DEEPLINK] Stream URI saved: $uri');
      }, onError: (_) {});
    } catch (e) {
      debugPrint('[DEEPLINK] Init error: $e');
    }
  }

  /// Called by MainScreen to consume any pending deep link.
  static Uri? consumePendingDeepLink() {
    final uri = pendingDeepLink;
    pendingDeepLink = null;
    return uri;
  }

  @override
  Widget build(BuildContext context) {
    if (_blocked) {
      return const _CompromisedDeviceApp();
    }
    return ValueListenableBuilder<XicarTheme>(
      valueListenable: ThemeService.instance.themeNotifier,
      builder: (context, theme, _) {
        return MaterialApp(
          title: 'Xicar',
          navigatorKey: navigatorKey,
          theme: ThemeService.buildThemeData(),
          home: MaintenanceGate(
            child: VideoSplashScreen(
              nextScreen: const AuthWrapper(),
            ),
          ),
          routes: {
            '/home': (context) => const MainScreen(),
            '/auth': (context) => const AuthScreen(),
          },
          onUnknownRoute: (settings) => MaterialPageRoute(
            builder: (_) => const AuthWrapper(),
          ),
          debugShowCheckedModeBanner: false,
        );
      },
    );
  }
}

class MaintenanceGate extends StatelessWidget {
  final Widget child;

  const MaintenanceGate({
    super.key,
    required this.child,
  });

  String get _configDocId {
    if (!kIsWeb && Platform.isIOS) return 'app_maintenance_user_ios';
    return 'app_maintenance_user_android';
  }

  bool _isMaintenanceActive(Map<String, dynamic> data) {
    final enabled = data['enabled'] == true;
    if (!enabled) return false;

    final isScheduled = data['isScheduled'] == true;
    if (!isScheduled) return true;

    final start = DateTime.tryParse((data['scheduledStartTime'] ?? '').toString());
    final end = DateTime.tryParse((data['scheduledEndTime'] ?? '').toString());
    final now = DateTime.now();

    if (start == null && end == null) return true;
    if (start != null && now.isBefore(start)) return false;
    if (end != null && now.isAfter(end)) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('config')
          .doc(_configDocId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Color(0xFFF9FAFB),
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError || !snapshot.hasData || !snapshot.data!.exists) {
          return child;
        }

        final data = snapshot.data!.data() ?? <String, dynamic>{};
        if (!_isMaintenanceActive(data)) {
          return child;
        }

        return MaintenanceModeScreen(
          message: (data['maintenanceMessage'] ?? '').toString(),
          estimatedDuration: (data['estimatedDuration'] ?? '').toString(),
        );
      },
    );
  }
}

class MaintenanceModeScreen extends StatelessWidget {
  final String message;
  final String estimatedDuration;

  const MaintenanceModeScreen({
    super.key,
    required this.message,
    required this.estimatedDuration,
  });

  @override
  Widget build(BuildContext context) {
    final displayMessage = message.trim().isEmpty
        ? 'We are making XICAR better for you.'
        : message.trim();

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFF9FAFB),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 180,
                    height: 180,
                    child: Lottie.asset(
                      'assets/images/HbK5GeieKT.json',
                      repeat: true,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 34),
                  const Text(
                    'Maintenance Mode',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 34,
                      height: 1.08,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF101827),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    displayMessage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      height: 1.35,
                      letterSpacing: 4,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF5B6472),
                    ),
                  ),
                  if (estimatedDuration.trim().isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      'Estimated duration: ${estimatedDuration.trim()}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF7A8493),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  late PageController _pageController;
  StreamSubscription? _deepLinkSubscription;
  
  /// Completes when the app update check (and optional modal) finishes.
  /// HomeScreen awaits this before showing the fare overlay.
  static Completer<void> updateCheckCompleter = Completer<void>();
  /// Completes when the welcome modal check finishes (shown and dismissed, or not needed).
  static Completer<void> welcomeCheckCompleter = Completer<void>();
  bool _handlingReferral = false; // Guard against duplicate referral processing
  bool _handlingGiftCard = false; // Guard against duplicate gift card processing
  /// Set by HomeScreen when a booking payment WebView is open, checked by deep link handler.
  static bool isBookingPaymentInProgress = false;
  /// Callback set by WebView — deep link handler calls this to signal payment success during booking.
  static void Function()? onBookingPaymentDeepLinkSuccess;
  /// Set true when deep link confirms booking payment success (so post-WebView code skips polling).
  static bool bookingPaymentConfirmedByDeepLink = false;

  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Reset the completer for fresh update check (handles hot restart)
    updateCheckCompleter = Completer<void>();
    welcomeCheckCompleter = Completer<void>();
    _pageController = PageController();
    _screens = [
      HomeScreen(
        onSwitchToOrders: () => _switchToTab(1),
        onSwitchToWallet: () => _switchToTab(2),
      ),
      const OrdersScreen(),
      const WalletScreen(),
      const SettingsScreen(),
    ];
    
    // Initialize deep link handling — deferred to post-frame to avoid cold-start race
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initDeepLinkListener();
      _checkForAppUpdate();
      _checkPendingPaymentRecovery(); // Check for payment crash recovery
    });
    
    // Resume global trip tracking if user has an active booking
    GlobalTripTracker.instance.resumeIfActiveBooking();
    
    // Show login success dialog if just logged in
    _checkAndShowLoginSuccess();
  }
  
  // Check if user just logged in and handle pending referrals
  Future<void> _checkAndShowLoginSuccess() async {
    final prefs = await SharedPreferences.getInstance();
    final justLoggedIn = prefs.getBool('just_logged_in') ?? false;
    
    if (justLoggedIn) {
      // Clear the flag immediately
      await prefs.setBool('just_logged_in', false);
      
      // Check for pending referral from deep link
      _applyPendingReferral();
    } else {
      // Even if not just logged in, check for pending referral (link clicked while logged in)
      _applyPendingReferral();
    }
  }

  // Apply any pending referral code saved from a deep link before login
  Future<void> _applyPendingReferral() async {
    try {
      final code = await ReferralService.consumePendingReferral();
      if (code != null && code.isNotEmpty) {
        // Skip if already handling a referral from deep link
        if (_handlingReferral) return;
        _handlingReferral = true;
        
        // Small delay to let the homepage settle before showing modal
        await Future.delayed(const Duration(milliseconds: 500));
        if (!mounted) {
          _handlingReferral = false;
          return;
        }
        await showReferralLoadingModal(
          context,
          action: () => ReferralService.applyReferralFromLink(code),
        );
        _handlingReferral = false;
      }
    } catch (_) {
      _handlingReferral = false;
    }

    // After referral, also redeem any pending gift card code
    await _applyPendingGiftCard();
  }

  // Redeem any pending gift code saved from a deep link before login
  Future<void> _applyPendingGiftCard() async {
    try {
      final code = await GiftCardService.consumePendingGiftCode();
      if (code == null || code.isEmpty) return;
      if (_handlingGiftCard) return;
      _handlingGiftCard = true;

      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) {
        _handlingGiftCard = false;
        return;
      }
      _switchToTab(2);
      await showGiftCardRedeemModal(
        context,
        action: () => GiftCardService.redeemGiftCode(code),
      );
      _handlingGiftCard = false;
    } catch (_) {
      _handlingGiftCard = false;
    }
  }

  /// Check for and recover any payment that was in-flight when the app crashed.
  /// This ensures users don't lose money if WebView closes unexpectedly.
  Future<void> _checkPendingPaymentRecovery() async {
    // elliecode — Dont touch this shit. Some users PAY (GCash/Maya/QRPH) then
    // close the app before the booking is created. On every open we ask the
    // backend if their saved payment was actually paid; if so we PROMPT them to
    // continue and only then create the booking (no silent/duplicate bookings).
    try {
      debugPrint('[STARTUP] checking for pending payment recovery...');
      final paidPayment = await PaymentRecoveryService.getPaidPendingPayment();
      if (paidPayment == null || !mounted) return;

      final amount = (paidPayment['amount'] as num?)?.toDouble() ?? 0.0;
      final destination = (paidPayment['destination'] as String?) ?? '';

      final proceed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Colors.green[600]),
              const SizedBox(width: 10),
              const Expanded(child: Text('Payment Found', style: TextStyle(fontSize: 18))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "You've already paid for your booking, but the app was closed before it was confirmed.",
                style: TextStyle(fontSize: 15),
              ),
              const SizedBox(height: 12),
              if (destination.isNotEmpty)
                Text('To: $destination', style: TextStyle(fontSize: 13, color: Colors.grey[600])),
              if (amount > 0)
                Text('Paid: ₱${amount.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Text('Continue to confirm your ride now.',
                  style: TextStyle(fontSize: 13, color: Colors.grey[600])),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Later')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[600],
                foregroundColor: Colors.white,
              ),
              child: const Text('Continue'),
            ),
          ],
        ),
      );

      if (proceed != true || !mounted) return; // keep pending — prompt again next open

      // Show a brief loading while we create the booking.
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
      try {
        await PaymentRecoveryService.completeRecoveredBooking(paidPayment);
      } finally {
        if (mounted && Navigator.canPop(context)) Navigator.pop(context); // close loader
      }
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white),
              SizedBox(width: 12),
              Expanded(child: Text('Your ride is confirmed! Check Orders.', style: TextStyle(fontSize: 14))),
            ],
          ),
          backgroundColor: Colors.green[600],
          duration: const Duration(seconds: 5),
          behavior: SnackBarBehavior.floating,
        ),
      );
      Future.delayed(const Duration(milliseconds: 500), () => _switchToTab(1));
    } catch (e) {
      debugPrint('[STARTUP] payment recovery error: $e');
    }
  }
  
  // elliecode — Auto-detect a newer version from the store and force an update.
  // Android handles its own blocking UI (Play in-app immediate); iOS returns
  // info so we show the forced modal that opens the App Store.
  Future<void> _checkForAppUpdate() async {
    try {
      final info = await AppUpdateService.checkStoreForUpdate();
      if (info.updateAvailable && mounted) {
        await showUpdateModal(context, info: info);
      }
    } catch (_) {} finally {
      if (!updateCheckCompleter.isCompleted) {
        updateCheckCompleter.complete();
      }
    }
  }
  
  
  void _switchToTab(int index) {
    setState(() {
      _currentIndex = index;
    });
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  // Initialize deep link listener for payment redirects
  Future<void> _initDeepLinkListener() async {
    try {
      // 1. Consume any pending deep link saved by _XicarAppState during cold start
      final pendingUri = _XicarAppState.consumePendingDeepLink();
      if (pendingUri != null) {
        final prefs = await SharedPreferences.getInstance();
        final lastHandled = prefs.getString('last_handled_deep_link');
        final uriStr = pendingUri.toString();
        if (lastHandled != uriStr) {
          await prefs.setString('last_handled_deep_link', uriStr);
          _handleDeepLink(pendingUri);
        }
      }

      // 2. Listen for future deep links while app is running
      final appLinks = _XicarAppState._appLinks;
      if (appLinks != null) {
        _deepLinkSubscription?.cancel();
        _deepLinkSubscription = appLinks.uriLinkStream.listen((Uri uri) {
          _handleDeepLink(uri);
        }, onError: (err) {});
      }

      // Check clipboard for referral code (from web page, first launch only)
      await ReferralService.checkClipboardForReferral();
    } catch (e) {
      debugPrint('[DEEPLINK] MainScreen init error: $e');
    }
  }
  
  // Handle payment redirect deep links
  void _handleDeepLink(Uri uri) {
    
    // Handle https://web.xicar.net/refer/CODE referral links
    if (uri.scheme == 'https' && uri.host == 'web.xicar.net' && uri.pathSegments.isNotEmpty && uri.pathSegments.first == 'refer') {
      if (uri.pathSegments.length >= 2) {
        final code = uri.pathSegments[1];
        _handleReferralLink(code);
      }
      return;
    }

    // Handle https://web.xicar.net/gift/CODE gift card links
    if (uri.scheme == 'https' && uri.host == 'web.xicar.net' && uri.pathSegments.isNotEmpty && uri.pathSegments.first == 'gift') {
      if (uri.pathSegments.length >= 2) {
        final code = uri.pathSegments[1];
        _handleGiftCardLink(code);
      }
      return;
    }

    // Handle https://apixicar.xicar.net/payment/* universal links (AASA)
    if (uri.scheme == 'https' && uri.host == 'apixicar.xicar.net' && uri.pathSegments.isNotEmpty && uri.pathSegments.first == 'payment') {
      if (uri.pathSegments.length >= 2) {
        final action = uri.pathSegments[1]; // success, failed, cancelled, booking-success, etc.
        
        // During booking: AASA intercepts the redirect before WebView can see it.
        // Signal the WebView callback so it can close and process the payment.
        if (_MainScreenState.isBookingPaymentInProgress) {
          if (action == 'success' || action == 'booking-success') {
            debugPrint('[DEEPLINK] Payment success during booking — signaling WebView callback');
            _MainScreenState.onBookingPaymentDeepLinkSuccess?.call();
          } else {
            debugPrint('[DEEPLINK] Payment $action during booking — ignored');
          }
          return;
        }
        
        final orderId = uri.queryParameters['order_id'];
        if (action == 'success') {
          _handlePaymentSuccess(orderId);
        } else if (action == 'failed' || action == 'cancelled') {
          _handlePaymentFailure(orderId);
        }
      }
      return;
    }

    if (uri.scheme == 'xicar') {
      final path = uri.host; // payment-success, payment-failed, booking-payment-success, or refer
      
      // Handle xicar://refer/CODE custom scheme referral links
      if (path == 'refer' && uri.pathSegments.isNotEmpty) {
        _handleReferralLink(uri.pathSegments.first);
        return;
      }

      // Handle xicar://gift/CODE custom scheme gift card links
      if (path == 'gift' && uri.pathSegments.isNotEmpty) {
        _handleGiftCardLink(uri.pathSegments.first);
        return;
      }
      
      // During booking: signal WebView callback for success
      if (_MainScreenState.isBookingPaymentInProgress) {
        if (path == 'payment-success' || path == 'booking-payment-success') {
          debugPrint('[DEEPLINK] Payment success scheme during booking — signaling WebView callback');
          _MainScreenState.onBookingPaymentDeepLinkSuccess?.call();
        } else {
          debugPrint('[DEEPLINK] Payment $path during booking — ignored');
        }
        return;
      }
      
      final orderId = uri.queryParameters['order_id'];
      
      if (path == 'payment-success') {
        _handlePaymentSuccess(orderId);
      } else if (path == 'payment-failed') {
        _handlePaymentFailure(orderId);
      }
    }
  }

  // Handle referral deep link
  Future<void> _handleReferralLink(String code) async {
    // Prevent duplicate handling (both getInitialLink and uriLinkStream can fire on cold start)
    if (_handlingReferral) return;
    _handlingReferral = true;
    
    try {
      // Brief delay to let UI settle before showing modal
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) {
        _handlingReferral = false;
        return;
      }
      // Show loading modal immediately, runs Firestore logic inside
      await showReferralLoadingModal(
        context,
        action: () => ReferralService.applyReferralFromLink(code),
      );
    } catch (e) {
      debugPrint('[REFERRAL] Error handling referral link: $e');
    } finally {
      _handlingReferral = false;
    }
  }
  
  // Handle gift card deep link (web.xicar.net/gift/CODE)
  Future<void> _handleGiftCardLink(String code) async {
    if (_handlingGiftCard) return;
    _handlingGiftCard = true;

    try {
      // If user is not logged in, save the code for later and bail.
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        await GiftCardService.savePendingGiftCode(code);
        debugPrint('[GIFT] User not logged in — saved pending gift code: $code');
        return;
      }

      // Brief delay to let UI settle before showing modal
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) {
        _handlingGiftCard = false;
        return;
      }

      // Switch to wallet tab so the user sees the new balance after redemption
      _switchToTab(2);

      await showGiftCardRedeemModal(
        context,
        action: () => GiftCardService.redeemGiftCode(code),
      );
    } catch (e) {
      debugPrint('[GIFT] Error handling gift card link: $e');
    } finally {
      _handlingGiftCard = false;
    }
  }
  
  // Handle successful payment
  Future<void> _handlePaymentSuccess(String? orderId) async {
    
    // Switch to wallet tab to show updated balance
    _switchToTab(2);
    
    // Show success message
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Payment successful! Your wallet has been topped up.',
                  style: TextStyle(fontSize: 15),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.green[600],
          duration: Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    
    // Update payment status in Firestore if orderId is available
    if (orderId != null && orderId.isNotEmpty) {
      try {
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          await FirebaseFirestore.instance
              .collection('Payments')
              .doc(orderId)
              .update({
            'status': 'completed',
            'completedAt': FieldValue.serverTimestamp(),
          });
        }
      } catch (e) {
      }
    }
  }
  
  // Handle failed payment
  void _handlePaymentFailure(String? orderId) {
    
    // Stay on wallet tab
    _switchToTab(2);
    
    // Show error message
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.error, color: Colors.white),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Payment failed. Please try again.',
                  style: TextStyle(fontSize: 15),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.red[600],
          duration: Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _deepLinkSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPendingPaymentRecovery();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: PageView(
              controller: _pageController,
              physics: NeverScrollableScrollPhysics(),
              onPageChanged: (index) {
                setState(() {
                  _currentIndex = index;
                });
              },
              children: _screens,
            ),
          ),
          const ActiveBookingCards(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.grey.withValues(alpha: 0.3),
              spreadRadius: 1,
              blurRadius: 5,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
          ),
          child: BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (index) {
              setState(() {
                _currentIndex = index;
              });
              _pageController.animateToPage(
                index,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
              );
            },
            type: BottomNavigationBarType.fixed,
            backgroundColor: Colors.white,
            selectedItemColor: ThemeService.c600,
            unselectedItemColor: Colors.grey[600],
            selectedFontSize: 12,
            unselectedFontSize: 12,
            elevation: 0,
            items: [
              _buildAnimatedNavItem(Icons.home_outlined, Icons.home, 'Home', 0),
              _buildAnimatedNavItem(Icons.format_list_bulleted, Icons.format_list_bulleted, 'Orders', 1),
              _buildAnimatedNavItem(Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Wallet', 2),
              _buildAnimatedNavItem(Icons.person_outline, Icons.person, 'Settings', 3),
            ],
          ),
        ),
      ),
    );
  }

  BottomNavigationBarItem _buildAnimatedNavItem(IconData icon, IconData activeIcon, String label, int index) {
    final isSelected = _currentIndex == index;
    return BottomNavigationBarItem(
      icon: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1.0, end: isSelected ? 1.25 : 1.0),
        duration: const Duration(milliseconds: 300),
        curve: Curves.elasticOut,
        builder: (context, scale, child) {
          return Transform.scale(
            scale: scale,
            child: Icon(icon, size: 24),
          );
        },
      ),
      activeIcon: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.8, end: 1.0),
        duration: const Duration(milliseconds: 400),
        curve: Curves.elasticOut,
        builder: (context, scale, child) {
          return Transform.scale(
            scale: scale * 1.15,
            child: Icon(activeIcon, size: 24),
          );
        },
      ),
      label: label,
    );
  }
}

class HomeScreen extends StatefulWidget {
  final VoidCallback? onSwitchToOrders;
  final VoidCallback? onSwitchToWallet;
  
  const HomeScreen({super.key, this.onSwitchToOrders, this.onSwitchToWallet});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with AutomaticKeepAliveClientMixin, WidgetsBindingObserver, SingleTickerProviderStateMixin {
  String _pickupLocation = 'Your current location';
  String _destination = 'Where would you like to go?';
  LocationData? _pickupLatLng;
  LocationData? _destinationLatLng;
  String _pickupDetails = ''; // Pickup instructions/details
  String _destinationDetails = ''; // Destination instructions/details
  List<String> _stopAddresses = []; // Multiple stop addresses
  List<LocationData> _stops = []; // Multiple stop coordinates
  bool _isGettingLocation = false;
  List<Map<String, dynamic>> _recentDestinations = [];
  List<Map<String, dynamic>> _allRecentDestinations = []; // Store all recent trips
  bool _isLoadingRecents = true;
  bool _hasLoadedRecents = false; // Cache flag to prevent re-loading
  int _recentPageIndex = 0; // Current page for recent destinations
  final int _recentsPerPage = 3; // Show 3 recent trips at a time
  GoogleMapController? _previewGoogleMapController; // Google Maps controller for preview map
  List<LatLng> _fullPreviewRoute = []; // Store full route for preview map
  List<LatLng> _stopRoute = []; // Store stop route separately
  bool _hasDrawnRoute = false; // Track if route has been drawn
  bool _isStopsCollapsed = false; // Track if stops section is collapsed in home screen
  // Track fare calculation loading state
  FareBreakdown? _previewFareBreakdown; // Store calculated fare for preview display
  double? _actualRouteDistanceKm; // Store actual road distance from Directions API
  bool _isCalculatingFare = false; // Track fare calculation loading state
  VoucherResult? _previewAutoPromo; // Pre-fetched auto-apply promotion for preview
  bool _showFareOverlay = false; // Track if fare breakdown overlay should be shown
  late AnimationController _fareOverlayController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;
  String? _currentPaymentId; // Store current payment ID for status checking
  String? _currentMayaRequestRef; // Maya requestReferenceNumber for current session (≤36 chars, Maya requirement)
  bool _awaitingExternalPayment = false; // Track when user is in external payment app (Maya/GCash)
  double _unpaidCancellationFees = 0.0; // Track unpaid cancellation fees
  bool _isLoadingCancellationFees = true; // Track loading state for fees
  StreamSubscription? _cancellationFeesSubscription; // Real-time listener for fees
  double _walletBalance = 0.0; // Track wallet balance
  double _rewardPoints = 0.0; // Track reward/rebate points
  double _mainReferralWalletBalance = 0.0; // Track referral wallet balance
  bool _isReferredUser = false; // True if user was referred by someone
  StreamSubscription? _walletBalanceSubscription; // Real-time listener for wallet balance
  List<Map<String, dynamic>> _savedRides = []; // Store saved rides
  bool _isLoadingSavedRides = true; // Track loading state for saved rides
  StreamSubscription? _savedRidesSubscription; // Real-time listener for saved rides
  StreamSubscription? _recentDestinationsSubscription; // Real-time listener for recent trips
  List<VoucherResult> _selectedVouchers = []; // User-selected vouchers from settings
  String? _profileImageUrl; // Cached profile image URL
  StreamSubscription? _profileSubscription; // Real-time listener for profile image

  // Persisted modal state across rebuilds (prevents payment method reset on parent setState)
  Map<String, dynamic>? _bookingModalState;

  // Persisted voucher/points state across modal open/close (prevents reset on swipe-down)
  List<VoucherResult> _persistedAppliedVouchers = [];
  double _persistedVoucherDiscount = 0.0;
  List<VoucherResult> _persistedAutoPromotions = [];
  bool _persistedUsePoints = false;
  double _persistedPointsToUse = 0.0;
  double _persistedPointsDiscount = 0.0;
  bool _persistedUseReferralWallet = false;
  double _persistedReferralWalletDiscount = 0.0;
  bool _userExplicitlyRemovedVoucher = false; // Track if user intentionally removed voucher

  @override
  bool get wantKeepAlive => true; // Keep state alive when switching tabs

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this); // Add lifecycle observer
    
    // Initialize animation controller for fare overlay
    _fareOverlayController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );
    
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _fareOverlayController, curve: Curves.easeInOut),
    );
    
    _scaleAnimation = Tween<double>(begin: 0.9, end: 1.0).animate(
      CurvedAnimation(parent: _fareOverlayController, curve: Curves.easeOutBack),
    );
    
    _loadSavedLocations();
    _getCurrentLocation();
    _setupRealtimeRecentDestinations(); // Real-time listener for recent trips
    _setupRealtimeCancellationFees(); // Real-time listener instead of one-time load
    _setupRealtimeWalletBalance(); // Real-time listener for wallet balance
    _setupRealtimeSavedRides(); // Real-time listener for saved rides
    _loadSelectedVouchers(); // Load user-selected vouchers from settings
    _setupProfileListener(); // Real-time profile image listener
    RebatePointsService.loadSettings(); // Load dynamic rebate settings from admin
    _checkAndShowWelcome();
    _checkAndShowFareBreakdown();
  }
  
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this); // Remove lifecycle observer
    _fareOverlayController.dispose();
    _cancellationFeesSubscription?.cancel(); // Cancel real-time listener
    _walletBalanceSubscription?.cancel(); // Cancel wallet balance listener
    _savedRidesSubscription?.cancel(); // Cancel saved rides listener
    _recentDestinationsSubscription?.cancel(); // Cancel recent trips listener
    _profileSubscription?.cancel(); // Cancel profile image listener
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    
    // When app resumes from external payment app (Maya/GCash), trigger rebuild
    if (state == AppLifecycleState.resumed && _awaitingExternalPayment) {
      setState(() {
        _awaitingExternalPayment = false;
      });
    }
    
    // When app is paused (goes to background) or detached (closed)
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _clearDestination();
    }
  }

  void _setupProfileListener() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    _profileSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && mounted) {
        setState(() {
          _profileImageUrl = snapshot.data()?['profileImageUrl'] as String?;
        });
      }
    });
  }

  /// Load user-selected vouchers from SharedPreferences
  Future<void> _loadSelectedVouchers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedJson = prefs.getString('selected_vouchers');
      if (savedJson != null && savedJson.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(savedJson);
        final vouchers = <VoucherResult>[];
        for (final item in decoded) {
          final map = item as Map<String, dynamic>;
          vouchers.add(VoucherResult.valid(
            voucherId: map['voucherId'] as String? ?? '',
            title: map['title'] as String? ?? 'Voucher',
            discountType: map['discountType'] as String? ?? 'percentage',
            discountValue: (map['discountValue'] as num?)?.toDouble() ?? 0,
            discountAmount: 0, // Will be recalculated with actual fare
            message: 'Loaded',
            voucher: map['voucher'] != null ? Map<String, dynamic>.from(map['voucher'] as Map) : {},
            maximumDiscount: (map['maximumDiscount'] as num?)?.toDouble(),
            minimumAmount: (map['minimumAmount'] as num?)?.toDouble(),
          ));
        }
        setState(() {
          _selectedVouchers = vouchers;
        });
      }
    } catch (e) {
    }
  }

  // Get dynamic greeting based on time of day
  String _getGreeting() {
    final hour = DateTime.now().hour;
    
    if (hour >= 0 && hour < 12) {
      return 'Good Morning! 👋';
    } else if (hour >= 12 && hour < 17) {
      return 'Good Afternoon! 👋';
    } else if (hour >= 17 && hour < 21) {
      return 'Good Evening! 🌆';
    } else {
      return 'Good Night! 🌙';
    }
  }
  
  // Load saved pickup location from SharedPreferences (destination is NOT persisted)
  Future<void> _loadSavedLocations() async {
    final prefs = await SharedPreferences.getInstance();
    
    // Clear ALL saved locations on app launch (fresh start every time)
    await prefs.remove('saved_pickup_location');
    await prefs.remove('saved_pickup_lat');
    await prefs.remove('saved_pickup_lng');
    await prefs.remove('saved_destination');
    await prefs.remove('saved_dest_lat');
    await prefs.remove('saved_dest_lng');
    
    // Both pickup and destination start empty on app restart
  }
  
  // Save pickup location to SharedPreferences (destination is NOT persisted between sessions)
  Future<void> _saveLocations() async {
    // Pickup and destination are NOT persisted — always fresh on app restart
  }
  
  // Clear destination from SharedPreferences when app is closed
  Future<void> _clearDestination() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('saved_destination');
      await prefs.remove('saved_dest_lat');
      await prefs.remove('saved_dest_lng');
    } catch (e) {
    }
  }
  
  @override
  void deactivate() {
    _saveLocations(); // Save when leaving the screen
    super.deactivate();
  }

  // Real-time listener for recent destinations/trips
  void _setupRealtimeRecentDestinations() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() {
        _isLoadingRecents = false;
      });
      return;
    }

    _recentDestinationsSubscription?.cancel();
    _recentDestinationsSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('booking_history')
        .orderBy('timestamp', descending: true)
        .limit(20)
        .snapshots()
        .listen(
      (snapshot) {
        if (!mounted) return;
        final recents = snapshot.docs.map((doc) {
          final data = doc.data();
          data['id'] = doc.id;
          return data;
        }).toList();

        setState(() {
          _allRecentDestinations = recents;
          _updateDisplayedRecents();
          _isLoadingRecents = false;
          _hasLoadedRecents = true;
        });
      },
      onError: (error) {
        if (!mounted) return;
        setState(() {
          _isLoadingRecents = false;
          _hasLoadedRecents = true;
        });
      },
    );
  }

  // Setup real-time listener for unpaid cancellation fees
  void _setupRealtimeCancellationFees() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) {
        setState(() {
          _unpaidCancellationFees = 0.0;
          _isLoadingCancellationFees = false;
        });
      }
      return;
    }

    // Admin-controlled: skip if cancellation fees are globally disabled.
    try {
      final fareSnap = await FirebaseFirestore.instance
          .collection('FareSettings')
          .doc('Fare_Settings')
          .get();
      final enabled = fareSnap.data()?['cancellationFeeEnabled'];
      if (enabled != true) {
        if (mounted) {
          setState(() {
            _unpaidCancellationFees = 0.0;
            _isLoadingCancellationFees = false;
          });
        }
        return;
      }
    } catch (_) {/* fall through to listener if read fails */}

    // Cancel existing subscription before creating new one
    _cancellationFeesSubscription?.cancel();
    

    _cancellationFeesSubscription = FirebaseFirestore.instance
        .collection('CancellationFees')
        .doc(user.uid)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && mounted) {
        final data = snapshot.data();
        final amount = (data?['totalAmount'] ?? 0.0).toDouble();
        setState(() {
          _unpaidCancellationFees = amount;
          _isLoadingCancellationFees = false;
        });
      } else if (mounted) {
        setState(() {
          _unpaidCancellationFees = 0.0;
          _isLoadingCancellationFees = false;
        });
      }
    }, onError: (error) {
      if (mounted) {
        setState(() {
          _isLoadingCancellationFees = false;
        });
      }
    });
  }

  // Setup real-time listener for wallet balance
  void _setupRealtimeWalletBalance() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) {
        setState(() {
          _walletBalance = 0.0;
        });
      }
      return;
    }

    // Cancel existing subscription before creating new one
    _walletBalanceSubscription?.cancel();
    

    _walletBalanceSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && mounted) {
        final data = snapshot.data();
        final balance = (data?['walletBalance'] ?? 0.0).toDouble();
        final points = (data?['rewardPoints'] ?? 0.0).toDouble();
        final referralBalance = (data?['referralWalletBalance'] ?? 0.0).toDouble();
        final referredBy = data?['referredBy'] as String?;
        setState(() {
          _walletBalance = balance;
          _rewardPoints = points;
          _mainReferralWalletBalance = referralBalance;
          _isReferredUser = referredBy != null && referredBy.isNotEmpty;
        });
      } else if (mounted) {
        setState(() {
          _walletBalance = 0.0;
          _rewardPoints = 0.0;
        });
      }
    }, onError: (error) {
      if (mounted) {
        setState(() {
          _walletBalance = 0.0;
          _rewardPoints = 0.0;
        });
      }
    });
  }

  // Setup real-time listener for saved rides
  void _setupRealtimeSavedRides() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) {
        setState(() {
          _savedRides = [];
          _isLoadingSavedRides = false;
        });
      }
      return;
    }

    // Cancel existing subscription before creating new one
    _savedRidesSubscription?.cancel();
    

    _savedRidesSubscription = FirebaseFirestore.instance
        .collection('savedRides')
        .doc(user.uid)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && mounted) {
        final data = snapshot.data();
        final rides = List<Map<String, dynamic>>.from(data?['rides'] ?? []);
        setState(() {
          _savedRides = rides;
          _isLoadingSavedRides = false;
        });
      } else if (mounted) {
        setState(() {
          _savedRides = [];
          _isLoadingSavedRides = false;
        });
      }
    }, onError: (error) {
      if (mounted) {
        setState(() {
          _savedRides = [];
          _isLoadingSavedRides = false;
        });
      }
    });
  }

  // Update displayed recents based on current page
  void _updateDisplayedRecents() {
    final startIndex = _recentPageIndex * _recentsPerPage;
    final endIndex = (startIndex + _recentsPerPage).clamp(0, _allRecentDestinations.length);
    
    if (startIndex < _allRecentDestinations.length) {
      _recentDestinations = _allRecentDestinations.sublist(startIndex, endIndex);
    } else {
      _recentDestinations = [];
    }
  }

  // Navigate to previous recent trips
  void _navigateToPreviousRecents() {
    if (_recentPageIndex > 0) {
      setState(() {
        _recentPageIndex--;
        _updateDisplayedRecents();
      });
    }
  }

  // Navigate to next recent trips
  void _navigateToNextRecents() {
    final maxPage = (_allRecentDestinations.length / _recentsPerPage).ceil() - 1;
    if (_recentPageIndex < maxPage) {
      setState(() {
        _recentPageIndex++;
        _updateDisplayedRecents();
      });
    }
  }

  // Function to get address from coordinates.
  //
  // IMPORTANT: This MUST produce the same address string as `map_screen.dart`
  // does for the same coordinates, otherwise the pickup label on the home
  // page and the label shown inside the map picker disagree (see bug report
  // "pickup auto-set name differs from actual location name in picker").
  //
  // To stay in sync we call the Google Maps Geocoding API and parse it with
  // the same rules the map picker uses (establishment / route / sublocality
  // / locality), then fall back to the OS geocoder only if the API fails.
  Future<String> _getAddressFromCoordinates(double latitude, double longitude) async {
    // ── Primary: Google Maps Geocoding API (same as map_screen.dart) ──
    try {
      // Pass 1: prefer precise result types (street address, establishment).
      Uri url = Uri.parse(
        'https://maps.googleapis.com/maps/api/geocode/json'
        '?latlng=$latitude,$longitude'
        '&key=${ApiConfig.GOOGLE_MAPS_API_KEY}'
        '&result_type=street_address|route|premise|establishment|point_of_interest',
      );
      http.Response response = await http
          .get(url)
          .timeout(const Duration(seconds: 6));

      String? conciseAddress;
      bool hasStreetLevel = false;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['status'] == 'OK' &&
            data['results'] is List &&
            (data['results'] as List).isNotEmpty) {
          final parsed = _parseGeocodingResultForHome(data['results'][0]);
          conciseAddress = parsed.$1;
          hasStreetLevel = parsed.$2;
        }
      }

      // Pass 2: no filter — scan first 5 results for a street-level hit.
      if (!hasStreetLevel) {
        final fallbackUrl = Uri.parse(
          'https://maps.googleapis.com/maps/api/geocode/json'
          '?latlng=$latitude,$longitude'
          '&key=${ApiConfig.GOOGLE_MAPS_API_KEY}',
        );
        final fb = await http
            .get(fallbackUrl)
            .timeout(const Duration(seconds: 6));
        if (fb.statusCode == 200) {
          final fbData = json.decode(fb.body);
          final results = fbData['results'] as List? ?? [];
          for (int i = 0; i < results.length && i < 5; i++) {
            final parsed = _parseGeocodingResultForHome(results[i]);
            if (parsed.$2 && parsed.$1 != null) {
              conciseAddress = parsed.$1;
              hasStreetLevel = true;
              break;
            }
          }
          if (!hasStreetLevel && results.isNotEmpty) {
            final parsed = _parseGeocodingResultForHome(results[0]);
            if (parsed.$1 != null &&
                (conciseAddress == null ||
                    parsed.$1!.length > conciseAddress.length)) {
              conciseAddress = parsed.$1;
            }
          }
        }
      }

      if (conciseAddress != null && conciseAddress.isNotEmpty) {
        return conciseAddress;
      }
    } catch (_) {
      // Network / API error — fall through to OS geocoder.
    }

    // ── Fallback: OS geocoder (geocoding package) ──
    try {
      List<Placemark> placemarks =
          await placemarkFromCoordinates(latitude, longitude);

      if (placemarks.isNotEmpty) {
        Placemark place = placemarks.first;

        // Build a readable address
        List<String> addressParts = [];

        if (place.street != null && place.street!.isNotEmpty) {
          addressParts.add(place.street!);
        }
        if (place.subLocality != null && place.subLocality!.isNotEmpty) {
          addressParts.add(place.subLocality!);
        }
        if (place.locality != null && place.locality!.isNotEmpty) {
          addressParts.add(place.locality!);
        }
        if (place.administrativeArea != null &&
            place.administrativeArea!.isNotEmpty) {
          addressParts.add(place.administrativeArea!);
        }

        String address = addressParts.join(', ');
        return address.isNotEmpty ? address : 'Unknown location';
      }

      return 'Unknown location';
    } catch (e) {
      return '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';
    }
  }

  /// Parses a Google Maps Geocoding API result into (address, hasStreetLevel).
  /// Mirrors `_parseGeocodingResult` in `map_screen.dart` so both screens
  /// always produce identical labels for identical coordinates.
  (String?, bool) _parseGeocodingResultForHome(Map<String, dynamic> result) {
    final components = result['address_components'] as List? ?? [];

    String? streetNumber;
    String? route;
    String? neighborhood;
    String? sublocality;
    String? locality;
    String? establishment;

    for (final c in components) {
      final types = List<String>.from(c['types'] ?? []);
      if (types.contains('establishment') ||
          types.contains('point_of_interest') ||
          types.contains('premise')) {
        establishment = c['long_name'];
      } else if (types.contains('street_number')) {
        streetNumber = c['long_name'];
      } else if (types.contains('route')) {
        route = c['long_name'];
      } else if (types.contains('neighborhood')) {
        neighborhood = c['long_name'];
      } else if (types.contains('sublocality') ||
          types.contains('sublocality_level_1') ||
          types.contains('sublocality_level_2')) {
        sublocality ??= c['long_name'];
      } else if (types.contains('locality')) {
        locality = c['long_name'];
      }
    }

    final bool hasStreetLevel =
        establishment != null || route != null || streetNumber != null;

    List<String> parts = [];
    if (establishment != null) {
      parts.add(establishment);
    } else if (route != null) {
      parts.add(streetNumber != null ? '$streetNumber $route' : route);
    } else if (neighborhood != null) {
      parts.add(neighborhood);
    }

    if (sublocality != null && !parts.contains(sublocality)) {
      parts.add(sublocality);
    }
    if (locality != null && !parts.contains(locality)) {
      parts.add(locality);
    }

    if (!hasStreetLevel && parts.length <= 2) {
      final formatted = result['formatted_address'] as String? ?? '';
      if (formatted.isNotEmpty) {
        String cleaned = formatted.replaceFirst(
            RegExp(r'^[A-Z0-9]{4}\+[A-Z0-9]{2,4},?\s*'), '');
        final cParts = cleaned.split(', ');
        if (cParts.length > 2) {
          cleaned = cParts.take(cParts.length - 1).join(', ');
        }
        if (cleaned.isNotEmpty && cleaned != parts.join(', ')) {
          return (cleaned, false);
        }
      }
    }

    return (parts.isNotEmpty ? parts.join(', ') : null, hasStreetLevel);
  }

  Future<void> _getCurrentLocation() async {
    setState(() {
      _isGettingLocation = true;
    });

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _isGettingLocation = false;
        });
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() {
            _isGettingLocation = false;
          });
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() {
          _isGettingLocation = false;
        });
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      _pickupLatLng = LocationData(position.latitude, position.longitude);

      // Reverse geocode to get actual address
      final address = await _getAddressFromCoordinates(position.latitude, position.longitude);
      setState(() {
        _pickupLocation = address;
        _isGettingLocation = false;
      });
    } catch (e) {
      setState(() {
        _isGettingLocation = false;
      });
    }
  }

  // Check if user has seen welcome message and show it if not
  Future<void> _checkAndShowWelcome() async {
    try {
      // Wait for update modal to be dismissed first
      await _MainScreenState.updateCheckCompleter.future;
      
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;

      // Check if welcome has been shown
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .get();

      if (!userDoc.exists) return;

      final userData = userDoc.data();
      final hasSeenWelcome = userData?['hasSeenWelcome'] ?? false;

      if (!hasSeenWelcome && mounted) {
        final userName = (userData?['fullName'] as String?)?.split(' ').first ?? '';
        // Show welcome modal after a short delay
        await Future.delayed(const Duration(milliseconds: 300));
        
        if (mounted) {
          await showGeneralDialog(
            context: context,
            barrierDismissible: false,
            barrierLabel: '',
            barrierColor: Colors.black.withOpacity(0.6),
            transitionDuration: const Duration(milliseconds: 600),
            pageBuilder: (context, animation, secondaryAnimation) => Container(),
            transitionBuilder: (context, animation, secondaryAnimation, child) {
              final curvedAnimation = CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutBack,
              );
              return FadeTransition(
                opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.85, end: 1.0).animate(curvedAnimation),
                  child: Dialog(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(32),
                    ),
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    insetPadding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(32),
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: ThemeService.c600.withOpacity(0.15),
                            blurRadius: 40,
                            spreadRadius: 0,
                            offset: const Offset(0, 16),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Top accent bar
                          Container(
                            height: 4,
                            margin: const EdgeInsets.symmetric(horizontal: 80),
                            decoration: BoxDecoration(
                              borderRadius: const BorderRadius.only(
                                bottomLeft: Radius.circular(4),
                                bottomRight: Radius.circular(4),
                              ),
                              gradient: LinearGradient(
                                colors: [
                                  ThemeService.c400,
                                  ThemeService.c600,
                                  ThemeService.c400,
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Lottie welcome animation with subtle glow
                                Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: ThemeService.c300.withOpacity(0.3),
                                        blurRadius: 30,
                                        spreadRadius: 5,
                                      ),
                                    ],
                                  ),
                                  child: SizedBox(
                                    height: 170,
                                    width: 170,
                                    child: Lottie.asset(
                                      'assets/images/Welcome_Animation.json',
                                      repeat: true,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                // Greeting
                                if (userName.isNotEmpty)
                                  Text(
                                    'Hey $userName! 👋',
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: ThemeService.c500,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                if (userName.isNotEmpty) const SizedBox(height: 6),
                                // Title
                                Text(
                                  'Welcome to Xicar',
                                  style: TextStyle(
                                    color: Colors.grey[900],
                                    fontWeight: FontWeight.w800,
                                    fontSize: 26,
                                    letterSpacing: -0.8,
                                    height: 1.2,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 14),
                                // Subtitle
                                Text(
                                  'Your account is ready! Book rides, track drivers in real-time, and get around with ease.',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    color: Colors.grey[500],
                                    height: 1.6,
                                    fontWeight: FontWeight.w400,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 28),
                                // CTA Button with gradient
                                Container(
                                  width: double.infinity,
                                  height: 54,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    gradient: LinearGradient(
                                      colors: [
                                        ThemeService.c600,
                                        ThemeService.c500,
                                      ],
                                      begin: Alignment.centerLeft,
                                      end: Alignment.centerRight,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: ThemeService.c600.withOpacity(0.35),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(16),
                                      onTap: () async {
                                        // Mark welcome as seen in Firestore
                                        await FirebaseFirestore.instance
                                            .collection('users')
                                            .doc(currentUser.uid)
                                            .update({'hasSeenWelcome': true});
                                        
                                        Navigator.of(context).pop();
                                      },
                                      child: const Center(
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Book Your First Ride',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 0.3,
                                              ),
                                            ),
                                            SizedBox(width: 8),
                                            Icon(
                                              Icons.arrow_forward_rounded,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        }
      }
    } finally {
      if (!_MainScreenState.welcomeCheckCompleter.isCompleted) {
        _MainScreenState.welcomeCheckCompleter.complete();
      }
    }
  }

  // Check if user has seen fare breakdown and show it if not
  // Check and show fare breakdown overlay every time
  Future<void> _checkAndShowFareBreakdown() async {
    try {
      // Wait for the update modal AND welcome modal to be dismissed first
      await _MainScreenState.updateCheckCompleter.future;
      await _MainScreenState.welcomeCheckCompleter.future;
      
      // Small buffer so transition feels smooth
      await Future.delayed(const Duration(milliseconds: 300));
      
      if (mounted) {
        setState(() {
          _showFareOverlay = true;
        });
        _fareOverlayController.forward();
      }
    } catch (e) {
    }
  }

  // Fetch dynamic fare settings from Firebase
  Future<Map<String, String>> _getFareDisplayValues() async {
    try {
      // Get settings from Firestore
      final settingsDoc = await FirebaseFirestore.instance
          .collection('FareSettings')
          .doc('Fare_Settings')
          .get();
      
      if (settingsDoc.exists) {
        final data = settingsDoc.data()!;
        final baseFare = (data['baseFare'] ?? 50.0).toDouble();
        final perKilometer = (data['perKilometer'] ?? 13.5).toDouble();
        final perMinute = (data['perMinute'] ?? 2.0).toDouble();
        // Use actual Firebase values directly - no deductions
        
        return {
          'baseFare': '₱${baseFare.toStringAsFixed(2)}',
          'perKilometer': '₱${perKilometer.toStringAsFixed(2)}',
          'perMinute': '₱${perMinute.toStringAsFixed(2)}',
        };
      }
    } catch (e) {
    }
    
    // Fallback to default values
    return {
      'baseFare': '₱50.00',
      'perKilometer': '₱12.00',
      'perMinute': '₱1.95',
    };
  }

  // Close fare breakdown overlay
  void _closeFareOverlay() async {
    _fareOverlayController.reverse().then((_) {
      if (mounted) {
        setState(() {
          _showFareOverlay = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // IMPORTANT: Call super.build for AutomaticKeepAliveClientMixin
    return Stack(
      children: [
        Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
            child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // App logo at top with profile
              Row(
                children: [
                  Image.asset('assets/images/mainlogo.png', height: 36),
                  const Spacer(),
                  GestureDetector(
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const Scaffold(body: SettingsScreen())));
                    },
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2)),
                        ],
                        image: _profileImageUrl != null && _profileImageUrl!.isNotEmpty
                          ? DecorationImage(
                              image: NetworkImage(_profileImageUrl!),
                              fit: BoxFit.cover,
                              onError: (_, __) {},
                            )
                          : null,
                      ),
                      child: _profileImageUrl == null || _profileImageUrl!.isEmpty
                        ? Icon(Icons.person_outline, color: Colors.grey[700], size: 22)
                        : null,
                    ),
                  ),
                ],
              ),
              
              const SizedBox(height: 24),
              
              // Unpaid Cancellation Fees Banner
              if (!_isLoadingCancellationFees && _unpaidCancellationFees > 0) ...[
                Builder(
                  builder: (context) {
                    return GestureDetector(
                      onTap: () {
                        // Switch to Wallet tab
                        widget.onSwitchToWallet?.call();
                      },
                      child: Container(
                        width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.orange[700]!, Colors.orange[500]!],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.orange.withOpacity(0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.warning_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Unpaid Cancellation Fee',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'You have ₱${_unpaidCancellationFees.toStringAsFixed(2)} in unpaid fees',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.white.withOpacity(0.9),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_ios,
                        color: Colors.white,
                        size: 16,
                      ),
                    ],
                  ),
                ),
                    );
                  },
                ),
              ] else
                Builder(
                  builder: (context) {
                    return SizedBox.shrink();
                  },
                ),
              
              // Where to section
              Text(
                'Where to?',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Colors.grey[900],
                  letterSpacing: -0.5,
                ),
              ),
              
              const SizedBox(height: 16),
              
              // Combined pickup + destination card with timeline
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.grey[100]!, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.04),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                    BoxShadow(
                      color: Colors.black.withOpacity(0.02),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 12, 18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Timeline column (dots + dashed line)
                      SizedBox(
                        width: 20,
                        child: Column(
                          children: [
                            const SizedBox(height: 6),
                            // Green dot
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF10B981).withOpacity(0.3),
                                    blurRadius: 6,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Container(
                                  width: 4,
                                  height: 4,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ),
                            // Dashed connector
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                children: List.generate(4, (i) => Container(
                                  width: 1.5,
                                  height: 4,
                                  margin: const EdgeInsets.symmetric(vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: Colors.grey[300],
                                    borderRadius: BorderRadius.circular(1),
                                  ),
                                )),
                              ),
                            ),
                            // Red dot
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFEF4444).withOpacity(0.3),
                                    blurRadius: 6,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Container(
                                  width: 4,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Text content column
                      Expanded(
                        child: Column(
                          children: [
                            // Pickup row
                            GestureDetector(
                              onTap: () => _navigateToMap(context, 'pickup'),
                              behavior: HitTestBehavior.opaque,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _pickupLatLng != null ? 'PICKUP' : 'CURRENT LOCATION',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: const Color(0xFF10B981),
                                            letterSpacing: 0.8,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        _isGettingLocation
                                            ? Row(
                                                children: [
                                                  SizedBox(
                                                    width: 12, height: 12,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 1.5,
                                                      valueColor: AlwaysStoppedAnimation<Color>(const Color(0xFF10B981)),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    'Getting your location...',
                                                    style: TextStyle(fontSize: 14, color: Colors.grey[400]),
                                                  ),
                                                ],
                                              )
                                            : Text(
                                                _pickupLatLng != null ? _pickupLocation : 'Tap to set pickup point',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: _pickupLatLng != null ? FontWeight.w600 : FontWeight.w400,
                                                  color: _pickupLatLng != null ? Colors.grey[900] : Colors.grey[400],
                                                  height: 1.2,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(Icons.chevron_right_rounded, color: Colors.grey[300], size: 20),
                                ],
                              ),
                            ),
                            // Separator
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Divider(color: Colors.grey[100], thickness: 1, height: 1),
                            ),
                            // Destination row
                            GestureDetector(
                              onTap: () => _navigateToMap(context, 'destination'),
                              behavior: HitTestBehavior.opaque,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (_destinationLatLng != null)
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 3),
                                            child: Text(
                                              'DROP-OFF',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: const Color(0xFFEF4444),
                                                letterSpacing: 0.8,
                                              ),
                                            ),
                                          ),
                                        Text(
                                          _destinationLatLng != null ? _destination : 'Where are you going?',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: _destinationLatLng != null ? FontWeight.w600 : FontWeight.w400,
                                            color: _destinationLatLng != null ? Colors.grey[900] : Colors.grey[400],
                                            height: 1.2,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: Colors.grey[50],
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(Icons.search_rounded, color: Colors.grey[400], size: 18),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              
              // Preview Map - appears smoothly when both locations are selected
              AnimatedSize(
                duration: Duration(milliseconds: 400),
                curve: Curves.easeInOut,
                child: _pickupLatLng != null && _destinationLatLng != null
                    ? Container(
                        margin: EdgeInsets.only(top: 16),
                        height: 200,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.grey[300]!, width: 1),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.05),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: _buildPreviewMap(),
                        ),
                      )
                    : SizedBox.shrink(),
              ),
              
              // Fare Loading Animation - shows while calculating
              AnimatedSize(
                duration: Duration(milliseconds: 400),
                curve: Curves.easeInOut,
                child: _pickupLatLng != null && _destinationLatLng != null && _isCalculatingFare && _previewFareBreakdown == null
                    ? Container(
                        margin: EdgeInsets.only(top: 12),
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 120,
                                height: 120,
                                child: Lottie.asset(
                                  'assets/images/farebreakdownloading.json',
                                  fit: BoxFit.contain,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Calculating fare...',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey[500],
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : SizedBox.shrink(),
              ),

              
              // Stops List Section - appears below map when stops exist
              if (_stops.isNotEmpty) ...[
                AnimatedSize(
                  duration: Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                  child: Container(
                    margin: EdgeInsets.only(top: 12),
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ThemeService.c50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: ThemeService.c200, width: 1),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header with collapse button
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _isStopsCollapsed = !_isStopsCollapsed;
                            });
                          },
                          child: Row(
                            children: [
                              Icon(
                                Icons.route,
                                size: 16,
                                color: ThemeService.c700,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _isStopsCollapsed 
                                    ? 'Show ${_stops.length} Stop${_stops.length > 1 ? 's' : ''}'
                                    : 'Additional Stop${_stops.length > 1 ? 's' : ''} (${_stops.length})',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: ThemeService.c900,
                                  ),
                                ),
                              ),
                              Icon(
                                _isStopsCollapsed ? Icons.expand_more : Icons.expand_less,
                                size: 20,
                                color: ThemeService.c700,
                              ),
                            ],
                          ),
                        ),
                        
                        // Animated stops list
                        AnimatedSize(
                          duration: Duration(milliseconds: 300),
                          curve: Curves.easeInOut,
                          child: _isStopsCollapsed
                            ? SizedBox.shrink()
                            : Column(
                                children: [
                                  SizedBox(height: 8),
                                  ...List.generate(_stops.length, (index) {
                                    return Container(
                                      margin: EdgeInsets.only(bottom: 6),
                                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: ThemeService.c200),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: ThemeService.c600,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Stop ${index + 1}',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                    color: ThemeService.c800,
                                                  ),
                                                ),
                                                SizedBox(height: 2),
                                                Text(
                                                  index < _stopAddresses.length
                                                    ? _stopAddresses[index]
                                                    : 'Stop ${index + 1}',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: Colors.grey[700],
                                                  ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ),
                                          ),
                                          SizedBox(width: 8),
                                          // Remove button
                                          Material(
                                            color: Colors.transparent,
                                            child: InkWell(
                                              onTap: () {
                                                setState(() {
                                                  _stops.removeAt(index);
                                                  if (index < _stopAddresses.length) {
                                                    _stopAddresses.removeAt(index);
                                                  }
                                                  _actualRouteDistanceKm = null;
                                                  _previewFareBreakdown = null;
                                                  _previewAutoPromo = null;
                                                  // Redraw route — show estimate immediately, refine after route loads
                                                  _refreshPreviewFareAndRoute();
                                                });
                                              },
                                              borderRadius: BorderRadius.circular(20),
                                              child: Container(
                                                padding: EdgeInsets.all(4),
                                                child: Icon(
                                                  Icons.close,
                                                  size: 16,
                                                  color: Colors.red[400],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              
              const SizedBox(height: 24),

              // Inline confirm-booking panel.
              // While no destination is picked, show a small hint.
              // Once a destination is selected and fare is ready, mount the
              // full confirm-booking content directly here (no modal).
              if (_destinationLatLng == null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                  decoration: BoxDecoration(
                    color: ThemeService.c50,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ThemeService.c100),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.local_taxi_rounded, color: ThemeService.c600, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Pick a destination above to book a ride',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[800],
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else if (_previewFareBreakdown != null)
                _buildInlineBookingPanel()
              else
                // Lottie loader above already covers the calculating state.
                const SizedBox.shrink(),

              // Saved Rides Carousel (below Book a Ride button)
              if (_savedRides.isNotEmpty) ...[
                const SizedBox(height: 28),
                
                // Section header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: ThemeService.c100,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.bookmark_rounded, color: ThemeService.c700, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Saved Rides',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey[900],
                          letterSpacing: -0.3,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: ThemeService.c100,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${_savedRides.length}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: ThemeService.c700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                
                // Horizontal scrollable saved rides cards
                SizedBox(
                  height: 148,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    itemCount: _savedRides.length,
                    itemBuilder: (context, index) {
                      final savedRide = _savedRides[index];
                      final rideName = savedRide['name'] ?? 'Unnamed Ride';
                      final pickupLocation = savedRide['pickupLocation'] ?? '';
                      final destination = savedRide['destination'] ?? '';
                      
                      return GestureDetector(
                        onTap: () => _loadSavedRide(savedRide),
                        child: Container(
                          width: 290,
                          margin: const EdgeInsets.only(right: 14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.06),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                              BoxShadow(
                                color: Colors.black.withOpacity(0.02),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Row(
                              children: [
                                // Left accent bar
                                Container(
                                  width: 4,
                                  color: ThemeService.primary,
                                ),
                                Expanded(
                                  child: Stack(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            // Ride name row
                                            Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.all(5),
                                                  decoration: BoxDecoration(
                                                    color: ThemeService.c50,
                                                    borderRadius: BorderRadius.circular(7),
                                                  ),
                                                  child: Icon(Icons.bookmark_rounded, color: ThemeService.c700, size: 14),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    rideName,
                                                    style: TextStyle(
                                                      fontSize: 15,
                                                      fontWeight: FontWeight.w700,
                                                      color: Colors.grey[900],
                                                      letterSpacing: -0.2,
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const SizedBox(width: 30),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                            
                                            // Route visualization
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                // Connected dots
                                                Padding(
                                                  padding: const EdgeInsets.only(top: 2),
                                                  child: Column(
                                                    children: [
                                                      Container(
                                                        width: 10,
                                                        height: 10,
                                                        decoration: BoxDecoration(
                                                          color: const Color(0xFF22C55E),
                                                          shape: BoxShape.circle,
                                                          border: Border.all(color: const Color(0xFF22C55E).withOpacity(0.3), width: 2),
                                                        ),
                                                      ),
                                                      Container(
                                                        width: 1.5,
                                                        height: 20,
                                                        margin: const EdgeInsets.symmetric(vertical: 2),
                                                        decoration: BoxDecoration(
                                                          color: Colors.grey[300],
                                                          borderRadius: BorderRadius.circular(1),
                                                        ),
                                                      ),
                                                      Container(
                                                        width: 10,
                                                        height: 10,
                                                        decoration: BoxDecoration(
                                                          color: const Color(0xFFEF4444),
                                                          shape: BoxShape.circle,
                                                          border: Border.all(color: const Color(0xFFEF4444).withOpacity(0.3), width: 2),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                // Location texts
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        pickupLocation,
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          fontWeight: FontWeight.w500,
                                                          color: Colors.grey[800],
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                      const SizedBox(height: 16),
                                                      Text(
                                                        destination,
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          fontWeight: FontWeight.w500,
                                                          color: Colors.grey[800],
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            
                                            const Spacer(),
                                            
                                            // Bottom action hint
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.end,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color: ThemeService.c50,
                                                    borderRadius: BorderRadius.circular(8),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        'Use ride',
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight: FontWeight.w600,
                                                          color: ThemeService.c700,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Icon(Icons.arrow_forward_rounded, color: ThemeService.c700, size: 13),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Delete button
                                      Positioned(
                                        top: 8,
                                        right: 8,
                                        child: Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            onTap: () => _deleteSavedRide(savedRide),
                                            borderRadius: BorderRadius.circular(20),
                                            child: Container(
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(
                                                color: Colors.grey[100],
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                Icons.close_rounded,
                                                size: 14,
                                                color: Colors.grey[500],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    ),
        // Fare breakdown overlay - outside Scaffold so it covers bottom nav.
        // Hidden whenever there's an active booking so it doesn't pop back up
        // when the user returns from BookingFlowScreen.
        if (_showFareOverlay && !ActiveBookingNotifier.instance.hasActiveBookings)
          Positioned.fill(
            child: _buildFareBreakdownOverlay(),
          ),
      ],
    );
  }

  // Build fare breakdown overlay widget
  Widget _buildFareBreakdownOverlay() {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: GestureDetector(
        onTap: _closeFareOverlay,
        child: Container(
          color: Colors.black.withOpacity(0.7),
          child: Center(
            child: ScaleTransition(
              scale: _scaleAnimation,
              child: GestureDetector(
                onTap: () {},
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 20.0,
                    right: 20.0,
                    top: MediaQuery.of(context).padding.top + 12,
                    bottom: 12,
                  ),
                  child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.2),
                            blurRadius: 30,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                      // Header with X button
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [ThemeService.c700, ThemeService.c500],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(24),
                            topRight: Radius.circular(24),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Image.asset('assets/images/mainlogo.png', height: 30),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Fare Computation',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white.withOpacity(0.95),
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            GestureDetector(
                              onTap: _closeFareOverlay,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.2),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.close,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      
                      // Content with numbered steps
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(20.0),
                          child: Column(
                            children: [
                              // Step 1 - Fare rates
                          Container(
                            padding: const EdgeInsets.all(0),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.grey[200]!, width: 1),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 28,
                                        height: 28,
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [ThemeService.c600, ThemeService.c400],
                                          ),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Center(
                                          child: Text(
                                            '1',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Icon(Icons.local_taxi_rounded, size: 18, color: ThemeService.c500),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Base Rates',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.grey[800],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                FutureBuilder<Map<String, String>>(
                                  future: _getFareDisplayValues(),
                                  builder: (context, snapshot) {
                                    if (snapshot.connectionState == ConnectionState.waiting) {
                                      return Padding(
                                        padding: const EdgeInsets.all(20.0),
                                        child: Center(
                                          child: SizedBox(
                                            width: 22, height: 22,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.5,
                                              valueColor: AlwaysStoppedAnimation<Color>(ThemeService.c500),
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    
                                    final fareValues = snapshot.data ?? {
                                      'baseFare': '₱50.00',
                                      'perKilometer': '₱12.00',
                                      'perMinute': '₱1.95',
                                    };
                                    
                                    return Column(
                                      children: [
                                        _buildModernFareRow(Icons.flag_rounded, 'Flag Down', fareValues['baseFare']!),
                                        Divider(height: 1, color: Colors.grey[100]),
                                        _buildModernFareRow(Icons.straighten_rounded, 'Per Kilometer', fareValues['perKilometer']!),
                                        Divider(height: 1, color: Colors.grey[100]),
                                        _buildModernFareRow(Icons.schedule_rounded, 'Per Minute', fareValues['perMinute']!),
                                      ],
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          
                          const SizedBox(height: 14),
                          
                          // Step 2 - Trip Estimate
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.grey[200]!, width: 1),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 28,
                                        height: 28,
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [ThemeService.c600, ThemeService.c400],
                                          ),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Center(
                                          child: Text(
                                            '2',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Icon(Icons.calculate_rounded, size: 18, color: ThemeService.c500),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Trip Estimate',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.grey[800],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                  child: Column(
                                    children: [
                                      _buildFormulaRow('Flag Down', ThemeService.c600),
                                      _buildFormulaPlusSign(),
                                      _buildFormulaRow('Distance × Rate/km', ThemeService.c500),
                                      _buildFormulaPlusSign(),
                                      _buildFormulaRow('Time × Rate/min', ThemeService.c400),
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: ThemeService.c50,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: ThemeService.c200),
                                        ),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.functions_rounded, size: 16, color: ThemeService.c600),
                                            const SizedBox(width: 6),
                                            Text(
                                              '= Your Trip Estimate',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: ThemeService.c700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          
                          const SizedBox(height: 14),
                          
                          // Step 3 - Final Fare
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.grey[200]!, width: 1),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [ThemeService.c600, ThemeService.c400],
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Center(
                                      child: Text(
                                        '3',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Icon(Icons.check_circle_rounded, size: 18, color: ThemeService.c500),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Final Fare',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.grey[800],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          
                          const SizedBox(height: 8),
                          
                          // Info text
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline_rounded, size: 14, color: Colors.grey[400]),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Final fare is based on actual distance and time of your trip.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[400],
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                            ],
                          ),
                        ),
                      ),
                      
                      // Got It button
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                        child: Container(
                          width: double.infinity,
                          height: 50,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            gradient: LinearGradient(
                              colors: [ThemeService.c600, ThemeService.c500],
                            ),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: _closeFareOverlay,
                              child: const Center(
                                child: Text(
                                  'Got It',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    );
  }

  Widget _buildModernFareRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: ThemeService.c50,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: ThemeService.c500),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Colors.grey[700],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: ThemeService.c50,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: ThemeService.c700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormulaRow(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormulaPlusSign() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Icon(
        Icons.add_rounded,
        size: 16,
        color: Colors.grey[400],
      ),
    );
  }

  Widget _buildCompactFareRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.grey[700],
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: ThemeService.c700,
          ),
        ),
      ],
    );
  }

  Widget _buildFareStep({
    required String number,
    required String title,
    required String amount,
    String? details,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeService.c200, width: 2),
      ),
      child: Row(
        children: [
          // Number circle
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [ThemeService.c600, ThemeService.c400],
              ),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                number,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          
          const SizedBox(width: 16),
          
          // Content
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[800],
                  ),
                ),
                if (details != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    details,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ],
            ),
          ),
          
          // Amount
          Text(
            amount,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: ThemeService.c700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFareStepWithBreakdown({
    required String number,
    required String title,
    required List<String> items,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeService.c200, width: 2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Number circle
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [ThemeService.c600, ThemeService.c400],
              ),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                number,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          
          const SizedBox(width: 16),
          
          // Content
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: ThemeService.c900,
                  ),
                ),
                const SizedBox(height: 12),
                ...items.map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    item,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[700],
                    ),
                  ),
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFareDetailRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.grey[700],
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: ThemeService.c700,
          ),
        ),
      ],
    );
  }

  Widget _buildRecentDestination(String title, String subtitle, Map<String, dynamic> destinationData) {
    return InkWell(
      onTap: () async {
        // Auto-fill with BOTH pickup and destination from recent trip
        setState(() {
          // Set pickup location
          _pickupLocation = destinationData['pickupLocation'] ?? subtitle;
          _pickupLatLng = LocationData(
            destinationData['pickupLatitude'] ?? 0.0,
            destinationData['pickupLongitude'] ?? 0.0,
          );
          
          // Set destination
          _destination = destinationData['destination'] ?? title;
          _destinationLatLng = LocationData(
            destinationData['destinationLatitude'] ?? 0.0,
            destinationData['destinationLongitude'] ?? 0.0,
          );
          
          // Reset route drawn flag to allow new route animation
          _hasDrawnRoute = false;
        });
        
        // Save locations
        await _saveLocations();
        
        // Update preview map route and bounds smoothly
        if (_pickupLatLng != null && _destinationLatLng != null) {
          _refreshPreviewFareAndRoute();
          _updatePreviewMapBounds();
        }
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Trip loaded: ${subtitle.split(',').first} → ${title.split(',').first}'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
            backgroundColor: Colors.green[600],
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 12,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            // Route visual indicator (left side)
            Column(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981),
                    shape: BoxShape.circle,
                  ),
                ),
                Container(
                  width: 1.5,
                  height: 28,
                  color: Colors.grey[200],
                  margin: EdgeInsets.symmetric(vertical: 3),
                ),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444),
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 14),
            // Trip details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[500],
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 10),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[900],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: Colors.grey[300], size: 22),
          ],
        ),
      ),
    );
  }

  // Show voucher modal overlay for applying voucher codes
  void _showVoucherModal(
    BuildContext parentContext,
    double fare,
    Map<String, dynamic> modalState,
    StateSetter parentSetModalState,
    void Function(StateSetter) recalcTotalDiscount,
  ) {
    final voucherCodeController = TextEditingController();
    String? errorMessage;
    String? successMessage;
    bool isApplying = false;
    List<Map<String, dynamic>> availableVouchers = [];
    bool isLoadingVouchers = true;
    final voucherService = VoucherService();

    showModalBottomSheet(
      context: parentContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setVoucherState) {
            // Load available vouchers on first build
            if (isLoadingVouchers) {
              isLoadingVouchers = false;
              voucherService.getActiveVouchers().then((vouchers) {
                setVoucherState(() {
                  // Only show promos that require a code (not auto-apply)
                  availableVouchers = vouchers.where((v) {
                    final code = v['code'] as String? ?? '';
                    final autoApply = v['autoApply'] as bool? ?? false;
                    return code.isNotEmpty && !autoApply;
                  }).toList();
                });
              }).catchError((e) {
                setVoucherState(() {
                  availableVouchers = [];
                });
              });
            }

            final appliedVouchers = modalState['appliedVouchers'] as List<VoucherResult>;
            final hasAppliedVoucher = appliedVouchers.isNotEmpty;

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Handle bar
                    Container(
                      margin: EdgeInsets.only(top: 12, bottom: 8),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),

                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 8, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Title
                          Row(
                            children: [
                              Icon(Icons.confirmation_number_outlined, color: ThemeService.c600, size: 24),
                              SizedBox(width: 10),
                              Text(
                                'Apply Voucher',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Enter a voucher code or select one below',
                            style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                          ),
                          SizedBox(height: 20),

                          // Voucher code input
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: voucherCodeController,
                                  textCapitalization: TextCapitalization.characters,
                                  decoration: InputDecoration(
                                    hintText: 'Enter voucher code',
                                    hintStyle: TextStyle(fontSize: 13, color: Colors.grey[400]),
                                    prefixIcon: Icon(Icons.local_offer_outlined, size: 20, color: Colors.grey[500]),
                                    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(color: Colors.grey[300]!),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(color: Colors.grey[300]!),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(color: ThemeService.c600, width: 1.5),
                                    ),
                                    filled: true,
                                    fillColor: Colors.grey[50],
                                  ),
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 1.5),
                                ),
                              ),
                              SizedBox(width: 10),
                              SizedBox(
                                height: 48,
                                child: ElevatedButton(
                                  onPressed: isApplying ? null : () async {
                                    final code = voucherCodeController.text.trim();
                                    if (code.isEmpty) return;

                                    setVoucherState(() {
                                      isApplying = true;
                                      errorMessage = null;
                                      successMessage = null;
                                    });

                                    // Only allow one entered voucher
                                    if (hasAppliedVoucher) {
                                      setVoucherState(() {
                                        isApplying = false;
                                        errorMessage = 'Remove current voucher first. Only one voucher allowed.';
                                      });
                                      return;
                                    }

                                    final result = await voucherService.validateVoucher(code, fare);

                                    if (result.isValid) {
                                      final appliedList = modalState['appliedVouchers'] as List<VoucherResult>;
                                      appliedList.clear();
                                      appliedList.add(result);
                                      parentSetModalState(() {
                                        modalState['appliedVouchers'] = appliedList;
                                      });
                                      recalcTotalDiscount(parentSetModalState);

                                      setVoucherState(() {
                                        isApplying = false;
                                        successMessage = result.message;
                                        errorMessage = null;
                                      });
                                      voucherCodeController.clear();
                                    } else {
                                      setVoucherState(() {
                                        isApplying = false;
                                        errorMessage = result.message;
                                        successMessage = null;
                                      });
                                    }
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: ThemeService.c600,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    elevation: 0,
                                    padding: EdgeInsets.symmetric(horizontal: 20),
                                  ),
                                  child: isApplying
                                      ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                      : Text('Apply', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                ),
                              ),
                            ],
                          ),

                          // Error / Success messages
                          if (errorMessage != null) ...[
                            SizedBox(height: 8),
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.red[50],
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.red[200]!),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.error_outline, size: 16, color: Colors.red[600]),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(errorMessage!, style: TextStyle(fontSize: 12, color: Colors.red[700])),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (successMessage != null) ...[
                            SizedBox(height: 8),
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.green[50],
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.green[200]!),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.check_circle_outline, size: 16, color: Colors.green[600]),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(successMessage!, style: TextStyle(fontSize: 12, color: Colors.green[700])),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          // Currently applied voucher
                          if (hasAppliedVoucher) ...[
                            SizedBox(height: 16),
                            Container(
                              padding: EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.green[50],
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.green[200]!),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.green[100],
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(Icons.local_offer, size: 18, color: Colors.green[700]),
                                  ),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          appliedVouchers.first.title ?? 'Voucher',
                                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.green[800]),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          '-₱${appliedVouchers.first.discountAmount.toStringAsFixed(0)} off your ride',
                                          style: TextStyle(fontSize: 12, color: Colors.green[600]),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () {
                                      final appliedList = modalState['appliedVouchers'] as List<VoucherResult>;
                                      appliedList.clear();
                                      parentSetModalState(() {
                                        modalState['appliedVouchers'] = appliedList;
                                      });
                                      // Recalculate — auto-promo discount still applies
                                      recalcTotalDiscount(parentSetModalState);
                                      // Clear persisted user voucher state
                                      _persistedAppliedVouchers.clear();
                                      _userExplicitlyRemovedVoucher = true;
                                      setVoucherState(() {
                                        successMessage = null;
                                      });
                                    },
                                    icon: Icon(Icons.close_rounded, size: 20, color: Colors.red[400]),
                                    padding: EdgeInsets.zero,
                                    constraints: BoxConstraints(minWidth: 32, minHeight: 32),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          // Available vouchers
                          if (availableVouchers.isNotEmpty && !hasAppliedVoucher) ...[
                            SizedBox(height: 20),
                            Text(
                              'Available Vouchers',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey[700],
                              ),
                            ),
                            SizedBox(height: 10),
                            ...availableVouchers.map((voucher) {
                              final title = voucher['title'] as String? ?? 'Voucher';
                              final code = voucher['code'] as String? ?? '';
                              final discountType = voucher['discountType'] as String? ?? 'percentage';
                              final discountValue = (voucher['discountValue'] as num?)?.toDouble() ?? 0;
                              final minAmount = (voucher['minimumAmount'] as num?)?.toDouble() ?? 0;
                              final isEligible = fare >= minAmount;
                              
                              String discountText;
                              if (discountType == 'percentage') {
                                discountText = '${discountValue.toStringAsFixed(0)}% off';
                                final maxDisc = (voucher['maximumDiscount'] as num?)?.toDouble();
                                if (maxDisc != null && maxDisc > 0) {
                                  discountText += ' (up to ₱${maxDisc.toStringAsFixed(0)})';
                                }
                              } else {
                                discountText = '₱${discountValue.toStringAsFixed(0)} off';
                              }

                              return Padding(
                                padding: EdgeInsets.only(bottom: 8),
                                child: GestureDetector(
                                  onTap: isEligible ? () async {
                                    setVoucherState(() {
                                      isApplying = true;
                                      errorMessage = null;
                                      successMessage = null;
                                    });

                                    final result = await voucherService.validateVoucher(code, fare);
                                    if (result.isValid) {
                                      final appliedList = modalState['appliedVouchers'] as List<VoucherResult>;
                                      appliedList.clear();
                                      appliedList.add(result);
                                      parentSetModalState(() {
                                        modalState['appliedVouchers'] = appliedList;
                                      });
                                      recalcTotalDiscount(parentSetModalState);
                                      setVoucherState(() {
                                        isApplying = false;
                                        successMessage = result.message;
                                      });
                                    } else {
                                      setVoucherState(() {
                                        isApplying = false;
                                        errorMessage = result.message;
                                      });
                                    }
                                  } : null,
                                  child: Container(
                                    padding: EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: isEligible ? Colors.white : Colors.grey[100],
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isEligible ? ThemeService.c200 : Colors.grey[300]!,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: isEligible ? ThemeService.c50 : Colors.grey[200],
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Icon(
                                            Icons.confirmation_number,
                                            size: 20,
                                            color: isEligible ? ThemeService.c600 : Colors.grey[500],
                                          ),
                                        ),
                                        SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                title,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: isEligible ? Colors.black87 : Colors.grey[500],
                                                ),
                                              ),
                                              SizedBox(height: 2),
                                              Text(
                                                discountText,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isEligible ? ThemeService.c700 : Colors.grey[500],
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                              if (!isEligible)
                                                Text(
                                                  'Min fare ₱${minAmount.toStringAsFixed(0)}',
                                                  style: TextStyle(fontSize: 10, color: Colors.red[400]),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (isEligible)
                                          Text(
                                            code,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: ThemeService.c600,
                                              letterSpacing: 1,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ],

                          SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // Show modal to save ride with custom name
  void _showSaveRideModal(BuildContext parentContext, StateSetter parentSetState) {
    final TextEditingController rideNameController = TextEditingController();
    bool isSaving = false;
    
    showModalBottomSheet(
      context: parentContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      ThemeService.c50,
                      ThemeService.c100,
                    ],
                  ),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(24),
                    topRight: Radius.circular(24),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: ThemeService.primary.withOpacity(0.3),
                      blurRadius: 20,
                      offset: const Offset(0, -5),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Handle bar
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: ThemeService.c300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  // Title
                  Row(
                    children: [
                      Icon(Icons.bookmark_add, color: ThemeService.c700, size: 28),
                      const SizedBox(width: 12),
                      Text(
                        'Save This Ride',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: ThemeService.c900,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  
                  // Subtitle
                  Text(
                    'Give this ride a name for quick access later',
                    style: TextStyle(
                      fontSize: 14,
                      color: ThemeService.c700,
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  // Ride info preview
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: ThemeService.c200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.location_on, color: Colors.green[600], size: 18),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _pickupLocation,
                                style: TextStyle(fontSize: 13, color: Colors.grey[800]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.location_on, color: Colors.red[600], size: 18),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _destination,
                                style: TextStyle(fontSize: 13, color: Colors.grey[800]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  // Text field
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: ThemeService.primary.withOpacity(0.1),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: TextField(
                      controller: rideNameController,
                      maxLength: 30,
                      autofocus: true,
                      style: const TextStyle(fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'e.g., Home to Office, Daily Commute',
                        hintStyle: TextStyle(color: Colors.grey[400]),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.all(16),
                        counterStyle: TextStyle(color: ThemeService.c700),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  // Save button
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: isSaving ? null : () async {
                        final rideName = rideNameController.text.trim();
                        
                        if (rideName.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Row(
                                children: [
                                  Icon(Icons.warning, color: Colors.white),
                                  SizedBox(width: 12),
                                  Text('Please enter a name for this ride'),
                                ],
                              ),
                              backgroundColor: Colors.orange[600],
                              behavior: SnackBarBehavior.floating,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          );
                          return;
                        }
                        
                        // Show loading state
                        setModalState(() {
                          isSaving = true;
                        });
                        
                        // Save the ride to Firestore
                        await _saveRideToFirestore(rideName);
                        
                        // Close the input modal
                        Navigator.pop(context);
                        
                        // Show success modal
                        _showSaveSuccessModal(parentContext, rideName);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isSaving ? Colors.grey[400] : ThemeService.c600,
                        foregroundColor: Colors.white,
                        elevation: isSaving ? 0 : 4,
                        shadowColor: ThemeService.primary.withOpacity(0.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: isSaving 
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              ),
                              SizedBox(width: 12),
                              Text(
                                'Saving...',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          )
                        : const Text(
                            'Save',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
        );
      },
    );
  },
);
}

  // Show success modal after saving ride
  void _showSaveSuccessModal(BuildContext context, String rideName) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        // Auto-dismiss after 2 seconds
        Future.delayed(Duration(seconds: 2), () {
          if (Navigator.canPop(context)) {
            Navigator.pop(context);
          }
        });
        
        return Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.green[400]!,
                  Colors.green[600]!,
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.green.withOpacity(0.4),
                  blurRadius: 20,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Success animation icon
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 10,
                        offset: Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.check_circle,
                    size: 50,
                    color: Colors.green[600],
                  ),
                ),
                SizedBox(height: 20),
                
                // Success title
                Text(
                  'Ride Saved!',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 12),
                
                // Ride name with bookmark icon
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bookmark, color: Colors.white, size: 20),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          rideName,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 16),
                
                // Success message
                Text(
                  'You can now access this ride\nfrom your saved rides',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white.withOpacity(0.9),
                    height: 1.4,
                  ),
                ),
                SizedBox(height: 20),
                
                // Manual close button (optional)
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                  },
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.white.withOpacity(0.2),
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'Got it!',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Save ride to Firestore
  Future<void> _saveRideToFirestore(String rideName) async {
    try {
      final authService = AuthService();
      final userId = authService.currentUser?.uid;
      
      if (userId == null) return;
      
      final savedRide = {
        'name': rideName,
        'pickupLocation': _pickupLocation,
        'pickupLatitude': _pickupLatLng?.latitude,
        'pickupLongitude': _pickupLatLng?.longitude,
        'pickupDetails': _pickupDetails,
        'destination': _destination,
        'destinationLatitude': _destinationLatLng?.latitude,
        'destinationLongitude': _destinationLatLng?.longitude,
        'destinationDetails': _destinationDetails,
        'stops': _stops.map((stop) => {
          'latitude': stop.latitude,
          'longitude': stop.longitude,
        }).toList(),
        'stopAddresses': _stopAddresses,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      
      // Get existing saved rides
      final doc = await FirebaseFirestore.instance
          .collection('savedRides')
          .doc(userId)
          .get();
      
      List<Map<String, dynamic>> rides = [];
      if (doc.exists) {
        rides = List<Map<String, dynamic>>.from(doc.data()?['rides'] ?? []);
      }
      
      // Add new ride to beginning
      rides.insert(0, savedRide);
      
      // Keep only last 20 saved rides
      if (rides.length > 20) {
        rides = rides.sublist(0, 20);
      }
      
      // Save to Firestore
      await FirebaseFirestore.instance
          .collection('savedRides')
          .doc(userId)
          .set({
        'rides': rides,
      }, SetOptions(merge: true));
      
    } catch (e) {
    }
  }

  // Load saved ride and populate all fields
  void _loadSavedRide(Map<String, dynamic> savedRide) {
    setState(() {
      // Load pickup location and details
      _pickupLocation = savedRide['pickupLocation'] ?? 'Your current location';
      _pickupDetails = savedRide['pickupDetails'] ?? '';
      
      if (savedRide['pickupLatitude'] != null && savedRide['pickupLongitude'] != null) {
        _pickupLatLng = LocationData(
          savedRide['pickupLatitude'].toDouble(),
          savedRide['pickupLongitude'].toDouble(),
        );
      }
      
      // Load destination location and details
      _destination = savedRide['destination'] ?? 'Where would you like to go?';
      _destinationDetails = savedRide['destinationDetails'] ?? '';
      
      if (savedRide['destinationLatitude'] != null && savedRide['destinationLongitude'] != null) {
        _destinationLatLng = LocationData(
          savedRide['destinationLatitude'].toDouble(),
          savedRide['destinationLongitude'].toDouble(),
        );
      }
      
      // Load stops if available
      if (savedRide['stops'] != null && savedRide['stops'] is List) {
        _stops = (savedRide['stops'] as List).map((stop) {
          return LocationData(
            stop['latitude'].toDouble(),
            stop['longitude'].toDouble(),
          );
        }).toList().cast<LocationData>();
      } else {
        _stops = [];
      }
      
      // Load stop addresses if available
      if (savedRide['stopAddresses'] != null && savedRide['stopAddresses'] is List) {
        _stopAddresses = List<String>.from(savedRide['stopAddresses']);
      } else {
        _stopAddresses = [];
      }
    });
    
    // Show success feedback
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.check_circle, color: Colors.white),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Loaded "${savedRide['name']}"! Ready to book.',
                style: TextStyle(fontSize: 15),
              ),
            ),
          ],
        ),
        backgroundColor: Colors.green[600],
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
    
    
    // Clear old route/fare so we don't show stale data or straight lines
    _fullPreviewRoute = [];
    _stopRoute = [];
    _actualRouteDistanceKm = null;
    _previewFareBreakdown = null;
    _previewAutoPromo = null;
    _hasDrawnRoute = false;
    
    if (_pickupLatLng != null && _destinationLatLng != null) {
      _refreshPreviewFareAndRoute();
    }
  }

  // Delete a saved ride
  Future<void> _deleteSavedRide(Map<String, dynamic> savedRide) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final rideName = savedRide['name'] ?? 'this ride';
    
    // Show confirmation dialog
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Container(
            padding: EdgeInsets.all(24),
            constraints: BoxConstraints(maxWidth: 340),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red[50],
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.red[600],
                    size: 40,
                  ),
                ),
                SizedBox(height: 20),
                
                // Title
                Text(
                  'Remove Saved Ride?',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[800],
                  ),
                ),
                SizedBox(height: 12),
                
                // Description
                Text(
                  'Are you sure you want to remove "$rideName" from your saved rides?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                    height: 1.4,
                  ),
                ),
                SizedBox(height: 24),
                
                // Buttons
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: Colors.grey[300]!),
                          ),
                        ),
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[700],
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red[600],
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 14),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          'Remove',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (shouldDelete != true) return;

    try {
      // Get the saved rides document
      final docRef = FirebaseFirestore.instance
          .collection('savedRides')
          .doc(user.uid);
      
      final docSnapshot = await docRef.get();
      
      if (docSnapshot.exists) {
        List<dynamic> rides = List.from(docSnapshot.data()?['rides'] ?? []);
        
        // Find and remove the ride
        rides.removeWhere((ride) => 
          ride['name'] == savedRide['name'] &&
          ride['pickupLocation'] == savedRide['pickupLocation'] &&
          ride['destination'] == savedRide['destination']
        );
        
        // Update the document with the new rides array
        await docRef.update({'rides': rides});
        
        // Show success message
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Icon(Icons.check_circle, color: Colors.white, size: 20),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '"$rideName" removed from saved rides',
                      style: TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ),
              backgroundColor: Colors.green[600],
              duration: Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
        }
        
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.error_outline, color: Colors.white, size: 20),
                SizedBox(width: 12),
                Text('Failed to remove saved ride'),
              ],
            ),
            backgroundColor: Colors.red[600],
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    }
  }

  void _navigateToMap(BuildContext context, String type) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MapScreen(
          type: type,
          initialLocation: type == 'pickup' ? _pickupLatLng : _destinationLatLng,
          initialDetails: type == 'pickup' ? _pickupDetails : _destinationDetails,
          pickupLocation: type == 'destination' ? _pickupLatLng : null,
        ),
      ),
    );

    if (result != null && result is Map<String, dynamic>) {
      setState(() {
        if (type == 'pickup') {
          _pickupLatLng = result['location'] as LocationData;
          _pickupLocation = result['address'] as String;
          _pickupDetails = result['details'] ?? ''; // Store pickup details
        } else {
          _destinationLatLng = result['location'] as LocationData;
          _destination = result['address'] as String;
          _destinationDetails = result['details'] ?? ''; // Store destination details
        }
        
        // Use fareBreakdown from MapScreen immediately if available
        if (result['fareBreakdown'] != null) {
          _previewFareBreakdown = result['fareBreakdown'] as FareBreakdown;
          // Pre-fetch auto-promo for this fare
          _previewAutoPromo = null;
          VoucherService().getAutoApplyPromotion(_previewFareBreakdown!.finalTotal).then((promo) {
            if (mounted) setState(() => _previewAutoPromo = promo);
          });
        } else {
          _previewFareBreakdown = null;
          _previewAutoPromo = null;
        }
        
        // Use route polyline from MapScreen immediately if available
        if (result['routePolyline'] != null) {
          final polyline = result['routePolyline'] as String;
          _fullPreviewRoute = _decodePolyline(polyline);
          _hasDrawnRoute = true;
          if (result['routeDistanceKm'] != null) {
            _actualRouteDistanceKm = result['routeDistanceKm'] as double;
          }
          _stopRoute = [];
          // Map and fare are ready — just update bounds
          _updatePreviewMapBounds();
          if (result['fareBreakdown'] == null &&
              _pickupLatLng != null &&
              _destinationLatLng != null) {
            _calculatePreviewFare();
          }
        } else {
          // No polyline from MapScreen — fetch fresh
          _hasDrawnRoute = false;
          _actualRouteDistanceKm = null;
          _fullPreviewRoute = [];
          _stopRoute = [];
          if (_pickupLatLng != null && _destinationLatLng != null) {
            _refreshPreviewFareAndRoute();
            _updatePreviewMapBounds();
          }
        }
      });
      _saveLocations(); // Save locations after updating
    }
  }

  // Navigate to map for selecting a stop destination
  void _navigateToMapForStop() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MapScreen(
          type: 'stop',
          initialLocation: _stops.isNotEmpty ? _stops.last : null,
        ),
      ),
    );

    if (result != null && result is Map<String, dynamic>) {
      setState(() {
        // Add new stop to the lists
        _stops.add(result['location'] as LocationData);
        _stopAddresses.add(result['address'] as String);
        
        // Reset route drawn flag to redraw with new stop
        _hasDrawnRoute = false;
        _actualRouteDistanceKm = null; // Clear old distance
        _previewFareBreakdown = null; // Clear old fare (recalculates after route loads)
        _previewAutoPromo = null;
        
        // Update preview map with all stops
        if (_pickupLatLng != null && _destinationLatLng != null) {
          _refreshPreviewFareAndRoute();
          _updatePreviewMapBounds();
        }
      });
    }
  }

  // Build preview map widget showing route with Google Maps
  Widget _buildPreviewMap() {
    // Build Google Static Maps URL with markers and actual route path
    String buildMapUrl() {
      final apiKey = 'AIzaSyClYJ51PzDwEL-A6RFNyyGlYFzLRGtlc_A';
      final pickup = '${_pickupLatLng!.latitude},${_pickupLatLng!.longitude}';
      final dest = '${_destinationLatLng!.latitude},${_destinationLatLng!.longitude}';
      
      StringBuffer url = StringBuffer('https://maps.googleapis.com/maps/api/staticmap?size=600x400&scale=2');
      
      // Add pickup marker (green with P label)
      url.write('&markers=color:green|label:P|$pickup');
      
      // Add stop markers (blue with numbers)
      for (int i = 0; i < _stops.length; i++) {
        final stop = '${_stops[i].latitude},${_stops[i].longitude}';
        final label = (i + 1).toString();
        url.write('&markers=color:blue|label:$label|$stop');
      }
      
      // Add destination marker (red with D label)
      url.write('&markers=color:red|label:D|$dest');
      
      // Add path using actual route if available
      if (_fullPreviewRoute.isNotEmpty) {
        // Build path from decoded polyline points
        url.write('&path=color:0x0000ff|weight:5');
        // Use encoded polyline for efficiency (Google Static Maps supports it)
        final encodedPath = _encodePolyline(_fullPreviewRoute);
        url.write('|enc:$encodedPath');
      } else {
        // No route yet — don't draw any path (avoid straight line)
        // Path will appear once _fetchPreviewRoute completes
      }
      
      url.write('&key=$apiKey');
      return url.toString();
    }

    final mapUrl = buildMapUrl();

    return Stack(
      children: [
        // Use Google Static Maps API
        // gaplessPlayback keeps the old image visible while the new one loads (no flicker)
        Image.network(
          mapUrl,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return Center(
              child: CircularProgressIndicator(
                value: loadingProgress.expectedTotalBytes != null
                    ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                    : null,
              ),
            );
          },
          errorBuilder: (context, error, stackTrace) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.map_outlined, size: 48, color: Colors.grey[400]),
                  SizedBox(height: 8),
                  Text(
                    'Map preview unavailable',
                    style: TextStyle(color: Colors.grey[600]),
                  ),
                ],
              ),
            );
          },
        ),
        // + Add Stop Button - always visible for multiple stops
        Positioned(
          top: 20,
          right: 20,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              onTap: () {
                _navigateToMapForStop();
              },
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: ThemeService.c600,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, color: Colors.white, size: 18),
                    SizedBox(width: 4),
                    Text(
                      'Add Stop',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Fullscreen Button - bottom right
        Positioned(
          bottom: 20,
          right: 20,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: () {
                _showFullscreenMap();
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.fullscreen,
                  color: ThemeService.c700,
                  size: 24,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Show an estimated fare immediately (Haversine), then refine after directions load.
  void _refreshPreviewFareAndRoute() {
    if (_pickupLatLng == null || _destinationLatLng == null) return;
    _calculatePreviewFare();
    _fetchPreviewRoute();
  }

  // Calculate preview fare including stops
  Future<void> _calculatePreviewFare() async {
    if (_pickupLatLng == null || _destinationLatLng == null) {
      if (!mounted) return;
      setState(() {
        _previewFareBreakdown = null;
        _previewAutoPromo = null;
        _isCalculatingFare = false;
      });
      return;
    }

    if (mounted) setState(() => _isCalculatingFare = true);

    final bookingService = BookingService();
    final voucherService = VoucherService();
    FareBreakdown fareBreakdown;
    
    // Prepare stop info for geofence checking
    List<String>? stopNames = _stopAddresses.isNotEmpty ? _stopAddresses : null;
    List<Map<String, double>>? stopCoordinates = _stops.isNotEmpty 
        ? _stops.map((s) => {'latitude': s.latitude, 'longitude': s.longitude}).toList()
        : null;
    
    try {
    if (_stops.isNotEmpty) {
      // Use actual route distance for the full multi-stop route
      // _actualRouteDistanceKm already covers pickup → stop1 → stop2 → ... → destination
      fareBreakdown = await bookingService.getFareBreakdown(
        _pickupLatLng!.latitude,
        _pickupLatLng!.longitude,
        _destinationLatLng!.latitude,
        _destinationLatLng!.longitude,
        actualDistanceKm: _actualRouteDistanceKm,
        destinationName: _destination,
        stopNames: stopNames,
        stopCoordinates: stopCoordinates,
      );
      
      // Add one base fare per stop
      final extraBaseFare = fareBreakdown.baseFare * _stops.length;
      fareBreakdown = FareBreakdown(
        baseFare: fareBreakdown.baseFare * (1 + _stops.length),
        distanceKm: fareBreakdown.distanceKm,
        distanceCharge: fareBreakdown.distanceCharge,
        estimatedTimeMinutes: fareBreakdown.estimatedTimeMinutes,
        timeCharge: fareBreakdown.timeCharge,
        tollFee: fareBreakdown.tollFee,
        baseTotalFare: fareBreakdown.baseTotalFare + extraBaseFare,
        driverFare: fareBreakdown.driverFare + extraBaseFare,
        userFare: fareBreakdown.userFare + extraBaseFare,
        driverCommission: fareBreakdown.driverCommission,
        userBookingFee: fareBreakdown.userBookingFee,
        driverCommissionRate: fareBreakdown.driverCommissionRate,
        geofenceMultiplier: fareBreakdown.geofenceMultiplier,
        geofenceName: fareBreakdown.geofenceName,
        geofenceType: fareBreakdown.geofenceType,
        fareBeforeMultiplier: fareBreakdown.fareBeforeMultiplier + extraBaseFare,
        isNighttime: fareBreakdown.isNighttime,
        nighttimeDiscount: fareBreakdown.nighttimeDiscount,
        placeDiscountAmount: fareBreakdown.placeDiscountAmount,
        placeDiscountName: fareBreakdown.placeDiscountName,
        placeDiscountType: fareBreakdown.placeDiscountType,
        placeDiscountValue: fareBreakdown.placeDiscountValue,
      );
    } else {
      // No stops - calculate fare for pickup → destination only
      fareBreakdown = await bookingService.getFareBreakdown(
        _pickupLatLng!.latitude,
        _pickupLatLng!.longitude,
        _destinationLatLng!.latitude,
        _destinationLatLng!.longitude,
        actualDistanceKm: _actualRouteDistanceKm,
        destinationName: _destination,
      );
    }

    // Pre-fetch auto-apply promotion for this fare (runs in parallel with UI update)
    VoucherResult? autoPromo;
    try {
      autoPromo = await voucherService.getAutoApplyPromotion(fareBreakdown.finalTotal);
    } catch (e) {
      // Silently fail — promo just won't show
    }

    // ELLIECODE — log the final total the card shows (after the auto-promo discount).
    final double beforePromo = fareBreakdown.finalTotal;
    final double placeDiscount = fareBreakdown.placeDiscountAmount;
    final double promoDiscount = (autoPromo != null && autoPromo.isValid)
        ? autoPromo.discountAmount
        : 0.0;
    final double afterPromo = beforePromo - placeDiscount - promoDiscount;
    debugPrint('[FARE_TOTAL] userFare(before promo)=${beforePromo.round()} '
        '| placeDiscount=-${placeDiscount.round()} '
        '| promo="${autoPromo?.title ?? 'none'}" promoDiscount=-${promoDiscount.round()} '
        '| TOTAL SHOWN=${afterPromo.round()} (saved ${(placeDiscount + promoDiscount).round()})');

    if (!mounted) return;
    setState(() {
      _previewFareBreakdown = fareBreakdown;
      _previewAutoPromo = autoPromo;
      _isCalculatingFare = false;
    });
    } catch (e) {
      if (mounted) setState(() => _isCalculatingFare = false);
    }
  }  // Build fare rate row widget
  Widget _buildFareRateRow(String label, String value, {bool isWarning = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: isWarning ? Colors.orange[700] : Colors.grey[700],
            fontWeight: isWarning ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isWarning ? Colors.orange[700] : Colors.grey[800],
          ),
        ),
      ],
    );
  }

  // Show fullscreen map for better navigation
  void _showFullscreenMap() {
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => _FullscreenMapView(
          pickupLatLng: _pickupLatLng!,
          destinationLatLng: _destinationLatLng!,
          stops: _stops,
          stopAddresses: _stopAddresses,
          pickupAddress: _pickupLocation,
          destinationAddress: _destination,
          fullPreviewRoute: _fullPreviewRoute,
          stopRoute: _stopRoute,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          const begin = Offset(0.0, 1.0);
          const end = Offset.zero;
          const curve = Curves.easeInOut;
          
          var tween = Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
          var offsetAnimation = animation.drive(tween);
          
          return SlideTransition(
            position: offsetAnimation,
            child: child,
          );
        },
        transitionDuration: Duration(milliseconds: 400),
      ),
    );
  }

  // Build markers for preview map
  Set<Marker> _buildPreviewMarkers() {
    Set<Marker> markers = {};
    
    // Pickup marker (green)
    if (_pickupLatLng != null) {
      markers.add(
        Marker(
          markerId: MarkerId('preview_pickup'),
          position: LatLng(_pickupLatLng!.latitude, _pickupLatLng!.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
          infoWindow: InfoWindow(title: 'Pickup'),
        ),
      );
    }
    
    // Destination marker (red)
    if (_destinationLatLng != null) {
      markers.add(
        Marker(
          markerId: MarkerId('preview_destination'),
          position: LatLng(_destinationLatLng!.latitude, _destinationLatLng!.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: InfoWindow(title: 'Destination'),
        ),
      );
    }
    
    // Stop markers (orange) - multiple stops
    for (int i = 0; i < _stops.length; i++) {
      markers.add(
        Marker(
          markerId: MarkerId('preview_stop_$i'),
          position: LatLng(_stops[i].latitude, _stops[i].longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
          infoWindow: InfoWindow(
            title: 'Stop ${i + 1}',
            snippet: _stopAddresses[i],
          ),
        ),
      );
    }
    
    return markers;
  }

  // Build polylines for preview map
  Set<Polyline> _buildPreviewPolylines() {
    Set<Polyline> polylines = {};
    
    // Main route (pickup to destination)
    if (_fullPreviewRoute.isNotEmpty) {
      polylines.add(
        Polyline(
          polylineId: PolylineId('preview_main_route'),
          points: _fullPreviewRoute,
          color: ThemeService.primary,
          width: 5,
        ),
      );
    }
    
    // Stop route (destination to stop)
    if (_stopRoute.isNotEmpty) {
      polylines.add(
        Polyline(
          polylineId: PolylineId('preview_stop_route'),
          points: _stopRoute,
          color: ThemeService.primary,
          width: 5,
        ),
      );
    }
    
    return polylines;
  }

  // Add markers to preview Mapbox map
  // Update map bounds to fit all markers with padding (Google Maps version)
  Future<void> _updatePreviewMapBounds() async {
    if (_previewGoogleMapController == null || _pickupLatLng == null || _destinationLatLng == null) return;
    
    try {
      // Calculate bounds including all stops
      double minLat = _pickupLatLng!.latitude < _destinationLatLng!.latitude
          ? _pickupLatLng!.latitude
          : _destinationLatLng!.latitude;
      double maxLat = _pickupLatLng!.latitude > _destinationLatLng!.latitude
          ? _pickupLatLng!.latitude
          : _destinationLatLng!.latitude;
      double minLng = _pickupLatLng!.longitude < _destinationLatLng!.longitude
          ? _pickupLatLng!.longitude
          : _destinationLatLng!.longitude;
      double maxLng = _pickupLatLng!.longitude > _destinationLatLng!.longitude
          ? _pickupLatLng!.longitude
          : _destinationLatLng!.longitude;
      
      // Include all stops in bounds calculation
      for (var stop in _stops) {
        if (stop.latitude < minLat) minLat = stop.latitude;
        if (stop.latitude > maxLat) maxLat = stop.latitude;
        if (stop.longitude < minLng) minLng = stop.longitude;
        if (stop.longitude > maxLng) maxLng = stop.longitude;
      }

      // Create bounds
      LatLngBounds bounds = LatLngBounds(
        southwest: LatLng(minLat, minLng),
        northeast: LatLng(maxLat, maxLng),
      );

      // Animate camera to show all markers
      await _previewGoogleMapController!.animateCamera(
        CameraUpdate.newLatLngBounds(bounds, 50), // 50px padding
      );
    } catch (e) {
    }
  }

  // Fetch and draw route for preview map with smooth animation
  Future<void> _fetchPreviewRoute() async {
    if (_pickupLatLng == null || _destinationLatLng == null) return;
    
    try {
      List<LatLng> completeRoute = [];
      double totalDistanceMeters = 0.0; // Track actual road distance in meters
      
      if (_stops.isEmpty) {
        // Simple route: Pickup → Destination
        final url = Uri.parse(
          ApiConfig.getDirectionsUrl(
            origin: '${_pickupLatLng!.latitude},${_pickupLatLng!.longitude}',
            destination: '${_destinationLatLng!.latitude},${_destinationLatLng!.longitude}',
          )
        );
        
        final response = await http
            .get(url, headers: {'x-api-key': ApiConfig.API_SECRET_KEY})
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data['success'] == true && data['routes'] != null && data['routes'].isNotEmpty) {
            final polylineString = data['routes'][0]['geometry']['encoded'];
            completeRoute = _decodePolyline(polylineString);

            final distance = data['routes'][0]['distance'];
            if (distance != null && distance['meters'] != null) {
              totalDistanceMeters = (distance['meters'] as num).toDouble();
            }
          }
        }
      } else {
        // Multi-stop route: Pickup → Stop1 → Stop2 → ... → Destination
        List<LocationData> waypoints = [
          _pickupLatLng!,
          ..._stops,
          _destinationLatLng!,
        ];
        
        // Fetch route segments between consecutive waypoints
        for (int i = 0; i < waypoints.length - 1; i++) {
          final origin = waypoints[i];
          final destination = waypoints[i + 1];
          
          final url = Uri.parse(
            ApiConfig.getDirectionsUrl(
              origin: '${origin.latitude},${origin.longitude}',
              destination: '${destination.latitude},${destination.longitude}',
            )
          );
          
          final response = await http
              .get(url, headers: {'x-api-key': ApiConfig.API_SECRET_KEY})
              .timeout(const Duration(seconds: 15));
          if (response.statusCode == 200) {
            final data = json.decode(response.body);
            if (data['success'] == true && data['routes'] != null && data['routes'].isNotEmpty) {
              final polylineString = data['routes'][0]['geometry']['encoded'];
              final segmentRoute = _decodePolyline(polylineString);

              final distance = data['routes'][0]['distance'];
              if (distance != null && distance['meters'] != null) {
                totalDistanceMeters += (distance['meters'] as num).toDouble();
              }
              
              // Add segment to complete route (avoid duplicating connection points)
              if (completeRoute.isEmpty) {
                completeRoute.addAll(segmentRoute);
              } else {
                // Skip first point of segment as it's the same as last point of previous segment
                if (segmentRoute.isNotEmpty) {
                  completeRoute.addAll(segmentRoute.skip(1));
                }
              }
            }
          }
        }
      }
      
      // Update UI with new route and store actual distance
      if (completeRoute.isNotEmpty && mounted) {
        setState(() {
          _fullPreviewRoute = completeRoute;
          _stopRoute = []; // Not needed anymore as we have complete route
          // Convert meters to kilometers and store
          _actualRouteDistanceKm = totalDistanceMeters > 0 ? totalDistanceMeters / 1000.0 : null;
        });
        
        
        // Update map bounds to fit all markers
        await _updatePreviewMapBounds();
        
        _hasDrawnRoute = true; // Mark route as drawn
      }
    } catch (e) {
    } finally {
      // Always recalculate fare (uses road distance when route succeeded, Haversine otherwise)
      if (mounted) {
        await _calculatePreviewFare();
      }
    }
  }

  // Decode Google polyline format
  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> points = [];
    int index = 0, len = encoded.length;
    int lat = 0, lng = 0;

    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }

  // Encode polyline to Google polyline format for Static Maps API
  String _encodePolyline(List<LatLng> points) {
    if (points.isEmpty) return '';
    
    StringBuffer encoded = StringBuffer();
    int prevLat = 0;
    int prevLng = 0;

    for (var point in points) {
      int lat = (point.latitude * 1E5).round();
      int lng = (point.longitude * 1E5).round();

      int dLat = lat - prevLat;
      int dLng = lng - prevLng;

      encoded.write(_encodeValue(dLat));
      encoded.write(_encodeValue(dLng));

      prevLat = lat;
      prevLng = lng;
    }

    return encoded.toString();
  }

  // Helper method to encode a single value for polyline
  String _encodeValue(int value) {
    int encoded = value < 0 ? ~(value << 1) : (value << 1);
    StringBuffer result = StringBuffer();

    while (encoded >= 0x20) {
      result.writeCharCode((0x20 | (encoded & 0x1f)) + 63);
      encoded >>= 5;
    }

    result.writeCharCode(encoded + 63);
    return result.toString();
  }

  void _showRoutePreview(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RoutePreviewScreen(
          pickupLocation: _pickupLatLng!,
          destinationLocation: _destinationLatLng!,
          pickupAddress: _pickupLocation,
          destinationAddress: _destination,
        ),
      ),
    );
  }

  Widget _buildPreviewFareBreakdownCard() {
    return AnimatedSize(
      duration: Duration(milliseconds: 400),
      curve: Curves.easeInOut,
      child: _pickupLatLng != null && _destinationLatLng != null && _previewFareBreakdown != null
          ? Container(
              margin: EdgeInsets.only(top: 12),
              padding: EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Colors.white, ThemeService.c50.withOpacity(0.55)],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: ThemeService.c100, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: ThemeService.primary.withOpacity(0.08),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: ThemeService.c50,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.receipt_long_rounded,
                            color: ThemeService.c600, size: 18),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Fare Breakdown',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: Colors.grey[900],
                                letterSpacing: -0.3,
                              ),
                            ),
                            if (_stops.isNotEmpty)
                              Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Text(
                                  '${_stops.length} stop${_stops.length > 1 ? 's' : ''} · ${_previewFareBreakdown!.distanceKm.toStringAsFixed(1)} km · ${_previewFareBreakdown!.estimatedTimeMinutes.round()} min',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey[600],
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              )
                            else
                              Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Text(
                                  '${_previewFareBreakdown!.distanceKm.toStringAsFixed(1)} km · ${_previewFareBreakdown!.estimatedTimeMinutes.round()} min',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey[600],
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_stops.isNotEmpty) ...[
                    SizedBox(height: 14),
                    _buildTripSegmentsList(),
                    SizedBox(height: 8),
                    Divider(color: Colors.grey[200], thickness: 1, height: 1),
                  ],
                  SizedBox(height: 14),
                  if (!_previewFareBreakdown!.hasGeofenceMultiplier) ...[
                  _buildFareRateRow('Base Fare', '₱${_previewFareBreakdown!.baseFare.round()}'),
                  SizedBox(height: 8),
                  _buildFareRateRow(
                    'Distance (${_previewFareBreakdown!.distanceKm.toStringAsFixed(1)} km)',
                    '₱${_previewFareBreakdown!.distanceCharge.round()}',
                  ),
                  SizedBox(height: 8),
                  _buildFareRateRow(
                    'Time (${_previewFareBreakdown!.estimatedTimeMinutes.round()} min)',
                    '₱${_previewFareBreakdown!.timeCharge.round()}',
                  ),
                  if (_previewFareBreakdown!.tollFee > 0) ...[
                    SizedBox(height: 8),
                    _buildFareRateRow('Toll Fee', '₱${_previewFareBreakdown!.tollFee.round()}'),
                  ],
                  if (_previewFareBreakdown!.discountAmount > 0) ...[
                    SizedBox(height: 8),
                    _buildFareRateRow(
                      'Discount (${_previewFareBreakdown!.discountRate.toStringAsFixed(0)}%)',
                      '-₱${_previewFareBreakdown!.discountAmount.round()}',
                    ),
                  ],
                  if (_previewFareBreakdown!.hasPlaceDiscount) ...[
                    SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _previewFareBreakdown!.placeDiscountType == "percentage"
                              ? 'Special Discount (${_previewFareBreakdown!.placeDiscountValue.toStringAsFixed(0)}%)'
                              : 'Special Discount',
                          style: TextStyle(
                            fontSize: 13,
                            color: const Color(0xFF0EA5E9),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '-₱${_previewFareBreakdown!.placeDiscountAmount.round()}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF0EA5E9),
                          ),
                        ),
                      ],
                    ),
                  ],
                  // Auto-apply promo discount line
                  if (_previewAutoPromo != null && _previewAutoPromo!.isValid) ...[
                    SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Row(
                            children: [
                              Icon(Icons.auto_awesome, color: Colors.green[600], size: 14),
                              SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _previewAutoPromo!.title ?? 'Promo',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.green[700],
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if ((_previewAutoPromo!.voucher?['perUserLimit'] as num?)?.toInt() != null &&
                                  (_previewAutoPromo!.voucher!['perUserLimit'] as num).toInt() > 0) ...[
                                SizedBox(width: 6),
                                () {
                                  final perUserLimit = (_previewAutoPromo!.voucher!['perUserLimit'] as num).toInt();
                                  final userUsage = (_previewAutoPromo!.voucher!['userUsage'] as Map<String, dynamic>? ?? {});
                                  final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
                                  final used = (userUsage[uid] as num?)?.toInt() ?? 0;
                                  final remaining = perUserLimit - used;
                                  return Container(
                                    padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: Colors.green[50],
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '$remaining use${remaining == 1 ? '' : 's'} left',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.green[600],
                                      ),
                                    ),
                                  );
                                }(),
                              ],
                            ],
                          ),
                        ),
                        Text(
                          '-₱${_previewAutoPromo!.discountAmount.round()}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.green[700],
                          ),
                        ),
                      ],
                    ),
                  ],
                  SizedBox(height: 12),
                  Divider(color: Colors.grey[300], thickness: 1.5),
                  SizedBox(height: 12),
                  ],
                  // Referral discount for referred users
                  if (_isReferredUser && _mainReferralWalletBalance > 0) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.card_giftcard, color: Colors.purple[600], size: 16),
                            SizedBox(width: 6),
                            Text(
                              'Referral Discount',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.purple[700],
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '-₱${_mainReferralWalletBalance.clamp(0, _previewFareBreakdown!.finalTotal).toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.purple[700],
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 12),
                    Divider(color: Colors.grey[300], thickness: 1.5),
                    SizedBox(height: 12),
                  ],
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Fare',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey[800],
                        ),
                      ),
                      Builder(builder: (context) {
                        final base = _previewFareBreakdown!.finalTotal;
                        double total = base;
                        // elliecode — count the auto-promo ONCE. Once the booking
                        // sheet recalculates, _persistedVoucherDiscount already
                        // INCLUDES the auto-promo (and any manual vouchers), which
                        // is also what the booking charges. Before that it's 0, so
                        // fall back to the previewed auto-promo. Previously we
                        // subtracted both, double-counting the discount in the total.
                        final autoPromoAmt = (_previewAutoPromo != null && _previewAutoPromo!.isValid)
                            ? _previewAutoPromo!.discountAmount
                            : 0.0;
                        final voucherAndPromo = _persistedVoucherDiscount > 0
                            ? _persistedVoucherDiscount
                            : autoPromoAmt;
                        total -= voucherAndPromo;
                        if (_isReferredUser && _mainReferralWalletBalance > 0) {
                          total -= _mainReferralWalletBalance.clamp(0, base);
                        }
                        total -= _persistedPointsDiscount;
                        total -= _persistedReferralWalletDiscount;
                        final hasAnyDiscount = voucherAndPromo > 0
                            || (_isReferredUser && _mainReferralWalletBalance > 0)
                            || _persistedPointsDiscount > 0
                            || _persistedReferralWalletDiscount > 0;
                        final clamped = total.clamp(0.0, base);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (hasAnyDiscount)
                              Text(
                                '₱${base.round()}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey[400],
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            Text(
                              '₱${clamped.round()}',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: ThemeService.c700,
                              ),
                          ),
                        ],
                        );
                      }),
                    ],
                  ),
                  if ((_persistedVoucherDiscount > 0 ? _persistedVoucherDiscount : (_previewAutoPromo?.discountAmount ?? 0)) > 0 || (_isReferredUser && _mainReferralWalletBalance > 0) || _persistedPointsDiscount > 0 || _persistedReferralWalletDiscount > 0) ...[
                    SizedBox(height: 8),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.green[50],
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.green[200]!),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.savings, color: Colors.green[700], size: 16),
                          SizedBox(width: 6),
                          Text(
                            'You save ₱${((_persistedVoucherDiscount > 0 ? _persistedVoucherDiscount : (_previewAutoPromo?.discountAmount ?? 0)) + (_isReferredUser ? _mainReferralWalletBalance.clamp(0, _previewFareBreakdown!.finalTotal) : 0) + _persistedPointsDiscount + _persistedReferralWalletDiscount).round()}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.green[700],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            )
          : SizedBox.shrink(),
    );
  }

  /// Format a scheduled date as "Mon, May 5" style label.
  String _formatScheduleDate(DateTime d) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final today = DateTime.now();
    final tomorrow = today.add(Duration(days: 1));
    final isToday = d.year == today.year && d.month == today.month && d.day == today.day;
    final isTomorrow = d.year == tomorrow.year && d.month == tomorrow.month && d.day == tomorrow.day;
    if (isToday) return 'Today, ${months[d.month - 1]} ${d.day}';
    if (isTomorrow) return 'Tomorrow, ${months[d.month - 1]} ${d.day}';
    return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}';
  }

  /// Modern bottom-sheet date picker using CupertinoDatePicker.
  /// Disallows past dates and limits to 30 days ahead.
  Future<DateTime?> _showModernDatePicker(
    BuildContext context, {
    required DateTime initial,
  }) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime selected = initial.isBefore(today) ? today : initial;
    return await showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _ModernPickerSheet(
        title: 'Select Date',
        icon: Icons.calendar_today_rounded,
        onConfirm: () => Navigator.pop(ctx, selected),
        child: SizedBox(
          height: 240,
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.date,
            initialDateTime: selected,
            minimumDate: today,
            maximumDate: today.add(Duration(days: 30)),
            onDateTimeChanged: (d) => selected = d,
          ),
        ),
      ),
    );
  }

  /// Modern bottom-sheet time picker using CupertinoDatePicker.
  /// If [scheduledDate] is today, prevents picking a time already in the past.
  Future<TimeOfDay?> _showModernTimePicker(
    BuildContext context, {
    required DateTime? scheduledDate,
    required TimeOfDay initial,
  }) async {
    final now = DateTime.now();
    final isToday = scheduledDate != null &&
        scheduledDate.year == now.year &&
        scheduledDate.month == now.month &&
        scheduledDate.day == now.day;
    DateTime base = scheduledDate ?? DateTime(now.year, now.month, now.day);
    DateTime selected = DateTime(
      base.year,
      base.month,
      base.day,
      initial.hour,
      initial.minute,
    );
    if (isToday && selected.isBefore(now.add(Duration(minutes: 5)))) {
      selected = now.add(Duration(minutes: 15));
    }
    // Round selected up to nearest 5-minute boundary (CupertinoDatePicker requires it).
    final remainder = selected.minute % 5;
    if (remainder != 0) {
      selected = selected.add(Duration(minutes: 5 - remainder));
      selected = DateTime(selected.year, selected.month, selected.day, selected.hour, selected.minute);
    }
    final minTime = isToday ? now.add(Duration(minutes: 5)) : null;
    return await showModalBottomSheet<TimeOfDay>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _ModernPickerSheet(
        title: 'Select Time',
        icon: Icons.access_time_rounded,
        onConfirm: () {
          if (minTime != null && selected.isBefore(minTime)) {
            ScaffoldMessenger.of(ctx).showSnackBar(
              SnackBar(
                content: Text('Please pick a time at least 5 minutes from now'),
                backgroundColor: Colors.red[600],
                behavior: SnackBarBehavior.floating,
              ),
            );
            return;
          }
          Navigator.pop(ctx, TimeOfDay(hour: selected.hour, minute: selected.minute));
        },
        child: SizedBox(
          height: 240,
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.time,
            use24hFormat: false,
            initialDateTime: selected,
            minuteInterval: 5,
            onDateTimeChanged: (d) => selected = d,
          ),
        ),
      ),
    );
  }

  /// Modern per-leg fare list shown inside the fare breakdown card when
  /// stops are present. Pickup → Stop 1 → Stop 2 → ... → Destination.
  Widget _buildTripSegmentsList() {
    if (_pickupLatLng == null || _destinationLatLng == null) {
      return const SizedBox.shrink();
    }
    final bookingService = BookingService();
    // Build ordered waypoints: Pickup, then each Stop in order, then Destination.
    // Each consecutive pair becomes one paid leg.
    final segments = <Map<String, dynamic>>[];
    if (_stops.isEmpty) {
      segments.add({
        'fromLabel': 'Pickup',
        'toLabel': 'Destination',
        'from': _pickupLatLng!,
        'to': _destinationLatLng!,
      });
    } else {
      // Pickup -> Stop 1
      segments.add({
        'fromLabel': 'Pickup',
        'toLabel': 'Stop 1',
        'from': _pickupLatLng!,
        'to': _stops[0],
      });
      // Stop i -> Stop i+1
      for (int i = 0; i < _stops.length - 1; i++) {
        segments.add({
          'fromLabel': 'Stop ${i + 1}',
          'toLabel': 'Stop ${i + 2}',
          'from': _stops[i],
          'to': _stops[i + 1],
        });
      }
      // Last Stop -> Destination
      segments.add({
        'fromLabel': 'Stop ${_stops.length}',
        'toLabel': 'Destination',
        'from': _stops.last,
        'to': _destinationLatLng!,
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Trip Segments',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.grey[500],
            letterSpacing: 0.6,
          ),
        ),
        SizedBox(height: 8),
        ...segments.asMap().entries.map((entry) {
          final idx = entry.key;
          final seg = entry.value;
          final isLast = idx == segments.length - 1;
          return Padding(
            padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey[200]!),
              ),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ThemeService.c50,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${idx + 1}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: ThemeService.c700,
                      ),
                    ),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            seg['fromLabel'] as String,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey[800],
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(Icons.arrow_forward_rounded,
                              size: 12, color: Colors.grey[400]),
                        ),
                        Flexible(
                          child: Text(
                            seg['toLabel'] as String,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey[800],
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 8),
                  FutureBuilder<FareBreakdown>(
                    future: bookingService.getFareBreakdown(
                      (seg['from'] as dynamic).latitude as double,
                      (seg['from'] as dynamic).longitude as double,
                      (seg['to'] as dynamic).latitude as double,
                      (seg['to'] as dynamic).longitude as double,
                    ),
                    builder: (context, snap) {
                      if (snap.hasData) {
                        return Text(
                          '₱${snap.data!.finalTotal.round()}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ThemeService.c700,
                          ),
                        );
                      }
                      return SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: ThemeService.c400,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  /// Inline confirm-booking panel mounted directly on the homepage once a
  /// destination is selected and the fare is ready. Reuses the same content
  /// builder as the old bottom-sheet modal but renders it as a card.
  Widget _buildInlineBookingPanel() {
    if (_pickupLatLng == null || _destinationLatLng == null || _previewFareBreakdown == null) {
      return const SizedBox.shrink();
    }
    final FareBreakdown fareBreakdown = _previewFareBreakdown!;
    final fare = fareBreakdown.finalTotal;
    final totalMinutes = fareBreakdown.estimatedTimeMinutes;
    String estimatedTime;
    if (totalMinutes < 60) {
      estimatedTime = '${totalMinutes.round()} mins';
    } else {
      final hours = (totalMinutes / 60).floor();
      final mins = (totalMinutes % 60).round();
      estimatedTime = mins > 0 ? '${hours}h ${mins}m' : '${hours}h';
    }

    return FutureBuilder<Map<String, dynamic>?>(
      future: AuthService().getUserData(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data == null) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 28),
            alignment: Alignment.center,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: ThemeService.c400),
          );
        }
        return _buildBookingConfirmationModal(
          context,
          fare,
          estimatedTime,
          snapshot.data!,
          BookingService(),
          fareBreakdown,
          inline: true,
          onClose: () {
            if (!mounted) return;
            setState(() {
              _destination = 'Where would you like to go?';
              _destinationDetails = '';
              _destinationLatLng = null;
              _previewFareBreakdown = null;
              _previewAutoPromo = null;
              _bookingModalState = null;
            });
          },
        );
      },
    );
  }

  void _showBookingDialog(BuildContext context) async {
    
    // CHECK FOR UNPAID CANCELLATION FEES - BLOCK BOOKING DIALOG FROM OPENING
    if (_unpaidCancellationFees > 0) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (BuildContext context) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                Icon(Icons.block, color: Colors.red[700], size: 32),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Booking Blocked',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.red[900],
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You cannot book a ride because you have an unpaid cancellation fee.',
                  style: TextStyle(fontSize: 15, height: 1.5),
                ),
                SizedBox(height: 16),
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red[50],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red[200]!),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Amount Due:',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey[700],
                        ),
                      ),
                      Text(
                        '₱${_unpaidCancellationFees.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Colors.red[900],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 12),
                Text(
                  'Please pay this fee before booking a new ride.',
                  style: TextStyle(fontSize: 13, color: Colors.grey[600], fontStyle: FontStyle.italic),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                child: Text(
                  'Cancel',
                  style: TextStyle(color: Colors.grey[600]),
                ),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: ThemeService.c600,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text('Go to Wallet'),
              ),
            ],
          );
        },
      );
      return; // Stop here - don't show booking dialog
    }
    
    if (_pickupLatLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please set your pickup location first'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if (_destinationLatLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please set your destination first'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Check if fare breakdown is calculated
    if (_previewFareBreakdown == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please wait for fare calculation'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Use the same fare breakdown that's shown in the preview card
    // This ensures consistency between what user sees before and during booking
    final FareBreakdown fareBreakdown = _previewFareBreakdown!;
    final fare = fareBreakdown.finalTotal;
    
    // Calculate total estimated time (already included in fareBreakdown from all stops)
    final totalMinutes = fareBreakdown.estimatedTimeMinutes;
    String estimatedTime;
    
    if (totalMinutes < 60) {
      estimatedTime = '${totalMinutes.round()} mins';
    } else {
      final hours = (totalMinutes / 60).floor();
      final mins = (totalMinutes % 60).round();
      estimatedTime = mins > 0 ? '${hours}h ${mins}m' : '${hours}h';
    }

    // Get user data
    final authService = AuthService();
    final userData = await authService.getUserData();

    if (userData == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to load user data'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    // Initialize booking service
    final bookingService = BookingService();

    // Show confirmation modal
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _buildBookingConfirmationModal(
        context,
        fare,
        estimatedTime,
        userData,
        bookingService,
        fareBreakdown,
      ),
    ).whenComplete(() {
      _bookingModalState = null;
    });
  }

  Widget _buildBookingConfirmationModal(
    BuildContext context,
    double fare,
    String estimatedTime,
    Map<String, dynamic> userData,
    BookingService bookingService,
    FareBreakdown fareBreakdown, {
    bool inline = false,
    VoidCallback? onClose,
  }) {
    // Use instance-level state map to persist values across parent rebuilds
    _bookingModalState ??= {
      'isLoading': false,
      'isProcessingOnlinePayment': false,
      'bookingType': 'now', // 'now' or 'later'
      'paymentMethod': 'cash', // 'cash' or 'online' or saved card ID - will be loaded from SharedPreferences
      'quietRide': false, // Quiet ride preference - will be loaded from SharedPreferences
      'scheduledDate': null as DateTime?,
      'scheduledTime': null as TimeOfDay?,
      'savedCards': <Map<String, dynamic>>[],
      'linkedEwallets': <Map<String, dynamic>>[],
      'mayaLinkedMasks': <String, String>{},
      'loadingCards': true,
      'loadingEwallets': true,
      'loadingMayaLink': true,
      'loadingMayaCards': true,
      'hasLoadedSavedPaymentMethod': false, // Track if we've loaded the saved payment method
      'hasLoadedQuietRide': false, // Track if we've loaded the quiet ride preference
      'hasLoadedAutoPromotion': _persistedAppliedVouchers.isNotEmpty || _userExplicitlyRemovedVoucher, // Skip auto-load if vouchers persisted or user removed them
      'voucherCode': '',
      'appliedVouchers': List<VoucherResult>.from(_persistedAppliedVouchers),
      'totalVoucherDiscount': _persistedVoucherDiscount,
      'isApplyingVoucher': false,
      'voucherController': TextEditingController(),
      'autoPromotionResults': List<VoucherResult>.from(_persistedAutoPromotions),
      'isVoucherExpanded': false,
      'isAppliedVouchersExpanded': true,
      'availableVouchers': <Map<String, dynamic>>[],
      'hasLoadedVouchers': false,
      'usePoints': _persistedUsePoints,
      'pointsToUse': _persistedPointsToUse,
      'pointsDiscount': _persistedPointsDiscount,
      'referralWalletBalance': 0.0,
      'referralWalletDiscount': _persistedReferralWalletDiscount,
      'useReferralWallet': _persistedUseReferralWallet,
      'isReferredUser': _isReferredUser,
      'hasLoadedReferralWallet': false,
    };
    final modalState = _bookingModalState!;

    // Helper to recalculate total voucher discount
    void recalcTotalDiscount(StateSetter setModalState) {
      final vouchers = modalState['appliedVouchers'] as List<VoucherResult>;
      final autoPromos = modalState['autoPromotionResults'] as List<VoucherResult>;
      double total = 0;
      for (final v in vouchers) {
        total += v.discountAmount;
      }
      for (final v in autoPromos) {
        total += v.discountAmount;
      }
      // Cap total discount at fare amount
      if (total > fare) total = fare;
      setModalState(() {
        modalState['totalVoucherDiscount'] = total;
      });
      // Persist voucher state so it survives modal dismiss/reopen
      _persistedAppliedVouchers = List<VoucherResult>.from(vouchers);
      _persistedVoucherDiscount = total;
      _persistedAutoPromotions = List<VoucherResult>.from(autoPromos);
    }

    // Apply user-selected vouchers from Settings AND auto-apply promotions
    Future<void> loadAutoPromotion(StateSetter setModalState) async {
      if (modalState['hasLoadedAutoPromotion'] == true) return;
      try {
        setModalState(() {
          modalState['hasLoadedAutoPromotion'] = true;
        });

        // Reload latest selected vouchers from SharedPreferences
        await _loadSelectedVouchers();

        final appliedVouchers = modalState['appliedVouchers'] as List<VoucherResult>;
        final voucherService = VoucherService();

        // Apply user-selected vouchers from Settings (re-validate each one first)
        for (final selected in _selectedVouchers) {
          // Skip if already applied (avoid duplicates)
          final alreadyApplied = appliedVouchers.any((av) =>
            av.voucherId == selected.voucherId ||
            (av.voucher?['code'] != null && selected.voucher?['code'] != null &&
             av.voucher!['code'] == selected.voucher!['code'])
          );
          if (alreadyApplied) continue;

          // Re-validate the voucher against Firestore to check if it's still valid
          final code = selected.voucher?['code'] as String?;
          if (code != null && code.isNotEmpty) {
            final validation = await voucherService.validateVoucher(code, fare);
            if (!validation.isValid) {
              continue; // Skip expired/invalid vouchers
            }
          }

          // Recalculate discount for actual fare
          final recalculated = selected.calculateDiscount(fare);
          if (recalculated > 0) {
            // Check minimum amount requirement
            final minAmount = selected.minimumAmount ?? 0;
            if (fare >= minAmount) {
              final updatedVoucher = VoucherResult.valid(
                voucherId: selected.voucherId ?? '',
                title: selected.title ?? 'Voucher',
                discountType: selected.discountType ?? 'percentage',
                discountValue: selected.discountValue ?? 0,
                discountAmount: recalculated,
                message: 'Applied from settings',
                voucher: selected.voucher ?? {},
                maximumDiscount: selected.maximumDiscount,
                minimumAmount: selected.minimumAmount,
              );
              appliedVouchers.add(updatedVoucher);
            }
          }
        }

        // Auto-apply the best auto-apply promotion (always active, stacks with user vouchers)
        // Use pre-fetched promo from fare preview if available, otherwise fetch fresh
        final autoPromo = _previewAutoPromo ?? await voucherService.getAutoApplyPromotion(fare);
        if (autoPromo != null && autoPromo.isValid) {
          setModalState(() {
            (modalState['autoPromotionResults'] as List<VoucherResult>).clear();
            (modalState['autoPromotionResults'] as List<VoucherResult>).add(autoPromo);
          });
        }

        if (appliedVouchers.isNotEmpty || (modalState['autoPromotionResults'] as List<VoucherResult>).isNotEmpty) {
          setModalState(() {
            modalState['appliedVouchers'] = appliedVouchers;
          });
          recalcTotalDiscount(setModalState);
        }
      } catch (e) {
      }
    }

    // Load saved payment method and quiet ride from SharedPreferences
    Future<void> loadSavedPaymentMethod(StateSetter setModalState) async {
      if (modalState['hasLoadedSavedPaymentMethod'] == true) return;
      try {
        final prefs = await SharedPreferences.getInstance();
        final savedMethod = prefs.getString('last_payment_method') ?? 'cash';
        final savedQuietRide = prefs.getBool('last_quiet_ride') ?? false;
        // Valid one-time methods (all charged via Xendit). The native Maya
        // linking/vault methods (maya_linked_*, maya_card_*) were removed, so
        // a stale linked selection falls back to cash.
        final validMethods = ['cash', 'wallet', 'gcash', 'maya', 'qrph', 'card'];
        final isValidMethod = validMethods.contains(savedMethod);
        setModalState(() {
          modalState['paymentMethod'] = isValidMethod ? savedMethod : 'cash';
          modalState['quietRide'] = savedQuietRide;
          modalState['hasLoadedSavedPaymentMethod'] = true;
          modalState['hasLoadedQuietRide'] = true;
        });
      } catch (e) {
        setModalState(() {
          modalState['hasLoadedSavedPaymentMethod'] = true;
        });
      }
    }

    // Save payment method to SharedPreferences
    Future<void> savePaymentMethod(String method) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('last_payment_method', method);
      } catch (e) {
      }
    }

    // Save quiet ride preference to SharedPreferences
    Future<void> saveQuietRide(bool value) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('last_quiet_ride', value);
      } catch (e) {
      }
    }

    return StatefulBuilder(
      builder: (context, setModalState) {
        // Direct access to modalState map for state management
        final isLoading = modalState['isLoading'] as bool;
        final isProcessingOnlinePayment = modalState['isProcessingOnlinePayment'] as bool;
        final bookingType = modalState['bookingType'] as String;
        final paymentMethod = modalState['paymentMethod'] as String;
        final quietRide = modalState['quietRide'] as bool;
        final scheduledDate = modalState['scheduledDate'] as DateTime?;
        final scheduledTime = modalState['scheduledTime'] as TimeOfDay?;
        final savedCards = modalState['savedCards'] as List<Map<String, dynamic>>;
        final linkedEwallets = modalState['linkedEwallets'] as List<Map<String, dynamic>>;
        final mayaLinkedMasks = (modalState['mayaLinkedMasks'] as Map<String, String>?) ?? <String, String>{};
        final loadingCards = modalState['loadingCards'] as bool;
        final loadingEwallets = modalState['loadingEwallets'] as bool;
        final loadingMayaLink = (modalState['loadingMayaLink'] as bool?) ?? true;

        // Load saved cards - moved inside StatefulBuilder
        void loadSavedCards() async {
          try {
            final currentUser = FirebaseAuth.instance.currentUser;
            if (currentUser != null) {
              final cardsSnapshot = await FirebaseFirestore.instance
                  .collection('users')
                  .doc(currentUser.uid)
                  .collection('saved_cards')
                  .get();

              setModalState(() {
                modalState['savedCards'] = cardsSnapshot.docs
                    .map((doc) => {
                          'id': doc.id,
                          ...doc.data(),
                        })
                    .toList();
                modalState['loadingCards'] = false;
              });
            }
          } catch (e) {
            setModalState(() {
              modalState['loadingCards'] = false;
            });
          }
        }

        // Load linked e-wallets
        void loadLinkedEwallets() async {
          try {
            final currentUser = FirebaseAuth.instance.currentUser;
            if (currentUser != null) {
              final ewalletsSnapshot = await FirebaseFirestore.instance
                  .collection('users')
                  .doc(currentUser.uid)
                  .collection('linkedEwallets')
                  .where('status', isEqualTo: 'ACTIVE')
                  .get();

              setModalState(() {
                modalState['linkedEwallets'] = ewalletsSnapshot.docs
                    .map((doc) => {
                          'id': doc.id,
                          ...doc.data(),
                        })
                    .toList();
                modalState['loadingEwallets'] = false;
              });
            }
          } catch (e) {
            setModalState(() {
              modalState['loadingEwallets'] = false;
            });
          }
        }

        // Load the Maya-native linked wallet (separate from Xendit's linkedEwallets).
        void loadMayaLink() async {
          try {
            final links = await MayaLinkService.getAllLinks();
            if (!mounted) return;
            final masks = <String, String>{};
            for (final l in links) {
              final id = (l['linkId'] ?? '').toString();
              final masked = (l['maskedAccount'] ?? '').toString();
              if (id.isNotEmpty) masks[id] = masked;
            }
            setModalState(() {
              modalState['mayaLinkedMasks'] = masks;
              modalState['loadingMayaLink'] = false;
            });
          } catch (_) {
            if (!mounted) return;
            setModalState(() {
              modalState['loadingMayaLink'] = false;
            });
          }
        }

        // Load cards and e-wallets when modal opens (only on first build)
        if (loadingCards && savedCards.isEmpty) {
          loadSavedCards();
        }
        if (loadingEwallets && linkedEwallets.isEmpty) {
          loadLinkedEwallets();
        }
        if (loadingMayaLink && mayaLinkedMasks.isEmpty) {
          loadMayaLink();
        }
        // Populate the Maya card cache so a restored `maya_card_<id>`
        // method can be rendered as "VISA •••• 2010" instead of
        // falling back to the generic "Saved Card" label.
        if (modalState['loadingMayaCards'] == true) {
          modalState['loadingMayaCards'] = false;
          // ignore: unawaited_futures
          MayaCardService.listCards().then((_) {
            if (!mounted) return;
            setModalState(() {});
          }).catchError((_) {});
        }
        
        // Pre-load vouchers so they're instant when voucher modal opens
        if (modalState['hasLoadedVouchers'] != true) {
          modalState['hasLoadedVouchers'] = true;
          VoucherService().getActiveVouchers().then((vouchers) {
            if (mounted) {
              setModalState(() {
                // Only store promos that require a code (not auto-apply)
                modalState['availableVouchers'] = vouchers.where((v) {
                  final code = v['code'] as String? ?? '';
                  final autoApply = v['autoApply'] as bool? ?? false;
                  return code.isNotEmpty && !autoApply;
                }).toList();
              });
            }
          }).catchError((e) {
          });
        }
        
        // Load saved payment method (only once)
        if (modalState['hasLoadedSavedPaymentMethod'] != true) {
          loadSavedPaymentMethod(setModalState);
        }
        
        // Reload rebate settings from admin (only once per modal open)
        if (modalState['hasLoadedRebateSettings'] != true) {
          modalState['hasLoadedRebateSettings'] = true;
          RebatePointsService.loadSettings().then((_) {
            if (context.mounted) setModalState(() {});
          });
        }
        
        // Auto-detect applicable promotions (only once)
        if (modalState['hasLoadedAutoPromotion'] != true) {
          loadAutoPromotion(setModalState);
        }

        // Load referral wallet balance (instant — uses pre-fetched value from user doc stream)
        // For referred users: auto-apply. For referrers: toggle.
        if (modalState['hasLoadedReferralWallet'] != true) {
          modalState['hasLoadedReferralWallet'] = true;
          final balance = _mainReferralWalletBalance;
          if (balance > 0) {
            final maxDiscount = balance > fare ? fare : balance;
            modalState['referralWalletBalance'] = balance;
            modalState['isReferredUser'] = _isReferredUser;
            if (_isReferredUser) {
              // New referred user: auto-apply
              modalState['useReferralWallet'] = true;
              modalState['referralWalletDiscount'] = maxDiscount;
            } else if (modalState['useReferralWallet'] == true) {
              // Referrer: restore persisted toggle
              modalState['referralWalletDiscount'] = maxDiscount;
            }
          }
        }

        return Container(
          decoration: BoxDecoration(
            color: inline ? Colors.transparent : Color(0xFFF8F9FB),
            borderRadius: inline
                ? null
                : BorderRadius.only(
                    topLeft: Radius.circular(28),
                    topRight: Radius.circular(28),
                  ),
          ),
          child: SingleChildScrollView(
            // When inline, the outer page already scrolls and handles
            // keyboard insets, so don't add bottom inset padding here.
            physics: inline ? NeverScrollableScrollPhysics() : null,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: inline ? 0 : MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Handle bar (modal mode only)
                  if (!inline)
                    Container(
                      margin: EdgeInsets.only(top: 12, bottom: 6),
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  
                  Padding(
                    padding: inline
                        ? EdgeInsets.zero
                        : EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Title (hidden in inline mode — the homepage already provides context)
                        if (!inline) ...[
                          Text(
                            'Confirm Your Ride',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Colors.black87,
                              letterSpacing: -0.5,
                            ),
                          ),
                          SizedBox(height: 16),
                        ],

                        // Booking Type Selection
                        SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setModalState(() {
                                    modalState['bookingType'] = 'now';
                                  });
                                },
                                child: AnimatedContainer(
                                  duration: Duration(milliseconds: 200),
                                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: bookingType == 'now' ? ThemeService.c600 : Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: bookingType == 'now' ? ThemeService.c600 : Colors.grey[300]!,
                                    ),
                                    boxShadow: bookingType == 'now' ? [
                                      BoxShadow(color: ThemeService.c600.withValues(alpha: 0.3), blurRadius: 8, offset: Offset(0, 2)),
                                    ] : [],
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.flash_on_rounded,
                                        color: bookingType == 'now' ? Colors.white : Colors.grey[600],
                                        size: 16,
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        'Ride Now',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: bookingType == 'now' ? Colors.white : Colors.grey[700],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setModalState(() {
                                    modalState['bookingType'] = 'later';
                                  });
                                },
                                child: AnimatedContainer(
                                  duration: Duration(milliseconds: 200),
                                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: bookingType == 'later' ? ThemeService.c600 : Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: bookingType == 'later' ? ThemeService.c600 : Colors.grey[300]!,
                                    ),
                                    boxShadow: bookingType == 'later' ? [
                                      BoxShadow(color: ThemeService.c600.withValues(alpha: 0.3), blurRadius: 8, offset: Offset(0, 2)),
                                    ] : [],
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.schedule_rounded,
                                        color: bookingType == 'later' ? Colors.white : Colors.grey[600],
                                        size: 16,
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        'Schedule',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: bookingType == 'later' ? Colors.white : Colors.grey[700],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        // Schedule Date & Time (only show if 'later' is selected)
                        if (bookingType == 'later') ...[
                          SizedBox(height: 12),
                          Container(
                            padding: EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Colors.white, ThemeService.c50.withValues(alpha: 0.55)],
                              ),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: ThemeService.c100, width: 1),
                              boxShadow: [
                                BoxShadow(
                                  color: ThemeService.primary.withValues(alpha: 0.08),
                                  blurRadius: 14,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: EdgeInsets.all(7),
                                      decoration: BoxDecoration(
                                        color: ThemeService.c100,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(Icons.schedule_rounded,
                                          color: ThemeService.c700, size: 16),
                                    ),
                                    SizedBox(width: 10),
                                    Text(
                                      'Schedule For',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.grey[900],
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 12),
                                Row(
                                  children: [
                                    // Date Picker — modern pill
                                    Expanded(
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: () async {
                                          final date = await _showModernDatePicker(
                                            context,
                                            initial: scheduledDate ?? DateTime.now(),
                                          );
                                          if (date != null) {
                                            setModalState(() {
                                              modalState['scheduledDate'] = date;
                                              // If selected time is now in the past for the chosen date, clear it.
                                              final t = modalState['scheduledTime'] as TimeOfDay?;
                                              if (t != null) {
                                                final isToday = date.year == DateTime.now().year &&
                                                    date.month == DateTime.now().month &&
                                                    date.day == DateTime.now().day;
                                                if (isToday) {
                                                  final now = TimeOfDay.now();
                                                  if (t.hour < now.hour || (t.hour == now.hour && t.minute <= now.minute)) {
                                                    modalState['scheduledTime'] = null;
                                                  }
                                                }
                                              }
                                            });
                                          }
                                        },
                                        child: AnimatedContainer(
                                          duration: Duration(milliseconds: 200),
                                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                          decoration: BoxDecoration(
                                            color: scheduledDate != null
                                                ? ThemeService.c50
                                                : Colors.white,
                                            borderRadius: BorderRadius.circular(14),
                                            border: Border.all(
                                              color: scheduledDate != null
                                                  ? ThemeService.c300
                                                  : Colors.grey[200]!,
                                              width: 1,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.calendar_today_rounded,
                                                color: scheduledDate != null
                                                    ? ThemeService.c700
                                                    : Colors.grey[500],
                                                size: 18,
                                              ),
                                              SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'Date',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight: FontWeight.w600,
                                                        color: Colors.grey[500],
                                                        letterSpacing: 0.4,
                                                      ),
                                                    ),
                                                    SizedBox(height: 2),
                                                    Text(
                                                      scheduledDate == null
                                                          ? 'Select'
                                                          : _formatScheduleDate(scheduledDate),
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w700,
                                                        color: scheduledDate != null
                                                            ? ThemeService.c800
                                                            : Colors.grey[700],
                                                        letterSpacing: -0.2,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: 10),
                                    // Time Picker — modern pill
                                    Expanded(
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: () async {
                                          final time = await _showModernTimePicker(
                                            context,
                                            scheduledDate: scheduledDate,
                                            initial: scheduledTime ?? TimeOfDay.now(),
                                          );
                                          if (time != null) {
                                            setModalState(() {
                                              modalState['scheduledTime'] = time;
                                            });
                                          }
                                        },
                                        child: AnimatedContainer(
                                          duration: Duration(milliseconds: 200),
                                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                          decoration: BoxDecoration(
                                            color: scheduledTime != null
                                                ? ThemeService.c50
                                                : Colors.white,
                                            borderRadius: BorderRadius.circular(14),
                                            border: Border.all(
                                              color: scheduledTime != null
                                                  ? ThemeService.c300
                                                  : Colors.grey[200]!,
                                              width: 1,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.access_time_rounded,
                                                color: scheduledTime != null
                                                    ? ThemeService.c700
                                                    : Colors.grey[500],
                                                size: 18,
                                              ),
                                              SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'Time',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight: FontWeight.w600,
                                                        color: Colors.grey[500],
                                                        letterSpacing: 0.4,
                                                      ),
                                                    ),
                                                    SizedBox(height: 2),
                                                    Text(
                                                      scheduledTime == null
                                                          ? 'Select'
                                                          : scheduledTime.format(context),
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w700,
                                                        color: scheduledTime != null
                                                            ? ThemeService.c800
                                                            : Colors.grey[700],
                                                        letterSpacing: -0.2,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                        
                        SizedBox(height: 18),

                        // Fare Breakdown (moved here from homepage)
                        _buildPreviewFareBreakdownCard(),


                        SizedBox(height: 14),

                        // Payment Method Button (opens FoodPanda-style page)
                        GestureDetector(
                          onTap: () async {
                            final result = await Navigator.push<String>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PaymentMethodPage(
                                  currentMethod: paymentMethod,
                                  walletBalance: _walletBalance,
                                  fare: fare,
                                  savedCards: savedCards,
                                ),
                              ),
                            );
                            if (result != null) {
                              setModalState(() {
                                modalState['paymentMethod'] = result;
                              });
                              savePaymentMethod(result);
                              // If the user (re)selected a linked Maya wallet,
                              // refresh the masked-number cache so the modal
                              // updates immediately.
                              if (result == 'maya_linked' || result.startsWith('maya_linked_')) {
                                MayaLinkService.getAllLinks().then((links) {
                                  if (!mounted) return;
                                  final masks = <String, String>{};
                                  for (final l in links) {
                                    final id = (l['linkId'] ?? '').toString();
                                    final masked = (l['maskedAccount'] ?? '').toString();
                                    if (id.isNotEmpty) masks[id] = masked;
                                  }
                                  setModalState(() {
                                    modalState['mayaLinkedMasks'] = masks;
                                    modalState['loadingMayaLink'] = false;
                                  });
                                });
                              }
                            }
                          },
                          child: Container(
                            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10, offset: Offset(0, 2))],
                            ),
                            child: Row(
                              children: [
                                // Payment method icon
                                if (paymentMethod == 'wallet')
                                  Icon(Icons.account_balance_wallet_rounded, size: 22, color: ThemeService.c600)
                                else if (paymentMethod == 'cash')
                                  Image.asset('assets/images/cash-removebg-preview.png', width: 22, height: 22, fit: BoxFit.contain)
                                else if (paymentMethod == 'maya')
                                  Image.asset('assets/images/maya.png', width: 22, height: 22)
                                else if (paymentMethod == 'maya_linked' || paymentMethod.startsWith('maya_linked_'))
                                  Image.asset('assets/images/maya.png', width: 22, height: 22)
                                else if (paymentMethod == 'gcash')
                                  Image.asset('assets/images/gcash.png', width: 22, height: 22)
                                else if (paymentMethod == 'qrph')
                                  Image.asset('assets/images/qrph.png', width: 22, height: 22)
                                else if (paymentMethod == 'online')
                                  Icon(Icons.credit_card_rounded, size: 22, color: ThemeService.c700)
                                else if (paymentMethod == 'card')
                                  Icon(Icons.credit_card_rounded, size: 22, color: ThemeService.c700)
                                else if (paymentMethod.startsWith('card_'))
                                  Icon(Icons.credit_card, size: 22, color: ThemeService.c700)
                                else if (paymentMethod.startsWith('maya_card_'))
                                  Icon(Icons.credit_card, size: 22, color: ThemeService.c700)
                                else if (paymentMethod.startsWith('linked_'))
                                  Icon(Icons.link_rounded, size: 22, color: Colors.green[700])
                                else
                                  Icon(Icons.payment_rounded, size: 22, color: Colors.grey[600]),
                                SizedBox(width: 12),
                                // Label
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _getPaymentMethodLabel(paymentMethod, savedCards, mayaLinkedMasks: mayaLinkedMasks),
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      if (paymentMethod == 'wallet')
                                        Text(
                                          '₱${_walletBalance.toStringAsFixed(2)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: _walletBalance >= fare ? Colors.green[700] : Colors.red[600],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Icon(Icons.chevron_right_rounded, color: Colors.grey[400], size: 22),
                              ],
                            ),
                          ),
                        ),

                        SizedBox(height: 12),

                        // Quiet Ride Toggle (modern)
                        AnimatedContainer(
                          duration: Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: quietRide
                                  ? [Colors.white, ThemeService.c50.withValues(alpha: 0.7)]
                                  : [Colors.white, Colors.white],
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: quietRide ? ThemeService.c200 : Colors.grey[200]!,
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: quietRide
                                    ? ThemeService.primary.withValues(alpha: 0.10)
                                    : Colors.black.withValues(alpha: 0.04),
                                blurRadius: quietRide ? 14 : 10,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: quietRide ? ThemeService.c100 : Colors.grey[100],
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.volume_off_rounded,
                                  color: quietRide ? ThemeService.c700 : Colors.grey[600],
                                  size: 20,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Quiet Ride',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.grey[900],
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Prefer a peaceful ride without conversation',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey[600],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Transform.scale(
                                scale: 0.9,
                                child: CupertinoSwitch(
                                  value: quietRide,
                                  activeTrackColor: ThemeService.c600,
                                  onChanged: (bool value) {
                                    setModalState(() {
                                      modalState['quietRide'] = value;
                                    });
                                    saveQuietRide(value);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),

                        SizedBox(height: 10),

                        // Apply Voucher Section (compact single row)
                        Builder(builder: (context) {
                          final appliedVouchers = modalState['appliedVouchers'] as List<VoucherResult>;
                          final userVoucherDiscount = appliedVouchers.fold<double>(0.0, (sum, v) => sum + v.discountAmount);
                          final hasVoucher = appliedVouchers.isNotEmpty;
                          
                          return GestureDetector(
                            onTap: () {
                              _showVoucherModal(
                                context,
                                fare,
                                modalState,
                                setModalState,
                                recalcTotalDiscount,
                              );
                            },
                            child: Container(
                              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: hasVoucher ? Colors.green[50] : Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10, offset: Offset(0, 2))],
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    hasVoucher ? Icons.local_offer : Icons.confirmation_number_outlined,
                                    color: hasVoucher ? Colors.green[600] : Colors.grey[600],
                                    size: 18,
                                  ),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      hasVoucher
                                          ? '${appliedVouchers.first.title} — Save ₱${userVoucherDiscount.toStringAsFixed(0)}'
                                          : 'Apply Voucher',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: hasVoucher ? Colors.green[700] : Colors.grey[700],
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: hasVoucher ? Colors.green[400] : Colors.grey[400],
                                    size: 20,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),

                        SizedBox(height: 10),

                        // Rebate Points Toggle (dynamic settings from admin)
                        if (_rewardPoints >= RebatePointsService.minimumRedeemablePoints) ...[
                          Builder(builder: (context) {
                            final usePoints = modalState['usePoints'] as bool;
                            final voucherDisc = modalState['totalVoucherDiscount'] as double;
                            final fareAfterVoucher = fare - voucherDisc;
                            final increment = RebatePointsService.pointsIncrement;
                            // Floor points to nearest increment
                            final usablePoints = (_rewardPoints / increment).floor() * increment;
                            final maxPointsPeso = RebatePointsService.pointsToPesos(usablePoints);
                            final maxDiscount = maxPointsPeso > fareAfterVoucher ? fareAfterVoucher : maxPointsPeso;
                            final maxPoints = (RebatePointsService.pesosToPoints(maxDiscount) / increment).floor() * increment;
                            final numSteps = (maxPoints / increment).floor();
                            final currentPointsToUse = modalState['pointsToUse'] as double;
                            final currentDiscount = modalState['pointsDiscount'] as double;
                            
                            return AnimatedContainer(
                              duration: Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: usePoints
                                      ? [Colors.white, Colors.orange[50]!.withValues(alpha: 0.85)]
                                      : [Colors.white, Colors.white],
                                ),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: usePoints ? Colors.orange[200]! : Colors.grey[200]!,
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: usePoints
                                        ? Colors.orange.withValues(alpha: 0.15)
                                        : Colors.black.withValues(alpha: 0.04),
                                    blurRadius: usePoints ? 14 : 10,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 38,
                                        height: 38,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: usePoints ? Colors.orange[100] : Colors.grey[100],
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Icon(
                                          Icons.stars_rounded,
                                          color: usePoints ? Colors.orange[700] : Colors.grey[600],
                                          size: 20,
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Use Rebate Points',
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.grey[900],
                                                letterSpacing: -0.2,
                                              ),
                                            ),
                                            SizedBox(height: 2),
                                            Text(
                                              'Available: ${_rewardPoints.toInt()} pts (₱${RebatePointsService.pointsToPesos(_rewardPoints).toStringAsFixed(2)})',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey[600],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Transform.scale(
                                        scale: 0.9,
                                        child: CupertinoSwitch(
                                          value: usePoints,
                                          activeTrackColor: Colors.orange[600],
                                          onChanged: (bool value) {
                                          setModalState(() {
                                            modalState['usePoints'] = value;
                                            if (value) {
                                              // Default: use all available points (capped)
                                              modalState['pointsToUse'] = maxPoints;
                                              modalState['pointsDiscount'] = maxDiscount;
                                            } else {
                                              modalState['pointsToUse'] = 0.0;
                                              modalState['pointsDiscount'] = 0.0;
                                            }
                                          });
                                          // Persist points state
                                          _persistedUsePoints = modalState['usePoints'] as bool;
                                          _persistedPointsToUse = (modalState['pointsToUse'] as num).toDouble();
                                          _persistedPointsDiscount = (modalState['pointsDiscount'] as num).toDouble();
                                        },
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (usePoints && maxPoints >= increment) ...[
                                    SizedBox(height: 8),
                                    // Points slider (snaps to 30-point increments)
                                    Row(
                                      children: [
                                        Text(
                                          '${currentPointsToUse.toInt()} pts',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.orange[800],
                                          ),
                                        ),
                                        Expanded(
                                          child: Slider(
                                            value: currentPointsToUse.clamp(0, maxPoints),
                                            min: 0,
                                            max: maxPoints,
                                            divisions: numSteps > 0 ? numSteps : 1,
                                            activeColor: Colors.orange[600],
                                            inactiveColor: Colors.orange[100],
                                            onChanged: (value) {
                                              // Snap to nearest increment
                                              final snapped = (value / increment).round() * increment;
                                              setModalState(() {
                                                modalState['pointsToUse'] = snapped;
                                                modalState['pointsDiscount'] = RebatePointsService.pointsToPesos(snapped);
                                              });
                                              // Persist points state
                                              _persistedPointsToUse = snapped;
                                              _persistedPointsDiscount = RebatePointsService.pointsToPesos(snapped);
                                            },
                                          ),
                                        ),
                                        Text(
                                          '-₱${currentDiscount.toStringAsFixed(2)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.green[700],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }),
                          SizedBox(height: 10),
                        ],

                        // Referral Wallet Toggle (only for referrers, not referred users — referred users get auto-applied)
                        if ((modalState['referralWalletBalance'] as double) > 0 && modalState['isReferredUser'] != true) ...[
                          Builder(builder: (context) {
                            final useReferral = modalState['useReferralWallet'] as bool;
                            final referralBalance = modalState['referralWalletBalance'] as double;
                            final voucherDisc = modalState['totalVoucherDiscount'] as double;
                            final pointsDisc = modalState['pointsDiscount'] as double;
                            final fareAfterOthers = (fare - voucherDisc - pointsDisc).clamp(0.0, fare);
                            final maxDiscount = referralBalance > fareAfterOthers ? fareAfterOthers : referralBalance;
                            
                            return AnimatedContainer(
                              duration: Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: useReferral
                                      ? [Colors.white, Colors.purple[50]!.withValues(alpha: 0.85)]
                                      : [Colors.white, Colors.white],
                                ),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: useReferral ? Colors.purple[200]! : Colors.grey[200]!,
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: useReferral
                                        ? Colors.purple.withValues(alpha: 0.15)
                                        : Colors.black.withValues(alpha: 0.04),
                                    blurRadius: useReferral ? 14 : 10,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: useReferral ? Colors.purple[100] : Colors.grey[100],
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      Icons.card_giftcard_rounded,
                                      color: useReferral ? Colors.purple[700] : Colors.grey[600],
                                      size: 20,
                                    ),
                                  ),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Use Referral Wallet',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.grey[900],
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          'Balance: ₱${referralBalance.toStringAsFixed(2)} (saves ₱${maxDiscount.toStringAsFixed(2)})',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Transform.scale(
                                    scale: 0.9,
                                    child: CupertinoSwitch(
                                      value: useReferral,
                                      activeTrackColor: Colors.purple[600],
                                      onChanged: (bool value) {
                                        setModalState(() {
                                          modalState['useReferralWallet'] = value;
                                          if (value) {
                                            modalState['referralWalletDiscount'] = maxDiscount;
                                          } else {
                                            modalState['referralWalletDiscount'] = 0.0;
                                          }
                                        });
                                        _persistedUseReferralWallet = value;
                                        _persistedReferralWalletDiscount = value ? maxDiscount : 0.0;
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          SizedBox(height: 10),
                        ],

                        // Save This Ride Button
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              _showSaveRideModal(context, setModalState);
                            },
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                              side: BorderSide(color: ThemeService.c200, width: 1.5),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: Icon(Icons.bookmark_add_outlined, size: 20, color: ThemeService.c600),
                            label: Text(
                              'Save This Ride',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: ThemeService.c700,
                              ),
                            ),
                          ),
                        ),

                        SizedBox(height: 16),

                        // Confirm Button
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: ElevatedButton(
                            onPressed: isLoading ? null : () async {
                              // CHECK FOR UNPAID CANCELLATION FEES - BLOCK BOOKING
                              if (_unpaidCancellationFees > 0) {
                                if (inline) {
                                  onClose?.call();
                                } else {
                                  Navigator.of(context).pop(); // Close booking modal
                                }
                                
                                await showDialog(
                                  context: context,
                                  barrierDismissible: false,
                                  builder: (BuildContext context) {
                                    return AlertDialog(
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                      title: Row(
                                        children: [
                                          Icon(Icons.block, color: Colors.red[700], size: 32),
                                          SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              'Booking Blocked',
                                              style: TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.red[900],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      content: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'You cannot book a ride because you have an unpaid cancellation fee.',
                                            style: TextStyle(fontSize: 15, height: 1.5),
                                          ),
                                          SizedBox(height: 16),
                                          Container(
                                            padding: EdgeInsets.all(16),
                                            decoration: BoxDecoration(
                                              color: Colors.red[50],
                                              borderRadius: BorderRadius.circular(12),
                                              border: Border.all(color: Colors.red[200]!),
                                            ),
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Text(
                                                  'Amount Due:',
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    color: Colors.grey[700],
                                                  ),
                                                ),
                                                Text(
                                                  '₱${_unpaidCancellationFees.toStringAsFixed(2)}',
                                                  style: TextStyle(
                                                    fontSize: 20,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.red[900],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          SizedBox(height: 12),
                                          Text(
                                            'Please pay this fee before booking a new ride.',
                                            style: TextStyle(fontSize: 13, color: Colors.grey[600], fontStyle: FontStyle.italic),
                                          ),
                                        ],
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () {
                                            Navigator.of(context).pop();
                                          },
                                          child: Text(
                                            'Cancel',
                                            style: TextStyle(color: Colors.grey[600]),
                                          ),
                                        ),
                                        ElevatedButton(
                                          onPressed: () {
                                            Navigator.of(context).pop();
                                            // Navigate to wallet tab (index 2)
                                            DefaultTabController.of(context).animateTo(2);
                                          },
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.red[700],
                                            foregroundColor: Colors.white,
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                          ),
                                          child: Text(
                                            'Pay Now',
                                            style: TextStyle(fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                );
                                return;
                              }
                              
                              // Validate scheduled booking
                              if (bookingType == 'later') {
                                if (scheduledDate == null || scheduledTime == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Please select both date and time'),
                                      backgroundColor: Colors.orange,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  return;
                                }
                              }

                              // Show Add Details modal
                              final additionalDetails = await showDialog<String>(
                                context: context,
                                barrierColor: Colors.black54,
                                builder: (context) {
                                  final TextEditingController detailsController = TextEditingController();
                                  final FocusNode focusNode = FocusNode();
                                  // Auto-focus the text field after dialog opens
                                  Future.delayed(Duration(milliseconds: 300), () {
                                    if (focusNode.canRequestFocus) focusNode.requestFocus();
                                  });
                                  return Dialog(
                                    backgroundColor: Colors.transparent,
                                    insetPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(28),
                                        boxShadow: [
                                          BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 30, offset: Offset(0, 10)),
                                        ],
                                      ),
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(24, 28, 24, 20),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            // Header with icon
                                            Row(
                                              children: [
                                                Container(
                                                  width: 44, height: 44,
                                                  decoration: BoxDecoration(
                                                    color: ThemeService.c50,
                                                    borderRadius: BorderRadius.circular(14),
                                                  ),
                                                  child: Icon(Icons.edit_note_rounded, size: 24, color: ThemeService.c600),
                                                ),
                                                SizedBox(width: 14),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        'Add a Note',
                                                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.black87, letterSpacing: -0.3),
                                                      ),
                                                      SizedBox(height: 2),
                                                      Text(
                                                        'Optional details for your driver',
                                                        style: TextStyle(fontSize: 13, color: Colors.grey[500], fontWeight: FontWeight.w400),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            SizedBox(height: 22),
                                            // Text field
                                            Container(
                                              decoration: BoxDecoration(
                                                color: Color(0xFFF8F9FB),
                                                borderRadius: BorderRadius.circular(16),
                                                border: Border.all(color: Color(0xFFE8EAF0), width: 1.2),
                                              ),
                                              child: TextField(
                                                controller: detailsController,
                                                focusNode: focusNode,
                                                maxLines: 4,
                                                style: TextStyle(fontSize: 15, color: Colors.black87, height: 1.5),
                                                decoration: InputDecoration(
                                                  hintText: 'e.g., Wait at the gate, I\'m wearing a red shirt, Building 5 lobby...',
                                                  hintStyle: TextStyle(fontSize: 14, color: Colors.grey[400], height: 1.5),
                                                  contentPadding: EdgeInsets.all(16),
                                                  border: InputBorder.none,
                                                  enabledBorder: InputBorder.none,
                                                  focusedBorder: InputBorder.none,
                                                ),
                                              ),
                                            ),
                                            SizedBox(height: 22),
                                            // Action buttons
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: TextButton(
                                                    onPressed: () => Navigator.pop(context, null),
                                                    style: TextButton.styleFrom(
                                                      padding: EdgeInsets.symmetric(vertical: 14),
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                                    ),
                                                    child: Text('Cancel', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[500])),
                                                  ),
                                                ),
                                                SizedBox(width: 12),
                                                Expanded(
                                                  flex: 2,
                                                  child: ElevatedButton(
                                                    onPressed: () => Navigator.pop(context, detailsController.text),
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: ThemeService.c600,
                                                      foregroundColor: Colors.white,
                                                      elevation: 0,
                                                      padding: EdgeInsets.symmetric(vertical: 14),
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                                    ),
                                                    child: Text('Confirm Booking', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ) ;

                              // If user pressed Cancel, abort the booking
                              if (additionalDetails == null) {
                                return;
                              }
                              final additionalDetailsText = additionalDetails;

                              // If online payment, e-wallet, card, or wallet payment is selected, handle payment first
                              if (paymentMethod == 'online' || paymentMethod == 'maya' || paymentMethod == 'maya_linked' || paymentMethod.startsWith('maya_linked_') || paymentMethod.startsWith('maya_card_') || paymentMethod == 'gcash' || paymentMethod == 'qrph' || paymentMethod == 'wallet' || paymentMethod == 'card' || paymentMethod.startsWith('card_') || paymentMethod.startsWith('linked_')) {
                                // Get voucher + points info for payment
                                final voucherDiscountAmount = modalState['totalVoucherDiscount'] as double;
                                final pointsDiscountAmount = modalState['pointsDiscount'] as double;
                                final pointsUsed = modalState['pointsToUse'] as double;
                                final referralWalletDiscountAmount = modalState['referralWalletDiscount'] as double;
                                final appliedVouchersForPayment = List<VoucherResult>.from([
                                  ...(modalState['appliedVouchers'] as List<VoucherResult>),
                                  ...(modalState['autoPromotionResults'] as List<VoucherResult>),
                                ]);
                                final discountedFareForPayment = (fare - voucherDiscountAmount - pointsDiscountAmount - referralWalletDiscountAmount).clamp(0.0, fare);
                                
                                setModalState(() {
                                  modalState['isLoading'] = true;
                                  modalState['isProcessingOnlinePayment'] = true;
                                });
                                
                                // Show full-screen loading animation overlay for online payment
                                showDialog(
                                  context: context,
                                  barrierDismissible: false,
                                  barrierColor: Colors.black.withOpacity(0.5),
                                  builder: (BuildContext loadingContext) {
                                    return BackdropFilter(
                                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                                      child: Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            SizedBox(
                                              width: MediaQuery.of(context).size.width * 0.55,
                                              height: MediaQuery.of(context).size.width * 0.55,
                                              child: Lottie.asset(
                                                'assets/images/LoadingAnimation.json',
                                                fit: BoxFit.contain,
                                              ),
                                            ),
                                            SizedBox(height: 20),
                                            Text(
                                              'Processing Payment...',
                                              style: TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.white,
                                                decoration: TextDecoration.none,
                                                letterSpacing: -0.3,
                                              ),
                                            ),
                                            SizedBox(height: 8),
                                            Text(
                                              'Please wait while we set up your payment',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w400,
                                                color: Colors.white70,
                                                decoration: TextDecoration.none,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                );
                                
                                await _handleOnlinePayment(
                                  context,
                                  discountedFareForPayment,
                                  bookingType,
                                  scheduledDate,
                                  scheduledTime,
                                  setModalState,
                                  () {
                                    try {
                                      setModalState(() {
                                        modalState['isProcessingOnlinePayment'] = false;
                                      });
                                    } catch (_) {}
                                  },
                                  notes: additionalDetailsText.isNotEmpty ? additionalDetailsText : null,
                                  quietRide: quietRide,
                                  paymentMethod: paymentMethod,
                                  appliedVouchers: appliedVouchersForPayment,
                                  voucherDiscount: voucherDiscountAmount,
                                  originalFare: fare,
                                  pointsDiscount: pointsDiscountAmount,
                                  pointsRedeemed: pointsUsed,
                                  referralWalletDiscount: referralWalletDiscountAmount,
                                  onDismissLoadingOverlay: () {
                                    if (context.mounted) {
                                      Navigator.of(context, rootNavigator: true).pop();
                                    }
                                  },
                                  inline: inline,
                                  onClose: onClose,
                                );
                                
                                try {
                                  setModalState(() {
                                    modalState['isLoading'] = false;
                                    modalState['isProcessingOnlinePayment'] = false;
                                  });
                                } catch (_) {}
                                return;
                              }

                              // DON'T close the booking modal yet - keep it open during animation
                              setModalState(() {
                                modalState['isLoading'] = true;
                              });

                              // Show full-screen loading animation with blurred background
                              showDialog(
                                context: context,
                                barrierDismissible: false,
                                barrierColor: Colors.black.withOpacity(0.5),
                                builder: (BuildContext loadingContext) {
                                  return BackdropFilter(
                                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                                    child: Center(
                                      child: SizedBox(
                                        width: MediaQuery.of(context).size.width * 0.9,
                                        height: MediaQuery.of(context).size.height * 0.6,
                                        child: Lottie.asset(
                                          'assets/images/Car loading page.json',
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              );

                              try {
                                // Prepare scheduled datetime if booking later
                                DateTime? scheduledDateTime;
                                if (bookingType == 'later' && scheduledDate != null && scheduledTime != null) {
                                  scheduledDateTime = DateTime(
                                    scheduledDate.year,
                                    scheduledDate.month,
                                    scheduledDate.day,
                                    scheduledTime.hour,
                                    scheduledTime.minute,
                                  );
                                }

                                // Create booking in Firestore and get booking ID
                                // Calculate discounted fare (vouchers + points)
                                final voucherDiscountOriginal = modalState['totalVoucherDiscount'] as double;
                                final pointsDiscountCash = modalState['pointsDiscount'] as double;
                                final pointsUsedCash = modalState['pointsToUse'] as double;
                                final appliedVouchers = modalState['appliedVouchers'] as List<VoucherResult>;
                                final autoPromos = modalState['autoPromotionResults'] as List<VoucherResult>;
                                final allVouchersToValidate = [...appliedVouchers, ...autoPromos];
                                
                                // Re-validate all vouchers before creating the booking
                                // This prevents using removed/expired/limit-reached vouchers
                                final voucherService = VoucherService();
                                double validVoucherDiscount = 0.0;
                                final validVouchers = <VoucherResult>[];
                                for (final v in allVouchersToValidate) {
                                  if (v.voucher?['isFirstRideDiscount'] == true) {
                                    validVouchers.add(v);
                                    validVoucherDiscount += v.discountAmount;
                                  } else if (v.voucher != null) {
                                    final code = v.voucher!['code']?.toString() ?? '';
                                    final isAutoApply = v.voucher!['autoApply'] == true || code.isEmpty;
                                    if (isAutoApply) {
                                      // Auto-apply promos have no code — already validated on load
                                      validVouchers.add(v);
                                      validVoucherDiscount += v.discountAmount;
                                    } else if (code.isNotEmpty) {
                                      final recheck = await voucherService.validateVoucher(code, fare);
                                      if (recheck.isValid) {
                                        validVouchers.add(v);
                                        validVoucherDiscount += v.discountAmount;
                                      } else {
                                      }
                                    }
                                  }
                                }
                                final voucherDiscount = validVoucherDiscount;
                                final referralDiscount = modalState['referralWalletDiscount'] as double;
                                final discountedFare = (fare - voucherDiscount - pointsDiscountCash - referralDiscount).clamp(0.0, fare);
                                
                                // Combine all valid voucher codes
                                final allVoucherCodes = validVouchers
                                    .map((v) => v.voucher?['code']?.toString())
                                    .where((c) => c != null && c.isNotEmpty)
                                    .join(', ');
                                
                                final bookingId = await bookingService.createBooking(
                                  pickupLocation: _pickupLocation,
                                  destination: _destination,
                                  pickupLat: _pickupLatLng!.latitude,
                                  pickupLng: _pickupLatLng!.longitude,
                                  destLat: _destinationLatLng!.latitude,
                                  destLng: _destinationLatLng!.longitude,
                                  fare: discountedFare,
                                  fareBreakdown: fareBreakdown,
                                  bookingType: bookingType,
                                  scheduledDateTime: scheduledDateTime,
                                  paymentMethod: paymentMethod,
                                  notes: additionalDetailsText.isNotEmpty ? additionalDetailsText : null,
                                  quietRide: quietRide,
                                  pickupDetails: _pickupDetails,
                                  destinationDetails: _destinationDetails,
                                  stopAddresses: _stopAddresses.isNotEmpty ? _stopAddresses : null,
                                  stops: _stops.isNotEmpty ? _stops.map((stop) => {
                                    'latitude': stop.latitude,
                                    'longitude': stop.longitude,
                                  }).toList() : null,
                                  voucherCode: allVoucherCodes.isNotEmpty ? allVoucherCodes : null,
                                  voucherDiscount: voucherDiscount,
                                  originalFare: fare,
                                  voucherIds: validVouchers
                                      .where((v) => v.voucher?['isFirstRideDiscount'] != true && v.voucher?['id'] != null)
                                      .map((v) => v.voucher!['id'] as String)
                                      .toList(),
                                  hasFirstRideDiscount: validVouchers.any((v) => v.voucher?['isFirstRideDiscount'] == true),
                                  pointsDiscount: pointsDiscountCash,
                                  pointsRedeemed: pointsUsedCash,
                                  referralWalletDiscount: referralDiscount,
                                );
                                
                                // Redeem points if used
                                if (pointsUsedCash > 0) {
                                  try {
                                    final rebateService = RebatePointsService();
                                    await rebateService.redeemPoints(
                                      userId: FirebaseAuth.instance.currentUser!.uid,
                                      pointsToRedeem: pointsUsedCash,
                                      bookingId: bookingId,
                                    );
                                  } catch (e) {
                                  }
                                }
                                
                                // Redeem referral wallet if used
                                if (referralDiscount > 0) {
                                  try {
                                    final walletService = ReferralWalletService();
                                    await walletService.redeemWallet(
                                      userId: FirebaseAuth.instance.currentUser!.uid,
                                      amountToRedeem: referralDiscount,
                                      bookingId: bookingId,
                                    );
                                  } catch (e) {
                                  }
                                }
                                
                                // Mark all valid vouchers as used
                                for (final v in validVouchers) {
                                  try {
                                    if (v.voucher?['isFirstRideDiscount'] == true) {
                                      await voucherService.useFirstRideDiscount();
                                    } else if (v.voucher != null) {
                                      await voucherService.useVoucher(v.voucher!['id'] as String);
                                    }
                                  } catch (e) {
                                  }
                                }

                                // Capture the State context BEFORE any pops so the
                                // dialog and subsequent navigation use a live context.
                                // (same pattern as the wallet / card / ewallet paths)
                                final BuildContext stateCtx = this.context;
                                debugPrint('[SCHED_DIALOG][cash] stateCtx captured — mounted=$mounted widget=${stateCtx.widget.runtimeType}');

                                // ELLIECODE — snapshot pickup/destination BEFORE the modal pops.
                                // Popping the booking modal can null _pickupLatLng/_destinationLatLng,
                                // which crashed the 'now' navigation with
                                // "Null check operator used on a null value".
                                final double? pLatSnap = _pickupLatLng?.latitude;
                                final double? pLngSnap = _pickupLatLng?.longitude;
                                final double? dLatSnap = _destinationLatLng?.latitude;
                                final double? dLngSnap = _destinationLatLng?.longitude;
                                final String pickupLocSnap = _pickupLocation;
                                final String destSnap = _destination;
                                final List<Map<String, double>> stopsSnap = _stops
                                    .map((s) => {'latitude': s.latitude, 'longitude': s.longitude})
                                    .toList();
                                final List<String> stopAddrSnap = List<String>.from(_stopAddresses);

                                // Booking created successfully! Wait 3 seconds before closing animation
                                await Future.delayed(Duration(seconds: 3));
                                debugPrint('[SCHED_DIALOG][cash] after 3s delay — mounted=$mounted context.mounted=${context.mounted}');

                                // Close loading animation.
                                // showDialog() uses useRootNavigator:true by default, so the
                                // loading dialog is on the ROOT navigator. We must pop it
                                // with rootNavigator:true to hit the right navigator.
                                debugPrint('[SCHED_DIALOG][cash] rootNav.canPop=${Navigator.of(context, rootNavigator: true).canPop()} localNav.canPop=${Navigator.of(context).canPop()}');
                                debugPrint('[SCHED_DIALOG][cash] popping loading animation (rootNavigator:true)...');
                                Navigator.of(context, rootNavigator: true).pop();
                                
                                // Close the booking modal (bottom sheet or inline).
                                if (inline) {
                                  debugPrint('[SCHED_DIALOG][cash] inline booking modal — calling onClose');
                                  onClose?.call();
                                } else if (Navigator.of(context).canPop()) {
                                  debugPrint('[SCHED_DIALOG][cash] popping booking modal (local navigator)...');
                                  Navigator.of(context).pop();
                                  debugPrint('[SCHED_DIALOG][cash] booking modal popped — mounted=$mounted stateCtx.mounted=${stateCtx.mounted}');
                                } else {
                                  debugPrint('[SCHED_DIALOG][cash] booking modal already gone (canPop=false) — skipping pop#2');
                                }

                                // Clear persisted voucher/points state for next booking
                                _persistedAppliedVouchers.clear();
                                _persistedVoucherDiscount = 0.0;
                                _persistedAutoPromotions.clear();
                                _persistedUsePoints = false;
                                _persistedPointsToUse = 0.0;
                                _persistedPointsDiscount = 0.0;
                                _userExplicitlyRemovedVoucher = false;

                                if (bookingType == 'later') {
                                  debugPrint('[SCHED_DIALOG][cash] bookingType=later — mounted=$mounted stateCtx.mounted=${stateCtx.mounted}');
                                  if (!mounted) {
                                    debugPrint('[SCHED_DIALOG][cash] ABORT: State unmounted — cannot show dialog');
                                    return;
                                  }
                                  // Reset fare overlay so the map screen renders cleanly
                                  // behind the dialog (prevents black background).
                                  if (_showFareOverlay) {
                                    setState(() => _showFareOverlay = false);
                                    debugPrint('[SCHED_DIALOG][cash] fare overlay cleared before dialog');
                                  }
                                  // DO NOT use useRootNavigator:true — that pushes the
                                  // dialog above HomeScreen on the root navigator, so
                                  // rootNavigator.pop() was removing HomeScreen itself.
                                  // Use the local navigator (stateCtx) + await so we can
                                  // setState after the dialog closes.
                                  debugPrint('[SCHED_DIALOG][cash] calling showDialog (local navigator) on stateCtx');
                                  await showDialog(
                                    context: stateCtx,
                                    barrierDismissible: false,
                                    builder: (dlgCtx) => AlertDialog(
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      contentPadding: EdgeInsets.all(24),
                                      content: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            padding: EdgeInsets.all(16),
                                            decoration: BoxDecoration(
                                              color: Colors.green[50],
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.check_circle,
                                              color: Colors.green[600],
                                              size: 60,
                                            ),
                                          ),
                                          SizedBox(height: 20),
                                          Text(
                                            'Booking Confirmed!',
                                            style: TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          SizedBox(height: 12),
                                          Text(
                                            'Thank you for confirming. We will notify you when your order is booked.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 14,
                                              color: Colors.grey[700],
                                            ),
                                          ),
                                          SizedBox(height: 24),
                                          SizedBox(
                                            width: double.infinity,
                                            child: ElevatedButton(
                                              onPressed: () {
                                                debugPrint('[SCHED_DIALOG][cash] OK tapped — popping dialog');
                                                Navigator.of(dlgCtx).pop();
                                                debugPrint('[SCHED_DIALOG][cash] dialog popped');
                                              },
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: ThemeService.c600,
                                                foregroundColor: Colors.white,
                                                padding: EdgeInsets.symmetric(vertical: 14),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                              ),
                                              child: Text(
                                                'OK',
                                                style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                  debugPrint('[SCHED_DIALOG][cash] dialog future resolved — mounted=$mounted');
                                  // Force HomeScreen to repaint cleanly after the dialog closes.
                                  if (mounted) {
                                    setState(() {
                                      _showFareOverlay = false;
                                    });
                                    debugPrint('[SCHED_DIALOG][cash] setState called — HomeScreen should repaint');
                                  }
                                } else {
                                  // For immediate bookings, show success message and navigate to booking flow
                                  ScaffoldMessenger.of(stateCtx).showSnackBar(
                                    SnackBar(
                                      content: Text('Booking created successfully!'),
                                      backgroundColor: Colors.green,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );

                                  // Close any open fare overlay so it doesn't
                                  // reappear when the user pops back to home.
                                  if (mounted && _showFareOverlay) {
                                    setState(() => _showFareOverlay = false);
                                  }

                                  Navigator.push(
                                    stateCtx,
                                    MaterialPageRoute(
                                      settings: RouteSettings(name: 'booking_flow_$bookingId'),
                                      builder: (context) => BookingFlowScreen(
                                        bookingId: bookingId,
                                        pickupLocation: pickupLocSnap,
                                        destination: destSnap,
                                        pickupLat: pLatSnap!,
                                        pickupLng: pLngSnap!,
                                        destLat: dLatSnap!,
                                        destLng: dLngSnap!,
                                        stops: stopsSnap,
                                        stopAddresses: stopAddrSnap,
                                        fare: discountedFare,
                                        estimatedTime: estimatedTime,
                                      ),
                                    ),
                                  );
                                }
                              } catch (e) {
                                // Close loading animation on error immediately from ROOT navigator
                                Navigator.of(context, rootNavigator: true).pop();

                                if (inline) {
                                  onClose?.call();
                                } else if (Navigator.of(context).canPop()) {
                                  Navigator.of(context).pop(); // Close booking modal
                                }

                                try {
                                  setModalState(() {
                                    modalState['isLoading'] = false;
                                  });
                                } catch (_) {}

                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Failed to create booking: $e'),
                                    backgroundColor: Colors.red,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: ThemeService.c600,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              elevation: 2,
                              shadowColor: ThemeService.c600.withValues(alpha: 0.3),
                            ),
                            child: isLoading
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2.5,
                                        ),
                                      ),
                                      SizedBox(width: 10),
                                      Text(
                                        isProcessingOnlinePayment ? 'Processing Payment...' : 'Creating Booking...',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.check_circle_outline_rounded, size: 20),
                                      SizedBox(width: 8),
                                      Text(
                                        'Confirm & Book Ride',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // Handle online payment for booking
  Future<void> _handleOnlinePayment(
    BuildContext context,
    double fare,
    String bookingType,
    DateTime? scheduledDate,
    TimeOfDay? scheduledTime,
    Function setState,
    Function onProcessingComplete,
    {String? notes,
    bool? quietRide,
    String paymentMethod = 'online',
    List<VoucherResult>? appliedVouchers,
    double voucherDiscount = 0.0,
    double? originalFare,
    double pointsDiscount = 0.0,
    double pointsRedeemed = 0.0,
    double referralWalletDiscount = 0.0,
    VoidCallback? onDismissLoadingOverlay,
    bool inline = false,
    VoidCallback? onClose,}
  ) async {
    try {
      // Recalculate fare breakdown for payment processing
      final bookingService = BookingService();
      
      // Prepare stop info for geofence checking
      List<String>? stopNames = _stopAddresses.isNotEmpty ? _stopAddresses : null;
      List<Map<String, double>>? stopCoordinates = _stops.isNotEmpty 
          ? _stops.map((s) => {'latitude': s.latitude, 'longitude': s.longitude}).toList()
          : null;
      
      FareBreakdown fareBreakdown;
      if (_stops.isNotEmpty) {
        // Calculate fare for the full route (pickup → stops → destination)
        // using actual route distance
        fareBreakdown = await bookingService.getFareBreakdown(
          _pickupLatLng!.latitude,
          _pickupLatLng!.longitude,
          _destinationLatLng!.latitude,
          _destinationLatLng!.longitude,
          actualDistanceKm: _actualRouteDistanceKm,
          destinationName: _destination,
          stopNames: stopNames,
          stopCoordinates: stopCoordinates,
        );
        
        // Add one base fare per stop
        final extraBaseFare = fareBreakdown.baseFare * _stops.length;
        fareBreakdown = FareBreakdown(
          baseFare: fareBreakdown.baseFare * (1 + _stops.length),
          distanceKm: fareBreakdown.distanceKm,
          distanceCharge: fareBreakdown.distanceCharge,
          estimatedTimeMinutes: fareBreakdown.estimatedTimeMinutes,
          timeCharge: fareBreakdown.timeCharge,
          tollFee: fareBreakdown.tollFee,
          baseTotalFare: fareBreakdown.baseTotalFare + extraBaseFare,
          driverFare: fareBreakdown.driverFare + extraBaseFare,
          userFare: fareBreakdown.userFare + extraBaseFare,
          driverCommission: fareBreakdown.driverCommission,
          userBookingFee: fareBreakdown.userBookingFee,
          driverCommissionRate: fareBreakdown.driverCommissionRate,
          geofenceMultiplier: fareBreakdown.geofenceMultiplier,
          geofenceName: fareBreakdown.geofenceName,
          geofenceType: fareBreakdown.geofenceType,
          fareBeforeMultiplier: fareBreakdown.fareBeforeMultiplier + extraBaseFare,
          isNighttime: fareBreakdown.isNighttime,
          nighttimeDiscount: fareBreakdown.nighttimeDiscount,
          placeDiscountAmount: fareBreakdown.placeDiscountAmount,
          placeDiscountName: fareBreakdown.placeDiscountName,
          placeDiscountType: fareBreakdown.placeDiscountType,
          placeDiscountValue: fareBreakdown.placeDiscountValue,
        );
      } else {
        fareBreakdown = await bookingService.getFareBreakdown(
          _pickupLatLng!.latitude,
          _pickupLatLng!.longitude,
          _destinationLatLng!.latitude,
          _destinationLatLng!.longitude,
          destinationName: _destination,
          actualDistanceKm: _actualRouteDistanceKm,
        );
      }
      
      // Calculate total estimated time (already in fareBreakdown)
      final totalMinutes = fareBreakdown.estimatedTimeMinutes;
      String estimatedTime;
      
      if (totalMinutes < 60) {
        estimatedTime = '${totalMinutes.round()} mins';
      } else {
        final hours = (totalMinutes / 60).floor();
        final mins = (totalMinutes % 60).round();
        estimatedTime = mins > 0 ? '${hours}h ${mins}m' : '${hours}h';
      }
      
      // Get user data
      final authService = AuthService();
      final userData = await authService.getUserData();
      
      if (userData == null) {
        onProcessingComplete(); // Turn off processing state
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Unable to load user data'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      // Generate unique order ID
      final userId = authService.currentUser?.uid ?? '';
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final orderId = 'booking_${userId}_$timestamp';

      String? paymentUrl;
      String? qrString;
      Map<String, dynamic>? responseData;
      bool isCardPayment = paymentMethod.startsWith('card_');
      bool isWalletPayment = paymentMethod == 'wallet';
      bool isLinkedEwallet = paymentMethod.startsWith('linked_');
      bool isMayaLinked = paymentMethod == 'maya_linked' || paymentMethod.startsWith('maya_linked_');
      bool isMayaCard = paymentMethod.startsWith('maya_card_');

      // Handle different payment methods
      if (isWalletPayment) {
        // Wallet Payment - deduct from wallet balance
        
        // Check if wallet has sufficient balance
        if (_walletBalance < fare) {
          throw Exception('Insufficient wallet balance. Please top up or use another payment method.');
        }

        // Read current giftBalance so we can consume gift credit FIRST
        // (gift credit is ride-only and lives inside walletBalance — we just
        // decrement the giftBalance "lock" alongside walletBalance).
        double currentGift = 0.0;
        try {
          final userSnap = await FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .get();
          currentGift = (userSnap.data()?['giftBalance'] as num?)?.toDouble() ?? 0.0;
        } catch (_) {
          currentGift = 0.0;
        }
        final double giftConsumed = currentGift > 0
            ? (currentGift < fare ? currentGift : fare)
            : 0.0;

        // Deduct fare from wallet (and any gift portion from giftBalance)
        final updates = <String, dynamic>{
          'walletBalance': FieldValue.increment(-fare),
        };
        if (giftConsumed > 0) {
          updates['giftBalance'] = FieldValue.increment(-giftConsumed);
        }
        await FirebaseFirestore.instance
            .collection('users')
            .doc(userId)
            .update(updates);
        
        // Record transaction in user's transaction history
        await FirebaseFirestore.instance
            .collection('users')
            .doc(userId)
            .collection('transactions')
            .add({
          'type': 'ride_payment',
          'amount': -fare,
          'description': 'Ride from $_pickupLocation to $_destination',
          'paymentMethod': 'wallet',
          'timestamp': FieldValue.serverTimestamp(),
          'bookingId': orderId,
          'status': 'completed',
          if (giftConsumed > 0) 'giftConsumed': giftConsumed,
        });
        
        
        onDismissLoadingOverlay?.call();
        // Show full-screen loading animation with blurred background
        showDialog(
          context: context,
          barrierDismissible: false,
          barrierColor: Colors.black.withOpacity(0.5),
          builder: (BuildContext loadingContext) {
            return BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Center(
                child: SizedBox(
                  width: MediaQuery.of(context).size.width * 0.9,
                  height: MediaQuery.of(context).size.height * 0.6,
                  child: Lottie.asset(
                    'assets/images/Car loading page.json',
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            );
          },
        );

        // Create booking immediately for wallet payment
        DateTime? scheduledDateTime;
        if (bookingType == 'later' && scheduledDate != null && scheduledTime != null) {
          scheduledDateTime = DateTime(
            scheduledDate.year,
            scheduledDate.month,
            scheduledDate.day,
            scheduledTime.hour,
            scheduledTime.minute,
          );
        }

        final bookingId = await bookingService.createBooking(
          pickupLocation: _pickupLocation,
          destination: _destination,
          pickupLat: _pickupLatLng!.latitude,
          pickupLng: _pickupLatLng!.longitude,
          destLat: _destinationLatLng!.latitude,
          destLng: _destinationLatLng!.longitude,
          fare: fare,
          fareBreakdown: fareBreakdown,
          bookingType: bookingType,
          scheduledDateTime: scheduledDateTime,
          paymentMethod: 'wallet',
          notes: notes,
          quietRide: quietRide,
          pickupDetails: _pickupDetails,
          destinationDetails: _destinationDetails,
          stopAddresses: _stopAddresses.isNotEmpty ? _stopAddresses : null,
          stops: _stops.isNotEmpty ? _stops.map((stop) => {
            'latitude': stop.latitude,
            'longitude': stop.longitude,
          }).toList() : null,
          voucherCode: appliedVouchers != null && appliedVouchers.isNotEmpty
              ? appliedVouchers.map((v) => v.voucher?['code']?.toString()).where((c) => c != null && c.isNotEmpty).join(', ')
              : null,
          voucherDiscount: voucherDiscount,
          originalFare: originalFare ?? fare,
          voucherIds: appliedVouchers?.where((v) => v.voucher?['isFirstRideDiscount'] != true && v.voucher?['id'] != null).map((v) => v.voucher!['id'] as String).toList(),
          hasFirstRideDiscount: appliedVouchers?.any((v) => v.voucher?['isFirstRideDiscount'] == true) ?? false,
          pointsDiscount: pointsDiscount,
          pointsRedeemed: pointsRedeemed,
        );

        // 🔥 Persist how much of the wallet payment came from non-withdrawable
        // gift credit so cancel/refund can restore the giftBalance "lock"
        // and prevent users from withdrawing refunded gift money.
        if (giftConsumed > 0) {
          try {
            await FirebaseFirestore.instance
                .collection('bookings')
                .doc(bookingId)
                .update({'giftConsumed': giftConsumed});
          } catch (_) {}
        }

        // Redeem points if used
        if (pointsRedeemed > 0) {
          try {
            final rebateService = RebatePointsService();
            await rebateService.redeemPoints(
              userId: FirebaseAuth.instance.currentUser!.uid,
              pointsToRedeem: pointsRedeemed,
              bookingId: bookingId,
            );
          } catch (e) {
          }
        }
        
        // Mark all vouchers as used
        if (appliedVouchers != null) {
          final voucherService = VoucherService();
          for (final v in appliedVouchers) {
            try {
              if (v.voucher?['isFirstRideDiscount'] == true) {
                await voucherService.useFirstRideDiscount();
              } else if (v.voucher != null) {
                await voucherService.useVoucher(v.voucher!['id'] as String);
              }
            } catch (_) {}
          }
        }

        // Wait 3 seconds for animation then close it
        await Future.delayed(Duration(seconds: 3));

        // ──────────────────────────────────────────────────────────────
        // Snapshot coords *before* popping the modal — the modal pop can
        // unmount widgets / clear State fields before the navigator push
        // runs. We also stash the State's own context so we navigate with
        // a guaranteed-mounted BuildContext (the modal `context` becomes
        // deactivated the instant we pop it).
        // ──────────────────────────────────────────────────────────────
        final pLat = _pickupLatLng?.latitude;
        final pLng = _pickupLatLng?.longitude;
        final dLat = _destinationLatLng?.latitude;
        final dLng = _destinationLatLng?.longitude;
        final pickupLocSnap = _pickupLocation;
        final destinationSnap = _destination;
        final stopsSnap = _stops
            .map((s) => {'latitude': s.latitude, 'longitude': s.longitude})
            .toList();
        final stopAddressesSnap = List<String>.from(_stopAddresses);
        final BuildContext stateCtx = this.context;
        debugPrint(
            '[PAYMENT][wallet] success snapshot — bookingId=$bookingId pLat=$pLat pLng=$pLng dLat=$dLat dLng=$dLng bookingType=$bookingType inline=$inline');

        Navigator.of(context).pop(); // Close Lottie animation

        // Close booking modal (or clear inline panel)
        if (inline) {
          onClose?.call();
        } else {
          Navigator.pop(context);
        }

        ScaffoldMessenger.of(stateCtx).showSnackBar(
          SnackBar(
            content: Text('Wallet payment successful! Booking confirmed.'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );

        // Navigate to booking flow for immediate bookings
        if (bookingType == 'now') {
          if (pLat == null || pLng == null || dLat == null || dLng == null) {
            debugPrint('[PAYMENT][wallet] BookingFlowScreen push skipped — coords cleared.');
          } else if (!mounted) {
            debugPrint('[PAYMENT][wallet] BookingFlowScreen push skipped — State unmounted.');
          } else {
            debugPrint('[PAYMENT][wallet] pushing BookingFlowScreen for $bookingId');
            Navigator.of(stateCtx).push(
              MaterialPageRoute(
                settings: RouteSettings(name: 'booking_flow_$bookingId'),
                builder: (_) => BookingFlowScreen(
                  bookingId: bookingId,
                  pickupLocation: pickupLocSnap,
                  destination: destinationSnap,
                  pickupLat: pLat,
                  pickupLng: pLng,
                  destLat: dLat,
                  destLng: dLng,
                  stops: stopsSnap,
                  stopAddresses: stopAddressesSnap,
                  fare: fare,
                  estimatedTime: estimatedTime,
                ),
              ),
            );
          }
        } else {
          // For scheduled bookings, show thank you modal
          // ELLIECODE — use the mounted State context (stateCtx), not the popped
          // modal `context` (deactivated after the sheet is popped), which left a
          // black screen.
          if (!mounted) return;
          debugPrint('[SCHED_DIALOG] wallet path — showing Booking Confirmed on stateCtx');
          showDialog(
            context: stateCtx,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              contentPadding: EdgeInsets.all(24),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.green[50],
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_circle,
                      color: Colors.green[600],
                      size: 60,
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    'Booking Confirmed!',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Thank you for confirming. We will notify you when your order is booked.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[700],
                    ),
                  ),
                  SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        debugPrint('[SCHED_DIALOG] OK tapped → pop dialog');
                        Navigator.of(context).pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ThemeService.c600,
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'OK',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        
        return; // Exit early after wallet payment
      } else if (isLinkedEwallet) {
        // Linked E-Wallet Payment — tokenized, no redirect needed
        final paymentMethodId = paymentMethod.replaceFirst('linked_', '');
        
        final linkedApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/ewallet-linking/pay'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': linkedApiKey,
          },
          body: jsonEncode({
            'userId': userId,
            'paymentMethodId': paymentMethodId,
            'amount': fare,
            'orderId': orderId,
            'description': 'XICAR Ride Payment - $_pickupLocation to $_destination',
          }),
        );

        if (response.statusCode == 200) {
          responseData = jsonDecode(response.body);
          // Linked payments are instant — no redirect needed
          // Create booking immediately
        } else {
          final errorBody = jsonDecode(response.body);
          throw Exception(errorBody['message'] ?? 'Linked e-wallet payment failed');
        }
      } else if (isCardPayment) {
        // Saved Card Payment - charge the card directly
        final cardId = paymentMethod.substring(5); // Remove 'card_' prefix
        
        // Get card details from Firestore
        final cardDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(userId)
            .collection('saved_cards')
            .doc(cardId)
            .get();
        
        if (!cardDoc.exists) {
          throw Exception('Selected card not found');
        }
        
        final cardData = cardDoc.data()!;
        final cardToken = cardData['cardToken'];
        
        if (cardToken == null || cardToken.isEmpty) {
          throw Exception('Card token not found');
        }

        // Create card payment charge
        final response = await http.post(
          Uri.parse('${ApiConfig.PAYMENT_BACKEND_URL}/api/payments/create-card-payment'),
          headers: {
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'amount': fare,
            'orderId': {'uid': userId}, // Pass user ID for external_id
            'cardToken': cardToken,
            'customerName': userData['fullName'] ?? 'User',
            'customerEmail': userData['email'] ?? '',
            'cvn': '', // CVN not stored for security
            'description': 'XICAR Ride Payment - $_pickupLocation to $_destination',
          }),
        );

        if (response.statusCode == 200) {
          responseData = jsonDecode(response.body);
          // Card payment is instant, no redirect needed
          // We'll handle booking creation directly after this
        } else {
          final errorData = jsonDecode(response.body);
          throw Exception(errorData['message'] ?? 'Failed to process card payment');
        }
      } else if (isMayaLinked) {
        // ──────────────────────────────────────────────────────────────
        // Maya Wallet (linked) → one-tap charge via Maya PayBy.
        // No WebView, no redirect. Backend calls
        // /payby/v2/paymaya/link/{linkId}/execute and returns the
        // charge status directly.
        // ──────────────────────────────────────────────────────────────
        // If the method string is `maya_linked_<linkId>`, use that
        // specific linkId; otherwise fall back to the first stored link
        // for legacy `maya_linked`.
        String? mayaLinkId;
        if (paymentMethod.startsWith('maya_linked_')) {
          mayaLinkId = paymentMethod.substring('maya_linked_'.length);
        } else {
          final linked = await MayaLinkService.getStoredLink();
          mayaLinkId = linked?['linkId']?.toString();
        }
        if (mayaLinkId == null || mayaLinkId.isEmpty) {
          throw Exception(
              'Maya wallet is not linked. Please link it in Payment Methods.');
        }
        final String shortRef =
            'XC-${userId.length >= 8 ? userId.substring(0, 8) : userId}-$timestamp';
        _currentMayaRequestRef = shortRef;

        final chargeResp = await MayaLinkService.charge(
          linkId: mayaLinkId,
          amount: fare,
          bookingId: orderId,
          requestReferenceNumber: shortRef,
        );

        final chargeStatus =
            (chargeResp['status'] ?? chargeResp['paymentStatus'] ?? '')
                .toString()
                .toUpperCase();
        if (chargeStatus == 'PAYMENT_FAILED' ||
            chargeStatus == 'FAILED' ||
            chargeStatus == 'DECLINED' ||
            chargeStatus == 'VOIDED') {
          throw Exception(
              'Maya charge failed. Please try another payment method.');
        }

        // Normalise to the shape downstream code expects.
        responseData = {
          ...chargeResp,
          'payment_id': chargeResp['chargeId'] ??
              chargeResp['paymentId'] ??
              chargeResp['id'],
          'status': 'CAPTURED',
        };
      } else if (isMayaCard) {
        // ──────────────────────────────────────────────────────────────
        // Maya Vault (saved card) → instant charge against vaulted card.
        // No WebView. Backend calls
        // /payments/v1/customers/{cid}/cards/{ct}/payments and returns
        // the charge status directly.
        // ──────────────────────────────────────────────────────────────
        final cardTokenId = paymentMethod.substring('maya_card_'.length);
        print('🧾 [isMayaCard] begin charge → cardTokenId=$cardTokenId userId=$userId fare=$fare orderId=$orderId');
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(userId)
            .get();
        final customerId = (userDoc.data()?['mayaCustomerId'] as String?);
        print('🧾 [isMayaCard] mayaCustomerId=$customerId');
        if (customerId == null || customerId.isEmpty) {
          throw Exception(
              'Maya customer profile missing. Please re-link your card.');
        }
        final String shortRef =
            'XC-${userId.length >= 8 ? userId.substring(0, 8) : userId}-$timestamp';
        _currentMayaRequestRef = shortRef;
        print('🧾 [isMayaCard] requestRef=$shortRef → POST /api/maya/cards/customer/$customerId/card/$cardTokenId/pay');

        Map<String, dynamic> chargeResp;
        try {
          chargeResp = await MayaCardService.charge(
            userId: userId,
            customerId: customerId,
            cardTokenId: cardTokenId,
            amount: fare,
            bookingId: orderId,
            requestReferenceNumber: shortRef,
          );
        } catch (e) {
          final msg = e.toString();
          print('❌ [isMayaCard] charge threw: $msg');
          // PY0030 = "Invalid card token status" — the vault token is no
          // longer usable (usually because a prior 3DS charge was
          // abandoned). Remove it from Firestore so the user is forced
          // to re-link, and surface a clear message.
          if (msg.contains('PY0030') ||
              msg.toLowerCase().contains('invalid card token status')) {
            print('🧾 [isMayaCard] PY0030 → auto-removing stale token $cardTokenId');
            try {
              await MayaCardService.unlinkCard(
                userId: userId,
                customerId: customerId,
                cardTokenId: cardTokenId,
              );
            } catch (_) {}
            throw Exception(
                'Your saved card is no longer valid (it may have expired or was abandoned mid-verification). Please re-add it in Payment Methods.');
          }
          rethrow;
        }
        print('🧾 [isMayaCard] charge response keys=${chargeResp.keys.toList()} status=${chargeResp['status']} paymentId=${chargeResp['paymentId']}');

        final chargeStatus =
            (chargeResp['status'] ?? chargeResp['paymentStatus'] ?? '')
                .toString()
                .toUpperCase();
        print('🧾 [isMayaCard] chargeStatus(normalized)=$chargeStatus');
        if (chargeStatus == 'PAYMENT_FAILED' ||
            chargeStatus == 'FAILED' ||
            chargeStatus == 'DECLINED' ||
            chargeStatus == 'VOIDED') {
          print('❌ [isMayaCard] charge failed → throwing');
          throw Exception(
              'Card charge failed. Please try another payment method.');
        }

        // 3DS / OTP required — open the Maya verification URL in a
        // WebView and wait until Maya redirects to our success/failure
        // URL, then poll the payment until `PAYMENT_SUCCESS`.
        if (chargeStatus == 'FOR_AUTHENTICATION' ||
            chargeStatus == 'PENDING_TOKEN_PAYMENT' ||
            chargeStatus == 'AUTHENTICATING' ||
            chargeStatus == 'PENDING') {
          final verificationUrl =
              (chargeResp['data']?['verificationUrl'] ?? '').toString();
          final chargePaymentId =
              (chargeResp['paymentId'] ?? chargeResp['data']?['id'] ?? '')
                  .toString();
          print('🧾 [isMayaCard] 3DS required → verificationUrl=$verificationUrl paymentId=$chargePaymentId');
          if (verificationUrl.isEmpty) {
            throw Exception(
                'Bank 3DS authentication is required but no verification URL was provided.');
          }

          // Dismiss the outer "Processing Payment" overlay so the user
          // can see the 3DS sheet.
          onDismissLoadingOverlay?.call();

          final result = await _runMayaCard3DS(
            context: context,
            verificationUrl: verificationUrl,
            paymentId: chargePaymentId,
          );
          print('🧾 [isMayaCard] 3DS result=$result');
          if (result != 'success') {
            throw Exception(result == 'cancel'
                ? 'Payment cancelled.'
                : 'Card authentication failed. Please try again.');
          }
        }

        responseData = {
          ...chargeResp,
          'payment_id': chargeResp['chargeId'] ??
              chargeResp['paymentId'] ??
              chargeResp['id'],
          'status': 'CAPTURED',
        };
        print('🧾 [isMayaCard] ✅ responseData.payment_id=${responseData['payment_id']}');
      } else if (paymentMethod == 'gcash' ||
          paymentMethod == 'maya' ||
          paymentMethod == 'paymaya') {
        // GCash / Maya → Xendit one-time e-wallet payment.
        final ewalletType = paymentMethod == 'gcash' ? 'GCASH' : 'PAYMAYA';
        final walletLabel = paymentMethod == 'gcash' ? 'GCash' : 'Maya';
        final paymentApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse(
              '${ApiConfig.XICAR_PAYMENT_URL}/api/payments/create-ewallet-payment'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': paymentApiKey,
          },
          body: jsonEncode({
            'amount': fare,
            'orderId': orderId,
            'userId': userId,
            'ewalletType': ewalletType,
            'description':
                'XICAR Ride Payment - $_pickupLocation to $_destination',
            'app': 'user',
            'metadata': {
              'type': 'booking',
              'userId': userId,
              'bookingId': orderId,
            },
          }),
        );

        if (response.statusCode == 200) {
          final data = Map<String, dynamic>.from(jsonDecode(response.body));
          if (data['success'] != true) {
            throw Exception(data['error'] ??
                data['message'] ??
                'Failed to create $walletLabel payment');
          }
          paymentUrl = (data['payment_url'] ?? data['paymentUrl'] ?? '')
              .toString();
          final pid =
              (data['payment_id'] ?? data['reference_id'] ?? orderId).toString();
          if (paymentUrl == null || paymentUrl!.isEmpty) {
            throw Exception('$walletLabel payment URL was not returned.');
          }
          responseData = {
            ...data,
            'payment_id': pid,
            'chargeId': pid,
            'paymentProvider': 'xendit_$ewalletType'.toLowerCase(),
          };
        } else {
          Map<String, dynamic> errorBody = {};
          try {
            errorBody = jsonDecode(response.body);
          } catch (_) {}
          throw Exception(errorBody['message'] ??
              errorBody['error'] ??
              'Failed to create $walletLabel payment');
        }
      } else if (paymentMethod == 'card') {
        // Credit / Debit Card → Xendit hosted card charge.
        final cardApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse(
              '${ApiConfig.XICAR_PAYMENT_URL}/api/payments/create-card-charge'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': cardApiKey,
          },
          body: jsonEncode({
            'amount': fare,
            'orderId': orderId,
            'cardHolderName': userData['fullName'] ?? 'XICAR Customer',
            'customerEmail': userData['email'] ?? 'customer@xicar.com',
            'description':
                'XICAR Ride Payment - $_pickupLocation to $_destination',
            'app': 'user',
            'metadata': {
              'type': 'booking',
              'userId': userId,
              'bookingId': orderId,
              'payment_method': 'card',
            },
          }),
        );

        if (response.statusCode == 200) {
          final data = Map<String, dynamic>.from(jsonDecode(response.body));
          if (data['success'] != true) {
            throw Exception(data['error'] ??
                data['message'] ??
                'Failed to create card payment');
          }
          paymentUrl = (data['payment_url'] ?? data['authentication_url'] ?? '')
              .toString();
          final pid =
              (data['payment_id'] ?? data['external_id'] ?? orderId).toString();
          if (paymentUrl == null || paymentUrl!.isEmpty) {
            throw Exception('Card payment URL was not returned.');
          }
          responseData = {
            ...data,
            'payment_id': pid,
            'chargeId': pid,
            'paymentProvider': 'xendit_card',
          };
        } else {
          Map<String, dynamic> errorBody = {};
          try {
            errorBody = jsonDecode(response.body);
          } catch (_) {}
          throw Exception(errorBody['message'] ??
              errorBody['error'] ??
              'Failed to create card payment');
        }
      } else if (paymentMethod == 'qrph') {
        // QRPh → Xendit QR payment (returns a QR string to scan).
        final qrPaymentApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/payments/create-qr-payment'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': qrPaymentApiKey,
          },
          body: jsonEncode({
            'amount': fare,
            'orderId': orderId,
            'userId': userId,
            'description': 'XICAR Ride Payment - $_pickupLocation to $_destination',
            'app': 'user',
            'metadata': {
              'type': 'booking',
              'userId': userId,
              'bookingId': orderId,
            },
          }),
        );

        if (response.statusCode == 200) {
          final data = Map<String, dynamic>.from(jsonDecode(response.body));
          if (data['success'] != true) {
            throw Exception(data['error'] ??
                data['message'] ??
                'Failed to create QRPh payment');
          }
          qrString = (data['qr_string'] ?? data['qrString'] ?? '').toString();
          final pid =
              (data['qr_id'] ?? data['payment_id'] ?? data['reference_id'] ?? orderId)
                  .toString();
          if (qrString == null || qrString!.isEmpty) {
            throw Exception('QRPh did not return a QR code.');
          }
          responseData = {
            ...data,
            'payment_id': pid,
            'chargeId': pid,
            'paymentProvider': 'xendit_qrph',
          };
        } else {
          Map<String, dynamic> errorBody = {};
          try {
            errorBody = jsonDecode(response.body);
          } catch (_) {}
          throw Exception(errorBody['message'] ?? errorBody['error'] ?? 'Failed to create QRPh payment');
        }
      } else {
        // Standard Online Payment (Credit/Debit Card)
        final cardApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/payments/create-payment'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': cardApiKey,
          },
          body: jsonEncode({
            'amount': fare,
            'orderId': orderId,
            'customerName': userData['fullName'] ?? 'User',
            'customerEmail': userData['email'] ?? '',
            'customerPhone': userData['phoneNumber'] ?? '',
            'description': 'XICAR Ride Payment - $_pickupLocation to $_destination',
            'userId': userId,
            'app': 'user',
            'type': 'booking',
          }),
        );

        if (response.statusCode == 200) {
          responseData = jsonDecode(response.body);
          paymentUrl = responseData!['payment_url'];
        } else {
          throw Exception('Failed to create payment link');
        }
      }

      // Create pending payment record
      final paymentService = PaymentService();
      await paymentService.createPaymentRecord(
        userId: userId,
        orderId: orderId,
        amount: fare,
        paymentMethod: paymentMethod,
        status: (isCardPayment || isLinkedEwallet || isMayaLinked || isMayaCard) ? 'completed' : 'pending',
        paymentId: responseData?['payment_id'] ?? responseData?['paymentId'] ?? responseData?['qr_id'] ?? responseData?['charge_id'] ?? '',
        description: 'XICAR Ride Payment - $_pickupLocation to $_destination',
      );

      // Store payment ID for status checking
      _currentPaymentId = responseData?['payment_id'] ?? responseData?['paymentId'] ?? responseData?['qr_id'] ?? responseData?['charge_id'];

      Future<void> savePendingPaymentIntent() async {
        try {
          await PaymentRecoveryService.savePendingPayment(
            orderId: orderId,
            paymentId: _currentPaymentId ?? '',
            paymentMethod: paymentMethod,
            amount: fare,
            userId: userId,
            pickupLocation: _pickupLocation,
            destination: _destination,
            pickupLat: _pickupLatLng!.latitude,
            pickupLng: _pickupLatLng!.longitude,
            destLat: _destinationLatLng!.latitude,
            destLng: _destinationLatLng!.longitude,
            bookingType: bookingType,
            bookingData: {
              'notes': notes,
              'quietRide': quietRide,
              'voucherCode': appliedVouchers != null && appliedVouchers.isNotEmpty
                  ? appliedVouchers.map((v) => v.voucher?['code']?.toString()).where((c) => c != null && c.isNotEmpty).join(', ')
                  : null,
              'voucherDiscount': voucherDiscount,
              'originalFare': originalFare,
              'voucherIds': appliedVouchers?.where((v) => v.voucher?['isFirstRideDiscount'] != true && v.voucher?['id'] != null).map((v) => v.voucher!['id'] as String).toList(),
              'hasFirstRideDiscount': appliedVouchers?.any((v) => v.voucher?['isFirstRideDiscount'] == true) ?? false,
              'pointsDiscount': pointsDiscount,
              'pointsRedeemed': pointsRedeemed,
              'stopAddresses': _stopAddresses.isNotEmpty ? _stopAddresses : null,
              'stops': _stops.isNotEmpty ? _stops.map((stop) => {
                'latitude': stop.latitude,
                'longitude': stop.longitude,
              }).toList() : null,
              'pickupDetails': _pickupDetails,
              'destinationDetails': _destinationDetails,
              'scheduledDate': scheduledDate?.toIso8601String(),
              'scheduledTime': scheduledTime != null ? '${scheduledTime.hour}:${scheduledTime.minute}' : null,
              'paymentProvider': responseData?['paymentProvider'],
              'chargeId': _currentPaymentId,
              if ((responseData?['paymentProvider'] ?? '')
                  .toString()
                  .startsWith('maya'))
                'mayaPaymentId': _currentPaymentId,
            },
            fareBreakdown: fareBreakdown.toMap(),
          );
        } catch (e) {
          debugPrint('[PAYMENT] save failed: $e — proceeding anyway');
        }
      }

      // For card payments and linked e-wallet payments, create booking immediately since payment is instant
      if ((isCardPayment || isLinkedEwallet || isMayaLinked || isMayaCard) && responseData != null) {
        onDismissLoadingOverlay?.call();
        onProcessingComplete(); // Turn off processing indicator for card payment
        
        final chargeStatus = responseData['status'];
        
        if (chargeStatus == 'CAPTURED' || chargeStatus == 'AUTHORIZED' || chargeStatus == 'SUCCEEDED' || chargeStatus == 'PENDING') {
          // Show full-screen loading animation with blurred background.
          // Capture the dialog's own context so we can reliably pop it
          // later regardless of what happens to the outer `context`.
          BuildContext? lottieCtx;
          showDialog(
            context: context,
            barrierDismissible: false,
            barrierColor: Colors.black.withOpacity(0.5),
            builder: (BuildContext loadingContext) {
              lottieCtx = loadingContext;
              return BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Center(
                  child: SizedBox(
                    width: MediaQuery.of(context).size.width * 0.9,
                    height: MediaQuery.of(context).size.height * 0.6,
                    child: Lottie.asset(
                      'assets/images/Car loading page.json',
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              );
            },
          );

          // Payment successful, create booking immediately
          final bookingService = BookingService();
          DateTime? scheduledDateTime;
          if (bookingType == 'later' && scheduledDate != null && scheduledTime != null) {
            scheduledDateTime = DateTime(
              scheduledDate.year,
              scheduledDate.month,
              scheduledDate.day,
              scheduledTime.hour,
              scheduledTime.minute,
            );
          }

          final bookingId = await bookingService.createBooking(
            pickupLocation: _pickupLocation,
            destination: _destination,
            pickupLat: _pickupLatLng!.latitude,
            pickupLng: _pickupLatLng!.longitude,
            destLat: _destinationLatLng!.latitude,
            destLng: _destinationLatLng!.longitude,
            fare: fare,
            fareBreakdown: fareBreakdown,
            bookingType: bookingType,
            scheduledDateTime: scheduledDateTime,
            paymentMethod: paymentMethod,
            notes: notes,
            quietRide: quietRide,
            pickupDetails: _pickupDetails,
            destinationDetails: _destinationDetails,
            stopAddresses: _stopAddresses.isNotEmpty ? _stopAddresses : null,
            stops: _stops.isNotEmpty ? _stops.map((stop) => {
              'latitude': stop.latitude,
              'longitude': stop.longitude,
            }).toList() : null,
            voucherCode: appliedVouchers != null && appliedVouchers.isNotEmpty
                ? appliedVouchers.map((v) => v.voucher?['code']?.toString()).where((c) => c != null && c.isNotEmpty).join(', ')
                : null,
            voucherDiscount: voucherDiscount,
            originalFare: originalFare ?? fare,
            voucherIds: appliedVouchers?.where((v) => v.voucher?['isFirstRideDiscount'] != true && v.voucher?['id'] != null).map((v) => v.voucher!['id'] as String).toList(),
            hasFirstRideDiscount: appliedVouchers?.any((v) => v.voucher?['isFirstRideDiscount'] == true) ?? false,
            pointsDiscount: pointsDiscount,
            pointsRedeemed: pointsRedeemed,
          );

          // Stitch Maya payment identifiers onto the real booking doc so
          // `/api/maya/refund/void` can resolve them on cancel. The
          // backend receives `bookingId: orderId` during charge (which is
          // the external reference, not the Firestore doc id) so it
          // writes to a phantom doc — we fix that here.
          if ((paymentMethod == 'maya_linked' ||
                  paymentMethod.startsWith('maya_linked_') ||
                  paymentMethod.startsWith('maya_card_')) &&
              _currentPaymentId != null &&
              _currentPaymentId!.isNotEmpty) {
            try {
              await FirebaseFirestore.instance
                  .collection('bookings')
                  .doc(bookingId)
                  .set({
                'mayaPaymentId': _currentPaymentId,
                'mayaRequestReferenceNumber': _currentMayaRequestRef ?? orderId,
                'paymentProvider': (paymentMethod == 'maya' ||
                        paymentMethod == 'paymaya' ||
                        paymentMethod == 'gcash' ||
                        paymentMethod == 'qrph' ||
                        paymentMethod == 'card')
                    ? 'maya_checkout'
                    : 'maya',
                if (paymentMethod == 'maya' ||
                    paymentMethod == 'paymaya' ||
                    paymentMethod == 'gcash' ||
                    paymentMethod == 'qrph' ||
                    paymentMethod == 'card')
                  'mayaChargeType': 'checkout',
                if (paymentMethod == 'maya_linked' ||
                    paymentMethod.startsWith('maya_linked_'))
                  'mayaChargeType': 'linked',
                if (paymentMethod.startsWith('maya_card_'))
                  'mayaChargeType': 'vaulted_card',
              }, SetOptions(merge: true));
              print('🧾 [booking] stitched mayaPaymentId=$_currentPaymentId ref=$_currentMayaRequestRef → bookings/$bookingId');
            } catch (e) {
              print('⚠️ [booking] stitch failed: $e');
              // Non-fatal — webhook will backfill.
            }
          }
          
          // Redeem points if used
          if (pointsRedeemed > 0) {
            try {
              final rebateService = RebatePointsService();
              await rebateService.redeemPoints(
                userId: FirebaseAuth.instance.currentUser!.uid,
                pointsToRedeem: pointsRedeemed,
                bookingId: bookingId,
              );
            } catch (e) {
            }
          }
          
          // Mark all vouchers as used
          if (appliedVouchers != null) {
            final voucherService = VoucherService();
            for (final v in appliedVouchers) {
              try {
                if (v.voucher?['isFirstRideDiscount'] == true) {
                  await voucherService.useFirstRideDiscount();
                } else if (v.voucherId != null) {
                  await voucherService.useVoucher(v.voucherId!);
                }
              } catch (_) {}
            }
          }

          // Wait 3 seconds for animation then close it
          await Future.delayed(Duration(seconds: 3));

          // Snapshot coords + State context BEFORE any pops — see the
          // wallet success path above for rationale.
          final pLat = _pickupLatLng?.latitude;
          final pLng = _pickupLatLng?.longitude;
          final dLat = _destinationLatLng?.latitude;
          final dLng = _destinationLatLng?.longitude;
          final pickupLocSnap = _pickupLocation;
          final destinationSnap = _destination;
          final stopsSnap = _stops
              .map((s) => {'latitude': s.latitude, 'longitude': s.longitude})
              .toList();
          final stopAddressesSnap = List<String>.from(_stopAddresses);
          final BuildContext stateCtx = this.context;
          debugPrint(
              '[PAYMENT][card] success snapshot — bookingId=$bookingId pLat=$pLat pLng=$pLng dLat=$dLat dLng=$dLng bookingType=$bookingType inline=$inline');

          // Close the Lottie dialog using its own context so we don't
          // accidentally pop something else off the outer navigator.
          if (lottieCtx != null && Navigator.canPop(lottieCtx!)) {
            Navigator.of(lottieCtx!).pop();
          }
          print('🧾 [isMayaCard] Lottie dialog closed');

          // Close booking modal (or clear inline panel)
          if (inline) {
            onClose?.call();
          } else if (mounted && Navigator.canPop(context)) {
            Navigator.pop(context);
          }

          ScaffoldMessenger.of(stateCtx).showSnackBar(
            SnackBar(
              content: Text('Card payment successful! Booking confirmed.'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );

          // Navigate to booking flow for immediate bookings
          if (bookingType == 'now') {
            if (pLat == null || pLng == null || dLat == null || dLng == null) {
              debugPrint('[PAYMENT][card] BookingFlowScreen push skipped — coords cleared.');
            } else if (!mounted) {
              debugPrint('[PAYMENT][card] BookingFlowScreen push skipped — State unmounted.');
            } else {
              debugPrint('[PAYMENT][card] pushing BookingFlowScreen for $bookingId');
              Navigator.of(stateCtx).push(
                MaterialPageRoute(
                  settings: RouteSettings(name: 'booking_flow_$bookingId'),
                  builder: (_) => BookingFlowScreen(
                    bookingId: bookingId,
                    pickupLocation: pickupLocSnap,
                    destination: destinationSnap,
                    pickupLat: pLat,
                    pickupLng: pLng,
                    destLat: dLat,
                    destLng: dLng,
                    stops: stopsSnap,
                    stopAddresses: stopAddressesSnap,
                    fare: fare,
                    estimatedTime: estimatedTime,
                  ),
                ),
              );
            }
          } else {
            // For scheduled bookings, show thank you modal
            if (mounted) {
              debugPrint('[SCHED_DIALOG] card path — showing Booking Confirmed on stateCtx');
              showDialog(
                context: stateCtx,
                barrierDismissible: false,
                builder: (context) => AlertDialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  contentPadding: EdgeInsets.all(24),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.green[50],
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_circle,
                          color: Colors.green[600],
                          size: 60,
                        ),
                      ),
                      SizedBox(height: 20),
                      Text(
                        'Booking Confirmed!',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Thank you for confirming. We will notify you when your order is booked.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey[700],
                        ),
                      ),
                      SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            debugPrint('[SCHED_DIALOG] OK tapped → pop dialog');
                            Navigator.of(context).pop();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ThemeService.c600,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            'OK',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
          }
        } else {
          throw Exception('Card payment failed: $chargeStatus');
        }
      }
      // Show payment UI based on payment method
      else if ((paymentMethod == 'qrph' || paymentMethod == 'gcash') &&
          qrString != null &&
          qrString!.isNotEmpty) {
        onDismissLoadingOverlay?.call();
        await savePendingPaymentIntent();
        // Show QR Code dialog
        await _showQRPaymentDialog(
          context,
          qrString,
          orderId,
          fare,
          fareBreakdown,
          bookingType,
          scheduledDate,
          scheduledTime,
          setState,
          notes: notes,
          quietRide: quietRide,
          paymentMethod: paymentMethod,
          appliedVouchers: appliedVouchers,
          voucherDiscount: voucherDiscount,
          originalFare: originalFare,
          pointsDiscount: pointsDiscount,
          pointsRedeemed: pointsRedeemed,
          referralWalletDiscount: referralWalletDiscount,
          inline: inline,
          onClose: onClose,
        );
        onProcessingComplete(); // Turn off processing after QR payment dialog closes
      } else if (paymentUrl != null) {
        onDismissLoadingOverlay?.call();
        
        // 💾 CRITICAL: Save payment intent to disk BEFORE opening WebView.
        // If the WebView closes/crashes, app restarts, or deep link is missed,
        // we can recover this payment on next app launch and create the booking.
        await savePendingPaymentIntent();
        
        // Show embedded payment webview
        await _showEmbeddedPaymentWebView(
          context,
          paymentUrl,
          orderId,
          fare,
          fareBreakdown,
          bookingType,
          scheduledDate,
          scheduledTime,
          setState,
          notes: notes,
          quietRide: quietRide,
          paymentMethod: paymentMethod,
          appliedVouchers: appliedVouchers,
          voucherDiscount: voucherDiscount,
          originalFare: originalFare,
          pointsDiscount: pointsDiscount,
          pointsRedeemed: pointsRedeemed,
          referralWalletDiscount: referralWalletDiscount,
        );
        
        // Webview closed — show Lottie overlay briefly while checking payment
        showDialog(
          context: context,
          barrierDismissible: false,
          barrierColor: Colors.black.withOpacity(0.5),
          builder: (BuildContext loadingContext) {
            return BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: MediaQuery.of(context).size.width * 0.55,
                      height: MediaQuery.of(context).size.width * 0.55,
                      child: Lottie.asset(
                        'assets/images/LoadingAnimation.json',
                        fit: BoxFit.contain,
                      ),
                    ),
                    SizedBox(height: 20),
                    Text(
                      'Checking Payment...',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        decoration: TextDecoration.none,
                        letterSpacing: -0.3,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Please wait a moment',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: Colors.white70,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
        
        // Quick check — if deep link already confirmed success, skip polling
        final paymentSuccess = _MainScreenState.bookingPaymentConfirmedByDeepLink || await Future.any([
          _checkPaymentStatus(_currentPaymentId!, maxAttempts: 3, paymentMethod: paymentMethod),
          Future.delayed(Duration(seconds: 2), () => false),
        ]);
        _MainScreenState.bookingPaymentConfirmedByDeepLink = false; // Reset after reading
        
        // Dismiss the Lottie overlay
        if (context.mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        
        // Reset button immediately so user can book again
        onProcessingComplete();
        
        if (paymentSuccess) {
          // Payment was successful - create booking
          await _handleSuccessfulPayment(
            context,
            orderId,
            fare,
            fareBreakdown,
            bookingType,
            scheduledDate,
            scheduledTime,
            notes: notes,
            quietRide: quietRide,
            chargeId: _currentPaymentId,
            paymentMethod: paymentMethod,
            appliedVouchers: appliedVouchers,
            voucherDiscount: voucherDiscount,
            originalFare: originalFare,
            pointsDiscount: pointsDiscount,
            pointsRedeemed: pointsRedeemed,
            referralWalletDiscount: referralWalletDiscount,
            inline: inline,
            onClose: onClose,
          );
        } else {
          // Payment not confirmed yet — continue polling in background
          // If payment comes through later, webhook will handle it
          _checkPaymentStatus(_currentPaymentId!, maxAttempts: 17, paymentMethod: paymentMethod).then((success) async {
            if (success && context.mounted) {
              await _handleSuccessfulPayment(
                context,
                orderId,
                fare,
                fareBreakdown,
                bookingType,
                scheduledDate,
                scheduledTime,
                notes: notes,
                quietRide: quietRide,
                chargeId: _currentPaymentId,
                paymentMethod: paymentMethod,
                appliedVouchers: appliedVouchers,
                voucherDiscount: voucherDiscount,
                originalFare: originalFare,
                pointsDiscount: pointsDiscount,
                pointsRedeemed: pointsRedeemed,
                referralWalletDiscount: referralWalletDiscount,
                inline: inline,
                onClose: onClose,
              );
            }
          });
          
          // Show message but DON'T close the modal — user can book again
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Payment was not completed. You can try again.'),
                backgroundColor: Colors.orange,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      } else {
        throw Exception('No payment URL or QR code generated');
      }
    } catch (e) {
      onDismissLoadingOverlay?.call();
      onProcessingComplete(); // Turn off processing state on error
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Payment error: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // Show embedded payment webview
  Future<void> _showEmbeddedPaymentWebView(
    BuildContext context,
    String paymentUrl,
    String orderId,
    double fare,
    FareBreakdown fareBreakdown,
    String bookingType,
    DateTime? scheduledDate,
    TimeOfDay? scheduledTime,
    Function setState,
    {String? notes,
    bool? quietRide,
    String? paymentMethod, // Pass payment method for booking creation
    List<VoucherResult>? appliedVouchers,
    double voucherDiscount = 0.0,
    double? originalFare,
    double pointsDiscount = 0.0,
    double pointsRedeemed = 0.0,
    double referralWalletDiscount = 0.0,
    }
  ) async {
    late WebViewController webViewController;
    String? paymentId = _currentPaymentId; // Store the payment ID we got from create-payment
    bool launchedExternalApp = false;
    bool isCheckingPayment = false;
    bool paymentSuccessHandled = false; // Prevent duplicate success handling
    _MainScreenState.isBookingPaymentInProgress = true; // Block deep link handler from intercepting booking payment redirects
    _MainScreenState.bookingPaymentConfirmedByDeepLink = false; // Reset
    
    // Set up callback so deep link handler can signal payment success
    // (AASA intercepts the redirect URL before WebView can see it)
    _MainScreenState.onBookingPaymentDeepLinkSuccess = () {
      if (!paymentSuccessHandled) {
        paymentSuccessHandled = true;
        _MainScreenState.bookingPaymentConfirmedByDeepLink = true;
        debugPrint('[PAYMENT] Deep link signaled booking payment success — closing WebView');
        Navigator.of(context, rootNavigator: true).pop(); // Close WebView page on root navigator
      }
    };
    
    // Helper function to launch deep links
    Future<void> launchDeepLink(String deepLinkUrl) async {
      try {
        final uri = Uri.parse(deepLinkUrl);
        final canLaunch = await canLaunchUrl(uri);
        
        if (canLaunch) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else {
          // Try alternative launch modes
          try {
            await launchUrl(uri, mode: LaunchMode.externalNonBrowserApplication);
          } catch (e2) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Please install GCash/Maya app to continue'),
                backgroundColor: Colors.orange,
                action: SnackBarAction(
                  label: 'OK',
                  onPressed: () {},
                  textColor: Colors.white,
                ),
              ),
            );
          }
        }
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open payment app. Please try again.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
    
    webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'FlutterDeepLink',
        onMessageReceived: (JavaScriptMessage message) async {
          await launchDeepLink(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) async {
            
            // Handle deep links for GCash, Maya, and other payment apps
            // Check both the URL itself and any URL parameters that might contain deep links
            final lowerUrl = request.url.toLowerCase();
            
            // Handle xicaruser:// deep links from Maya redirect pages
            if (request.url.startsWith('xicaruser://maya-payment-success') && !paymentSuccessHandled) {
              paymentSuccessHandled = true;
              _MainScreenState.bookingPaymentConfirmedByDeepLink = true;
              Navigator.of(context).pop();
              return NavigationDecision.prevent;
            } else if (request.url.startsWith('xicaruser://maya-payment-failed')) {
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('❌ Maya payment failed. Please try again.'),
                  backgroundColor: Colors.red,
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 4),
                ),
              );
              return NavigationDecision.prevent;
            } else if (request.url.startsWith('xicaruser://maya-payment-cancelled')) {
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Payment cancelled.'),
                  backgroundColor: Colors.grey[700],
                  behavior: SnackBarBehavior.floating,
                ),
              );
              return NavigationDecision.prevent;
            }
            
            if (request.url.startsWith('gcash://') || 
                request.url.startsWith('paymaya://') ||
                request.url.startsWith('maya://') ||
                request.url.startsWith('intent://') ||
                lowerUrl.contains('gcash://') ||
                lowerUrl.contains('paymaya://') ||
                lowerUrl.contains('maya://') ||
                request.url.contains('apps.apple.com') ||
                request.url.contains('play.google.com')) {
              
              
              // Mark that we launched an external app (for the "I've Paid" button)
              launchedExternalApp = true;
              _awaitingExternalPayment = true;
              
              // Extract actual deep link if it's in a parameter
              String deepLinkUrl = request.url;
              if (lowerUrl.contains('gcash://') && !request.url.startsWith('gcash://')) {
                final match = RegExp(r'(gcash://[^&\s]+)').firstMatch(request.url);
                if (match != null) {
                  deepLinkUrl = Uri.decodeComponent(match.group(1)!);
                }
              } else if ((lowerUrl.contains('paymaya://') || lowerUrl.contains('maya://')) && 
                         !request.url.startsWith('paymaya://') && !request.url.startsWith('maya://')) {
                final match = RegExp(r'((?:paymaya|maya)://[^&\s]+)').firstMatch(request.url);
                if (match != null) {
                  deepLinkUrl = Uri.decodeComponent(match.group(1)!);
                }
              }
              
              await launchDeepLink(deepLinkUrl);
              return NavigationDecision.prevent;
            }
            
            // Handle success/failure/cancel redirect URLs in navigation request
            // This catches the redirect before page loads
            if ((request.url.contains('/payment/success') || request.url.contains('/payment/booking-success') || request.url.contains('payment-success') || request.url.contains('booking-payment-success') || request.url.contains('/maya/checkout/success')) && 
                !paymentSuccessHandled) {
              paymentSuccessHandled = true;
              _MainScreenState.bookingPaymentConfirmedByDeepLink = true;
              
              // Close WebView — post-WebView code will handle booking creation
              Navigator.of(context).pop();
              
              return NavigationDecision.prevent;
            }
            
            return NavigationDecision.navigate;
          },
          onPageStarted: (String url) async {
            
            // Handle success/failure/cancel URLs (backup - also handled in onNavigationRequest)
            if ((url.contains('/payment/success') || url.contains('/payment/booking-success') || url.contains('payment-success') || url.contains('booking-payment-success') || url.contains('/maya/checkout/success')) && !paymentSuccessHandled) {
              paymentSuccessHandled = true;
              _MainScreenState.bookingPaymentConfirmedByDeepLink = true;
              Navigator.of(context).pop(); // Close WebView — post-WebView code will handle booking creation
            } else if (url.contains('failure') || url.contains('payment-failed') || url.contains('booking-failed') || url.contains('booking-payment-failed') || url.contains('/maya/checkout/failed')) {
              Navigator.of(context).pop(); // Close payment modal
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('❌ Payment failed. Please try again or use a different payment method.'),
                  backgroundColor: Colors.red,
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 4),
                ),
              );
            } else if (url.contains('cancel') || url.contains('payment-cancelled') || url.contains('booking-cancelled') || url.contains('booking-payment-cancelled')) {
              Navigator.of(context).pop(); // Close payment modal
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Payment cancelled.'),
                  backgroundColor: Colors.grey[700],
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          },
          onPageFinished: (String url) {
            // Inject JavaScript to intercept deep link clicks
            webViewController.runJavaScript('''
              (function() {
                console.log('Injecting deep link interceptor...');
                
                // Override window.open
                window.open = function(url) {
                  console.log('window.open intercepted: ' + url);
                  if (url && (url.startsWith('gcash://') || url.startsWith('paymaya://') || url.startsWith('maya://'))) {
                    window.FlutterDeepLink.postMessage(url);
                    return null;
                  }
                  return null;
                };
                
                // Override window.location assignment
                var originalLocation = window.location;
                
                // Intercept all link clicks
                document.addEventListener('click', function(e) {
                  var target = e.target;
                  while (target && target.tagName !== 'A') {
                    target = target.parentElement;
                  }
                  if (target && target.href) {
                    var href = target.href;
                    console.log('Link clicked: ' + href);
                    if (href.startsWith('gcash://') || href.startsWith('paymaya://') || href.startsWith('maya://')) {
                      e.preventDefault();
                      e.stopPropagation();
                      console.log('Sending to Flutter: ' + href);
                      window.FlutterDeepLink.postMessage(href);
                      return false;
                    }
                  }
                }, true);
                
                // Also intercept buttons with onclick handlers
                document.addEventListener('click', function(e) {
                  var target = e.target;
                  while (target && target.tagName !== 'BUTTON') {
                    target = target.parentElement;
                  }
                  if (target) {
                    var onclickAttr = target.getAttribute('onclick');
                    if (onclickAttr) {
                      var match = onclickAttr.match(/(gcash|paymaya|maya):\\/\\/[^'"\\s]+/i);
                      if (match) {
                        e.preventDefault();
                        e.stopPropagation();
                        console.log('Button click intercepted, sending to Flutter: ' + match[0]);
                        window.FlutterDeepLink.postMessage(match[0]);
                        return false;
                      }
                    }
                  }
                }, true);
                
                console.log('Deep link interceptor installed');
              })();
            ''');
          },
        ),
      )
      ..loadRequest(Uri.parse(paymentUrl));

    // Show payment as a FULL-SCREEN page (was previously a 90% bottom modal —
    // some users were dismissing it accidentally before payment confirmed,
    // and the webview was cramped on small phones causing PayMongo / Maya
    // checkout buttons to be tapped through the modal handle).
    // Push on the ROOT navigator so the page covers the booking modal sheet
    // that opened it — otherwise the booking sheet remains visible behind.
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (pageContext) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              // When returning from external app, auto-check payment
              if (launchedExternalApp && !isCheckingPayment) {
                isCheckingPayment = true;
                Future.delayed(Duration(seconds: 2), () async {
                  final success = await _checkPaymentStatus(paymentId!, maxAttempts: 15, paymentMethod: paymentMethod);
                  if (success && context.mounted) {
                    Navigator.of(context).pop(); // Close payment page
                  }
                  isCheckingPayment = false;
                });
              }

              return WillPopScope(
                onWillPop: () async {
                  // Ask before letting the user back out so we don't lose
                  // a payment-in-flight booking.
                  final shouldClose = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('Cancel payment?'),
                      content: Text(
                        'If you leave now, your booking will not be created. Continue paying?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: Text('Keep paying'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: Text('Cancel payment',
                              style: TextStyle(color: Colors.red)),
                        ),
                      ],
                    ),
                  );
                  return shouldClose ?? false;
                },
                child: Scaffold(
                  backgroundColor: Colors.white,
                  body: SafeArea(
                    top: false,
                    child: Column(
                      children: [
                        // Header
                        Container(
                          padding: EdgeInsets.only(
                            top: MediaQuery.of(context).padding.top + 8,
                            left: 8,
                            right: 8,
                            bottom: 12,
                          ),
                          decoration: BoxDecoration(
                            color: ThemeService.c600,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                onPressed: () async {
                                  // Trigger the same WillPopScope guard
                                  if (await Navigator.of(context).maybePop()) return;
                                },
                                icon: Icon(Icons.arrow_back, color: Colors.white),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Complete Payment',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      'Do not close this screen until payment is done.',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () async {
                                  if (await Navigator.of(context).maybePop()) return;
                                },
                                icon: Icon(Icons.close, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                        // WebView with gesture recognizers for scrolling
                        Expanded(
                          child: WebViewWidget(
                            controller: webViewController,
                            gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                              Factory<VerticalDragGestureRecognizer>(
                                () => VerticalDragGestureRecognizer(),
                              ),
                              Factory<HorizontalDragGestureRecognizer>(
                                () => HorizontalDragGestureRecognizer(),
                              ),
                              Factory<TapGestureRecognizer>(
                                () => TapGestureRecognizer(),
                              ),
                              Factory<LongPressGestureRecognizer>(
                                () => LongPressGestureRecognizer(),
                              ),
                            },
                          ),
                        ),
                        // "I've Completed Payment" button - shown after launching external app
                        if (launchedExternalApp)
                          SafeArea(
                            child: Container(
                              width: double.infinity,
                              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.1),
                                    blurRadius: 10,
                                    offset: Offset(0, -4),
                                  ),
                                ],
                              ),
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).pop(); // Close webview, triggers post-close polling
                                },
                                icon: Icon(Icons.check_circle, color: Colors.white),
                                label: Text(
                                  "I've Completed Payment",
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.green[600],
                                  padding: EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
    _MainScreenState.isBookingPaymentInProgress = false; // Allow deep link handler to process payment redirects again
    _MainScreenState.onBookingPaymentDeepLinkSuccess = null; // Clean up callback
    // NOTE: Do NOT reset bookingPaymentConfirmedByDeepLink here — the caller needs to read it
  }

  // Check payment status by polling the webhook backend
  Future<bool> _checkPaymentStatus(String paymentId, {int maxAttempts = 10, String? paymentMethod}) async {
    int attempts = 0;
    final bool isMayaCheckout = paymentMethod == 'maya' ||
        paymentMethod == 'paymaya' ||
        paymentMethod == 'gcash' ||
        paymentMethod == 'qrph' ||
        paymentMethod == 'card';

    while (attempts < maxAttempts) {
      try {
        final statusApiKey = await ApiConfig.getPaymentApiKey();

        // Maya Checkout payments (Maya wallet, GCash, QRPh, cards) are keyed by
        // checkoutId and live in the Maya checkout status endpoint. Legacy
        // Xendit flows keep using the webhook-status endpoint.
        final String statusUrl = isMayaCheckout
            ? '${ApiConfig.XICAR_PAYMENT_URL}/api/maya/checkout/$paymentId'
            : '${ApiConfig.XICAR_PAYMENT_URL}/api/webhooks/payment-status/$paymentId';

        final response = await http.get(
          Uri.parse(statusUrl),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': statusApiKey,
          },
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);

          if (isMayaCheckout) {
            // Maya returns `status` / `paymentStatus` — normalise.
            final mayaStatus =
                (data['status'] ?? data['paymentStatus'] ?? '')
                    .toString()
                    .toUpperCase();
            if (mayaStatus == 'PAYMENT_SUCCESS' ||
                mayaStatus == 'SUCCESS' ||
                mayaStatus == 'AUTHORIZED' ||
                mayaStatus == 'PAID' ||
                mayaStatus == 'COMPLETED' ||
                mayaStatus == 'CAPTURED') {
              return true;
            } else if (mayaStatus == 'PAYMENT_FAILED' ||
                mayaStatus == 'FAILED' ||
                mayaStatus == 'PAYMENT_EXPIRED' ||
                mayaStatus == 'EXPIRED' ||
                mayaStatus == 'CHECKOUT_DROPOUT' ||
                mayaStatus == 'DROPOUT' ||
                mayaStatus == 'CANCELLED' ||
                mayaStatus == 'CANCELED' ||
                mayaStatus == 'VOIDED') {
              return false;
            }
            // else PENDING / PAYMENT_PENDING / etc → keep polling
          } else {
            final status = data['status'];
            if (status == 'completed' || status == 'paid') {
              return true;
            } else if (status == 'failed' || status == 'expired') {
              return false;
            }
          }
          // If still pending, continue polling
        }

        // Wait 2 seconds before next attempt
        await Future.delayed(Duration(seconds: 2));
        attempts++;
      } catch (e) {
        await Future.delayed(Duration(seconds: 2));
        attempts++;
      }
    }

    return false; // Timeout
  }

  // Handle successful payment and create booking
  Future<void> _handleSuccessfulPayment(
    BuildContext context,
    String orderId,
    double fare,
    FareBreakdown fareBreakdown,
    String bookingType,
    DateTime? scheduledDate,
    TimeOfDay? scheduledTime,
    {String? notes,
    bool? quietRide,
    String? chargeId, // Xendit charge ID for refunds
    String? paymentMethod, // Actual payment method (maya, gcash, etc.)
    List<VoucherResult>? appliedVouchers,
    double voucherDiscount = 0.0,
    double? originalFare,
    double pointsDiscount = 0.0,
    double pointsRedeemed = 0.0,
    double referralWalletDiscount = 0.0,
    bool inline = false,
    VoidCallback? onClose,
    }
  ) async {
    try {
      // Show full-screen loading animation with blurred background
      showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withOpacity(0.5),
        builder: (BuildContext loadingContext) {
          return BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Center(
              child: SizedBox(
                width: MediaQuery.of(context).size.width * 0.9,
                height: MediaQuery.of(context).size.height * 0.6,
                child: Lottie.asset(
                  'assets/images/Car loading page.json',
                  fit: BoxFit.contain,
                ),
              ),
            ),
          );
        },
      );

      // Create the booking
      final bookingService = BookingService();
      
      // Calculate total estimated time (already in fareBreakdown)
      final totalMinutes = fareBreakdown.estimatedTimeMinutes;
      String estimatedTime;
      
      if (totalMinutes < 60) {
        estimatedTime = '${totalMinutes.round()} mins';
      } else {
        final hours = (totalMinutes / 60).floor();
        final mins = (totalMinutes % 60).round();
        estimatedTime = mins > 0 ? '${hours}h ${mins}m' : '${hours}h';
      }
      
      DateTime? scheduledDateTime;
      if (bookingType == 'later' && scheduledDate != null && scheduledTime != null) {
        scheduledDateTime = DateTime(
          scheduledDate.year,
          scheduledDate.month,
          scheduledDate.day,
          scheduledTime.hour,
          scheduledTime.minute,
        );
      }

      final bookingId = await bookingService.createBooking(
        pickupLocation: _pickupLocation,
        destination: _destination,
        pickupLat: _pickupLatLng!.latitude,
        pickupLng: _pickupLatLng!.longitude,
        destLat: _destinationLatLng!.latitude,
        destLng: _destinationLatLng!.longitude,
        fare: fare,
        fareBreakdown: fareBreakdown,
        bookingType: bookingType,
        scheduledDateTime: scheduledDateTime,
        paymentMethod: paymentMethod ?? 'online', // Use actual payment method (maya, gcash, etc.)
        chargeId: chargeId ?? _currentPaymentId, // Store charge ID for refunds
        notes: notes,
        quietRide: quietRide,
        pickupDetails: _pickupDetails,
        destinationDetails: _destinationDetails,
        stopAddresses: _stopAddresses.isNotEmpty ? _stopAddresses : null,
        stops: _stops.isNotEmpty ? _stops.map((stop) => {
          'latitude': stop.latitude,
          'longitude': stop.longitude,
        }).toList() : null,
        voucherCode: appliedVouchers != null && appliedVouchers.isNotEmpty
            ? appliedVouchers.map((v) => v.voucher?['code']?.toString()).where((c) => c != null && c.isNotEmpty).join(', ')
            : null,
        voucherDiscount: voucherDiscount,
        originalFare: originalFare ?? fare,
        voucherIds: appliedVouchers?.where((v) => v.voucher?['isFirstRideDiscount'] != true && v.voucherId != null).map((v) => v.voucherId!).toList(),
        hasFirstRideDiscount: appliedVouchers?.any((v) => v.voucher?['isFirstRideDiscount'] == true) ?? false,
        pointsDiscount: pointsDiscount,
        pointsRedeemed: pointsRedeemed,
        referralWalletDiscount: referralWalletDiscount,
      );
      
      // Clear the pending payment from disk since it's been successfully processed
      await PaymentRecoveryService.clearPendingPayment();
      
      // Stitch Maya payment identifiers onto the booking doc so the
      // Cloud Function auto-refund (`/api/maya/refund/void`) can resolve
      // them by bookingId when the ride is cancelled. We set these here
      // (not in createBooking) because the Maya IDs are returned by the
      // /checkout/create call, which happens before the booking doc
      // exists.
      if ((paymentMethod == 'maya_linked' ||
              (paymentMethod?.startsWith('maya_linked_') ?? false) ||
              (paymentMethod?.startsWith('maya_card_') ?? false)) &&
          _currentPaymentId != null &&
          _currentPaymentId!.isNotEmpty) {
        try {
          await FirebaseFirestore.instance
              .collection('bookings')
              .doc(bookingId)
              .set({
            'mayaPaymentId': _currentPaymentId,
            'mayaRequestReferenceNumber': _currentMayaRequestRef ?? orderId,
            'paymentProvider': 'maya',
            if (paymentMethod == 'maya_linked' || (paymentMethod?.startsWith('maya_linked_') ?? false)) 'mayaChargeType': 'linked',
          }, SetOptions(merge: true));
        } catch (_) {
          // Non-fatal — the webhook will backfill these fields too.
        }
      }

      // Redeem points if used
      if (pointsRedeemed > 0) {
        try {
          final rebateService = RebatePointsService();
          await rebateService.redeemPoints(
            userId: FirebaseAuth.instance.currentUser!.uid,
            pointsToRedeem: pointsRedeemed,
            bookingId: bookingId,
          );
        } catch (e) {
        }
      }
      
      // Redeem referral wallet if used
      if (referralWalletDiscount > 0) {
        try {
          final walletService = ReferralWalletService();
          await walletService.redeemWallet(
            userId: FirebaseAuth.instance.currentUser!.uid,
            amountToRedeem: referralWalletDiscount,
            bookingId: bookingId,
          );
        } catch (e) {
        }
      }
      
      // Mark all vouchers as used
      if (appliedVouchers != null) {
        final voucherService = VoucherService();
        for (final v in appliedVouchers) {
          try {
            if (v.voucher?['isFirstRideDiscount'] == true) {
              await voucherService.useFirstRideDiscount();
            } else if (v.voucherId != null) {
              await voucherService.useVoucher(v.voucherId!);
            }
          } catch (_) {}
        }
        // Refresh selected vouchers so next booking has updated eligibility
        _loadSelectedVouchers();
      }

      // Wait 3 seconds for animation then close it
      await Future.delayed(Duration(seconds: 3));

      // Snapshot coords + State context BEFORE the modal/Lottie pops.
      // The booking modal `context` becomes deactivated after the pop, so
      // any subsequent Navigator.push using it silently no-ops — which
      // showed up as "stays on home screen" after online payments.
      final pickupLocSnap = _pickupLocation;
      final destinationSnap = _destination;
      final pickupLat = _pickupLatLng?.latitude;
      final pickupLng = _pickupLatLng?.longitude;
      final destLat = _destinationLatLng?.latitude;
      final destLng = _destinationLatLng?.longitude;
      final stopsSnap = _stops
          .map((stop) => {
                'latitude': stop.latitude,
                'longitude': stop.longitude,
              })
          .toList();
      final stopAddressesSnap = List<String>.from(_stopAddresses);
      final BuildContext stateCtx = this.context;
      debugPrint(
          '[PAYMENT][ewallet] success snapshot — bookingId=$bookingId orderId=$orderId pLat=$pickupLat pLng=$pickupLng dLat=$destLat dLng=$destLng bookingType=$bookingType inline=$inline');

      Navigator.of(context).pop(); // Close Lottie animation

      // Close booking modal (or clear inline panel)
      if (inline) {
        onClose?.call();
      } else {
        Navigator.pop(context);
      }

      ScaffoldMessenger.of(stateCtx).showSnackBar(
        SnackBar(
          content: Text('Payment successful! Booking confirmed.'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Navigate to booking flow for immediate bookings
      if (bookingType == 'now') {
        if (pickupLat == null ||
            pickupLng == null ||
            destLat == null ||
            destLng == null) {
          // Coords were cleared before we could navigate. The booking is
          // already created on the backend — driver assignment will still
          // proceed via the bookings stream. Just bail out of the push.
          debugPrint(
              '[PAYMENT][ewallet] Skipping BookingFlowScreen push — pickup/destination coords were cleared.');
          return;
        }
        if (!mounted) {
          debugPrint(
              '[PAYMENT][ewallet] Skipping BookingFlowScreen push — State unmounted.');
          return;
        }

        debugPrint(
            '[PAYMENT][ewallet] pushing BookingFlowScreen for $bookingId');
        Navigator.of(stateCtx).push(
          MaterialPageRoute(
            settings: RouteSettings(name: 'booking_flow_$bookingId'),
            builder: (_) => BookingFlowScreen(
              bookingId: bookingId,
              pickupLocation: pickupLocSnap,
              destination: destinationSnap,
              pickupLat: pickupLat,
              pickupLng: pickupLng,
              destLat: destLat,
              destLng: destLng,
              stops: stopsSnap,
              stopAddresses: stopAddressesSnap,
              fare: fare,
              estimatedTime: estimatedTime,
            ),
          ),
        );
      } else {
        // For scheduled bookings, show thank you modal
        if (mounted) {
          debugPrint('[SCHED_DIALOG] ewallet path — showing Booking Confirmed on stateCtx');
          showDialog(
            context: stateCtx,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              contentPadding: EdgeInsets.all(24),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.green[50],
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_circle,
                      color: Colors.green[600],
                      size: 60,
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    'Booking Confirmed!',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Thank you for confirming. We will notify you when your order is booked.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[700],
                    ),
                  ),
                  SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        debugPrint('[SCHED_DIALOG] OK tapped → pop dialog');
                        Navigator.of(context).pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ThemeService.c600,
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'OK',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
      }
    } catch (e) {
      // Close Lottie animation if it's showing
      try { Navigator.of(context).pop(); } catch (_) {}

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error creating booking: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // Show QR Payment Dialog
  Future<void> _showQRPaymentDialog(
    BuildContext context,
    String qrString,
    String orderId,
    double fare,
    FareBreakdown fareBreakdown,
    String bookingType,
    DateTime? scheduledDate,
    TimeOfDay? scheduledTime,
    Function setState,
    {String? notes,
    bool? quietRide,
    String? paymentMethod,
    List<VoucherResult>? appliedVouchers,
    double voucherDiscount = 0.0,
    double? originalFare,
    double pointsDiscount = 0.0,
    double pointsRedeemed = 0.0,
    double referralWalletDiscount = 0.0,
    bool inline = false,
    VoidCallback? onClose,}
  ) async {
    bool paymentVerified = false;
    bool isPolling = true;
    bool pollStarted = false;
    final qrPaymentMethod = (paymentMethod ?? 'qrph').toLowerCase();
    final qrTitle = qrPaymentMethod == 'gcash' ? 'GCash QR Payment' : 'QRPH Payment';
    final qrSubtitle = qrPaymentMethod == 'gcash'
        ? 'Scan with GCash or any QRPh app'
        : 'Scan with any QRPh-capable app';
    final qrIconAsset = qrPaymentMethod == 'gcash'
        ? 'assets/images/gcash.png'
        : 'assets/images/qrph.png';
    
    // Start polling for payment status
    Future<void> pollPaymentStatus(StateSetter setDialogState) async {
      final paymentId = _currentPaymentId;
      if (paymentId == null) return;
      
      int attempts = 0;
      const maxAttempts = 90; // 3 minutes (2s intervals)
      
      while (isPolling && attempts < maxAttempts) {
        await Future.delayed(const Duration(seconds: 2));
        if (!isPolling) break;
        
        try {
          final apiKey = await ApiConfig.getPaymentApiKey();
          // QR payments (QRPH/GCash QR) are charged via Xendit — poll the
          // Xendit QR status endpoint, not the old Maya checkout one.
          final statusUrl =
              '${ApiConfig.XICAR_PAYMENT_URL}/api/payments/qr-payment-status/$paymentId';
          final response = await http.get(
            Uri.parse(statusUrl),
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': apiKey,
            },
          );
          
          if (response.statusCode == 200) {
            final data = jsonDecode(response.body);
            final status = (data['status'] ?? data['paymentStatus'] ?? '')
                .toString()
                .toUpperCase();
            
            if (status == 'SUCCEEDED' ||
                status == 'SUCCESS' ||
                status == 'PAYMENT_SUCCESS' ||
                status == 'PAID' ||
                status == 'COMPLETED' ||
                status == 'CAPTURED' ||
                status == 'AUTHORIZED') {
              isPolling = false;
              paymentVerified = true;
              setDialogState(() {});
                          // Auto-proceed after brief delay
              await Future.delayed(const Duration(milliseconds: 800));
              Navigator.of(context, rootNavigator: true).pop();
              await _handleSuccessfulPayment(
                context,
                orderId,
                fare,
                fareBreakdown,
                bookingType,
                scheduledDate,
                scheduledTime,
                notes: notes,
                quietRide: quietRide,
                chargeId: paymentId,
                paymentMethod: paymentMethod ?? 'qrph',
                appliedVouchers: appliedVouchers,
                voucherDiscount: voucherDiscount,
                originalFare: originalFare,
                pointsDiscount: pointsDiscount,
                pointsRedeemed: pointsRedeemed,
                referralWalletDiscount: referralWalletDiscount,
                inline: inline,
                onClose: onClose,
              );
              return;
            } else if (status == 'FAILED' ||
                status == 'PAYMENT_FAILED' ||
                status == 'EXPIRED' ||
                status == 'PAYMENT_EXPIRED' ||
                status == 'CANCELLED' ||
                status == 'CANCELED' ||
                status == 'VOIDED') {
              isPolling = false;
              setDialogState(() {});
                          return;
            }
          }
        } catch (e) {
          // Continue polling
        }
        attempts++;
      }
    }
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          // Start polling on first build
          if (!paymentVerified && !pollStarted) {
            pollStarted = true;
            Future.microtask(() => pollPaymentStatus(setDialogState));
          }
          
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(24, 24, 16, 0),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: ThemeService.c50,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Image.asset(qrIconAsset, width: 28, height: 28),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                qrTitle,
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                qrSubtitle,
                                style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            isPolling = false;
                            Navigator.of(dialogContext).pop();
                          },
                          icon: Icon(Icons.close_rounded, color: Colors.grey[400]),
                          splashRadius: 20,
                        ),
                      ],
                    ),
                  ),
                  
                  const SizedBox(height: 20),
                  
                  // Amount Card
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [ThemeService.c600, ThemeService.c700],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'Amount to Pay',
                            style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 13),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '₱${fare.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  
                  const SizedBox(height: 20),
                  
                  // QR Code
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: Colors.grey[200]!, width: 1.5),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: paymentVerified
                        ? Column(
                            children: [
                              Icon(Icons.check_circle_rounded, color: Colors.green[500], size: 80),
                              const SizedBox(height: 12),
                              const Text(
                                'Payment Received!',
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.green),
                              ),
                            ],
                          )
                        : QrImageView(
                            data: qrString,
                            version: QrVersions.auto,
                            size: 220.0,
                            backgroundColor: Colors.white,
                            eyeStyle: const QrEyeStyle(
                              eyeShape: QrEyeShape.square,
                              color: Color(0xFF1a1a2e),
                            ),
                            dataModuleStyle: const QrDataModuleStyle(
                              dataModuleShape: QrDataModuleShape.square,
                              color: Color(0xFF1a1a2e),
                            ),
                          ),
                  ),
                  
                  const SizedBox(height: 16),
                  
                  // Status indicator
                  if (!paymentVerified)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(ThemeService.c500),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Waiting for payment...',
                            style: TextStyle(
                              color: Colors.grey[500],
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  
                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Helper method to get card type color
  Color _getCardTypeColor(String cardType) {
    switch (cardType.toLowerCase()) {
      case 'visa':
        return ThemeService.primary;
      case 'mastercard':
        return Colors.red;
      case 'amex':
        return Colors.green;
      case 'discover':
        return Colors.orange;
      case 'jcb':
        return Colors.purple;
      default:
        return Colors.grey;
    }
  }

  // Quick chip builder for additional details dialog
  Widget _buildQuickChip(String label, TextEditingController controller) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          final current = controller.text;
          if (current.isEmpty) {
            controller.text = label;
          } else {
            controller.text = '$current, $label';
          }
          controller.selection = TextSelection.fromPosition(TextPosition(offset: controller.text.length));
        },
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Color(0xFFDFE1E6), width: 1),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 4, offset: Offset(0, 1)),
            ],
          ),
          child: Text(label, style: TextStyle(fontSize: 13, color: Colors.grey[700], fontWeight: FontWeight.w500, letterSpacing: -0.1)),
        ),
      ),
    );
  }

  // Run Maya Vault 3DS: open verificationUrl in a WebView and wait for
  // Maya to redirect to https://xicar.ph/maya/card/{success|failure|cancel}.
  // Then poll the payment until PAYMENT_SUCCESS. Returns one of
  // 'success' | 'failure' | 'cancel'.
  Future<String> _runMayaCard3DS({
    required BuildContext context,
    required String verificationUrl,
    required String paymentId,
  }) async {
    String outcome = 'failure';
    bool sheetClosed = false;
    void closeSheet(String o) {
      if (sheetClosed) return;
      sheetClosed = true;
      outcome = o;
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    }

    bool matchesSuccess(String url) => url.startsWith('https://apixicar.xicar.net/maya/card/success');
    bool matchesFailure(String url) => url.startsWith('https://apixicar.xicar.net/maya/card/failure');
    bool matchesCancel(String url) => url.startsWith('https://apixicar.xicar.net/maya/card/cancel');

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          final url = req.url;
          print('🧾 [3DS nav] $url');
          if (matchesSuccess(url)) {
            closeSheet('success');
            return NavigationDecision.prevent;
          }
          if (matchesFailure(url)) {
            closeSheet('failure');
            return NavigationDecision.prevent;
          }
          if (matchesCancel(url)) {
            closeSheet('cancel');
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onUrlChange: (change) {
          final url = change.url ?? '';
          print('🧾 [3DS urlChange] $url');
          if (matchesSuccess(url)) {
            closeSheet('success');
          } else if (matchesFailure(url)) {
            closeSheet('failure');
          } else if (matchesCancel(url)) {
            closeSheet('cancel');
          }
        },
        onPageFinished: (url) {
          print('🧾 [3DS pageFinished] $url');
          if (matchesSuccess(url)) {
            closeSheet('success');
          } else if (matchesFailure(url)) {
            closeSheet('failure');
          } else if (matchesCancel(url)) {
            closeSheet('cancel');
          }
        },
      ))
      ..loadRequest(Uri.parse(verificationUrl));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      enableDrag: false,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.95,
        minChildSize: 0.95,
        maxChildSize: 0.95,
        builder: (_, __) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    const Icon(Icons.verified_user_rounded, size: 22, color: Colors.black87),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Verify with your bank',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.black87),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.black54),
                      onPressed: () async {
                        // Before cancelling, check Maya for the real
                        // payment status — the user may have actually
                        // completed 3DS and the bank deducted them. If
                        // it's already captured, treat this tap as
                        // success so we don't end up with a paid-but-
                        // cancelled booking.
                        try {
                          final poll = await MayaCardService.pollPayment(paymentId);
                          final st = (poll['status'] ?? '').toString().toUpperCase();
                          final isPaid = poll['isPaid'] == true;
                          print('🧾 [3DS close tap] status=$st isPaid=$isPaid');
                          if (isPaid ||
                              st == 'PAYMENT_SUCCESS' ||
                              st == 'AUTHORIZED' ||
                              st == 'CAPTURED') {
                            outcome = 'success';
                            if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
                            return;
                          }
                        } catch (e) {
                          print('⚠️ [3DS close tap] poll error: $e');
                        }
                        outcome = 'cancel';
                        if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
                      },
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: const Color(0xFFF2F3F7)),
              Expanded(child: WebViewWidget(controller: controller)),
            ],
          ),
        ),
      ),
    );

    print('🧾 [_runMayaCard3DS] webview closed outcome=$outcome — polling paymentId=$paymentId');
    if (outcome != 'success') return outcome;

    // Poll Maya for up to ~30s until PAYMENT_SUCCESS / isPaid=true.
    for (var i = 0; i < 10; i++) {
      try {
        final poll = await MayaCardService.pollPayment(paymentId);
        final st = (poll['status'] ?? '').toString().toUpperCase();
        final isPaid = poll['isPaid'] == true;
        print('🧾 [_runMayaCard3DS] poll #$i status=$st isPaid=$isPaid');
        if (isPaid || st == 'PAYMENT_SUCCESS' || st == 'AUTHORIZED' || st == 'CAPTURED') {
          return 'success';
        }
        if (st == 'PAYMENT_FAILED' || st == 'FAILED' || st == 'VOIDED' || st == 'EXPIRED') {
          return 'failure';
        }
      } catch (e) {
        print('⚠️ [_runMayaCard3DS] poll error: $e');
      }
      await Future.delayed(const Duration(seconds: 3));
    }
    // Timed out — treat as success since Maya already redirected to
    // success URL; webhook will reconcile.
    return 'success';
  }

  // Helper method to get display label for payment method
  String _getPaymentMethodLabel(String method, List<Map<String, dynamic>> savedCards, {Map<String, String>? mayaLinkedMasks}) {
    // Linked Maya wallets encode the linkId in the method string:
    //   `maya_linked_<linkId>`.
    if (method.startsWith('maya_linked_')) {
      final linkId = method.substring('maya_linked_'.length);
      final masked = (mayaLinkedMasks?[linkId] ?? '').trim();
      return masked.isNotEmpty ? masked : 'Maya Wallet (Linked)';
    }
    if (method.startsWith('maya_card_')) {
      final cardTokenId = method.substring('maya_card_'.length);
      final cards = MayaCardService.cachedCards();
      for (final c in cards) {
        if ((c['cardTokenId'] ?? '').toString() == cardTokenId) {
          final scheme = (c['scheme'] ?? 'CARD').toString().toUpperCase();
          final last4 = (c['last4'] ?? '').toString();
          if (last4.isNotEmpty) return '$scheme •••• $last4';
          final masked = (c['maskedPan'] ?? '').toString();
          if (masked.isNotEmpty) return masked;
          return scheme;
        }
      }
      return 'Saved Card';
    }
    switch (method) {
      case 'wallet':
        return 'Xicar Wallet';
      case 'cash':
        return 'Cash';
      case 'maya':
        return 'Maya';
      case 'maya_linked':
        // Legacy single-wallet selection — show the first mask we have.
        if (mayaLinkedMasks != null && mayaLinkedMasks.isNotEmpty) {
          final m = mayaLinkedMasks.values.first.trim();
          if (m.isNotEmpty) return m;
        }
        return 'Maya Wallet (Linked)';
      case 'gcash':
        return 'GCash';
      case 'qrph':
        return 'QRPH';
      case 'card':
        return 'Credit / Debit Card';
      case 'online':
        return 'Credit / Debit Card';
      default:
        if (method.startsWith('linked_')) {
          return 'Linked E-Wallet';
        }
        if (method.startsWith('card_')) {
          final cardId = method.replaceFirst('card_', '');
          final card = savedCards.where((c) => c['id'] == cardId).firstOrNull;
          if (card != null) {
            final cardNumber = card['cardNumber'] ?? '';
            final cardType = card['cardType'] ?? 'Card';
            final last4 = cardNumber.length >= 4
                ? cardNumber.substring(cardNumber.length - 4)
                : cardNumber;
            return '$cardType •••• $last4';
          }
        }
        return 'Select Payment';
    }
  }
}


// Orders screen - shows booking history with filters and status indicators
class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Simply show the BookingHistoryScreen without AppBar (since it's in a tab)
    return const BookingHistoryScreen();
  }
}

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late TabController _tabController;
  final PaymentService _paymentService = PaymentService();
  double _walletBalance = 0.0;
  bool _isLoadingBalance = true;
  StreamSubscription? _balanceSubscription;
  double _unpaidCancellationFees = 0.0;
  bool _isLoadingFees = true;
  StreamSubscription? _feesSubscription;
  List<Map<String, dynamic>> _transactions = [];
  bool _isLoadingTransactions = true;
  StreamSubscription? _transactionsSubscription;
  
  // 🎯 REBATE POINTS
  double _rewardPoints = 0.0;
  List<Map<String, dynamic>> _pointsHistory = [];
  bool _isLoadingPointsHistory = true;
  StreamSubscription? _pointsHistorySubscription;

  // 🎁 REFERRAL WALLET
  double _referralWalletBalance = 0.0;
  List<Map<String, dynamic>> _referralHistory = [];
  bool _isLoadingReferralHistory = true;

  // � GIFT CARD (locked sub-balance of the Xicar wallet — ride-only, non-withdrawable)
  double _giftBalance = 0.0;
  StreamSubscription? _giftBalanceSubscription;

  // �🎠 Wallet carousel
  int _currentWalletPage = 0;
  final PageController _walletPageController = PageController(viewportFraction: 0.92);

  @override
  bool get wantKeepAlive => true; // Keep wallet state alive when switching tabs

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _setupRealtimeBalance();
    _setupRealtimeCancellationFees();
    _loadTransactions();
    _loadPointsHistory();
    _loadReferralHistory();
    _setupRealtimeGiftBalance();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _balanceSubscription?.cancel();
    _feesSubscription?.cancel();
    _transactionsSubscription?.cancel();
    _pointsHistorySubscription?.cancel();
    _giftBalanceSubscription?.cancel();
    _walletPageController.dispose();
    super.dispose();
  }

  // Stream the user's locked gift balance (sub-balance of the Xicar wallet)
  void _setupRealtimeGiftBalance() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    _giftBalanceSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen((snap) {
      final data = snap.data();
      final gift = (data?['giftBalance'] ?? 0.0).toDouble();
      final wallet = (data?['walletBalance'] ?? 0.0).toDouble();

      // Self-heal: gift credit is a LOCKED SUBSET of the wallet, so it can
      // never exceed walletBalance. If earlier data corruption pushed it
      // higher, clamp it back down so a phantom gift lock can't permanently
      // block withdrawals. Writes once; the corrected snapshot (gift == wallet)
      // then flows through normally without re-triggering.
      if (wallet > 0 && gift > wallet + 0.01) {
        FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .update({'giftBalance': wallet}).catchError((_) {});
        return;
      }

      if (mounted && gift != _giftBalance) {
        setState(() => _giftBalance = gift);
      }
    });
  }

  // Load referral wallet history
  void _loadReferralHistory() async {
    try {
      final walletService = ReferralWalletService();
      final history = await walletService.getWalletHistory(limit: 20);
      if (mounted) {
        setState(() {
          _referralHistory = history;
          _isLoadingReferralHistory = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingReferralHistory = false);
    }
  }

  // Real-time points history listener
  void _loadPointsHistory() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    _pointsHistorySubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('pointsHistory')
        .orderBy('timestamp', descending: true)
        .limit(50)
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final history = snapshot.docs.map((doc) {
        final data = doc.data();
        return {'id': doc.id, ...data};
      }).toList();
      setState(() {
        _pointsHistory = history;
        _isLoadingPointsHistory = false;
      });
    }, onError: (e) {
      if (mounted) setState(() => _isLoadingPointsHistory = false);
    });
  }

  /// Show full points history in a bottom sheet
  void _showAllPointsHistory() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          builder: (context, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                children: [
                  // Handle bar
                  Container(
                    margin: const EdgeInsets.only(top: 12, bottom: 8),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey[400],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  // Header
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      children: [
                        Icon(Icons.history, color: ThemeService.c700, size: 24),
                        const SizedBox(width: 10),
                        Text(
                          'Points History',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${_pointsHistory.length} entries',
                          style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: Colors.grey[300]),
                  // List
                  Expanded(
                    child: _pointsHistory.isEmpty
                        ? Center(
                            child: Text(
                              'No points history yet',
                              style: TextStyle(color: Colors.grey[500], fontSize: 15),
                            ),
                          )
                        : ListView.builder(
                            controller: scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: _pointsHistory.length,
                            itemBuilder: (context, index) {
                              final entry = _pointsHistory[index];
                              final type = entry['type'] ?? 'earned';
                              final points = (entry['points'] ?? 0).toDouble();
                              final desc = entry['description'] ?? '';
                              final isEarned = type == 'earned';
                              final isRefunded = type == 'refunded';
                              final isPositive = isEarned || isRefunded;

                              // Parse timestamp
                              String dateStr = '';
                              final ts = entry['timestamp'];
                              if (ts is Timestamp) {
                                final d = ts.toDate();
                                dateStr = '${d.month}/${d.day}/${d.year}';
                              } else if (ts is String) {
                                try {
                                  final d = DateTime.parse(ts);
                                  dateStr = '${d.month}/${d.day}/${d.year}';
                                } catch (_) {}
                              }

                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.grey[200]!),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: isRefunded
                                            ? Colors.blue.withOpacity(0.1)
                                            : isEarned
                                                ? Colors.orange.withOpacity(0.1)
                                                : ThemeService.primary.withOpacity(0.1),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        isRefunded ? Icons.replay_rounded : isEarned ? Icons.stars_rounded : Icons.redeem,
                                        color: isRefunded ? Colors.blue : isEarned ? Colors.orange : ThemeService.primary,
                                        size: 22,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            desc,
                                            style: TextStyle(fontSize: 14, color: Colors.grey[800]),
                                          ),
                                          if (dateStr.isNotEmpty) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              dateStr,
                                              style: TextStyle(fontSize: 12, color: Colors.grey[400]),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${isPositive ? "+" : ""}${points % 1 == 0 ? points.toInt() : points.toStringAsFixed(1)} pts',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: isRefunded ? Colors.blue[700] : isEarned ? Colors.orange[700] : ThemeService.c700,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _setupRealtimeBalance() {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      // Listen to real-time balance updates
      _balanceSubscription = FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .snapshots()
          .listen((snapshot) {
        if (snapshot.exists && mounted) {
          final data = snapshot.data();
          setState(() {
            _walletBalance = (data?['walletBalance'] ?? 0.0).toDouble();
            _rewardPoints = (data?['rewardPoints'] ?? 0.0).toDouble();
            _referralWalletBalance = (data?['referralWalletBalance'] ?? 0.0).toDouble();
            _isLoadingBalance = false;
          });
        }
      }, onError: (error) {
        if (mounted) {
          setState(() {
            _isLoadingBalance = false;
          });
        }
      });
    }
  }

  void _setupRealtimeCancellationFees() async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;

    // Admin-controlled: skip if cancellation fees are globally disabled.
    try {
      final fareSnap = await FirebaseFirestore.instance
          .collection('FareSettings')
          .doc('Fare_Settings')
          .get();
      final enabled = fareSnap.data()?['cancellationFeeEnabled'];
      if (enabled != true) {
        if (mounted) {
          setState(() {
            _unpaidCancellationFees = 0.0;
            _isLoadingFees = false;
          });
        }
        return;
      }
    } catch (_) {/* fall through */}

    {
      _feesSubscription = FirebaseFirestore.instance
          .collection('CancellationFees')
          .doc(currentUser.uid)
          .snapshots()
          .listen((snapshot) {
        if (snapshot.exists && mounted) {
          final data = snapshot.data();
          setState(() {
            _unpaidCancellationFees = (data?['totalAmount'] ?? 0.0).toDouble();
            _isLoadingFees = false;
          });
        } else if (mounted) {
          setState(() {
            _unpaidCancellationFees = 0.0;
            _isLoadingFees = false;
          });
        }
      }, onError: (error) {
        if (mounted) {
          setState(() {
            _isLoadingFees = false;
          });
        }
      });
    }
  }

  Future<void> _payCancellationFee() async {
    if (_unpaidCancellationFees <= 0) return;
    
    if (_walletBalance < _unpaidCancellationFees) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Insufficient wallet balance'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;
      
      // Show confirmation dialog
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Pay Cancellation Fee'),
          content: Text('Pay ₱${_unpaidCancellationFees.toStringAsFixed(2)} from your wallet?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Pay Now'),
            ),
          ],
        ),
      );
      
      if (confirm != true) return;
      
      // Capture amount before payment (Firestore listener resets _unpaidCancellationFees to 0 after success)
      final paidAmount = _unpaidCancellationFees;
      
      // Show smooth loading overlay
      showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black54,
        builder: (context) => WillPopScope(
          onWillPop: () async => false,
          child: Center(
            child: Container(
              padding: EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 20,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF1E40AF)),
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    'Processing Payment...',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[800],
                      decoration: TextDecoration.none,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Please wait while we process your payment',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey[500],
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      
      // Pay via secure Cloud Function
      final functions = FirebaseFunctions.instanceFor(region: 'asia-southeast1');
      final result = await functions.httpsCallable('payCancellationFee').call({});
      
      // Dismiss loading overlay
      if (mounted) Navigator.pop(context);
      
      final data = result.data as Map<String, dynamic>;
      
      if (data['success'] == true) {
        // Reload transactions
        _loadTransactions();
        
        // Show success dialog
        if (mounted) {
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (context) => Dialog(
              backgroundColor: Colors.transparent,
              child: Container(
                padding: EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Colors.green[50],
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.check_circle, color: Colors.green[600], size: 40),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Payment Successful!',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.grey[800]),
                    ),
                    SizedBox(height: 8),
                    Text(
                      '₱${paidAmount.toStringAsFixed(2)} has been deducted from your wallet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                    ),
                    SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF1E40AF),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          elevation: 0,
                        ),
                        child: Text('Done', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
      }
    } catch (e) {
      // Dismiss loading overlay if still showing
      if (mounted) Navigator.pop(context);
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to process payment'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _loadTransactions() {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;

    _transactionsSubscription?.cancel();
    _transactionsSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(currentUser.uid)
        .collection('transactions')
        .orderBy('timestamp', descending: true)
        .limit(10)
        .snapshots(includeMetadataChanges: true)
        .listen((snapshot) {
      if (!mounted) return;
      setState(() {
        _transactions = snapshot.docs.map((doc) {
          final data = doc.data();
          return {'id': doc.id, ...data};
        }).toList();
        _isLoadingTransactions = false;
      });
    }, onError: (e) {
      if (mounted) setState(() => _isLoadingTransactions = false);
    });
  }

  Future<void> _loadWalletBalance() async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        final balance = await _paymentService.getWalletBalance(currentUser.uid);
        if (mounted) {
          setState(() {
            _walletBalance = balance;
            _isLoadingBalance = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingBalance = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Required for AutomaticKeepAliveClientMixin
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 🎠 Wallet carousel hero (Main / Rebates / Referral)
            _buildWalletCarouselHero(),

            // Content area
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // (Rebate Points & Referral Wallet now live inside the carousel hero above)

                  // Referral Wallet History
                  if (_referralHistory.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text(
                      'Referral History',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey[900],
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...(_referralHistory.take(3).map((entry) {
                      final type = entry['type'] ?? 'credit';
                      final amount = (entry['amount'] ?? 0).toDouble();
                      final desc = entry['description'] ?? '';
                      final isCredit = type == 'credit' || type == 'refund';
                      final timestamp = entry['timestamp'];
                      String dateStr = '';
                      if (timestamp is Timestamp) {
                        final dt = timestamp.toDate();
                        dateStr = '${dt.month}/${dt.day}/${dt.year}';
                      }
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey[100]!, width: 1),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: isCredit ? const Color(0xFFF3E5F5) : const Color(0xFFFFEBEE),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                isCredit ? Icons.add_rounded : Icons.remove_rounded,
                                color: isCredit ? Colors.purple[600] : Colors.red[600],
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    desc.isNotEmpty ? desc : (isCredit ? 'Referral reward' : 'Used on ride'),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.grey[900],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (dateStr.isNotEmpty)
                                    Text(
                                      dateStr,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey[400],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Text(
                              '${isCredit ? '+' : '-'}₱${amount.abs().toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: isCredit ? Colors.purple[700] : Colors.red[700],
                              ),
                            ),
                          ],
                        ),
                      );
                    })),
                  ],

                  // Points History
                  if (_pointsHistory.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Points History',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Colors.grey[900],
                            letterSpacing: -0.3,
                          ),
                        ),
                        GestureDetector(
                          onTap: _showAllPointsHistory,
                          child: Text(
                            'See All',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1565C0),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...(_pointsHistory.take(3).map((entry) {
                      final type = entry['type'] ?? 'earned';
                      final points = (entry['points'] ?? 0).toDouble();
                      final desc = entry['description'] ?? '';
                      final isEarned = type == 'earned';
                      final isRefunded = type == 'refunded';
                      final isPositive = isEarned || isRefunded;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey[100]!),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: isRefunded ? const Color(0xFFE3F2FD) : isEarned ? const Color(0xFFFFF3E0) : const Color(0xFFE8F5E9),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                isRefunded ? Icons.replay_rounded : isEarned ? Icons.stars_rounded : Icons.redeem,
                                color: isRefunded ? Colors.blue : isEarned ? const Color(0xFFFFA726) : ThemeService.primary,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                desc,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.grey[700]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${isPositive ? "+" : ""}${points % 1 == 0 ? points.toInt() : points.toStringAsFixed(1)} pts',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: isRefunded ? Colors.blue[700] : isEarned ? const Color(0xFFF57C00) : ThemeService.c700,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList()),
                  ],

                  // Unpaid Cancellation Fees Card
                  if (!_isLoadingFees && _unpaidCancellationFees > 0) ...[
                    const SizedBox(height: 20),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFFFCDD2), width: 1),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.red.withOpacity(0.06),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF3E0),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(Icons.warning_amber_rounded, color: Color(0xFFFF6D00), size: 22),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Unpaid Cancellation Fees',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.grey[900],
                                      ),
                                    ),
                                    Text(
                                      'Please settle to continue booking',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey[400],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '₱${_unpaidCancellationFees.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFFFF6D00),
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: ElevatedButton(
                              onPressed: _payCancellationFee,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFFF6D00),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Pay from Wallet',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  
                  // Recent Transactions
                  const SizedBox(height: 28),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Recent Transactions',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey[900],
                          letterSpacing: -0.3,
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          Navigator.push(context, MaterialPageRoute(
                            builder: (context) => AllTransactionsScreen(),
                          ));
                        },
                        child: Text(
                          'See All',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1565C0),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  
                  // Transactions list
                  _isLoadingTransactions
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                valueColor: AlwaysStoppedAnimation<Color>(const Color(0xFF1565C0)),
                              ),
                            ),
                          ),
                        )
                      : _transactions.isEmpty
                          ? Container(
                              padding: const EdgeInsets.symmetric(vertical: 48),
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: Colors.grey[100]!),
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    width: 56,
                                    height: 56,
                                    decoration: BoxDecoration(
                                      color: Colors.grey[50],
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Icon(
                                      Icons.receipt_long_rounded,
                                      size: 28,
                                      color: Colors.grey[300],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    'No transactions yet',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.grey[500],
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Your wallet activity will show up here',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.grey[400],
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: Colors.grey[100]!),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.03),
                                    blurRadius: 12,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: ListView.separated(
                                shrinkWrap: true,
                                padding: EdgeInsets.zero,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _transactions.length,
                                separatorBuilder: (context, index) => Divider(
                                  height: 1,
                                  color: Colors.grey[100],
                                  indent: 68,
                                ),
                                itemBuilder: (context, index) {
                                  final transaction = _transactions[index];
                                  final type = transaction['type'] ?? 'unknown';
                                  final amount = (transaction['amount'] ?? 0.0).toDouble();
                                  final timestamp = transaction['timestamp'] as Timestamp?;
                                  final description = transaction['description'] ?? 'Transaction';
                                  
                                  final isCredit = type == 'topup' || type == 'credit' || type == 'refund';
                                  final color = isCredit ? const Color(0xFF10B981) : const Color(0xFFEF4444);
                                  final bgColor = isCredit ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2);
                                  final icon = isCredit ? Icons.south_west_rounded : Icons.north_east_rounded;
                                  final sign = isCredit ? '+' : '-';
                                  final displayAmount = amount.abs();
                                  
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: bgColor,
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          child: Icon(icon, color: color, size: 18),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                description,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.grey[900],
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              if (timestamp != null) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  _formatTimestamp(timestamp),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: Colors.grey[400],
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        Text(
                                          '$sign₱${displayAmount.toStringAsFixed(2)}',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: color,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ────────────────────────────────────────────────────────────────────────
  // 🎠 Wallet carousel hero
  // ────────────────────────────────────────────────────────────────────────

  static const List<List<Color>> _walletGradients = [
    [Color(0xFF1565C0), Color(0xFF0D47A1)], // Main wallet — blue
    [Color(0xFFFB8C00), Color(0xFFE65100)], // Rebates — orange
    [Color(0xFF8E24AA), Color(0xFF4A148C)], // Referral — purple
  ];

  Widget _buildWalletCarouselHero() {
    final activeGradient = _walletGradients[_currentWalletPage];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: activeGradient,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'My Wallet',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.swipe_rounded,
                              size: 14, color: Colors.white.withOpacity(0.9)),
                          const SizedBox(width: 6),
                          Text(
                            'Swipe',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.9),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // ── Carousel ──────────────────────────────────────────────
              SizedBox(
                height: 210,
                child: PageView.builder(
                  controller: _walletPageController,
                  itemCount: 3,
                  onPageChanged: (index) =>
                      setState(() => _currentWalletPage = index),
                  itemBuilder: (context, index) {
                    return AnimatedBuilder(
                      animation: _walletPageController,
                      builder: (context, child) {
                        double value = 1.0;
                        if (_walletPageController.position.haveDimensions) {
                          value = (_walletPageController.page ?? 0) - index;
                          value = (1 - (value.abs() * 0.12)).clamp(0.88, 1.0);
                        }
                        return Center(
                          child: Transform.scale(
                            scale: value,
                            child: child,
                          ),
                        );
                      },
                      child: _buildWalletCard(index),
                    );
                  },
                ),
              ),

              const SizedBox(height: 16),

              // ── Page indicator dots ───────────────────────────────────
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(3, (i) {
                    final active = i == _currentWalletPage;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: active ? 24 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: active
                            ? Colors.white
                            : Colors.white.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    );
                  }),
                ),
              ),

              const SizedBox(height: 20),

              // ── Contextual action row ─────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _buildWalletActionRow(),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWalletCard(int index) {
    switch (index) {
      case 0:
        return _walletCardShell(
          icon: Icons.account_balance_wallet_rounded,
          label: 'Xicar Wallet',
          subtitle: 'Available Balance',
          valueWidget: _isLoadingBalance
              ? const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2.5),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '₱${_walletBalance.toStringAsFixed(2)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.5,
                        height: 1.1,
                      ),
                    ),
                    if (_giftBalance > 0) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(Icons.card_giftcard_rounded,
                              color: Colors.white.withOpacity(0.9), size: 14),
                          const SizedBox(width: 6),
                          Text(
                            'Gift Wallet  ₱${_giftBalance.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.92),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () {
                              showDialog(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  title: Row(
                                    children: const [
                                      Icon(Icons.card_giftcard_rounded,
                                          color: Color(0xFF10B981)),
                                      SizedBox(width: 8),
                                      Text('Gift Wallet'),
                                    ],
                                  ),
                                  content: const Text(
                                    'Your Gift Wallet balance can be used to pay for rides, but it cannot be withdrawn as cash.',
                                    style: TextStyle(fontSize: 14, height: 1.4),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.of(ctx).pop(),
                                      child: const Text('Got it'),
                                    ),
                                  ],
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              child: Icon(
                                Icons.help_outline_rounded,
                                color: Colors.white.withOpacity(0.85),
                                size: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
          footer: 'Top up, withdraw, and pay for rides',
        );
      case 1:
        return _walletCardShell(
          icon: Icons.stars_rounded,
          label: 'Rebate Points',
          subtitle: 'Earn 1 pt per km traveled',
          valueWidget: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${_rewardPoints.toInt()}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.5,
                  height: 1.1,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'pts',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.85),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          footer:
              '≈ ₱${RebatePointsService.pointsToPesos(_rewardPoints).toStringAsFixed(2)} • Use at checkout',
        );
      case 2:
      default:
        return _walletCardShell(
          icon: Icons.card_giftcard_rounded,
          label: 'Referral Wallet',
          subtitle: 'Earned from referrals',
          valueWidget: Text(
            '₱${_referralWalletBalance.toStringAsFixed(2)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.5,
              height: 1.1,
            ),
          ),
          footer: _referralWalletBalance > 0
              ? 'Apply at checkout — toggle on when booking'
              : 'Invite friends to start earning',
        );
    }
  }

  Widget _walletCardShell({
    required IconData icon,
    required String label,
    required String subtitle,
    required Widget valueWidget,
    required String footer,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.18), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.22),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.75),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          valueWidget,
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 13, color: Colors.white.withOpacity(0.85)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    footer,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.92),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWalletActionRow() {
    switch (_currentWalletPage) {
      case 0:
        final maxWithdrawable =
            GiftCardService.maxWithdrawable(_walletBalance, _giftBalance);
        return Row(
          children: [
            Expanded(
              child: _buildWalletActionButton(
                icon: Icons.add_rounded,
                label: 'Top Up',
                filled: true,
                onTap: () async {
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const TopUpScreen(),
                    ),
                  );
                  if (result == true) _loadTransactions();
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildWalletActionButton(
                icon: Icons.arrow_upward_rounded,
                label: 'Withdraw',
                filled: false,
                onTap: () async {
                  // Block withdrawal when nothing is withdrawable (gift-only).
                  if (maxWithdrawable <= 0 && _giftBalance > 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Your remaining balance is gift credit — ride-only and cannot be withdrawn.',
                        ),
                        duration: Duration(seconds: 3),
                      ),
                    );
                    return;
                  }
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => WithdrawalRequestScreen(
                        walletBalance: maxWithdrawable,
                      ),
                    ),
                  );
                  if (result == true) _loadTransactions();
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildWalletActionButton(
                icon: Icons.history_rounded,
                label: 'History',
                filled: false,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const WithdrawalHistoryScreen(),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      case 1:
        return const SizedBox.shrink();
      case 2:
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildWalletActionButton({
    required IconData icon,
    required String label,
    required bool filled,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: filled ? Colors.white : Colors.white.withOpacity(0.12),
          borderRadius: BorderRadius.circular(14),
          border: filled ? null : Border.all(color: Colors.white.withOpacity(0.25)),
        ),
        child: Column(
          children: [
            Icon(icon, color: filled ? const Color(0xFF1565C0) : Colors.white, size: 22),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: filled ? const Color(0xFF1565C0) : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  String _formatTimestamp(Timestamp timestamp) {
    final date = timestamp.toDate();
    final now = DateTime.now();
    final difference = now.difference(date);
    
    if (difference.inDays == 0) {
      return 'Today, ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } else if (difference.inDays == 1) {
      return 'Yesterday';
    } else if (difference.inDays < 7) {
      return '${difference.inDays} days ago';
    } else {
      return '${date.day}/${date.month}/${date.year}';
    }
  }

  // 🎯 Helper for points info items
  Widget _buildPointsInfoItem(String top, String bottom) {
    return Column(
      children: [
        Text(top, style: TextStyle(color: const Color(0xFFE65100), fontSize: 13, fontWeight: FontWeight.bold)),
        SizedBox(height: 2),
        Text(bottom, style: TextStyle(color: const Color(0xFFFF9800), fontSize: 11)),
      ],
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with AutomaticKeepAliveClientMixin {
  final AuthService _authService = AuthService();
  Map<String, dynamic>? _userData;
  bool _isLoading = true;

  @override
  bool get wantKeepAlive => true; // Keep settings state alive when switching tabs

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
    });

    // Get cached data (won't reload from Firestore unless forced)
    final data = await _authService.getUserData(forceRefresh: forceRefresh);
    
    setState(() {
      _userData = data;
      _isLoading = false;
    });
  }

  // Method to refresh data manually
  Future<void> _refreshUserData() async {
    await _loadUserData(forceRefresh: true);
  }

  Future<void> _handleLogout() async {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('Logout'),
          content: Text('Are you sure you want to logout?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await _authService.signOut();
                if (mounted) {
                  Navigator.of(context).pushNamedAndRemoveUntil(
                    '/auth',
                    (route) => false,
                  );
                }
              },
              child: Text('Logout', style: TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Required for AutomaticKeepAliveClientMixin
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Account'),
        backgroundColor: ThemeService.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        actions: [
          // Refresh button
          IconButton(
            icon: Icon(Icons.refresh),
            onPressed: _refreshUserData,
            tooltip: 'Refresh',
          ),
        ],
      ),
      backgroundColor: const Color(0xFFF7F8FA),
      body: _isLoading
          ? Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Profile Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.06),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        // Profile Picture
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [ThemeService.c400, ThemeService.c600],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: ThemeService.c600.withOpacity(0.3),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(2.5),
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: _userData?['profileImageUrl'] != null
                                    ? ClipOval(
                                        child: CachedNetworkImage(
                                          imageUrl: _userData!['profileImageUrl'],
                                          fit: BoxFit.cover,
                                          placeholder: (context, url) =>
                                              CircularProgressIndicator(strokeWidth: 2),
                                          errorWidget: (context, url, error) => Icon(
                                            Icons.person,
                                            size: 32,
                                            color: Colors.grey[400],
                                          ),
                                        ),
                                      )
                                    : Icon(
                                        Icons.person,
                                        size: 32,
                                        color: Colors.grey[400],
                                      ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _userData?['fullName'] ?? 'User',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1A1D26),
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(Icons.phone_outlined, size: 13, color: Colors.grey[500]),
                                  const SizedBox(width: 4),
                                  Text(
                                    _userData?['phoneNumber'] ?? 'No phone',
                                    style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Icon(Icons.email_outlined, size: 13, color: Colors.grey[500]),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      _userData?['email'] ?? 'No email',
                                      style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              if (_userData?['rating'] != null && _userData!['rating'] > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.amber[50],
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: Colors.amber[200]!),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.star_rounded, size: 14, color: Colors.amber[700]),
                                        const SizedBox(width: 3),
                                        Text(
                                          _userData!['rating'].toStringAsFixed(1),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.amber[800],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: ThemeService.c50,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: IconButton(
                            icon: Icon(Icons.edit_outlined, color: ThemeService.c600, size: 20),
                            onPressed: () async {
                              if (_userData != null) {
                                final result = await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => EditProfileScreen(userData: _userData!),
                                  ),
                                );
                                if (result == true) await _refreshUserData();
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  
            const SizedBox(height: 4),

            // Referral Section
            _buildSettingsGroup([
              _buildModernSettingsItem('Invite Friends', Icons.card_giftcard_rounded, Colors.orange),
            ]),
            
            const SizedBox(height: 24),
            
            // General Section
            _buildSectionHeader('General', Icons.grid_view_rounded),
            const SizedBox(height: 10),
            
            _buildSettingsGroup([
              _buildModernSettingsItem('Safety', Icons.shield_rounded, Color(0xFF0D47A1)),
              _buildModernSettingsItem('Theme', Icons.palette_outlined, Colors.purple),
            ]),
            
            const SizedBox(height: 24),
            
            // Support Section
            _buildSectionHeader('Support', Icons.headset_mic_outlined),
            const SizedBox(height: 10),
            
            _buildSettingsGroup([
              _buildModernSettingsItem('Contact Us', Icons.chat_bubble_outline_rounded, Colors.teal),
              _buildModernSettingsItem('About us', Icons.info_outline_rounded, Colors.blue),
              _buildModernSettingsItem('Privacy Policy', Icons.shield_outlined, Colors.green),
              _buildModernSettingsItem('Term of Service', Icons.description_outlined, Colors.orange),
            ]),
            
            const SizedBox(height: 24),
            
            // Account Section
            _buildSectionHeader('Account', Icons.settings_outlined),
            const SizedBox(height: 10),
            
            _buildSettingsGroup([
              _buildModernSettingsItem('Update Password', Icons.lock_outline_rounded, Colors.blueGrey),
              _buildModernSettingsItem('Email Verification', Icons.mark_email_read_outlined, Colors.cyan,
                showRedDot: !(FirebaseAuth.instance.currentUser?.emailVerified ?? false)),
              _buildModernSettingsItem('Delete Account', Icons.delete_outline_rounded, Colors.red, isDeleteAccount: true),
            ]),
            
            const SizedBox(height: 12),
            
            // Logout Button
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  onTap: _handleLogout,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.logout_rounded, size: 20, color: Colors.red[400]),
                        const SizedBox(width: 8),
                        Text(
                          'Log Out',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.red[400],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            
            const SizedBox(height: 24),
            
            // App Version
            Center(
              child: Text(
                'Version v1.0.0.1',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[400],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.grey[600]),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Colors.grey[700],
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }

  Widget _buildSettingsGroup(List<Widget> items) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            items[i],
            if (i < items.length - 1)
              Divider(height: 1, color: Colors.grey[100], indent: 60, endIndent: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildModernSettingsItem(
    String title, IconData leadingIcon, Color iconColor,
    {bool isDeleteAccount = false, bool comingSoon = false, bool disabled = false, bool showRedDot = false}
  ) {
    return Opacity(
      opacity: disabled ? 0.5 : 1.0,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: (comingSoon || disabled)
              ? () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('This feature is coming soon!'),
                      backgroundColor: ThemeService.c600,
                      behavior: SnackBarBehavior.floating,
                      duration: Duration(seconds: 2),
                    ),
                  );
                }
              : (isDeleteAccount
                  ? () => _navigateToDeleteAccount()
                  : () => _navigateToPage(title)),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: iconColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(leadingIcon, size: 20, color: iconColor),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: isDeleteAccount ? Colors.red[600] : Color(0xFF2D3142),
                    ),
                  ),
                ),
                if (comingSoon)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: ThemeService.c50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Soon',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: ThemeService.c700),
                    ),
                  )
                else if (showRedDot)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                  ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, size: 20, color: Colors.grey[300]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _navigateToDeleteAccount() {
    if (_userData != null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => DeleteAccountScreen(userData: _userData!),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to load user data. Please try again.'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _navigateToVouchersPage() async {
    // Load currently selected vouchers from SharedPreferences
    List<VoucherResult> currentlySelected = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedJson = prefs.getString('selected_vouchers');
      if (savedJson != null && savedJson.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(savedJson);
        for (final item in decoded) {
          final map = item as Map<String, dynamic>;
          currentlySelected.add(VoucherResult.valid(
            voucherId: map['voucherId'] as String? ?? '',
            title: map['title'] as String? ?? 'Voucher',
            discountType: map['discountType'] as String? ?? 'percentage',
            discountValue: (map['discountValue'] as num?)?.toDouble() ?? 0,
            discountAmount: 0,
            message: 'Loaded',
            voucher: map['voucher'] != null ? Map<String, dynamic>.from(map['voucher'] as Map) : {},
            maximumDiscount: (map['maximumDiscount'] as num?)?.toDouble(),
            minimumAmount: (map['minimumAmount'] as num?)?.toDouble(),
          ));
        }
      }
    } catch (e) {
    }

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => VouchersScreen(
          currentlySelected: currentlySelected,
        ),
      ),
    );
  }

  void _navigateToPage(String title) {
    Widget? page;

    switch (title) {
      case 'Vouchers & Promos':
        _navigateToVouchersPage();
        return;
      case 'Theme':
        page = const ThemeScreen();
        break;
      case 'Safety':
        page = const SafetySettingsScreen();
        break;
      case 'Linked E-Wallets':
        page = const LinkedEWalletsScreen();
        break;
      case 'Contact Us':
        page = const ContactUsScreen();
        break;
      case 'About us':
        page = const AboutUsScreen();
        break;
      case 'Privacy Policy':
        page = const PrivacyPolicyScreen();
        break;
      case 'Term of Service':
        page = const TermsOfServiceScreen();
        break;
      case 'Update Password':
        page = const UpdatePasswordScreen();
        break;
      case 'Email Verification':
        page = EmailVerificationScreen(email: _userData?['email'] ?? '');
        break;
      case 'Invite Friends':
        page = const InviteFriendsScreen();
        break;
    }

    if (page != null) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => page!),
      );
    }
  }
}

class BookingSimulationDialog extends StatefulWidget {
  final String pickupLocation;
  final String destination;

  const BookingSimulationDialog({
    super.key,
    required this.pickupLocation,
    required this.destination,
  });

  @override
  State<BookingSimulationDialog> createState() => _BookingSimulationDialogState();
}

class _BookingSimulationDialogState extends State<BookingSimulationDialog>
    with TickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _progressAnimation;
  
  int _currentStep = 0;
  final List<String> _steps = [
    'Searching for nearby drivers...',
    'Driver found! John is coming...',
    'Driver is on the way',
    'Driver has arrived!',
    'Trip started',
    'Trip completed!',
  ];

  final List<String> _driverInfo = [
    'Driver: John Doe',
    'Car: Toyota Vios - ABC 123',
    'Rating: ⭐ 4.8 (234 trips)',
    'ETA: 3 minutes',
  ];

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(seconds: 3),
      vsync: this,
    );
    _progressAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
    _startSimulation();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _startSimulation() async {
    for (int i = 0; i < _steps.length; i++) {
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) {
        setState(() {
          _currentStep = i;
        });
        _animationController.reset();
        _animationController.forward();
      }
    }
    
    // Show completion and close
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) {
      Navigator.of(context).pop();
      _showTripCompletedDialog();
    }
  }

  void _showTripCompletedDialog() {
    if (!mounted) return;
    
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green, size: 28),
              const SizedBox(width: 12),
              Text('Trip Completed!'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('From: ${widget.pickupLocation}'),
              const SizedBox(height: 8),
              Text('To: ${widget.destination}'),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: ThemeService.c50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Trip Summary:', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text('Distance: 5.2 km'),
                    Text('Duration: 12 minutes'),
                    Text('Fare: ₱85.00'),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Rate Driver'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Done'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Row(
              children: [
                Icon(Icons.local_taxi, color: ThemeService.c600, size: 28),
                const SizedBox(width: 12),
                Text(
                  'Booking Your Ride',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            
            const SizedBox(height: 24),
            
            // Trip Info
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.my_location, color: Colors.green, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.pickupLocation,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.location_on, color: Colors.red, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.destination,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Current Status
            Text(
              _steps[_currentStep],
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: ThemeService.c700,
              ),
              textAlign: TextAlign.center,
            ),
            
            const SizedBox(height: 16),
            
            // Progress Animation
            AnimatedBuilder(
              animation: _progressAnimation,
              builder: (context, child) {
                return LinearProgressIndicator(
                  value: _progressAnimation.value,
                  backgroundColor: Colors.grey[300],
                  valueColor: AlwaysStoppedAnimation<Color>(ThemeService.c600),
                );
              },
            ),
            
            const SizedBox(height: 24),
            
            // Driver Info (show after driver found)
            if (_currentStep >= 1) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ThemeService.c50,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Driver Information',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: ThemeService.c800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._driverInfo.map((info) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        info,
                        style: TextStyle(fontSize: 14, color: ThemeService.c700),
                      ),
                    )),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            
            // Cancel Button (only show in early stages)
            if (_currentStep < 3)
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Booking cancelled'),
                      backgroundColor: Colors.orange,
                    ),
                  );
                },
                child: Text(
                  'Cancel Booking',
                  style: TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Fullscreen Map View Widget
class _FullscreenMapView extends StatefulWidget {
  final LocationData pickupLatLng;
  final LocationData destinationLatLng;
  final List<LocationData> stops;
  final List<String> stopAddresses;
  final String pickupAddress;
  final String destinationAddress;
  final List<LatLng> fullPreviewRoute;
  final List<LatLng> stopRoute;

  const _FullscreenMapView({
    required this.pickupLatLng,
    required this.destinationLatLng,
    required this.stops,
    required this.stopAddresses,
    required this.pickupAddress,
    required this.destinationAddress,
    required this.fullPreviewRoute,
    required this.stopRoute,
  });

  @override
  State<_FullscreenMapView> createState() => _FullscreenMapViewState();
}

class _FullscreenMapViewState extends State<_FullscreenMapView> {
  GoogleMapController? _mapController;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Fullscreen Google Map
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(
                (widget.pickupLatLng.latitude + widget.destinationLatLng.latitude) / 2,
                (widget.pickupLatLng.longitude + widget.destinationLatLng.longitude) / 2,
              ),
              zoom: 12.0,
            ),
            markers: _buildMarkers(),
            polylines: _buildPolylines(),
            onMapCreated: (GoogleMapController controller) {
              _mapController = controller;
              _updateMapBounds();
            },
            myLocationButtonEnabled: true,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            zoomGesturesEnabled: true,
            scrollGesturesEnabled: true,
            rotateGesturesEnabled: true,
            tiltGesturesEnabled: true,
          ),
          
          // Top bar with close button and info
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.6),
                    Colors.transparent,
                  ],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Row(
                    children: [
                      // Close button
                      Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: () => Navigator.pop(context),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: EdgeInsets.all(12),
                            child: Icon(
                              Icons.close,
                              color: Colors.black87,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      
                      // Route info
                      Expanded(
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Your Route Preview',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black87,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                widget.stops.isNotEmpty 
                                  ? '${widget.stops.length} stop${widget.stops.length > 1 ? 's' : ''} added'
                                  : 'Direct route',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          
          // Bottom location info card
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 10,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Pickup
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            margin: EdgeInsets.only(top: 4),
                            decoration: BoxDecoration(
                              color: Colors.green,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.green.withOpacity(0.3),
                                  blurRadius: 4,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pickup',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey[600],
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  widget.pickupAddress,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.black87,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      
                      // Connecting line
                      Padding(
                        padding: EdgeInsets.only(left: 5, top: 8, bottom: 8),
                        child: Container(
                          width: 2,
                          height: 30,
                          color: Colors.grey[300],
                        ),
                      ),
                      
                      // Destination
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            margin: EdgeInsets.only(top: 4),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.red.withOpacity(0.3),
                                  blurRadius: 4,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Destination',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey[600],
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  widget.destinationAddress,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.black87,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      
                      // Stops
                      ...List.generate(widget.stops.length, (index) {
                        return Column(
                          children: [
                            // Connecting line
                            Padding(
                              padding: EdgeInsets.only(left: 5, top: 8, bottom: 8),
                              child: Container(
                                width: 2,
                                height: 30,
                                color: Colors.grey[300],
                              ),
                            ),
                            
                            // Stop
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  margin: EdgeInsets.only(top: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.orange,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 2),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.orange.withOpacity(0.3),
                                        blurRadius: 4,
                                        spreadRadius: 1,
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Stop ${index + 1}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey[600],
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      SizedBox(height: 4),
                                      Text(
                                        index < widget.stopAddresses.length 
                                          ? widget.stopAddresses[index]
                                          : 'Stop ${index + 1}',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.black87,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Set<Marker> _buildMarkers() {
    Set<Marker> markers = {};
    
    // Pickup marker (green)
    markers.add(
      Marker(
        markerId: MarkerId('fullscreen_pickup'),
        position: LatLng(widget.pickupLatLng.latitude, widget.pickupLatLng.longitude),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: InfoWindow(title: 'Pickup', snippet: widget.pickupAddress),
      ),
    );
    
    // Destination marker (red)
    markers.add(
      Marker(
        markerId: MarkerId('fullscreen_destination'),
        position: LatLng(widget.destinationLatLng.latitude, widget.destinationLatLng.longitude),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        infoWindow: InfoWindow(title: 'Destination', snippet: widget.destinationAddress),
      ),
    );
    
    // Stop markers (orange)
    for (int i = 0; i < widget.stops.length; i++) {
      markers.add(
        Marker(
          markerId: MarkerId('fullscreen_stop_$i'),
          position: LatLng(widget.stops[i].latitude, widget.stops[i].longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
          infoWindow: InfoWindow(
            title: 'Stop ${i + 1}',
            snippet: i < widget.stopAddresses.length ? widget.stopAddresses[i] : '',
          ),
        ),
      );
    }
    
    return markers;
  }

  Set<Polyline> _buildPolylines() {
    Set<Polyline> polylines = {};
    
    // Main route (pickup to destination)
    if (widget.fullPreviewRoute.isNotEmpty) {
      polylines.add(
        Polyline(
          polylineId: PolylineId('fullscreen_main_route'),
          points: widget.fullPreviewRoute,
          color: ThemeService.primary,
          width: 5,
        ),
      );
    }
    
    // Stop route (destination to stops)
    if (widget.stopRoute.isNotEmpty) {
      polylines.add(
        Polyline(
          polylineId: PolylineId('fullscreen_stop_route'),
          points: widget.stopRoute,
          color: ThemeService.primary,
          width: 5,
        ),
      );
    }
    
    return polylines;
  }

  Future<void> _updateMapBounds() async {
    if (_mapController == null) return;
    
    try {
      // Calculate bounds including pickup, destination, and all stops
      double minLat = widget.pickupLatLng.latitude < widget.destinationLatLng.latitude
          ? widget.pickupLatLng.latitude
          : widget.destinationLatLng.latitude;
      double maxLat = widget.pickupLatLng.latitude > widget.destinationLatLng.latitude
          ? widget.pickupLatLng.latitude
          : widget.destinationLatLng.latitude;
      double minLng = widget.pickupLatLng.longitude < widget.destinationLatLng.longitude
          ? widget.pickupLatLng.longitude
          : widget.destinationLatLng.longitude;
      double maxLng = widget.pickupLatLng.longitude > widget.destinationLatLng.longitude
          ? widget.pickupLatLng.longitude
          : widget.destinationLatLng.longitude;
      
      // Include all stops in bounds calculation
      for (var stop in widget.stops) {
        if (stop.latitude < minLat) minLat = stop.latitude;
        if (stop.latitude > maxLat) maxLat = stop.latitude;
        if (stop.longitude < minLng) minLng = stop.longitude;
        if (stop.longitude > maxLng) maxLng = stop.longitude;
      }
      
      // Add padding
      final padding = 0.01;
      final bounds = LatLngBounds(
        southwest: LatLng(minLat - padding, minLng - padding),
        northeast: LatLng(maxLat + padding, maxLng + padding),
      );
      
      await _mapController!.animateCamera(
        CameraUpdate.newLatLngBounds(bounds, 80),
      );
    } catch (e) {
    }
  }
}

/// Reusable modern bottom-sheet shell for date/time pickers.
class _ModernPickerSheet extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final VoidCallback onConfirm;
  const _ModernPickerSheet({
    required this.title,
    required this.icon,
    required this.child,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: ThemeService.c50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: ThemeService.c700, size: 18),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Colors.grey[900],
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: Colors.grey[500]),
                    splashRadius: 20,
                  ),
                ],
              ),
            ),
            Divider(color: Colors.grey[200], height: 1),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: child,
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: onConfirm,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ThemeService.c600,
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    'Confirm',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
