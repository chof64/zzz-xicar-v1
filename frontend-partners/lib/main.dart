import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:app_links/app_links.dart';
import 'package:lottie/lottie.dart';
import 'dart:async';
import 'firebase_options.dart';
import 'auth_screens.dart';
import 'home_page.dart';
import 'user_service.dart';
import 'splash_screen.dart';
import 'rider_location_service.dart';
import 'global_booking_notifier.dart';
import 'onboarding_notice_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'utils/app_logger.dart';
import 'utils/startup_logger.dart';
import 'services/app_security_service.dart';
import 'services/signing_debug_service.dart';
import 'services/app_update_service.dart';
import 'services/app_maintenance_service.dart';
import 'widgets/update_modal.dart';
import 'services/upload_progress_service.dart';
import 'wallet_page.dart';
import 'topup_receipt_page.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

void main() async {
  // Set up global exception handler for uncaught Flutter errors
  FlutterError.onError = (FlutterErrorDetails details) {
    StartupLogger.logError('UNCAUGHT FLUTTER ERROR', details.exception, details.stack);
  };

  StartupLogger.log('=== APP STARTUP INITIATED ===');
  StartupLogger.logInit('Flutter', 'ensureInitialized() started');
  
  try {
    WidgetsFlutterBinding.ensureInitialized();
    StartupLogger.logSuccess('Flutter binding initialized');
  } catch (e) {
    StartupLogger.logError('Flutter binding initialization failed', e);
    rethrow;
  }

  // Suppress all print() output in release builds (prevents ADB log leaks)
  AppLogger.runGuarded(() async {
    try {
      StartupLogger.log('Entering AppLogger.runGuarded() zone');

      // Initialize freeRASP app integrity monitoring (Play Integrity / App Attest)
      // Timeout after 5s so the app always launches even if security init fails
      StartupLogger.logInit('AppSecurityService', 'initializeAppIntegrity() started');
      try {
        await AppSecurityService.initializeAppIntegrity().timeout(
          const Duration(seconds: 5),
        );
        StartupLogger.logSuccess('AppSecurityService initialized');
      } catch (e) {
        StartupLogger.logError('AppSecurityService.initializeAppIntegrity() failed', e);
        // Don't block app startup — security monitoring is non-critical for launch
      }

      // Initialize Firebase — always attempt so the DEFAULT app is always created.
      // The background service isolate may have initialized a named app ('BackgroundService')
      // which would make Firebase.apps.isEmpty return false, causing us to skip default init.
      // We always init and treat duplicate-app as success.
      StartupLogger.logInit('Firebase', 'initialization started');
      try {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        StartupLogger.logSuccess('Firebase initialized successfully');
      } catch (e, stackTrace) {
        if (e.toString().contains('duplicate-app')) {
          StartupLogger.logFirebase('Firebase default app already initialized — continuing');
        } else {
          StartupLogger.logError('Firebase.initializeApp() failed', e, stackTrace);
        }
      }

      // Verify Firebase is accessible
      try {
        StartupLogger.logFirebase('Verifying Firebase Firestore connectivity...');
        await FirebaseFirestore.instance.collection('_test').limit(1).get().timeout(Duration(seconds: 5));
        StartupLogger.logSuccess('Firebase Firestore accessible');
      } catch (e) {
        // Connectivity test failed - this is normal on simulators without proper setup
        // Just log a debug message and continue
        StartupLogger.logInit('Firebase', 'Connectivity test skipped (normal on simulators)');
      }

      // DEBUG: Log actual signing cert hash to Firestore (DELETE after fixing production issue)
      StartupLogger.logInit('SigningDebugService', 'logging signing info');
      try {
        SigningDebugService.logSigningInfo();
        StartupLogger.logSuccess('Signing info logged');
      } catch (e) {
        StartupLogger.logError('SigningDebugService.logSigningInfo() failed', e);
      }

      // Register background message handler (must be top-level function)
      StartupLogger.logInit('FirebaseMessaging', 'registering background handler');
      try {
        FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
        StartupLogger.logSuccess('Firebase background message handler registered');
      } catch (e) {
        StartupLogger.logError('FirebaseMessaging background handler registration failed', e);
      }

      // Initialize background service for location tracking
      StartupLogger.logInit('RiderLocationService', 'initialization started');
      try {
        await RiderLocationService.initialize();
        StartupLogger.logSuccess('RiderLocationService initialized');
      } catch (e) {
        StartupLogger.logError('RiderLocationService.initialize() failed', e);
        // Don't crash the app - service will be initialized later when user logs in
      }

      StartupLogger.log('All startup checks completed, launching MyApp()');
      runApp(MyApp());
    } catch (e, stackTrace) {
      StartupLogger.logError('CRITICAL: Startup sequence failed', e, stackTrace);
      // Never rethrow here — an unhandled async error in the zone crashes the app
      // with a blank screen in release mode. Show a fallback UI instead.
      runApp(const _StartupErrorApp());
    }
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
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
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

/// Shown when the startup sequence fails unexpectedly (prevents blank crash screen).
class _StartupErrorApp extends StatelessWidget {
  const _StartupErrorApp();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Color(0xFF1E3A8A),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, color: Colors.white, size: 64),
                SizedBox(height: 24),
                Text(
                  'Unable to start app',
                  style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 12),
                Text(
                  'Please close and reopen the app. If the issue persists, try reinstalling.',
                  style: TextStyle(color: Colors.white70, fontSize: 15),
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

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    StartupLogger.logInit('MyApp', 'initState() started');
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && AppSecurityService.hasCriticalThreat) {
        StartupLogger.logCritical('AppSecurityService detected critical threat - blocking app');
        setState(() => _blocked = true);
      } else {
        StartupLogger.logSuccess('AppSecurityService security check passed');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    StartupLogger.logBuild('MyApp');
    if (_blocked) {
      StartupLogger.log('Building CompromisedDeviceApp');
      return const _CompromisedDeviceApp();
    }
    return MaterialApp(
      title: 'Xicar Taxi',
      debugShowCheckedModeBanner: false,
      navigatorKey: NavigationService.navigatorKey, // Global navigation key
      home: AnimatedSplashScreenPage(nextScreen: AuthWrapper()),
      builder: (context, child) {
        return Stack(
          children: [
            child ?? const SizedBox.shrink(),
            const UploadProgressOverlay(),
          ],
        );
      },
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  _AuthWrapperState createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isLoading = true;
  bool _isLoggedIn = false;
  AppMaintenanceInfo _maintenanceInfo = AppMaintenanceInfo.none;
  late AppLinks _appLinks;
  StreamSubscription? _linkSubscription;

  @override
  void initState() {
    super.initState();
    StartupLogger.logInit('AuthWrapper', 'initState() started');
    _initDeepLinks();
    _runStartupChecks();
  }

  @override
  void dispose() {
    StartupLogger.log('AuthWrapper disposing');
    _linkSubscription?.cancel();
    super.dispose();
  }

  void _initDeepLinks() {
    StartupLogger.logInit('DeepLinks', 'initialization started');
    try {
      _appLinks = AppLinks();

      // Handle cold-start deep link
      _appLinks.getInitialLink().then((uri) {
        if (uri != null) {
          StartupLogger.log('Cold-start deep link detected: $uri');
          _handleDeepLink(uri);
        } else {
          StartupLogger.log('No cold-start deep link found');
        }
      }).catchError((e) {
        StartupLogger.logError('Error getting initial deep link', e);
      });

      // Handle warm-start deep links
      _linkSubscription = _appLinks.uriLinkStream.listen((uri) {
        StartupLogger.log('Warm-start deep link detected: $uri');
        _handleDeepLink(uri);
      }, onError: (e) {
        StartupLogger.logError('Error listening to deep links', e);
      });
      StartupLogger.logSuccess('DeepLinks initialized');
    } catch (e) {
      StartupLogger.logError('DeepLinks initialization failed', e);
    }
  }

  void _handleDeepLink(Uri uri) async {
    final ctx = NavigationService.navigatorKey.currentContext;
    if (ctx == null) return;

    String? action;

    // Handle https://apixicar.xicar.net/payment/* or /driver-payment/* universal links (AASA)
    if (uri.scheme == 'https' &&
        uri.host == 'apixicar.xicar.net' &&
        uri.pathSegments.isNotEmpty &&
        (uri.pathSegments.first == 'payment' ||
            uri.pathSegments.first == 'driver-payment')) {
      if (uri.pathSegments.length >= 2) {
        action = uri.pathSegments[1]; // success, failed, cancelled
      }
    } else if (uri.scheme == 'xicardriver') {
      // Custom scheme: xicardriver://payment-success
      action = uri.host; // payment-success, payment-failed, payment-cancelled
      // Normalize: strip 'payment-' prefix to match
      if (action.startsWith('payment-') == true) {
        action = action.substring(8); // 'success', 'failed', 'cancelled'
      }
    }

    if (action == null) return;

    final orderId = uri.queryParameters['order_id'];
    final method = uri.queryParameters['method'] ?? '';

    if (action == 'success') {
      // Pop back to home first
      Navigator.of(
        ctx,
      ).popUntil((route) => route.isFirst || route.settings.name == '/home');

      // Fetch amount from Firestore using order_id, then show receipt
      double amount = 0;
      if (orderId != null && orderId != 'unknown') {
        try {
          final snap = await FirebaseFirestore.instance
              .collection('DriversWalletTransactions')
              .where('orderId', isEqualTo: orderId)
              .limit(1)
              .get();
          if (snap.docs.isNotEmpty) {
            amount = (snap.docs.first.data()['amount'] ?? 0).toDouble();
          }
        } catch (_) {}
      }

      // Navigate to wallet, then push receipt on top
      Navigator.of(
        ctx,
      ).push(MaterialPageRoute(builder: (_) => WalletPage())).then((_) {});

      // Small delay to let wallet page settle, then show receipt
      Future.delayed(const Duration(milliseconds: 300), () {
        final navCtx = NavigationService.navigatorKey.currentContext;
        if (navCtx != null) {
          Navigator.of(navCtx).push(
            MaterialPageRoute(
              builder: (_) => TopUpReceiptPage(
                amount: amount,
                orderId: orderId ?? 'N/A',
                method: method,
                date: DateTime.now(),
              ),
            ),
          );
        }
      });
    } else if (action == 'failed' || action == 'cancelled') {
      Navigator.of(
        ctx,
      ).popUntil((route) => route.isFirst || route.settings.name == '/home');
      Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => WalletPage()));
      ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(
          content: Text(
            'Payment was cancelled or failed.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _runStartupChecks() async {
    StartupLogger.logInit('Startup Checks', 'checking maintenance status');
    try {
      final maintenanceInfo = await AppMaintenanceService.checkForMaintenance(
        isDriver: true,
      );
      StartupLogger.log('Maintenance check result: enabled=${maintenanceInfo.enabled}');
      
      StartupLogger.logInit('Startup Checks', 'checking login status');
      final isLoggedIn = await UserService.isUserLoggedIn();
      StartupLogger.log('Login check result: $isLoggedIn');
      
      if (mounted) {
        setState(() {
          _maintenanceInfo = maintenanceInfo;
          _isLoggedIn = isLoggedIn;
          _isLoading = false;
        });
        StartupLogger.logSuccess('Startup checks completed, UI state updated');

        // Show onboarding notice if user is logged in and hasn't disabled it
        if (_isLoggedIn && !_maintenanceInfo.enabled) {
          _checkAndShowOnboardingNotice();
          _checkForAppUpdate();
        }
      } else {
        StartupLogger.logError('AuthWrapper was disposed before startup checks completed', null);
      }
    } catch (e, stackTrace) {
      StartupLogger.logError('_runStartupChecks() failed', e, stackTrace);
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _checkAndShowOnboardingNotice() async {
    try {
      StartupLogger.log('Checking onboarding notice preference');
      final prefs = await SharedPreferences.getInstance();
      final showNotice = prefs.getBool('show_onboarding_notice') ?? true;
      StartupLogger.log('Onboarding notice show preference: $showNotice');

      if (showNotice) {
        // Delay to let the HomePage build first
        Future.delayed(Duration(milliseconds: 500), () {
          if (mounted) {
            StartupLogger.log('Showing onboarding notice');
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => OnboardingNoticePage(),
                fullscreenDialog: true,
              ),
            );
          }
        });
      }
    } catch (e) {
      StartupLogger.logError('_checkAndShowOnboardingNotice() failed', e);
    }
  }

  // elliecode — Auto-detect a newer version from the store and force an update.
  // Android handles its own blocking UI (Play in-app immediate); iOS returns
  // info so we show the forced modal that opens the App Store.
  Future<void> _checkForAppUpdate() async {
    try {
      StartupLogger.log('Checking for app updates');
      final info = await AppUpdateService.checkStoreForUpdate();
      StartupLogger.log('App update check result: updateAvailable=${info.updateAvailable}');
      if (info.updateAvailable && mounted) {
        // Small delay to let the HomePage build first
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) {
          StartupLogger.log('Showing update modal');
          await showUpdateModal(context, info: info);
        }
      }
    } catch (e) {
      StartupLogger.logError('_checkForAppUpdate() failed', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      StartupLogger.logBuild('AuthWrapper (loading state)');
      return Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF1E40AF)),
        ),
      );
    }

    if (_maintenanceInfo.enabled) {
      StartupLogger.logBuild('AuthWrapper (maintenance mode)');
      return MaintenanceScreen(info: _maintenanceInfo);
    }

    StartupLogger.logBuild('AuthWrapper (${_isLoggedIn ? "HomePage" : "LandingPage"})');
    return _isLoggedIn ? HomePage() : LandingPage();
  }
}

class MaintenanceScreen extends StatelessWidget {
  final AppMaintenanceInfo info;

  const MaintenanceScreen({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    final message = info.maintenanceMessage.isNotEmpty
        ? info.maintenanceMessage
        : 'XICAR Driver is currently under maintenance. Please check back soon.';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 150,
                  height: 150,
                  child: Lottie.asset(
                    'assets/images/HbK5GeieKT.json',
                    fit: BoxFit.contain,
                    repeat: true,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Maintenance Mode',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 16,
                    height: 1.45,
                  ),
                ),
                if (info.estimatedDuration.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      'Estimated duration: ${info.estimatedDuration}',
                      style: const TextStyle(
                        color: Color(0xFF1E40AF),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LandingPage extends StatelessWidget {
  const LandingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1E3A8A), Color(0xFF3B82F6)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(60),
                  child: Image.asset(
                    'images/driver logo.png',
                    width: 120,
                    height: 120,
                    fit: BoxFit.cover,
                  ),
                ),
                SizedBox(height: 30),
                Text(
                  'XICAR DRIVER',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 10),
                Text(
                  'Your Ride Partner',
                  style: TextStyle(fontSize: 16, color: Colors.white70),
                ),
                SizedBox(height: 50),
                ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => AuthSelectionScreen(),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Color(0xFF1E3A8A),
                    padding: EdgeInsets.symmetric(horizontal: 40, vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    'GET STARTED',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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
