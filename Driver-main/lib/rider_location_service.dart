import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:ui';
import 'dart:io' show Platform;
import 'config/api_config.dart';

// 🔥 BACKGROUND SERVICE ENTRY POINT - RUNS IN SEPARATE ISOLATE
@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  
  DartPluginRegistrant.ensureInitialized();

  // 🔥 INITIALIZE FIREBASE IN BACKGROUND ISOLATE - MUST USE EXACT ANDROID CONFIG
  
  FirebaseApp? firebaseApp;
  try {
    if (Firebase.apps.isEmpty) {
      // Use a distinct named app to completely avoid native [DEFAULT] app collisions on iOS
      firebaseApp = await Firebase.initializeApp(
        name: 'BackgroundService',
        options: FirebaseOptions(
          apiKey: ApiConfig.FIREBASE_API_KEY,
          appId: Platform.isIOS ? ApiConfig.FIREBASE_APP_ID_IOS : ApiConfig.FIREBASE_APP_ID_ANDROID,
          messagingSenderId: ApiConfig.FIREBASE_MESSAGING_SENDER_ID,
          projectId: ApiConfig.FIREBASE_PROJECT_ID,
          storageBucket: ApiConfig.FIREBASE_STORAGE_BUCKET,
        ),
      );
    } else {
      try {
        firebaseApp = Firebase.app('BackgroundService');
      } catch (_) {
        firebaseApp = Firebase.app();
      }
    }
    
    // Wait for Firebase to be fully ready
    await Future.delayed(Duration(seconds: 3));
    
    // Test Firestore connection
    try {
      await FirebaseFirestore.instanceFor(app: firebaseApp!).collection('riders').limit(1).get();
    } catch (e) {
    }
  } catch (e) {
    // Try to get existing app
    try {
      firebaseApp = Firebase.app('BackgroundService');
    } catch (e2) {
      service.stopSelf();
      return;
    }
  }

  // 🔥 GET userId - TRY MULTIPLE SOURCES
  String? userId;
  
  // Source 1: Try FirebaseAuth directly (works if auth state persists)
  try {
    final currentUser = FirebaseAuth.instanceFor(app: firebaseApp!).currentUser;
    if (currentUser != null) {
      userId = currentUser.uid;
    }
  } catch (e) {
  }
  
  // Source 2: Try SharedPreferences with both keys
  if (userId == null || userId.isEmpty) {
    try {
      final prefs = await SharedPreferences.getInstance();
      userId = prefs.getString('background_service_user_id');
      if (userId != null && userId.isNotEmpty) {
      } else {
        // Try the UserService key as fallback
        userId = prefs.getString('user_id');
        if (userId != null && userId.isNotEmpty) {
        }
      }
    } catch (e) {
    }
  }
  
  // Source 3: Retry with delay if still not found
  if (userId == null || userId.isEmpty) {
    for (int i = 0; i < 5; i++) {
      await Future.delayed(Duration(seconds: 2));
      
      // Try FirebaseAuth again
      try {
        final currentUser = FirebaseAuth.instanceFor(app: firebaseApp!).currentUser;
        if (currentUser != null) {
          userId = currentUser.uid;
          break;
        }
      } catch (_) {}
      
      // Try SharedPreferences again
      try {
        final retryPrefs = await SharedPreferences.getInstance();
        userId = retryPrefs.getString('background_service_user_id') 
            ?? retryPrefs.getString('user_id');
        if (userId != null && userId.isNotEmpty) {
          break;
        }
      } catch (_) {}
      
    }
  }
  
  if (userId == null || userId.isEmpty) {
    service.stopSelf();
    return;
  }
  

  if (service is AndroidServiceInstance) {
    service.on('setAsForeground').listen((event) {
      service.setAsForegroundService();
    });

    service.on('setAsBackground').listen((event) {
      service.setAsBackgroundService();
    });
  }

  service.on('stopService').listen((event) {
    service.stopSelf();
  });

  // Guard against overlapping async timer callbacks
  bool isUpdatingLocation = false;
  
  // 🔥 THIS RUNS EVERY 3 SECONDS IN THE BACKGROUND (Changed from 1 second for better battery life)
  Timer.periodic(const Duration(seconds: 3), (timer) async {
    // Prevent overlapping — if previous tick is still running, skip this one
    if (isUpdatingLocation) return;
    isUpdatingLocation = true;
    
    try {
    if (service is AndroidServiceInstance) {
      if (!await service.isForegroundService()) {
        timer.cancel();
        return;
      }
    }

    try {
      // While MapLibre navigation owns the GPS stream, skip polling on iOS.
      // Concurrent getCurrentPosition() calls are known to break nav streams.
      try {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool('maplibre_navigation_active') == true) {
          return;
        }
      } catch (_) {}

      // 🔥 FIX: Check location permission before attempting to get position
      // Background isolate can't show permission dialogs — handle gracefully
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        // Try requesting permission (may work on some Android versions)
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
          // Skip update entirely — don't write stale lastKnownPosition
          return;
        }
      }
      
      
      // Get current location
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 10),
      ).timeout(
        Duration(seconds: 10),
        onTimeout: () async {
          final lastPos = await Geolocator.getLastKnownPosition();
          if (lastPos != null) return lastPos;
          throw Exception('No location available');
        },
      );


      // Update to Firebase
      if (userId != null) {
        try {
          
          await FirebaseFirestore.instanceFor(app: firebaseApp!)
              .collection('riders')
              .doc(userId)
              .update({
            'location': {
              'latitude': position.latitude,
              'longitude': position.longitude,
              'accuracy': position.accuracy,
              'heading': position.heading,
              'speed': position.speed,
              'timestamp': FieldValue.serverTimestamp(),
            },
            'lastLocationUpdate': FieldValue.serverTimestamp(),
            'isOnline': true, // Heartbeat: re-confirm online status
            'lastStatusUpdate': FieldValue.serverTimestamp(), // Heartbeat timestamp
          });


          // Update the notification with simpler text
          if (service is AndroidServiceInstance) {
            final now = DateTime.now();
            final time = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
            
            service.setForegroundNotificationInfo(
              title: "🟢 ONLINE | $time",
              content: "App is running in background",
            );
          }

          // Notify the service about the update
          service.invoke('update', {
            'latitude': position.latitude,
            'longitude': position.longitude,
            'time': DateTime.now().toIso8601String(),
          });
        } catch (firestoreError) {
        }
      } else {
      }
    } catch (e) {
    }
    } finally {
      isUpdatingLocation = false;
    }
  });
}

class RiderLocationService {
  static bool _isTracking = false;

  /// Initialize background service
  static Future<void> initialize() async {
    final service = FlutterBackgroundService();
    
    // Create notification channel first
    final AndroidNotificationChannel channel = AndroidNotificationChannel(
      'location_service_channel',
      'Location Service',
      description: 'This channel is used for location tracking service',
      importance: Importance.low,
      playSound: false,
      showBadge: false,
    );

    final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
    
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    await service.configure(
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onStart,
        onBackground: onIosBackground,
      ),
      androidConfiguration: AndroidConfiguration(
        onStart: onStart,
        isForegroundMode: true,
        autoStart: false,
        autoStartOnBoot: false,
        notificationChannelId: 'location_service_channel',
        initialNotificationTitle: '🟢 XICAR Driver Online',
        initialNotificationContent: 'Starting location tracking...',
        foregroundServiceNotificationId: 888,
      ),
    );
    
  }

  @pragma('vm:entry-point')
  static Future<bool> onIosBackground(ServiceInstance service) async {
    DartPluginRegistrant.ensureInitialized();
    return true;
  }

  /// Start background location tracking
  static Future<void> startBackgroundTracking() async {
    if (_isTracking) {
      return;
    }

    _isTracking = true;

    // Update location immediately first.
    // ELLIECODE — getCurrentPosition with no timeLimit can block forever waiting
    // for a high-accuracy GPS fix (indoors / weak signal), which froze the
    // online toggle on LOADING. Cap it and fall back to the last known position.
    try {
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 10),
        );
      } catch (_) {
        position = await Geolocator.getLastKnownPosition();
      }
      if (position != null) {
        await _updateLocationToFirebase(position);
      }
    } catch (e) {
    }

    // Get userId BEFORE starting service
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return;
    }
    
    final userId = user.uid;

    // Store userId in SharedPreferences (both keys for background service reliability)
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('background_service_user_id', userId);
    await prefs.setString('user_id', userId);

    // Start the background service.
    // ELLIECODE — guard against the service-control calls hanging so the online
    // toggle can never get stuck on LOADING.
    try {
      final service = FlutterBackgroundService();
      final isRunning =
          await service.isRunning().timeout(const Duration(seconds: 5));

      if (isRunning) {
        service.invoke('stopService');
        await Future.delayed(Duration(seconds: 2)); // Wait for it to fully stop
      }

      await service.startService().timeout(const Duration(seconds: 10));
    } catch (e) {
      // Non-fatal — tracking still runs via the immediate location update above.
    }
  }

  /// Stop background location tracking
  static Future<void> stopBackgroundTracking() async {
    _isTracking = false;
    
    final service = FlutterBackgroundService();
    service.invoke('stopService');
  }

  /// Update location to Firebase
  static Future<void> _updateLocationToFirebase(Position position) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        return;
      }


      await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .update({
        'location': {
          'latitude': position.latitude,
          'longitude': position.longitude,
          'accuracy': position.accuracy,
          'heading': position.heading,
          'speed': position.speed,
          'timestamp': FieldValue.serverTimestamp(),
        },
        'lastLocationUpdate': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 8));

    } catch (e) {
    }
  }

  /// Set rider online/offline status
  static Future<void> setOnlineStatus(bool isOnline) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // ELLIECODE — a Firestore write future does NOT complete while offline; it
      // only resolves on server ack. Without a timeout this stalled the online
      // toggle on LOADING when connectivity was poor. The local write still
      // persists and syncs later even if the await times out.
      await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .update({
        'isOnline': isOnline,
        'lastStatusUpdate': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 8));

    } catch (e) {
    }
  }

  /// Check if tracking is active
  static bool get isTracking => _isTracking;
}