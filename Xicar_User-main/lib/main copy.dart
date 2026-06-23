import 'package:flutter/material.dart';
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
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mapbox;
import 'screens/settings/linked_ewallets_screen.dart';
import 'screens/settings/vouchers_screen.dart';
import 'screens/settings/theme_screen.dart';
import 'services/theme_service.dart';
import 'screens/settings/contact_us_screen.dart';
import 'screens/settings/about_us_screen.dart';
import 'screens/settings/privacy_policy_screen.dart';
import 'screens/settings/terms_of_service_screen.dart';
import 'screens/settings/update_password_screen.dart';
import 'screens/settings/edit_profile_screen.dart';
import 'services/global_trip_tracker.dart';
import 'screens/settings/delete_account_screen.dart';
import 'screens/verification/email_verification_screen.dart';
import 'screens/booking_history_screen.dart';
import 'screens/top_up_screen.dart';
import 'services/voucher_service.dart';
import 'screens/withdrawal_request_screen.dart';
import 'screens/withdrawal_history_screen.dart';
import 'config/api_config.dart';

// Global instance for local notifications
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

// Global navigator key for navigation from notification handlers
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// Background message handler (must be top-level function)
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  
  if (message.notification != null) {
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Suppress all print() output in release builds (prevents ADB log leaks)
  AppLogger.runGuarded(() async {
    try {
      // Initialize Firebase
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      
      // Initialize Mapbox
      mapbox.MapboxOptions.setAccessToken('pk.eyJ1IjoiZWxsaWUxMiIsImEiOiJjbWdicWR4NTUxNjk4Mmlxd2R6djkzY3l3In0.FdjMzzBOidceAcf5Dt_MkQ');
      
      // Set up background message handler
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
      
      // Initialize local notifications
      await _initializeLocalNotifications();
      
      // Request notification permissions
      await _requestNotificationPermission();
      
      // Initialize FCM (will be called again when user logs in)
      await _initializeFCM();
      
      // Initialize theme service
      await ThemeService.instance.init();
      
    } catch (e) {
    }
    
    runApp(const XicarApp());
  });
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
      // Handle notification tap - navigate to booking details
      if (response.payload != null) {
        // You can navigate to booking details here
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
  
  // IMPORTANT: Set foreground presentation options for iOS
  // This ensures notifications show even when app is in foreground
  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );
}
// Initialize Firebase Cloud Messaging
Future<void> _initializeFCM() async {
  final messaging = FirebaseMessaging.instance;
  
  try {
    // For iOS: Get APNs token first (required before FCM token)
    String? apnsToken = await messaging.getAPNSToken();
    
    // If APNs token is null on iOS, wait and retry
    if (apnsToken == null) {
      await Future.delayed(const Duration(seconds: 2));
      apnsToken = await messaging.getAPNSToken();
    }
    
    // Get FCM token
    String? token = await messaging.getToken();
    
    if (token != null) {
      // Save token to Firestore if user is logged in
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .update({
          'fcmToken': token,
          'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        });
        
        // Show debug notification that FCM token was saved
        await flutterLocalNotificationsPlugin.show(
          999, // notification id
          '🔔 FCM Token Saved',
          'Push notifications are now enabled for this device',
          const NotificationDetails(
            iOS: DarwinNotificationDetails(
              presentAlert: true,
              presentBadge: true,
              presentSound: true,
            ),
            android: AndroidNotificationDetails(
              'debug_channel',
              'Debug Notifications',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
        );
      } else {
      }
    }
  } catch (e) {
  }
  
  // Listen for token refresh
  messaging.onTokenRefresh.listen((newToken) {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update({
        'fcmToken': newToken,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      });
    }
  });
  
  // Handle foreground messages
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {

    if (message.notification != null) {
      
      // Show local notification when app is in foreground
      _showLocalNotification(message);
      
      // Handle different notification types
      final notificationType = message.data['type'];
      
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
    
    _handleNotificationTap(message.data);
  });
  
  // Check if app was opened from a notification (when app was terminated)
  RemoteMessage? initialMessage = await messaging.getInitialMessage();
  if (initialMessage != null) {
    
    _handleNotificationTap(initialMessage.data);
  }
  
}

// Handle notification tap - navigate based on notification type
void _handleNotificationTap(Map<String, dynamic> data) {
  final notificationType = data['type'];
  
  // Handle booking-related notifications
  if (data['bookingId'] != null) {
    if (notificationType == 'order_accepted' || 
        notificationType == 'new_booking' || 
        notificationType == 'ride_ready') {
      // Navigation handled by the app's existing booking flow
    }
  }
  
  // Handle admin notification types
  switch (notificationType) {
    case 'update_reminder':
      // Could use url_launcher to open app store
      break;
    case 'promotion':
      // Could navigate to promotions page
      break;
    case 'announcement':
    case 'maintenance':
    case 'general':
    case 'admin':
      // Just opens the app (default behavior)
      break;
    default:
      break;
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
  
  await flutterLocalNotificationsPlugin.show(
    message.hashCode,
    message.notification?.title ?? 'Xicar',
    message.notification?.body ?? 'You have a new notification',
    platformChannelSpecifics,
    payload: message.data['bookingId'],
  );
}

class XicarApp extends StatelessWidget {
  const XicarApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<XicarTheme>(
      valueListenable: ThemeService.instance.themeNotifier,
      builder: (context, theme, _) {
        return MaterialApp(
          title: 'Xicar',
          navigatorKey: navigatorKey,
          theme: ThemeService.buildThemeData(),
          home: AnimatedSplashScreen(
            splash: Column(
              children: [
                Expanded(
                  child: Lottie.asset(
                    'Car animation.json',
                    fit: BoxFit.contain,
                  ),
                ),
                SizedBox(height: 20),
                Text(
                  'XICAR',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: ThemeService.c700,
                    letterSpacing: 2,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Your ride awaits',
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.grey[600],
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
            nextScreen: const AuthWrapper(),
            splashIconSize: 400,
            backgroundColor: Colors.white,
            duration: 2500,
            splashTransition: SplashTransition.fadeTransition,
            animationDuration: Duration(milliseconds: 1500),
          ),
          routes: {
            '/home': (context) => const MainScreen(),
            '/auth': (context) => const AuthScreen(),
          },
          debugShowCheckedModeBanner: false,
        );
      },
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  late PageController _pageController;
  late AppLinks _appLinks;
  StreamSubscription? _deepLinkSubscription;

  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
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
    
    // Initialize deep link handling for payment redirects
    _initDeepLinkListener();
    
    // Resume global trip tracking if user has an active booking
    GlobalTripTracker.instance.resumeIfActiveBooking();
    
    // Show login success dialog if just logged in
    _checkAndShowLoginSuccess();
  }
  
  // Check if user just logged in and show success dialog
  Future<void> _checkAndShowLoginSuccess() async {
    final prefs = await SharedPreferences.getInstance();
    final justLoggedIn = prefs.getBool('just_logged_in') ?? false;
    
    if (justLoggedIn) {
      // Clear the flag immediately
      await prefs.setBool('just_logged_in', false);
      
      // Show success dialog after a short delay to ensure context is ready
      if (mounted) {
        await Future.delayed(const Duration(milliseconds: 300));
        if (mounted) {
          _showLoginSuccessDialog();
        }
      }
    }
  }
  
  // Show login success dialog
  void _showLoginSuccessDialog() {
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: '',
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) => Container(),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: Curves.elasticOut),
          ),
          child: FadeTransition(
            opacity: animation,
            child: AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              backgroundColor: Colors.white,
              elevation: 8,
              shadowColor: Colors.black26,
              title: Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    color: Colors.green[600],
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Welcome!',
                    style: TextStyle(
                      color: Colors.green[600],
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                ],
              ),
              content: const Text(
                'Login successful! You\'re all set to book your ride.',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.black87,
                  height: 1.4,
                ),
              ),
              actions: [
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green[600],
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                    ),
                    child: const Text(
                      'OK',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              actionsPadding: EdgeInsets.zero,
            ),
          ),
        );
      },
    );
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
      _appLinks = AppLinks();
      
      // Handle initial deep link if app was opened from a link
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) {
        _handleDeepLink(initialUri);
      }
      
      // Listen for deep links while app is running
      _deepLinkSubscription = _appLinks.uriLinkStream.listen((Uri uri) {
        _handleDeepLink(uri);
      }, onError: (err) {
      });
    } catch (e) {
    }
  }
  
  // Handle payment redirect deep links
  void _handleDeepLink(Uri uri) {
    
    if (uri.scheme == 'xicar') {
      final path = uri.host; // payment-success or payment-failed
      final orderId = uri.queryParameters['order_id'];
      
      
      if (path == 'payment-success') {
        _handlePaymentSuccess(orderId);
      } else if (path == 'payment-failed') {
        _handlePaymentFailure(orderId);
      }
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
    _pageController.dispose();
    _deepLinkSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageView(
        controller: _pageController,
        physics: NeverScrollableScrollPhysics(), // Disable swipe navigation
        onPageChanged: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.grey.withOpacity(0.3),
              spreadRadius: 1,
              blurRadius: 5,
              offset: const Offset(0, -3),
            ),
          ],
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
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.format_list_bulleted),
              activeIcon: Icon(Icons.format_list_bulleted),
              label: 'Orders',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.account_balance_wallet_outlined),
              activeIcon: Icon(Icons.account_balance_wallet),
              label: 'Wallet',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: 'Settings',
            ),
          ],
        ),
      ),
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
  bool _isFareBreakdownCollapsed = true; // Track if fare breakdown is collapsed in booking dialog - default hidden
  FareBreakdown? _previewFareBreakdown; // Store calculated fare for preview display
  double? _actualRouteDistanceKm; // Store actual road distance from Directions API
  bool _showFareOverlay = false; // Track if fare breakdown overlay should be shown
  late AnimationController _fareOverlayController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;
  String? _currentPaymentId; // Store current payment ID for status checking
  bool _awaitingExternalPayment = false; // Track when user is in external payment app (Maya/GCash)
  double _unpaidCancellationFees = 0.0; // Track unpaid cancellation fees
  bool _isLoadingCancellationFees = true; // Track loading state for fees
  StreamSubscription? _cancellationFeesSubscription; // Real-time listener for fees
  double _walletBalance = 0.0; // Track wallet balance
  double _rewardPoints = 0.0; // Track reward/rebate points
  StreamSubscription? _walletBalanceSubscription; // Real-time listener for wallet balance
  List<Map<String, dynamic>> _savedRides = []; // Store saved rides
  bool _isLoadingSavedRides = true; // Track loading state for saved rides
  StreamSubscription? _savedRidesSubscription; // Real-time listener for saved rides
  StreamSubscription? _recentDestinationsSubscription; // Real-time listener for recent trips
  List<VoucherResult> _selectedVouchers = []; // User-selected vouchers from settings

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
    final savedPickup = prefs.getString('saved_pickup_location');
    final savedPickupLat = prefs.getDouble('saved_pickup_lat');
    final savedPickupLng = prefs.getDouble('saved_pickup_lng');
    
    // Clear any previously saved destination on app launch
    await prefs.remove('saved_destination');
    await prefs.remove('saved_dest_lat');
    await prefs.remove('saved_dest_lng');
    
    if (mounted && savedPickup != null) {
      setState(() {
        _pickupLocation = savedPickup;
        if (savedPickupLat != null && savedPickupLng != null) {
          _pickupLatLng = LocationData(savedPickupLat, savedPickupLng);
        }
      });
    }
    
    // Destination is intentionally NOT loaded - always starts empty
  }
  
  // Save pickup location to SharedPreferences (destination is NOT persisted between sessions)
  Future<void> _saveLocations() async {
    final prefs = await SharedPreferences.getInstance();
    
    if (_pickupLocation != 'Your current location' && _pickupLocation != 'Tap to set pickup point') {
      await prefs.setString('saved_pickup_location', _pickupLocation);
      if (_pickupLatLng != null) {
        await prefs.setDouble('saved_pickup_lat', _pickupLatLng!.latitude);
        await prefs.setDouble('saved_pickup_lng', _pickupLatLng!.longitude);
      }
    }
    
    // Destination is intentionally NOT saved - should be empty on app restart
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
  void _setupRealtimeCancellationFees() {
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
        setState(() {
          _walletBalance = balance;
          _rewardPoints = points;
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

  // Function to get address from coordinates
  Future<String> _getAddressFromCoordinates(double latitude, double longitude) async {
    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(latitude, longitude);
      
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
        if (place.administrativeArea != null && place.administrativeArea!.isNotEmpty) {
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

  Future<void> _getCurrentLocation() async {
    setState(() {
      _isGettingLocation = true;
    });

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _pickupLocation = 'Location services disabled';
          _isGettingLocation = false;
        });
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() {
            _pickupLocation = 'Location permission denied';
            _isGettingLocation = false;
          });
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() {
          _pickupLocation = 'Location permission permanently denied';
          _isGettingLocation = false;
        });
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      // Get the actual address from coordinates
      String address = await _getAddressFromCoordinates(position.latitude, position.longitude);

      setState(() {
        _pickupLatLng = LocationData(position.latitude, position.longitude);
        _pickupLocation = address;
        _isGettingLocation = false;
      });
    } catch (e) {
      setState(() {
        _pickupLocation = 'Unable to get location';
        _isGettingLocation = false;
      });
    }
  }

  // Check if user has seen welcome message and show it if not
  Future<void> _checkAndShowWelcome() async {
    try {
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
        // Show welcome modal after a short delay
        await Future.delayed(const Duration(seconds: 1));
        
        if (mounted) {
          showGeneralDialog(
            context: context,
            barrierDismissible: true,
            barrierLabel: '',
            transitionDuration: const Duration(milliseconds: 400),
            pageBuilder: (context, animation, secondaryAnimation) => Container(),
            transitionBuilder: (context, animation, secondaryAnimation, child) {
              return ScaleTransition(
                scale: Tween<double>(begin: 0.8, end: 1.0).animate(
                  CurvedAnimation(parent: animation, curve: Curves.elasticOut),
                ),
                child: FadeTransition(
                  opacity: animation,
                  child: AlertDialog(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    backgroundColor: Colors.white,
                    elevation: 8,
                    shadowColor: Colors.black26,
                    title: Row(
                      children: [
                        Icon(
                          Icons.celebration,
                          color: ThemeService.c600,
                          size: 32,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            'Welcome to Xicar! 🎉',
                            style: TextStyle(
                              color: ThemeService.c600,
                              fontWeight: FontWeight.bold,
                              fontSize: 22,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    content: const Text(
                      'Thank you for joining Xicar! We\'re excited to help you get around safely and conveniently. Start by booking your first ride!',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.black87,
                        height: 1.5,
                      ),
                    ),
                    actions: [
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: ElevatedButton(
                          onPressed: () async {
                            // Mark welcome as seen in Firestore
                            await FirebaseFirestore.instance
                                .collection('users')
                                .doc(currentUser.uid)
                                .update({'hasSeenWelcome': true});
                            
                            Navigator.of(context).pop();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ThemeService.c600,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 2,
                          ),
                          child: const Text(
                            'Let\'s Get Started!',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                    actionsPadding: EdgeInsets.zero,
                  ),
                ),
              );
            },
          );
        }
      }
    } catch (e) {
    }
  }

  // Check if user has seen fare breakdown and show it if not
  // Check and show fare breakdown overlay every time
  Future<void> _checkAndShowFareBreakdown() async {
    try {
      // Show fare breakdown overlay after a delay EVERY TIME
      await Future.delayed(const Duration(milliseconds: 1500));
      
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
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // Main content
          SafeArea(
            child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // App logo/name at top with greeting
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _getGreeting(),
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Xicar',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                      letterSpacing: -0.5,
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
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              
              const SizedBox(height: 16),
              
              // Pick-up location card
              GestureDetector(
                onTap: () => _navigateToMap(context, 'pickup'),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.grey[300]!),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.green[50],
                          shape: BoxShape.circle,
                        ),
                        child: _isGettingLocation
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.green[600]!),
                                ),
                              )
                            : Icon(
                                Icons.my_location,
                                color: Colors.green[600],
                                size: 20,
                              ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _pickupLatLng != null ? 'Pickup Location' : 'Your current location',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isGettingLocation 
                                  ? 'Getting your location...'
                                  : (_pickupLatLng != null ? _pickupLocation : 'Tap to set pickup point'),
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.edit_outlined, color: Colors.grey[500], size: 20),
                    ],
                  ),
                ),
              ),
              
              const SizedBox(height: 12),
              
              // Destination card
              GestureDetector(
                onTap: () => _navigateToMap(context, 'destination'),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.grey[300]!),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.red[50],
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.location_on,
                          color: Colors.red[600],
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _destinationLatLng != null ? 'Destination' : 'Where would you like to go?',
                              style: TextStyle(
                                fontSize: 16,
                                color: _destinationLatLng != null ? Colors.black87 : Colors.grey[600],
                                fontWeight: _destinationLatLng != null ? FontWeight.w600 : FontWeight.w500,
                              ),
                            ),
                            if (_destinationLatLng != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                _destination,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Icon(Icons.search, color: Colors.grey[500], size: 20),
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
              
              // Fare Breakdown Card - appears smoothly below map preview
              AnimatedSize(
                duration: Duration(milliseconds: 400),
                curve: Curves.easeInOut,
                child: _pickupLatLng != null && _destinationLatLng != null && _previewFareBreakdown != null
                    ? Container(
                        margin: EdgeInsets.only(top: 12),
                        padding: EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: ThemeService.c200, width: 1.5),
                          boxShadow: [
                            BoxShadow(
                              color: ThemeService.primary.withOpacity(0.08),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.receipt_long, color: ThemeService.c600, size: 20),
                                SizedBox(width: 8),
                                Text(
                                  'Fare Breakdown${_stops.isNotEmpty ? ' (${_stops.length} stop${_stops.length > 1 ? 's' : ''})' : ''}',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.grey[800],
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 12),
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
                                Text(
                                  '₱${_previewFareBreakdown!.finalTotal.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: ThemeService.c700,
                                  ),
                                ),
                              ],
                            ),
                            if (_previewFareBreakdown!.savings > 0) ...[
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
                                      'You save ₱${_previewFareBreakdown!.savings.round()}',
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
                                                  // Redraw route — fare recalculates after route loads
                                                  _fetchPreviewRoute();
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
              
              // Book ride button
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: () {
                    
                    // CHECK FOR UNPAID CANCELLATION FEES IMMEDIATELY
                    if (_unpaidCancellationFees > 0) {
                      showDialog(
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
                                  'Please pay this fee in the Wallet tab before booking a new ride.',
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
                                  'OK',
                                  style: TextStyle(color: Colors.grey[600]),
                                ),
                              ),
                            ],
                          );
                        },
                      );
                      return; // STOP HERE - DON'T SHOW BOOKING DIALOG
                    }
                    
                    _showBookingDialog(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ThemeService.c600,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shadowColor: ThemeService.primary.withOpacity(0.3),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.local_taxi, size: 24),
                      const SizedBox(width: 12),
                      Text(
                        'Book a Ride',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              
              // Saved Rides Carousel (below Book a Ride button)
              if (_savedRides.isNotEmpty) ...[
                const SizedBox(height: 24),
                
                // Section header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Icon(Icons.bookmark, color: ThemeService.c700, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Saved Rides',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: Colors.black87,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_savedRides.length}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: ThemeService.c600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                
                // Horizontal scrollable saved rides cards
                SizedBox(
                  height: 110,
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
                          width: 280,
                          margin: const EdgeInsets.only(right: 12),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                ThemeService.c50,
                                ThemeService.c100,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: ThemeService.c200, width: 1.5),
                            boxShadow: [
                              BoxShadow(
                                color: ThemeService.primary.withOpacity(0.15),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Stack(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Ride name with bookmark icon
                                    Row(
                                      children: [
                                        Icon(Icons.bookmark, color: ThemeService.c700, size: 18),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            rideName,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                              color: ThemeService.c900,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        // Space for delete button
                                        const SizedBox(width: 28),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    
                                    // Pickup location
                                    Row(
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: Colors.green[500],
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            pickupLocation,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[700],
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    
                                    // Destination
                                    Row(
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: Colors.red[500],
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            destination,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[700],
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    
                                    const Spacer(),
                                    
                                    // Tap hint
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Text(
                                          'Tap to use',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color: ThemeService.c600,
                                          ),
                                        ),
                                        Icon(Icons.arrow_forward, color: ThemeService.c600, size: 14),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              // Delete button positioned at top-right
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () => _deleteSavedRide(savedRide),
                                    borderRadius: BorderRadius.circular(20),
                                    child: Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withOpacity(0.9),
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(0.1),
                                            blurRadius: 4,
                                            offset: const Offset(0, 1),
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                        color: Colors.grey[600],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              
              const SizedBox(height: 32),
              
              // Recent destinations
              Row(
                children: [
                  Text(
                    'Recent Trips',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                  ),
                  const Spacer(),
                  // Navigation arrows
                  if (_allRecentDestinations.length > _recentsPerPage) ...[
                    Container(
                      decoration: BoxDecoration(
                        color: _recentPageIndex > 0 ? ThemeService.c50 : Colors.grey[100],
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: Icon(
                          Icons.chevron_left,
                          color: _recentPageIndex > 0 ? ThemeService.c600 : Colors.grey[400],
                          size: 22,
                        ),
                        onPressed: _recentPageIndex > 0 ? _navigateToPreviousRecents : null,
                        padding: EdgeInsets.all(8),
                        constraints: BoxConstraints(),
                      ),
                    ),
                    SizedBox(width: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: (_recentPageIndex < (_allRecentDestinations.length / _recentsPerPage).ceil() - 1)
                            ? ThemeService.c50
                            : Colors.grey[100],
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: Icon(
                          Icons.chevron_right,
                          color: (_recentPageIndex < (_allRecentDestinations.length / _recentsPerPage).ceil() - 1)
                              ? ThemeService.c600
                              : Colors.grey[400],
                          size: 22,
                        ),
                        onPressed: (_recentPageIndex < (_allRecentDestinations.length / _recentsPerPage).ceil() - 1)
                            ? _navigateToNextRecents
                            : null,
                        padding: EdgeInsets.all(8),
                        constraints: BoxConstraints(),
                      ),
                    ),
                  ],
                ],
              ),
              
              const SizedBox(height: 12),
              
              // Recent destinations list
              _isLoadingRecents
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  : _recentDestinations.isEmpty
                      ? Container(
                          padding: EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.grey[50],
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey[200]!),
                          ),
                          child: Center(
                            child: Text(
                              'No recent destinations yet',
                              style: TextStyle(
                                color: Colors.grey[600],
                                fontSize: 14,
                              ),
                            ),
                          ),
                        )
                      : Column(
                          children: _recentDestinations.map((destination) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _buildRecentDestination(
                                destination['destination'] ?? 'Unknown',
                                destination['pickupLocation'] ?? 'Unknown',
                                destination,
                              ),
                            );
                          }).toList(),
                        ),
              
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
          
          // Fare breakdown overlay
          if (_showFareOverlay)
            Positioned.fill(
              child: _buildFareBreakdownOverlay(),
            ),
        ],
      ),
    );
  }

  // Build fare breakdown overlay widget
  Widget _buildFareBreakdownOverlay() {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: GestureDetector(
        onTap: () {}, // Prevent taps from passing through
        child: Container(
          color: Colors.black.withOpacity(0.7),
          child: SafeArea(
            child: Center(
              child: ScaleTransition(
                scale: _scaleAnimation,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.85,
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
                                  Text(
                                    'XICAR',
                                    style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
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
                      
                      // Content with numbered steps - wrapped in Flexible and SingleChildScrollView
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(20.0),
                          child: Column(
                            children: [
                              // Step 1 - Fare rates in grid
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: ThemeService.c200, width: 2),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [ThemeService.c600, ThemeService.c400],
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Center(
                                        child: Text(
                                          '1',
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                FutureBuilder<Map<String, String>>(
                                  future: _getFareDisplayValues(),
                                  builder: (context, snapshot) {
                                    if (snapshot.connectionState == ConnectionState.waiting) {
                                      return Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(20.0),
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            valueColor: AlwaysStoppedAnimation<Color>(ThemeService.c600),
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
                                        _buildCompactFareRow('Flag Down:', fareValues['baseFare']!),
                                        const SizedBox(height: 12),
                                        _buildCompactFareRow('Distance /KM:', fareValues['perKilometer']!),
                                        const SizedBox(height: 12),
                                        _buildCompactFareRow('Time /MINUTE:', fareValues['perMinute']!),
                                        const SizedBox(height: 12),

                                      ],
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          
                          const SizedBox(height: 20),
                          
                          // Step 2 - Trip Estimate
                          _buildFareStepWithBreakdown(
                            number: '2',
                            title: 'TRIP ESTIMATE',
                            items: [
                              'FLAG DOWN',
                              '+ DISTANCE FARE',
                              '+ TIME FARE',
                            ],
                          ),
                          
                          const SizedBox(height: 20),
                          
                          // Step 3 - Final Fare
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: ThemeService.c50,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: ThemeService.c200, width: 2),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Number circle
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [ThemeService.c600, ThemeService.c400],
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: Text(
                                      '3',
                                      style: TextStyle(
                                        fontSize: 18,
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
                                        'FINAL FARE',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: ThemeService.c900,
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
          _fetchPreviewRoute();
          _updatePreviewMapBounds();
          _calculatePreviewFare();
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
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey[300]!),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Route visual indicator (left side)
            Column(
              children: [
                // Pickup dot
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Colors.green[600],
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
                // Connecting line
                Container(
                  width: 2,
                  height: 32,
                  color: Colors.grey[300],
                  margin: EdgeInsets.symmetric(vertical: 2),
                ),
                // Destination dot
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Colors.red[600],
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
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
                  // Pickup location
                  Row(
                    children: [
                      Icon(
                        Icons.trip_origin,
                        color: Colors.green[600],
                        size: 14,
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey[700],
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  // Destination location
                  Row(
                    children: [
                      Icon(
                        Icons.location_on,
                        color: Colors.red[600],
                        size: 16,
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.black87,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  // Show cancellation fee if exists
                  if (destinationData['cancellationFee'] != null && destinationData['cancellationFee'] > 0) ...[
                    SizedBox(height: 6),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.orange[50],
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.orange[200]!),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.warning_rounded, color: Colors.orange[700], size: 12),
                          SizedBox(width: 4),
                          Text(
                            'Cancellation Fee: ₱${destinationData['cancellationFee'].toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.orange[700],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: 8),
            // Action indicator
            Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey[400]),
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
                  availableVouchers = vouchers;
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
                                        modalState['totalVoucherDiscount'] = 0.0;
                                      });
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
    _hasDrawnRoute = false;
    
    // Trigger route drawing first — fare recalculates after route loads
    // (_fetchPreviewRoute calls _calculatePreviewFare after getting actual distance)
    if (_pickupLatLng != null && _destinationLatLng != null) {
      _fetchPreviewRoute();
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
        } else {
          _previewFareBreakdown = null;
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
        } else {
          // No polyline from MapScreen — fetch fresh
          _hasDrawnRoute = false;
          _actualRouteDistanceKm = null;
          _fullPreviewRoute = [];
          _stopRoute = [];
          if (_pickupLatLng != null && _destinationLatLng != null) {
            _fetchPreviewRoute();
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
        
        // Update preview map with all stops
        // _fetchPreviewRoute will recalculate fare after getting actual route distance
        if (_pickupLatLng != null && _destinationLatLng != null) {
          _fetchPreviewRoute();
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

  // Calculate preview fare including stops
  Future<void> _calculatePreviewFare() async {
    if (_pickupLatLng == null || _destinationLatLng == null) {
      setState(() => _previewFareBreakdown = null);
      return;
    }

    final bookingService = BookingService();
    FareBreakdown fareBreakdown;
    
    // Prepare stop info for geofence checking
    List<String>? stopNames = _stopAddresses.isNotEmpty ? _stopAddresses : null;
    List<Map<String, double>>? stopCoordinates = _stops.isNotEmpty 
        ? _stops.map((s) => {'latitude': s.latitude, 'longitude': s.longitude}).toList()
        : null;
    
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
      
      // Double the base fare when stops are present
      fareBreakdown = FareBreakdown(
        baseFare: fareBreakdown.baseFare * 2,
        distanceKm: fareBreakdown.distanceKm,
        distanceCharge: fareBreakdown.distanceCharge,
        estimatedTimeMinutes: fareBreakdown.estimatedTimeMinutes,
        timeCharge: fareBreakdown.timeCharge,
        tollFee: fareBreakdown.tollFee,
        baseTotalFare: fareBreakdown.baseTotalFare + fareBreakdown.baseFare, // Add extra baseFare to total
        driverFare: fareBreakdown.driverFare + fareBreakdown.baseFare, // Driver also gets extra base
        userFare: fareBreakdown.userFare + fareBreakdown.baseFare, // User pays extra base
        driverCommission: fareBreakdown.driverCommission,
        userBookingFee: fareBreakdown.userBookingFee,
        driverCommissionRate: fareBreakdown.driverCommissionRate,
        geofenceMultiplier: fareBreakdown.geofenceMultiplier,
        geofenceName: fareBreakdown.geofenceName,
        geofenceType: fareBreakdown.geofenceType,
        fareBeforeMultiplier: fareBreakdown.fareBeforeMultiplier + fareBreakdown.baseFare,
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

    setState(() => _previewFareBreakdown = fareBreakdown);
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
        
        final response = await http.get(url);
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data['success'] == true && data['routes'] != null && data['routes'].isNotEmpty) {
            final polylineString = data['routes'][0]['overview_polyline']['points'];
            completeRoute = _decodePolyline(polylineString);
            
            // Extract actual distance from API response
            if (data['routes'][0]['legs'] != null && data['routes'][0]['legs'].isNotEmpty) {
              final distance = data['routes'][0]['legs'][0]['distance'];
              if (distance != null && distance['value'] != null) {
                totalDistanceMeters = distance['value'].toDouble(); // Distance in meters
              }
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
          
          final response = await http.get(url);
          if (response.statusCode == 200) {
            final data = json.decode(response.body);
            if (data['success'] == true && data['routes'] != null && data['routes'].isNotEmpty) {
              final polylineString = data['routes'][0]['overview_polyline']['points'];
              final segmentRoute = _decodePolyline(polylineString);
              
              // Extract and add distance for this segment
              if (data['routes'][0]['legs'] != null && data['routes'][0]['legs'].isNotEmpty) {
                final distance = data['routes'][0]['legs'][0]['distance'];
                if (distance != null && distance['value'] != null) {
                  totalDistanceMeters += distance['value'].toDouble();
                }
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
        
        // Recalculate fare with actual distance
        _calculatePreviewFare();
      }
    } catch (e) {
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
    );
  }

  Widget _buildBookingConfirmationModal(
    BuildContext context,
    double fare,
    String estimatedTime,
    Map<String, dynamic> userData,
    BookingService bookingService,
    FareBreakdown fareBreakdown,
  ) {
    // Use a mutable state map to persist values across rebuilds
    final Map<String, dynamic> modalState = {
      'isLoading': false,
      'isProcessingOnlinePayment': false,
      'bookingType': 'now', // 'now' or 'later'
      'paymentMethod': 'cash', // 'cash' or 'online' or saved card ID - will be loaded from SharedPreferences
      'quietRide': false, // Quiet ride preference - will be loaded from SharedPreferences
      'scheduledDate': null as DateTime?,
      'scheduledTime': null as TimeOfDay?,
      'savedCards': <Map<String, dynamic>>[],
      'linkedEwallets': <Map<String, dynamic>>[],
      'loadingCards': true,
      'loadingEwallets': true,
      'hasLoadedSavedPaymentMethod': false, // Track if we've loaded the saved payment method
      'hasLoadedQuietRide': false, // Track if we've loaded the quiet ride preference
      'hasLoadedAutoPromotion': false, // Track if we've checked for auto-apply promotions
      'voucherCode': '',
      'appliedVouchers': <VoucherResult>[], // List of all applied vouchers (stacking)
      'totalVoucherDiscount': 0.0, // Sum of all applied voucher discounts
      'isApplyingVoucher': false,
      'voucherController': TextEditingController(),
      'autoPromotionResults': <VoucherResult>[], // Stores auto-detected promotions for re-apply
      'isVoucherExpanded': false, // Controls voucher section dropdown
      'isAppliedVouchersExpanded': true, // Controls applied vouchers section dropdown
      'availableVouchers': <Map<String, dynamic>>[], // Pre-loaded vouchers
      'hasLoadedVouchers': false, // Track if vouchers have been pre-loaded
      'usePoints': false, // Whether user wants to use rebate points for discount
      'pointsToUse': 0.0, // Number of points to redeem
      'pointsDiscount': 0.0, // Peso discount from points
    };

    // Helper to recalculate total voucher discount
    void recalcTotalDiscount(StateSetter setModalState) {
      final vouchers = modalState['appliedVouchers'] as List<VoucherResult>;
      double total = 0;
      for (final v in vouchers) {
        total += v.discountAmount;
      }
      // Cap total discount at fare amount
      if (total > fare) total = fare;
      setModalState(() {
        modalState['totalVoucherDiscount'] = total;
      });
    }

    // Apply user-selected vouchers from Settings (recalculate discounts for actual fare)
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
        
        if (appliedVouchers.isNotEmpty) {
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
        // Validate that the saved method is still valid (not qrph which was removed)
        final validMethods = ['cash', 'wallet', 'maya', 'gcash', 'online'];
        final isValidMethod = validMethods.contains(savedMethod) || savedMethod.startsWith('card_');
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
        final loadingCards = modalState['loadingCards'] as bool;
        final loadingEwallets = modalState['loadingEwallets'] as bool;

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
                  .collection('linked_ewallets')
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

        // Load cards and e-wallets when modal opens (only on first build)
        if (loadingCards && savedCards.isEmpty) {
          loadSavedCards();
        }
        if (loadingEwallets && linkedEwallets.isEmpty) {
          loadLinkedEwallets();
        }
        
        // Pre-load vouchers so they're instant when voucher modal opens
        if (modalState['hasLoadedVouchers'] != true) {
          modalState['hasLoadedVouchers'] = true;
          VoucherService().getActiveVouchers().then((vouchers) {
            if (mounted) {
              setModalState(() {
                modalState['availableVouchers'] = vouchers;
              });
            }
          }).catchError((e) {
          });
        }
        
        // Load saved payment method (only once)
        if (modalState['hasLoadedSavedPaymentMethod'] != true) {
          loadSavedPaymentMethod(setModalState);
        }
        
        // Auto-detect applicable promotions (only once)
        if (modalState['hasLoadedAutoPromotion'] != true) {
          loadAutoPromotion(setModalState);
        }

        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
            ),
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Handle bar
                  Container(
                    margin: EdgeInsets.only(top: 10, bottom: 10),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  
                  Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Title
                        Text(
                          'Confirm Your Ride',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 16),

                        // Booking Type Selection
                        Text(
                          'When do you need the ride?',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setModalState(() {
                                    modalState['bookingType'] = 'now';
                                  });
                                },
                                child: Container(
                                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: bookingType == 'now' ? ThemeService.c50 : Colors.grey[50],
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: bookingType == 'now' ? ThemeService.c600 : Colors.grey[300]!,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.flash_on,
                                        color: bookingType == 'now' ? ThemeService.c600 : Colors.grey[600],
                                        size: 18,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Now',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: bookingType == 'now' ? ThemeService.c700 : Colors.grey[700],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setModalState(() {
                                    modalState['bookingType'] = 'later';
                                  });
                                },
                                child: Container(
                                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: bookingType == 'later' ? ThemeService.c50 : Colors.grey[50],
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: bookingType == 'later' ? ThemeService.c600 : Colors.grey[300]!,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.schedule,
                                        color: bookingType == 'later' ? ThemeService.c600 : Colors.grey[600],
                                        size: 18,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Later',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: bookingType == 'later' ? ThemeService.c700 : Colors.grey[700],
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
                          SizedBox(height: 8),
                          Container(
                            padding: EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.grey[50],
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.grey[200]!),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Schedule For',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.grey[600],
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                SizedBox(height: 8),
                                Row(
                                  children: [
                                    // Date Picker - Compact
                                    Expanded(
                                      child: InkWell(
                                        onTap: () async {
                                          final date = await showDatePicker(
                                            context: context,
                                            initialDate: DateTime.now(),
                                            firstDate: DateTime.now(),
                                            lastDate: DateTime.now().add(Duration(days: 30)),
                                          );
                                          if (date != null) {
                                            setModalState(() {
                                              modalState['scheduledDate'] = date;
                                            });
                                          }
                                        },
                                        child: Container(
                                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(
                                              color: scheduledDate != null ? ThemeService.c300 : Colors.grey[300]!,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.calendar_today, 
                                                color: scheduledDate != null ? ThemeService.c600 : Colors.grey[500], 
                                                size: 14,
                                              ),
                                              SizedBox(width: 5),
                                              Expanded(
                                                child: Text(
                                                  scheduledDate == null 
                                                      ? 'Select Date'
                                                      : '${scheduledDate.day}/${scheduledDate.month}/${scheduledDate.year}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                    color: scheduledDate != null ? ThemeService.c700 : Colors.grey[600],
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    // Time Picker - Compact
                                    Expanded(
                                      child: InkWell(
                                        onTap: () async {
                                          final time = await showTimePicker(
                                            context: context,
                                            initialTime: TimeOfDay.now(),
                                          );
                                          if (time != null) {
                                            setModalState(() {
                                              modalState['scheduledTime'] = time;
                                            });
                                          }
                                        },
                                        child: Container(
                                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(
                                              color: scheduledTime != null ? ThemeService.c300 : Colors.grey[300]!,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.access_time, 
                                                color: scheduledTime != null ? ThemeService.c600 : Colors.grey[500], 
                                                size: 14,
                                              ),
                                              SizedBox(width: 5),
                                              Expanded(
                                                child: Text(
                                                  scheduledTime == null 
                                                      ? 'Select Time'
                                                      : scheduledTime.format(context),
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                    color: scheduledTime != null ? ThemeService.c700 : Colors.grey[600],
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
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
                        
                        SizedBox(height: 16),

                        // Trip Details
                        Text(
                          'Trip Details',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 12),

                        // Pickup
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              margin: EdgeInsets.only(top: 3),
                              decoration: BoxDecoration(
                                color: Colors.green,
                                shape: BoxShape.circle,
                              ),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Pickup',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.grey[600],
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    _pickupLocation,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        
                        // Connecting line
                        Container(
                          margin: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                          width: 2,
                          height: 24,
                          color: Colors.grey[300],
                        ),

                        // Destination
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              margin: EdgeInsets.only(top: 3),
                              decoration: BoxDecoration(
                                color: Colors.red,
                                shape: BoxShape.circle,
                              ),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Destination',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.grey[600],
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    _destination,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        
                        // Stop destinations (multiple stops)
                        ...List.generate(_stops.length, (index) {
                          return Column(
                            children: [
                              // Connecting line to stop
                              Container(
                                margin: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                                width: 2,
                                height: 24,
                                color: Colors.grey[300],
                              ),
                              
                              // Stop
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    margin: EdgeInsets.only(top: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.orange,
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
                                            color: Colors.grey[600],
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          index < _stopAddresses.length 
                                            ? _stopAddresses[index]
                                            : 'Stop ${index + 1}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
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

                        SizedBox(height: 16),

                        // Fare and Time Info
                        Container(
                          padding: EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: ThemeService.c50,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Estimated Time
                              Row(
                                children: [
                                  Icon(Icons.access_time, color: ThemeService.c700, size: 18),
                                  SizedBox(width: 6),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Est. Time',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Colors.grey[700],
                                        ),
                                      ),
                                      Text(
                                        estimatedTime,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              
                              Container(
                                height: 35,
                                width: 1,
                                color: ThemeService.c200,
                              ),

                              // Competitive Fare Display
                              Builder(builder: (context) {
                                final currentVoucherDiscount = modalState['totalVoucherDiscount'] as double;
                                final displayFare = fare - currentVoucherDiscount;
                                return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.payments, color: ThemeService.c700, size: 18),
                                      SizedBox(width: 6),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                'Fare',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: Colors.grey[700],
                                                ),
                                              ),
                                              if (currentVoucherDiscount > 0) ...[
                                                SizedBox(width: 6),
                                                Container(
                                                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: Colors.green[100],
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    'DISCOUNTED',
                                                    style: TextStyle(
                                                      fontSize: 7,
                                                      fontWeight: FontWeight.w700,
                                                      color: Colors.green[800],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          Row(
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                '₱${displayFare.toStringAsFixed(2)}',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.green[700],
                                                ),
                                              ),
                                              SizedBox(width: 4),
                                              if (currentVoucherDiscount > 0) ...[
                                                Text(
                                                  '₱${fare.toStringAsFixed(2)}',
                                                  style: TextStyle(
                                                    fontSize: 9,
                                                    color: Colors.grey[500],
                                                    decoration: TextDecoration.lineThrough,
                                                  ),
                                                ),
                                              ] else if (fareBreakdown.savings > 0) ...[
                                                Text(
                                                  '₱${fareBreakdown.subtotal.round()}',
                                                  style: TextStyle(
                                                    fontSize: 9,
                                                    color: Colors.grey[500],
                                                    decoration: TextDecoration.lineThrough,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          if (currentVoucherDiscount > 0)
                                            Text(
                                              'You save ₱${currentVoucherDiscount.toStringAsFixed(0)} with voucher',
                                              style: TextStyle(
                                                fontSize: 8,
                                                color: Colors.green[600],
                                                fontWeight: FontWeight.w500,
                                              ),
                                            )
                                          else if (fareBreakdown.savings > 0) 
                                            Text(
                                              'You save ₱${fareBreakdown.savings.round()}',
                                              style: TextStyle(
                                                fontSize: 8,
                                                color: Colors.green[600],
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 8),
                                  // Fare breakdown button REMOVED - was useless
                                ],
                                );
                              }),
                            ],
                          ),
                        ),
                        
                        // Detailed fare breakdown when stops exist - Collapsible
                        if (_stops.isNotEmpty) ...[
                          SizedBox(height: 12),
                          
                          // Collapse/Expand button for fare breakdown
                          GestureDetector(
                            onTap: () {
                              setModalState(() {
                                _isFareBreakdownCollapsed = !_isFareBreakdownCollapsed;
                              });
                            },
                            child: Container(
                              margin: EdgeInsets.only(bottom: 8),
                              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.orange[100],
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isFareBreakdownCollapsed ? Icons.expand_more : Icons.expand_less,
                                    size: 18,
                                    color: Colors.orange[700],
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    _isFareBreakdownCollapsed 
                                      ? 'Show Fare Breakdown'
                                      : 'Hide Fare Breakdown',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.orange[900],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          
                          // Animated fare breakdown container
                          AnimatedSize(
                            duration: Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                            child: _isFareBreakdownCollapsed
                              ? SizedBox.shrink()
                              : Container(
                                  padding: EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.orange[50],
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: Colors.orange[200]!),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // Header
                                      Row(
                                        children: [
                                          Icon(Icons.info_outline, color: Colors.orange[700], size: 16),
                                          SizedBox(width: 6),
                                          Text(
                                            'Fare Breakdown with ${_stops.length} stop${_stops.length > 1 ? 's' : ''}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.orange[900],
                                            ),
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: 10),
                                          // Main route fare
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Row(
                                                children: [
                                                  Container(
                                                    width: 6,
                                                    height: 6,
                                                    decoration: BoxDecoration(
                                                      color: Colors.green,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  SizedBox(width: 4),
                                                  Icon(Icons.arrow_forward, size: 10, color: Colors.grey[600]),
                                                  SizedBox(width: 4),
                                                  Container(
                                                    width: 6,
                                                    height: 6,
                                                    decoration: BoxDecoration(
                                                      color: Colors.red,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  SizedBox(width: 8),
                                                  Text(
                                                    'Pickup → Destination',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color: Colors.grey[700],
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              FutureBuilder<FareBreakdown>(
                                                future: bookingService.getFareBreakdown(
                                                  _pickupLatLng!.latitude, _pickupLatLng!.longitude,
                                                  _destinationLatLng!.latitude, _destinationLatLng!.longitude,
                                                ),
                                                builder: (context, snapshot) {
                                                  if (snapshot.hasData) {
                                                    return Text(
                                                      '₱${snapshot.data!.finalTotal.round()}',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight: FontWeight.w600,
                                                        color: Colors.grey[800],
                                                      ),
                                                    );
                                                  }
                                                  return Text(
                                                    'Loading...',
                                                    style: TextStyle(fontSize: 10, color: Colors.grey),
                                                  );
                                                },
                                              ),
                                            ],
                                          ),
                                          // Show fare for each stop segment
                                          ...List.generate(_stops.length, (index) {
                                            final previousLocation = index == 0 
                                              ? _destinationLatLng!
                                              : _stops[index - 1];
                                            final currentStop = _stops[index];
                                            
                                            return Padding(
                                              padding: EdgeInsets.only(top: 6),
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Container(
                                                        width: 6,
                                                        height: 6,
                                                        decoration: BoxDecoration(
                                                          color: index == 0 ? Colors.red : Colors.orange,
                                                          shape: BoxShape.circle,
                                                        ),
                                                      ),
                                                      SizedBox(width: 4),
                                                      Icon(Icons.arrow_forward, size: 10, color: Colors.grey[600]),
                                                      SizedBox(width: 4),
                                                      Container(
                                                        width: 6,
                                                        height: 6,
                                                        decoration: BoxDecoration(
                                                          color: Colors.orange,
                                                          shape: BoxShape.circle,
                                                        ),
                                                      ),
                                                      SizedBox(width: 8),
                                                      Text(
                                                        index == 0 ? 'Dest → Stop 1' : 'Stop $index → Stop ${index + 1}',
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          color: Colors.grey[700],
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  FutureBuilder<FareBreakdown>(
                                                    future: bookingService.getFareBreakdown(
                                                      previousLocation.latitude, previousLocation.longitude,
                                                      currentStop.latitude, currentStop.longitude,
                                                    ),
                                                    builder: (context, snapshot) {
                                                      if (snapshot.hasData) {
                                                        return Text(
                                                          '₱${snapshot.data!.finalTotal.round()}',
                                                          style: TextStyle(
                                                            fontSize: 10,
                                                            fontWeight: FontWeight.w600,
                                                            color: Colors.grey[800],
                                                          ),
                                                        );
                                                      }
                                                      return Text(
                                                        'Loading...',
                                                        style: TextStyle(fontSize: 10, color: Colors.grey),
                                                      );
                                                    },
                                                  ),
                                                ],
                                              ),
                                            );
                                          }),
                                          SizedBox(height: 8),
                                          Divider(height: 1, color: Colors.orange[300]),
                                          SizedBox(height: 8),
                                          // Voucher/Points Discount lines (if applied)
                                          if ((modalState['totalVoucherDiscount'] as double) > 0 || (modalState['pointsDiscount'] as double) > 0) ...[
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Text(
                                                  'Subtotal',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: Colors.orange[900],
                                                  ),
                                                ),
                                                Text(
                                                  '₱${fare.toStringAsFixed(2)}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: Colors.grey[600],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            SizedBox(height: 4),
                                            // Show each applied voucher discount
                                            if ((modalState['totalVoucherDiscount'] as double) > 0)
                                              ...(modalState['appliedVouchers'] as List<VoucherResult>).map((v) => Padding(
                                                padding: EdgeInsets.only(bottom: 2),
                                                child: Row(
                                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                  children: [
                                                    Expanded(
                                                      child: Row(
                                                        children: [
                                                          Icon(Icons.discount, color: Colors.green[600], size: 12),
                                                          SizedBox(width: 4),
                                                          Flexible(
                                                            child: Text(
                                                              v.title ?? 'Voucher',
                                                              style: TextStyle(
                                                                fontSize: 10,
                                                                fontWeight: FontWeight.w500,
                                                                color: Colors.green[700],
                                                              ),
                                                              overflow: TextOverflow.ellipsis,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    Text(
                                                      '-₱${v.discountAmount.toStringAsFixed(2)}',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight: FontWeight.w600,
                                                        color: Colors.green[700],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              )),
                                            // Show rebate points discount
                                            if ((modalState['pointsDiscount'] as double) > 0)
                                              Padding(
                                                padding: EdgeInsets.only(bottom: 2),
                                                child: Row(
                                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                  children: [
                                                    Expanded(
                                                      child: Row(
                                                        children: [
                                                          Icon(Icons.stars_rounded, color: Colors.orange[600], size: 12),
                                                          SizedBox(width: 4),
                                                          Text(
                                                            'Rebate Points (${(modalState['pointsToUse'] as double).toInt()} pts)',
                                                            style: TextStyle(
                                                              fontSize: 10,
                                                              fontWeight: FontWeight.w500,
                                                              color: Colors.orange[700],
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    Text(
                                                      '-₱${(modalState['pointsDiscount'] as double).toStringAsFixed(2)}',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight: FontWeight.w600,
                                                        color: Colors.orange[700],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            SizedBox(height: 4),
                                            Divider(height: 1, color: Colors.orange[200]),
                                            SizedBox(height: 4),
                                          ],
                                          // Total
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                'Total Fare',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.orange[900],
                                                ),
                                              ),
                                              Text(
                                                '₱${(fare - (modalState['totalVoucherDiscount'] as double) - (modalState['pointsDiscount'] as double)).toStringAsFixed(2)}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.green[700],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                  ),
                            ),
                        ],

                        SizedBox(height: 16),

                        // Payment Method Dropdown
                        Container(
                          padding: EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey[300]!),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.payment, color: Colors.grey[700], size: 18),
                                  SizedBox(width: 10),
                                  Text(
                                    'Payment Method',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 8),
                              DropdownButton<String>(
                                value: paymentMethod,
                                isExpanded: true,
                                underline: Container(),
                                items: [
                                  // Wallet payment option (show balance)
                                  DropdownMenuItem(
                                    value: 'wallet',
                                    child: Row(
                                      children: [
                                        Icon(Icons.account_balance_wallet, size: 16, color: Colors.orange[700]),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text('Xicar Wallet'),
                                        ),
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
                                  // Standard payment methods
                                  DropdownMenuItem(
                                    value: 'cash',
                                    child: Row(
                                      children: [
                                        Image.asset('assets/images/cash-removebg-preview.png', width: 20, height: 20, fit: BoxFit.contain),
                                        SizedBox(width: 8),
                                        Text('Cash Payment'),
                                      ],
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'maya',
                                    child: Row(
                                      children: [
                                        Image.asset('assets/images/maya.png', width: 20, height: 20),
                                        SizedBox(width: 8),
                                        Text('Maya / PayMaya'),
                                      ],
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'gcash',
                                    child: Row(
                                      children: [
                                        Image.asset('assets/images/gcash.png', width: 20, height: 20),
                                        SizedBox(width: 8),
                                        Text('GCash'),
                                      ],
                                    ),
                                  ),
                                  // Credit/Debit Card payment
                                  DropdownMenuItem(
                                    value: 'online',
                                    child: Row(
                                      children: [
                                        Icon(Icons.credit_card, size: 20, color: ThemeService.c700),
                                        SizedBox(width: 8),
                                        Text('Credit / Debit Card'),
                                      ],
                                    ),
                                  ),
                                  // Add divider if there are saved cards
                                  if (savedCards.isNotEmpty)
                                    DropdownMenuItem(
                                      enabled: false,
                                      value: 'divider',
                                      child: Divider(thickness: 1),
                                    ),
                                  // Saved cards
                                  ...savedCards.map((card) {
                                    final cardNumber = card['cardNumber'] ?? '';
                                    final cardType = card['cardType'] ?? 'Card';
                                    final last4 = cardNumber.length >= 4 
                                        ? cardNumber.substring(cardNumber.length - 4) 
                                        : cardNumber;
                                    
                                    return DropdownMenuItem(
                                      value: 'card_${card['id']}',
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.credit_card,
                                            size: 16,
                                            color: _getCardTypeColor(cardType),
                                          ),
                                          SizedBox(width: 8),
                                          Text('$cardType •••• $last4'),
                                          if (card['isDefault'] == true) ...[
                                            SizedBox(width: 8),
                                            Container(
                                              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: ThemeService.c100,
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                'Default',
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w600,
                                                  color: ThemeService.c700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                                onChanged: (String? newValue) {
                                  if (newValue != null && newValue != 'divider') {
                                    setModalState(() {
                                      modalState['paymentMethod'] = newValue;
                                    });
                                    // Save the selected payment method
                                    savePaymentMethod(newValue);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),

                        SizedBox(height: 16),

                        // Quiet Ride Toggle
                        Container(
                          padding: EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: quietRide ? ThemeService.c50 : Colors.grey[50],
                            border: Border.all(
                              color: quietRide ? ThemeService.c300 : Colors.grey[300]!,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.volume_off_rounded,
                                color: quietRide ? ThemeService.c600 : Colors.grey[600],
                                size: 22,
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Quiet Ride',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: quietRide ? ThemeService.c800 : Colors.grey[800],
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
                              Switch(
                                value: quietRide,
                                onChanged: (bool value) {
                                  setModalState(() {
                                    modalState['quietRide'] = value;
                                  });
                                  saveQuietRide(value); // Save preference
                                },
                                activeThumbColor: ThemeService.c600,
                                activeTrackColor: ThemeService.c200,
                              ),
                            ],
                          ),
                        ),

                        SizedBox(height: 12),

                        // Apply Voucher Section (compact single row)
                        Builder(builder: (context) {
                          final appliedVouchers = modalState['appliedVouchers'] as List<VoucherResult>;
                          final totalDiscount = modalState['totalVoucherDiscount'] as double;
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
                              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: hasVoucher ? Colors.green[50] : Colors.grey[50],
                                border: Border.all(
                                  color: hasVoucher ? Colors.green[300]! : Colors.grey[300]!,
                                ),
                                borderRadius: BorderRadius.circular(10),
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
                                          ? '${appliedVouchers.first.title} — Save ₱${totalDiscount.toStringAsFixed(0)}'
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

                        SizedBox(height: 12),

                        // Rebate Points Toggle (minimum 100 pts to use, increments of 100)
                        if (_rewardPoints >= 100) ...[
                          Builder(builder: (context) {
                            final usePoints = modalState['usePoints'] as bool;
                            final voucherDisc = modalState['totalVoucherDiscount'] as double;
                            final fareAfterVoucher = fare - voucherDisc;
                            // Floor points to nearest 100 (150 → 100, 250 → 200, etc.)
                            final usablePoints = (_rewardPoints / 100).floor() * 100.0;
                            final maxPointsPeso = RebatePointsService.pointsToPesos(usablePoints);
                            final maxDiscount = maxPointsPeso > fareAfterVoucher ? fareAfterVoucher : maxPointsPeso;
                            final maxPoints = (RebatePointsService.pesosToPoints(maxDiscount) / 100).floor() * 100.0;
                            final numSteps = (maxPoints / 100).floor();
                            final currentPointsToUse = modalState['pointsToUse'] as double;
                            final currentDiscount = modalState['pointsDiscount'] as double;
                            
                            return Container(
                              padding: EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: usePoints ? Colors.orange[50] : Colors.grey[50],
                                border: Border.all(
                                  color: usePoints ? Colors.orange[300]! : Colors.grey[300]!,
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.stars_rounded,
                                        color: usePoints ? Colors.orange[600] : Colors.grey[600],
                                        size: 22,
                                      ),
                                      SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Use Rebate Points',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: usePoints ? Colors.orange[800] : Colors.grey[800],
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
                                      Switch(
                                        value: usePoints,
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
                                        },
                                        activeThumbColor: Colors.orange[600],
                                        activeTrackColor: Colors.orange[200],
                                      ),
                                    ],
                                  ),
                                  if (usePoints && maxPoints >= 100) ...[
                                    SizedBox(height: 8),
                                    // Points slider (snaps to 100-point increments)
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
                                              // Snap to nearest 100
                                              final snapped = (value / 100).round() * 100.0;
                                              setModalState(() {
                                                modalState['pointsToUse'] = snapped;
                                                modalState['pointsDiscount'] = RebatePointsService.pointsToPesos(snapped);
                                              });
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
                          SizedBox(height: 12),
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
                              side: BorderSide(color: ThemeService.c300, width: 1.5),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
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

                        SizedBox(height: 20),

                        // Confirm Button
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: isLoading ? null : () async {
                              // CHECK FOR UNPAID CANCELLATION FEES - BLOCK BOOKING
                              if (_unpaidCancellationFees > 0) {
                                Navigator.of(context).pop(); // Close booking modal
                                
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
                                builder: (context) {
                                  final TextEditingController detailsController = TextEditingController();
                                  return Dialog(
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                    child: Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            'Additional Details (Optional)',
                                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                          ),
                                          SizedBox(height: 16),
                                          TextField(
                                            controller: detailsController,
                                            maxLines: 3,
                                            decoration: InputDecoration(
                                              hintText: 'e.g., Wait for me at the gate, Building 5',
                                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                            ),
                                          ),
                                          SizedBox(height: 16),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: TextButton(
                                                  onPressed: () => Navigator.pop(context, null),
                                                  child: Text('Cancel', style: TextStyle(color: Colors.grey[600])),
                                                ),
                                              ),
                                              SizedBox(width: 12),
                                              Expanded(
                                                child: ElevatedButton(
                                                  onPressed: () => Navigator.pop(context, detailsController.text),
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: ThemeService.c600,
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                                  ),
                                                  child: Text('Done'),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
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
                              if (paymentMethod == 'online' || paymentMethod == 'maya' || paymentMethod == 'gcash' || paymentMethod == 'qrph' || paymentMethod == 'wallet' || paymentMethod.startsWith('card_')) {
                                // Get voucher + points info for payment
                                final voucherDiscountAmount = modalState['totalVoucherDiscount'] as double;
                                final pointsDiscountAmount = modalState['pointsDiscount'] as double;
                                final pointsUsed = modalState['pointsToUse'] as double;
                                final appliedVouchersForPayment = List<VoucherResult>.from(modalState['appliedVouchers'] as List<VoucherResult>);
                                final discountedFareForPayment = fare - voucherDiscountAmount - pointsDiscountAmount;
                                
                                setModalState(() {
                                  modalState['isLoading'] = true;
                                  modalState['isProcessingOnlinePayment'] = true;
                                });
                                await _handleOnlinePayment(
                                  context,
                                  discountedFareForPayment,
                                  bookingType,
                                  scheduledDate,
                                  scheduledTime,
                                  setModalState,
                                  () {
                                    setModalState(() {
                                      modalState['isProcessingOnlinePayment'] = false;
                                    });
                                  },
                                  notes: additionalDetailsText.isNotEmpty ? additionalDetailsText : null,
                                  quietRide: quietRide,
                                  paymentMethod: paymentMethod,
                                  appliedVouchers: appliedVouchersForPayment,
                                  voucherDiscount: voucherDiscountAmount,
                                  originalFare: fare,
                                  pointsDiscount: pointsDiscountAmount,
                                  pointsRedeemed: pointsUsed,
                                );
                                setModalState(() {
                                  modalState['isLoading'] = false;
                                  modalState['isProcessingOnlinePayment'] = false;
                                });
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
                                
                                // Re-validate all vouchers before creating the booking
                                // This prevents using removed/expired/limit-reached vouchers
                                final voucherService = VoucherService();
                                double validVoucherDiscount = 0.0;
                                final validVouchers = <VoucherResult>[];
                                for (final v in appliedVouchers) {
                                  if (v.voucher?['isFirstRideDiscount'] == true) {
                                    validVouchers.add(v);
                                    validVoucherDiscount += v.discountAmount;
                                  } else if (v.voucher != null) {
                                    final code = v.voucher!['code']?.toString() ?? '';
                                    if (code.isNotEmpty) {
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
                                final discountedFare = fare - voucherDiscount - pointsDiscountCash;
                                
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

                                // Booking created successfully! Wait 3 seconds before closing animation
                                await Future.delayed(Duration(seconds: 3));

                                // Close loading animation
                                Navigator.of(context).pop();

                                // NOW close the booking modal
                                Navigator.of(context).pop();

                                if (bookingType == 'later') {
                                  // For scheduled bookings, show thank you modal
                                  showDialog(
                                    context: context,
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
                                                Navigator.pop(context); // Close dialog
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
                                } else {
                                  // For immediate bookings, show success message and navigate to booking flow
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Booking created successfully!'),
                                      backgroundColor: Colors.green,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );

                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => BookingFlowScreen(
                                        bookingId: bookingId,
                                        pickupLocation: _pickupLocation,
                                        destination: _destination,
                                        pickupLat: _pickupLatLng!.latitude,
                                        pickupLng: _pickupLatLng!.longitude,
                                        destLat: _destinationLatLng!.latitude,
                                        destLng: _destinationLatLng!.longitude,
                                        stops: _stops.map((stop) => {
                                          'latitude': stop.latitude,
                                          'longitude': stop.longitude,
                                        }).toList(),
                                        stopAddresses: _stopAddresses,
                                        fare: discountedFare,
                                        estimatedTime: estimatedTime,
                                      ),
                                    ),
                                  );
                                }
                              } catch (e) {
                                // Close loading animation on error immediately
                                Navigator.of(context).pop();
                                
                                // Close booking modal
                                Navigator.of(context).pop();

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
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            child: isLoading
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        height: 18,
                                        width: 18,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        isProcessingOnlinePayment ? 'Processing Payment...' : 'Creating Booking...',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    'Confirm & Book Ride',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                        ),

                        SizedBox(height: 10),

                        // Cancel Button
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: TextButton(
                            onPressed: isLoading ? null : () {
                              Navigator.pop(context);
                            },
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[700],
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
    double pointsRedeemed = 0.0,}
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
        
        // Double the base fare when stops are present
        fareBreakdown = FareBreakdown(
          baseFare: fareBreakdown.baseFare * 2,
          distanceKm: fareBreakdown.distanceKm,
          distanceCharge: fareBreakdown.distanceCharge,
          estimatedTimeMinutes: fareBreakdown.estimatedTimeMinutes,
          timeCharge: fareBreakdown.timeCharge,
          tollFee: fareBreakdown.tollFee,
          baseTotalFare: fareBreakdown.baseTotalFare + fareBreakdown.baseFare, // Add extra baseFare to total
          driverFare: fareBreakdown.driverFare + fareBreakdown.baseFare, // Driver also gets extra base
          userFare: fareBreakdown.userFare + fareBreakdown.baseFare, // User pays extra base
          driverCommission: fareBreakdown.driverCommission,
          userBookingFee: fareBreakdown.userBookingFee,
          driverCommissionRate: fareBreakdown.driverCommissionRate,
          geofenceMultiplier: fareBreakdown.geofenceMultiplier,
          geofenceName: fareBreakdown.geofenceName,
          geofenceType: fareBreakdown.geofenceType,
          fareBeforeMultiplier: fareBreakdown.fareBeforeMultiplier + fareBreakdown.baseFare,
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

      // Handle different payment methods
      if (isWalletPayment) {
        // Wallet Payment - deduct from wallet balance
        
        // Check if wallet has sufficient balance
        if (_walletBalance < fare) {
          throw Exception('Insufficient wallet balance. Please top up or use another payment method.');
        }
        
        // Deduct fare from wallet
        await FirebaseFirestore.instance
            .collection('users')
            .doc(userId)
            .update({
          'walletBalance': FieldValue.increment(-fare),
        });
        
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
        });
        
        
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

        // Close booking modal
        Navigator.pop(context);
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Wallet payment successful! Booking confirmed.'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );

        // Navigate to booking flow for immediate bookings
        if (bookingType == 'now') {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => BookingFlowScreen(
                bookingId: bookingId,
                pickupLocation: _pickupLocation,
                destination: _destination,
                pickupLat: _pickupLatLng!.latitude,
                pickupLng: _pickupLatLng!.longitude,
                destLat: _destinationLatLng!.latitude,
                destLng: _destinationLatLng!.longitude,
                stops: _stops.map((stop) => {
                  'latitude': stop.latitude,
                  'longitude': stop.longitude,
                }).toList(),
                stopAddresses: _stopAddresses,
                fare: fare,
                estimatedTime: estimatedTime,
              ),
            ),
          );
        } else {
          // For scheduled bookings, show thank you modal
          showDialog(
            context: context,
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
                        Navigator.pop(context); // Close dialog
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
      } else if (paymentMethod == 'maya' || paymentMethod == 'gcash') {
        // E-Wallet Payment (Maya/PayMaya or GCash)
        final ewalletType = paymentMethod == 'maya' ? 'PAYMAYA' : 'GCASH';
        final paymentApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/payments/create-ewallet-payment'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': paymentApiKey,
          },
          body: jsonEncode({
            'amount': fare,
            'orderId': orderId,
            'customerName': userData['fullName'] ?? 'User',
            'customerEmail': userData['email'] ?? '',
            'customerPhone': userData['phoneNumber'] ?? '',
            'ewalletType': ewalletType,
            'description': 'XICAR Ride Payment - $_pickupLocation to $_destination',
            'userId': userId,
          }),
        );

        if (response.statusCode == 200) {
          responseData = jsonDecode(response.body);
          paymentUrl = responseData!['payment_url'];
        } else {
          final errorBody = jsonDecode(response.body);
          throw Exception(errorBody['message'] ?? 'Failed to create $ewalletType payment');
        }
      } else if (paymentMethod == 'qrph') {
        // QR Code Payment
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
            'description': 'XICAR Ride Payment - $_pickupLocation to $_destination',
            'userId': userId,
          }),
        );

        if (response.statusCode == 200) {
          responseData = jsonDecode(response.body);
          qrString = responseData!['qr_string'];
        } else {
          final errorBody = jsonDecode(response.body);
          throw Exception(errorBody['message'] ?? 'Failed to create QR payment');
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
        status: isCardPayment ? 'completed' : 'pending',
        paymentId: responseData?['payment_id'] ?? responseData?['qr_id'] ?? responseData?['charge_id'] ?? '',
        description: 'XICAR Ride Payment - $_pickupLocation to $_destination',
      );

      // Store payment ID for status checking
      _currentPaymentId = responseData?['payment_id'] ?? responseData?['qr_id'] ?? responseData?['charge_id'];

      // For card payments, create booking immediately since payment is instant
      if (isCardPayment && responseData != null) {
        onProcessingComplete(); // Turn off processing indicator for card payment
        
        final chargeStatus = responseData['status'];
        
        if (chargeStatus == 'CAPTURED' || chargeStatus == 'AUTHORIZED') {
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
            paymentMethod: 'card',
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

          // Close booking modal
          Navigator.pop(context);
          
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Card payment successful! Booking confirmed.'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );

          // Navigate to booking flow for immediate bookings
          if (bookingType == 'now') {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => BookingFlowScreen(
                  bookingId: bookingId,
                  pickupLocation: _pickupLocation,
                  destination: _destination,
                  pickupLat: _pickupLatLng!.latitude,
                  pickupLng: _pickupLatLng!.longitude,
                  destLat: _destinationLatLng!.latitude,
                  destLng: _destinationLatLng!.longitude,
                  stops: _stops.map((stop) => {
                    'latitude': stop.latitude,
                    'longitude': stop.longitude,
                  }).toList(),
                  stopAddresses: _stopAddresses,
                  fare: fare,
                  estimatedTime: estimatedTime,
                ),
              ),
            );
          }
        } else {
          throw Exception('Card payment failed: $chargeStatus');
        }
      }
      // Show payment UI based on payment method
      else if (paymentMethod == 'qrph' && qrString != null) {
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
        );
        onProcessingComplete(); // Turn off processing after QR payment dialog closes
      } else if (paymentUrl != null) {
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
        );
        
        // Check payment status after webview closes
        final paymentSuccess = await _checkPaymentStatus(_currentPaymentId!, maxAttempts: 20);
        
        onProcessingComplete(); // Turn off processing after webview closes
        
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
          );
        } else {
          // Payment not completed or failed - just close the modal
          Navigator.of(context).pop(); // Close confirm booking modal
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Payment was not completed. Please try again.'),
              backgroundColor: Colors.orange,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        throw Exception('No payment URL or QR code generated');
      }
    } catch (e) {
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
    }
  ) async {
    late WebViewController webViewController;
    String? paymentId = _currentPaymentId; // Store the payment ID we got from create-payment
    bool launchedExternalApp = false;
    bool isCheckingPayment = false;
    bool paymentSuccessHandled = false; // Prevent duplicate success handling
    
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
            if ((request.url.contains('/payment/success') || request.url.contains('payment-success')) && 
                !paymentSuccessHandled) {
              paymentSuccessHandled = true;
              
              // Close modal and handle success
              Navigator.of(context).pop();
              
              // Show verifying dialog
              showDialog(
                context: context,
                barrierDismissible: false,
                builder: (ctx) => Center(
                  child: Container(
                    padding: EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Verifying payment...', style: TextStyle(fontSize: 16)),
                      ],
                    ),
                  ),
                ),
              );
              
              // Create booking directly since we know payment succeeded
              Navigator.of(context).pop(); // Close verifying dialog
              _handleSuccessfulPayment(context, orderId, fare, fareBreakdown, bookingType, scheduledDate, scheduledTime, notes: notes, quietRide: quietRide, chargeId: paymentId, paymentMethod: paymentMethod, appliedVouchers: appliedVouchers, voucherDiscount: voucherDiscount, originalFare: originalFare, pointsDiscount: pointsDiscount, pointsRedeemed: pointsRedeemed);
              
              return NavigationDecision.prevent;
            }
            
            return NavigationDecision.navigate;
          },
          onPageStarted: (String url) async {
            
            // Handle success/failure/cancel URLs (backup - also handled in onNavigationRequest)
            if ((url.contains('success') || url.contains('payment-success')) && !paymentSuccessHandled) {
              paymentSuccessHandled = true;
              Navigator.of(context).pop(); // Close payment modal
              
              // Show checking payment status
              showDialog(
                context: context,
                barrierDismissible: false,
                builder: (context) => Center(
                  child: Container(
                    padding: EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Verifying payment...', style: TextStyle(fontSize: 16)),
                      ],
                    ),
                  ),
                ),
              );
              
              // Poll payment status
              bool paymentSuccess = await _checkPaymentStatus(paymentId!, maxAttempts: 10);
              Navigator.of(context).pop(); // Close loading dialog
              
              if (paymentSuccess) {
                _handleSuccessfulPayment(context, orderId, fare, fareBreakdown, bookingType, scheduledDate, scheduledTime, notes: notes, quietRide: quietRide, chargeId: paymentId, paymentMethod: paymentMethod, appliedVouchers: appliedVouchers, voucherDiscount: voucherDiscount, originalFare: originalFare, pointsDiscount: pointsDiscount, pointsRedeemed: pointsRedeemed);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Payment verification timeout. Please check your bookings or contact support.'),
                    backgroundColor: Colors.orange,
                    behavior: SnackBarBehavior.floating,
                    duration: Duration(seconds: 5),
                  ),
                );
              }
            } else if (url.contains('failure') || url.contains('payment-failed')) {
              Navigator.of(context).pop(); // Close payment modal
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('❌ Payment failed. Please try again or use a different payment method.'),
                  backgroundColor: Colors.red,
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 4),
                ),
              );
            } else if (url.contains('cancel') || url.contains('payment-cancelled')) {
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

    // Show payment modal
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            // When returning from external app, auto-check payment
            if (launchedExternalApp && !isCheckingPayment) {
              isCheckingPayment = true;
              Future.delayed(Duration(seconds: 2), () async {
                final success = await _checkPaymentStatus(paymentId!, maxAttempts: 15);
                if (success && context.mounted) {
                  Navigator.of(context).pop(); // Close webview modal
                }
                isCheckingPayment = false;
              });
            }
            
            return Container(
              height: MediaQuery.of(context).size.height * 0.9,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                ),
              ),
              child: Column(
                children: [
                  // Header
                  Container(
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: ThemeService.c600,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(20),
                        topRight: Radius.circular(20),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          'Complete Payment',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Spacer(),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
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
            );
          },
        );
      },
    );
  }

  // Check payment status by polling the webhook backend
  Future<bool> _checkPaymentStatus(String paymentId, {int maxAttempts = 10}) async {
    int attempts = 0;
    
    while (attempts < maxAttempts) {
      try {
        final statusApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.get(
          Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/webhooks/payment-status/$paymentId'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': statusApiKey,
          },
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final status = data['status'];
          
          if (status == 'completed' || status == 'paid') {
            return true; // Payment successful
          } else if (status == 'failed' || status == 'expired') {
            return false; // Payment failed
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
    }
  ) async {
    try {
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
      );
      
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
        // Refresh selected vouchers so next booking has updated eligibility
        _loadSelectedVouchers();
      }

      // Close booking modal
      Navigator.pop(context);
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Payment successful! Booking confirmed.'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Navigate to booking flow for immediate bookings
      if (bookingType == 'now') {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => BookingFlowScreen(
              bookingId: bookingId,
              pickupLocation: _pickupLocation,
              destination: _destination,
              pickupLat: _pickupLatLng!.latitude,
              pickupLng: _pickupLatLng!.longitude,
              destLat: _destinationLatLng!.latitude,
              destLng: _destinationLatLng!.longitude,
              stops: _stops.map((stop) => {
                'latitude': stop.latitude,
                'longitude': stop.longitude,
              }).toList(),
              stopAddresses: _stopAddresses,
              fare: fare,
              estimatedTime: estimatedTime,
            ),
          ),
        );
      }
    } catch (e) {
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
    double pointsRedeemed = 0.0,}
  ) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: EdgeInsets.all(24),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Row(
                children: [
                  Icon(Icons.qr_code, color: Colors.purple[600], size: 28),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Scan to Pay',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: Icon(Icons.close),
                  ),
                ],
              ),
              SizedBox(height: 16),

              // Amount
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.purple[50],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      'Amount to Pay',
                      style: TextStyle(
                        color: Colors.grey[700],
                        fontSize: 14,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      '₱${fare.round()}',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Colors.purple[700],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 20),

              // QR Code
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: Colors.grey[300]!, width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(
                  data: qrString,
                  version: QrVersions.auto,
                  size: 200.0,
                  backgroundColor: Colors.white,
                ),
              ),
              SizedBox(height: 20),

              // Instructions
              Text(
                'Scan this QR code with your banking app or any QRPH-supported app',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.grey[600],
                  fontSize: 13,
                ),
              ),
              SizedBox(height: 20),

              // Confirm Payment Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    Navigator.of(dialogContext).pop();
                    // Wait a bit for payment to process
                    await Future.delayed(Duration(seconds: 2));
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
                      paymentMethod: paymentMethod ?? 'qrph',
                      appliedVouchers: appliedVouchers,
                      voucherDiscount: voucherDiscount,
                      originalFare: originalFare,
                      pointsDiscount: pointsDiscount,
                      pointsRedeemed: pointsRedeemed,
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.purple[600],
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'I\'ve Completed Payment',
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
  
  // 🎯 REBATE POINTS
  double _rewardPoints = 0.0;
  List<Map<String, dynamic>> _pointsHistory = [];
  bool _isLoadingPointsHistory = true;
  bool _hasLoadedPointsHistory = false; // Prevent re-fetching on every tab switch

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
  }

  @override
  void dispose() {
    _tabController.dispose();
    _balanceSubscription?.cancel();
    _feesSubscription?.cancel();
    super.dispose();
  }

  // 🎯 Load rebate points history — cached first, then fresh from Firestore
  Future<void> _loadPointsHistory() async {
    // Skip if already loaded (prevents re-fetch on tab switches)
    if (_hasLoadedPointsHistory && _pointsHistory.isNotEmpty) return;

    // 1. Load cached history instantly from SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString('cached_points_history');
      if (cached != null && cached.isNotEmpty) {
        final List<dynamic> decoded = json.decode(cached);
        final cachedHistory = decoded.map((item) => Map<String, dynamic>.from(item as Map)).toList();
        if (mounted && _pointsHistory.isEmpty) {
          setState(() {
            _pointsHistory = cachedHistory;
            _isLoadingPointsHistory = false;
          });
        }
      }
    } catch (e) {
    }

    // 2. Fetch fresh data from Firestore in background
    try {
      final rebateService = RebatePointsService();
      final history = await rebateService.getPointsHistory(limit: 50);
      if (mounted) {
        setState(() {
          _pointsHistory = history;
          _isLoadingPointsHistory = false;
          _hasLoadedPointsHistory = true;
        });
      }
      // 3. Cache the fresh data for next time
      _cachePointsHistory(history);
    } catch (e) {
      if (mounted) setState(() => _isLoadingPointsHistory = false);
    }
  }

  /// Save points history to SharedPreferences for instant loading next time
  Future<void> _cachePointsHistory(List<Map<String, dynamic>> history) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Convert Timestamps to ISO strings for JSON serialization
      final serializable = history.map((entry) {
        final copy = Map<String, dynamic>.from(entry);
        if (copy['timestamp'] is Timestamp) {
          copy['timestamp'] = (copy['timestamp'] as Timestamp).toDate().toIso8601String();
        }
        return copy;
      }).toList();
      await prefs.setString('cached_points_history', json.encode(serializable));
    } catch (e) {
    }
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
                                        color: isEarned
                                            ? Colors.orange.withOpacity(0.1)
                                            : ThemeService.primary.withOpacity(0.1),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        isEarned ? Icons.stars_rounded : Icons.redeem,
                                        color: isEarned ? Colors.orange : ThemeService.primary,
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
                                      '${isEarned ? "+" : ""}${points.toInt()} pts',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: isEarned ? Colors.orange[700] : ThemeService.c700,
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

  void _setupRealtimeCancellationFees() {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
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
                      '₱${_unpaidCancellationFees.toStringAsFixed(2)} has been deducted from your wallet.',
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

  Future<void> _loadTransactions() async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;
      
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .collection('transactions')
          .orderBy('timestamp', descending: true)
          .limit(10)
          .get();
      
      if (mounted) {
        setState(() {
          _transactions = snapshot.docs.map((doc) {
            final data = doc.data();
            return {
              'id': doc.id,
              ...data,
            };
          }).toList();
          _isLoadingTransactions = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingTransactions = false;
        });
      }
    }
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
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'My Wallet',
          style: TextStyle(
            color: Colors.black87,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Wallet Balance Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF2196F3), Color(0xFF1976D2)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Color(0xFF2196F3).withOpacity(0.3),
                    blurRadius: 20,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Available Balance',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.9),
                          fontSize: 16,
                        ),
                      ),
                      Icon(Icons.account_balance_wallet, color: Colors.white, size: 28),
                    ],
                  ),
                  SizedBox(height: 12),
                  _isLoadingBalance
                      ? SizedBox(
                          height: 42,
                          child: Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            ),
                          ),
                        )
                      : Text(
                          '₱${_walletBalance.toStringAsFixed(2)}',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 42,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                  SizedBox(height: 20),
                  // Action buttons
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            final result = await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const TopUpScreen(),
                              ),
                            );
                            if (result == true) {
                              _loadTransactions();
                            }
                          },
                          icon: Icon(Icons.add, size: 20),
                          label: Text('Top Up'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Color(0xFF2196F3),
                            padding: EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            final result = await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => WithdrawalRequestScreen(
                                  availableBalance: _walletBalance,
                                ),
                              ),
                            );
                            if (result == true) {
                              _loadTransactions();
                            }
                          },
                          icon: Icon(Icons.arrow_upward, size: 20),
                          label: Text('Withdraw'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white.withOpacity(0.2),
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            
            // Withdrawal History Button
            SizedBox(height: 16),

            // 🎯 REBATE POINTS CARD — "Punto Kada Kilometro"
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFFFA726), Color(0xFFFF7043)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.orange.withOpacity(0.3),
                    blurRadius: 12,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.stars_rounded, color: Colors.white, size: 24),
                          SizedBox(width: 8),
                          Text(
                            'Rebate Points',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.9),
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '1 km = 1 pt',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${_rewardPoints.toInt()}',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 38,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(width: 6),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6.0),
                        child: Text(
                          'pts',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.8),
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Spacer(),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '≈ ₱${RebatePointsService.pointsToPesos(_rewardPoints).toStringAsFixed(2)}',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'peso value',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.7),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  SizedBox(height: 14),
                  // Points info
                  Container(
                    padding: EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildPointsInfoItem('1 pt', '= ₱1'),
                        Container(width: 1, height: 24, color: Colors.white.withOpacity(0.3)),
                        _buildPointsInfoItem('10 pts', '= ₱10'),
                        Container(width: 1, height: 24, color: Colors.white.withOpacity(0.3)),
                        _buildPointsInfoItem('Earn', '1 pt/km'),
                      ],
                    ),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Use points as discount on your next ride!',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.85),
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
            ),
            
            // Points History
            if (_pointsHistory.isNotEmpty) ...[
              SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Points History',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  GestureDetector(
                    onTap: _showAllPointsHistory,
                    child: Text(
                      'See All',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: ThemeService.c600,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8),
              ...(_pointsHistory.take(5).map((entry) {
                final type = entry['type'] ?? 'earned';
                final points = (entry['points'] ?? 0).toDouble();
                final desc = entry['description'] ?? '';
                final isEarned = type == 'earned';
                return Container(
                  margin: EdgeInsets.only(bottom: 8),
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey[200]!),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: isEarned ? Colors.orange.withOpacity(0.1) : ThemeService.primary.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isEarned ? Icons.stars_rounded : Icons.redeem,
                          color: isEarned ? Colors.orange : ThemeService.primary,
                          size: 20,
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          desc,
                          style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                        ),
                      ),
                      Text(
                        '${isEarned ? "+" : ""}${points.toInt()} pts',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isEarned ? Colors.orange[700] : ThemeService.c700,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList()),
            ],
            
            SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const WithdrawalHistoryScreen(),
                    ),
                  );
                },
                icon: Icon(Icons.history, size: 20),
                label: Text('View Withdrawal History'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Color(0xFF2196F3),
                  padding: EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  side: BorderSide(color: Color(0xFF2196F3)),
                ),
              ),
            ),
            
            // Unpaid Cancellation Fees Card
            if (!_isLoadingFees && _unpaidCancellationFees > 0) ...[
              SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.orange[600]!, Colors.deepOrange[500]!],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.orange.withOpacity(0.3),
                      blurRadius: 12,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, color: Colors.white, size: 24),
                        SizedBox(width: 8),
                        Text(
                          'Unpaid Cancellation Fees',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 12),
                    Text(
                      '₱${_unpaidCancellationFees.toStringAsFixed(2)}',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _payCancellationFee,
                        icon: Icon(Icons.payment, size: 20),
                        label: Text('Pay from Wallet'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.orange[700],
                          padding: EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            
            SizedBox(height: 32),
            
            // Recent Transactions
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Recent Transactions',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                TextButton(
                  onPressed: () {},
                  child: Text('See All'),
                ),
              ],
            ),
            SizedBox(height: 12),
            
            // Transactions list
            _isLoadingTransactions
                ? Center(
                    child: Padding(
                      padding: EdgeInsets.all(40),
                      child: CircularProgressIndicator(),
                    ),
                  )
                : _transactions.isEmpty
                    ? Container(
                        padding: EdgeInsets.all(40),
                        decoration: BoxDecoration(
                          color: Colors.grey[100],
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.receipt_long_outlined,
                                size: 64,
                                color: Colors.grey[400],
                              ),
                              SizedBox(height: 16),
                              Text(
                                'No transactions yet',
                                style: TextStyle(
                                  fontSize: 16,
                                  color: Colors.grey[600],
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Your wallet transactions will appear here',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey[500],
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        physics: NeverScrollableScrollPhysics(),
                        itemCount: _transactions.length,
                        itemBuilder: (context, index) {
                          final transaction = _transactions[index];
                          final type = transaction['type'] ?? 'unknown';
                          final amount = (transaction['amount'] ?? 0.0).toDouble();
                          final timestamp = transaction['timestamp'] as Timestamp?;
                          final description = transaction['description'] ?? 'Transaction';
                          
                          final isCredit = type == 'topup' || type == 'credit' || type == 'refund';
                          final color = isCredit ? Colors.green : Colors.red;
                          final icon = isCredit ? Icons.add_circle_outline : Icons.remove_circle_outline;
                          final sign = isCredit ? '+' : '-';
                          
                          return Container(
                            margin: EdgeInsets.only(bottom: 12),
                            padding: EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey[200]!),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.1),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(icon, color: color, size: 24),
                                ),
                                SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        description,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      if (timestamp != null) ...[
                                        SizedBox(height: 4),
                                        Text(
                                          _formatTimestamp(timestamp),
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                Text(
                                  '$sign₱${amount.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: color,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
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
        Text(top, style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
        SizedBox(height: 2),
        Text(bottom, style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 11)),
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
      backgroundColor: const Color(0xFFF5F5F5),
      body: _isLoading
          ? Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Profile Card - DYNAMIC
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.05),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        // Profile Picture - DYNAMIC
                        Container(
                          width: 70,
                          height: 70,
                          decoration: BoxDecoration(
                            color: Colors.grey[300],
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: ThemeService.c600,
                              width: 2,
                            ),
                          ),
                          child: _userData?['profileImageUrl'] != null
                              ? ClipOval(
                                  child: CachedNetworkImage(
                                    imageUrl: _userData!['profileImageUrl'],
                                    fit: BoxFit.cover,
                                    placeholder: (context, url) =>
                                        CircularProgressIndicator(strokeWidth: 2),
                                    errorWidget: (context, url, error) => Icon(
                                      Icons.person,
                                      size: 35,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                )
                              : Icon(
                                  Icons.person,
                                  size: 35,
                                  color: Colors.grey[600],
                                ),
                        ),
                        const SizedBox(width: 16),
                        // User Info - DYNAMIC
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _userData?['fullName'] ?? 'User',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black87,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _userData?['phoneNumber'] ?? 'No phone',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey[600],
                                ),
                              ),
                              Text(
                                _userData?['email'] ?? 'No email',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey[600],
                                ),
                              ),
                              // Rating Display
                              if (_userData?['rating'] != null &&
                                  _userData!['rating'] > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Row(
                                    children: [
                                      Icon(Icons.star,
                                          size: 16, color: Colors.amber),
                                      const SizedBox(width: 4),
                                      Text(
                                        _userData!['rating'].toStringAsFixed(1),
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.grey[700],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // Edit Icon
                        IconButton(
                          icon: Icon(Icons.edit, color: ThemeService.c600),
                          onPressed: () async {
                            if (_userData != null) {
                              final result = await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => EditProfileScreen(userData: _userData!),
                                ),
                              );
                              
                              // If result is true, refresh the user data
                              if (result == true) {
                                await _refreshUserData();
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  
                  const SizedBox(height: 16),
                  
                  // Become A Driver Card
                  GestureDetector(
                    onTap: () async {
                      final String url = Platform.isIOS
                          ? 'https://apps.apple.com/ph/app/xicar/id6754921962'
                          : 'https://play.google.com/store/apps/details?id=com.xicardriver';
                      final uri = Uri.parse(url);
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0xFF1E88E5), // Blue 600
                            Color(0xFF1565C0), // Blue 800
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: ThemeService.primary.withOpacity(0.3),
                            blurRadius: 12,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          // Driver Logo
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.1),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(
                                'assets/images/driver logo.png',
                                fit: BoxFit.contain,
                                errorBuilder: (context, error, stackTrace) {
                                  return Icon(
                                    Icons.directions_car,
                                    size: 32,
                                    color: ThemeService.c600,
                                  );
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          // Text Content
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Become A Driver',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Earn money on your own schedule. Drive with Xicar today!',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.white.withOpacity(0.9),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Arrow icon
                          Icon(
                            Icons.arrow_forward_ios,
                            size: 16,
                            color: Colors.white.withOpacity(0.8),
                          ),
                        ],
                      ),
                    ),
                  ),
            
            const SizedBox(height: 24),
            
            // General Section
            Text(
              'General',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 12),
            
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                children: [
                  _buildSettingsItem('Payment Methods', Icons.lock_outline, comingSoon: true, disabled: true),
                  _buildDivider(),
                  _buildSettingsItem('Vouchers & Promos', Icons.arrow_forward_ios),
                  _buildDivider(),
                  _buildSettingsItem('Theme', Icons.arrow_forward_ios),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Support Section
            Text(
              'Support',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 12),
            
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                children: [
                  _buildSettingsItem('Contact Us', Icons.arrow_forward_ios),
                  _buildDivider(),
                  _buildSettingsItem('About us', Icons.arrow_forward_ios),
                  _buildDivider(),
                  _buildSettingsItem('Privacy Policy', Icons.arrow_forward_ios),
                  _buildDivider(),
                  _buildSettingsItem('Term of Service', Icons.arrow_forward_ios),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Settings Section
            Text(
              'Settings',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 12),
            
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                children: [
                  _buildSettingsItem('Update Password', Icons.arrow_forward_ios),
                  _buildDivider(),
                  _buildSettingsItem('Email Verification', Icons.arrow_forward_ios,
                    showRedDot: !(FirebaseAuth.instance.currentUser?.emailVerified ?? false),
                  ),
                  _buildDivider(),
                  _buildSettingsItem('Delete Account', Icons.arrow_forward_ios, isDeleteAccount: true),
                  _buildDivider(),
                  _buildSettingsItem('Logout', null, isLogout: true),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // App Version
            Center(
              child: Text(
                'Version v1.0.0.1',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey[500],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsItem(
    String title, 
    IconData? trailingIcon, 
    {bool isLogout = false, bool isDeleteAccount = false, String? badge, bool comingSoon = false, bool disabled = false, bool showRedDot = false}
  ) {
    return Opacity(
      opacity: disabled ? 0.6 : 1.0,
      child: ListTile(
      title: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                color: (isLogout || isDeleteAccount) ? Colors.red : Colors.black87,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (comingSoon) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: ThemeService.c50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: ThemeService.c200,
                ),
              ),
              child: Text(
                'Coming Soon',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: ThemeService.c700,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ] else if (badge != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: badge == 'Verified' ? Colors.green[50] : Colors.orange[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: badge == 'Verified' ? Colors.green[200]! : Colors.orange[200]!,
                ),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: badge == 'Verified' ? Colors.green[700] : Colors.orange[700],
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
      trailing: trailingIcon != null 
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showRedDot)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      Icons.error,
                      size: 20,
                      color: Colors.red,
                    ),
                  ),
                Icon(
                  trailingIcon,
                  size: 16,
                  color: Colors.grey[400],
                ),
              ],
            )
          : null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
          : (isLogout 
              ? _handleLogout 
              : (isDeleteAccount
                  ? () => _navigateToDeleteAccount()
                  : () => _navigateToPage(title))),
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
      case 'Payment Methods':
        // Locked - coming soon
        return;
      case 'Vouchers & Promos':
        _navigateToVouchersPage();
        return;
      case 'Theme':
        page = const ThemeScreen();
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
    }

    if (page != null) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => page!),
      );
    }
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      color: Colors.grey[200],
      indent: 16,
      endIndent: 16,
    );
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
