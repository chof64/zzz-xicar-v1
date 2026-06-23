import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'dart:ui'; // For ImageFilter (blur effect)
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' hide Position;
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:geolocator/geolocator.dart' as geo;
import 'package:geocoding/geocoding.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'user_service.dart';
import 'booking_history.dart';
import 'rider_location_service.dart';
import 'settings_page.dart';
import 'earnings_page.dart';
import 'wallet_page.dart';
import 'earnings_service.dart';
import 'booking_preview_page.dart';
import 'navigation_page_complete.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'global_booking_notifier.dart';
import 'chat_page.dart';
import 'services/chat_notification_service.dart';
import 'services/local_accept_booking.dart';
import 'services/otp_reverify_service.dart';
import 'utils/startup_logger.dart';
import 'qr_scanner_page.dart';
import 'document_submission_page.dart';

// Top-level function required by FirebaseMessaging.onBackgroundMessage
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    StartupLogger.logFirebase('Background message handler called');
    StartupLogger.logFirebase('Message from: ${message.from}');
    StartupLogger.logFirebase('Message data: ${message.data}');

    // Initialize flutter_local_notifications for background
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/launcher_icon');

    final DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        );

    final InitializationSettings initializationSettings =
        InitializationSettings(
          android: initializationSettingsAndroid,
          iOS: initializationSettingsIOS,
        );

    final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
        FlutterLocalNotificationsPlugin();

    await flutterLocalNotificationsPlugin.initialize(initializationSettings);
    StartupLogger.logFirebase('Local notifications plugin initialized');

    // Create notification channels if needed
    const AndroidNotificationChannel generalChannel =
        AndroidNotificationChannel(
          'general_channel',
          'General Notifications',
          description: 'General app notifications',
          importance: Importance.max,
          showBadge: true,
          playSound: true,
        );

    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(generalChannel);
    StartupLogger.logFirebase('Notification channel created');

    // Show local notification for any background message with notification
    if (message.notification != null) {
      AndroidNotificationDetails androidPlatformChannelSpecifics =
          AndroidNotificationDetails(
            'general_channel',
            'General Notifications',
            channelDescription: 'General app notifications',
            importance: Importance.max,
            showWhen: true,
            enableVibration: true,
            playSound: true,
            priority: Priority.high,
          );

      NotificationDetails platformChannelSpecifics = NotificationDetails(
        android: androidPlatformChannelSpecifics,
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      );

      StartupLogger.logFirebase(
        'Showing notification: ${message.notification?.title}',
      );
      await flutterLocalNotificationsPlugin.show(
        DateTime.now().millisecondsSinceEpoch ~/
            1000, // Unique ID based on timestamp
        message.notification?.title ?? 'Notification',
        message.notification?.body ?? 'You have a new notification',
        platformChannelSpecifics,
        payload: message.data.toString(),
      );
      StartupLogger.logSuccess('Background notification displayed');
    } else {
      StartupLogger.logFirebase(
        'Background message has no notification payload',
      );
    }
  } catch (e, stackTrace) {
    StartupLogger.logError(
      'firebaseMessagingBackgroundHandler failed',
      e,
      stackTrace,
    );
  }
}

/// Handles notification action button taps when the app is fully killed.
/// Must be a top-level function annotated with vm:entry-point.
/// Stores the pending accept action in SharedPreferences so the app
/// can pick it up when it fully initialises.
@pragma('vm:entry-point')
void notificationBackgroundResponseHandler(NotificationResponse response) async {
  if (response.actionId == 'accept_booking' && response.payload != null) {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pending_notification_accept', response.payload!);
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  MapboxMap? mapboxMap; // Keep for booking_preview_page compatibility
  final String mapboxApiKey =
      'pk.eyJ1IjoiZWxsaWUxMiIsImEiOiJjbWdicWR4NTUxNjk4Mmlxd2R6djkzY3l3In0.FdjMzzBOidceAcf5Dt_MkQ';

  // Google Maps for home screen
  gmaps.GoogleMapController? _googleMapController;
  Set<gmaps.Circle> _heatmapCircles = {};
  int _currentIndex = 0;
  Map<String, dynamic>? _userStatus;
  bool _loadingUserStatus = true;
  geo.Position? _currentPosition;
  bool _locationPermissionGranted = false;
  List<Map<String, dynamic>> _heatmapData = [];
  bool _showHeatmap = false;
  Timer? _locationUpdateTimer;
  Timer? _notificationUpdateTimer; // NEW: Timer for updating notification
  bool _isOnline = false;
  DateTime? _onlineStartTime; // NEW: Track when rider went online
  bool _isVehicleDetailsExpanded = false; // Collapsible vehicle details
  StreamSubscription<geo.Position>? _positionStreamSubscription;
  gmaps.BitmapDescriptor? _driverArrowIcon; // Directional arrow for own marker
  Set<gmaps.Marker> _driverMarkers = {};
  bool _followDriver = true; // Camera follows the driver's position
  bool _isAcceptingBooking = false; // Loading state for accepting bookings
  bool _isTogglingOnline = false;
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();
  int _pendingBookingsCount = 0; // Track number of pending bookings for badge
  int _lastSeenBookingsCount =
      0; // Track last seen count to show new bookings only
  StreamSubscription<QuerySnapshot>? _pendingBookingsListener;
  double _calculatedRating =
      5.0; // Dynamic rating from DriversRating collection (default 5.0)
  int _totalReviews = 0; // Total number of reviews
  String? _riderCurrentCity; // Rider's current city for filtering bookings
  double _walletBalance = 0.0; // Track wallet balance for low balance indicator
  StreamSubscription<DocumentSnapshot>?
  _userStatusListener; // Real-time driver status
  StreamSubscription<DocumentSnapshot>?
  _ratingListener; // Real-time rating updates
  StreamSubscription<QuerySnapshot>?
  _driverAlertListener; // Listen for area demand alerts
  String? _previousStatus; // Track previous status to detect changes

  // Location tracking (Google Maps handles the blue dot automatically)
  // We just keep the position stream for Firestore updates

  @override
  void initState() {
    super.initState();
    // Add this app as a lifecycle observer
    WidgetsBinding.instance.addObserver(this);

    // 🔥 CHECK IF APP WAS KILLED WHILE ONLINE - SET TO OFFLINE
    _checkAndSetOfflineIfAppWasKilled();

    // Set Mapbox access token
    MapboxOptions.setAccessToken(mapboxApiKey);
    _loadUserStatus();
    _initializeLocation();
    _loadHeatmapData();
    _initializeNotifications();
    // Removed: _listenToPendingBookingsCount() — now only starts when online
    _listenForCancellations(); // Listen for cancellations
    _loadWalletBalance(); // Load wallet balance for indicator
    _listenForDriverAlerts(); // Listen for area demand alerts from semi admin
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    switch (state) {
      case AppLifecycleState.resumed:
        // App is back in foreground
        // Re-establish booking notifier listeners if online (they may drop in background)
        if (_isOnline) {
          GlobalBookingNotifier().startListening(context);
        }
        break;

      case AppLifecycleState.inactive:
        // App is transitioning between foreground and background
        // Keep running - don't change status
        break;

      case AppLifecycleState.paused:
        // App is in background but still in memory - KEEP RUNNING
        // DO NOT GO OFFLINE - Keep location tracking active
        // The SharedPreferences flag will handle app kill detection
        break;

      case AppLifecycleState.detached:
        // App is being completely terminated/killed
        // The SharedPreferences flag 'was_online_before_close' is already set
        // When app restarts, initState will check this flag and set offline
        break;

      case AppLifecycleState.hidden:
        // App is hidden (iOS specific) - KEEP RUNNING
        // DO NOT GO OFFLINE - Keep location tracking active
        break;
    }
  }

  // Listen for booking cancellations
  void _listenForCancellations() async {
    // Get list of already shown cancellations from SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    List<String> shownCancellations =
        prefs.getStringList('shown_cancellations') ?? [];

    // Track the initial load to ignore pre-existing cancelled bookings
    bool initialLoadComplete = false;
    Set<String> existingCancelledBookingIds = {};

    FirebaseFirestore.instance
        .collection('bookings')
        .where('riderId', isEqualTo: FirebaseAuth.instance.currentUser?.uid)
        .where('status', isEqualTo: 'cancelled')
        .snapshots()
        .listen((snapshot) async {
          // On first load, just record existing cancelled booking IDs
          if (!initialLoadComplete) {
            for (var doc in snapshot.docs) {
              existingCancelledBookingIds.add(doc.id);
            }
            initialLoadComplete = true;
            return;
          }

          // After initial load, only process NEW changes
          for (var change in snapshot.docChanges) {
            // Only process MODIFIED bookings (newly cancelled ones)
            // Skip ADDED - those are from initial load or re-subscription
            if (change.type == DocumentChangeType.modified) {
              final booking = change.doc.data() as Map<String, dynamic>;
              booking['id'] = change.doc.id;

              // Skip if this booking was already cancelled when we started
              if (existingCancelledBookingIds.contains(booking['id'])) {
                continue;
              }

              // Check if cancellation fee was ALREADY PROCESSED in Firebase (most important check!)
              if (booking['cancellationFeeProcessed'] == true) {
                continue;
              }

              // Check if this cancellation was by user and hasn't been shown locally
              if (booking['cancelledBy'] == 'user' &&
                  !shownCancellations.contains(booking['id'])) {
                // Add to shown list FIRST to prevent duplicates
                shownCancellations.add(booking['id']);
                await prefs.setStringList(
                  'shown_cancellations',
                  shownCancellations,
                );

                // 🔥 ADD CANCELLATION FEE TO DRIVER'S WALLET
                await _processCancellationFee(booking);

                // Show the modal (with mounted check)
                if (mounted) {
                  _showCancellationModal(booking);
                }
              }
            }
          }
        });
  }

  /// Process cancellation fee when user cancels booking — via secure Cloud Function
  Future<void> _processCancellationFee(Map<String, dynamic> booking) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final bookingId = booking['id'];

      final functions = FirebaseFunctions.instanceFor(
        region: 'asia-southeast1',
      );
      final result = await functions
          .httpsCallable('processDriverCancellationFee')
          .call({'bookingId': bookingId});

      final data = result.data as Map<String, dynamic>;

      if (data['alreadyProcessed'] == true) {
        return;
      }
    } catch (e) {}
  }

  Future<void> _showCancellationModal(Map<String, dynamic> booking) async {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => TweenAnimationBuilder(
        tween: Tween<double>(begin: 0.0, end: 1.0),
        duration: Duration(milliseconds: 400),
        curve: Curves.easeOutBack,
        builder: (context, double value, child) {
          return Transform.scale(
            scale: value,
            child: Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              elevation: 0,
              backgroundColor: Colors.transparent,
              child: Container(
                padding: EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 20,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Icon
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.cancel_outlined,
                        color: Colors.red,
                        size: 40,
                      ),
                    ),
                    SizedBox(height: 20),

                    // Title
                    Text(
                      'Booking Cancelled',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.red[700],
                      ),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 12),

                    // Subtitle
                    Text(
                      'The customer has cancelled this booking',
                      style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 24),

                    // Cancellation Details Card
                    Container(
                      padding: EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.red.withOpacity(0.2),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (booking['cancellationReason'] != null) ...[
                            Row(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  color: Colors.red,
                                  size: 20,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Reason',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: Colors.red[700],
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 8),
                            Text(
                              booking['cancellationReason'],
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey[700],
                              ),
                            ),
                            SizedBox(height: 16),
                          ],
                          Row(
                            children: [
                              Icon(
                                Icons.person_outline,
                                color: Colors.grey[600],
                                size: 18,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Customer: ${booking['userName'] ?? 'Unknown'}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                          if (booking['riderCancellationFee'] != null &&
                              booking['riderCancellationFee'] > 0) ...[
                            SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(
                                  Icons.attach_money,
                                  color: Colors.green,
                                  size: 18,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Cancellation Fee: ₱${booking['riderCancellationFee'].toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.green[700],
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: 24),

                    // Continue Button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.of(
                            context,
                          ).pop(); // Just close the dialog, we're already on HomePage
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF1E40AF),
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          'Continue',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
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
      ),
    );
  }

  /// Listen for area demand alerts from semi admin
  void _listenForDriverAlerts() {
    // Only listen for alerts created in the last 30 minutes
    final thirtyMinAgo = Timestamp.fromDate(
      DateTime.now().subtract(const Duration(minutes: 30)),
    );

    _driverAlertListener = FirebaseFirestore.instance
        .collection('driverAlerts')
        .where('status', isEqualTo: 'active')
        .where('createdAt', isGreaterThan: thirtyMinAgo)
        .orderBy('createdAt', descending: true)
        .limit(5)
        .snapshots()
        .listen((snapshot) {
          for (var change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.added) {
              final data = change.doc.data();
              if (data == null) continue;

              final alertLat = (data['latitude'] ?? 0).toDouble();
              final alertLng = (data['longitude'] ?? 0).toDouble();
              final radiusKm = (data['radiusKm'] ?? 1.0).toDouble();

              // Check if driver has a current position
              if (_currentPosition == null) continue;

              // Calculate distance between driver and alert location
              final distanceMeters = geo.Geolocator.distanceBetween(
                _currentPosition!.latitude,
                _currentPosition!.longitude,
                alertLat,
                alertLng,
              );

              final distanceKm = distanceMeters / 1000;

              if (distanceKm <= radiusKm) {
                // Driver is within the alert radius — show notification
                _showAreaDemandAlert(data, distanceKm);
              }
            }
          }
        });
  }

  /// Show area demand alert to driver
  void _showAreaDemandAlert(Map<String, dynamic> alertData, double distanceKm) {
    // Show local notification
    flutterLocalNotificationsPlugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      '🚗 Drivers Needed Nearby!',
      'Riders are looking for drivers ${distanceKm.toStringAsFixed(1)}km from you. Go online now!',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'general_channel',
          'General Notifications',
          channelDescription: 'General app notifications',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );

    // Also show in-app dialog if mounted
    if (mounted) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          backgroundColor: Colors.white,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.warning_rounded,
                  color: Colors.orange,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Drivers Needed!',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Riders are looking for drivers ${distanceKm.toStringAsFixed(1)}km from your location.',
                style: const TextStyle(fontSize: 14, color: Colors.black87),
              ),
              const SizedBox(height: 8),
              const Text(
                'Go online now to start accepting rides in this area!',
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                'Dismiss',
                style: TextStyle(color: Colors.grey),
              ),
            ),
            if (!_isOnline)
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _toggleOnlineStatus();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E40AF),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Go Online'),
              ),
          ],
        ),
      );
    }
  }

  Future<void> _initializeLocation() async {
    await _requestLocationPermission();
    if (_locationPermissionGranted) {
      await _getCurrentLocation();
    }
  }

  Future<void> _requestLocationPermission() async {
    geo.LocationPermission permission = await geo.Geolocator.checkPermission();

    if (permission == geo.LocationPermission.denied) {
      permission = await geo.Geolocator.requestPermission();
    }

    if (permission == geo.LocationPermission.deniedForever) {
      // Handle case where permission is denied forever
      setState(() {
        _locationPermissionGranted = false;
      });
      return;
    }

    setState(() {
      _locationPermissionGranted =
          permission == geo.LocationPermission.whileInUse ||
          permission == geo.LocationPermission.always;
    });
  }

  Future<void> _getCurrentLocation() async {
    try {
      geo.Position position = await geo.Geolocator.getCurrentPosition(
        desiredAccuracy: geo.LocationAccuracy.high,
      );

      setState(() {
        _currentPosition = position;
      });

      // Get rider's current city from coordinates
      await _updateRiderCity(position.latitude, position.longitude);

      // Move map camera to user location
      if (_googleMapController != null && _currentPosition != null) {
        await _moveToUserLocation();
      }
    } catch (e) {}
  }

  Future<void> _updateRiderCity(double latitude, double longitude) async {
    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(
        latitude,
        longitude,
      );
      if (placemarks.isNotEmpty) {
        final placemark = placemarks.first;
        final city =
            placemark.locality ??
            placemark.subAdministrativeArea ??
            placemark.administrativeArea;
        setState(() {
          _riderCurrentCity = city;
        });
      }
    } catch (e) {}
  }

  Future<void> _moveToUserLocation() async {
    if (_currentPosition != null && _googleMapController != null) {
      _googleMapController!.animateCamera(
        gmaps.CameraUpdate.newLatLngZoom(
          gmaps.LatLng(_currentPosition!.latitude, _currentPosition!.longitude),
          15.0,
        ),
      );
    }
  }

  void _showBookingsModal() {
    // Mark all current bookings as seen
    setState(() {
      _lastSeenBookingsCount = _pendingBookingsCount;
    });

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => BookingsModal(
        onAcceptBooking: _acceptBooking,
        onShowErrorDialog: _showErrorDialog,
        isAcceptingBooking: _isAcceptingBooking,
        riderCurrentCity: _riderCurrentCity,
      ),
    );
  }

  Future<void> _loadHeatmapData() async {
    try {
      // Get bookings from the last 7 days for heat map
      final DateTime weekAgo = DateTime.now().subtract(Duration(days: 7));

      final QuerySnapshot querySnapshot = await FirebaseFirestore.instance
          .collection('bookings')
          .where('createdAt', isGreaterThan: Timestamp.fromDate(weekAgo))
          .get();

      List<Map<String, double>> locations = [];

      for (var doc in querySnapshot.docs) {
        final data = doc.data() as Map<String, dynamic>;

        // Add pickup location
        if (data['pickupLatitude'] != null && data['pickupLongitude'] != null) {
          locations.add({
            'lat': data['pickupLatitude'].toDouble(),
            'lng': data['pickupLongitude'].toDouble(),
          });
        }

        // Add destination location
        if (data['destinationLatitude'] != null &&
            data['destinationLongitude'] != null) {
          locations.add({
            'lat': data['destinationLatitude'].toDouble(),
            'lng': data['destinationLongitude'].toDouble(),
          });
        }
      }

      // Process locations into heat map grid
      _heatmapData = _processHeatmapGrid(locations);

      if (_heatmapData.isNotEmpty) {
        _buildHeatmapCircles();
      }
    } catch (e) {}
  }

  List<Map<String, dynamic>> _processHeatmapGrid(
    List<Map<String, double>> locations,
  ) {
    if (locations.isEmpty) return [];

    // Define grid parameters
    const double gridSize = 0.005; // ~500m grid cells
    Map<String, int> grid = {};

    // Count locations in grid cells
    for (var location in locations) {
      final gridLat = (location['lat']! / gridSize).floor() * gridSize;
      final gridLng = (location['lng']! / gridSize).floor() * gridSize;
      final gridKey = '${gridLat}_$gridLng';

      grid[gridKey] = (grid[gridKey] ?? 0) + 1;
    }

    // Convert to heatmap data with intensity levels
    List<Map<String, dynamic>> heatmapData = [];

    // Find max count for normalization
    final maxCount = grid.values.isNotEmpty
        ? grid.values.reduce((a, b) => a > b ? a : b)
        : 0;

    grid.forEach((key, count) {
      final coords = key.split('_');
      final lat = double.parse(coords[0]);
      final lng = double.parse(coords[1]);

      // Calculate intensity (0.0 to 1.0)
      final intensity = maxCount > 0 ? count / maxCount : 0.0;

      // Determine heat level and color
      String level;
      int color;
      double radius;

      if (intensity >= 0.7) {
        level = 'high';
        color = 0xFFFF0000; // Red
        radius = 100.0;
      } else if (intensity >= 0.4) {
        level = 'medium';
        color = 0xFFFFA500; // Orange/Yellow
        radius = 80.0;
      } else {
        level = 'low';
        color = 0xFF00FF00; // Green
        radius = 60.0;
      }

      heatmapData.add({
        'lat': lat + (gridSize / 2), // Center of grid cell
        'lng': lng + (gridSize / 2),
        'intensity': intensity,
        'count': count,
        'level': level,
        'color': color,
        'radius': radius,
      });
    });

    return heatmapData;
  }

  void _buildHeatmapCircles() {
    if (_heatmapData.isEmpty || !_showHeatmap) {
      setState(() => _heatmapCircles = {});
      return;
    }

    final circles = <gmaps.Circle>{};

    for (int i = 0; i < _heatmapData.length; i++) {
      final data = _heatmapData[i];
      final level = data['level'] as String;

      Color fillColor;
      double radius;

      if (level == 'high') {
        fillColor = Colors.red.withOpacity(0.35);
        radius = 300;
      } else if (level == 'medium') {
        fillColor = Colors.orange.withOpacity(0.3);
        radius = 250;
      } else {
        fillColor = Colors.green.withOpacity(0.25);
        radius = 200;
      }

      circles.add(
        gmaps.Circle(
          circleId: gmaps.CircleId('heatmap_$i'),
          center: gmaps.LatLng(data['lat'], data['lng']),
          radius: radius,
          fillColor: fillColor,
          strokeColor: fillColor.withOpacity(0.5),
          strokeWidth: 1,
        ),
      );
    }

    setState(() => _heatmapCircles = circles);
  }

  void _toggleHeatmap() {
    setState(() {
      _showHeatmap = !_showHeatmap;
    });
    _buildHeatmapCircles();
  }

  Future<void> _openQrScanner() async {
    // elliecode — capture the scanned QR payload and turn it into an accept flow
    final result = await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const QrScannerPage()));
    if (!mounted || result is! String || result.isEmpty) return;
    await _handleScannedQrBooking(result);
  }

  // elliecode — handle a scanned QR booking OR a typed booking code, fetch it,
  // and let the driver accept it. The attendant app shows both: a QR (full JSON
  // payload) and a short code the driver can type when scanning isn't possible.
  Future<void> _handleScannedQrBooking(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    // Try to read it as the full QR JSON payload first.
    String bookingId = '';
    try {
      final payload = Map<String, dynamic>.from(jsonDecode(trimmed) as Map);
      bookingId = (payload['bookingId'] ?? payload['id'] ?? '').toString();
    } catch (_) {
      bookingId = ''; // not JSON — treat it as a short booking code below
    }

    try {
      DocumentSnapshot<Map<String, dynamic>>? doc;
      if (bookingId.isNotEmpty) {
        doc = await FirebaseFirestore.instance
            .collection('bookings')
            .doc(bookingId)
            .get();
      } else {
        // Short booking code (e.g. "K7P2QX") — look it up.
        final code = trimmed.toUpperCase().replaceAll(RegExp(r'\s+'), '');
        final query = await FirebaseFirestore.instance
            .collection('bookings')
            .where('bookingCode', isEqualTo: code)
            .limit(1)
            .get();
        if (query.docs.isNotEmpty) doc = query.docs.first;
      }

      if (doc == null || !doc.exists) {
        _showErrorDialog(
          'Booking Not Found',
          'No booking matches this QR code or booking code. It may have expired or been removed.',
        );
        return;
      }
      final booking = Map<String, dynamic>.from(doc.data()!);
      booking['id'] = doc.id;

      // elliecode — always SHOW the booking details after a scan. The sheet
      // itself decides whether Accept is allowed (pending + unclaimed) or shows
      // a reason (already taken / expired), so the driver always sees the ride.
      if (!mounted) return;
      _showQrBookingSheet(booking);
    } catch (e) {
      _showErrorDialog('Error', 'Could not load this booking: $e');
    }
  }

  // elliecode — confirmation sheet for a scanned QR booking. Keeping it as an
  // open modal also satisfies _acceptBooking, which pops the top route on accept.
  void _showQrBookingSheet(Map<String, dynamic> booking) {
    final pickup = (booking['pickupLocation'] ?? booking['pickup'] ?? '').toString();
    final destination = (booking['destination'] ?? '').toString();
    final fare = (booking['fare'] as num?)?.toDouble() ?? 0.0;
    final originalFare = (booking['originalFare'] as num?)?.toDouble() ?? fare;
    final discountPercent = (booking['discountPercent'] as num?)?.toDouble() ?? 0.0;
    final paymentMethod = (booking['paymentMethod'] ?? 'cash').toString();
    final passenger = (booking['userName'] ?? '').toString();
    final stopAddresses = (booking['stopAddresses'] as List?)?.cast<String>() ?? const [];

    // elliecode — only a pending, unclaimed booking can be accepted.
    final riderId = (booking['riderId'] ?? '').toString();
    final status = (booking['status'] ?? 'pending').toString();
    final canAccept = riderId.isEmpty && status == 'pending';
    final unavailableReason = riderId.isNotEmpty
        ? 'Already accepted by another driver'
        : (status != 'pending'
            ? 'This booking is "$status" and can no longer be accepted'
            : '');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20, 16, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44, height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E40AF).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.qr_code_2, color: Color(0xFF1E40AF)),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('QR Booking',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    paymentMethod.toUpperCase(),
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF1E40AF)),
                  ),
                ),
              ],
            ),
            if (passenger.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(passenger, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 14),
            _qrRow(Icons.my_location_rounded, const Color(0xFF22C55E), 'Pickup', pickup),
            for (final s in stopAddresses) ...[
              const SizedBox(height: 10),
              _qrRow(Icons.adjust_rounded, const Color(0xFFF59E0B), 'Stop', s),
            ],
            const SizedBox(height: 10),
            _qrRow(Icons.location_on_rounded, const Color(0xFFEF4444), 'Drop-off', destination),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Text('Fare', style: TextStyle(fontSize: 14, color: Color(0xFF64748B))),
                  const Spacer(),
                  if (discountPercent > 0) ...[
                    Text(
                      '₱${originalFare.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF94A3B8),
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text('₱${fare.toStringAsFixed(2)}',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 20),
            if (canAccept)
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () => _acceptBooking(booking),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E40AF),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Accept Booking',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              )
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, color: Color(0xFFEF4444), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(unavailableReason,
                          style: const TextStyle(fontSize: 13, color: Color(0xFFB91C1C), fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _qrRow(IconData icon, Color color, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
              Text(value.isEmpty ? '—' : value,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    // Remove this app as a lifecycle observer
    WidgetsBinding.instance.removeObserver(this);

    _locationUpdateTimer?.cancel();
    _notificationUpdateTimer?.cancel(); // Cancel notification timer
    _positionStreamSubscription?.cancel();
    _pendingBookingsListener?.cancel();
    _userStatusListener?.cancel(); // Cancel real-time status listener
    _ratingListener?.cancel(); // Cancel real-time rating listener
    _driverAlertListener?.cancel(); // Cancel driver alert listener
    _tempBanCheckTimer?.cancel(); // Cancel temp ban expiry check timer
    // Safety: release screen wakelock if still held when this page is disposed
    WakelockPlus.disable().catchError((_) {});
    super.dispose();
  }

  Future<void> _toggleOnlineStatus() async {
    setState(() => _isTogglingOnline = true);
    try {
      if (!_locationPermissionGranted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Location permission required to go online'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      // Check if user is approved (only when trying to go online)
      if (!_isOnline) {
        final userStatus = await UserService.getUserStatus();
        if (userStatus == null || userStatus['status'] == 'suspended') {
          _showSuspensionWarning();
          return;
        }
        if (userStatus['status'] == 'temporary_ban') {
          _showTempBanWarning();
          return;
        }
        if (userStatus['permanentlyBanned'] == true) {
          _showPermanentBanWarning();
          return;
        }
        if (userStatus['status'] != 'approved') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Your application must be approved before going online',
              ),
              backgroundColor: Colors.red,
            ),
          );
          return;
        }

        // Check vehicle registration expiry (7 years from registration date)
        DateTime? vehicleExpiry;
        if (userStatus['vehicleRegistrationDate'] != null) {
          final regDate = (userStatus['vehicleRegistrationDate'] as Timestamp)
              .toDate();
          vehicleExpiry = DateTime(regDate.year + 7, regDate.month, regDate.day);
        } else if (userStatus['vehicleExpirationDate'] != null) {
          vehicleExpiry = (userStatus['vehicleExpirationDate'] as Timestamp)
              .toDate();
        }

        if (vehicleExpiry != null && vehicleExpiry.isBefore(DateTime.now())) {
          _showVehicleRegistrationExpiredWarning();
          return;
        }

        // Periodic phone-OTP re-verification gate (admin-configurable).
        final passed = await OtpReverifyService.ensureVerified(context);
        if (!passed) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Phone verification required to go online'),
              backgroundColor: Colors.orange,
            ),
          );
          return;
        }

        // ELLIECODE — Android 14+ crashes when the location+microphone foreground
        // service starts without RECORD_AUDIO granted (Audio Protection records in
        // the background). Ensure microphone access first; block online with a
        // message if denied instead of letting the service start and crash.
        if (defaultTargetPlatform == TargetPlatform.android) {
          var micStatus = await Permission.microphone.status;
          if (!micStatus.isGranted) {
            micStatus = await Permission.microphone.request();
          }
          if (!micStatus.isGranted) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Microphone access is required to go online (Audio Protection for your safety).',
                  ),
                  backgroundColor: Colors.red,
                ),
              );
            }
            return;
          }
        }
      }

      setState(() {
        _isOnline = !_isOnline;
        if (_isOnline) {
          _onlineStartTime = DateTime.now(); // Record when went online
        } else {
          _onlineStartTime = null; // Clear when going offline
        }
      });

      if (_isOnline) {
        await _startLocationTracking();
        await _showOnlineStatusNotification(); // Show persistent notification once

        // Start listening for pending bookings when online
        _listenToPendingBookingsCount();

        // � SET UP AUTO-OFFLINE ON APP KILL
        await _setupAutoOfflineOnAppKill();

        // �🔔 Initialize and start global booking notifier for pop-up modals
        await GlobalBookingNotifier().initialize(context);

        GlobalBookingNotifier().startListening(context);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('You are now online and visible to customers'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        await _stopLocationTracking();
        _notificationUpdateTimer?.cancel(); // Stop updating notification
        await _hideOnlineStatusNotification(); // Hide persistent notification

        // Stop listening for bookings when offline & clear badge
        _pendingBookingsListener?.cancel();
        _pendingBookingsListener = null;
        setState(() {
          _pendingBookingsCount = 0;
          _lastSeenBookingsCount = 0;
        });

        // 🔥 CANCEL AUTO-OFFLINE WHEN MANUALLY GOING OFFLINE
        await _cancelAutoOfflineOnAppKill();

        // 🔕 Stop global booking notifier when going offline
        GlobalBookingNotifier().stopListening();

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('You are now offline'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isTogglingOnline = false);
    }
  }

  Future<void> _startLocationTracking() async {
    // Update rider status to online in Firestore
    await RiderLocationService.setOnlineStatus(true);

    // 🔥 KEEP SCREEN AWAKE while driver is online so the phone never auto-sleeps mid-shift
    try {
      await WakelockPlus.enable();
    } catch (_) {}

    // 🔥 START BACKGROUND LOCATION TRACKING - CONTINUES EVEN WHEN APP IS IN BACKGROUND
    await RiderLocationService.startBackgroundTracking();
  }

  Future<void> _stopLocationTracking() async {
    // Stop background location tracking
    await RiderLocationService.stopBackgroundTracking();

    // 🔥 RELEASE SCREEN WAKELOCK when going offline
    try {
      await WakelockPlus.disable();
    } catch (_) {}

    // Update rider status to offline in Firestore
    await RiderLocationService.setOnlineStatus(false);
  }

  // 🔥 NEW: Set up auto-offline when app is killed
  Future<void> _setupAutoOfflineOnAppKill() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Set up Firebase onDisconnect to automatically set isOnline to false
      // when the app loses connection (app killed, network lost, etc.)
      await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .update({
            'isOnline': true, // Set online now
            'lastStatusUpdate': FieldValue.serverTimestamp(),
          });

      // Firebase will automatically set this to false when connection is lost
      // Note: This requires Firebase Database, not Firestore. Let's use a different approach.
      // We'll save the online status to SharedPreferences and check it on app start
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('was_online_before_close', true);
    } catch (e) {}
  }

  // 🔥 NEW: Cancel auto-offline when manually going offline
  Future<void> _cancelAutoOfflineOnAppKill() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('was_online_before_close', false);
    } catch (e) {}
  }

  // 🔥 NEW: Check if app was closed while online and set offline
  Future<void> _checkAndSetOfflineIfAppWasKilled() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final prefs = await SharedPreferences.getInstance();
      final wasOnlineBeforeClose =
          prefs.getBool('was_online_before_close') ?? false;

      if (wasOnlineBeforeClose) {
        // App was killed while online - set to offline now
        await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .update({
              'isOnline': false,
              'lastStatusUpdate': FieldValue.serverTimestamp(),
            });

        // Clear the flag
        await prefs.setBool('was_online_before_close', false);
      }
    } catch (e) {}
  }

  // Listen to pending bookings count for badge indicator
  void _listenToPendingBookingsCount() {
    _pendingBookingsListener = FirebaseFirestore.instance
        .collection('bookings')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((QuerySnapshot snapshot) async {
          // Filter bookings by rider's current city
          int count = 0;

          for (var doc in snapshot.docs) {
            final data = doc.data() as Map<String, dynamic>;

            // Skip QR bookings — they are for specific drivers via QR scan only
            if (data['bookingType'] == 'qr') continue;

            // If rider city is not available yet, show all bookings
            if (_riderCurrentCity == null || _riderCurrentCity!.isEmpty) {
              count++;
              continue;
            }

            // Get pickup city and filter
            if (data['pickupLatitude'] != null &&
                data['pickupLongitude'] != null) {
              try {
                List<Placemark> placemarks = await placemarkFromCoordinates(
                  data['pickupLatitude'].toDouble(),
                  data['pickupLongitude'].toDouble(),
                );
                if (placemarks.isNotEmpty) {
                  final placemark = placemarks.first;
                  final pickupCity =
                      placemark.locality ??
                      placemark.subAdministrativeArea ??
                      placemark.administrativeArea ??
                      '';

                  // Check if pickup city matches rider's current city
                  if (pickupCity.toLowerCase().contains(
                        _riderCurrentCity!.toLowerCase(),
                      ) ||
                      _riderCurrentCity!.toLowerCase().contains(
                        pickupCity.toLowerCase(),
                      )) {
                    count++;
                  }
                }
              } catch (e) {
                // If geocoding fails, include the booking to be safe
                count++;
              }
            } else {
              // If no coordinates, include the booking
              count++;
            }
          }

          setState(() {
            _pendingBookingsCount = count;
          });
        });
  }

  // Show persistent online status notification with timer
  Future<void> _showOnlineStatusNotification() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final userDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .get();

      final userName = userDoc.data()?['fullName'] ?? 'Driver';
      final licensePlate = userDoc.data()?['licensePlate'] ?? 'Rider';

      // Calculate time online
      String timeOnline = '0s';
      if (_onlineStartTime != null) {
        final duration = DateTime.now().difference(_onlineStartTime!);
        final hours = duration.inHours;
        final minutes = duration.inMinutes % 60;
        final seconds = duration.inSeconds % 60;

        if (hours > 0) {
          timeOnline = '${hours}h ${minutes}m ${seconds}s';
        } else if (minutes > 0) {
          timeOnline = '${minutes}m ${seconds}s';
        } else {
          timeOnline = '${seconds}s';
        }
      }

      // Get current time
      final now = DateTime.now();
      final currentTime =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

      const AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
            'online_status_channel',
            'Online Status',
            channelDescription: 'Shows your online status',
            importance: Importance.low, // Low importance so it doesn't disturb
            priority: Priority.low,
            showWhen: true,
            ongoing: true, // Makes it persistent (can't be swiped away)
            autoCancel: false,
            playSound: false,
            enableVibration: false,
            color: Color(0xFF00C853), // Green color
            colorized: true,
            icon: '@mipmap/launcher_icon',
          );

      const NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: DarwinNotificationDetails(
          presentAlert: false, // Don't pop up on iOS
          presentBadge: false,
          presentSound: false,
        ),
      );

      await flutterLocalNotificationsPlugin.show(
        999999, // Fixed ID for online status notification
        '🟢 ONLINE',
        '$userName ($licensePlate) - Tracking location',
        notificationDetails,
      );
    } catch (e) {}
  }

  // Hide online status notification
  Future<void> _hideOnlineStatusNotification() async {
    try {
      await flutterLocalNotificationsPlugin.cancel(999999);
    } catch (e) {}
  }

  Future<void> _loadUserStatus() async {
    try {
      // First try to fix user document if needed
      await _fixUserDocumentIfNeeded();

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        setState(() {
          _loadingUserStatus = false;
        });
        return;
      }

      // 🔥 REAL-TIME: Listen to driver document for live status updates
      _userStatusListener?.cancel();
      _userStatusListener = FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .snapshots()
          .listen(
            (DocumentSnapshot snapshot) {
              if (!mounted) return;

              if (snapshot.exists) {
                final data = snapshot.data() as Map<String, dynamic>;
                final newStatus = data['status'] ?? 'pending';
                final oldStatus = _previousStatus;

                setState(() {
                  _userStatus = data;
                  _loadingUserStatus = false;
                  // Only initialize online from Firestore on first load
                  if (oldStatus == null) {
                    _isOnline = data['isOnline'] ?? false;
                    // Start booking listener if restored as online
                    if (_isOnline) {
                      _listenToPendingBookingsCount();
                    }
                  }
                  _previousStatus = newStatus;
                });

                // elliecode — if the driver is restored as ONLINE on startup
                // (app reopened without re-toggling), also start the booking
                // POPUP listener — not just the badge count — otherwise they
                // never receive orders even though dispatch targets them.
                if (oldStatus == null && _isOnline) {
                  GlobalBookingNotifier().initialize(context).then((_) {
                    if (mounted) {
                      GlobalBookingNotifier().startListening(context);
                    }
                  });
                }

                // 🚨 Auto-show suspension warning when status changes TO suspended
                if (newStatus == 'suspended' &&
                    oldStatus != 'suspended' &&
                    oldStatus != null) {
                  // Force offline if currently online
                  if (_isOnline) {
                    _isOnline = false;
                    _onlineStartTime = null;
                    _hideOnlineStatusNotification();
                  }
                  // Check if permanently banned
                  if (data['permanentlyBanned'] == true) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _showPermanentBanWarning();
                    });
                  } else {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _showSuspensionWarning();
                    });
                  }
                }
                // Handle temporary ban status
                else if (newStatus == 'temporary_ban' &&
                    oldStatus != 'temporary_ban' &&
                    oldStatus != null) {
                  if (_isOnline) {
                    _isOnline = false;
                    _onlineStartTime = null;
                    _hideOnlineStatusNotification();
                  }
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _showTempBanWarning();
                  });
                  // Start auto-check timer for temp ban expiry
                  _startTempBanExpiryCheck();
                }
                // Auto-transition from temp ban to approved when ban expires
                else if (newStatus == 'temporary_ban') {
                  _checkAndAutoLiftTempBan(data);
                }
                // Show on first load too
                else if (newStatus == 'suspended' && oldStatus == null) {
                  if (data['permanentlyBanned'] == true) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _showPermanentBanWarning();
                    });
                  } else {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _showSuspensionWarning();
                    });
                  }
                } else if (newStatus == 'temporary_ban' && oldStatus == null) {
                  _checkAndAutoLiftTempBan(data);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _showTempBanWarning();
                  });
                }
              } else {
                setState(() {
                  _loadingUserStatus = false;
                });
              }
            },
            onError: (error) {
              setState(() {
                _loadingUserStatus = false;
              });
            },
          );

      // Start real-time rating listener
      _startRatingListener(user.uid);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingUserStatus = false;
        });
      }
    }
  }

  // Keep one-time version as fallback
  Future<void> _loadCalculatedRating() async {
    // Now handled by real-time listener _startRatingListener()
  }

  // 🔥 REAL-TIME: Listen to DriversRating for live rating updates
  void _startRatingListener(String uid) {
    _ratingListener?.cancel();
    _ratingListener = FirebaseFirestore.instance
        .collection('DriversRating')
        .doc(uid)
        .snapshots()
        .listen((DocumentSnapshot snapshot) {
          if (!mounted) return;

          if (!snapshot.exists || snapshot.data() == null) {
            // Fall back to rating from riders document (e.g. 5.0 after ban lift)
            final fallbackRating =
                (_userStatus?['rating'] as num?)?.toDouble() ?? 5.0;
            setState(() {
              _calculatedRating = fallbackRating;
              _totalReviews = 0;
            });
            return;
          }

          final data = snapshot.data() as Map<String, dynamic>;
          final ratingsArray = data['ratings'] as List<dynamic>? ?? [];

          if (ratingsArray.isEmpty) {
            // Fall back to rating from riders document (e.g. 5.0 after ban lift)
            final fallbackRating =
                (_userStatus?['rating'] as num?)?.toDouble() ?? 5.0;
            setState(() {
              _calculatedRating = fallbackRating;
              _totalReviews = 0;
            });
            return;
          }

          double totalRating = 0;
          int count = 0;
          for (var ratingMap in ratingsArray) {
            if (ratingMap is Map<String, dynamic>) {
              final rating = (ratingMap['rating'] as num?)?.toDouble() ?? 0.0;
              totalRating += rating;
              count++;
            }
          }

          final averageRating = count > 0 ? totalRating / count : 0.0;

          setState(() {
            _calculatedRating = averageRating;
            _totalReviews = count;
          });
        }, onError: (error) { debugPrint('[DRIVER_BOOKINGS] stream error (often a missing Firestore index): $error'); });
  }

  Future<void> _loadWalletBalance() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Get wallet balance using EarningsService
      final earningsSummary = await EarningsService.getEarningsSummary(
        user.uid,
      );
      final availableBalance = earningsSummary['availableBalance'] ?? 0.0;

      if (mounted) {
        setState(() {
          _walletBalance = availableBalance;
        });
      }
    } catch (e) {}
  }

  Future<void> _initializeNotifications() async {
    try {
      // Initialize ChatNotificationService plugin
      await ChatNotificationService.instance.initialize();

      // Initialize flutter_local_notifications plugin
      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/launcher_icon');

      final DarwinInitializationSettings initializationSettingsDarwin =
          DarwinInitializationSettings(
            requestAlertPermission: true,
            requestBadgePermission: true,
            requestSoundPermission: true,
            defaultPresentAlert: true,
            defaultPresentBadge: true,
            defaultPresentSound: true,
            notificationCategories: [
              DarwinNotificationCategory(
                'booking_actions',
                actions: [
                  DarwinNotificationAction.plain(
                    'accept_booking',
                    'Accept',
                    options: {DarwinNotificationActionOption.foreground},
                  ),
                  DarwinNotificationAction.plain(
                    'decline_booking',
                    'Decline',
                    options: {DarwinNotificationActionOption.destructive},
                  ),
                ],
                options: {DarwinNotificationCategoryOption.hiddenPreviewShowTitle},
              ),
            ],
          );

      final InitializationSettings initializationSettings =
          InitializationSettings(
            android: initializationSettingsAndroid,
            iOS: initializationSettingsDarwin,
          );

      await flutterLocalNotificationsPlugin.initialize(
        initializationSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          if (response.actionId == 'accept_booking' && response.payload != null) {
            GlobalBookingNotifier().acceptBookingById(response.payload!);
          } else if (response.actionId != 'decline_booking') {
            _handleNotificationTap(response.payload);
          }
        },
        onDidReceiveBackgroundNotificationResponse: notificationBackgroundResponseHandler,
      );

      // Check if driver accepted a booking via notification while the app was killed
      SharedPreferences.getInstance().then((prefs) {
        final pendingAccept = prefs.getString('pending_notification_accept');
        if (pendingAccept != null) {
          prefs.remove('pending_notification_accept');
          Future.delayed(const Duration(seconds: 3), () {
            GlobalBookingNotifier().acceptBookingById(pendingAccept);
          });
        }
      });

      // Create Android notification channels
      await _createNotificationChannels();

      // Request notification permission on app start
      final status = await Permission.notification.status;
      if (!status.isGranted) {
        await Permission.notification.request();
      }

      // 🔥 Request FCM permission for iOS (critical for iOS 10+)
      NotificationSettings settings = await FirebaseMessaging.instance
          .requestPermission(
            alert: true,
            announcement: false,
            badge: true,
            carPlay: false,
            criticalAlert: false,
            provisional: false,
            sound: true,
          );

      // Give FCM a moment to initialize after permission request
      print('[FCM] Waiting 500ms for FCM to initialize...');
      await Future.delayed(const Duration(milliseconds: 500));

      // Get FCM token and register device
      try {
        print('[FCM] 🔥 Starting FCM token retrieval for driver...');
        
        String? fcmToken;
        final user = FirebaseAuth.instance.currentUser;
        
        try {
          print('[FCM] Calling FirebaseMessaging.instance.getToken()...');
          fcmToken = await FirebaseMessaging.instance
              .getToken()
              .timeout(
                const Duration(seconds: 5),
                onTimeout: () {
                  print('[FCM] ⏱️ getToken() timed out after 5 seconds');
                  return null;
                },
              );
          print('[FCM] getToken() returned: ${fcmToken != null ? 'GOT TOKEN ✅' : 'NULL ⚠️'}');
        } catch (platformErr) {
          print('[FCM] ❌ Platform error from getToken(): $platformErr');
          print('[FCM] Error code: ${platformErr is FirebaseException ? platformErr.code : 'unknown'}');
          print('[FCM] This is normal on iOS simulators - using test token fallback');
          fcmToken = null;
        }
        
        // Retry a few times if token is null (common on simulators)
        if (fcmToken == null) {
          print('[FCM] ⏳ Token is null, retrying 3 times with delays...');
          for (int i = 0; i < 3; i++) {
            print('[FCM] Waiting 2 seconds before retry ${i + 1}...');
            await Future.delayed(const Duration(seconds: 2));
            try {
              print('[FCM] Calling getToken() for retry ${i + 1}...');
              fcmToken = await FirebaseMessaging.instance
                  .getToken()
                  .timeout(const Duration(seconds: 5), onTimeout: () => null);
              print('[FCM] Retry ${i + 1}/3: ${fcmToken != null ? 'SUCCESS ✅' : 'Still null ⚠️'}');
              if (fcmToken != null) break;
            } catch (retryErr) {
              print('[FCM] Retry ${i + 1}/3 error: $retryErr');
            }
          }
        }
        
        // If still no token, generate test token
        if (fcmToken == null && user != null) {
          fcmToken = 'test_token_${user.uid.substring(0, 8)}_dev_driver';
          print('[FCM] 🧪 Using fallback test token: $fcmToken');
        }

        // Subscribe to topic
        print('[FCM] Subscribing to all_drivers topic...');
        try {
          await FirebaseMessaging.instance.subscribeToTopic('all_drivers');
          print('[FCM] ✅ Subscribed to all_drivers');
        } catch (topicErr) {
          print('[FCM] ⚠️ Topic subscription error: $topicErr');
        }

        if (fcmToken != null) {
          if (user != null) {
            print('[FCM] 💾 Saving FCM token to Firestore...');
            print('[FCM] Collection: riders, Doc: ${user.uid}');
            print('[FCM] Token: ${fcmToken.substring(0, 30)}...');
            
            await FirebaseFirestore.instance
                .collection('riders')
                .doc(user.uid)
                .update({
                  'fcmToken': fcmToken,
                  'notificationsEnabled': status.isGranted,
                  'tokenUpdatedAt': FieldValue.serverTimestamp(),
                });
            print('[FCM] ✅ Token saved successfully!');
          } else {
            print('[FCM] ⚠️ User not authenticated yet, cannot save token');
          }
        } else {
          print('[FCM] ❌ Failed to get or generate FCM token');
        }
      } catch (e, stackTrace) {
        print('[FCM] ❌ EXCEPTION in FCM initialization: $e');
        print('[FCM] Error type: ${e.runtimeType}');
        print('[FCM] Stack trace:');
        print(stackTrace);
      }

      // 🔥 CRITICAL: Handle foreground messages
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        // Show popup for new bookings directly using home_page's valid context
        if (message.data['type'] == 'new_booking' && _isOnline) {
          final bookingId = message.data['bookingId'];
          if (bookingId != null) {
            GlobalBookingNotifier().showPopupForBooking(context, bookingId);
          }
        }

        // Always show notification for foreground messages
        if (message.notification != null) {
          _showLocalNotification(message);
        } else if (message.data.isNotEmpty) {
          // Even if no notification payload, create one from data
          _showLocalNotification(message);
        }
      });

      // Handle terminated state messages (when app is completely closed and
      // launched by tapping a booking notification). Delay so the widget tree
      // and context are ready before showing the popup.
      FirebaseMessaging.instance.getInitialMessage().then((
        RemoteMessage? message,
      ) {
        if (message != null) {
          Future.delayed(const Duration(seconds: 2), () {
            _openBookingFromMessage(message);
          });
        }
      });

      // Handle messages when app is in background and opened by tapping the
      // booking notification → bring up the accept/decline popup.
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _openBookingFromMessage(message);
      });
    } catch (e) {}
  }

  /// Opens the booking accept/decline popup from an FCM message — used when a
  /// driver taps a booking notification while the app is backgrounded or was
  /// terminated. FCM delivers these even when the app isn't actively running.
  void _openBookingFromMessage(RemoteMessage message) {
    try {
      if (message.data['type'] != 'new_booking') return;
      final bookingId = message.data['bookingId'];
      if (bookingId == null) return;
      if (!mounted) return;
      GlobalBookingNotifier().showPopupForBooking(context, bookingId);
    } catch (e) {}
  }

  Future<void> _createNotificationChannels() async {
    const AndroidNotificationChannel generalChannel =
        AndroidNotificationChannel(
          'general_channel', // id
          'General Notifications', // title
          description: 'General app notifications', // description
          importance: Importance.max,
          showBadge: true,
          playSound: true,
        );

    const AndroidNotificationChannel bookingChannel =
        AndroidNotificationChannel(
          'booking_channel', // id
          'Booking Notifications', // title
          description:
              'Notifications for new bookings and updates', // description
          importance: Importance.max,
          showBadge: true,
          playSound: true,
        );

    const AndroidNotificationChannel scheduledChannel =
        AndroidNotificationChannel(
          'scheduled_channel', // id
          'Scheduled Ride Notifications', // title
          description:
              'Notifications for scheduled rides and reminders', // description
          importance: Importance.max,
          showBadge: true,
          playSound: true,
        );

    const AndroidNotificationChannel onlineStatusChannel =
        AndroidNotificationChannel(
          'online_status_channel', // id
          'Online Status', // title
          description: 'Shows your online status', // description
          importance: Importance.low, // Low so it doesn't disturb
          showBadge: false,
          playSound: false,
          enableVibration: false,
        );

    final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
        flutterLocalNotificationsPlugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();

    try {
      await androidPlugin?.createNotificationChannel(generalChannel);
      await androidPlugin?.createNotificationChannel(bookingChannel);
      await androidPlugin?.createNotificationChannel(scheduledChannel);
      await androidPlugin?.createNotificationChannel(onlineStatusChannel);

      const AndroidNotificationChannel chatChannel = AndroidNotificationChannel(
        'chat_messages',
        'Chat Messages',
        description: 'Notifications for in-ride chat messages',
        importance: Importance.high,
        showBadge: true,
        playSound: true,
      );
      await androidPlugin?.createNotificationChannel(chatChannel);
    } catch (e) {}
  }

  Future<void> _showLocalNotification(RemoteMessage message) async {
    RemoteNotification? notification = message.notification;

    // If no notification payload, create from data
    String title = notification?.title ?? 'New Notification';
    String body = notification?.body ?? '';

    if (notification == null && message.data.isNotEmpty) {
      // Try to get title/body from data
      title = message.data['title'] ?? 'New Ride Available!';
      body =
          message.data['body'] ??
          message.data['message'] ??
          'You have a new booking';
    }

    AndroidNotificationDetails? androidPlatformChannelSpecifics;

    // Determine which channel to use based on message data
    String channelId =
        'booking_channel'; // Default to booking channel for important notifications
    String channelName = 'Booking Notifications';
    String channelDescription = 'Notifications for new bookings and updates';

    if (message.data['type'] == 'scheduled_booking' ||
        message.data['type'] == 'rider_scheduled_reminder') {
      channelId = 'scheduled_channel';
      channelName = 'Scheduled Ride Notifications';
      channelDescription = 'Notifications for scheduled rides and reminders';
    } else if (message.data['type'] == 'new_booking' ||
        message.data['type'] == 'booking_update') {
      channelId = 'booking_channel';
      channelName = 'Booking Notifications';
      channelDescription = 'Notifications for new bookings and updates';
    }

    androidPlatformChannelSpecifics = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.max,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      priority: Priority.high,
      icon: '@mipmap/launcher_icon',
    );

    NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    try {
      await flutterLocalNotificationsPlugin.show(
        message.hashCode,
        title,
        body,
        platformChannelSpecifics,
        payload: message.data.toString(),
      );
    } catch (e) {}
  }

  void _handleNotificationTap(String? payload) async {
    if (payload == null || payload.isEmpty) return;

    try {
      // payload is the bookingId from chat notifications
      final bookingDoc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(payload)
          .get();

      if (!bookingDoc.exists) return;
      final booking = {'id': bookingDoc.id, ...bookingDoc.data()!};

      NavigationService.navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => ChatPage(booking: booking)),
      );
    } catch (e) {}
  }

  Future<void> _fixUserDocumentIfNeeded() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Check if document exists for current user
      DocumentSnapshot userDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .get();

      if (!userDoc.exists) {
        // Copy data from old document to new document with correct UID
        DocumentSnapshot oldDoc = await FirebaseFirestore.instance
            .collection('riders')
            .doc('naRYa6k5pZYYDwExKRFkaGH3mKN2')
            .get();

        if (oldDoc.exists) {
          Map<String, dynamic> userData = oldDoc.data() as Map<String, dynamic>;

          // Update the UID to match Firebase Auth
          userData['uid'] = user.uid;

          // Create new document with correct UID
          await FirebaseFirestore.instance
              .collection('riders')
              .doc(user.uid)
              .set(userData);
        }
      }
    } catch (e) {}
  }

  void _onGoogleMapCreated(gmaps.GoogleMapController controller) {
    _googleMapController = controller;

    // Build the directional arrow used for the driver's own marker.
    _createArrowBitmap().then((icon) {
      if (!mounted) return;
      setState(() => _driverArrowIcon = icon);
      if (_currentPosition != null) {
        _updateDriverMarker(_currentPosition!);
      }
    });

    // Move to user location if we already have it
    if (_currentPosition != null) {
      _moveToUserLocation();
      _updateDriverMarker(_currentPosition!);
    }

    // Keep the arrow + camera following the driver in real time.
    _startDriverLocationStream();

    // Re-check location permission and trigger rebuild if needed
    // This fixes Android where the blue dot doesn't appear when
    // the map loads before permission is fully confirmed
    if (!_locationPermissionGranted) {
      _requestLocationPermission()
          .then((_) {
            if (!mounted) return;
            if (_locationPermissionGranted) {
              setState(() {}); // Rebuild map
              _startDriverLocationStream();
            }
          })
          .catchError((e) {
            debugPrint('[HomePage] Location permission recheck failed: $e');
          });
    }
  }

  void _startDriverLocationStream() {
    _positionStreamSubscription?.cancel();
    _positionStreamSubscription = geo.Geolocator.getPositionStream(
      locationSettings: const geo.LocationSettings(
        accuracy: geo.LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen((geo.Position position) {
      _currentPosition = position;
      _updateDriverMarker(position);
    }, onError: (Object e) {
      debugPrint('[HomePage] driver location stream error: $e');
    });
    _startForegroundLocationHeartbeat();
  }

  // Keep riders/{uid}.location fresh while the app is open and the driver is
  // online, so dispatch always matches against their ACTUAL current position
  // (even when stationary or the background service is throttled).
  void _startForegroundLocationHeartbeat() {
    _locationUpdateTimer?.cancel();
    _locationUpdateTimer =
        Timer.periodic(const Duration(seconds: 8), (_) async {
      if (!_isOnline) return;
      final pos = _currentPosition;
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (pos == null || uid == null) return;
      try {
        await FirebaseFirestore.instance.collection('riders').doc(uid).update({
          'location': {
            'latitude': pos.latitude,
            'longitude': pos.longitude,
            'accuracy': pos.accuracy,
            'heading': pos.heading,
            'speed': pos.speed,
            'timestamp': FieldValue.serverTimestamp(),
          },
          'lastLocationUpdate': FieldValue.serverTimestamp(),
          'isOnline': true,
          'lastStatusUpdate': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    });
  }

  // Draw a navigation arrow as a marker bitmap (rotated per heading at render).
  Future<gmaps.BitmapDescriptor> _createArrowBitmap() async {
    const double s = 96;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final fill = Paint()
      ..color = const Color(0xFF1E40AF)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(s / 2, 6)
      ..lineTo(s - 14, s - 10)
      ..lineTo(s / 2, s * 0.70)
      ..lineTo(14, s - 10)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
    final picture = recorder.endRecording();
    final img = await picture.toImage(s.toInt(), s.toInt());
    final data = await img.toByteData(format: ImageByteFormat.png);
    return gmaps.BitmapDescriptor.fromBytes(data!.buffer.asUint8List());
  }

  // Render the driver's own position as a heading-rotated arrow and, when
  // follow mode is on, keep the camera centered on it.
  void _updateDriverMarker(geo.Position position) {
    final latLng = gmaps.LatLng(position.latitude, position.longitude);
    final marker = gmaps.Marker(
      markerId: const gmaps.MarkerId('driver_self'),
      position: latLng,
      icon: _driverArrowIcon ?? gmaps.BitmapDescriptor.defaultMarker,
      rotation: position.heading >= 0 ? position.heading : 0,
      flat: true,
      anchor: const Offset(0.5, 0.5),
    );
    if (mounted) {
      setState(() => _driverMarkers = {marker});
    }
    if (_followDriver && _googleMapController != null) {
      _googleMapController!.animateCamera(
        gmaps.CameraUpdate.newLatLng(latLng),
      );
    }
  }

  void _resumeFollow() {
    setState(() => _followDriver = true);
    if (_currentPosition != null) {
      _updateDriverMarker(_currentPosition!);
    }
  }

  // Helper methods for dynamic status
  Color _getStatusCardColor() {
    if (_userStatus == null) return Colors.grey;

    final status = _userStatus!['status'] ?? 'pending';
    switch (status) {
      case 'approved':
        // Show red when offline, green when online
        return _isOnline ? Colors.green : Colors.red;
      case 'suspended':
        return Colors.red[900]!;
      case 'temporary_ban':
        return Colors.orange[800]!;
      case 'pending':
      case 'pending_approval':
        return Colors.orange;
      case 'pending_reapproval':
        return Colors.purple;
      case 'rejected':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  Widget _getStatusIcon() {
    if (_userStatus == null) {
      return Icon(Icons.person, color: Colors.grey, size: 30);
    }

    final status = _userStatus!['status'] ?? 'pending';
    final cardColor = _getStatusCardColor();

    switch (status) {
      case 'approved':
        final profileUrl = _userStatus!['profileImageUrl'] as String?;
        if (profileUrl != null && profileUrl.isNotEmpty) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Image.network(
              profileUrl,
              width: 30,
              height: 30,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  Icon(Icons.person, color: Color(0xFF1E40AF), size: 30),
            ),
          );
        }
        return Icon(Icons.person, color: Color(0xFF1E40AF), size: 30);
      case 'suspended':
        return Icon(
          _userStatus!['permanentlyBanned'] == true ? Icons.gavel : Icons.block,
          color: _userStatus!['permanentlyBanned'] == true
              ? Colors.purple[900]
              : Colors.red[900],
          size: 30,
        );
      case 'temporary_ban':
        return Icon(Icons.hourglass_top, color: Colors.orange[800], size: 30);
      case 'pending':
      case 'pending_approval':
        return Icon(Icons.hourglass_empty, color: cardColor, size: 30);
      case 'pending_reapproval':
        return Icon(Icons.update, color: cardColor, size: 30);
      case 'rejected':
        return Icon(Icons.warning, color: cardColor, size: 30);
      default:
        return Icon(Icons.person, color: cardColor, size: 30);
    }
  }

  String _getStatusTitle() {
    if (_userStatus == null) return 'Loading...';

    final status = _userStatus!['status'] ?? 'pending';
    switch (status) {
      case 'approved':
        final licensePlate = _userStatus!['licensePlate'] ?? '';
        return licensePlate.isNotEmpty ? licensePlate : 'No Plate';
      case 'suspended':
        return _userStatus!['permanentlyBanned'] == true
            ? 'Permanently Banned'
            : 'Account Suspended';
      case 'temporary_ban':
        return 'Temporary Ban';
      case 'pending':
      case 'pending_approval':
        return 'Application Pending';
      case 'pending_reapproval':
        return 'Pending Re-approval';
      case 'rejected':
        return 'Application Rejected';
      default:
        return 'New User';
    }
  }

  String _getStatusSubtitle() {
    if (_userStatus == null) return '';

    final status = _userStatus!['status'] ?? 'pending';
    switch (status) {
      case 'approved':
        final licensePlate = _userStatus!['licensePlate'] ?? 'N/A';
        final city = _userStatus!['city'] ?? '';
        final address = _userStatus!['address'] ?? '';

        // Show license plate and location
        String subtitle = 'Plate: $licensePlate';
        if (city.isNotEmpty) {
          subtitle += ' • $city';
        } else if (address.isNotEmpty) {
          subtitle += ' • $address';
        }
        return subtitle;
      case 'suspended':
        if (_userStatus!['permanentlyBanned'] == true) {
          return 'Contact XICAR office';
        }
        return 'Low Rating - Action Required';
      case 'temporary_ban':
        return '24-Hour Cooldown Active';
      case 'pending':
      case 'pending_approval':
        return 'Under Review';
      case 'pending_reapproval':
        return 'Updated Docs Under Review';
      case 'rejected':
        return 'Resubmit Required';
      default:
        return 'Complete Application';
    }
  }

  String _getStatusDescription() {
    if (_userStatus == null) return '';

    final status = _userStatus!['status'] ?? 'pending';
    switch (status) {
      case 'approved':
        // Use calculated rating from RatingsAndReview collection
        final rating = _calculatedRating;
        final reviewCount = _totalReviews;
        final reviewText = reviewCount > 0
            ? '($reviewCount reviews)'
            : '(No reviews yet)';
        return '⭐ ${rating.toStringAsFixed(1)} $reviewText';
      case 'suspended':
        if (_userStatus!['permanentlyBanned'] == true) {
          final count = _userStatus!['suspensionCount'] ?? 0;
          return 'Banned after $count suspensions';
        }
        return 'Visit XICAR office to reactivate';
      case 'temporary_ban':
        final tempBanUntil = _userStatus!['tempBanUntil'];
        if (tempBanUntil != null) {
          final DateTime banEnd;
          if (tempBanUntil is Timestamp) {
            banEnd = tempBanUntil.toDate();
          } else {
            banEnd = DateTime.now().add(Duration(hours: 24));
          }
          final remaining = banEnd.difference(DateTime.now());
          if (remaining.isNegative) {
            return 'Ban expired - refreshing...';
          }
          final hours = remaining.inHours;
          final minutes = remaining.inMinutes % 60;
          return '⏳ ${hours}h ${minutes}m remaining';
        }
        return 'Cooldown period active';
      case 'pending':
      case 'pending_approval':
        return 'Please wait for approval';
      case 'pending_reapproval':
        return 'Awaiting re-approval';
      case 'rejected':
        return 'Check requirements';
      default:
        return 'Submit documents';
    }
  }

  Widget _buildStatusAction() {
    if (_userStatus == null) {
      return SizedBox();
    }

    final status = _userStatus!['status'] ?? 'pending';

    if (status == 'approved') {
      // Show ON/OFF duty toggle for approved drivers
      return Column(
        children: [
          if (_isTogglingOnline)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            )
          else
            Switch(
              value: _isOnline,
              onChanged: (value) {
                _toggleOnlineStatus();
              },
              activeThumbColor: Colors.white,
              activeTrackColor: Colors.green[300],
              inactiveThumbColor: Colors.grey,
              inactiveTrackColor: Colors.grey[300],
            ),
          Text(
            _isTogglingOnline
                ? 'LOADING'
                : (_isOnline ? 'ONLINE\nNOW' : 'OFFLINE'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      );
    } else if (status == 'suspended') {
      return GestureDetector(
        onTap: _showSuspensionWarning,
        child: Column(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.yellow, size: 28),
            Text(
              'SUSPENDED',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.yellow,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    } else {
      // Show Submit Application button for pending/rejected
      return ElevatedButton(
        onPressed: () {
          // Navigate to application screen
          _showApplicationDialog();
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: _getStatusCardColor(),
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: Text(
          'SUBMIT\nAPPLICATION',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
        ),
      );
    }
  }

  // 🔥 APPROVED DRIVER CARD — Shows picture, name, plate, body number, color, model
  Widget _buildApprovedDriverCard() {
    final profileUrl = _userStatus!['profileImageUrl'] as String?;
    final name = _userStatus!['fullName'] ?? _userStatus!['name'] ?? 'Driver';
    final plate = _userStatus!['licensePlate'] ?? 'N/A';
    final bodyNumber = _userStatus!['bodyNumber'] ?? 'N/A';
    final color = _userStatus!['vehicleColor'] ?? 'N/A';
    final model = _userStatus!['vehicleType'] ?? 'N/A';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Top row: Picture + Name + Online toggle
        Row(
          children: [
            // Profile picture
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withOpacity(0.5),
                  width: 2,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: (profileUrl != null && profileUrl.isNotEmpty)
                    ? Image.network(
                        profileUrl,
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.person,
                          color: Color(0xFF1E40AF),
                          size: 30,
                        ),
                      )
                    : Icon(Icons.person, color: Color(0xFF1E40AF), size: 30),
              ),
            ),
            SizedBox(width: 12),
            // Name + rating
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 2),
                  Text(
                    _getStatusDescription(),
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
            // Online/offline toggle
            _buildStatusAction(),
          ],
        ),
        SizedBox(height: 8),
        // Collapsible vehicle details toggle
        GestureDetector(
          onTap: () {
            setState(() {
              _isVehicleDetailsExpanded = !_isVehicleDetailsExpanded;
            });
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _isVehicleDetailsExpanded ? 'Hide Details' : 'Show Details',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(width: 4),
              AnimatedRotation(
                turns: _isVehicleDetailsExpanded ? 0.5 : 0,
                duration: Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                child: Icon(
                  Icons.keyboard_arrow_down,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ],
          ),
        ),
        // Vehicle details grid with smooth animation
        AnimatedSize(
          duration: Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          child: _isVehicleDetailsExpanded
              ? Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: AnimatedOpacity(
                    opacity: _isVehicleDetailsExpanded ? 1.0 : 0.0,
                    duration: Duration(milliseconds: 250),
                    child: Container(
                      padding: EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          _buildVehicleDetail(
                            Icons.confirmation_number_outlined,
                            'Plate',
                            plate,
                          ),
                          _buildVehicleDivider(),
                          _buildVehicleDetail(Icons.tag, 'Body #', bodyNumber),
                          _buildVehicleDivider(),
                          _buildVehicleDetail(
                            Icons.palette_outlined,
                            'Color',
                            color,
                          ),
                          _buildVehicleDivider(),
                          _buildVehicleDetail(
                            Icons.directions_car_outlined,
                            'Type',
                            model,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildVehicleDetail(IconData icon, String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, color: Colors.white70, size: 16),
          SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: Colors.white54,
              fontSize: 9,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildVehicleDivider() {
    return Container(
      width: 1,
      height: 30,
      color: Colors.white.withOpacity(0.2),
    );
  }

  void _showSuspensionWarning() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.block, color: Colors.red[900], size: 28),
            SizedBox(width: 8),
            Text(
              'Account Suspended',
              style: TextStyle(
                color: Colors.red[900],
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _userStatus?['suspensionReason'] ??
                  'Your account has been suspended due to low ratings.',
              style: TextStyle(fontSize: 16),
            ),
            SizedBox(height: 8),
            if (_userStatus?['suspensionCount'] != null)
              Text(
                'Suspension count: ${_userStatus!['suspensionCount']}/2',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.orange[800],
                  fontWeight: FontWeight.w600,
                ),
              ),
            SizedBox(height: 12),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.red[200]!),
              ),
              child: Row(
                children: [
                  Icon(Icons.location_on, color: Colors.red[700]),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Please visit the nearest XICAR office to discuss your account reactivation.',
                      style: TextStyle(fontSize: 14, color: Colors.red[900]),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'I Understand',
              style: TextStyle(
                color: Colors.red[900],
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showTempBanWarning() {
    final tempBanUntil = _userStatus?['tempBanUntil'];
    String remainingText = '24 hours';
    if (tempBanUntil != null) {
      final DateTime banEnd;
      if (tempBanUntil is Timestamp) {
        banEnd = tempBanUntil.toDate();
      } else {
        banEnd = DateTime.now().add(Duration(hours: 24));
      }
      final remaining = banEnd.difference(DateTime.now());
      if (!remaining.isNegative) {
        final hours = remaining.inHours;
        final minutes = remaining.inMinutes % 60;
        remainingText = '${hours}h ${minutes}m';
      } else {
        remainingText = 'expiring soon';
      }
    }
    final suspensionCount = _userStatus?['suspensionCount'] ?? 0;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.hourglass_top, color: Colors.orange[800], size: 28),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Temporary Ban',
                style: TextStyle(
                  color: Colors.orange[800],
                  fontWeight: FontWeight.bold,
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
              'Your account has been reactivated but you have a 24-hour cooldown period before you can go online again.',
              style: TextStyle(fontSize: 16),
            ),
            SizedBox(height: 12),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orange[200]!),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(Icons.timer, color: Colors.orange[700]),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Time remaining: $remainingText',
                          style: TextStyle(
                            fontSize: 16,
                            color: Colors.orange[900],
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.star, color: Colors.green[700]),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Your rating has been reset to 5.0 ⭐',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.green[800],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(height: 12),
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red[50],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '⚠️ Warning $suspensionCount/2: If you get suspended again, your account will be permanently banned.',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.red[800],
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'I Understand',
              style: TextStyle(
                color: Colors.orange[800],
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showVehicleRegistrationExpiredWarning() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.car_crash_rounded, color: Colors.red[700], size: 28),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Vehicle Registration Expired',
                style: TextStyle(
                  color: Colors.red[700],
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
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
              'Your vehicle registration has expired (7 years since registration date). You cannot go online until your registration is renewed.',
              style: TextStyle(fontSize: 15),
            ),
            SizedBox(height: 12),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.red[200]!),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: Colors.red[700],
                        size: 20,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'What to do:',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.red[900],
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Text(
                    '1. Renew your vehicle registration\n2. Update your application with the new registration date\n3. Wait for admin approval',
                    style: TextStyle(fontSize: 13, color: Colors.red[800]),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => DocumentSubmissionPage()),
              );
            },
            child: Text(
              'Update Application',
              style: TextStyle(
                color: Color(0xFF1E40AF),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Close', style: TextStyle(color: Colors.grey[600])),
          ),
        ],
      ),
    );
  }

  void _showPermanentBanWarning() {
    final suspensionCount = _userStatus?['suspensionCount'] ?? 0;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.gavel, color: Colors.purple[900], size: 28),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Permanently Banned',
                style: TextStyle(
                  color: Colors.purple[900],
                  fontWeight: FontWeight.bold,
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
              'Your account has been permanently banned after $suspensionCount suspensions.',
              style: TextStyle(fontSize: 16),
            ),
            SizedBox(height: 12),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.purple[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.purple[200]!),
              ),
              child: Row(
                children: [
                  Icon(Icons.location_on, color: Colors.purple[700]),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Only the XICAR admin can lift this ban. Please visit the XICAR office to appeal.',
                      style: TextStyle(fontSize: 14, color: Colors.purple[900]),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'I Understand',
              style: TextStyle(
                color: Colors.purple[900],
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Timer? _tempBanCheckTimer;

  void _startTempBanExpiryCheck() {
    _tempBanCheckTimer?.cancel();
    // Check every minute if temp ban has expired
    _tempBanCheckTimer = Timer.periodic(Duration(minutes: 1), (_) {
      if (_userStatus != null) {
        _checkAndAutoLiftTempBan(_userStatus!);
      }
    });
  }

  Future<void> _checkAndAutoLiftTempBan(Map<String, dynamic> data) async {
    final tempBanUntil = data['tempBanUntil'];
    if (tempBanUntil == null) return;

    final DateTime banEnd;
    if (tempBanUntil is Timestamp) {
      banEnd = tempBanUntil.toDate();
    } else {
      return;
    }

    if (DateTime.now().isAfter(banEnd)) {
      _tempBanCheckTimer?.cancel();

      // Auto-transition to approved status
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        try {
          await FirebaseFirestore.instance
              .collection('riders')
              .doc(user.uid)
              .update({'status': 'approved', 'tempBanUntil': null});
        } catch (e) {}
      }
    } else {
      // Refresh UI to update countdown
      if (mounted) setState(() {});
    }
  }

  void _showApplicationDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Submit Application'),
        content: Text(
          'Please go to Settings to complete your driver application with required documents.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Live card that appears whenever this driver has an active trip, letting
  /// them resume navigation after pressing back. Hidden when there's no active
  /// booking. Works whether the driver is online or offline.
  Widget _buildOngoingRideCard() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('bookings')
          .where('riderId', isEqualTo: user.uid)
          .where(
            'status',
            whereIn: [
              'accepted',
              'arrived',
              'picked_up',
              'in_progress',
              'scheduled_accepted',
            ],
          )
          .limit(1)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const SizedBox.shrink();
        }
        final doc = snapshot.data!.docs.first;
        final data = doc.data() as Map<String, dynamic>;
        final booking = {...data, 'id': doc.id};
        final passenger = (data['userName'] ?? 'Passenger').toString();
        final status = (data['status'] ?? '').toString();
        final dest = (data['destination'] ?? data['pickupLocation'] ?? '')
            .toString();
        final headingToPickup =
            status == 'accepted' ||
            status == 'arrived' ||
            status == 'scheduled_accepted';
        final phaseLabel = headingToPickup
            ? 'Heading to pickup'
            : 'Trip in progress';

        return GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => NavigationPage(booking: booking),
              ),
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF1B873F),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.25),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.navigation_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Ongoing ride · $phaseLabel',
                        style: const TextStyle(
                          color: Color(0xFFD1FAE5),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        passenger,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (dest.isNotEmpty)
                        Text(
                          'To $dest',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Text(
                        'Resume',
                        style: TextStyle(
                          color: Color(0xFF1B873F),
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: Color(0xFF1B873F),
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Google Maps
          SizedBox(
            height: MediaQuery.of(context).size.height,
            child: gmaps.GoogleMap(
              initialCameraPosition: gmaps.CameraPosition(
                target: _currentPosition != null
                    ? gmaps.LatLng(
                        _currentPosition!.latitude,
                        _currentPosition!.longitude,
                      )
                    : const gmaps.LatLng(14.5547, 121.0244), // Manila default
                zoom: 13.0,
              ),
              onMapCreated: _onGoogleMapCreated,
              myLocationEnabled: false,
              markers: _driverMarkers,
              myLocationButtonEnabled: false, // We have our own button
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              circles: _heatmapCircles,
            ),
          ),

          // Ongoing-ride card — shows when the driver has an active trip but
          // has backed out of the navigation screen, so they can jump back in.
          Positioned(
            bottom: 30,
            left: 20,
            right: 20,
            child: _buildOngoingRideCard(),
          ),

          // Top Status Card
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 20,
            right: 20,
            child: Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _getStatusCardColor(),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: _loadingUserStatus
                  ? Center(
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : (_userStatus != null &&
                        _userStatus!['status'] == 'approved')
                  ? _buildApprovedDriverCard()
                  : Row(
                      children: [
                        Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(child: _getStatusIcon()),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _getStatusTitle(),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                _getStatusSubtitle(),
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                _getStatusDescription(),
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _buildStatusAction(),
                      ],
                    ),
            ),
          ),

          // Suspension / Temp Ban / Permanent Ban Banner
          if (_userStatus != null &&
              (_userStatus!['status'] == 'suspended' ||
                  _userStatus!['status'] == 'temporary_ban'))
            Positioned(
              top: MediaQuery.of(context).padding.top + 120,
              left: 20,
              right: 20,
              child: GestureDetector(
                onTap: () {
                  if (_userStatus!['permanentlyBanned'] == true) {
                    _showPermanentBanWarning();
                  } else if (_userStatus!['status'] == 'temporary_ban') {
                    _showTempBanWarning();
                  } else {
                    _showSuspensionWarning();
                  }
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: _userStatus!['permanentlyBanned'] == true
                        ? Colors.purple[50]
                        : _userStatus!['status'] == 'temporary_ban'
                        ? Colors.orange[50]
                        : Colors.red[50],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _userStatus!['permanentlyBanned'] == true
                          ? Colors.purple[300]!
                          : _userStatus!['status'] == 'temporary_ban'
                          ? Colors.orange[300]!
                          : Colors.red[300]!,
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color:
                            (_userStatus!['permanentlyBanned'] == true
                                    ? Colors.purple
                                    : _userStatus!['status'] == 'temporary_ban'
                                    ? Colors.orange
                                    : Colors.red)
                                .withOpacity(0.15),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _userStatus!['permanentlyBanned'] == true
                            ? Icons.gavel
                            : _userStatus!['status'] == 'temporary_ban'
                            ? Icons.hourglass_top
                            : Icons.warning_amber_rounded,
                        color: _userStatus!['permanentlyBanned'] == true
                            ? Colors.purple[700]
                            : _userStatus!['status'] == 'temporary_ban'
                            ? Colors.orange[700]
                            : Colors.red[700],
                        size: 24,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _userStatus!['permanentlyBanned'] == true
                              ? 'Your account has been permanently banned. Tap for details.'
                              : _userStatus!['status'] == 'temporary_ban'
                              ? 'You are on a 24-hour cooldown. Tap for details.'
                              : 'Your account is suspended due to low ratings. Tap for details.',
                          style: TextStyle(
                            color: _userStatus!['permanentlyBanned'] == true
                                ? Colors.purple[900]
                                : _userStatus!['status'] == 'temporary_ban'
                                ? Colors.orange[900]
                                : Colors.red[900],
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: _userStatus!['permanentlyBanned'] == true
                            ? Colors.purple[700]
                            : _userStatus!['status'] == 'temporary_ban'
                            ? Colors.orange[700]
                            : Colors.red[700],
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Heatmap Toggle Button
          Positioned(
            right: 20,
            bottom: 340,
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: _showHeatmap ? Color(0xFF1E40AF) : Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: IconButton(
                onPressed: _toggleHeatmap,
                icon: Icon(
                  Icons.map,
                  color: _showHeatmap ? Colors.white : Color(0xFF1E40AF),
                ),
              ),
            ),
          ),

          // My Location Button
          Positioned(
            right: 20,
            bottom: 270,
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: IconButton(
                onPressed: () async {
                  // Re-enable follow mode and recenter on a FRESH GPS fix.
                  _followDriver = true;
                  await _getCurrentLocation();
                  if (_currentPosition != null) {
                    _updateDriverMarker(_currentPosition!);
                  }
                },
                icon: Icon(Icons.my_location, color: Color(0xFF1E40AF)),
              ),
            ),
          ),

          // QR Scanner Button (restored)
          Positioned(
            right: 20,
            bottom: 210,
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: IconButton(
                onPressed: _openQrScanner,
                icon: Icon(Icons.qr_code_scanner, color: Color(0xFF1E40AF)),
              ),
            ),
          ),

          // Heatmap Legend
          if (_showHeatmap)
            Positioned(
              left: 20,
              top: MediaQuery.of(context).padding.top + 20,
              child: Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Order Density',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFF1E40AF),
                      ),
                    ),
                    SizedBox(height: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: Colors.green,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 6),
                        Text('Low', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: Colors.orange,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 6),
                        Text('Medium', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 6),
                        Text('High', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),

      // Bottom Navigation Bar
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 10,
              offset: Offset(0, -5),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: (index) {
            setState(() {
              _currentIndex = index;
            });

            // Navigate to different screens based on index
            switch (index) {
              case 0:
                // Home - already on this page
                break;
              case 1:
                // Wallet
                Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (context) => WalletPage()));
                // Reset to home tab after navigation
                setState(() {
                  _currentIndex = 0;
                });
                break;
              case 2:
                // History
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (context) => BookingHistoryPage()),
                );
                // Reset to home tab after navigation
                setState(() {
                  _currentIndex = 0;
                });
                break;
              case 3:
                // Earnings
                Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (context) => EarningsPage()));
                // Reset to home tab after navigation
                setState(() {
                  _currentIndex = 0;
                });
                break;
              case 4:
                // Settings
                Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (context) => SettingsPage()));
                // Reset to home tab after navigation
                setState(() {
                  _currentIndex = 0;
                });
                break;
            }
          },
          type: BottomNavigationBarType.fixed,
          backgroundColor: Colors.white,
          selectedItemColor: Color(0xFF1E40AF),
          unselectedItemColor: Colors.grey[400],
          selectedLabelStyle: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelStyle: TextStyle(fontSize: 11),
          items: [
            BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
            BottomNavigationBarItem(
              icon: Icon(Icons.account_balance_wallet),
              label: 'Wallet',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.history),
              label: 'History',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.trending_up),
              label: 'Earnings',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _acceptBooking(Map<String, dynamic> booking) async {
    final bookingId = booking['id'];
    final bookingType = booking['bookingType'] ?? 'now';
    final bool isQuietRide = booking['quietRide'] ?? false;

    // Set loading state
    setState(() {
      _isAcceptingBooking = true;
    });

    try {
      // Check if user is online first
      if (!_isOnline) {
        _showErrorDialog(
          'Go Online First',
          'You must be online to accept bookings. Please toggle the online switch first.',
        );
        setState(() {
          _isAcceptingBooking = false;
        });
        return;
      }

      // Get current user
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        _showErrorDialog('Error', 'User not logged in');
        setState(() {
          _isAcceptingBooking = false;
        });
        return;
      }

      // CHECK WALLET + ACTIVE BOOKINGS + RIDER DATA in parallel for speed
      final walletAndActiveCheckFuture = Future.wait([
        FirebaseFirestore.instance.collection('riders').doc(user.uid).get(),
        FirebaseFirestore.instance
            .collection('bookings')
            .where('riderId', isEqualTo: user.uid)
            .where(
              'status',
              whereIn: [
                'accepted',
                'picked_up',
                'in_progress',
                'arrived',
                'scheduled_accepted',
              ],
            )
            .limit(1)
            .get(),
      ]);

      final results = await walletAndActiveCheckFuture;
      final riderDoc = results[0] as DocumentSnapshot;
      final activeBookings = results[1] as QuerySnapshot;

      // Check rider exists
      if (!riderDoc.exists) {
        _showErrorDialog('Error', 'Rider profile not found');
        setState(() {
          _isAcceptingBooking = false;
        });
        return;
      }

      final riderData = riderDoc.data() as Map<String, dynamic>;

      // Check if user is approved (using already-fetched rider data)
      if (riderData['status'] != 'approved') {
        _showErrorDialog(
          'Application Pending',
          'Your application is still pending approval. You cannot accept bookings yet.',
        );
        setState(() {
          _isAcceptingBooking = false;
        });
        return;
      }

      // Check wallet balance — only block cash bookings
      final walletBalance = (riderData['availableBalance'] ?? 0.0).toDouble();
      final bookingPaymentMethod = (booking['paymentMethod'] ?? 'cash')
          .toString()
          .toLowerCase();
      if (walletBalance < 50.0 && bookingPaymentMethod == 'cash') {
        setState(() {
          _isAcceptingBooking = false;
        });
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.orange,
                  size: 28,
                ),
                SizedBox(width: 12),
                Text('Low Wallet Balance'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your wallet balance is too low to accept cash bookings.',
                  style: TextStyle(fontSize: 16),
                ),
                SizedBox(height: 12),
                Container(
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Current Balance:',
                            style: TextStyle(fontWeight: FontWeight.w500),
                          ),
                          Text(
                            '₱${walletBalance.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.red,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Minimum Required:',
                            style: TextStyle(fontWeight: FontWeight.w500),
                          ),
                          Text(
                            '₱50.00',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.green,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 12),
                Text(
                  'Please top up your wallet to accept cash bookings.',
                  style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFF1E40AF),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  'Top Up Wallet',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        );

        return; // Stop the acceptance process
      }

      // CHECK AUDIO PROTECTION — disabled for testing, re-enable before release
      // final audioEnabled = riderData['audioProtectionEnabled'] == true;
      // if (!audioEnabled) { ... }

      // 🚫 SINGLE BOOKING ONLY — block if driver already has an active booking
      if (activeBookings.docs.isNotEmpty) {
        setState(() {
          _isAcceptingBooking = false;
        });
        _showActiveBookingReminder();
        return;
      }

      // � Show "Accepting Booking..." loading modal IMMEDIATELY so driver sees feedback
      Navigator.of(context).pop(); // Close the booking list modal first
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => WillPopScope(
          onWillPop: () async => false,
          child: Dialog(
            backgroundColor: Colors.transparent,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              padding: EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Color(0xFF1E40AF),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Color(0xFF1E40AF).withOpacity(0.3),
                          blurRadius: 20,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        strokeWidth: 3,
                      ),
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    'Accepting Booking...',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E40AF),
                    ),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Please wait while we secure your ride',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: Colors.grey[600],
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // 🔥 Accept directly via Firestore transaction (no Cloud Function hop)
      try {
        await LocalAcceptBooking.accept(
          bookingId: bookingId,
          driverId: user.uid,
          isNearOrder: false,
          bookingType: bookingType,
          vehicleColor: (riderData['vehicleColor'] ?? '').toString(),
          ltfrbCaseNumber: (riderData['ltfrbCaseNumber'] ?? '').toString(),
          driverRating: _calculatedRating,
          driverTotalReviews: _totalReviews,
        );
      } catch (e) {
        // 🔥 Close the loading modal before showing error
        if (mounted) Navigator.of(context, rootNavigator: true).pop();
        final errorMsg = e.toString().contains('already')
            ? 'This booking has already been taken by another driver.'
            : 'Failed to accept booking. Please try again.';
        _showErrorDialog('Error', errorMsg);
        setState(() {
          _isAcceptingBooking = false;
        });
        return;
      }

      // Create chat document + show notification in parallel (fire-and-forget)
      FirebaseFirestore.instance.collection('messages').doc(bookingId).set({
        'bookingId': bookingId,
        'driverId': user.uid,
        'userId': booking['userId'] ?? '',
        'userName': booking['userName'] ?? 'Unknown User',
        'userProfileImage': booking['userProfileImage'] ?? '',
        'participants': [user.uid, booking['userId'] ?? ''],
        'lastMessage': 'Booking accepted! Chat is now available.',
        'lastMessageTime': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // 🔔 SHOW CUSTOM NOTIFICATION FOR ACCEPTED BOOKING (fire-and-forget)
      _showBookingAcceptedNotification(booking);

      // Handle different booking types
      if (bookingType == 'later' || booking['bookingType'] == 'scheduled') {
        // For scheduled bookings - close loading modal, show success
        if (mounted) Navigator.of(context, rootNavigator: true).pop();
        await _showScheduledBookingSuccess(booking);
      } else {
        // For immediate bookings - close loading modal, then navigate
        if (mounted) Navigator.of(context, rootNavigator: true).pop();

        // Show quiet ride warning if requested
        if (isQuietRide) {
          await _showQuietRideWarning(booking);
        } else {
          // Show "Booking Accepted" loading modal before navigating
          await _showBookingAcceptedModal(booking);
        }
      }
    } catch (e) {
      // 🔥 Close loading modal on error
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      _showErrorDialog('Error', 'Failed to accept booking. Please try again.');
    } finally {
      // Reset loading state
      setState(() {
        _isAcceptingBooking = false;
      });
    }
  }

  // 🔔 CUSTOM NOTIFICATION FOR ACCEPTED BOOKING
  Future<void> _showBookingAcceptedNotification(
    Map<String, dynamic> booking,
  ) async {
    try {
      final pickupLocation = booking['pickupLocation'] ?? 'Unknown location';
      final stopDestination = booking['stopDestination'];
      final destination = booking['destination'] ?? 'Unknown destination';
      final fare = booking['fare']?.toStringAsFixed(2) ?? '0.00';

      // Build bigText with stop if it exists
      String bigText = 'Pickup: $pickupLocation\n';
      if (stopDestination != null && stopDestination.toString().isNotEmpty) {
        bigText += 'Stop: $stopDestination\n';
      }
      bigText += 'Destination: $destination\nFare: ₱$fare';

      final AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
            'booking_channel',
            'Booking Notifications',
            channelDescription: 'Notifications for new bookings and updates',
            importance: Importance.max,
            priority: Priority.high,
            showWhen: true,
            enableVibration: true,
            playSound: true,
            color: Color(0xFF1E40AF),
            colorized: true,
            icon: '@mipmap/launcher_icon',
            largeIcon: DrawableResourceAndroidBitmap('@mipmap/launcher_icon'),
            styleInformation: BigTextStyleInformation(
              bigText,
              contentTitle: 'XICAR TAXI - Booking In Progress',
              summaryText: 'Tap to view details',
            ),
          );

      NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      );

      await flutterLocalNotificationsPlugin.show(
        booking['id'].hashCode, // Unique ID based on booking ID
        '🚕 XICAR TAXI - Booking Accepted!',
        'A new ride is now in progress. Navigate to pickup location.',
        notificationDetails,
        payload: booking['id'],
      );
    } catch (e) {}
  }

  Future<void> _showBookingAcceptedModal(Map<String, dynamic> booking) async {
    // Show the "Booking Accepted" loading modal
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => WillPopScope(
        onWillPop: () async => false,
        child: Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            padding: EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Animated check icon
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Color(0xFF1E40AF),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0xFF1E40AF).withOpacity(0.3),
                        blurRadius: 20,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: Colors.white,
                    size: 48,
                  ),
                ),

                SizedBox(height: 20),

                Text(
                  'Booking Accepted!',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E40AF),
                  ),
                ),

                SizedBox(height: 12),

                Text(
                  'Please wait, generating the best route...',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.grey[600],
                    height: 1.4,
                  ),
                ),

                SizedBox(height: 24),

                // Loading indicator
                SizedBox(
                  width: 40,
                  height: 40,
                  child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Color(0xFF1E40AF),
                    ),
                    strokeWidth: 3,
                  ),
                ),

                SizedBox(height: 16),

                Text(
                  'Preparing navigation...',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[500],
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Wait 1 second for the modal to show, then navigate
    await Future.delayed(Duration(seconds: 1));

    // Close the modal
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }

    // Navigate to NavigationPage
    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => NavigationPage(booking: booking),
        ),
      );
    }
  }

  Future<void> _showQuietRideWarning(Map<String, dynamic> booking) async {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        elevation: 0,
        backgroundColor: Colors.transparent,
        child: Container(
          padding: EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 20,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.volume_off_rounded,
                  color: Colors.orange,
                  size: 40,
                ),
              ),
              SizedBox(height: 20),

              // Title
              Text(
                'Quiet Ride Request',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E40AF),
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 12),

              // Subtitle
              Text(
                'The customer prefers a peaceful journey',
                style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 24),

              // Guidelines Card
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.orange.withOpacity(0.2),
                    width: 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          color: Colors.orange,
                          size: 20,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Please Remember',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Color(0xFF1E40AF),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 16),
                    _buildGuidelineItem(
                      icon: Icons.volume_off,
                      text: 'Keep conversation to a minimum',
                    ),
                    SizedBox(height: 12),
                    _buildGuidelineItem(
                      icon: Icons.radio_button_checked,
                      text: 'Lower radio volume or turn it off',
                    ),
                    SizedBox(height: 12),
                    _buildGuidelineItem(
                      icon: Icons.phone_disabled,
                      text: 'Avoid phone calls unless necessary',
                    ),
                    SizedBox(height: 12),
                    _buildGuidelineItem(
                      icon: Icons.directions_car,
                      text: 'Focus on safe & smooth driving',
                    ),
                  ],
                ),
              ),
              SizedBox(height: 24),

              // Action Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    // Continue to navigation
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => NavigationPage(booking: booking),
                      ),
                    );

                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Navigation started. Drive safely!'),
                        backgroundColor: Colors.green,
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Color(0xFF1E40AF),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    'Got it, Start Navigation',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGuidelineItem({required IconData icon, required String text}) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.orange),
        SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey[700],
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showScheduledBookingSuccess(
    Map<String, dynamic> booking,
  ) async {
    // Request notification permission for scheduled bookings
    await _requestNotificationPermission();

    // Format the scheduled time
    String scheduledTimeText = 'Not specified';
    if (booking['scheduledDateTime'] != null) {
      if (booking['scheduledDateTime'] is Timestamp) {
        final scheduledDateTime = (booking['scheduledDateTime'] as Timestamp)
            .toDate();
        scheduledTimeText =
            '${scheduledDateTime.month}/${scheduledDateTime.day}/${scheduledDateTime.year} ${scheduledDateTime.hour}:${scheduledDateTime.minute.toString().padLeft(2, '0')}';
      }
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text('Scheduled Booking Accepted!'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('You have successfully accepted this scheduled booking.'),
            SizedBox(height: 8),
            Text('Scheduled Time: $scheduledTimeText'),
            SizedBox(height: 8),
            Text('Pickup: ${booking['pickupLocation'] ?? 'Not specified'}'),
            SizedBox(height: 8),
            Text('Destination: ${booking['destination'] ?? 'Not specified'}'),
            SizedBox(height: 8),
            Text(
              'You will receive a notification when it\'s time to start the ride.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _requestNotificationPermission() async {
    try {
      // Request notification permission
      final status = await Permission.notification.request();

      if (status.isGranted) {
        // Here you would typically register the device token with your backend
        // for scheduled booking notifications
        await _registerDeviceForNotifications();
      } else if (status.isPermanentlyDenied) {
        // Show dialog to guide user to settings
        await _showNotificationSettingsDialog();
      } else {
        // Show a snackbar or dialog explaining why notifications are needed
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Notifications are needed for scheduled bookings. You can enable them in settings.',
            ),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () async {
                await openAppSettings();
              },
            ),
          ),
        );
      }
    } catch (e) {}
  }

  Future<void> _registerDeviceForNotifications() async {
    try {
      // Get the device token for FCM
      final fcmToken = await FirebaseMessaging.instance.getToken();

      if (fcmToken != null) {
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          // Store the FCM token in the rider's document
          await FirebaseFirestore.instance
              .collection('riders')
              .doc(user.uid)
              .update({
                'fcmToken': fcmToken,
                'notificationsEnabled': true,
                'tokenUpdatedAt': FieldValue.serverTimestamp(),
              });
        }
      } else {}
    } catch (e) {}
  }

  Future<void> _showNotificationSettingsDialog() async {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Enable Notifications'),
        content: Text(
          'Notifications are required for scheduled bookings. '
          'Please enable notifications in your device settings to receive '
          'reminders when it\'s time to start your ride.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await openAppSettings();
            },
            child: Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  // Show friendly blue reminder when driver tries to accept while having active booking
  void _showActiveBookingReminder() {
    showDialog(
      context: context,
      barrierColor: Colors.transparent, // Transparent barrier for blur effect
      barrierDismissible: true,
      builder: (context) => BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: 5.0,
          sigmaY: 5.0,
        ), // Blur the background
        child: _ActiveBookingReminderDialog(),
      ),
    );
  }

  // 🔥 Calculate distance between two coordinates (Haversine formula)
  double _calculateDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const double earthRadius = 6371; // Earth's radius in km

    final dLat = _degreesToRadians(lat2 - lat1);
    final dLon = _degreesToRadians(lon2 - lon1);

    final a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(_degreesToRadians(lat1)) *
            cos(_degreesToRadians(lat2)) *
            sin(dLon / 2) *
            sin(dLon / 2);

    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadius * c;
  }

  double _degreesToRadians(double degrees) {
    return degrees * pi / 180;
  }
}

// Friendly blue reminder dialog widget
class _ActiveBookingReminderDialog extends StatefulWidget {
  @override
  _ActiveBookingReminderDialogState createState() =>
      _ActiveBookingReminderDialogState();
}

class _ActiveBookingReminderDialogState
    extends State<_ActiveBookingReminderDialog>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      duration: Duration(milliseconds: 400),
      vsync: this,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );

    _scaleAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

    _controller.forward();

    // Auto-dismiss after 3 seconds
    Future.delayed(Duration(seconds: 3), () {
      if (mounted) {
        _controller.reverse().then((_) {
          if (mounted) {
            Navigator.of(context).pop();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            constraints: BoxConstraints(maxWidth: 340),
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1E3A8A), Color(0xFF3B82F6)],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue.withOpacity(0.3),
                  blurRadius: 20,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: Duration(milliseconds: 600),
                  curve: Curves.elasticOut,
                  builder: (context, value, child) {
                    return Transform.scale(
                      scale: value,
                      child: Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.info_outline,
                          size: 48,
                          color: Colors.white,
                        ),
                      ),
                    );
                  },
                ),
                SizedBox(height: 20),
                Text(
                  'Finish Current Booking',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 12),
                Text(
                  'You have an active booking in progress. Please complete it before accepting a new one.',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.9),
                    fontSize: 15,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      _controller.reverse().then((_) {
                        if (mounted) {
                          Navigator.of(context).pop();
                        }
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Color(0xFF1E3A8A),
                      padding: EdgeInsets.symmetric(vertical: 14),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'Got It',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BookingsModal extends StatefulWidget {
  final Function(Map<String, dynamic>) onAcceptBooking;
  final Function(String, String) onShowErrorDialog;
  final bool isAcceptingBooking;
  final String? riderCurrentCity;

  const BookingsModal({
    super.key,
    required this.onAcceptBooking,
    required this.onShowErrorDialog,
    required this.isAcceptingBooking,
    this.riderCurrentCity,
  });

  @override
  _BookingsModalState createState() => _BookingsModalState();
}

class _BookingsModalState extends State<BookingsModal> {
  List<Map<String, dynamic>> _availableBookings = [];
  bool _loadingBookings = true;
  StreamSubscription<QuerySnapshot>? _pendingBookingsStream;
  StreamSubscription<QuerySnapshot>? _scheduledBookingsStream;
  static final Set<String> _seenBookingIds =
      {}; // Track which bookings we've already shown (static to persist across modal opens)
  static final Map<String, String> _cityCache =
      {}; // Cache for reverse geocoding to prevent API rate limits
  static geo.Position? _lastKnownRiderPosition;
  double _pickupRadiusKm = 3.0; // Default pickup radius (max 3km from driver)
  geo.Position? _currentRiderPosition; // Store rider's current position

  // 🔥 CACHE: Store bookings and timestamps to avoid reloading
  static List<Map<String, dynamic>>? _cachedBookings;
  static DateTime? _cacheTimestamp;
  static const Duration _cacheDuration = Duration(
    seconds: 30,
  ); // Cache for 30 seconds

  @override
  void initState() {
    super.initState();

    // 🔥 Check if we have valid cached data
    if (_cachedBookings != null &&
        _cacheTimestamp != null &&
        DateTime.now().difference(_cacheTimestamp!) < _cacheDuration) {
      setState(() {
        _availableBookings = _cachedBookings!;
        _loadingBookings = false;
        _currentRiderPosition = _lastKnownRiderPosition;
      });
    }

    _fetchPickupRadiusSetting(); // Fetch radius setting first
    _getCurrentRiderLocation(); // Get rider's current location
    _setupRealtimeBookingListeners(); // Setup real-time listeners
  }

  // 🔥 NEW: Real-time booking listeners with instant notifications
  void _setupRealtimeBookingListeners() async {
    // Listen to PENDING bookings in real-time
    _pendingBookingsStream = FirebaseFirestore.instance
        .collection('bookings')
        .where('status', isEqualTo: 'pending')
        .where('riderId', isNull: true)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen((snapshot) async {
          // Track seen booking IDs (no notification here — notifications come from FCM only)
          for (var change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.added) {
              _seenBookingIds.add(change.doc.id);
            }
          }

          await _processBookingSnapshots(snapshot, 'immediate');
        }, onError: (error) { debugPrint('[DRIVER_BOOKINGS] stream error (often a missing Firestore index): $error'); });

    // Listen to SCHEDULED bookings in real-time
    final DateTime now = DateTime.now();
    _scheduledBookingsStream = FirebaseFirestore.instance
        .collection('bookings')
        .where('status', isEqualTo: 'scheduled')
        .where(
          'scheduledDateTime',
          isGreaterThanOrEqualTo: Timestamp.fromDate(
            now.subtract(Duration(hours: 1)),
          ),
        )
        .orderBy('scheduledDateTime', descending: false)
        .snapshots()
        .listen((snapshot) async {
          // Track seen booking IDs (no notification here — notifications come from FCM only)
          for (var change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.added) {
              _seenBookingIds.add(change.doc.id);
            }
          }

          await _processBookingSnapshots(snapshot, 'scheduled');
        }, onError: (error) { debugPrint('[DRIVER_BOOKINGS] stream error (often a missing Firestore index): $error'); });

    setState(() {
      _loadingBookings = false;
    });
  }

  // 🔔 Show instant notification when new booking arrives
  Future<void> _showNewBookingNotification(
    Map<String, dynamic> bookingData,
    String bookingId, {
    bool isScheduled = false,
  }) async {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      final pickupLocation =
          bookingData['pickupLocation'] ?? 'Unknown location';
      final fare = bookingData['fare']?.toStringAsFixed(2) ?? '0.00';

      const AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
            'booking_channel',
            'Booking Notifications',
            channelDescription: 'Notifications for new bookings',
            importance: Importance.max,
            priority: Priority.high,
            showWhen: true,
            enableVibration: true,
            playSound: true,
            sound: RawResourceAndroidNotificationSound('notification_sound'),
            color: Color(0xFF1E40AF),
            colorized: true,
            icon: '@mipmap/launcher_icon',
            largeIcon: DrawableResourceAndroidBitmap('@mipmap/launcher_icon'),
            fullScreenIntent: true,
            actions: [
              AndroidNotificationAction(
                'accept_booking',
                'Accept',
                showsUserInterface: true,
                cancelNotification: true,
              ),
              AndroidNotificationAction(
                'decline_booking',
                'Decline',
                cancelNotification: true,
              ),
            ],
          );

      const NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          categoryIdentifier: 'booking_actions',
        ),
      );

      // Build notification message with stop if it exists
      final stopDest = bookingData['stopDestination'];
      String notificationMessage = 'Pickup: $pickupLocation';
      if (stopDest != null && stopDest.toString().isNotEmpty) {
        notificationMessage += ' • Stop: $stopDest';
      }
      notificationMessage += ' • Fare: ₱$fare';

      await plugin.show(
        bookingId.hashCode,
        isScheduled
            ? '📅 New Scheduled Booking Available!'
            : '🚕 New Ride Request!',
        notificationMessage,
        notificationDetails,
        payload: bookingId,
      );
    } catch (e) {}
  }

  // Process booking snapshots from real-time streams
  Future<void> _processBookingSnapshots(
    QuerySnapshot snapshot,
    String bookingType,
  ) async {
    List<Map<String, dynamic>> processedBookings = [];

    for (var doc in snapshot.docs) {
      final data = doc.data() as Map<String, dynamic>;
      data['id'] = doc.id;
      data['bookingType'] = bookingType;

      // For scheduled bookings, filter by time
      if (bookingType == 'scheduled') {
        final scheduledTime = (data['scheduledDateTime'] as Timestamp?)
            ?.toDate();
        final now = DateTime.now();
        final oneHourFromNow = now.add(Duration(hours: 1));

        if (scheduledTime == null ||
            scheduledTime.isBefore(now) ||
            scheduledTime.isAfter(oneHourFromNow)) {
          continue; // Skip bookings outside 1-hour window
        }
      }

      // 🔥 Check if rider is within pickup radius
      final pickupLat = data['pickupLatitude'];
      final pickupLng = data['pickupLongitude'];

      if (pickupLat != null && pickupLng != null) {
        if (!_isWithinPickupRadius(
          pickupLat.toDouble(),
          pickupLng.toDouble(),
        )) {
          continue; // Skip bookings outside radius
        }
      }

      // Enrich with user data
      try {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(data['userId'])
            .get();

        if (userDoc.exists) {
          final userData = userDoc.data() as Map<String, dynamic>;
          data['userName'] =
              userData['name'] ?? userData['fullName'] ?? 'Unknown User';
          data['userPhone'] = userData['phone'] ?? '';
          data['userProfileImage'] = userData['profileImageUrl'] ?? '';
        }
      } catch (e) {
        data['userName'] = 'Unknown User';
        data['userPhone'] = '';
        data['userProfileImage'] = '';
      }

      // ...existing code for setting default pickup/destination...

      // Set default pickup/destination if missing
      if (data['pickupLocation'] == null ||
          data['pickupLocation'].toString().isEmpty) {
        if (data['pickupLatitude'] != null && data['pickupLongitude'] != null) {
          data['pickupLocation'] =
              '${data['pickupLatitude']}, ${data['pickupLongitude']}';
        } else {
          data['pickupLocation'] = 'Unknown pickup location';
        }
      }

      if (data['destination'] == null ||
          data['destination'].toString().isEmpty) {
        if (data['destinationLatitude'] != null &&
            data['destinationLongitude'] != null) {
          data['destination'] =
              '${data['destinationLatitude']}, ${data['destinationLongitude']}';
        } else {
          data['destination'] = 'Unknown destination';
        }
      }

      // Get pickup city for filtering (Using OSM Nominatim to prevent high cost in Google Maps API)
      if (data['pickupLatitude'] != null && data['pickupLongitude'] != null) {
        String cacheKey =
            '${data['pickupLatitude'].toStringAsFixed(3)},${data['pickupLongitude'].toStringAsFixed(3)}';
        if (_cityCache.containsKey(cacheKey)) {
          data['pickupCity'] = _cityCache[cacheKey];
        } else {
          try {
            final url =
                'https://nominatim.openstreetmap.org/reverse?format=json&lat=${data['pickupLatitude']}&lon=${data['pickupLongitude']}&zoom=10';
            final response = await http.get(
              Uri.parse(url),
              headers: {'User-Agent': 'XicarDriverApp/1.0'},
            );
            if (response.statusCode == 200) {
              final jsonResp = json.decode(response.body);
              final address = jsonResp['address'] ?? {};
              String city =
                  address['city'] ??
                  address['town'] ??
                  address['village'] ??
                  address['county'] ??
                  address['state'] ??
                  '';
              data['pickupCity'] = city;
              _cityCache[cacheKey] = city;
            } else {
              data['pickupCity'] = '';
            }
          } catch (e) {
            data['pickupCity'] = '';
          }
        }
      }

      processedBookings.add(data);
    }

    // Filter by rider's current city
    List<Map<String, dynamic>> filteredBookings = processedBookings;
    if (widget.riderCurrentCity != null &&
        widget.riderCurrentCity!.isNotEmpty) {
      filteredBookings = processedBookings.where((booking) {
        final pickupCity = booking['pickupCity'] ?? '';
        final isInSameCity =
            pickupCity.toLowerCase().contains(
              widget.riderCurrentCity!.toLowerCase(),
            ) ||
            widget.riderCurrentCity!.toLowerCase().contains(
              pickupCity.toLowerCase(),
            );
        return isInSameCity;
      }).toList();
    }

    // Update state with filtered bookings
    if (mounted) {
      setState(() {
        // Merge bookings from both streams
        if (bookingType == 'immediate') {
          _availableBookings.removeWhere(
            (b) => b['bookingType'] == 'immediate',
          );
        } else {
          _availableBookings.removeWhere(
            (b) => b['bookingType'] == 'scheduled',
          );
        }
        _availableBookings.addAll(filteredBookings);

        // Sort by creation time
        _availableBookings.sort((a, b) {
          final aTime =
              (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
          final bTime =
              (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
          return bTime.compareTo(aTime);
        });

        // 🔥 UPDATE CACHE
        _cachedBookings = List.from(_availableBookings);
        _cacheTimestamp = DateTime.now();
      });
    }
  }

  // NEW: Fetch pickup radius setting from Firestore
  Future<void> _fetchPickupRadiusSetting() async {
    try {
      final settingsDoc = await FirebaseFirestore.instance
          .collection('riderBookingSettings')
          .doc('RiderSettings')
          .get();

      if (settingsDoc.exists) {
        final data = settingsDoc.data() as Map<String, dynamic>;
        _pickupRadiusKm = data['pickupRadiusKm']?.toDouble() ?? 3.0;
      } else {}
    } catch (e) {}
  }

  // NEW: Get rider's current location
  Future<void> _getCurrentRiderLocation() async {
    try {
      geo.LocationPermission permission =
          await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
      }

      if (permission == geo.LocationPermission.whileInUse ||
          permission == geo.LocationPermission.always) {
        _currentRiderPosition = await geo.Geolocator.getCurrentPosition();
        _lastKnownRiderPosition = _currentRiderPosition;

        // Start listening to location changes
        geo.Geolocator.getPositionStream(
          locationSettings: geo.LocationSettings(
            accuracy: geo.LocationAccuracy.high,
            distanceFilter: 50, // Update every 50 meters
          ),
        ).listen((geo.Position position) {
          _currentRiderPosition = position;
          _lastKnownRiderPosition = position;
          if (mounted) setState(() {});
        });
      }
    } catch (e) {}
  }

  // NEW: Calculate distance between two points using Haversine formula
  double _calculateDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const double earthRadiusKm = 6371.0;

    double dLat = _degreesToRadians(lat2 - lat1);
    double dLon = _degreesToRadians(lon1 - lon2);

    double a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(_degreesToRadians(lat1)) *
            cos(_degreesToRadians(lat2)) *
            sin(dLon / 2) *
            sin(dLon / 2);

    double c = 2 * atan2(sqrt(a), sqrt(1 - a));

    return earthRadiusKm * c;
  }

  double _degreesToRadians(double degrees) {
    return degrees * pi / 180;
  }

  // NEW: Check if rider is within pickup radius
  bool _isWithinPickupRadius(double pickupLat, double pickupLng) {
    if (_currentRiderPosition == null) {
      return true; // Allow if location not available
    }

    final distance = _calculateDistance(
      _currentRiderPosition!.latitude,
      _currentRiderPosition!.longitude,
      pickupLat,
      pickupLng,
    );

    final isWithin = distance <= _pickupRadiusKm;

    return isWithin;
  }

  @override
  void dispose() {
    _pendingBookingsStream?.cancel();
    _scheduledBookingsStream?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.8,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
        ),
      ),
      child: Column(
        children: [
          // Handle bar
          Container(
            margin: EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey[300],
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header
          Padding(
            padding: EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Available Bookings',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E40AF),
                  ),
                ),
                if (_availableBookings.isNotEmpty)
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Color(0xFF1E40AF),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_availableBookings.length}',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Bookings list
          Expanded(
            child: _loadingBookings
                ? Center(
                    child: CircularProgressIndicator(color: Color(0xFF1E40AF)),
                  )
                : _availableBookings.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.inbox_outlined,
                          size: 64,
                          color: Colors.grey[400],
                        ),
                        SizedBox(height: 16),
                        Text(
                          'No bookings available',
                          style: TextStyle(
                            fontSize: 18,
                            color: Colors.grey[600],
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'New bookings will appear here automatically',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[500],
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    itemCount: _availableBookings.length,
                    itemBuilder: (context, index) {
                      final booking = _availableBookings[index];
                      return BookingCard(
                        booking: booking,
                        onAccept: () => widget.onAcceptBooking(booking),
                        isAccepting: widget.isAcceptingBooking,
                        currentRiderPosition: _currentRiderPosition,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class BookingCard extends StatelessWidget {
  final Map<String, dynamic> booking;
  final VoidCallback onAccept;
  final VoidCallback? onComplete;
  final VoidCallback? onStartTrip;
  final bool isAccepting;
  final geo.Position? currentRiderPosition;

  const BookingCard({
    super.key,
    required this.booking,
    required this.onAccept,
    this.onComplete,
    this.onStartTrip,
    this.isAccepting = false,
    this.currentRiderPosition,
  });

  @override
  Widget build(BuildContext context) {
    final DateTime createdAt = (booking['createdAt'] as Timestamp).toDate();
    final String timeAgo = _getTimeAgo(createdAt);
    final originalFare = (booking['originalFare'] ?? booking['fare'] ?? 0.0)
        .toDouble();
    final paymentMethod =
        booking['paymentMethod']?.toString().toUpperCase() ?? 'CASH';
    final isScheduled = booking['bookingType'] == 'scheduled';
    final hasStop =
        booking['stopDestination'] != null &&
        booking['stopDestination'].toString().isNotEmpty;
    final hasNotes = booking['notes']?.isNotEmpty == true;
    final isQuietRide = booking['quietRide'] == true;
    final pickupLat = _toDouble(booking['pickupLatitude']);
    final pickupLng = _toDouble(booking['pickupLongitude']);
    final destLat = _toDouble(booking['destinationLatitude']);
    final destLng = _toDouble(booking['destinationLongitude']);
    final distanceToPickupKm =
        currentRiderPosition != null && pickupLat != null && pickupLng != null
        ? _distanceBetweenKm(
            currentRiderPosition!.latitude,
            currentRiderPosition!.longitude,
            pickupLat,
            pickupLng,
          )
        : null;
    final tripDistanceKm =
        pickupLat != null &&
            pickupLng != null &&
            destLat != null &&
            destLng != null
        ? _distanceBetweenKm(pickupLat, pickupLng, destLat, destLng)
        : _toDouble(booking['distance']);

    return Container(
      margin: EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey[200]!),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top row: avatar + name + tags + fare
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundImage:
                      (booking['userProfileImage'] != null &&
                          booking['userProfileImage'].toString().isNotEmpty)
                      ? NetworkImage(booking['userProfileImage'])
                      : null,
                  backgroundColor: Color(0xFF1E40AF),
                  child:
                      (booking['userProfileImage'] == null ||
                          booking['userProfileImage'].toString().isEmpty)
                      ? Icon(Icons.person, color: Colors.white, size: 16)
                      : null,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        booking['userName'] ?? 'Unknown',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(height: 2),
                      Row(
                        children: [
                          _buildTag(paymentMethod, Color(0xFF1E40AF)),
                          SizedBox(width: 4),
                          _buildTag(
                            isScheduled ? 'SCHEDULED' : 'NOW',
                            Colors.orange[700]!,
                          ),
                          if (isQuietRide) ...[
                            SizedBox(width: 4),
                            Icon(
                              Icons.volume_off,
                              size: 12,
                              color: Colors.orange[700],
                            ),
                          ],
                          SizedBox(width: 4),
                          Text(
                            timeAgo,
                            style: TextStyle(
                              color: Colors.grey[500],
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Color(0xFF059669),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '₱${originalFare.toStringAsFixed(0)}',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),

            SizedBox(height: 10),

            _buildDistanceOverview(
              distanceToPickupKm: distanceToPickupKm,
              tripDistanceKm: tripDistanceKm,
            ),

            SizedBox(height: 10),

            // Route: compact inline with dot indicators
            _buildRouteRow(
              Color(0xFF10B981),
              _formatLocation(booking['pickupLocation'], 'pickup'),
            ),
            if (hasStop) ...[
              _buildRouteLine(),
              _buildRouteRow(
                Color(0xFFF59E0B),
                _formatLocation(booking['stopDestination'], 'stop'),
              ),
            ],
            _buildRouteLine(),
            _buildRouteRow(
              Color(0xFFEF4444),
              _formatLocation(booking['destination'], 'destination'),
            ),

            SizedBox(height: 10),

            // Fare breakdown
            Builder(
              builder: (context) {
                final cRate = (booking['commissionRateValue'] ?? 0.15)
                    .toDouble();
                final commission =
                    (booking['commissionFee'] ?? originalFare * cRate)
                        .toDouble();

                return Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      // ELLIECODE — driver only sees their take-home pay here.
                      // The XICAR commission is hidden in the booking view and
                      // shown only in booking history.
                      // Driver Earnings - bold green
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Driver Earnings',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF059669),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'P${(originalFare - commission).toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 14,
                              color: Color(0xFF059669),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),

            // Notes
            if (hasNotes) ...[
              SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Color(0xFFF59E0B).withOpacity(0.4)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.sticky_note_2,
                      size: 16,
                      color: Color(0xFFD97706),
                    ),
                    SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Passenger Note',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFD97706),
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            booking['notes'],
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF92400E),
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],

            SizedBox(height: 10),

            // Action buttons
            _buildActionButtons(),
          ],
        ),
      ),
    );
  }

  Widget _buildTag(String text, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildFareRow(
    String label,
    String value,
    Color color, {
    bool bold = false,
    bool italic = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              fontStyle: italic ? FontStyle.italic : FontStyle.normal,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            color: color,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
          ),
        ),
      ],
    );
  }

  Widget _buildRouteRow(Color dotColor, String text) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey[800],
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildRouteLine() {
    return Padding(
      padding: EdgeInsets.only(left: 3),
      child: Container(width: 2, height: 14, color: Color(0xFFE5E7EB)),
    );
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  double _distanceBetweenKm(
    double startLatitude,
    double startLongitude,
    double endLatitude,
    double endLongitude,
  ) {
    return geo.Geolocator.distanceBetween(
          startLatitude,
          startLongitude,
          endLatitude,
          endLongitude,
        ) /
        1000;
  }

  String _formatDistance(double? km) {
    if (km == null) return 'Calculating';
    if (km < 1) return '${(km * 1000).round()} m';
    return '${km.toStringAsFixed(1)} km';
  }

  Widget _buildDistanceOverview({
    required double? distanceToPickupKm,
    required double? tripDistanceKm,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Color(0xFFEEF6FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Color(0xFFBFDBFE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.route_rounded, size: 16, color: Color(0xFF1E40AF)),
              SizedBox(width: 6),
              Text(
                'Distance Overview',
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF1E3A8A),
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'straight-line',
                  style: TextStyle(
                    fontSize: 10,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: 9),
          SizedBox(
            height: 34,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 18,
                  right: 18,
                  child: Container(height: 3, color: Color(0xFFBFDBFE)),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _routeOverviewMarker(
                      Icons.directions_car_rounded,
                      Color(0xFF2563EB),
                    ),
                    _routeOverviewMarker(Icons.location_pin, Color(0xFF10B981)),
                    _routeOverviewMarker(Icons.flag_rounded, Color(0xFFEF4444)),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _distancePill(
                  label: 'You to pickup',
                  value: _formatDistance(distanceToPickupKm),
                  color: Color(0xFF2563EB),
                ),
              ),
              SizedBox(width: 8),
              Expanded(
                child: _distancePill(
                  label: 'Pickup to drop-off',
                  value: _formatDistance(tripDistanceKm),
                  color: Color(0xFFEF4444),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _routeOverviewMarker(IconData icon, Color color) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.16),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Icon(icon, color: color, size: 16),
    );
  }

  Widget _distancePill({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Color(0xFFE0ECFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              color: color,
              fontWeight: FontWeight.w900,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    final String status = booking['status'] ?? 'pending';

    switch (status) {
      case 'pending':
        return Row(
          children: [
            Expanded(
              child: Builder(
                builder: (context) => OutlinedButton(
                  onPressed: () => _openBookingPreview(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Color(0xFF1E40AF),
                    side: BorderSide(color: Color(0xFF1E40AF)),
                    padding: EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text('Preview', style: TextStyle(fontSize: 12)),
                ),
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: isAccepting ? null : onAccept,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFF1E40AF),
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: isAccepting
                    ? SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : Text(
                        'Accept',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
              ),
            ),
          ],
        );

      case 'accepted':
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: onStartTrip,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
              padding: EdgeInsets.symmetric(vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Start Trip',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        );

      case 'in_progress':
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: onComplete,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
              padding: EdgeInsets.symmetric(vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Complete Trip',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        );

      case 'completed':
        return Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: Colors.green[100],
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            'Trip Completed',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.green[700],
            ),
          ),
        );
      case 'scheduled':
        return Row(
          children: [
            Expanded(
              child: Builder(
                builder: (context) => OutlinedButton(
                  onPressed: () => _openBookingPreview(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Color(0xFF1E40AF),
                    side: BorderSide(color: Color(0xFF1E40AF)),
                    padding: EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text('Preview', style: TextStyle(fontSize: 12)),
                ),
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: isAccepting ? null : onAccept,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFF1E40AF),
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: isAccepting
                    ? SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : Text(
                        'Accept',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
              ),
            ),
          ],
        );

      default:
        return SizedBox.shrink();
    }
  }

  void _openBookingPreview(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            BookingPreviewPage(booking: booking, onAccept: onAccept),
      ),
    );
  }

  String _getTimeAgo(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    // For scheduled bookings, show the scheduled time instead
    if (booking['bookingType'] == 'scheduled' &&
        booking['scheduledDateTime'] != null) {
      DateTime scheduledTime;
      if (booking['scheduledDateTime'] is Timestamp) {
        scheduledTime = (booking['scheduledDateTime'] as Timestamp).toDate();
      } else if (booking['scheduledDateTime'] is DateTime) {
        scheduledTime = booking['scheduledDateTime'];
      } else {
        return 'Scheduled';
      }

      final timeUntil = scheduledTime.difference(now);
      if (timeUntil.isNegative) {
        return 'Overdue';
      } else if (timeUntil.inHours > 0) {
        return 'In ${timeUntil.inHours}h ${timeUntil.inMinutes.remainder(60)}m';
      } else if (timeUntil.inMinutes > 0) {
        return 'In ${timeUntil.inMinutes}m';
      } else {
        return 'Now';
      }
    }

    // For immediate bookings, show time ago
    if (difference.inDays > 0) {
      return '${difference.inDays}d ago';
    } else if (difference.inHours > 0) {
      return '${difference.inHours}h ago';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes}m ago';
    } else {
      return 'Just now';
    }
  }

  String _formatLocation(dynamic location, String type) {
    if (location == null) {
      if (type == 'pickup') return 'Unknown pickup location';
      if (type == 'stop') return 'Unknown stop';
      return 'Unknown destination';
    }

    String locationStr = location.toString();

    // If it's coordinates (contains comma and numbers), format it nicely
    if (locationStr.contains(',') && locationStr.contains('.')) {
      try {
        final parts = locationStr.split(',');
        if (parts.length == 2) {
          final lat = double.parse(parts[0].trim());
          final lng = double.parse(parts[1].trim());
          return '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
        }
      } catch (e) {
        // If parsing fails, return the original string
      }
    }

    // If it's already a proper address, return it
    if (locationStr.isEmpty) {
      if (type == 'pickup') return 'Unknown pickup location';
      if (type == 'stop') return 'Unknown stop';
      return 'Unknown destination';
    }

    return locationStr;
  }
}
