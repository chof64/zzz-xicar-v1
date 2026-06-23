import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart' as maplibre;
import 'navigation_page_complete.dart'; // 🔥 FOR NAVIGATION AFTER ACCEPTING BOOKING
import 'booking_preview_page.dart'; // 🔥 FOR PREVIEW BUTTON
import 'services/local_accept_booking.dart';
import 'services/fare_settings_service.dart';

/// Global service that listens for new bookings and shows pop-up modals
/// Works from any screen in the app
class GlobalBookingNotifier {
  static final GlobalBookingNotifier _instance =
      GlobalBookingNotifier._internal();
  factory GlobalBookingNotifier() => _instance;
  GlobalBookingNotifier._internal();

  StreamSubscription<QuerySnapshot>? _bookingSubscription;
  StreamSubscription? _riderCitySubscription;
  Set<String> _processedBookingIds = {};
  bool _isInitialized = false;
  bool _isShowingPopup = false; // Prevent concurrent popup attempts
  String? _currentRiderId;
  String? _riderCurrentCity;
  double? _riderLatitude;
  double? _riderLongitude;
  bool _isDriverOnline = false;
  BuildContext?
  _homePageContext; // Store home_page context for reliable popup showing
  final AudioPlayer _audioPlayer = AudioPlayer();
  static const double _maxPickupRadiusKm = 3.0; // Only show bookings within 3km

  /// Initialize the global booking listener
  /// 🔥 FIX: Always re-initialize when called (removed early return for _isInitialized)
  Future<void> initialize(BuildContext context) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        return;
      }

      _currentRiderId = user.uid;

      // Load already shown bookings from SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      final shownBookings = prefs.getStringList('shown_booking_popups') ?? [];
      _processedBookingIds = Set.from(shownBookings);

      // 🔥 FIX: Clean up old processed bookings to prevent unbounded growth
      if (_processedBookingIds.length > 100) {
        final List<String> idList = _processedBookingIds.toList();
        _processedBookingIds = Set.from(idList.sublist(idList.length - 50));
        _saveProcessedBookings();
      }

      _isInitialized = true;
    } catch (e) {}
  }

  /// Start listening for new bookings
  /// 🔥 FIX: Force-restart listener every time (cancel old one if exists)
  void startListening(BuildContext context) {
    if (!_isInitialized) {
      return;
    }

    // Store home_page context so Firestore listener can use it for popups
    _homePageContext = context;

    // Cancel existing listener before creating new one (force restart)
    _bookingSubscription?.cancel();
    _bookingSubscription = null;
    _riderCitySubscription?.cancel();
    _riderCitySubscription = null;

    // Listen to rider's document to get current city, location, and online status
    _riderCitySubscription = FirebaseFirestore.instance
        .collection('riders')
        .doc(_currentRiderId)
        .snapshots()
        .listen((snapshot) {
          if (snapshot.exists) {
            final data = snapshot.data();
            final location = data?['location'] as Map<String, dynamic>?;
            _riderCurrentCity = location?['city'] as String?;
            _riderLatitude = (location?['latitude'] as num?)?.toDouble();
            _riderLongitude = (location?['longitude'] as num?)?.toDouble();
            _isDriverOnline = data?['isOnline'] == true;
          }
        });

    // 🔥 FIX: Use simpler query (no composite index needed) to avoid silent failures
    _bookingSubscription = FirebaseFirestore.instance
        .collection('bookings')
        .where('status', isEqualTo: 'pending')
        .limit(50)
        .snapshots()
        .listen((snapshot) {
          for (var change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.added ||
                change.type == DocumentChangeType.modified) {
              try {
                final booking = change.doc.data() as Map<String, dynamic>;
                final bookingId = change.doc.id;
                booking['id'] = bookingId;

                // Check if we've already shown this booking
                if (_processedBookingIds.contains(bookingId)) {
                  continue;
                }

                // Skip bookings already claimed by another driver
                if (booking['riderId'] != null &&
                    booking['riderId'].toString().isNotEmpty) {
                  _processedBookingIds.add(bookingId);
                  continue;
                }

                // Skip QR bookings — they are for specific drivers via QR scan only
                if (booking['bookingType'] == 'qr') {
                  _processedBookingIds.add(bookingId);
                  continue;
                }

                // 🔥 Skip if driver is offline
                if (!_isDriverOnline) {
                  continue; // Don't mark as processed — check again when online
                }

                // --- DISPATCH DEBUG: compare this driver's location to pickup ---
                final dbgPickupLat =
                    (booking['pickupLatitude'] as num?)?.toDouble();
                final dbgPickupLng =
                    (booking['pickupLongitude'] as num?)?.toDouble();
                final dbgDist = (dbgPickupLat != null &&
                        dbgPickupLng != null &&
                        _riderLatitude != null &&
                        _riderLongitude != null)
                    ? _calculateDistance(_riderLatitude!, _riderLongitude!,
                        dbgPickupLat, dbgPickupLng)
                    : -1.0;

                // Sequential dispatch is the SINGLE source of truth for who may
                // see this order. The cloud function builds `sequentialDrivers`
                // using the Firestore radius config (riderBookingSettings) and
                // advances the index one driver at a time. We ONLY show the
                // popup to the CURRENT target driver — and if the dispatch list
                // isn't written yet (booking just created), we wait instead of
                // showing it to everyone in range. No hardcoded radius here.
                final sequentialDrivers =
                    booking['sequentialDrivers'] as List<dynamic>?;
                if (sequentialDrivers == null || sequentialDrivers.isEmpty) {
                  print('[DISPATCH] booking $bookingId NOT dispatched yet '
                      '(no sequentialDrivers) | pickup=($dbgPickupLat,$dbgPickupLng) '
                      'me=($_riderLatitude,$_riderLongitude) '
                      'dist=${dbgDist.toStringAsFixed(2)}km → WAITING');
                  continue; // not dispatched yet — wait (don't mark processed)
                }
                final currentIndex =
                    (booking['currentSequentialDriverIndex'] as num?)?.toInt() ??
                    0;
                final targetDriverId =
                    (currentIndex >= 0 && currentIndex < sequentialDrivers.length)
                        ? sequentialDrivers[currentIndex]?.toString()
                        : null;
                final isMyTurn = targetDriverId == _currentRiderId;
                print('[DISPATCH] booking $bookingId | '
                    'pickup=($dbgPickupLat,$dbgPickupLng) '
                    'me=($_riderLatitude,$_riderLongitude) '
                    'dist=${dbgDist.toStringAsFixed(2)}km | idx=$currentIndex '
                    'target=$targetDriverId me=$_currentRiderId | '
                    'myTurn=$isMyTurn → ${isMyTurn ? "SHOW POPUP" : "skip (not my turn)"}');
                if (!isMyTurn) {
                  continue; // not this driver's turn — skip without marking processed
                }

                // Mark as processed
                _processedBookingIds.add(bookingId);
                _saveProcessedBookings();

                // Use stored home_page context (most reliable), fallback to NavigationService
                BuildContext? popupContext = _homePageContext;
                try {
                  if (popupContext != null)
                    Navigator.of(popupContext); // test validity
                } catch (_) {
                  popupContext = null;
                }
                popupContext ??= NavigationService
                    .navigatorKey
                    .currentState
                    ?.overlay
                    ?.context;
                popupContext ??= NavigationService.navigatorKey.currentContext;
                if (popupContext != null) {
                  booking['driverLatitude'] = _riderLatitude;
                  booking['driverLongitude'] = _riderLongitude;
                  _showBookingModal(popupContext, booking);
                } else {}
              } catch (e) {}
            }
          }
        }, onError: (error) {});
  }

  /// Stop listening for bookings
  void stopListening() {
    _bookingSubscription?.cancel();
    _bookingSubscription = null;
    _riderCitySubscription?.cancel();
    _riderCitySubscription = null;
  }

  /// Public method: Show popup for a new booking (called from home_page FCM listener)
  /// Takes a BuildContext from the caller (home_page) which is guaranteed valid.
  Future<void> showPopupForBooking(
    BuildContext callerContext,
    String bookingId,
  ) async {
    if (!_isInitialized) {
      return;
    }
    if (!_isDriverOnline) {
      return;
    }
    if (_processedBookingIds.contains(bookingId)) {
      return;
    }
    if (_isShowingPopup) {
      return;
    }

    try {
      final bookingDoc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .get();

      if (!bookingDoc.exists) {
        return;
      }

      final booking = bookingDoc.data() as Map<String, dynamic>;
      booking['id'] = bookingId;

      // Skip if already claimed
      if (booking['riderId'] != null &&
          booking['riderId'].toString().isNotEmpty) {
        _processedBookingIds.add(bookingId);
        _saveProcessedBookings();
        return;
      }

      // Skip if no longer pending
      if (booking['status'] != 'pending') {
        _processedBookingIds.add(bookingId);
        _saveProcessedBookings();
        return;
      }

      // Sequential dispatch: only show popup if this driver is the current target
      final sequentialDrivers = booking['sequentialDrivers'] as List<dynamic>?;
      if (sequentialDrivers != null && sequentialDrivers.isNotEmpty) {
        final currentIndex =
            (booking['currentSequentialDriverIndex'] as num?)?.toInt() ?? 0;
        final targetDriverId = currentIndex < sequentialDrivers.length
            ? sequentialDrivers[currentIndex]?.toString()
            : null;
        if (targetDriverId != _currentRiderId) {
          return; // Not the current target — don't mark processed so we may receive it later
        }
      }

      // 🔥 Distance filter — drivers should only receive bookings whose
      // pickup is within [_maxPickupRadiusKm] of their current location.
      final pickupLat = (booking['pickupLatitude'] as num?)?.toDouble();
      final pickupLng = (booking['pickupLongitude'] as num?)?.toDouble();
      if (pickupLat != null &&
          pickupLng != null &&
          _riderLatitude != null &&
          _riderLongitude != null) {
        final distance = _calculateDistance(
          _riderLatitude!,
          _riderLongitude!,
          pickupLat,
          pickupLng,
        );
        if (distance > _maxPickupRadiusKm) {
          _processedBookingIds.add(bookingId);
          _saveProcessedBookings();
          return;
        }
      }

      // Mark as processed and show popup
      _processedBookingIds.add(bookingId);
      _saveProcessedBookings();

      booking['driverLatitude'] = _riderLatitude;
      booking['driverLongitude'] = _riderLongitude;
      _showBookingModal(callerContext, booking);
    } catch (e) {}
  }

  /// Check if a booking has already been processed (for external dedup)
  bool isBookingProcessed(String bookingId) =>
      _processedBookingIds.contains(bookingId);

  /// Accept a booking by ID directly — called when driver taps "Accept" in a
  /// notification action button (no modal shown, goes straight to the spinner).
  Future<void> acceptBookingById(String bookingId) async {
    if (!_isInitialized || !_isDriverOnline) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .get();
      if (!doc.exists) return;
      final booking = doc.data()!;
      booking['id'] = bookingId;

      if (booking['status'] != 'pending') return;
      if (booking['riderId'] != null && booking['riderId'].toString().isNotEmpty) return;

      // Sequential dispatch: only accept if this driver is the current target
      final sequentialDrivers = booking['sequentialDrivers'] as List<dynamic>?;
      if (sequentialDrivers != null && sequentialDrivers.isNotEmpty) {
        final currentIndex =
            (booking['currentSequentialDriverIndex'] as num?)?.toInt() ?? 0;
        final targetDriverId = currentIndex < sequentialDrivers.length
            ? sequentialDrivers[currentIndex]?.toString()
            : null;
        if (targetDriverId != _currentRiderId) return;
      }

      booking['driverLatitude'] = _riderLatitude;
      booking['driverLongitude'] = _riderLongitude;

      _processedBookingIds.add(bookingId);
      _saveProcessedBookings();
      await _acceptBooking(booking);
    } catch (e) {}
  }

  /// Save processed booking IDs to SharedPreferences
  Future<void> _saveProcessedBookings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'shown_booking_popups',
        _processedBookingIds.toList(),
      );
    } catch (e) {}
  }

  /// Show OS-level local notification with Accept/Decline action buttons.
  /// FlutterLocalNotificationsPlugin is a singleton — safe to call here as
  /// long as home_page has already called initialize() on startup.
  Future<void> _showLocalBookingNotification(Map<String, dynamic> booking) async {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      final bookingId = booking['id']?.toString() ?? '';
      final pickup = booking['pickupLocation'] ?? 'Unknown location';
      final fare = (booking['fare'] as num?)?.toStringAsFixed(2) ?? '0.00';

      const androidDetails = AndroidNotificationDetails(
        'booking_channel',
        'Booking Notifications',
        channelDescription: 'Notifications for new bookings',
        importance: Importance.max,
        priority: Priority.high,
        fullScreenIntent: true,
        enableVibration: true,
        playSound: false, // sound already played via audioplayers
        color: Color(0xFF1E40AF),
        icon: '@mipmap/launcher_icon',
        largeIcon: DrawableResourceAndroidBitmap('@mipmap/launcher_icon'),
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

      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: false,
        categoryIdentifier: 'booking_actions',
      );

      await plugin.show(
        bookingId.hashCode,
        '🚕 New Ride Request!',
        'Pickup: $pickup • Fare: ₱$fare',
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: bookingId,
      );
    } catch (e) {}
  }

  /// Play notification sound
  Future<void> _playNotificationSound() async {
    try {
      // Try to play custom sound (if available in assets/sounds/notification.mp3)
      // If not available, will fallback to system sound
      await _audioPlayer.setVolume(1.0);
      await _audioPlayer.play(AssetSource('sounds/notification.wav'));
    } catch (e) {
      // Fallback to system sound
      try {
        SystemSound.play(SystemSoundType.alert);
      } catch (e2) {}
    }
  }

  /// Show the booking modal pop-up
  void _showBookingModal(
    BuildContext context,
    Map<String, dynamic> booking,
  ) async {
    if (_isShowingPopup) {
      return;
    }
    _isShowingPopup = true;

    try {
      // Check: Does rider have any active/accepted bookings?
      try {
        final activeBookings = await FirebaseFirestore.instance
            .collection('bookings')
            .where('riderId', isEqualTo: _currentRiderId)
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
            .get();

        if (activeBookings.docs.isNotEmpty) {
          _isShowingPopup = false;
          return;
        }
      } catch (e) {}

      // Play sound and vibrate
      _playNotificationSound();
      unawaited(_showLocalBookingNotification(booking));
      HapticFeedback.heavyImpact();

      // Use the passed context first; fallback to NavigationService
      BuildContext? dialogContext = context;
      try {
        // Test if context is still usable
        Navigator.of(dialogContext);
      } catch (_) {
        // Context gone — use NavigationService as fallback
        dialogContext =
            NavigationService.navigatorKey.currentState?.overlay?.context;
      }

      if (dialogContext == null) {
        _isShowingPopup = false;
        return;
      }

      showDialog(
        context: dialogContext,
        barrierDismissible: false,
        builder: (dlgCtx) {
          return BookingPopupModal(
            booking: booking,
            onAccept: () async {
              Navigator.of(dlgCtx).pop();
              _isShowingPopup = false;
              await _acceptBooking(booking);
            },
            onDecline: () {
              Navigator.of(dlgCtx).pop();
              _isShowingPopup = false;
            },
          );
        },
      );
    } catch (e) {
      _isShowingPopup = false;
    }
  }

  /// Accept the booking
  /// 🔥 FIX: No longer takes a BuildContext param — uses NavigationService.navigatorKey.currentContext
  ///    to avoid stale-context crashes after the popup dialog was popped.
  Future<void> _acceptBooking(Map<String, dynamic> booking) async {
    // 🔥 FIX: Always get a FRESH context from the global navigator key
    //    The popup dialog was already popped before this method is called,
    //    so any dialog-context would be disposed/stale.
    final navContext = NavigationService.navigatorKey.currentContext;
    if (navContext == null) {
      return;
    }

    // ⚡ Show the "Accepting..." spinner IMMEDIATELY so the driver gets
    // instant feedback. Validation reads + the transaction run behind
    // the modal; on any failure we dismiss it and show the proper
    // error dialog/snackbar.
    bool _spinnerShown = false;
    void _showAcceptingSpinner() {
      if (_spinnerShown) return;
      _spinnerShown = true;
      showDialog(
        context: navContext,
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
                    child: Icon(
                      Icons.check_circle_rounded,
                      color: Colors.white,
                      size: 48,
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
                    'Please wait, securing your ride...',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: Colors.grey[600],
                      height: 1.4,
                    ),
                  ),
                  SizedBox(height: 24),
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
                ],
              ),
            ),
          ),
        ),
      );
    }

    void _dismissSpinner() {
      if (!_spinnerShown) return;
      _spinnerShown = false;
      final ctx = NavigationService.navigatorKey.currentContext;
      if (ctx != null) {
        Navigator.of(ctx, rootNavigator: true).pop();
      }
    }

    _showAcceptingSpinner();

    try {
      // PARALLEL: Fetch active bookings, rider data, and driver rating simultaneously
      final results = await Future.wait([
        FirebaseFirestore.instance
            .collection('bookings')
            .where('riderId', isEqualTo: _currentRiderId)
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
        FirebaseFirestore.instance
            .collection('riders')
            .doc(_currentRiderId)
            .get(),
        FirebaseFirestore.instance
            .collection('DriversRating')
            .doc(_currentRiderId)
            .get(),
      ]);

      final activeBookings = results[0] as QuerySnapshot;
      final riderDoc = results[1] as DocumentSnapshot;
      final driverRatingDoc = results[2] as DocumentSnapshot;

      final riderData = riderDoc.exists
          ? riderDoc.data() as Map<String, dynamic>
          : <String, dynamic>{};

      // Calculate driver rating
      double driverRating = 0.0;
      int totalReviews = 0;
      try {
        if (driverRatingDoc.exists && driverRatingDoc.data() != null) {
          final ratingsArray =
              (driverRatingDoc.data() as Map<String, dynamic>)['ratings']
                  as List<dynamic>? ??
              [];
          if (ratingsArray.isNotEmpty) {
            double totalRating = 0;
            for (var ratingMap in ratingsArray) {
              if (ratingMap is Map<String, dynamic>) {
                totalRating += (ratingMap['rating'] as num?)?.toDouble() ?? 0.0;
              }
            }
            driverRating = totalRating / ratingsArray.length;
            totalReviews = ratingsArray.length;
          }
        }
      } catch (e) {}

      // CHECK WALLET BALANCE (using already-fetched rider data)
      // If balance < ₱50, driver can only accept ONLINE payment bookings (not cash)
      final walletBalance = (riderData['availableBalance'] ?? 0.0).toDouble();
      final bookingPaymentMethod = (booking['paymentMethod'] ?? 'cash')
          .toString()
          .toLowerCase();
      if (walletBalance < 50.0 && bookingPaymentMethod == 'cash') {
        _dismissSpinner();
        showDialog(
          context: navContext,
          builder: (dlgCtx) => AlertDialog(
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
                Expanded(child: Text('Low Wallet Balance')),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your wallet balance is too low to accept cash bookings. You can only accept online payment bookings.',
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
                  'Top up your wallet to accept all booking types.',
                  style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dlgCtx).pop(),
                child: Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(dlgCtx).pop();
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

        return; // Stop the acceptance process — cash not allowed with low balance
      }

      // CHECK AUDIO PROTECTION — disabled for testing, re-enable before release
      // final audioEnabled = riderData['audioProtectionEnabled'] == true;
      // if (!audioEnabled) { ... }

      // SINGLE BOOKING ONLY — block if driver already has an active booking
      if (activeBookings.docs.isNotEmpty) {
        _dismissSpinner();
        _showActiveBookingReminder(navContext);
        return;
      }

      // ✅ No active bookings, proceed with normal accepting via Cloud Function

      // Spinner is already showing — just run the transaction.
      // 🔥 Accept directly via Firestore transaction (no Cloud Function hop)
      try {
        await LocalAcceptBooking.accept(
          bookingId: booking['id'],
          driverId: FirebaseAuth.instance.currentUser!.uid,
          isNearOrder: false,
          vehicleColor: (riderData['vehicleColor'] ?? '').toString(),
          ltfrbCaseNumber: (riderData['ltfrbCaseNumber'] ?? '').toString(),
          driverRating: driverRating.toDouble(),
          driverTotalReviews: totalReviews,
          bookingType: (booking['bookingType'] ?? 'now').toString(),
        );

        // Close the modal and navigate using fresh context
        _dismissSpinner();
        final afterCtx = NavigationService.navigatorKey.currentContext;
        if (afterCtx != null) {
          Navigator.of(afterCtx).push(
            MaterialPageRoute(builder: (_) => NavigationPage(booking: booking)),
          );
        }
      } catch (e) {
        // Close the accepted modal on error
        _dismissSpinner();
        final errCtx = NavigationService.navigatorKey.currentContext;
        if (errCtx != null) {
          ScaffoldMessenger.of(errCtx).showSnackBar(
            SnackBar(
              content: Text(
                'Failed to accept booking: ${e.toString().contains('already') ? 'Already taken by another driver' : e.toString()}',
              ),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      _dismissSpinner();
      final errCtx = NavigationService.navigatorKey.currentContext;
      if (errCtx != null) {
        ScaffoldMessenger.of(errCtx).showSnackBar(
          SnackBar(
            content: Text('Error accepting booking: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Show friendly reminder that driver needs to finish current booking first
  void _showActiveBookingReminder(BuildContext navContext) {
    showDialog(
      context: navContext,
      barrierColor: Colors.black.withOpacity(
        0.4,
      ), // Slightly transparent overlay
      barrierDismissible: true, // Can dismiss by tapping outside
      builder: (context) => FriendlyReminderPopup(),
    );
  }

  /// Calculate distance between two coordinates in kilometers using Haversine formula
  double _calculateDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const double earthRadius = 6371; // Earth's radius in kilometers

    final double dLat = _toRadians(lat2 - lat1);
    final double dLon = _toRadians(lon2 - lon1);

    final double a =
        (sin(dLat / 2) * sin(dLat / 2)) +
        cos(_toRadians(lat1)) *
            cos(_toRadians(lat2)) *
            (sin(dLon / 2) * sin(dLon / 2));

    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));

    return earthRadius * c;
  }

  /// Convert degrees to radians
  double _toRadians(double degrees) {
    return degrees * pi / 180;
  }

  /// Clear all processed bookings (for testing)
  Future<void> clearProcessedBookings() async {
    _processedBookingIds.clear();
    await _saveProcessedBookings();
  }

  /// Dispose and cleanup
  void dispose() {
    stopListening();
    _audioPlayer.dispose();
    _isInitialized = false;
  }
}

/// Global navigation service to access navigator from anywhere
class NavigationService {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
}

/// Clean modern pop-up modal for new bookings
class BookingPopupModal extends StatefulWidget {
  final Map<String, dynamic> booking;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  const BookingPopupModal({
    super.key,
    required this.booking,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  _BookingPopupModalState createState() => _BookingPopupModalState();
}

class _BookingPopupModalState extends State<BookingPopupModal>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  bool _isAccepting = false;
  int _countdown = 10;
  Timer? _countdownTimer;
  double _commissionRate = FareSettingsService.defaultDriverCommissionRate;
  StreamSubscription? _bookingWatcher;
  int _mySequentialIndex = -1; // -1 means not a sequential booking

  int _resolveCountdownSeconds() {
    final fromFcm = int.tryParse(
      widget.booking['responseTimeoutSeconds']?.toString() ?? '',
    );
    if (fromFcm != null && fromFcm > 0) return fromFcm;

    final fromBooking =
        (widget.booking['sequentialDispatchSlotSeconds'] as num?)?.toInt();
    if (fromBooking != null && fromBooking > 0) return fromBooking;

    // Default to 10s for every booking popup (sequential and non-sequential).
    return 10;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: Duration(milliseconds: 300),
      vsync: this,
    );
    _scaleAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
    );
    _controller.forward();
    _countdown = _resolveCountdownSeconds();
    _loadCommissionRate();
    _startCountdown();
    _watchForEarlyDismiss();
  }

  /// Watch the booking document so this popup auto-closes if:
  ///  - the booking gets accepted by another driver, OR
  ///  - the sequential dispatch index advances past this driver's slot
  void _watchForEarlyDismiss() {
    final bookingId = widget.booking['id']?.toString() ?? '';
    if (bookingId.isEmpty) return;

    final sequentialDrivers =
        widget.booking['sequentialDrivers'] as List<dynamic>?;
    if (sequentialDrivers != null) {
      final myId = FirebaseAuth.instance.currentUser?.uid ?? '';
      _mySequentialIndex = sequentialDrivers.indexWhere(
        (id) => id?.toString() == myId,
      );
    }

    _bookingWatcher = FirebaseFirestore.instance
        .collection('bookings')
        .doc(bookingId)
        .snapshots()
        .listen((snap) {
          if (!mounted || _isAccepting) return;
          if (!snap.exists) {
            widget.onDecline();
            return;
          }
          final data = snap.data();
          if (data == null) return;

          // Booking was accepted by someone else — dismiss
          if (data['riderId'] != null &&
              data['riderId'].toString().isNotEmpty) {
            widget.onDecline();
            return;
          }

          // Sequential dispatch moved past my slot — dismiss
          if (_mySequentialIndex >= 0) {
            final currentIndex =
                (data['currentSequentialDriverIndex'] as num?)?.toInt() ?? 0;
            if (currentIndex > _mySequentialIndex) {
              widget.onDecline();
            }
          }
        });
  }

  Future<void> _loadCommissionRate() async {
    final rate = await FareSettingsService.getDriverCommissionRate();
    if (mounted) {
      setState(() => _commissionRate = rate);
    }
  }

  void _startCountdown() {
    _countdownTimer = Timer.periodic(Duration(seconds: 1), (timer) {
      if (_countdown > 0) {
        setState(() => _countdown--);
      } else {
        timer.cancel();
        widget.onDecline();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _countdownTimer?.cancel();
    _bookingWatcher?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Parse addresses
    String pickupAddress = 'Unknown pickup';
    String destinationAddress = 'Unknown destination';

    if (widget.booking['pickupLocation'] is String) {
      pickupAddress = widget.booking['pickupLocation'];
    } else if (widget.booking['pickup'] is String) {
      pickupAddress = widget.booking['pickup'];
    } else if (widget.booking['pickupLocation'] is Map) {
      pickupAddress =
          (widget.booking['pickupLocation'] as Map)['address'] ??
          'Unknown pickup';
    }

    if (widget.booking['destination'] is String) {
      destinationAddress = widget.booking['destination'];
    } else if (widget.booking['destination'] is Map) {
      destinationAddress =
          (widget.booking['destination'] as Map)['address'] ??
          'Unknown destination';
    }

    final userName = widget.booking['userName'] ?? 'Unknown';
    final userPhone = widget.booking['userPhone'] ?? '';
    final userProfileImage = widget.booking['userProfileImage'] as String?;
    final quietRide = widget.booking['quietRide'] ?? false;
    final notes = widget.booking['notes'] as String?;
    final originalFare =
        (widget.booking['originalFare'] ?? widget.booking['fare'] ?? 0.0)
            .toDouble();
    final commissionRate = widget.booking['commissionRateValue'] != null
        ? (widget.booking['commissionRateValue'] as num).toDouble()
        : _commissionRate;
    final commissionFee =
        (widget.booking['commissionFee'] ?? originalFare * commissionRate)
            .toDouble();
    final paymentMethod =
        widget.booking['paymentMethod']?.toString().toUpperCase() ?? 'CASH';
    // ELLIECODE — the user app stores scheduled rides as bookingType 'later'
    // (not 'scheduled'), so also treat 'later' / a set scheduledDateTime as scheduled
    // so the "Scheduled" note shows in the notifier.
    final isScheduled = widget.booking['bookingType'] == 'scheduled' ||
        widget.booking['bookingType'] == 'later' ||
        widget.booking['scheduledDateTime'] != null;
    final hasStop =
        widget.booking['stopDestination'] != null &&
        widget.booking['stopDestination'].toString().isNotEmpty;
    final driverLat = _toDouble(widget.booking['driverLatitude']);
    final driverLng = _toDouble(widget.booking['driverLongitude']);
    final pickupLat = _toDouble(widget.booking['pickupLatitude']);
    final pickupLng = _toDouble(widget.booking['pickupLongitude']);
    final destLat = _toDouble(widget.booking['destinationLatitude']);
    final destLng = _toDouble(widget.booking['destinationLongitude']);
    final distanceToPickupKm =
        _isValidCoordinate(driverLat, driverLng) &&
            _isValidCoordinate(pickupLat, pickupLng)
        ? _distanceKm(driverLat!, driverLng!, pickupLat!, pickupLng!)
        : null;
    final tripDistanceKm =
        _isValidCoordinate(pickupLat, pickupLng) &&
            _isValidCoordinate(destLat, destLng)
        ? _distanceKm(pickupLat!, pickupLng!, destLat!, destLng!)
        : null;

    return ScaleTransition(
      scale: _scaleAnimation,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        elevation: 12,
        insetPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 16),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 540,
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Container(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 12),
                decoration: BoxDecoration(
                  color: Color(0xFF1E40AF),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(20),
                    topRight: Radius.circular(20),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.local_taxi, color: Colors.white, size: 22),
                    SizedBox(width: 8),
                    Text(
                      'New Booking',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Spacer(),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _countdown <= 10
                            ? Colors.red
                            : Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_countdown}s',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Body
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(18),
                  child: Column(
                    children: [
                      // User info
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 24,
                            backgroundImage:
                                (userProfileImage != null &&
                                    userProfileImage.isNotEmpty)
                                ? NetworkImage(userProfileImage)
                                : null,
                            backgroundColor: Color(0xFF1E40AF),
                            child:
                                (userProfileImage == null ||
                                    userProfileImage.isEmpty)
                                ? Icon(
                                    Icons.person,
                                    color: Colors.white,
                                    size: 24,
                                  )
                                : null,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  userName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (userPhone.isNotEmpty) ...[
                                  SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.phone,
                                        size: 13,
                                        color: Colors.grey[500],
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        userPhone,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                SizedBox(height: 4),
                                Row(
                                  children: [
                                    _tag(paymentMethod, Color(0xFF1E40AF)),
                                    SizedBox(width: 4),
                                    _tag(
                                      isScheduled ? 'SCHEDULED' : 'NOW',
                                      Colors.orange[700]!,
                                    ),
                                    if (quietRide) ...[
                                      SizedBox(width: 4),
                                      _tag('QUIET', Colors.orange[700]!),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: 16),

                      // ELLIECODE — prominent warning so the driver knows this is a
                      // scheduled ride and that accepting locks them out of other bookings.
                      if (isScheduled) ...[
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFFDBA74)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.event_available_rounded,
                                  color: const Color(0xFFEA580C), size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'This is a SCHEDULED booking',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF7C2D12),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    const Text(
                                      'Once you accept it you are committed to this ride. '
                                      'You will NOT be able to accept any other booking until '
                                      'this scheduled trip is completed.',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        height: 1.35,
                                        color: Color(0xFF9A3412),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      _routeMapPanel(
                        distanceToPickupKm: distanceToPickupKm,
                        tripDistanceKm: tripDistanceKm,
                      ),

                      SizedBox(height: 12),

                      // Fare breakdown
                      Container(
                        padding: EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          children: [
                            // ELLIECODE — driver only sees take-home pay; the XICAR
                            // commission is shown only in booking history.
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
                                  'P${(originalFare - commissionFee).toStringAsFixed(2)}',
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
                      ),

                      SizedBox(height: 12),

                      // Route
                      Container(
                        padding: EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          children: [
                            _routeRow(
                              Color(0xFF10B981),
                              'Pickup',
                              pickupAddress,
                            ),
                            if (hasStop) ...[
                              _routeDivider(),
                              _routeRow(
                                Color(0xFFF59E0B),
                                'Stop',
                                widget.booking['stopDestination'].toString(),
                              ),
                            ],
                            _routeDivider(),
                            _routeRow(
                              Color(0xFFEF4444),
                              'Destination',
                              destinationAddress,
                            ),
                          ],
                        ),
                      ),

                      // Notes
                      if (notes != null && notes.isNotEmpty) ...[
                        SizedBox(height: 10),
                        Container(
                          padding: EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Color(0xFFFBBF24)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.sticky_note_2,
                                    size: 15,
                                    color: Color(0xFFD97706),
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'Passenger Note',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF92400E),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 4),
                              Text(
                                notes,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF78350F),
                                ),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Action buttons
              Padding(
                padding: EdgeInsets.fromLTRB(18, 0, 18, 18),
                child: Row(
                  children: [
                    // Preview
                    OutlinedButton(
                      onPressed: _isAccepting
                          ? null
                          : () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => BookingPreviewPage(
                                    booking: widget.booking,
                                    onAccept: widget.onAccept,
                                  ),
                                ),
                              );
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Color(0xFF1E40AF),
                        side: BorderSide(color: Color(0xFF1E40AF)),
                        padding: EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        minimumSize: Size(0, 46),
                      ),
                      child: Icon(Icons.map_outlined, size: 18),
                    ),
                    SizedBox(width: 8),
                    // Decline
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isAccepting ? null : widget.onDecline,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.grey[700],
                          side: BorderSide(color: Colors.grey[300]!),
                          padding: EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          minimumSize: Size(0, 46),
                        ),
                        child: Text(
                          'Decline',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 8),
                    // Accept
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: _isAccepting
                            ? null
                            : () {
                                setState(() => _isAccepting = true);
                                widget.onAccept();
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF1E40AF),
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          minimumSize: Size(0, 46),
                        ),
                        child: _isAccepting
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
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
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
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  bool _isValidCoordinate(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (lat == 0 && lng == 0) return false;
    return lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
  }

  double _distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const earthRadiusKm = 6371.0;
    final dLat = (lat2 - lat1) * pi / 180;
    final dLon = (lon2 - lon1) * pi / 180;
    final a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180) *
            cos(lat2 * pi / 180) *
            sin(dLon / 2) *
            sin(dLon / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadiusKm * c;
  }

  String _formatDistance(double? km) {
    if (km == null) return 'Unavailable';
    if (km < 1) return '${(km * 1000).round()} m';
    return '${km.toStringAsFixed(1)} km';
  }

  Widget _routeMapPanel({
    required double? distanceToPickupKm,
    required double? tripDistanceKm,
  }) {
    final driverLat = _toDouble(widget.booking['driverLatitude']);
    final driverLng = _toDouble(widget.booking['driverLongitude']);
    final pickupLat = _toDouble(widget.booking['pickupLatitude']);
    final pickupLng = _toDouble(widget.booking['pickupLongitude']);
    final destLat = _toDouble(widget.booking['destinationLatitude']);
    final destLng = _toDouble(widget.booking['destinationLongitude']);

    return Container(
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Color(0xFFEEF6FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Color(0xFFBFDBFE)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.route_rounded, color: Color(0xFF1E40AF), size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Distance Overview',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E3A8A),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10),
          _BookingRouteOverviewMap(
            driverLat: driverLat,
            driverLng: driverLng,
            pickupLat: pickupLat,
            pickupLng: pickupLng,
            destLat: destLat,
            destLng: destLng,
          ),
          SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _distanceStat(
                  label: 'You to pickup',
                  value: _formatDistance(distanceToPickupKm),
                  color: Color(0xFF2563EB),
                ),
              ),
              SizedBox(width: 8),
              Expanded(
                child: _distanceStat(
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

  Widget _distanceStat({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Color(0xFFE0ECFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              color: color,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String text, Color color) {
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

  Widget _routeRow(Color dotColor, String label, String address) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.grey[500],
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                address,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[800],
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _routeDivider() {
    return Padding(
      padding: EdgeInsets.only(left: 3, top: 2, bottom: 2),
      child: Row(
        children: [Container(width: 2, height: 12, color: Color(0xFFE5E7EB))],
      ),
    );
  }

  Widget _fareRow(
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
              fontSize: 12,
              color: color,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              fontStyle: italic ? FontStyle.italic : FontStyle.normal,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            color: color,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
          ),
        ),
      ],
    );
  }
}

class _BookingRouteOverviewMap extends StatefulWidget {
  final double? driverLat;
  final double? driverLng;
  final double? pickupLat;
  final double? pickupLng;
  final double? destLat;
  final double? destLng;

  const _BookingRouteOverviewMap({
    required this.driverLat,
    required this.driverLng,
    required this.pickupLat,
    required this.pickupLng,
    required this.destLat,
    required this.destLng,
  });

  @override
  State<_BookingRouteOverviewMap> createState() =>
      _BookingRouteOverviewMapState();
}

class _BookingRouteOverviewMapState extends State<_BookingRouteOverviewMap> {
  static const String _styleUrl =
      'https://tiles.openfreemap.org/styles/liberty';
  static const String _osmApiBase = 'https://osm-api.xicar.net';

  final PolylinePoints _polyline = PolylinePoints();
  maplibre.MapLibreMapController? _map;
  bool _styleReady = false;
  bool _routeRequested = false;
  List<maplibre.LatLng> _routePoints = [];

  bool get _hasPickup => _isValidCoordinate(widget.pickupLat, widget.pickupLng);
  bool get _hasDestination =>
      _isValidCoordinate(widget.destLat, widget.destLng);
  bool get _hasDriver => _isValidCoordinate(widget.driverLat, widget.driverLng);
  bool get _canShowMap => _hasPickup && _hasDestination;

  @override
  void didUpdateWidget(covariant _BookingRouteOverviewMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.driverLat != widget.driverLat ||
        oldWidget.driverLng != widget.driverLng ||
        oldWidget.pickupLat != widget.pickupLat ||
        oldWidget.pickupLng != widget.pickupLng ||
        oldWidget.destLat != widget.destLat ||
        oldWidget.destLng != widget.destLng) {
      _routeRequested = false;
      _routePoints = [];
      _maybeDrawMap();
    }
  }

  bool _isValidCoordinate(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (lat == 0 && lng == 0) return false;
    return lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
  }

  void _onMapCreated(maplibre.MapLibreMapController controller) {
    _map = controller;
  }

  Future<void> _onStyleLoaded() async {
    _styleReady = true;
    await _maybeDrawMap();
  }

  Future<void> _maybeDrawMap() async {
    if (!_canShowMap || !_styleReady || _map == null || _routeRequested) {
      return;
    }
    _routeRequested = true;
    await _addMarkers();
    await _loadRoute();
    await _fitCamera();
  }

  Future<void> _addMarkers() async {
    if (_map == null) return;
    await _addCircle(widget.pickupLat!, widget.pickupLng!, '#10B981');
    await _addCircle(widget.destLat!, widget.destLng!, '#EF4444');
    if (_hasDriver) {
      await _addCircle(widget.driverLat!, widget.driverLng!, '#2563EB');
    }
  }

  Future<void> _addCircle(double lat, double lng, String color) async {
    try {
      await _map!.addCircle(
        maplibre.CircleOptions(
          geometry: maplibre.LatLng(lat, lng),
          circleRadius: 7,
          circleColor: color,
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2.5,
        ),
      );
    } catch (_) {}
  }

  Future<void> _loadRoute() async {
    if (_map == null) return;
    try {
      // When we know the driver's location, route driver → pickup → dest using
      // the pickup as a "via" waypoint. Otherwise just pickup → dest.
      final String url;
      final end = '${widget.destLat},${widget.destLng}';
      if (_hasDriver) {
        url =
            '$_osmApiBase/api/v1/route?start=${widget.driverLat},${widget.driverLng}'
            '&via=${widget.pickupLat},${widget.pickupLng}'
            '&end=$end&alternatives=false&steps=false';
      } else {
        url =
            '$_osmApiBase/api/v1/route?start=${widget.pickupLat},${widget.pickupLng}'
            '&end=$end&alternatives=false&steps=false';
      }
      final res = await http.get(
        Uri.parse(url),
        headers: {'User-Agent': 'XicarDriverApp/1.0'},
      );
      if (res.statusCode != 200) return;

      final data = json.decode(res.body);
      if (data['success'] != true ||
          data['routes'] == null ||
          (data['routes'] as List).isEmpty) {
        return;
      }

      final route = data['routes'][0];
      final encoded = route['geometry']['encoded'] as String?;
      if (encoded == null || encoded.isEmpty) return;

      _routePoints = _polyline
          .decodePolyline(encoded)
          .map((p) => maplibre.LatLng(p.latitude, p.longitude))
          .toList();

      if (_routePoints.length < 2) return;
      await _map!.addLine(
        maplibre.LineOptions(
          geometry: _routePoints,
          lineColor: '#1E66E0',
          lineWidth: 4,
          lineOpacity: 0.85,
        ),
      );
    } catch (_) {}
  }

  Future<void> _fitCamera() async {
    if (_map == null) return;
    final points = <maplibre.LatLng>[
      if (_hasDriver) maplibre.LatLng(widget.driverLat!, widget.driverLng!),
      maplibre.LatLng(widget.pickupLat!, widget.pickupLng!),
      maplibre.LatLng(widget.destLat!, widget.destLng!),
      ..._routePoints,
    ];
    if (points.isEmpty) return;

    final lats = points.map((p) => p.latitude).toList();
    final lngs = points.map((p) => p.longitude).toList();
    try {
      await _map!.animateCamera(
        maplibre.CameraUpdate.newLatLngBounds(
          maplibre.LatLngBounds(
            southwest: maplibre.LatLng(
              lats.reduce((a, b) => a < b ? a : b),
              lngs.reduce((a, b) => a < b ? a : b),
            ),
            northeast: maplibre.LatLng(
              lats.reduce((a, b) => a > b ? a : b),
              lngs.reduce((a, b) => a > b ? a : b),
            ),
          ),
          left: 28,
          right: 28,
          top: 28,
          bottom: 28,
        ),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!_canShowMap) {
      return Container(
        height: 138,
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Color(0xFFD7E7FF)),
        ),
        child: Center(
          child: Text(
            'Map unavailable: missing booking coordinates',
            style: TextStyle(
              fontSize: 11,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 138,
        width: double.infinity,
        child: maplibre.MapLibreMap(
          styleString: _styleUrl,
          onMapCreated: _onMapCreated,
          onStyleLoadedCallback: _onStyleLoaded,
          initialCameraPosition: maplibre.CameraPosition(
            target: maplibre.LatLng(widget.pickupLat!, widget.pickupLng!),
            zoom: 13,
          ),
          myLocationEnabled: false,
          compassEnabled: false,
          rotateGesturesEnabled: false,
          tiltGesturesEnabled: false,
        ),
      ),
    );
  }
}

class _BookingRoutePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFFD9EAFE)
      ..strokeWidth = 1;

    for (double x = 0; x <= size.width; x += size.width / 4) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += size.height / 3) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final shadowPaint = Paint()
      ..color = const Color(0xFF93C5FD).withOpacity(0.28)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 10;

    final routePaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF2563EB), Color(0xFF10B981), Color(0xFFEF4444)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5;

    final path = Path()
      ..moveTo(24, size.height - 28)
      ..cubicTo(
        size.width * 0.22,
        size.height * 0.82,
        size.width * 0.28,
        size.height * 0.08,
        size.width * 0.50,
        28,
      )
      ..cubicTo(
        size.width * 0.68,
        size.height * 0.04,
        size.width * 0.72,
        size.height * 0.82,
        size.width - 24,
        size.height - 28,
      );

    canvas.drawPath(path, shadowPaint);
    canvas.drawPath(path, routePaint);

    final dashPaint = Paint()
      ..color = Colors.white.withOpacity(0.9)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;

    final dashPath = Path()
      ..moveTo(34, size.height - 32)
      ..quadraticBezierTo(
        size.width * 0.34,
        size.height * 0.24,
        size.width * 0.50,
        34,
      )
      ..quadraticBezierTo(
        size.width * 0.70,
        size.height * 0.26,
        size.width - 34,
        size.height - 32,
      );
    canvas.drawPath(dashPath, dashPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Friendly blue reminder popup - smooth fade in/out animation
class FriendlyReminderPopup extends StatefulWidget {
  const FriendlyReminderPopup({super.key});

  @override
  _FriendlyReminderPopupState createState() => _FriendlyReminderPopupState();
}

class _FriendlyReminderPopupState extends State<FriendlyReminderPopup>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();

    // Setup smooth fade and scale animations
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

    // Start animation
    _controller.forward();

    // Auto-dismiss after 3 seconds with fade out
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
                colors: [
                  Color(0xFF1E3A8A), // Deep blue
                  Color(0xFF3B82F6), // Bright blue
                ],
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
                // Icon with animation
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

                // Title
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

                // Message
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

                // Got It button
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
