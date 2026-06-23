import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'services/theme_service.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:lottie/lottie.dart' hide Marker;
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'screens/messages_screen.dart';
import 'services/booking_service.dart';
import 'services/fare_calculation_service.dart'; // Import for FareBreakdown
import 'services/rebate_points_service.dart';
import 'services/voucher_service.dart';
import 'services/referral_wallet_service.dart';
import 'services/live_activity_service.dart';
import 'services/global_trip_tracker.dart';
import 'services/audio_recording_service.dart';
import 'services/booking_state_cache.dart';
import 'config/api_config.dart';

class BookingFlowScreen extends StatefulWidget {
  final String bookingId;
  final String pickupLocation;
  final String destination;
  final double pickupLat;
  final double pickupLng;
  final double destLat;
  final double destLng;
  final List<Map<String, double>> stops; // Multiple stops with coordinates
  final List<String> stopAddresses; // Multiple stop addresses
  final double fare;
  final String estimatedTime;

  const BookingFlowScreen({
    super.key,
    required this.bookingId,
    required this.pickupLocation,
    required this.destination,
    required this.pickupLat,
    required this.pickupLng,
    required this.destLat,
    required this.destLng,
    this.stops = const [],
    this.stopAddresses = const [],
    required this.fare,
    required this.estimatedTime,
  });

  @override
  State<BookingFlowScreen> createState() => _BookingFlowScreenState();
}

class _BookingFlowScreenState extends State<BookingFlowScreen>
    with TickerProviderStateMixin {
  GoogleMapController? _mapController;
  bool _isSearching = true;
  String _bookingStatus = 'pending'; // Track booking status
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  List<LatLng> _fullRoutePoints = []; // Store full route for dynamic updates
  List<LatLng> _driverToPickupRoute = []; // Store driver→pickup route
  List<LatLng> _driverToDestinationRoute = []; // Store driver→destination route
  int _lastPolylineClosestIndex =
      0; // Track last closest index to avoid unnecessary updates
  int _lastDynamicRouteIndex =
      0; // Track closest index for interpolation polyline trimming
  BitmapDescriptor? _suvIcon; // kept for null-guard compat — points to front icon
  BitmapDescriptor? _suvIconFront;
  BitmapDescriptor? _suvIconBack;
  BitmapDescriptor? _suvIconLeft;
  BitmapDescriptor? _suvIconRight;
  BitmapDescriptor? _carIcon; // Add car icon for driver profile

  /// Single top-down car icon used for the moving marker. The marker is
  /// ROTATED to the travel bearing (see each Marker's `rotation:`), so the car
  /// always aligns with the road/polyline at any angle — straight, turning
  /// right, left, etc. — instead of snapping to 4 fixed images (which looked
  /// "bent" on diagonal roads). back.png points north (up) at rotation 0.
  BitmapDescriptor get _carRotatableIcon =>
      _suvIconBack ?? _suvIcon ?? BitmapDescriptor.defaultMarker;
  StreamSubscription<DocumentSnapshot>? _bookingListener;
  StreamSubscription<QuerySnapshot>? _allRidersLocationListener;
  StreamSubscription<DocumentSnapshot>? _riderLocationListener;
  Map<String, dynamic>? _riderData;
  Map<String, dynamic>? _currentRiderLocation;
  List<Map<String, dynamic>> _allRidersLocations = [];
  bool _isTripSummaryExpanded = false; // Start collapsed to show fare and time
  bool _hasShownCompletionModal = false;
  bool _hasShownArrivedModal = false;
  bool _hasShownCancelledModal = false;
  bool _hasShownExpiredModal = false;
  double _bookingFare = 0.0;
  double _tipAmount = 0.0;
  String _tipPaymentMethod = 'cash'; // 'cash', 'qrph', 'maya', or 'gcash'
  Timer? _locationTrackingTimer; // For tracking user's location during ride
  Timer?
  _riderLocationTrackingTimer; // For tracking rider's location every 1 second
  String? _trackingUrl; // Shareable tracking URL
  String _estimatedTimeToPickup = 'Calculating...'; // ETA to pickup
  String _estimatedTimeToDestination = 'Calculating...'; // ETA to destination
  double?
  _initialDriverDistanceToTarget; // First-known distance for progress calculation

  // Performance optimization: Throttle updates
  DateTime? _lastMarkerUpdate;
  DateTime? _lastPolylineUpdate;
  DateTime? _lastEtaUpdate;
  DateTime?
  _lastInterpolationPolylineUpdate; // Separate throttle for interpolation polyline updates
  static const _markerUpdateThrottle = Duration(
    milliseconds: 500,
  ); // Update marker max every 500ms
  static const _polylineUpdateThrottle = Duration(
    seconds: 2,
  ); // Update polyline max every 2 seconds
  static const _interpolationPolylineThrottle = Duration(
    milliseconds: 500,
  ); // Smooth polyline updates during interpolation

  // Smooth marker interpolation (animate between Firebase updates)
  LatLng? _lastKnownPosition; // Last position from Firebase
  LatLng? _targetPosition; // New position from Firebase
  DateTime? _interpolationStartTime; // When we started interpolating
  Timer? _interpolationTimer; // Timer for smooth animation
  static const _interpolationDuration = Duration(
    milliseconds: 2000,
  ); // Animate over 2 seconds
  static const _interpolationFrameRate = Duration(
    milliseconds: 50,
  ); // Update position every 50ms (20 FPS)
  LatLng?
  _lastConfirmedTarget; // Last confirmed valid target position (for outlier filtering)
  DateTime?
  _lastConfirmedTargetTime; // When the last valid position was accepted

  // Smooth interpolation for multiple searching riders
  final Map<String, LatLng> _searchingRidersLastPositions =
      {}; // Last known positions of searching riders
  final Map<String, double> _searchingRidersHeadings =
      {}; // Per-rider heading for rotation
  final Map<String, Timer?> _searchingRidersTimers =
      {}; // Individual timers for each rider

  // Prevent redundant route draws and marker flicker
  bool _hasDrawnSearchRoute = false; // Only draw the searching route once

  // Smooth rotation to prevent backflips
  double? _lastRiderHeading; // Track last heading to smooth rotation changes

  // In-ride rating state
  int? _submittedInRideRating; // Track if user has rated during the ride

  // Track active booking ID (changes on rebook)
  String? _activeBookingId;
  Timer? _noDriversCheckTimer; // Cancellable timer for 5-min check
  String? _lastFetchedRiderId; // Prevent redundant _fetchRiderDetails calls
  bool _isFetchingRiderDetails = false; // Guard against concurrent fetches

  // Local notifications for ride status updates
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  String _previousBookingStatus =
      'pending'; // Track previous status for transition detection
  bool _isAudioRecording = false; // Track if audio recording is active

  // User location marker (custom icon, no interpolation)
  BitmapDescriptor? _userLocationIcon;
  LatLng? _userPosition; // Live user GPS position
  StreamSubscription<Position>? _userPositionSubscription;
  Set<Circle> _circles = {}; // Glowing radius around user location
  AnimationController? _pulseController;
  Animation<double>? _pulseAnimation;
  double _currentZoom = 18.0; // Track current map zoom level

  // Camera follow: keep the moving driver in view so its motion is visible.
  DateTime? _lastCameraFollow; // Throttle programmatic camera moves
  DateTime? _lastManualPan; // When the user last panned the map by hand
  bool _isProgrammaticCameraMove = false; // Distinguish our moves from user pans

  // Custom marker icon cache
  BitmapDescriptor? _pickupIcon;
  BitmapDescriptor? _destinationIcon;
  BitmapDescriptor? _stopIcon;

  // Police Stations Data (La Paz, Philippines) — hardcoded for Safety Hub
  static const List<Map<String, dynamic>> _policeStations = [
    {
      'name': 'PS2 LA PAZ',
      'phone': '9985986244',
      'latitude': 10.710641,
      'longitude': 122.570665,
    },
    {
      'name': 'PS3 UNGKA',
      'phone': '9985986246',
      'latitude': 10.726005,
      'longitude': 122.557817,
    },
    {
      'name': 'PS4 MOLO',
      'phone': '9985986248',
      'latitude': 10.696918,
      'longitude': 122.544571,
    },
    {
      'name': 'PS5 MANDURRIAO',
      'phone': '9985986250',
      'latitude': 10.716647,
      'longitude': 122.536539,
    },
    {
      'name': 'PS6 AREVALO',
      'phone': '9985986252',
      'latitude': 10.687625,
      'longitude': 122.516569,
    },
    {
      'name': 'PS7 TANZA',
      'phone': '9479966568',
      'latitude': 10.693496,
      'longitude': 122.557937,
    },
    {
      'name': 'PS8 BO. OBRERO',
      'phone': '9086896098',
      'latitude': 10.696252,
      'longitude': 122.585033,
    },
    {
      'name': 'PS9 MH DEL PILAR',
      'phone': '9083228457',
      'latitude': 10.726476,
      'longitude': 122.565097,
    },
    {
      'name': 'PS10 ICARE GAISANO',
      'phone': '9689832529',
      'latitude': 10.705459,
      'longitude': 122.565229,
    },
  ];

  @override
  void initState() {
    super.initState();
    _activeBookingId = widget.bookingId;
    _restoreCachedBookingState(); // Show last known state immediately (no "looking" flash on back-nav)
    _loadCustomMarker();
    _loadCarIcon(); // Load car icon
    _loadUserLocationIcon(); // Load custom user location icon
    _createCustomMarkerIcons().then((_) {
      _addInitialMarkers(); // Add pickup & destination markers after icons ready
      if (mounted) setState(() {});
    });
    _fetchRouteFromGoogleDirections();
    _listenToBookingUpdates();
    _listenToAllRidersLocations();
    _startUserLocationStream(); // Track user's live GPS for map marker
    _generateTrackingUrl(); // Generate tracking URL
    _startNoDriversCheck(); // Check for riders after booking
    _checkExistingRating(); // Check if user already rated this ride

    // Start global trip tracking (notifications + Live Activity persist across screens)
    GlobalTripTracker.instance.startTracking(
      bookingId: widget.bookingId,
      pickupAddress: widget.pickupLocation,
      destinationAddress: widget.destination,
      pickupLat: widget.pickupLat,
      pickupLng: widget.pickupLng,
      destLat: widget.destLat,
      destLng: widget.destLng,
    );
  }

  /// Create custom Canvas-drawn marker icons for pickup, destination, and stops
  Future<void> _createCustomMarkerIcons() async {
    final dpr = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
    _pickupIcon = await _drawMarkerIcon(
      color: Color(0xFF22C55E),
      icon: Icons.person_rounded,
      dpr: dpr,
    );
    _destinationIcon = await _drawMarkerIcon(
      color: Color(0xFFEF4444),
      icon: Icons.flag_rounded,
      dpr: dpr,
    );
    _stopIcon = await _drawMarkerIcon(
      color: Color(0xFFF59E0B),
      icon: Icons.circle,
      iconSize: 10,
      dpr: dpr,
    );
  }

  /// Draw a single marker: circle with icon + pin stem + shadow dot
  Future<BitmapDescriptor> _drawMarkerIcon({
    required Color color,
    required IconData icon,
    required double dpr,
    double iconSize = 18,
  }) async {
    final size = 44 * dpr;
    final stemH = 10 * dpr;
    final shadowH = 4 * dpr;
    final totalH = size + stemH + shadowH + 2 * dpr;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final cx = size / 2;
    final cy = size / 2;

    // Shadow under pin
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, size + stemH),
        width: 14 * dpr,
        height: shadowH,
      ),
      Paint()..color = Colors.black.withOpacity(0.18),
    );

    // Stem
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, size + stemH / 2 - 1 * dpr),
          width: 3 * dpr,
          height: stemH + 2 * dpr,
        ),
        Radius.circular(1.5 * dpr),
      ),
      Paint()..color = color,
    );

    // Outer circle shadow
    canvas.drawCircle(
      Offset(cx, cy + 1.5 * dpr),
      size / 2 - 1 * dpr,
      Paint()
        ..color = color.withOpacity(0.25)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 * dpr),
    );

    // White border circle
    canvas.drawCircle(Offset(cx, cy), size / 2, Paint()..color = Colors.white);

    // Colored inner circle
    canvas.drawCircle(
      Offset(cx, cy),
      size / 2 - 3 * dpr,
      Paint()..color = color,
    );

    // Icon
    final iconPainter = TextPainter(textDirection: TextDirection.ltr);
    iconPainter.text = TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: iconSize * dpr,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: Colors.white,
      ),
    );
    iconPainter.layout();
    iconPainter.paint(
      canvas,
      Offset(cx - iconPainter.width / 2, cy - iconPainter.height / 2),
    );

    final picture = recorder.endRecording();
    final img = await picture.toImage(size.ceil(), totalH.ceil());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(byteData!.buffer.asUint8List());
  }

  // Add pickup and destination markers immediately so they show on map
  void _addInitialMarkers() {
    _markers.add(
      Marker(
        markerId: MarkerId('pickup'),
        position: LatLng(widget.pickupLat, widget.pickupLng),
        icon:
            _pickupIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        anchor: Offset(0.5, 1.0),
        infoWindow: InfoWindow(title: 'Pickup', snippet: widget.pickupLocation),
      ),
    );
    _markers.add(
      Marker(
        markerId: MarkerId('destination'),
        position: LatLng(widget.destLat, widget.destLng),
        icon:
            _destinationIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        anchor: Offset(0.5, 1.0),
        infoWindow: InfoWindow(
          title: 'Destination',
          snippet: widget.destination,
        ),
      ),
    );
    // Add stop markers
    for (int i = 0; i < widget.stops.length; i++) {
      final stop = widget.stops[i];
      _markers.add(
        Marker(
          markerId: MarkerId('stop_$i'),
          position: LatLng(stop['latitude']!, stop['longitude']!),
          icon:
              _stopIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
          anchor: Offset(0.5, 1.0),
          infoWindow: InfoWindow(
            title: 'Stop ${i + 1}',
            snippet: i < widget.stopAddresses.length
                ? widget.stopAddresses[i]
                : '',
          ),
        ),
      );
    }
    _applyPhaseFlags(_markers);
  }

  Marker _buildPickupMarker() => Marker(
        markerId: const MarkerId('pickup'),
        position: LatLng(widget.pickupLat, widget.pickupLng),
        icon: _pickupIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        anchor: const Offset(0.5, 1.0),
        infoWindow:
            InfoWindow(title: 'Pickup', snippet: widget.pickupLocation),
      );

  Marker _buildDestinationMarker() => Marker(
        markerId: const MarkerId('destination'),
        position: LatLng(widget.destLat, widget.destLng),
        icon: _destinationIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        anchor: const Offset(0.5, 1.0),
        infoWindow:
            InfoWindow(title: 'Destination', snippet: widget.destination),
      );

  /// Enforces "one trip flag per phase" so the map never shows a stale flag:
  ///   • heading to pickup  → PICKUP flag only (destination hidden)
  ///   • on the way to drop → DESTINATION flag only (pickup + stops hidden)
  /// While still searching for a driver both endpoints stay visible as a trip
  /// preview. Mutates [markers] in place; safe to call after any rebuild.
  void _applyPhaseFlags(Set<Marker> markers) {
    if (_isSearching) return; // full trip preview while no driver yet

    if (_isInTransitStatus()) {
      markers.removeWhere((m) =>
          m.markerId.value == 'pickup' || m.markerId.value.startsWith('stop_'));
      if (!markers.any((m) => m.markerId.value == 'destination')) {
        markers.add(_buildDestinationMarker());
      }
    } else {
      markers.removeWhere((m) => m.markerId.value == 'destination');
      if (!markers.any((m) => m.markerId.value == 'pickup')) {
        markers.add(_buildPickupMarker());
      }
    }
  }

  // Check if user has already rated this booking
  Future<void> _checkExistingRating() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Get booking to find riderId
      final bookingDoc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .get();

      if (!bookingDoc.exists) return;

      final bookingData = bookingDoc.data() ?? {};
      final riderId = bookingData['riderId']?.toString();

      if (riderId == null || riderId.isEmpty) return;

      // Check DriversRating collection
      final ratingDoc = await FirebaseFirestore.instance
          .collection('DriversRating')
          .doc(riderId)
          .get();

      if (!ratingDoc.exists) return;

      final data = ratingDoc.data() ?? {};
      final ratings = List<Map<String, dynamic>>.from(data['ratings'] ?? []);

      // Find if current user has rated this specific booking
      final existingRating = ratings.firstWhere(
        (rating) =>
            rating['bookingId'] == widget.bookingId &&
            rating['userId'] == user.uid,
        orElse: () => {},
      );

      if (existingRating.isNotEmpty && existingRating['rating'] != null) {
        if (mounted) {
          setState(() {
            _submittedInRideRating = existingRating['rating'] as int;
          });
        }
      }
    } catch (e) {}
  }

  // Check if there are riders nearby, auto-cancel if none found after 5 minutes
  void _startNoDriversCheck() {
    _noDriversCheckTimer?.cancel();
    // Only start timer if we're actually searching (pending status)
    if (!_isSearching) {
      return;
    }
    _noDriversCheckTimer = Timer(Duration(minutes: 5), () {
      _checkForNearbyRiders();
    });
  }

  Future<void> _checkForNearbyRiders() async {
    // Check if widget is still mounted
    if (!mounted) {
      return;
    }

    // Use active booking ID (handles rebooking)
    final bookingId = _activeBookingId ?? widget.bookingId;

    // Check if booking was accepted during the wait
    final bookingDoc = await FirebaseFirestore.instance
        .collection('bookings')
        .doc(bookingId)
        .get();

    if (!bookingDoc.exists) {
      return;
    }

    final bookingData = bookingDoc.data();
    final status = bookingData?['status'];

    // If driver accepted or booking progressed, don't cancel
    if (status != 'pending') {
      return;
    }

    // Still pending after 5 minutes - show the modal

    final ridersWithin5km = _getRidersInRadius(5.0);

    // Show modal regardless — booking is still pending after 5 minutes
    _autoCancelNoRiders();
  }

  // Get riders within specified radius (in km)
  List<Map<String, dynamic>> _getRidersInRadius(double radiusKm) {
    final nearbyRiders = <Map<String, dynamic>>[];

    for (final rider in _allRidersLocations) {
      final lat = rider['latitude'] as double?;
      final lng = rider['longitude'] as double?;

      if (lat != null && lng != null) {
        final distance = _calculateDistance(
          widget.pickupLat,
          widget.pickupLng,
          lat,
          lng,
        );

        if (distance <= radiusKm) {
          nearbyRiders.add(rider);
        }
      }
    }

    return nearbyRiders;
  }

  // Show "No drivers nearby" notification but keep searching
  Future<void> _autoCancelNoRiders() async {
    if (!_isSearching) return;
    if (!mounted) return;

    // Only show modal if the booking screen is the current top route
    // This prevents the modal from appearing on the home screen or live share
    final currentRoute = ModalRoute.of(context);
    if (currentRoute == null || !currentRoute.isCurrent) {
      return;
    }

    try {
      showGeneralDialog(
        context: context,
        barrierDismissible: false,
        barrierLabel: 'No Drivers',
        barrierColor: Colors.black.withOpacity(0.45),
        transitionDuration: Duration(milliseconds: 450),
        pageBuilder: (context, animation, secondaryAnimation) =>
            const SizedBox(),
        transitionBuilder: (context, animation, secondaryAnimation, child) {
          final curvedAnim = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curvedAnim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(0, 0.12),
                end: Offset.zero,
              ).animate(curvedAnim),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.of(context).viewPadding.bottom + 20,
                    left: 16,
                    right: 16,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.fromLTRB(20, 24, 20, 20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.10),
                            blurRadius: 40,
                            offset: Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Animated radar icon
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0.9, end: 1.0),
                            duration: Duration(milliseconds: 1500),
                            curve: Curves.easeInOut,
                            builder: (context, value, child) {
                              return Transform.scale(
                                scale: value,
                                child: child,
                              );
                            },
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xFFEEF2FF),
                                    Color(0xFFE0E7FF),
                                  ],
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.sensors_rounded,
                                size: 28,
                                color: Color(0xFF6366F1),
                              ),
                            ),
                          ),

                          SizedBox(height: 16),

                          Text(
                            'No Drivers Found Yet',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                              letterSpacing: -0.3,
                            ),
                          ),

                          SizedBox(height: 6),

                          Text(
                            'All nearby drivers are currently busy.\nWe\'re still looking — hang tight!',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: Color(0xFF9CA3AF),
                              height: 1.45,
                            ),
                            textAlign: TextAlign.center,
                          ),

                          SizedBox(height: 16),

                          // Status pill
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.5,
                                    valueColor: AlwaysStoppedAnimation(
                                      Color(0xFF22C55E),
                                    ),
                                  ),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Searching nearby drivers',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF16A34A),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          SizedBox(height: 20),

                          // Keep Searching — primary action on top
                          GestureDetector(
                            onTap: () {
                              Navigator.of(context).pop();
                              _startNoDriversCheck();
                            },
                            child: Container(
                              width: double.infinity,
                              height: 52,
                              decoration: BoxDecoration(
                                color: Color(0xFF111827),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.radar_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Keep Searching',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          SizedBox(height: 10),

                          // Cancel — secondary, text-only
                          GestureDetector(
                            onTap: () async {
                              Navigator.of(context).pop(); // Close modal
                              await _processCancellationFree(
                                reason: 'User cancelled - no drivers available',
                              );
                            },
                            child: Container(
                              width: double.infinity,
                              height: 44,
                              alignment: Alignment.center,
                              child: Text(
                                'Cancel Ride',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFEF4444),
                                  letterSpacing: -0.1,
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
          );
        },
      );
    } catch (e) {}
  }

  /// Return to home after cancel/expire — avoids double-pop black screen.
  void _exitBookingFlowToHome() {
    if (!mounted) return;

    _bookingListener?.cancel();
    _bookingListener = null;
    _stopAudioRecording();
    _stopLocationTracking();
    LiveActivityService.endRideActivity();
    BookingStateCache.clear(widget.bookingId);

    setState(() {
      _isSearching = false;
      _polylines.clear();
    });

    Navigator.of(context, rootNavigator: true).pushNamedAndRemoveUntil(
      '/home',
      (route) => false,
    );
  }

  // Book again with same details after cancellation
  Future<void> _bookAgain() async {
    try {
      if (!mounted) return;

      // Show loading indicator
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
                CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF4A90E2)),
                ),
                SizedBox(height: 16),
                Text(
                  'Creating new booking...',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey[800],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Get original booking details
      final originalBooking = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .get();

      if (!originalBooking.exists) {
        if (mounted) Navigator.of(context).pop(); // Close loading
        throw Exception('Original booking not found');
      }

      final bookingData = originalBooking.data()!;

      // Convert fareBreakdown map to FareBreakdown object if exists
      FareBreakdown? fareBreakdownObj;
      if (bookingData['fareBreakdown'] != null) {
        final fbMap = Map<String, dynamic>.from(bookingData['fareBreakdown']);
        fareBreakdownObj = FareBreakdown(
          baseFare: (fbMap['baseFare'] ?? 50.0).toDouble(),
          distanceKm: (fbMap['distanceKm'] ?? 0.0).toDouble(),
          distanceCharge: (fbMap['distanceCharge'] ?? 0.0).toDouble(),
          estimatedTimeMinutes: (fbMap['estimatedTimeMinutes'] ?? 0.0)
              .toDouble(),
          timeCharge: (fbMap['timeCharge'] ?? 0.0).toDouble(),
          tollFee: (fbMap['tollFee'] ?? 0.0).toDouble(),
          baseTotalFare: (fbMap['baseTotalFare'] ?? fbMap['subtotal'] ?? 0.0)
              .toDouble(),
          driverFare: (fbMap['driverFare'] ?? fbMap['subtotal'] ?? 0.0)
              .toDouble(),
          userFare: (fbMap['userFare'] ?? fbMap['finalTotal'] ?? 0.0)
              .toDouble(),
          driverCommission: (fbMap['driverCommission'] ?? 0.0).toDouble(),
          userBookingFee:
              (fbMap['userBookingFee'] ?? fbMap['bookingFee'] ?? 0.0)
                  .toDouble(),
          driverCommissionRate: (fbMap['driverCommissionRate'] ?? 0.05)
              .toDouble(),
        );
      }

      // Create new booking with same details using BookingService
      final bookingService = BookingService();
      final newBookingId = await bookingService.createBooking(
        pickupLocation: bookingData['pickupLocation'],
        destination: bookingData['destination'],
        pickupLat: bookingData['pickupLatitude'],
        pickupLng: bookingData['pickupLongitude'],
        destLat: bookingData['destinationLatitude'],
        destLng: bookingData['destinationLongitude'],
        fare: bookingData['fare'],
        fareBreakdown: fareBreakdownObj,
        bookingType: bookingData['bookingType'] ?? 'now',
        scheduledDateTime: bookingData['scheduledDateTime'] != null
            ? (bookingData['scheduledDateTime'] as Timestamp).toDate()
            : null,
        paymentMethod: bookingData['paymentMethod'] ?? 'cash',
        notes: bookingData['notes'] ?? '',
        quietRide: bookingData['quietRide'] ?? false,
      );

      if (!mounted) return;

      // Close loading dialog
      Navigator.of(context).pop();

      // Reset state to "Finding your rider" phase
      setState(() {
        _isSearching = true;
        _hasDrawnSearchRoute = false;
        _bookingStatus = 'pending';
        _riderData = null;
        _currentRiderLocation = null;
        _markers.clear();
        _polylines.clear();
        _fullRoutePoints.clear();
      });

      // Cancel any existing listeners
      _bookingListener?.cancel();
      _allRidersLocationListener?.cancel();
      _riderLocationListener?.cancel();
      _riderLocationTrackingTimer?.cancel();
      _noDriversCheckTimer?.cancel();

      // Update active booking ID to the new one
      _activeBookingId = newBookingId;

      // Show success message
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.refresh, color: Colors.white),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Searching for drivers again...',
                  style: TextStyle(fontSize: 15),
                ),
              ),
            ],
          ),
          backgroundColor: Color(0xFF4A90E2),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          margin: EdgeInsets.all(16),
          duration: Duration(seconds: 2),
        ),
      );

      // Start fresh with new booking - reinitialize listeners
      _addInitialMarkers(); // Re-add custom pickup/destination markers
      _listenToBookingUpdates(newBookingId);
      _listenToAllRidersLocations();
      _startNoDriversCheck(); // Restart 5-min timer with new booking ID

      // Update global tracker with new booking ID
      GlobalTripTracker.instance.startTracking(
        bookingId: newBookingId,
        pickupAddress: widget.pickupLocation,
        destinationAddress: widget.destination,
        pickupLat: widget.pickupLat,
        pickupLng: widget.pickupLng,
        destLat: widget.destLat,
        destLng: widget.destLng,
      );
    } catch (e) {
      if (!mounted) return;

      // Close loading if still open
      Navigator.of(context).pop();

      // Show error message
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.error_outline, color: Colors.white),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Failed to create new booking. Please try again.',
                  style: TextStyle(fontSize: 15),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.red[600],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          margin: EdgeInsets.all(16),
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  // Smoothly adjust camera to show both pickup and destination
  Future<void> _adjustCameraToBounds() async {
    // Check if controller is available and mounted
    if (_mapController == null) {
      return;
    }

    if (!mounted) {
      return;
    }

    try {
      // Create bounds that include both pickup and destination
      final bounds = LatLngBounds(
        southwest: LatLng(
          widget.pickupLat < widget.destLat ? widget.pickupLat : widget.destLat,
          widget.pickupLng < widget.destLng ? widget.pickupLng : widget.destLng,
        ),
        northeast: LatLng(
          widget.pickupLat > widget.destLat ? widget.pickupLat : widget.destLat,
          widget.pickupLng > widget.destLng ? widget.pickupLng : widget.destLng,
        ),
      );

      // Animate camera smoothly to show both points with generous padding
      await _mapController!.animateCamera(
        CameraUpdate.newLatLngBounds(
          bounds,
          150,
        ), // Increased padding for better view
      );
    } catch (e) {
      // Silently fail - don't crash the app
    }
  }

  // Fetch route using OSM Directions API and draw it immediately
  Future<void> _fetchRouteFromGoogleDirections() async {
    try {
      final url = Uri.parse(
        ApiConfig.getDirectionsUrl(
          origin: '${widget.pickupLat},${widget.pickupLng}',
          destination: '${widget.destLat},${widget.destLng}',
        ),
      );

      final response = await http.get(
        url,
        headers: {'x-api-key': ApiConfig.API_SECRET_KEY},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['success'] == true &&
            data['routes'] != null &&
            data['routes'].isNotEmpty) {
          final polylineString =
              data['routes'][0]['geometry']['encoded'];
          final List<LatLng> routePoints = _decodePolyline(polylineString);

          setState(() {
            _fullRoutePoints =
                routePoints; // Store full route for dynamic updates

            // Draw the route as blue line while searching (fallback if _drawSearchingRoute hasn't run yet)
            if (_isSearching) {
              _polylines = {
                Polyline(
                  polylineId: PolylineId('searching_main_route'),
                  points: routePoints,
                  color: ThemeService.primary,
                  width: 5,
                ),
              };
            }
          });
        } else {}
      }
    } catch (e) {}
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

  // Update polyline to show only remaining route (Google Maps-style)
  void _updatePolylineWithDriverProgress(double driverLat, double driverLng) {
    if (_fullRoutePoints.isEmpty) return;

    // Find closest point on route to driver's current position
    int closestIndex = 0;
    double minDistance = double.infinity;

    for (int i = 0; i < _fullRoutePoints.length; i++) {
      final distance = _calculateDistance(
        driverLat,
        driverLng,
        _fullRoutePoints[i].latitude,
        _fullRoutePoints[i].longitude,
      );
      if (distance < minDistance) {
        minDistance = distance;
        closestIndex = i;
      }
    }

    // Only update if driver has progressed significantly (at least 2 points ahead)
    // and index has actually changed from last update
    if (closestIndex > _lastPolylineClosestIndex && closestIndex >= 2) {
      _lastPolylineClosestIndex = closestIndex;
      final remainingPoints = _fullRoutePoints.sublist(closestIndex);

      setState(() {
        _polylines = {
          Polyline(
            polylineId: PolylineId('live_route'),
            points: remainingPoints,
            color: Color(0xFF1E88E5), // Bright blue
            width: 8,
            geodesic: true,
            jointType: JointType.round,
            endCap: Cap.roundCap,
            startCap: Cap.roundCap,
          ),
        };
      });
    }
  }

  // Draw blue line from pickup location → driver (before pickup)
  Future<void> _drawDriverToPickupRoute(
    double driverLat,
    double driverLng,
  ) async {
    try {
      // Check if driver is very close to pickup (within 20 meters)
      final distanceToPickup = _calculateDistance(
        driverLat,
        driverLng,
        widget.pickupLat,
        widget.pickupLng,
      );

      // If driver is very close to pickup, hide the blue line
      if (distanceToPickup < 0.02) {
        // 20 meters
        if (mounted) {
          setState(() {
            _polylines.clear();
            _driverToPickupRoute.clear();
          });
        }
        return;
      }

      final url = Uri.parse(
        ApiConfig.getDirectionsUrl(
          origin: '${widget.pickupLat},${widget.pickupLng}',
          destination: '$driverLat,$driverLng',
        ),
      );

      final response = await http.get(
        url,
        headers: {'x-api-key': ApiConfig.API_SECRET_KEY},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['success'] == true &&
            data['routes'] != null &&
            data['routes'].isNotEmpty) {
          final polylineString =
              data['routes'][0]['geometry']['encoded'];
          final List<LatLng> routePoints = _decodePolyline(polylineString);

          if (!mounted) return;

          setState(() {
            _driverToPickupRoute = routePoints;
            _lastDynamicRouteIndex = 0;
            _polylines = {
              Polyline(
                polylineId: PolylineId('driver_to_pickup'),
                points: routePoints,
                color: Color(0xFF1E88E5), // Bright blue
                width: 8,
                geodesic: true,
                jointType: JointType.round,
                endCap: Cap.roundCap,
                startCap: Cap.roundCap,
              ),
            };
          });
        }
      }
    } catch (e) {}
  }

  // Update blue line smoothly during driver interpolation (before pickup)
  void _updateDriverToPickupRouteDynamic(double driverLat, double driverLng) {
    if (_driverToPickupRoute.isEmpty) return;

    // Check if driver is very close to pickup
    final distanceToPickup = _calculateDistance(
      driverLat,
      driverLng,
      widget.pickupLat,
      widget.pickupLng,
    );

    // Hide blue line when very close
    if (distanceToPickup < 0.02) {
      // 20 meters
      if (mounted) {
        setState(() {
          _polylines.clear();
        });
      }
      return;
    }

    // Find closest point — search in window around last known index for performance
    int closestIndex = _lastDynamicRouteIndex;
    double minDistance = double.infinity;
    final routeLen = _driverToPickupRoute.length;

    // Windowed search: driver moves monotonically, so check near last index
    final searchStart = (_lastDynamicRouteIndex - 3).clamp(0, routeLen - 1);
    final searchEnd = (_lastDynamicRouteIndex + 15).clamp(0, routeLen);

    for (int i = searchStart; i < searchEnd; i++) {
      final distance = _calculateDistance(
        driverLat,
        driverLng,
        _driverToPickupRoute[i].latitude,
        _driverToPickupRoute[i].longitude,
      );
      if (distance < minDistance) {
        minDistance = distance;
        closestIndex = i;
      }
    }

    // Fallback to full scan if window result is too far (route recalculation edge case)
    if (minDistance > 0.05) {
      // > 50m
      for (int i = 0; i < routeLen; i++) {
        final distance = _calculateDistance(
          driverLat,
          driverLng,
          _driverToPickupRoute[i].latitude,
          _driverToPickupRoute[i].longitude,
        );
        if (distance < minDistance) {
          minDistance = distance;
          closestIndex = i;
        }
      }
    }
    _lastDynamicRouteIndex = closestIndex;

    // Create remaining route from pickup to driver's exact position
    if (closestIndex < routeLen - 1) {
      final remainingPoints = List<LatLng>.from(
        _driverToPickupRoute.sublist(0, closestIndex + 1),
      );
      // Snap last point to driver's exact interpolated position for seamless connection
      remainingPoints[remainingPoints.length - 1] = LatLng(
        driverLat,
        driverLng,
      );

      if (mounted) {
        setState(() {
          _polylines = {
            Polyline(
              polylineId: PolylineId('driver_to_pickup_live'),
              points: remainingPoints,
              color: Color(0xFF1E88E5), // Bright blue
              width: 8,
              geodesic: true,
              jointType: JointType.round,
              endCap: Cap.roundCap,
              startCap: Cap.roundCap,
            ),
          };
        });
      }
    }
  }

  // Draw blue line from driver → destination (after pickup)
  Future<void> _drawDriverToDestinationRoute(
    double driverLat,
    double driverLng,
  ) async {
    try {
      // Determine the target: stop first if picked_up with stops, otherwise final destination
      double targetLat = widget.destLat;
      double targetLng = widget.destLng;

      if (_bookingStatus == 'picked_up' && widget.stops.isNotEmpty) {
        // Route to first stop
        targetLat = widget.stops[0]['latitude']!;
        targetLng = widget.stops[0]['longitude']!;
      }

      // Check if driver is very close to target (within 20 meters)
      final distanceToTarget = _calculateDistance(
        driverLat,
        driverLng,
        targetLat,
        targetLng,
      );

      // If driver is very close to target, hide the blue line
      if (distanceToTarget < 0.02) {
        // 20 meters
        if (mounted) {
          setState(() {
            _polylines.clear();
            _driverToDestinationRoute.clear();
          });
        }
        return;
      }

      final url = Uri.parse(
        ApiConfig.getDirectionsUrl(
          origin: '$driverLat,$driverLng',
          destination: '$targetLat,$targetLng',
        ),
      );

      final response = await http.get(
        url,
        headers: {'x-api-key': ApiConfig.API_SECRET_KEY},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['success'] == true &&
            data['routes'] != null &&
            data['routes'].isNotEmpty) {
          final polylineString =
              data['routes'][0]['geometry']['encoded'];
          final List<LatLng> routePoints = _decodePolyline(polylineString);

          if (!mounted) return;

          setState(() {
            _driverToDestinationRoute = routePoints;
            _lastDynamicRouteIndex = 0;
            _polylines = {
              Polyline(
                polylineId: PolylineId('driver_to_destination'),
                points: routePoints,
                color: Color(0xFF1E88E5), // Bright blue
                width: 8,
                geodesic: true,
                jointType: JointType.round,
                endCap: Cap.roundCap,
                startCap: Cap.roundCap,
              ),
            };
          });
        }
      }
    } catch (e) {}
  }

  // Update blue line smoothly during driver interpolation (after pickup)
  void _updateDriverToDestinationRouteDynamic(
    double driverLat,
    double driverLng,
  ) {
    if (_driverToDestinationRoute.isEmpty) return;

    // Determine target based on status
    double targetLat = widget.destLat;
    double targetLng = widget.destLng;
    if (_bookingStatus == 'picked_up' && widget.stops.isNotEmpty) {
      targetLat = widget.stops[0]['latitude']!;
      targetLng = widget.stops[0]['longitude']!;
    }

    // Check if driver is very close to target
    final distanceToTarget = _calculateDistance(
      driverLat,
      driverLng,
      targetLat,
      targetLng,
    );

    // Hide blue line when very close
    if (distanceToTarget < 0.02) {
      // 20 meters
      if (mounted) {
        setState(() {
          _polylines.clear();
        });
      }
      return;
    }

    // Find closest point — search in window around last known index for performance
    int closestIndex = _lastDynamicRouteIndex;
    double minDistance = double.infinity;
    final routeLen = _driverToDestinationRoute.length;

    // Windowed search: driver moves monotonically forward along route
    final searchStart = (_lastDynamicRouteIndex - 3).clamp(0, routeLen - 1);
    final searchEnd = (_lastDynamicRouteIndex + 15).clamp(0, routeLen);

    for (int i = searchStart; i < searchEnd; i++) {
      final distance = _calculateDistance(
        driverLat,
        driverLng,
        _driverToDestinationRoute[i].latitude,
        _driverToDestinationRoute[i].longitude,
      );
      if (distance < minDistance) {
        minDistance = distance;
        closestIndex = i;
      }
    }

    // Fallback to full scan if window result is too far (route recalculation edge case)
    if (minDistance > 0.05) {
      // > 50m
      for (int i = 0; i < routeLen; i++) {
        final distance = _calculateDistance(
          driverLat,
          driverLng,
          _driverToDestinationRoute[i].latitude,
          _driverToDestinationRoute[i].longitude,
        );
        if (distance < minDistance) {
          minDistance = distance;
          closestIndex = i;
        }
      }
    }
    _lastDynamicRouteIndex = closestIndex;

    // Create remaining route from driver's exact position to destination
    if (closestIndex < routeLen - 1) {
      final remainingPoints = List<LatLng>.from(
        _driverToDestinationRoute.sublist(closestIndex),
      );
      // Snap first point to driver's exact interpolated position for seamless connection
      remainingPoints[0] = LatLng(driverLat, driverLng);

      if (mounted) {
        setState(() {
          _polylines = {
            Polyline(
              polylineId: PolylineId('driver_to_destination_live'),
              points: remainingPoints,
              color: Color(0xFF1E88E5), // Bright blue
              width: 8,
              geodesic: true,
              jointType: JointType.round,
              endCap: Cap.roundCap,
              startCap: Cap.roundCap,
            ),
          };
        });
      }
    }
  }

  /// Creates a car marker with drop shadow from the given [imagePath].
  Future<Uint8List> _create3DCarMarker({required int targetHeight, String imagePath = 'assets/images/cariconnew.png'}) async {
    final ByteData data = await rootBundle.load(imagePath);
    final Uint8List bytes = data.buffer.asUint8List();

    // Decode the car image
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.FrameInfo fi = await codec.getNextFrame();
    final ui.Image carImage = fi.image;

    // Calculate dimensions — car image is 320x640 (1:2 ratio)
    final double aspectRatio = carImage.width / carImage.height;
    final int carH = targetHeight;
    final int carW = (carH * aspectRatio).round();

    // Canvas size: extra space for shadow below & around
    final int shadowPadding = (carH * 0.15).round();
    final int canvasW = carW + shadowPadding * 2;
    final int canvasH = carH + shadowPadding * 2;

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);

    final double cx = canvasW / 2;
    final double carLeft = (canvasW - carW) / 2;
    final double carTop = shadowPadding * 0.5;

    // ── 1. Draw drop shadow (ellipse beneath the car) ──
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.30)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, shadowPadding * 0.5);

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, carTop + carH * 0.92),
        width: carW * 0.7,
        height: carH * 0.12,
      ),
      shadowPaint,
    );

    // ── 2. Draw the car image ──
    final srcRect = Rect.fromLTWH(
      0,
      0,
      carImage.width.toDouble(),
      carImage.height.toDouble(),
    );
    final dstRect = Rect.fromLTWH(
      carLeft,
      carTop,
      carW.toDouble(),
      carH.toDouble(),
    );
    canvas.drawImageRect(
      carImage,
      srcRect,
      dstRect,
      Paint()..filterQuality = FilterQuality.high,
    );

    // ── 3. Add subtle highlight on the roof area for 3D gloss ──
    final highlightPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(cx, carTop + carH * 0.15),
        Offset(cx, carTop + carH * 0.40),
        [
          Colors.white.withValues(alpha: 0.18),
          Colors.white.withValues(alpha: 0.0),
        ],
      );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, carTop + carH * 0.25),
        width: carW * 0.45,
        height: carH * 0.15,
      ),
      highlightPaint,
    );

    // Finalize canvas
    final ui.Picture picture = recorder.endRecording();
    final ui.Image finalImage = await picture.toImage(canvasW, canvasH);
    final ByteData? byteData = await finalImage.toByteData(
      format: ui.ImageByteFormat.png,
    );

    carImage.dispose();
    finalImage.dispose();

    return byteData!.buffer.asUint8List();
  }

  Future<void> _loadCustomMarker() async {
    const directions = {
      'front': 'assets/images/caricon/front.png',
      'back': 'assets/images/caricon/back.png',
      'left': 'assets/images/caricon/left.png',
      'right': 'assets/images/caricon/right.png',
    };

    for (final entry in directions.entries) {
      try {
        final bytes = await _create3DCarMarker(targetHeight: 100, imagePath: entry.value);
        if (!mounted) return;
        setState(() {
          final icon = BitmapDescriptor.fromBytes(bytes);
          switch (entry.key) {
            case 'front': _suvIconFront = icon; _suvIcon = icon; break;
            case 'back':  _suvIconBack  = icon; break;
            case 'left':  _suvIconLeft  = icon; break;
            case 'right': _suvIconRight = icon; break;
          }
        });
      } catch (_) {
        // Fallback: resize raw image without canvas effects
        try {
          final raw = await rootBundle.load(entry.value);
          final codec = await ui.instantiateImageCodec(raw.buffer.asUint8List(), targetWidth: 60);
          final frame = await codec.getNextFrame();
          final byteData = await frame.image.toByteData(format: ui.ImageByteFormat.png);
          if (byteData != null && mounted) {
            setState(() {
              final icon = BitmapDescriptor.fromBytes(byteData.buffer.asUint8List());
              switch (entry.key) {
                case 'front': _suvIconFront = icon; _suvIcon = icon; break;
                case 'back':  _suvIconBack  = icon; break;
                case 'left':  _suvIconLeft  = icon; break;
                case 'right': _suvIconRight = icon; break;
              }
            });
          }
        } catch (_) {}
      }
    }
  }

  Future<void> _loadCarIcon() async {
    try {
      // Use the same 3D car marker but smaller for profile/info uses
      final Uint8List markerBytes = await _create3DCarMarker(targetHeight: 80);

      if (!mounted) return;

      setState(() {
        _carIcon = BitmapDescriptor.fromBytes(markerBytes);
      });
    } catch (e) {}
  }

  /// Previously loaded a custom user-location marker. Per client request
  /// we now rely on the native Google Maps blue dot (`myLocationEnabled:
  /// true` on the GoogleMap widget), so this is intentionally a no-op.
  /// Leaving the method (and the call sites) in place keeps the existing
  /// guards (`if (_userLocationIcon != null)`) safely skipping all custom
  /// marker creation.
  Future<void> _loadUserLocationIcon() async {
    return;
  }

  // ignore: unused_element
  Future<void> _loadUserLocationIconLegacy() async {
    try {
      final ByteData data = await rootBundle.load(
        'assets/images/userlocationicon.png',
      );
      final Uint8List bytes = data.buffer.asUint8List();
      final ui.Codec codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 140,
      );
      final ui.FrameInfo fi = await codec.getNextFrame();
      final ByteData? byteData = await fi.image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData != null && mounted) {
        setState(() {
          _userLocationIcon = BitmapDescriptor.fromBytes(
            byteData.buffer.asUint8List(),
          );
          // Immediately add user marker to existing markers now that icon is ready
          if (_userPosition != null) {
            _markers.removeWhere((m) => m.markerId.value == 'user_location');
            _markers.add(
              Marker(
                markerId: MarkerId('user_location'),
                position: _userPosition!,
                icon: _userLocationIcon!,
                anchor: const Offset(0.5, 0.5),
                flat: true,
                infoWindow: InfoWindow(title: 'Your Location'),
              ),
            );
          }
        });
        // Add glowing radius circle
        if (_userPosition != null) {
          _updateUserCircle(_userPosition!);
        }
      }
    } catch (e) {}
  }

  /// Get circle radius scaled to current zoom level so it stays visually consistent
  double _getScaledRadius(double baseScreenMeters) {
    // At zoom 18, 1 pixel ≈ 0.6m. We want the circle to cover ~baseScreenMeters pixels worth.
    // As zoom decreases, meters-per-pixel doubles for each zoom level down.
    // Scale the radius so it always looks the same size on screen.
    final scale = math.pow(2, 18 - _currentZoom).toDouble();
    return baseScreenMeters * scale;
  }

  /// Start pulsing animation for user location circle
  void _startPulseAnimation() {
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController!, curve: Curves.easeInOut),
    );
    _pulseController!.addListener(() {
      if (!mounted || _userPosition == null) return;
      final t = _pulseAnimation!.value;
      final radius = _getScaledRadius(
        25 + (15 * t),
      ); // pulse between 25m and 40m
      final opacity = (0.20 - 0.12 * t); // fade out as it expands
      setState(() {
        _circles = {
          Circle(
            circleId: CircleId('user_pulse'),
            center: _userPosition!,
            radius: radius,
            fillColor: Color.fromRGBO(66, 133, 244, opacity),
            strokeColor: Color.fromRGBO(66, 133, 244, opacity + 0.08),
            strokeWidth: 1,
          ),
        };
      });
    });
    _pulseController!.repeat(reverse: true);
  }

  /// Update circle positions (called when GPS updates)
  void _updateUserCircle(LatLng position) {
    // Just update position — animation listener handles the rest
    if (_pulseController == null || !_pulseController!.isAnimating) {
      _startPulseAnimation();
    }
  }

  /// Start listening to the user's GPS position (no interpolation — direct updates)
  void _startUserLocationStream() {
    _userPositionSubscription?.cancel();
    _userPositionSubscription =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 10, // Update every 10 meters
          ),
        ).listen((Position position) {
          if (!mounted) return;
          setState(() {
            _userPosition = LatLng(position.latitude, position.longitude);
            // Hide user marker and pulse circle after pickup — passenger is in the car
            if (_isInTransitStatus()) {
              _markers.removeWhere((m) => m.markerId.value == 'user_location');
              _circles = {};
              _pulseController?.stop();
              return;
            }
            // Update the user marker in the existing marker set
            if (_userLocationIcon != null) {
              _markers.removeWhere((m) => m.markerId.value == 'user_location');
              _markers.add(
                Marker(
                  markerId: MarkerId('user_location'),
                  position: _userPosition!,
                  icon: _userLocationIcon!,
                  anchor: const Offset(0.5, 0.5),
                  flat: true,
                  infoWindow: InfoWindow(title: 'Your Location'),
                ),
              );
            }
            _updateUserCircle(_userPosition!);
          });
        });
    // Initialize with current known pickup location as fallback
    _userPosition = LatLng(widget.pickupLat, widget.pickupLng);
  }

  // ====================================
  // REAL-TIME TRACKING SYSTEM
  // ====================================

  // Generate shareable tracking URL
  void _generateTrackingUrl() {
    _trackingUrl = 'https://xicarv2.web.app/track/${widget.bookingId}';
  }

  // Start tracking user's location during active ride
  void _startLocationTracking() async {
    // Check location permission
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return;
    }

    // Update location every 5 seconds
    _locationTrackingTimer = Timer.periodic(Duration(seconds: 5), (
      timer,
    ) async {
      try {
        Position position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
        );

        // Update Firestore with current location
        await FirebaseFirestore.instance
            .collection('live_tracking')
            .doc(widget.bookingId)
            .set({
              'latitude': position.latitude,
              'longitude': position.longitude,
              'timestamp': FieldValue.serverTimestamp(),
              'bookingId': widget.bookingId,
              'status': _bookingStatus,
              'pickupLocation': widget.pickupLocation,
              'destination': widget.destination,
              'destLat': widget.destLat,
              'destLng': widget.destLng,
            }, SetOptions(merge: true));

        // Location updated silently
      } catch (e) {}
    });
  }

  // Stop tracking when ride ends
  void _stopLocationTracking() {
    _locationTrackingTimer?.cancel();
    _locationTrackingTimer = null;
  }

  @override
  void dispose() {
    // Stop audio recording if still active
    if (_isAudioRecording) {
      AudioRecordingService().stopRecording();
      _isAudioRecording = false;
    }
    _mapController?.dispose();
    _bookingListener?.cancel();
    _allRidersLocationListener?.cancel();
    _riderLocationListener?.cancel();
    _locationTrackingTimer?.cancel(); // Stop location tracking
    _riderLocationTrackingTimer?.cancel(); // Stop rider location tracking timer
    _interpolationTimer?.cancel(); // Stop interpolation animation
    _noDriversCheckTimer?.cancel(); // Stop no-drivers check timer
    _userPositionSubscription?.cancel(); // Stop user GPS tracking
    _pulseController?.dispose(); // Stop pulse animation

    // DON'T end Live Activity here — GlobalTripTracker keeps it alive
    // across screens. It will be ended when the ride completes/cancels.

    // Cancel all searching rider interpolation timers
    for (var timer in _searchingRidersTimers.values) {
      timer?.cancel();
    }
    _searchingRidersTimers.clear();
    _searchingRidersLastPositions.clear();
    _searchingRidersHeadings.clear();

    super.dispose();
  }

  double _calculateDistance(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const double earthRadius = 6371;
    final double dLat = (lat2 - lat1) * (math.pi / 180);
    final double dLng = (lng2 - lng1) * (math.pi / 180);
    final double a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * (math.pi / 180)) *
            math.cos(lat2 * (math.pi / 180)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadius * c;
  }

  bool _isHeadingToPickupStatus([String? status]) {
    final value = (status ?? _bookingStatus).toLowerCase();
    return value == 'accepted' ||
        value == 'scheduled_accepted' ||
        value == 'queued' ||
        value == 'on_the_way' ||
        value == 'started' ||
        value == 'arrived';
  }

  bool _isInTransitStatus([String? status]) {
    final value = (status ?? _bookingStatus).toLowerCase();
    return value == 'picked_up' ||
        value == 'in_progress' ||
        value == 'on-going' ||
        value == 'ongoing';
  }

  double? _readDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  Map<String, dynamic>? _extractRiderLocation(Map<String, dynamic> data) {
    double? latitude;
    double? longitude;
    dynamic heading;
    dynamic speed;
    dynamic timestamp;

    final location = data['location'];
    if (location is GeoPoint) {
      latitude = location.latitude;
      longitude = location.longitude;
      timestamp = data['lastLocationUpdate'];
    } else if (location is Map) {
      latitude = _readDouble(location['latitude'] ?? location['lat']);
      longitude = _readDouble(location['longitude'] ?? location['lng']);
      heading = location['heading'];
      speed = location['speed'];
      timestamp = location['timestamp'] ?? data['lastLocationUpdate'];
    }

    latitude ??= _readDouble(
      data['currentLatitude'] ?? data['latitude'] ?? data['lat'],
    );
    longitude ??= _readDouble(
      data['currentLongitude'] ?? data['longitude'] ?? data['lng'],
    );
    heading ??= data['heading'];
    speed ??= data['speed'];
    timestamp ??= data['lastLocationUpdate'] ?? data['updatedAt'];

    if (latitude == null || longitude == null) return null;

    return {
      'latitude': latitude,
      'longitude': longitude,
      'timestamp': timestamp,
      'speed': _readDouble(speed) ?? 0.0,
      'heading': _readDouble(heading) ?? 0.0,
    };
  }

  void _listenToAllRidersLocations() {
    _allRidersLocationListener?.cancel();
    _allRidersLocationListener = FirebaseFirestore.instance
        .collection('riders') // Get from riders collection
        .where('isOnline', isEqualTo: true) // Only get online drivers
        .snapshots()
        .listen((snapshot) {
          if (!mounted) return;

          final ridersLocations = snapshot.docs.map((doc) {
            final data = doc.data();
            data['riderId'] = doc.id;

            // Handle different location field structures in riders collection
            // Check for location object first (your structure uses this)
            if (data['location'] != null && data['location'] is Map) {
              final location = data['location'] as Map;
              data['latitude'] = location['latitude'];
              data['longitude'] = location['longitude'];
              data['heading'] = location['heading'];
            }
            // Fallback to currentLatitude/currentLongitude
            else if (data['currentLatitude'] != null &&
                data['currentLongitude'] != null) {
              data['latitude'] = data['currentLatitude'];
              data['longitude'] = data['currentLongitude'];
            }
            // Fallback to direct latitude/longitude fields
            else if (data['latitude'] == null || data['longitude'] == null) {
              // Try other field names if needed
              if (data['lat'] != null) data['latitude'] = data['lat'];
              if (data['lng'] != null) data['longitude'] = data['lng'];
            }

            return data;
          }).toList();

          // Filter out stale drivers (lastLocationUpdate > 5 minutes ago)
          // This catches drivers whose app was force-killed while online
          final now = DateTime.now();
          final freshRiders = ridersLocations.where((rider) {
            final lastUpdate = rider['lastLocationUpdate'];
            if (lastUpdate == null) return false; // No location update = stale

            DateTime? lastUpdateTime;
            if (lastUpdate is Timestamp) {
              lastUpdateTime = lastUpdate.toDate();
            } else if (lastUpdate is DateTime) {
              lastUpdateTime = lastUpdate;
            }

            if (lastUpdateTime == null) return false;

            final staleness = now.difference(lastUpdateTime);
            return staleness.inMinutes <
                5; // Only show drivers active in last 5 minutes
          }).toList();

          setState(() {
            _allRidersLocations = freshRiders;
          });

          if (_isSearching) {
            _updateAllRidersMarkers();
          }

          // Loaded ${ridersLocations.length} online drivers silently
        });
  }

  Future<void> _updateAllRidersMarkers() async {
    if (!mounted) return;

    // Draw the searching route independently of SUV icon readiness
    if (_isSearching && !_hasDrawnSearchRoute) {
      final success = await _drawSearchingRoute();
      if (success) _hasDrawnSearchRoute = true;
    }

    // Hide driver icons while searching for a driver (pending state)
    if (_isSearching && _bookingStatus == 'pending') {
      // Only keep static markers (pickup, destination, stops, user location)
      final Set<Marker> staticOnly = {};
      staticOnly.add(
        Marker(
          markerId: MarkerId('pickup'),
          position: LatLng(widget.pickupLat, widget.pickupLng),
          icon:
              _pickupIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
          anchor: Offset(0.5, 1.0),
          infoWindow: InfoWindow(
            title: 'Pickup',
            snippet: widget.pickupLocation,
          ),
        ),
      );
      staticOnly.add(
        Marker(
          markerId: MarkerId('destination'),
          position: LatLng(widget.destLat, widget.destLng),
          icon:
              _destinationIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          anchor: Offset(0.5, 1.0),
          infoWindow: InfoWindow(
            title: 'Destination',
            snippet: widget.destination,
          ),
        ),
      );
      for (int i = 0; i < widget.stops.length; i++) {
        final stop = widget.stops[i];
        staticOnly.add(
          Marker(
            markerId: MarkerId('stop_$i'),
            position: LatLng(stop['latitude']!, stop['longitude']!),
            icon:
                _stopIcon ??
                BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueOrange,
                ),
            anchor: Offset(0.5, 1.0),
            infoWindow: InfoWindow(
              title: 'Stop ${i + 1}',
              snippet: i < widget.stopAddresses.length
                  ? widget.stopAddresses[i]
                  : '',
            ),
          ),
        );
      }
      if (_userPosition != null && _userLocationIcon != null) {
        staticOnly.add(
          Marker(
            markerId: MarkerId('user_location'),
            position: _userPosition!,
            icon: _userLocationIcon!,
            anchor: const Offset(0.5, 0.5),
            flat: true,
            infoWindow: InfoWindow(title: 'Your Location'),
          ),
        );
      }
      if (mounted) {
        setState(() {
          _markers = staticOnly;
        });
      }
      return;
    }

    if (_mapController == null || _suvIcon == null) {
      // Retry after a short delay — icon may still be loading
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _updateAllRidersMarkers();
      });
      return;
    }

    try {
      // Build a map of rider positions to detect actual changes
      final Map<String, LatLng> newRiderPositions = {};
      int count = 0;

      for (final rider in _allRidersLocations) {
        final lat = rider['latitude'] as double?;
        final lng = rider['longitude'] as double?;
        final riderId = rider['riderId'] as String?;

        if (lat != null && lng != null && riderId != null) {
          final distance = _calculateDistance(
            widget.pickupLat,
            widget.pickupLng,
            lat,
            lng,
          );
          if (distance <= 50.0) {
            final newPosition = LatLng(lat, lng);
            final lastPosition = _searchingRidersLastPositions[riderId];
            // Derive heading from actual movement so the car icon faces its
            // travel direction instead of spinning from device-reported heading.
            if (lastPosition != null) {
              final movedM =
                  _calculateDistance(
                    lastPosition.latitude,
                    lastPosition.longitude,
                    newPosition.latitude,
                    newPosition.longitude,
                  ) *
                  1000;
              if (movedM > 3.0) {
                _searchingRidersHeadings[riderId] = _bearingBetween(
                  lastPosition,
                  newPosition,
                );
              } else {
                _searchingRidersHeadings[riderId] ??= 0.0;
              }
            } else {
              _searchingRidersHeadings[riderId] ??= 0.0;
            }

            if (lastPosition != null) {
              final movementDistance = _calculateDistance(
                lastPosition.latitude,
                lastPosition.longitude,
                newPosition.latitude,
                newPosition.longitude,
              );

              // Only interpolate if moved more than 1 meter
              if (movementDistance > 0.001) {
                _startSearchingRiderInterpolation(
                  riderId,
                  lastPosition,
                  newPosition,
                );
                // Keep the rider at their current interpolated position (don't remove)
                newRiderPositions[riderId] = lastPosition;
              } else {
                // Position unchanged — keep at lastPosition
                newRiderPositions[riderId] = lastPosition;
              }
            } else {
              // First time seeing this rider
              newRiderPositions[riderId] = newPosition;
              _searchingRidersLastPositions[riderId] = newPosition;
            }
            count++;
          }
        }
      }

      // Check if any rider positions actually changed vs current _markers
      bool markersChanged = false;
      final existingRiderIds = <String>{};
      for (final m in _markers) {
        final id = m.markerId.value;
        if (id == 'pickup' || id == 'destination' || id.startsWith('stop_'))
          continue;
        existingRiderIds.add(id);
        final newPos = newRiderPositions[id];
        if (newPos == null || newPos != m.position) {
          markersChanged = true;
        }
      }
      if (existingRiderIds.length != newRiderPositions.length) {
        markersChanged = true;
      }

      // Only rebuild and setState if something actually changed
      if (markersChanged) {
        final Set<Marker> newMarkers = {};

        // Add rider markers
        for (final entry in newRiderPositions.entries) {
          final riderId = entry.key;
          final pos = entry.value;
          final distance = _calculateDistance(
            widget.pickupLat,
            widget.pickupLng,
            pos.latitude,
            pos.longitude,
          );
          final heading = _searchingRidersHeadings[riderId] ?? 0.0;
          newMarkers.add(
            Marker(
              markerId: MarkerId(riderId),
              position: pos,
              icon: _carRotatableIcon,
              rotation: heading,
              anchor: const Offset(0.5, 0.5),
              flat: true,
            ),
          );
        }

        // Add static markers (pickup, destination, stops)
        newMarkers.add(
          Marker(
            markerId: MarkerId('pickup'),
            position: LatLng(widget.pickupLat, widget.pickupLng),
            icon:
                _pickupIcon ??
                BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueGreen,
                ),
            anchor: Offset(0.5, 1.0),
            infoWindow: InfoWindow(
              title: 'Pickup',
              snippet: widget.pickupLocation,
            ),
          ),
        );

        newMarkers.add(
          Marker(
            markerId: MarkerId('destination'),
            position: LatLng(widget.destLat, widget.destLng),
            icon:
                _destinationIcon ??
                BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            anchor: Offset(0.5, 1.0),
            infoWindow: InfoWindow(
              title: 'Destination',
              snippet: widget.destination,
            ),
          ),
        );

        for (int i = 0; i < widget.stops.length; i++) {
          final stop = widget.stops[i];
          newMarkers.add(
            Marker(
              markerId: MarkerId('stop_$i'),
              position: LatLng(stop['latitude']!, stop['longitude']!),
              icon:
                  _stopIcon ??
                  BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueOrange,
                  ),
              anchor: Offset(0.5, 1.0),
              infoWindow: InfoWindow(
                title: 'Stop ${i + 1}',
                snippet: i < widget.stopAddresses.length
                    ? widget.stopAddresses[i]
                    : '',
              ),
            ),
          );
        }

        // Add user location marker (custom icon, no interpolation)
        if (_userPosition != null && _userLocationIcon != null) {
          newMarkers.add(
            Marker(
              markerId: MarkerId('user_location'),
              position: _userPosition!,
              icon: _userLocationIcon!,
              anchor: const Offset(0.5, 0.5),
              flat: true,
              infoWindow: InfoWindow(title: 'Your Location'),
            ),
          );
        }

        if (!mounted) return;

        setState(() {
          _markers = newMarkers;
        });
      }

      if (markersChanged) {}
    } catch (e) {}
  }

  /// Draw the searching route polyline (pickup → destination → stops).
  /// Returns true on success, false on failure.
  Future<bool> _drawSearchingRoute() async {
    try {
      final Set<Polyline> newPolylines = {};

      // Fetch route from pickup to destination using OSM backend
      final url = Uri.parse(
        ApiConfig.getDirectionsUrl(
          origin: '${widget.pickupLat},${widget.pickupLng}',
          destination: '${widget.destLat},${widget.destLng}',
        ),
      );

      final response = await http.get(
        url,
        headers: {'x-api-key': ApiConfig.API_SECRET_KEY},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['success'] == true &&
            data['routes'] != null &&
            data['routes'].isNotEmpty) {
          final polylinePoints =
              data['routes'][0]['geometry']['encoded'];
          final List<LatLng> routeCoords = _decodePolyline(polylinePoints);

          // Store for later use
          _fullRoutePoints = routeCoords;

          // Add main route polyline (pickup → destination)
          newPolylines.add(
            Polyline(
              polylineId: PolylineId('searching_main_route'),
              points: routeCoords,
              color: ThemeService.primary,
              width: 5,
            ),
          );

          // If there are stops, fetch routes for each stop segment
          if (widget.stops.isNotEmpty) {
            LatLng previousPoint = LatLng(widget.destLat, widget.destLng);

            for (int i = 0; i < widget.stops.length; i++) {
              final stop = widget.stops[i];
              final stopUrl = Uri.parse(
                ApiConfig.getDirectionsUrl(
                  origin:
                      '${previousPoint.latitude},${previousPoint.longitude}',
                  destination: '${stop['latitude']},${stop['longitude']}',
                ),
              );

              final stopResponse = await http.get(
                stopUrl,
                headers: {'x-api-key': ApiConfig.API_SECRET_KEY},
              );

              if (stopResponse.statusCode == 200) {
                final stopData = json.decode(stopResponse.body);

                if (stopData['success'] == true &&
                    stopData['routes'] != null &&
                    stopData['routes'].isNotEmpty) {
                  final stopPolylinePoints =
                      stopData['routes'][0]['geometry']['encoded'];
                  final List<LatLng> stopRouteCoords = _decodePolyline(
                    stopPolylinePoints,
                  );

                  // Add stop route polyline
                  newPolylines.add(
                    Polyline(
                      polylineId: PolylineId('searching_stop_route_$i'),
                      points: stopRouteCoords,
                      color: ThemeService.primary,
                      width: 5,
                    ),
                  );
                }
              }

              previousPoint = LatLng(stop['latitude']!, stop['longitude']!);
            }
          }

          if (!mounted) return false;

          setState(() {
            _polylines = newPolylines;
          });

          // Adjust camera to show full route
          _adjustCameraToBounds();

          return true;
        }
      }
    } catch (e) {}
    return false;
  }

  // Smooth interpolation for individual searching riders
  void _startSearchingRiderInterpolation(
    String riderId,
    LatLng from,
    LatLng to,
  ) {
    // Cancel existing timer for this rider
    _searchingRidersTimers[riderId]?.cancel();

    final startTime = DateTime.now();
    const duration = Duration(seconds: 3); // Match Firebase update interval
    const frameRate = Duration(
      milliseconds: 100,
    ); // 10 FPS (reduced from 20 to minimize setState calls)

    _searchingRidersTimers[riderId] = Timer.periodic(frameRate, (timer) {
      if (!mounted || !_isSearching) {
        timer.cancel();
        _searchingRidersTimers.remove(riderId);
        return;
      }

      final now = DateTime.now();
      final elapsed = now.difference(startTime);
      double progress = elapsed.inMilliseconds / duration.inMilliseconds;

      if (progress >= 1.0) {
        progress = 1.0;
        timer.cancel();
        _searchingRidersTimers.remove(riderId);
      }

      // Linear interpolation
      final interpolatedLat =
          from.latitude + (to.latitude - from.latitude) * progress;
      final interpolatedLng =
          from.longitude + (to.longitude - from.longitude) * progress;
      final interpolatedPos = LatLng(interpolatedLat, interpolatedLng);

      // Update only the specific rider's marker (don't rebuild entire set)
      final updatedMarkers = Set<Marker>.from(_markers);
      updatedMarkers.removeWhere((m) => m.markerId.value == riderId);
      final heading = _searchingRidersHeadings[riderId] ?? 0.0;
      updatedMarkers.add(
        Marker(
          markerId: MarkerId(riderId),
          position: interpolatedPos,
          icon: _carRotatableIcon,
          rotation: heading,
          anchor: const Offset(0.5, 0.5),
          flat: true,
        ),
      );

      setState(() {
        _markers = updatedMarkers;
      });

      // Update last known position
      _searchingRidersLastPositions[riderId] = interpolatedPos;
    });
  }

  void _listenToBookingUpdates([String? bookingId]) {
    final targetBookingId = bookingId ?? widget.bookingId;
    _bookingListener = FirebaseFirestore.instance
        .collection('bookings')
        .doc(targetBookingId)
        .snapshots()
        .listen((snapshot) {
          if (!mounted) return;
          if (snapshot.exists) {
            final data = snapshot.data();

            // 🔔 Track status changes (notifications handled by FCM + main.dart to avoid duplicates)
            if (data != null) {
              final newStatus = (data['status'] ?? 'pending').toString();
              if (newStatus != _previousBookingStatus) {
                _previousBookingStatus = newStatus;
              }
            }

            final status = (data?['status'] ?? 'pending').toString();
            final isTerminalStatus =
                LiveActivityService.isTerminalBookingStatus(status);

            if (data != null && data['riderId'] != null) {
              final riderId = data['riderId'].toString();

              // Only fetch rider details ONCE per rider (not on every snapshot)
              if (_lastFetchedRiderId != riderId && !isTerminalStatus) {
                _fetchRiderDetails(riderId, data);
              } else {
                // Rider already fetched - just update status & fare without re-creating listeners
                _updateBookingStatusOnly(status, data);
              }
            }
            if (data != null && data['status'] == 'arrived') {
              if (!_hasShownArrivedModal) {
                _hasShownArrivedModal = true;
                _playDriverArrivedAlert();
                _showDriverArrivedModal(data);
              }
            }
            // 🎙️ Auto-start audio recording when ride begins (picked_up)
            if (data != null &&
                data['status'] == 'picked_up' &&
                !_isAudioRecording) {
              _autoStartAudioIfEnabled();
            }
            if (data != null && status == 'completed') {
              // Stop audio recording
              _stopAudioRecording();
              // Stop location tracking when ride is completed
              _stopLocationTracking();

              // End Live Activity
              LiveActivityService.endRideActivity();

              // Clear cached state — booking is done
              BookingStateCache.clear(widget.bookingId);

              // Clear the route when ride is completed
              if (mounted) {
                setState(() {
                  _polylines.clear();
                });
              }
              if (!_hasShownCompletionModal) {
                _hasShownCompletionModal = true;
                _showCompletedDialog();
              }
            }

            // Also stop tracking if cancelled
            if (data != null && status == 'cancelled') {
              _stopAudioRecording();
              _stopLocationTracking();
              // End Live Activity
              LiveActivityService.endRideActivity();
              // Clear cached state — booking is done
              BookingStateCache.clear(widget.bookingId);

              // Show cancellation modal if driver cancelled
              if (!_hasShownCancelledModal && data['cancelledBy'] != 'user') {
                _hasShownCancelledModal = true;
                HapticFeedback.heavyImpact();
                _showDriverCancelledModal(data);
              }
            }

            if (data != null && status == 'expired') {
              _stopAudioRecording();
              _stopLocationTracking();
              LiveActivityService.endRideActivity();
              BookingStateCache.clear(widget.bookingId);
              if (mounted) {
                setState(() {
                  _polylines.clear();
                  _isSearching = false;
                });
              }
              if (!_hasShownExpiredModal) {
                _hasShownExpiredModal = true;
                HapticFeedback.mediumImpact();
                _showBookingExpiredModal(data);
              }
            }

            if (data != null &&
                isTerminalStatus &&
                status != 'completed' &&
                status != 'cancelled' &&
                status != 'expired') {
              _stopAudioRecording();
              _stopLocationTracking();
              LiveActivityService.endRideActivity();
              BookingStateCache.clear(widget.bookingId);
              if (mounted) {
                setState(() {
                  _polylines.clear();
                });
              }
            }
          }
        });
  }

  /// Auto-start audio recording if user has audio protection enabled
  Future<void> _autoStartAudioIfEnabled() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final audioEnabled = userDoc.data()?['audioProtectionEnabled'] == true;

      if (audioEnabled) {
        final bookingId = _activeBookingId ?? widget.bookingId;
        final started = await AudioRecordingService().startRecording(bookingId);
        if (started && mounted) {
          setState(() => _isAudioRecording = true);
          // Update Firestore flag
          await FirebaseFirestore.instance.collection('users').doc(uid).update({
            'audioRecordingActive': true,
          });
        }
      }
    } catch (e) {}
  }

  /// Stop audio recording and finalize
  Future<void> _stopAudioRecording({bool showModal = false}) async {
    if (!_isAudioRecording) return;
    _isAudioRecording = false;

    // Show modal immediately — don't wait for async operations
    if (showModal && mounted) {
      _showRecordingStoppedModal();
    }

    // Run cleanup in background
    try {
      await AudioRecordingService().stopRecording();
      final bookingId = _activeBookingId ?? widget.bookingId;
      await AudioRecordingService().markRecordingComplete(bookingId);

      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        await FirebaseFirestore.instance.collection('users').doc(uid).update({
          'audioRecordingActive': false,
        });
      }
    } catch (e) {}
  }

  void _showRecordingStoppedModal() {
    String? selectedReason;
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isDismissible: true,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final reasons = [
              {
                'icon': Icons.sentiment_dissatisfied_rounded,
                'label': 'Rude driver',
              },
              {'icon': Icons.warning_amber_rounded, 'label': 'Felt unsafe'},
              {'icon': Icons.speed_rounded, 'label': 'Reckless driving'},
              {'icon': Icons.route_rounded, 'label': 'Wrong route'},
              {'icon': Icons.smoke_free_rounded, 'label': 'Unclean vehicle'},
              {'icon': Icons.more_horiz_rounded, 'label': 'Other'},
            ];

            return Container(
              padding: EdgeInsets.fromLTRB(
                24,
                8,
                24,
                MediaQuery.of(ctx).padding.bottom + 24,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 24),
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  // Header
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 24,
                          color: Color(0xFF43A047),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Recording saved',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1A1A1A),
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Audio is being securely uploaded',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey[500],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // Reason section
                  Text(
                    'What happened?',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey[900],
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Help our safety team review this recording faster',
                    style: TextStyle(fontSize: 12.5, color: Colors.grey[500]),
                  ),
                  const SizedBox(height: 14),

                  // Reason chips grid
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: reasons.map((r) {
                      final isSelected = selectedReason == r['label'];
                      return GestureDetector(
                        onTap: () {
                          setModalState(() {
                            selectedReason = isSelected
                                ? null
                                : r['label'] as String;
                          });
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFF1A1A1A)
                                : Colors.grey[50],
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF1A1A1A)
                                  : Colors.grey[200]!,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                r['icon'] as IconData,
                                size: 16,
                                color: isSelected
                                    ? Colors.white
                                    : Colors.grey[600],
                              ),
                              const SizedBox(width: 6),
                              Text(
                                r['label'] as String,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: isSelected
                                      ? Colors.white
                                      : Colors.grey[700],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 20),

                  // Info card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.grey[50],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey[100]!),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.shield_rounded,
                          size: 16,
                          color: Colors.grey[400],
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Stored securely · Safety team only · Auto-deleted after 30 days',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.grey[500],
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Submit button
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: isSubmitting
                          ? null
                          : () async {
                              setModalState(() => isSubmitting = true);

                              try {
                                if (selectedReason != null) {
                                  final bookingId =
                                      _activeBookingId ?? widget.bookingId;
                                  await FirebaseFirestore.instance
                                      .collection('AudioRecordings')
                                      .doc(bookingId)
                                      .update({
                                        'reason': selectedReason,
                                        'reasonSubmittedAt':
                                            FieldValue.serverTimestamp(),
                                      });
                                }
                              } catch (e) {}

                              if (ctx.mounted) Navigator.pop(ctx);

                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Row(
                                      children: [
                                        const Icon(
                                          Icons.check_circle_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          selectedReason != null
                                              ? 'Report submitted — thank you'
                                              : 'Recording saved',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                    backgroundColor: const Color(0xFF1A1A1A),
                                    behavior: SnackBarBehavior.floating,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    margin: const EdgeInsets.fromLTRB(
                                      16,
                                      0,
                                      16,
                                      16,
                                    ),
                                    duration: const Duration(seconds: 3),
                                  ),
                                );
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1A1A1A),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: isSubmitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              selectedReason != null ? 'Submit' : 'Skip',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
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

  /// Show a local notification when ride status changes
  Future<void> _showRideStatusNotification(
    String newStatus,
    Map<String, dynamic> bookingData,
  ) async {
    String title;
    String body;
    final driverName =
        _riderData?['name'] ?? bookingData['riderName'] ?? 'Your driver';
    final destination = widget.destination;

    switch (newStatus) {
      case 'accepted':
      case 'scheduled_accepted':
        title = '🚗 Driver Found!';
        body =
            '$driverName has accepted your ride and is on the way to pick you up.';
        break;
      case 'arrived':
        title = '📍 Driver Has Arrived!';
        body = '$driverName is waiting at your pickup location.';
        break;
      case 'started':
        title = '📍 Driver Is On The Way!';
        body = '$driverName is heading to your pickup location.';
        break;
      case 'picked_up':
      case 'in_progress':
        title = '🚀 Ride Started!';
        body = 'You\'re on your way to $destination. Enjoy your ride!';
        break;
      case 'completed':
        title = '✅ Ride Completed!';
        body =
            'You\'ve arrived at $destination. Please check your things before leaving the vehicle. Thank you for riding with Xicar!';
        break;
      case 'cancelled':
        title = '❌ Ride Cancelled';
        if (bookingData['cancelledBy'] == 'rider') {
          body =
              '$driverName has cancelled your ride. You can book another ride right away.';
        } else {
          body = 'Your ride has been cancelled.';
        }
        break;
      default:
        return; // Don't show notification for unknown statuses
    }

    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'ride_status',
          'Ride Status Updates',
          channelDescription: 'Real-time updates about your ride status',
          importance: Importance.high,
          priority: Priority.high,
          showWhen: true,
          playSound: true,
          enableVibration: true,
        );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: 'default',
    );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _localNotifications.show(
      newStatus.hashCode, // unique ID per status type
      title,
      body,
      notificationDetails,
      payload: 'ride:${widget.bookingId}',
    );
  }

  // Lightweight status-only update (no re-fetching rider, no re-creating listeners)
  /// Hydrate the screen with the last known booking state from local
  /// storage so re-opening the booking does NOT flash the
  /// "looking for driver" UI while Firestore reconnects.
  ///
  /// IMPORTANT: This is purely additive. We do NOT cancel any listeners and
  /// we do NOT pre-set `_lastFetchedRiderId` — that way the live Firestore
  /// booking listener still runs the full `_fetchRiderDetails` path on
  /// reconnect, which (re)attaches the driver-location listener and resumes
  /// marker + polyline updates exactly like a fresh load.
  Future<void> _restoreCachedBookingState() async {
    final cached = await BookingStateCache.load(widget.bookingId);
    if (cached == null || !mounted) return;
    // If Firestore already advanced us past pending, don't downgrade.
    if (_bookingStatus != 'pending' && !_isSearching) return;

    final cachedStatus = cached['status'] as String?;
    if (cachedStatus == null ||
        cachedStatus == 'pending' ||
        cachedStatus == 'completed' ||
        cachedStatus == 'cancelled') {
      return;
    }

    final cachedRider = cached['riderData'];
    final cachedRiderLoc = cached['riderLocation'];

    setState(() {
      _bookingStatus = cachedStatus;
      _previousBookingStatus = cachedStatus;
      _isSearching = false;
      _bookingFare = (cached['fare'] as num?)?.toDouble() ?? _bookingFare;
      _tipAmount = (cached['tip'] as num?)?.toDouble() ?? _tipAmount;
      _tipPaymentMethod =
          (cached['tipPaymentMethod'] as String?) ?? _tipPaymentMethod;
      _estimatedTimeToPickup =
          (cached['etaPickup'] as String?) ?? _estimatedTimeToPickup;
      _estimatedTimeToDestination =
          (cached['etaDestination'] as String?) ?? _estimatedTimeToDestination;
      if (cachedRider is Map) {
        _riderData = Map<String, dynamic>.from(cachedRider);
        // NOTE: Intentionally do NOT set _lastFetchedRiderId here — we want
        // _fetchRiderDetails to run again on the next Firestore snapshot so
        // the live location listener re-attaches and markers/polylines
        // resume updating.
      }
      if (cachedRiderLoc is Map &&
          cachedRiderLoc['latitude'] is num &&
          cachedRiderLoc['longitude'] is num) {
        _currentRiderLocation = {
          'latitude': (cachedRiderLoc['latitude'] as num).toDouble(),
          'longitude': (cachedRiderLoc['longitude'] as num).toDouble(),
          'heading': (cachedRiderLoc['heading'] as num?)?.toDouble() ?? 0.0,
        };
        _lastKnownPosition = LatLng(
          (cachedRiderLoc['latitude'] as num).toDouble(),
          (cachedRiderLoc['longitude'] as num).toDouble(),
        );
      }
    });
  }

  /// Write the current booking state to local storage.
  /// Cheap: only called on real status changes / driver lookups.
  void _persistBookingState() {
    final riderLoc = _currentRiderLocation == null
        ? null
        : {
            'latitude': _currentRiderLocation!['latitude'],
            'longitude': _currentRiderLocation!['longitude'],
            'heading': _currentRiderLocation!['heading'] ?? 0.0,
          };
    BookingStateCache.save(widget.bookingId, {
      'status': _bookingStatus,
      'fare': _bookingFare,
      'tip': _tipAmount,
      'tipPaymentMethod': _tipPaymentMethod,
      'etaPickup': _estimatedTimeToPickup,
      'etaDestination': _estimatedTimeToDestination,
      'riderData': _riderData,
      'riderLocation': riderLoc,
    });
  }

  /// Throttled wrapper used by the high-frequency driver-location listener
  /// so we only hit SharedPreferences a couple of times per minute.
  DateTime? _lastCachePersistAt;
  void _schedulePersistBookingState() {
    final now = DateTime.now();
    if (_lastCachePersistAt != null &&
        now.difference(_lastCachePersistAt!) < const Duration(seconds: 5)) {
      return;
    }
    _lastCachePersistAt = now;
    _persistBookingState();
  }

  void _updateBookingStatusOnly(
    String newStatus,
    Map<String, dynamic> bookingData,
  ) {
    if (!mounted) return;
    final oldStatus = _bookingStatus;

    setState(() {
      _bookingStatus = newStatus;
      _bookingFare = (bookingData['fare'] ?? 0.0).toDouble();
      _tipAmount = (bookingData['tipAmount'] ?? 0.0).toDouble();
    });
    _persistBookingState();

    // Reset progress baseline when status changes (e.g. heading-to-pickup → in-transit)
    if (oldStatus != newStatus) {
      _initialDriverDistanceToTarget = null;
    }

    // On any status change, reconcile the trip flags so exactly one shows for
    // the new phase (e.g. heading-to-pickup → in-transit drops the pickup flag).
    if (oldStatus != newStatus) {
      setState(() {
        _applyPhaseFlags(_markers);
      });

      if (_isInTransitStatus(newStatus)) {
        final lat =
            _lastKnownPosition?.latitude ??
            _currentRiderLocation?['latitude'] as double?;
        final lng =
            _lastKnownPosition?.longitude ??
            _currentRiderLocation?['longitude'] as double?;
        if (lat != null && lng != null) {
          _drawDriverToDestinationRoute(lat, lng);
        }
      }
    }
  }

  // Fetch rider details from riders collection
  Future<void> _fetchRiderDetails(
    String riderId,
    Map<String, dynamic> bookingData,
  ) async {
    if (LiveActivityService.isTerminalBookingStatus(
      bookingData['status']?.toString(),
    )) {
      await LiveActivityService.endRideActivity();
      return;
    }

    // Guard against concurrent fetches
    if (_isFetchingRiderDetails) return;
    _isFetchingRiderDetails = true;

    try {
      final riderDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(riderId)
          .get();

      if (!riderDoc.exists) {
        return;
      }
      if (LiveActivityService.isTerminalBookingStatus(
        bookingData['status']?.toString(),
      )) {
        await LiveActivityService.endRideActivity();
        return;
      }
      _lastFetchedRiderId = riderId;

      final riderData = riderDoc.data()!;

      // Try multiple possible field names for vehicle
      final vehicleModel =
          riderData['vehicleModel'] ??
          riderData['vehicleType'] ??
          riderData['vehicleBrand'] ??
          riderData['carModel'] ??
          'Not Available';

      // Try multiple possible field names for plate
      final plateNumber =
          riderData['plateNumber'] ??
          riderData['licensePlate'] ??
          riderData['vehiclePlate'] ??
          'N/A';

      // Body number (TNVS/TNC vehicle body number)
      final bodyNumber = riderData['bodyNumber'] ?? riderData['bodyNo'] ?? '';

      // Vehicle color — various field names used across the DB
      final vehicleColor =
          riderData['vehicleColor'] ??
          riderData['color'] ??
          riderData['carColor'] ??
          '';

      if (!mounted) return;

      // Cancel the 5-min no-drivers timer since driver accepted
      _noDriversCheckTimer?.cancel();

      // Stop listening to all riders — we only need the accepted driver now
      _allRidersLocationListener?.cancel();
      _allRidersLocationListener = null;

      // Cancel all searching rider interpolation timers
      for (var timer in _searchingRidersTimers.values) {
        timer?.cancel();
      }
      _searchingRidersTimers.clear();
      _searchingRidersLastPositions.clear();
      _searchingRidersHeadings.clear();
      _allRidersLocations.clear();

      setState(() {
        _isSearching = false;
        _bookingStatus = bookingData['status'] ?? 'pending';
        _bookingFare = (bookingData['fare'] ?? 0.0).toDouble();
        _tipAmount = (bookingData['tipAmount'] ?? 0.0).toDouble();
        _tipPaymentMethod =
            (bookingData['tipPaymentMethod'] as String?) ?? _tipPaymentMethod;

        // Clear all old searching rider markers, keep only pickup/destination/stop markers
        _markers.removeWhere((m) {
          final id = m.markerId.value;
          return id != 'pickup' &&
              id != 'destination' &&
              !id.startsWith('stop_') &&
              id != 'user_location';
        });

        // Debug logging to track fare changes
        if (bookingData['fareBreakdown'] != null) {}

        _riderData = {
          'name': riderData['fullName'] ?? 'Driver',
          'rating': (riderData['rating'] != null && riderData['rating'] > 0)
              ? riderData['rating']
              : 5.0,
          'carModel': vehicleModel,
          'plateNumber': plateNumber,
          'bodyNumber': bodyNumber,
          'color': vehicleColor,
          'vehicleColor': vehicleColor,
          'phone': riderData['phone'] ?? '',
          'phoneNumber': riderData['phone'] ?? '',
          'profileImage': riderData['profileImageUrl'] ?? '',
          'riderId': riderId,
        };
      });

      // Update booking document with rider details
      try {
        await FirebaseFirestore.instance
            .collection('bookings')
            .doc(widget.bookingId)
            .update({
              'riderName': riderData['fullName'] ?? 'Driver',
              'riderRating': riderData['rating'] ?? 5.0,
              'riderCarModel': vehicleModel,
              'riderPlateNumber': plateNumber,
              'riderPhone': riderData['phone'] ?? '',
              'riderProfileImage': riderData['profileImageUrl'] ?? '',
              'riderBodyNumber': bodyNumber,
              'vehicleColor': vehicleColor,
            });
      } catch (e) {}

      // Feed driver info to global tracker (keeps notifications + Live Activity alive globally)
      GlobalTripTracker.instance.updateDriverInfo(
        driverName: _riderData?['name'] ?? 'Driver',
        vehicleInfo:
            '${_riderData?['carModel'] ?? ''} • ${_riderData?['plateNumber'] ?? ''}',
        riderId: riderId,
      );

      if (!LiveActivityService.isTerminalBookingStatus(
        bookingData['status']?.toString(),
      )) {
        // 🔔 Start Live Activity on Lock Screen & Dynamic Island
        LiveActivityService.startRideActivity(
          bookingId: widget.bookingId,
          pickupAddress: widget.pickupLocation,
          destinationAddress: widget.destination,
          driverName: _riderData?['name'] ?? 'Driver',
          vehicleInfo:
              '${_riderData?['carModel'] ?? ''} • ${_riderData?['plateNumber'] ?? ''}',
          status: LiveActivityService.getLiveActivityStatus(
            bookingData['status']?.toString() ?? 'accepted',
          ),
          statusText: LiveActivityService.getStatusText(
            bookingData['status']?.toString() ?? 'accepted',
          ),
        );
      }

      _listenToRiderLocation();
      _updateRiderMarker();

      // Start location tracking when ride is accepted or in progress
      final status = bookingData['status'];
      if (_isHeadingToPickupStatus(status) || _isInTransitStatus(status)) {
        _startLocationTracking();
      }

      _persistBookingState();
    } finally {
      _isFetchingRiderDetails = false;
    }
  }

  void _listenToRiderLocation() {
    if (_riderData == null) {
      debugPrint('[DRVLOC] ❌ _listenToRiderLocation: _riderData is null — listener NOT attached');
      return;
    }

    final riderId = _riderData?['riderId'];
    if (riderId == null) {
      debugPrint('[DRVLOC] ❌ _listenToRiderLocation: riderId is null — listener NOT attached');
      return;
    }

    debugPrint('[DRVLOC] ✅ Attaching location listener to riders/$riderId');
    _riderLocationListener?.cancel();
    // Listen to riders collection instead of riders_location
    _riderLocationListener = FirebaseFirestore.instance.collection('riders').doc(riderId as String).snapshots().listen((
      snapshot,
    ) {
      if (!mounted) {
        debugPrint('[DRVLOC] snapshot fired but widget not mounted — ignoring');
        return;
      }
      if (snapshot.exists) {
        final data = snapshot.data();
        final rawLoc = data == null ? null : data['location'];
        debugPrint('[DRVLOC] 📥 snapshot: location field type=${rawLoc.runtimeType}, '
            'value=${rawLoc is Map ? '{lat:${rawLoc['latitude']}, lng:${rawLoc['longitude']}, hdg:${rawLoc['heading']}}' : rawLoc}, '
            'lastUpdate=${data?['lastLocationUpdate']}');
        final locationData = data == null ? null : _extractRiderLocation(data);
        if (locationData != null) {
          final latitude = locationData['latitude'] as double;
          final longitude = locationData['longitude'] as double;
          debugPrint('[DRVLOC] extracted lat=${latitude.toStringAsFixed(6)}, lng=${longitude.toStringAsFixed(6)}');

          final newPosition = LatLng(latitude, longitude);

          // Update location data (but DON'T update heading here — let interpolation smooth it)
          // Heading is handled inside _updateMarkerPosition via _smoothHeading()
          setState(() {
            _currentRiderLocation = locationData;
          });

          // Persist last-known driver position so a back-nav reopen
          // restores the marker at the same spot instead of resetting.
          _schedulePersistBookingState();

          // Feed location to global tracker for Live Activity updates
          GlobalTripTracker.instance.updateDriverLocation(latitude, longitude);

          // Outlier filter: reject only true GPS spikes — an impossibly large
          // jump in a very short time. The allowed distance GROWS with the time
          // since the last accepted fix, so infrequent driver updates (which can
          // legitimately be hundreds of metres apart) are never rejected. This
          // is self-healing: a stale anchor can no longer freeze the car forever.
          final nowTs = DateTime.now();
          if (_lastConfirmedTarget != null && _lastConfirmedTargetTime != null) {
            final jumpKm = _calculateDistance(
              _lastConfirmedTarget!.latitude,
              _lastConfirmedTarget!.longitude,
              latitude,
              longitude,
            );
            final elapsedSec =
                nowTs.difference(_lastConfirmedTargetTime!).inMilliseconds /
                1000.0;
            // ~120 km/h (0.033 km/s) of travel budget + 0.3 km GPS slack.
            final allowedKm = math.max(0.5, 0.033 * elapsedSec + 0.3);
            if (jumpKm > allowedKm && elapsedSec < 2.0) {
              debugPrint('[DRVLOC] ⛔ REJECTED as GPS spike: jump=${(jumpKm * 1000).toStringAsFixed(0)}m > allowed=${(allowedKm * 1000).toStringAsFixed(0)}m in ${elapsedSec.toStringAsFixed(1)}s');
              return; // momentary GPS spike — ignore this one frame
            }
          }

          // Skip if new target is essentially the same point (< 1.5m) — avoids
          // jitter restarts but is small enough that slow city crawling still
          // animates instead of appearing frozen.
          if (_targetPosition != null) {
            final targetDist = _calculateDistance(
              _targetPosition!.latitude,
              _targetPosition!.longitude,
              latitude,
              longitude,
            );
            if (targetDist < 0.0015) {
              debugPrint('[DRVLOC] ⏸ SKIPPED: only ${(targetDist * 1000).toStringAsFixed(1)}m from last target (< 1.5m)');
              return;
            }
          }

          // Update the car's facing direction from the actual travel between
          // consecutive GPS points (not the tiny 50ms interpolation frames,
          // which are < 3m apart and would always read as "no movement").
          final headingAnchor = _targetPosition ?? _lastKnownPosition;
          if (headingAnchor != null) {
            final segDistKm = _calculateDistance(
              headingAnchor.latitude,
              headingAnchor.longitude,
              latitude,
              longitude,
            );
            if (segDistKm >= 0.003) {
              _lastRiderHeading =
                  _smoothHeading(_bearingBetween(headingAnchor, newPosition));
              debugPrint('[DRVLOC] 🧭 heading=${_lastRiderHeading!.toStringAsFixed(0)}°');
            }
          }

          _lastConfirmedTarget = newPosition;
          _lastConfirmedTargetTime = nowTs;

          // Start smooth interpolation from last position to new position
          if (_lastKnownPosition != null) {
            // 🔥 FIX: Use current interpolated position as start (not _lastKnownPosition
            // which may have been jumped ahead by previous update)
            debugPrint('[DRVLOC] ▶ interpolating from $_lastKnownPosition → $newPosition');
            _startMarkerInterpolation(_lastKnownPosition!, newPosition);
          } else {
            // First position - set it using the same smooth function (no teleporting!)
            debugPrint('[DRVLOC] 🟢 FIRST position — placing marker at $newPosition');
            _updateMarkerPosition(newPosition);
            _lastKnownPosition = newPosition;
            _lastConfirmedTarget = newPosition;
            _lastConfirmedTargetTime = nowTs;

            // First time driver location is received - fetch initial route
            if (_isHeadingToPickupStatus()) {
              _drawDriverToPickupRoute(latitude, longitude);
            } else if (_isInTransitStatus()) {
              _drawDriverToDestinationRoute(latitude, longitude);
            }
          }

          // 🔥 FIX: Do NOT set _lastKnownPosition = newPosition here!
          // The interpolation timer updates _lastKnownPosition on each frame,
          // so it always reflects the marker's ACTUAL visual position.
          // Setting it to the target here would cause the next interpolation
          // to start from the wrong (jumped-ahead) position.

          // Calculate ETA periodically (every 5 seconds to avoid API spam)
          final currentTime = DateTime.now();
          if (_lastEtaUpdate == null ||
              currentTime.difference(_lastEtaUpdate!) >
                  const Duration(seconds: 5)) {
            _lastEtaUpdate = currentTime;
            _calculateEstimatedArrivalTimes();
          }

          // 🔥 FIX: Route redraw now uses interpolated position (via _updateDriverToPickupRouteDynamic
          // / _updateDriverToDestinationRouteDynamic called inside _startMarkerInterpolation).
          // Only fetch a FRESH route from Directions API periodically (every 10 seconds)
          // to handle actual route changes - but use interpolated position, not raw position.
          if (_lastPolylineUpdate == null ||
              currentTime.difference(_lastPolylineUpdate!) >
                  Duration(seconds: 10)) {
            _lastPolylineUpdate = currentTime;
            // Use _lastKnownPosition (interpolated) for smoother route alignment
            final routeLat = _lastKnownPosition?.latitude ?? latitude;
            final routeLng = _lastKnownPosition?.longitude ?? longitude;
            if (_isHeadingToPickupStatus()) {
              _drawDriverToPickupRoute(routeLat, routeLng);
            } else if (_isInTransitStatus()) {
              _drawDriverToDestinationRoute(routeLat, routeLng);
            }
          }
        } else {
          debugPrint('[DRVLOC] ⚠️ _extractRiderLocation returned NULL — driver doc has no readable location. Keys=${data?.keys.toList()}');
        }
      } else {
        debugPrint('[DRVLOC] ⚠️ riders doc does not exist for this rider');
      }
    }, onError: (error) {
      debugPrint('[DRVLOC] ❌ listener error: $error');
    });

    // Start rider location tracking timer - update every 1 second
    _startRiderLocationTracking();
  }

  // Start tracking rider location every 1 second to live_tracking collection
  void _startRiderLocationTracking() {
    _riderLocationTrackingTimer?.cancel();
    _riderLocationTrackingTimer = Timer.periodic(Duration(seconds: 1), (timer) {
      _updateRiderLocationToLiveTracking();
    });
  }

  // Update rider location to live_tracking collection
  Future<void> _updateRiderLocationToLiveTracking() async {
    if (_currentRiderLocation == null) return;

    // Check if user is authenticated
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return;
    }

    try {
      final lat = _currentRiderLocation?['latitude'] as double?;
      final lng = _currentRiderLocation?['longitude'] as double?;

      if (lat == null || lng == null) return;

      // Authenticated silently

      await FirebaseFirestore.instance
          .collection('live_tracking')
          .doc(widget.bookingId)
          .set({
            'riderLatitude': lat,
            'riderLongitude': lng,
            'riderTimestamp': FieldValue.serverTimestamp(),
            'bookingId': widget.bookingId,
            'riderId': _riderData?['riderId'],
            'riderName': _riderData?['name'],
            // Driver details for the shareable live-tracking page.
            'riderRating': _riderData?['rating'],
            'riderCarModel': _riderData?['carModel'],
            'riderPlateNumber': _riderData?['plateNumber'],
            'riderBodyNumber': _riderData?['bodyNumber'],
            'riderColor': _riderData?['vehicleColor'] ?? _riderData?['color'],
            'riderPhoto': _riderData?['profileImage'],
            'status': _bookingStatus,
            'pickupLocation': widget.pickupLocation,
            'pickupLat': widget.pickupLat,
            'pickupLng': widget.pickupLng,
            'destination': widget.destination,
            'destLat': widget.destLat,
            'destLng': widget.destLng,
            'estimatedTimeToPickup': _estimatedTimeToPickup,
            'estimatedTimeToDestination': _estimatedTimeToDestination,
          }, SetOptions(merge: true));

      // Rider location updated to live_tracking silently
    } catch (e) {}
  }

  // Calculate estimated arrival times based on rider's current location
  Future<void> _calculateEstimatedArrivalTimes() async {
    if (_currentRiderLocation == null) return;

    final lat = _currentRiderLocation?['latitude'] as double?;
    final lng = _currentRiderLocation?['longitude'] as double?;

    if (lat == null || lng == null) return;

    try {
      // Calculate ETA to pickup (if not picked up yet)
      if (!_isInTransitStatus()) {
        final url = Uri.parse(
          ApiConfig.getDirectionsUrl(
            origin: '$lat,$lng',
            destination: '${widget.pickupLat},${widget.pickupLng}',
          ),
        );

        final response = await http.get(
          url,
          headers: {'x-api-key': ApiConfig.API_SECRET_KEY},
        );

        if (response.statusCode == 200) {
          final data = json.decode(response.body);

          if (data['success'] == true &&
              data['routes'] != null &&
              data['routes'].isNotEmpty) {
            final duration = data['routes'][0]['duration']['text'];
            if (mounted) {
              setState(() {
                _estimatedTimeToPickup = duration;
              });
              // Keep the global tracker's ETA in sync so its
              // location-driven Live Activity pushes show a real ETA.
              GlobalTripTracker.instance.updateEta(duration);
              // Update Live Activity with new ETA
              if (LiveActivityService.isActive && _riderData != null) {
                LiveActivityService.updateRideActivity(
                  status: LiveActivityService.getLiveActivityStatus(
                    _bookingStatus,
                  ),
                  statusText: LiveActivityService.getStatusText(_bookingStatus),
                  driverName: _riderData?['name'] ?? 'Driver',
                  vehicleInfo:
                      '${_riderData?['carModel'] ?? ''} • ${_riderData?['plateNumber'] ?? ''}',
                  eta: duration,
                  progress: _calculateRideProgress(),
                );
              }
            }
          }
        }
      } else {
        // Already picked up, calculate ETA to destination
        final url = Uri.parse(
          ApiConfig.getDirectionsUrl(
            origin: '$lat,$lng',
            destination: '${widget.destLat},${widget.destLng}',
          ),
        );

        final response = await http.get(
          url,
          headers: {'x-api-key': ApiConfig.API_SECRET_KEY},
        );

        if (response.statusCode == 200) {
          final data = json.decode(response.body);

          if (data['success'] == true &&
              data['routes'] != null &&
              data['routes'].isNotEmpty) {
            final duration = data['routes'][0]['duration']['text'];
            if (mounted) {
              setState(() {
                _estimatedTimeToDestination = duration;
              });
              GlobalTripTracker.instance.updateEta(duration);
              // Update Live Activity with destination ETA
              if (LiveActivityService.isActive && _riderData != null) {
                LiveActivityService.updateRideActivity(
                  status: 'in_transit',
                  statusText: 'On the way to destination',
                  driverName: _riderData?['name'] ?? 'Driver',
                  vehicleInfo:
                      '${_riderData?['carModel'] ?? ''} • ${_riderData?['plateNumber'] ?? ''}',
                  eta: duration,
                  progress: _calculateRideProgress(),
                );
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('❌ ETA calculation error: $e');
    }
  }

  /// Calculate ride progress (0.0 to 1.0) based on driver distance to target
  double _calculateRideProgress() {
    if (_currentRiderLocation == null) return 0.05;

    final driverLat = _currentRiderLocation!['latitude'] as double;
    final driverLng = _currentRiderLocation!['longitude'] as double;

    double targetLat, targetLng;

    if (_isInTransitStatus()) {
      // In transit: measure distance from driver to destination
      targetLat = widget.destLat;
      targetLng = widget.destLng;
    } else {
      // Heading to pickup: measure distance from driver to pickup
      targetLat = widget.pickupLat;
      targetLng = widget.pickupLng;
    }

    final remainDist = _haversineDistance(
      driverLat,
      driverLng,
      targetLat,
      targetLng,
    );

    // Store the first-known distance as our baseline (resets on status change)
    // Only set once — don't let GPS bounce increase it
    _initialDriverDistanceToTarget ??= remainDist;

    if (_initialDriverDistanceToTarget! <= 0.05)
      return 0.95; // Already at target
    if (remainDist < 0.1) return 0.95; // Very close (<100m)

    final progress = 1.0 - (remainDist / _initialDriverDistanceToTarget!);
    return progress.clamp(0.05, 0.95);
  }

  /// Simple haversine distance in km
  double _haversineDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const R = 6371.0; // Earth radius in km
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLon = (lon2 - lon1) * math.pi / 180;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return R * c;
  }

  // Smooth heading to prevent backflips (normalize angle difference)
  double _smoothHeading(double newHeading) {
    if (_lastRiderHeading == null) {
      _lastRiderHeading = newHeading;
      return newHeading;
    }

    // Calculate the shortest angular difference
    double diff = newHeading - _lastRiderHeading!;

    // Normalize to -180 to 180 range
    while (diff > 180) {
      diff -= 360;
    }
    while (diff < -180) {
      diff += 360;
    }

    // If difference is too large (>30 degrees), smooth it
    if (diff.abs() > 30) {
      // Only rotate by 30 degrees max per update to prevent backflips
      final smoothedDiff = diff.sign * 30;
      _lastRiderHeading = (_lastRiderHeading! + smoothedDiff) % 360;
    } else {
      _lastRiderHeading = newHeading;
    }

    return _lastRiderHeading!;
  }

  /// Compute bearing in degrees (0-360) from point A to point B.
  double _bearingBetween(LatLng a, LatLng b) {
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final dLon = (b.longitude - a.longitude) * math.pi / 180;
    final y = math.sin(dLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final brng = math.atan2(y, x) * 180 / math.pi;
    return (brng + 360) % 360;
  }

  /// Derive bearing for the assigned rider marker from its actual movement.
  /// Returns the last stable bearing if the rider hasn't moved enough — keeping the
  /// car icon pointed in its previous direction instead of spinning randomly.
  double _bearingFromMovement(LatLng? from, LatLng to) {
    if (from == null) return _lastRiderHeading ?? 0.0;
    final dist = _calculateDistance(
      from.latitude,
      from.longitude,
      to.latitude,
      to.longitude,
    );
    // Require at least ~3 meters of movement before re-orienting the icon.
    if (dist < 0.003) return _lastRiderHeading ?? 0.0;
    return _smoothHeading(_bearingBetween(from, to));
  }

  Future<void> _updateRiderMarker() async {
    if (_mapController == null ||
        _currentRiderLocation == null ||
        _suvIcon == null) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _updateRiderMarker();
      });
      return;
    }

    if (!mounted) return;

    try {
      // Safely extract latitude and longitude
      final latValue = _currentRiderLocation?['latitude'];
      final lngValue = _currentRiderLocation?['longitude'];

      if (latValue == null || lngValue == null) {
        return;
      }

      final lat = latValue as double;
      final lng = lngValue as double;

      final updatedMarkers = Set<Marker>.from(_markers);

      // CRITICAL FIX: Remove ALL old rider markers (both 'current_rider' and any rider IDs)
      updatedMarkers.removeWhere(
        (m) =>
            m.markerId.value == 'current_rider' ||
            m.markerId.value.startsWith('rider_') ||
            m.markerId.value == _riderData?['riderId'],
      );

      // Add single rider marker
      final newPos = LatLng(lat, lng);
      final existingRider = _markers.where(
        (m) => m.markerId.value == 'current_rider',
      );
      final prevPos = existingRider.isNotEmpty
          ? existingRider.first.position
          : _lastKnownPosition;
      updatedMarkers.add(
        Marker(
          markerId: MarkerId('current_rider'),
          position: newPos,
          icon: _carRotatableIcon,
          rotation: _bearingFromMovement(prevPos, newPos),
          infoWindow: InfoWindow(title: 'Your Rider'),
          anchor: const Offset(0.5, 0.5),
          flat: true,
        ),
      );

      // Draw the live blue route line based on phase.
      if (_isInTransitStatus()) {
        _drawDriverToDestinationRoute(lat, lng);
      } else if (_isHeadingToPickupStatus()) {
        _drawDriverToPickupRoute(lat, lng);
      }

      // Show exactly one trip flag for the current phase (pickup before
      // pickup, destination once moving) — never both at once.
      _applyPhaseFlags(updatedMarkers);

      // Add user location marker (custom icon, no interpolation)
      updatedMarkers.removeWhere((m) => m.markerId.value == 'user_location');
      if (_userPosition != null && _userLocationIcon != null) {
        updatedMarkers.add(
          Marker(
            markerId: MarkerId('user_location'),
            position: _userPosition!,
            icon: _userLocationIcon!,
            anchor: const Offset(0.5, 0.5),
            flat: true,
            infoWindow: InfoWindow(title: 'Your Location'),
          ),
        );
      }

      if (!mounted) return;

      setState(() {
        _markers = updatedMarkers;
      });

      // Don't animate camera on every update - too laggy!
      // Only animate if this is the first marker update or significant movement
      // This prevents constant camera repositioning which causes lag
      /*
      try {
        await _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(lat, lng), 15)
        );
      } catch (e) {
      }
      */
    } catch (e) {}
  }

  // Start smooth interpolation animation between two positions
  void _startMarkerInterpolation(LatLng from, LatLng to) {
    // Calculate distance to see if interpolation is needed
    final distance = _calculateDistance(
      from.latitude,
      from.longitude,
      to.latitude,
      to.longitude,
    );

    debugPrint('[DRVLOC] _startMarkerInterpolation: distance=${(distance * 1000).toStringAsFixed(1)}m');

    // If distance is very small (< 1 meter), just update directly (no need to animate)
    if (distance < 0.001) {
      debugPrint('[DRVLOC] distance < 1m — direct update (no animation)');
      _updateMarkerPosition(to);
      _lastKnownPosition = to;
      return;
    }

    // Cancel any existing interpolation
    _interpolationTimer?.cancel();

    _targetPosition = to;
    _interpolationStartTime = DateTime.now();
    debugPrint('[DRVLOC] 🎞 interpolation timer STARTED (2s, 50ms ticks)');

    // 🔥 FIX: Get the marker's ACTUAL current visual position from the marker set,
    // not _lastKnownPosition which may have drifted. This ensures seamless
    // mid-animation transitions when a new Firestore update arrives.
    LatLng startPosition = from;
    try {
      final existingMarker = _markers.firstWhere(
        (m) => m.markerId.value == 'current_rider',
        orElse: () => Marker(markerId: MarkerId('none')),
      );
      if (existingMarker.markerId.value != 'none') {
        startPosition = existingMarker.position;
      }
    } catch (_) {
      startPosition = from;
    }

    // Start animation timer (updates every 50ms = 20 FPS)
    _interpolationTimer = Timer.periodic(_interpolationFrameRate, (timer) {
      if (!mounted || _interpolationStartTime == null) {
        timer.cancel();
        return;
      }

      try {
        final now = DateTime.now();
        final elapsed = now.difference(_interpolationStartTime!);

        // Calculate progress (0.0 to 1.0)
        double progress =
            elapsed.inMilliseconds / _interpolationDuration.inMilliseconds;

        if (progress >= 1.0) {
          // Reached target, stop interpolation
          progress = 1.0;
          timer.cancel();
          debugPrint('[DRVLOC] ✅ interpolation reached target');
        }

        // Apply ease-out curve for smoother deceleration
        final easedProgress = 1.0 - (1.0 - progress) * (1.0 - progress);

        // Linear interpolation (lerp) between positions with eased progress
        final interpolatedLat =
            startPosition.latitude +
            (to.latitude - startPosition.latitude) * easedProgress;
        final interpolatedLng =
            startPosition.longitude +
            (to.longitude - startPosition.longitude) * easedProgress;

        final newPos = LatLng(interpolatedLat, interpolatedLng);

        // Update marker to interpolated position
        _updateMarkerPosition(newPos);

        // Update blue line every frame — synced with marker movement
        if (_isHeadingToPickupStatus()) {
          _updateDriverToPickupRouteDynamic(interpolatedLat, interpolatedLng);
        } else if (_isInTransitStatus()) {
          _updateDriverToDestinationRouteDynamic(
            interpolatedLat,
            interpolatedLng,
          );
        }

        // Update last known position for smooth transitions
        _lastKnownPosition = newPos;
      } catch (e) {
        timer.cancel();
      }
    });
  }

  // Update marker position without full marker rebuild (performance optimization)
  void _updateMarkerPosition(LatLng position) {
    if (!mounted) return;

    // One top-down car icon, rotated to the latest travel heading (computed
    // once per GPS update from consecutive fixes) so it stays aligned with the
    // road at any angle.
    final double heading = _lastRiderHeading ?? 0.0;

    final updatedMarkers = Set<Marker>.from(_markers);

    // Remove the old rider marker (and any legacy rider-id markers)
    updatedMarkers.removeWhere(
      (m) =>
          m.markerId.value == 'current_rider' ||
          m.markerId.value.startsWith('rider_') ||
          m.markerId.value == _riderData?['riderId'],
    );

    updatedMarkers.add(
      Marker(
        markerId: const MarkerId('current_rider'),
        position: position,
        icon: _carRotatableIcon,
        rotation: heading,
        infoWindow: const InfoWindow(title: 'Your Rider'),
        anchor: const Offset(0.5, 0.5),
        flat: true,
      ),
    );

    // Keep exactly one trip flag for the current phase.
    _applyPhaseFlags(updatedMarkers);

    setState(() {
      _markers = updatedMarkers;
    });

    // Throttled log so we can confirm the marker is actually being moved.
    final nowLog = DateTime.now();
    if (_lastMarkerUpdate == null ||
        nowLog.difference(_lastMarkerUpdate!).inMilliseconds >= 400) {
      _lastMarkerUpdate = nowLog;
      debugPrint('[DRVLOC] 🚗 marker MOVED to ${position.latitude.toStringAsFixed(6)},${position.longitude.toStringAsFixed(6)} (total markers=${updatedMarkers.length})');
    }

    // Keep the moving car comfortably in view so its movement is visible.
    _maybeFollowDriver(position);
  }

  /// Gently pans the camera to keep the driver in view during the ride so the
  /// user can actually see the car move. Throttled, preserves the user's zoom,
  /// and backs off for a few seconds whenever the user pans the map by hand.
  void _maybeFollowDriver(LatLng position) {
    if (_mapController == null || _isSearching) return;
    // Only follow while the driver is actively en route.
    if (!_isHeadingToPickupStatus() && !_isInTransitStatus()) return;
    // Don't fight the user — pause following shortly after a manual pan.
    if (_lastManualPan != null &&
        DateTime.now().difference(_lastManualPan!) < const Duration(seconds: 6)) {
      return;
    }
    // Throttle to avoid spamming the platform channel every frame.
    final now = DateTime.now();
    if (_lastCameraFollow != null &&
        now.difference(_lastCameraFollow!) < const Duration(milliseconds: 1200)) {
      return;
    }
    _lastCameraFollow = now;
    _isProgrammaticCameraMove = true;
    _mapController!
        .animateCamera(CameraUpdate.newLatLng(position))
        .whenComplete(() => _isProgrammaticCameraMove = false);
  }

  /// Rich collapsed summary shown once a driver has accepted the booking.
  /// Surfaces driver, vehicle, status and live ETA at a glance instead of a
  /// bare "Tap to view details" line.
  Widget _buildCollapsedDriverSummary() {
    final driver = _riderData ?? const {};
    final name = (driver['name'] ?? 'Your driver').toString();
    final rating = (driver['rating'] is num)
        ? (driver['rating'] as num).toDouble()
        : 5.0;
    final carModel = (driver['carModel'] ?? '').toString().trim();
    final plate = (driver['plateNumber'] ?? '').toString().trim();
    final color = (driver['vehicleColor'] ?? driver['color'] ?? '')
        .toString()
        .trim();
    final photo = (driver['profileImage'] ?? '').toString().trim();

    final bool inTransit = _isInTransitStatus();
    final bool arrived = _bookingStatus.toLowerCase() == 'arrived';
    final String eta = inTransit
        ? _estimatedTimeToDestination
        : _estimatedTimeToPickup;
    final bool etaReady =
        eta.isNotEmpty && eta != 'Calculating...' && !arrived;
    final String etaLabel = inTransit ? 'Drop-off' : 'Arrives';

    final vehicleParts = [
      color,
      carModel,
    ].where((s) => s.isNotEmpty).join(' ');

    late final String statusText;
    late final IconData statusIcon;
    late final Color statusColor;
    if (arrived) {
      statusText = 'Your driver has arrived';
      statusIcon = Icons.where_to_vote_rounded;
      statusColor = Colors.green[700]!;
    } else if (inTransit) {
      statusText = 'On the way to your destination';
      statusIcon = Icons.navigation_rounded;
      statusColor = ThemeService.c700;
    } else {
      statusText = 'Your driver is on the way';
      statusIcon = Icons.directions_car_rounded;
      statusColor = ThemeService.c700;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Status + chevron hint
          Row(
            children: [
              Icon(statusIcon, size: 16, color: statusColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
              Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 22,
                color: Colors.grey[500],
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Driver + vehicle + ETA
          Row(
            children: [
              // Avatar
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ThemeService.c100,
                  image: photo.isNotEmpty
                      ? DecorationImage(
                          image: NetworkImage(photo),
                          fit: BoxFit.cover,
                        )
                      : null,
                ),
                child: photo.isEmpty
                    ? Icon(Icons.person, color: ThemeService.c600, size: 26)
                    : null,
              ),
              const SizedBox(width: 12),
              // Name, rating, vehicle
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1A1A1A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.star_rounded,
                            size: 15, color: Colors.amber[600]),
                        const SizedBox(width: 2),
                        Text(
                          rating.toStringAsFixed(1),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[700],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (vehicleParts.isNotEmpty)
                          Flexible(
                            child: Text(
                              vehicleParts,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey[600],
                              ),
                            ),
                          ),
                        if (vehicleParts.isNotEmpty && plate.isNotEmpty)
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 6),
                            child: Container(
                              width: 3,
                              height: 3,
                              decoration: BoxDecoration(
                                color: Colors.grey[400],
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        if (plate.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey[100],
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: Colors.grey[300]!),
                            ),
                            child: Text(
                              plate,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                                color: Color(0xFF333333),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // ETA pill
              if (etaReady)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: ThemeService.c50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ThemeService.c200),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        etaLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: ThemeService.c700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        eta,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: ThemeService.c900,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _cancelBooking() async {
    // BLOCK CANCELLATION when user is already picked up and heading to destination
    if (_isInTransitStatus()) {
      showDialog(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Icon(Icons.info_outline, color: ThemeService.c700, size: 28),
                SizedBox(width: 12),
                Text('Cannot Cancel'),
              ],
            ),
            content: Text(
              'You cannot cancel the ride once you\'ve been picked up and the trip is in progress.\n\nPlease contact your driver if you need to change your destination.',
              style: TextStyle(fontSize: 15, color: Colors.grey[700]),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: ThemeService.c600,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text('OK'),
              ),
            ],
          );
        },
      );
      return;
    }

    // Check if rider is found (cancellation fee applies)
    // Admin-controlled global toggle: if `cancellationFeeEnabled` is false
    // in FareSettings/Fare_Settings, treat every cancellation as free —
    // skip the ₱40 fee modal entirely and route through the free-cancel
    // branch ("Why are you cancelling?" with no fee messaging).
    // Fee is ON by default — it only turns off if an admin explicitly sets
    // `cancellationFeeEnabled: false`. (Previously it required an explicit
    // `true`, so an unset flag silently waived every cancellation fee.)
    bool feeEnabled = true;
    try {
      final fareSnap = await FirebaseFirestore.instance
          .collection('FareSettings')
          .doc('Fare_Settings')
          .get();
      final raw = fareSnap.data()?['cancellationFeeEnabled'];
      feeEnabled = raw != false; // null/unset or true → enabled
    } catch (_) {
      // On read failure keep the fee enabled (charge applies once a driver
      // is found); the Cloud Function re-checks the flag server-side anyway.
      feeEnabled = true;
    }

    final hasRider = _riderData != null && feeEnabled;

    if (hasRider) {
      // Show cancellation fee warning WITH OPTIONAL REASON DROPDOWN
      String? cancellationReason;
      final shouldProceed = await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: false,
        barrierLabel: '',
        barrierColor: Colors.black54,
        transitionDuration: Duration(milliseconds: 300),
        transitionBuilder: (context, a1, a2, child) {
          return ScaleTransition(
            scale: CurvedAnimation(parent: a1, curve: Curves.easeOutBack),
            child: FadeTransition(opacity: a1, child: child),
          );
        },
        pageBuilder: (context, a1, a2) {
          return StatefulBuilder(
            builder: (context, setState) {
              return Center(
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    width: MediaQuery.of(context).size.width * 0.88,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 30,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Red gradient header
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.symmetric(vertical: 28),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFFFF5252), Color(0xFFFF1744)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(28),
                              topRight: Radius.circular(28),
                            ),
                          ),
                          child: Column(
                            children: [
                              Container(
                                padding: EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.cancel_rounded,
                                  size: 40,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(height: 14),
                              Text(
                                'Cancel Ride?',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'A cancellation fee will apply',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ),
                            ],
                          ),
                        ),

                        Padding(
                          padding: EdgeInsets.fromLTRB(24, 24, 24, 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Fee card
                              Container(
                                padding: EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: Color(0xFFFFF3E0),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: Color(0xFFFFCC80)),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.orange[700],
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        Icons.receipt_long_rounded,
                                        color: Colors.white,
                                        size: 22,
                                      ),
                                    ),
                                    SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '₱40.00',
                                            style: TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.orange[900],
                                            ),
                                          ),
                                          SizedBox(height: 2),
                                          Text(
                                            '₱30 to Rider · ₱10 Processing',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.orange[700],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              SizedBox(height: 20),

                              // Reason dropdown
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Color(0xFFF5F5F5),
                                  border: Border.all(color: Colors.grey[300]!),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<String>(
                                    isExpanded: true,
                                    hint: Text(
                                      'Reason for cancelling (optional)',
                                      style: TextStyle(
                                        color: Colors.grey[500],
                                        fontSize: 14,
                                      ),
                                    ),
                                    value: cancellationReason,
                                    icon: Icon(
                                      Icons.expand_more_rounded,
                                      color: Colors.grey[600],
                                    ),
                                    items: [
                                      DropdownMenuItem(
                                        value: null,
                                        child: Text(
                                          'Reason for cancelling (optional)',
                                          style: TextStyle(
                                            color: Colors.grey[500],
                                          ),
                                        ),
                                      ),
                                      DropdownMenuItem(
                                        value: 'Driver taking too long',
                                        child: Text('Driver taking too long'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'Changed my mind',
                                        child: Text('Changed my mind'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'Found another ride',
                                        child: Text('Found another ride'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'Emergency',
                                        child: Text('Emergency'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'Driver contacted me',
                                        child: Text('Driver contacted me'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'Other',
                                        child: Text('Other'),
                                      ),
                                    ],
                                    onChanged: (value) {
                                      setState(() {
                                        cancellationReason = value;
                                      });
                                    },
                                  ),
                                ),
                              ),

                              SizedBox(height: 24),

                              // Buttons
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () =>
                                          Navigator.pop(context, false),
                                      style: OutlinedButton.styleFrom(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 15,
                                        ),
                                        side: BorderSide(
                                          color: Colors.grey[300]!,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        foregroundColor: Colors.grey[700],
                                      ),
                                      child: Text(
                                        'Keep Ride',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed: () =>
                                          Navigator.pop(context, true),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Color(0xFFFF1744),
                                        foregroundColor: Colors.white,
                                        padding: EdgeInsets.symmetric(
                                          vertical: 15,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        elevation: 0,
                                      ),
                                      child: Text(
                                        'Cancel Ride',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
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
                    ),
                  ),
                ),
              );
            },
          );
        },
      );

      if (shouldProceed != true) return;

      // Show payment method selection
      final paymentMethod = await showGeneralDialog<String>(
        context: context,
        barrierDismissible: false,
        barrierLabel: '',
        barrierColor: Colors.black54,
        transitionDuration: Duration(milliseconds: 250),
        transitionBuilder: (context, a1, a2, child) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: Offset(0, 0.15),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: a1, curve: Curves.easeOutCubic)),
            child: FadeTransition(opacity: a1, child: child),
          );
        },
        pageBuilder: (context, a1, a2) {
          return Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: MediaQuery.of(context).size.width * 0.88,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 30,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Color(0xFFFFF3E0),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.account_balance_wallet_rounded,
                          size: 32,
                          color: Colors.orange[700],
                        ),
                      ),
                      SizedBox(height: 16),
                      Text(
                        'Payment Method',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Colors.grey[900],
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'The ₱40 fee will be deducted from your wallet.',
                        style: TextStyle(
                          color: Colors.grey[600],
                          fontSize: 14,
                          height: 1.4,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Negative balance will be settled on your next trip.',
                        style: TextStyle(color: Colors.grey[400], fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 24),

                      // Pay Later Option
                      InkWell(
                        onTap: () => Navigator.pop(context, 'online'),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Color(0xFFF5F5F5),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.grey[200]!),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Color(0xFFFF9800),
                                      Color(0xFFFFA726),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.account_balance_wallet_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                              SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Deduct from Wallet',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.grey[900],
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Instant deduction of ₱40.00',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.grey[500],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios_rounded,
                                color: Colors.grey[400],
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ),

                      SizedBox(height: 20),

                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.grey[600],
                        ),
                        child: Text(
                          'Go Back',
                          style: TextStyle(fontWeight: FontWeight.w600),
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

      if (paymentMethod == null) return;

      // Process cancellation with payment (include reason if provided)
      await _processCancellationWithFee(
        paymentMethod,
        cancellationReason: cancellationReason,
      );
    } else {
      // No rider found yet - free cancellation, but ask for reason first
      String? selectedReason;
      selectedReason = await showGeneralDialog<String>(
        context: context,
        barrierDismissible: false,
        barrierLabel: '',
        barrierColor: Colors.black54,
        transitionDuration: Duration(milliseconds: 300),
        transitionBuilder: (context, a1, a2, child) {
          return ScaleTransition(
            scale: CurvedAnimation(parent: a1, curve: Curves.easeOutBack),
            child: FadeTransition(opacity: a1, child: child),
          );
        },
        pageBuilder: (context, a1, a2) {
          String? tempReason;
          return StatefulBuilder(
            builder: (context, setState) {
              final reasons = [
                {'text': 'Changed my mind', 'icon': Icons.psychology_rounded},
                {
                  'text': 'Waiting too long for a driver',
                  'icon': Icons.hourglass_top_rounded,
                },
                {
                  'text': 'Found another ride',
                  'icon': Icons.local_taxi_rounded,
                },
                {'text': 'Other', 'icon': Icons.more_horiz_rounded},
              ];
              return Center(
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    width: MediaQuery.of(context).size.width * 0.88,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 30,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Header
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.symmetric(vertical: 24),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFFFF9800), Color(0xFFFFA726)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(28),
                              topRight: Radius.circular(28),
                            ),
                          ),
                          child: Column(
                            children: [
                              Container(
                                padding: EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.help_outline_rounded,
                                  size: 36,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(height: 12),
                              Text(
                                'Why are you cancelling?',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'No cancellation fee will be charged',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ),
                            ],
                          ),
                        ),

                        Padding(
                          padding: EdgeInsets.fromLTRB(20, 20, 20, 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ...reasons.map(
                                (reason) => Padding(
                                  padding: EdgeInsets.only(bottom: 8),
                                  child: InkWell(
                                    onTap: () => setState(
                                      () =>
                                          tempReason = reason['text'] as String,
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                    child: Container(
                                      width: double.infinity,
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 14,
                                      ),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: tempReason == reason['text']
                                              ? ThemeService.c600
                                              : Colors.grey[200]!,
                                          width: tempReason == reason['text']
                                              ? 2
                                              : 1,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        color: tempReason == reason['text']
                                            ? ThemeService.c600.withValues(
                                                alpha: 0.06,
                                              )
                                            : Color(0xFFFAFAFA),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            reason['icon'] as IconData,
                                            size: 20,
                                            color: tempReason == reason['text']
                                                ? ThemeService.c700
                                                : Colors.grey[400],
                                          ),
                                          SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              reason['text'] as String,
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight:
                                                    tempReason == reason['text']
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                color:
                                                    tempReason == reason['text']
                                                    ? ThemeService.c700
                                                    : Colors.grey[700],
                                              ),
                                            ),
                                          ),
                                          if (tempReason == reason['text'])
                                            Icon(
                                              Icons.check_circle_rounded,
                                              color: ThemeService.c600,
                                              size: 20,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () =>
                                          Navigator.pop(context, null),
                                      style: OutlinedButton.styleFrom(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 15,
                                        ),
                                        side: BorderSide(
                                          color: Colors.grey[300]!,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        foregroundColor: Colors.grey[700],
                                      ),
                                      child: Text(
                                        'Go Back',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed: tempReason != null
                                          ? () => Navigator.pop(
                                              context,
                                              tempReason,
                                            )
                                          : null,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Color(0xFFFF1744),
                                        foregroundColor: Colors.white,
                                        disabledBackgroundColor:
                                            Colors.grey[200],
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        padding: EdgeInsets.symmetric(
                                          vertical: 15,
                                        ),
                                        elevation: 0,
                                      ),
                                      child: Text(
                                        'Cancel Ride',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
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
                    ),
                  ),
                ),
              );
            },
          );
        },
      );

      if (selectedReason == null) return; // User pressed "Go Back"

      await _processCancellationFree(reason: selectedReason);
    }
  }

  Future<void> _processCancellationWithFee(
    String paymentMethod, {
    String? cancellationReason,
  }) async {
    try {
      // Mark as shown BEFORE cancelling so the Firestore listener
      // doesn't pop up the "driver cancelled" modal at the same time
      _hasShownCancelledModal = true;

      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;

      // Show loading with Lottie animation
      showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withOpacity(0.5),
        builder: (context) => BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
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
                  'Processing cancellation...',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      try {
        // End Live Activity on cancellation
        LiveActivityService.endRideActivity();
        final functions = FirebaseFunctions.instanceFor(
          region: 'asia-southeast1',
        );
        final result = await functions
            .httpsCallable('processCancellationFee')
            .call({
              'bookingId': widget.bookingId,
              'paymentMethod': paymentMethod == 'cash' ? 'cash' : 'pending',
              'cancellationReason': cancellationReason ?? '',
            });

        final data = result.data as Map<String, dynamic>;

        // Process FULL fare refund for online payments (separate from ₱40 fee)
        String refundMsg = '';
        if (data['alreadyProcessed'] != true) {
          final bookingDoc = await FirebaseFirestore.instance
              .collection('bookings')
              .doc(widget.bookingId)
              .get();

          if (bookingDoc.exists) {
            final bookingData = bookingDoc.data()!;
            final isPaid = bookingData['isPaid'] ?? false;
            final fare = (bookingData['fare'] ?? 0.0).toDouble();
            final bookingPayMethod = bookingData['paymentMethod'] ?? 'cash';
            final userId = bookingData['userId'] as String?;

            if (isPaid && fare > 0 && userId != null) {
              // Auto-refund via the payment gateway. This covers ALL one-time
              // Maya Checkout rides (maya/gcash/card/qrph — every one stores a
              // mayaPaymentId) and the native-Maya linked methods (`maya_card_*`
              // / `maya_linked_*`). processAutoRefund routes native-Maya
              // bookings to /api/maya/refund/void and everything else to
              // /api/payments/refunds/auto.
              final pmLower = bookingPayMethod.toString().toLowerCase();
              final gatewayMethods = [
                'gcash', 'maya', 'paymaya', 'qrph',
                'card', 'credit_card', 'debit_card',
              ];
              final needsGatewayRefund =
                  gatewayMethods.contains(pmLower) ||
                  pmLower.startsWith('card_') ||
                  pmLower.startsWith('maya_card_') ||
                  pmLower.startsWith('maya_linked_') ||
                  pmLower.startsWith('linked_');

              if (needsGatewayRefund) {
                try {
                  final bookingService = BookingService();
                  final refundResult = await bookingService.processAutoRefund(
                    widget.bookingId,
                    cancellationReason ?? 'User cancelled after driver found',
                  );
                  if (refundResult['refunded'] == true) {
                    refundMsg =
                        '₱${fare.toStringAsFixed(2)} refunded to your ${bookingPayMethod.toUpperCase()} account.';
                  } else {
                    refundMsg =
                        '₱${fare.toStringAsFixed(2)} refund is being processed and will be returned within 1-3 business days.';
                  }
                } catch (_) {
                  refundMsg =
                      '₱${fare.toStringAsFixed(2)} refund is being processed.';
                }
              } else if (bookingPayMethod == 'online' ||
                  bookingPayMethod == 'wallet') {
                // Refund to XICAR wallet balance
                // 🔥 Also restore giftBalance "lock" so refunded gift
                // credit cannot be withdrawn as cash — but only ONCE per
                // booking (a duplicate refund must not inflate giftBalance
                // beyond walletBalance and block real withdrawals).
                final giftConsumed =
                    ((bookingData['giftConsumed'] as num?)?.toDouble()) ?? 0.0;
                final giftAlreadyRefunded =
                    bookingData['giftRefunded'] == true;
                final refundUpdates = <String, dynamic>{
                  'walletBalance': FieldValue.increment(fare),
                };
                if (giftConsumed > 0 && !giftAlreadyRefunded) {
                  refundUpdates['giftBalance'] = FieldValue.increment(
                    giftConsumed,
                  );
                }
                await FirebaseFirestore.instance
                    .collection('users')
                    .doc(userId)
                    .update(refundUpdates);
                if (giftConsumed > 0 && !giftAlreadyRefunded) {
                  await FirebaseFirestore.instance
                      .collection('bookings')
                      .doc(widget.bookingId)
                      .update({'giftRefunded': true});
                }

                await FirebaseFirestore.instance
                    .collection('users')
                    .doc(userId)
                    .collection('transactions')
                    .add({
                      'type': 'refund',
                      'amount': fare,
                      'description':
                          'Refund for cancelled ride - ${bookingData['pickupLocation'] ?? 'pickup'} to ${bookingData['destination'] ?? 'destination'}',
                      'paymentMethod': bookingPayMethod,
                      'timestamp': FieldValue.serverTimestamp(),
                      'bookingId': widget.bookingId,
                      'status': 'completed',
                      'refundReason': 'User cancelled after driver found',
                      if (giftConsumed > 0) 'giftRefunded': giftConsumed,
                    });

                refundMsg =
                    '₱${fare.toStringAsFixed(2)} refunded to your XICAR wallet.';
              }

              // Refund rebate points if used
              final pointsRedeemed =
                  (bookingData['pointsRedeemed'] as num?)?.toDouble() ?? 0.0;
              if (pointsRedeemed > 0) {
                try {
                  await RebatePointsService().refundPoints(
                    userId: userId,
                    pointsToRefund: pointsRedeemed,
                    bookingId: widget.bookingId,
                  );
                  await FirebaseFirestore.instance
                      .collection('bookings')
                      .doc(widget.bookingId)
                      .update({'pointsRefunded': true});
                } catch (_) {}
              }

              // Revert voucher usage
              final voucherIds =
                  (bookingData['voucherIds'] as List<dynamic>?)
                      ?.cast<String>() ??
                  [];
              if (voucherIds.isNotEmpty) {
                final voucherService = VoucherService();
                for (final vid in voucherIds) {
                  try {
                    await voucherService.revertVoucherUsage(vid);
                  } catch (_) {}
                }
                await FirebaseFirestore.instance
                    .collection('bookings')
                    .doc(widget.bookingId)
                    .update({'vouchersReverted': true});
              }

              // Refund referral wallet if used
              final referralDiscount =
                  (bookingData['referralWalletDiscount'] as num?)?.toDouble() ??
                  0.0;
              if (referralDiscount > 0) {
                try {
                  final walletService = ReferralWalletService();
                  await walletService.refundWallet(
                    userId: userId,
                    amountToRefund: referralDiscount,
                    bookingId: widget.bookingId,
                  );
                } catch (_) {}
              }
            }
          }
        }

        if (mounted) Navigator.pop(context); // Close loading

        if (data['alreadyProcessed'] == true) {
          _showCancellationSuccess('Cancellation already processed.');
        } else if (data['feeWaived'] == true) {
          _showCancellationSuccess(
            refundMsg.isNotEmpty
                ? '$refundMsg\n\nNo cancellation fee was charged.'
                : 'Your booking has been cancelled. No cancellation fee was charged.',
          );
        } else if (paymentMethod == 'cash') {
          final msg =
              'Cash payment of ₱40 to be paid to the rider upon meeting.';
          _showCancellationSuccess(
            refundMsg.isNotEmpty ? '$refundMsg\n\n$msg' : msg,
          );
        } else {
          final msg =
              '₱40 cancellation fee added. You can pay it from your wallet in the Wallet tab.';
          _showCancellationSuccess(
            refundMsg.isNotEmpty ? '$refundMsg\n\n$msg' : msg,
          );
        }
      } catch (error) {
        if (mounted) Navigator.pop(context); // Close loading
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error processing cancellation: $error')),
        );
        return;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to process cancellation. Please try again.'),
          ),
        );
      }
    }
  }

  Future<void> _processCancellationFree({String? reason}) async {
    try {
      // Mark as shown BEFORE cancelling so the Firestore listener
      // doesn't pop up the "driver cancelled" modal at the same time
      _hasShownCancelledModal = true;

      // End Live Activity on cancellation
      LiveActivityService.endRideActivity();

      // Show loading with Lottie animation
      showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withOpacity(0.5),
        builder: (context) => BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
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
                  'Processing cancellation...',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Get booking data to check if it was paid online/wallet
      final bookingDoc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .get();

      if (!bookingDoc.exists) {
        throw Exception('Booking not found');
      }

      final bookingData = bookingDoc.data()!;
      final isPaid = bookingData['isPaid'] ?? false;
      final fare = (bookingData['fare'] ?? 0.0).toDouble();
      final paymentMethod = bookingData['paymentMethod'] ?? 'cash';
      final userId = bookingData['userId'];

      // Use BookingService to cancel booking (handles e-wallet refunds automatically)
      final bookingService = BookingService();
      final result = await bookingService.cancelBooking(
        widget.bookingId,
        reason ?? 'Cancelled before driver found',
      );

      // Check if automatic refund was processed (for GCash/Maya/QRPH)
      final wasRefunded = result['refunded'] ?? false;
      final refundMessage = result['refundMessage'] as String?;

      // Determine success message
      String successMessage = 'Your ride has been cancelled.';

      // If booking was paid but NOT with e-wallet (or e-wallet refund failed), refund to wallet
      if (isPaid && !wasRefunded && userId != null && fare > 0) {
        // Only refund to wallet if payment method was 'online', 'wallet', 'qrph', or card
        // E-wallet payments (gcash, maya) should be refunded through Xendit
        if (paymentMethod == 'online' ||
            paymentMethod == 'wallet' ||
            paymentMethod == 'qrph' ||
            paymentMethod.startsWith('card_')) {
          // 🔥 Restore giftBalance "lock" so refunded gift credit cannot be
          // withdrawn as cash. Persisted at payment time on the booking doc.
          final giftConsumed =
              ((bookingData['giftConsumed'] as num?)?.toDouble()) ?? 0.0;
          // Refund fare to wallet balance
          final refundUpdates = <String, dynamic>{
            'walletBalance': FieldValue.increment(fare),
          };
          if (giftConsumed > 0) {
            refundUpdates['giftBalance'] = FieldValue.increment(giftConsumed);
          }
          await FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .update(refundUpdates);

          // Record refund transaction
          await FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .collection('transactions')
              .add({
                'type': 'refund',
                'amount': fare,
                'description':
                    'Refund for cancelled ride from ${bookingData['pickupLocation'] ?? 'pickup'} to ${bookingData['destination'] ?? 'destination'}',
                'paymentMethod': paymentMethod,
                'timestamp': FieldValue.serverTimestamp(),
                'bookingId': widget.bookingId,
                'status': 'completed',
                'refundReason': 'Ride cancelled before driver found',
                if (giftConsumed > 0) 'giftRefunded': giftConsumed,
              });

          successMessage =
              'Your ride has been cancelled. ₱${fare.toStringAsFixed(2)} has been refunded to your XICAR wallet.';
        }
      } else if (wasRefunded && refundMessage != null) {
        successMessage = 'Your ride has been cancelled. $refundMessage';
      } else if (isPaid &&
          !wasRefunded &&
          (paymentMethod == 'gcash' ||
              paymentMethod == 'maya' ||
              paymentMethod == 'paymaya')) {
        successMessage =
            'Your ride has been cancelled. Refund is being processed and will be returned to your e-wallet within 1-3 business days.';
      } else if (!isPaid) {
        successMessage = 'Your ride has been cancelled. No fee charged.';
      }

      // Refund referral wallet discount if used
      final referralDiscount =
          (bookingData['referralWalletDiscount'] as num?)?.toDouble() ?? 0.0;
      if (referralDiscount > 0 && userId != null) {
        try {
          final walletService = ReferralWalletService();
          await walletService.refundWallet(
            userId: userId,
            amountToRefund: referralDiscount,
            bookingId: widget.bookingId,
          );
        } catch (_) {}
      }

      // Close loading dialog and show success
      if (mounted) Navigator.pop(context);
      _showCancellationSuccess(successMessage);
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Close loading dialog
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to cancel ride. Please try again.')),
        );
      }
    }
  }

  void _showCancellationSuccess(String message) {
    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_circle, size: 80, color: Colors.green),
                SizedBox(height: 20),
                Text(
                  'Cancellation Confirmed',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 12),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey[600], fontSize: 15),
                ),
                SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context); // Close success dialog
                    _exitBookingFlowToHome();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    padding: EdgeInsets.symmetric(horizontal: 40, vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text('OK', style: TextStyle(fontSize: 16)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Send e-receipt email via XICAR Email Backend (Hostinger)
  Future<void> _sendEReceipt(
    Map<String, dynamic>? bookingData,
    dynamic fare,
    Timestamp? completedAt,
  ) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.email == null || user.email!.isEmpty) {
        return;
      }

      // Get user display name from Firestore
      String riderName = user.displayName ?? 'Rider';
      try {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        if (userDoc.exists) {
          riderName =
              userDoc.data()?['fullName'] ??
              userDoc.data()?['name'] ??
              riderName;
        }
      } catch (_) {}

      final completedTime = completedAt != null
          ? '${completedAt.toDate().year}-${completedAt.toDate().month.toString().padLeft(2, '0')}-${completedAt.toDate().day.toString().padLeft(2, '0')} ${completedAt.toDate().hour.toString().padLeft(2, '0')}:${completedAt.toDate().minute.toString().padLeft(2, '0')}'
          : DateTime.now().toString().substring(0, 16);

      final tipAmount = (bookingData?['tipAmount'] ?? 0.0).toDouble();
      final fareAmount = (fare ?? 0.0).toDouble();
      final totalAmount = fareAmount + tipAmount;

      // Get distance and duration from fare breakdown if available
      final fareBreakdown =
          bookingData?['fareBreakdown'] as Map<String, dynamic>?;
      final distanceKm =
          fareBreakdown?['distanceKm'] ?? bookingData?['distanceKm'] ?? 0.0;
      final durationMin =
          fareBreakdown?['estimatedTimeMinutes'] ??
          bookingData?['estimatedTimeMinutes'] ??
          bookingData?['durationMin'] ??
          0;

      // Get fare breakdown details for detailed receipt
      final baseFare = fareBreakdown?['baseFare'] ?? 0.0;
      final distanceCharge = fareBreakdown?['distanceCharge'] ?? 0.0;
      final timeCharge = fareBreakdown?['timeCharge'] ?? 0.0;
      final commissionFee =
          fareBreakdown?['userBookingFee'] ??
          fareBreakdown?['bookingFee'] ??
          0.0;
      final tollFee = fareBreakdown?['tollFee'] ?? 0.0;

      final paymentMethod = bookingData?['paymentMethod'] ?? 'cash';
      // Format payment method for display
      String paymentDisplay;
      switch (paymentMethod.toString().toLowerCase()) {
        case 'gcash':
          paymentDisplay = 'GCash';
          break;
        case 'maya':
        case 'paymaya':
          paymentDisplay = 'Maya';
          break;
        case 'wallet':
          paymentDisplay = 'Wallet';
          break;
        case 'online':
          paymentDisplay = 'Online Payment';
          break;
        default:
          if (paymentMethod.toString().startsWith('card_')) {
            paymentDisplay = 'Card';
          } else {
            paymentDisplay = 'Cash';
          }
      }

      final body = {
        'to': user.email,
        'riderName': riderName,
        'bookingId': widget.bookingId,
        'pickupLocation': widget.pickupLocation,
        'destination': widget.destination,
        'driverName': _riderData?['name'] ?? bookingData?['riderName'] ?? 'N/A',
        'vehicleModel':
            _riderData?['carModel'] ?? bookingData?['riderCarModel'] ?? 'N/A',
        'plateNumber':
            _riderData?['plateNumber'] ??
            bookingData?['riderPlateNumber'] ??
            'N/A',
        'bodyNumber':
            _riderData?['bodyNumber'] ?? bookingData?['riderBodyNumber'] ?? '',
        'fare': fareAmount,
        'tip': tipAmount,
        'totalAmount': totalAmount,
        'paymentMethod': paymentDisplay,
        'completedAt': completedTime,
        'distance': '${(distanceKm as num).toStringAsFixed(1)} km',
        'duration': '${(durationMin as num).round()} min',
        // Fare breakdown details
        'baseFare': (baseFare as num).toDouble(),
        'distanceCharge': (distanceCharge as num).toDouble(),
        'timeCharge': (timeCharge as num).toDouble(),
        'commissionFee': (commissionFee as num).toDouble(),
        'tollFee': (tollFee as num).toDouble(),
      };

      final response = await http.post(
        Uri.parse('${ApiConfig.EMAIL_BACKEND_URL}/api/send-receipt.php'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': ApiConfig.getEmailApiKey(),
        },
        body: jsonEncode(body),
      );

      if (response.statusCode == 200) {
      } else {}
    } catch (e) {}
  }

  void _playDriverArrivedAlert() {
    // Vibration pattern: 5 heavy pulses with escalating rhythm
    const pulses = [0, 180, 360, 520, 660];
    for (final delay in pulses) {
      Future.delayed(Duration(milliseconds: delay), () {
        if (mounted) HapticFeedback.heavyImpact();
      });
    }
    // Play custom engine/horn sound
    SystemSound.play(SystemSoundType.alert);
    Future.delayed(
      const Duration(milliseconds: 400),
      () => SystemSound.play(SystemSoundType.alert),
    );
    Future.delayed(
      const Duration(milliseconds: 750),
      () => SystemSound.play(SystemSoundType.alert),
    );
  }

  void _showDriverArrivedModal(Map<String, dynamic> bookingData) {
    final driverName =
        _riderData?['name'] ?? bookingData['riderName'] ?? 'Your driver';
    final vehicleModel =
        _riderData?['vehicleModel'] ?? bookingData['vehicleModel'] ?? '';
    final plateNumber =
        _riderData?['plateNumber'] ?? bookingData['plateNumber'] ?? '';
    final profileUrl =
        _riderData?['profileImageUrl'] ??
        bookingData['riderProfileImage'] ??
        '';

    // Trigger repeated vibration
    Future.delayed(
      const Duration(milliseconds: 300),
      () => HapticFeedback.heavyImpact(),
    );
    Future.delayed(
      const Duration(milliseconds: 600),
      () => HapticFeedback.heavyImpact(),
    );

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'DriverArrived',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (context, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (context, anim1, anim2, child) {
        final curvedAnim = CurvedAnimation(
          parent: anim1,
          curve: Curves.easeOutCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.3),
            end: Offset.zero,
          ).animate(curvedAnim),
          child: FadeTransition(
            opacity: curvedAnim,
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.85,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.15),
                        blurRadius: 30,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header with gradient
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF2196F3), Color(0xFF1565C0)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(24),
                            topRight: Radius.circular(24),
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.2),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.location_on,
                                color: Colors.white,
                                size: 40,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Driver Has Arrived!',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Meet your driver at the pickup point',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.9),
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Driver info
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 28,
                                  backgroundColor: Colors.grey[200],
                                  backgroundImage: profileUrl.isNotEmpty
                                      ? NetworkImage(profileUrl)
                                      : null,
                                  onBackgroundImageError: profileUrl.isNotEmpty
                                      ? (_, __) {}
                                      : null,
                                  child: profileUrl.isEmpty
                                      ? const Icon(
                                          Icons.person,
                                          size: 30,
                                          color: Colors.grey,
                                        )
                                      : null,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        driverName,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (vehicleModel.isNotEmpty ||
                                          plateNumber.isNotEmpty)
                                        Text(
                                          [vehicleModel, plateNumber]
                                              .where((e) => e.isNotEmpty)
                                              .join(' • '),
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            // Tip banner
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF8E1),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFFFE082),
                                ),
                              ),
                              child: const Row(
                                children: [
                                  Icon(
                                    Icons.directions_walk,
                                    color: Color(0xFFF9A825),
                                    size: 22,
                                  ),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Please head to the pickup point now. Your driver is waiting.',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Color(0xFF5D4037),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            // Timer warning
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEBEE),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFEF9A9A),
                                ),
                              ),
                              child: const Row(
                                children: [
                                  Icon(
                                    Icons.timer,
                                    color: Color(0xFFE53935),
                                    size: 22,
                                  ),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'You have 5 minutes to meet your driver. The driver may cancel if you don\'t arrive in time.',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Color(0xFFC62828),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),
                            // OK button
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                onPressed: () => Navigator.of(context).pop(),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF2196F3),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  elevation: 0,
                                ),
                                child: const Text(
                                  'GOT IT',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1,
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
          ),
        );
      },
    );
  }

  void _showDriverCancelledModal(Map<String, dynamic> bookingData) {
    final driverName =
        _riderData?['name'] ?? bookingData['riderName'] ?? 'Your driver';
    final reason = bookingData['cancellationReason'] ?? 'No reason provided';

    // Vibration feedback
    Future.delayed(
      const Duration(milliseconds: 300),
      () => HapticFeedback.heavyImpact(),
    );
    Future.delayed(
      const Duration(milliseconds: 600),
      () => HapticFeedback.heavyImpact(),
    );

    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'DriverCancelled',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (context, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (context, anim1, anim2, child) {
        final curvedAnim = CurvedAnimation(
          parent: anim1,
          curve: Curves.easeOutCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.3),
            end: Offset.zero,
          ).animate(curvedAnim),
          child: FadeTransition(
            opacity: curvedAnim,
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.85,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.15),
                        blurRadius: 30,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Red header
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFFEF5350), Color(0xFFC62828)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(24),
                            topRight: Radius.circular(24),
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.2),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.cancel_rounded,
                                color: Colors.white,
                                size: 40,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Ride Cancelled',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'by $driverName',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.9),
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Body
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                        child: Column(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.red.withOpacity(0.05),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.red.withOpacity(0.15),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.info_outline,
                                    color: Colors.red[300],
                                    size: 28,
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Your driver has cancelled this ride.',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF333333),
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Reason: $reason',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.grey[600],
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'You can book another ride right away. No cancellation fee has been charged to you.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.grey[500],
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),
                            // OK Button
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton(
                                onPressed: () {
                                  Navigator.of(context).pop(); // Dismiss modal
                                  _exitBookingFlowToHome();
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFEF5350),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: const Text(
                                  'OK',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1,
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
          ),
        );
      },
    );
  }

  void _showBookingExpiredModal(Map<String, dynamic> bookingData) {
    if (!mounted) return;
    final reason = (bookingData['expirationReason'] ??
            'No driver accepted within 30 minutes.')
        .toString();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.timer_off_rounded, size: 72, color: Colors.orange),
                const SizedBox(height: 16),
                const Text(
                  'Booking Expired',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Text(
                  reason,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey[600], fontSize: 15),
                ),
                const SizedBox(height: 8),
                Text(
                  'Please book again when you are ready.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey[500], fontSize: 13),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      _exitBookingFlowToHome();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'OK',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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

  void _showCompletedDialog() async {
    // Fetch the latest booking data for sharing
    final bookingDoc = await FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .get();

    final bookingData = bookingDoc.data();
    final fare = bookingData?['fare'] ?? 0.0;
    final completedAt = bookingData?['completedAt'] as Timestamp?;

    // Send e-receipt email in the background
    _sendEReceipt(bookingData, fare, completedAt);

    // 🎯 REBATE POINTS — awarded server-side by completeTrip Cloud Function
    double pointsEarned = 0;
    double distanceKm = 0;
    try {
      final fareBreakdown =
          bookingData?['fareBreakdown'] as Map<String, dynamic>?;
      distanceKm =
          (fareBreakdown?['distanceKm'] ??
                  bookingData?['distance'] ??
                  bookingData?['distanceKm'] ??
                  0.0)
              .toDouble();

      if (bookingData?['pointsAwarded'] == true) {
        pointsEarned = (bookingData?['pointsEarnedAmount'] ?? 0.0).toDouble();
      } else if (distanceKm > 0) {
        pointsEarned = (distanceKm * 1.0).floorToDouble();
      }
    } catch (e) {}

    // Auto-navigate home after 10 s so the user is never stuck on the dialog
    // even if they don't tap Done.
    Future.delayed(const Duration(seconds: 10), () {
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
    });

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Ride Completed',
      barrierColor: Colors.black54,
      transitionDuration: Duration(milliseconds: 400),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curvedAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: Offset(0, 0.15),
            end: Offset.zero,
          ).animate(curvedAnimation),
          child: FadeTransition(opacity: curvedAnimation, child: child),
        );
      },
      pageBuilder: (context, animation, secondaryAnimation) => StatefulBuilder(
        builder: (context, setDialogState) => Center(
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Scrollable content
                  Flexible(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.zero,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // ── Hero Header ──
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.fromLTRB(24, 32, 24, 24),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF2196F3), Color(0xFF1565C0)],
                              ),
                              borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(24),
                                topRight: Radius.circular(24),
                              ),
                            ),
                            child: Column(
                              children: [
                                Container(
                                  padding: EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.2),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.check_rounded,
                                    size: 44,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(height: 16),
                                Text(
                                  'Ride Completed!',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                SizedBox(height: 6),
                                Text(
                                  'Thank you for riding with Xicar',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.white.withOpacity(0.85),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // ── Belongings Reminder ──
                          Container(
                            margin: EdgeInsets.fromLTRB(16, 16, 16, 0),
                            padding: EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: Color(0xFFFFF7ED),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Color(0xFFFDBA74)),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 20,
                                  color: Color(0xFFF97316),
                                ),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Please check your things before leaving the vehicle.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: Color(0xFF9A3412),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // ── Fare Summary Card ──
                          Container(
                            margin: EdgeInsets.fromLTRB(16, 12, 16, 0),
                            padding: EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.grey[50],
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.grey[200]!),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Total amount hero
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Total Fare',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.grey[600],
                                      ),
                                    ),
                                    Text(
                                      '₱${(_tipAmount > 0 ? (fare + _tipAmount) : fare).toStringAsFixed(2)}',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1565C0),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_tipAmount > 0) ...[
                                  SizedBox(height: 8),
                                  Divider(color: Colors.grey[200]),
                                  SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Base fare',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                      Text(
                                        '₱${fare.toStringAsFixed(2)}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Colors.grey[800],
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 4),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            'Tip',
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: Colors.grey[600],
                                            ),
                                          ),
                                          SizedBox(width: 6),
                                          if (_tipPaymentMethod == 'wallet')
                                            Icon(
                                              Icons.wallet_giftcard_rounded,
                                              size: 14,
                                              color: Colors.green[600],
                                            )
                                          else if (_tipPaymentMethod != 'cash')
                                            Image.asset(
                                              _tipPaymentMethod == 'qrph'
                                                  ? 'assets/images/qrph.png'
                                                  : _tipPaymentMethod == 'maya'
                                                  ? 'assets/images/maya.png'
                                                  : _tipPaymentMethod == 'gcash'
                                                  ? 'assets/images/gcash.png'
                                                  : 'assets/images/cash-removebg-preview.png',
                                              width: 14,
                                              height: 14,
                                              fit: BoxFit.contain,
                                            ),
                                        ],
                                      ),
                                      Text(
                                        '₱${_tipAmount.toStringAsFixed(2)}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Colors.grey[800],
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),

                          // ── Ride Details Card ──
                          Container(
                            margin: EdgeInsets.fromLTRB(16, 12, 16, 0),
                            padding: EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.grey[200]!),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Ride Details',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.grey[900],
                                  ),
                                ),
                                SizedBox(height: 14),
                                // Route with dot-line visual
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Column(
                                      children: [
                                        Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            color: Color(0xFF22C55E),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        Container(
                                          width: 2,
                                          height: 28,
                                          color: Colors.grey[300],
                                        ),
                                        Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            color: Color(0xFFEF4444),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ],
                                    ),
                                    SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            widget.pickupLocation,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: Colors.grey[800],
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          SizedBox(height: 18),
                                          Text(
                                            widget.destination,
                                            style: TextStyle(
                                              fontSize: 13,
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
                                SizedBox(height: 14),
                                Divider(color: Colors.grey[200]),
                                SizedBox(height: 10),
                                // Driver info row
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundColor: Colors.grey[200],
                                      backgroundImage:
                                          _riderData?['profileImage'] != null &&
                                              _riderData!['profileImage']
                                                  .toString()
                                                  .isNotEmpty
                                          ? NetworkImage(
                                              _riderData!['profileImage'],
                                            )
                                          : null,
                                      onBackgroundImageError:
                                          (_riderData?['profileImage'] !=
                                                  null &&
                                              _riderData!['profileImage']
                                                  .toString()
                                                  .isNotEmpty)
                                          ? (_, __) {}
                                          : null,
                                      child:
                                          _riderData?['profileImage'] == null ||
                                              _riderData!['profileImage']
                                                  .toString()
                                                  .isEmpty
                                          ? Icon(
                                              Icons.person,
                                              size: 20,
                                              color: Colors.grey[500],
                                            )
                                          : null,
                                    ),
                                    SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _riderData?['name'] ?? 'Driver',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.grey[900],
                                            ),
                                          ),
                                          SizedBox(height: 2),
                                          Text(
                                            '${_riderData?['carModel'] ?? 'N/A'} • ${_riderData?['plateNumber'] ?? 'N/A'}${_riderData?['bodyNumber'] != null && _riderData!['bodyNumber'].toString().isNotEmpty ? ' • #${_riderData!['bodyNumber']}' : ''}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[500],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (completedAt != null) ...[
                                  SizedBox(height: 10),
                                  Divider(color: Colors.grey[200]),
                                  SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.access_time_rounded,
                                        size: 16,
                                        color: Colors.grey[400],
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        'Completed ${_formatTimestamp(completedAt)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey[500],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),

                          // ── Rebate Points ──
                          if (pointsEarned > 0)
                            Container(
                              margin: EdgeInsets.fromLTRB(16, 12, 16, 0),
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Color(0xFFFFA726),
                                    Color(0xFFFF7043),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.orange.withOpacity(0.25),
                                    blurRadius: 10,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.2),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.stars_rounded,
                                      color: Colors.white,
                                      size: 24,
                                    ),
                                  ),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '+${pointsEarned % 1 == 0 ? pointsEarned.toInt() : pointsEarned.toStringAsFixed(1)} Rebate Points',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          '${distanceKm.toStringAsFixed(1)} km ride • ₱${RebatePointsService.pointsToPesos(pointsEarned).toStringAsFixed(2)} value',
                                          style: TextStyle(
                                            color: Colors.white.withOpacity(
                                              0.9,
                                            ),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // ── Rating Section ──
                          Container(
                            margin: EdgeInsets.fromLTRB(16, 12, 16, 16),
                            padding: EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.grey[200]!),
                            ),
                            child: _submittedInRideRating != null
                                ? Column(
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: List.generate(5, (index) {
                                          return Padding(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 4,
                                            ),
                                            child: Icon(
                                              Icons.star_rounded,
                                              size: 32,
                                              color:
                                                  index <
                                                      _submittedInRideRating!
                                                  ? Color(0xFFFBBF24)
                                                  : Colors.grey[300],
                                            ),
                                          );
                                        }),
                                      ),
                                      SizedBox(height: 8),
                                      Text(
                                        'Thanks for your feedback!',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Colors.grey[500],
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      Text(
                                        'How was your ride?',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.grey[900],
                                        ),
                                      ),
                                      SizedBox(height: 4),
                                      Text(
                                        'Tap a star to rate your driver',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey[500],
                                        ),
                                      ),
                                      SizedBox(height: 12),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: List.generate(5, (index) {
                                          return GestureDetector(
                                            onTap: () {
                                              _showInRideRatingModal(
                                                index + 1,
                                              ).then((_) {
                                                if (mounted) {
                                                  setDialogState(() {});
                                                }
                                              });
                                            },
                                            child: Padding(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: 6,
                                              ),
                                              child: Icon(
                                                Icons.star_rounded,
                                                size: 40,
                                                color: Colors.grey[300],
                                              ),
                                            ),
                                          );
                                        }),
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── Sticky Done Button ──
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.only(
                        bottomLeft: Radius.circular(24),
                        bottomRight: Radius.circular(24),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.05),
                          blurRadius: 10,
                          offset: Offset(0, -4),
                        ),
                      ],
                    ),
                    child: SafeArea(
                      top: false,
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.of(
                            context,
                          ).pushNamedAndRemoveUntil('/home', (route) => false);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF1565C0),
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          'Done',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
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
    );
  }

  Widget _buildSummaryRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey[600]),
        SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(fontSize: 13, color: Colors.grey[800]),
              children: [
                TextSpan(
                  text: '$label: ',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
                TextSpan(text: value),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _formatTimestamp(Timestamp timestamp) {
    final date = timestamp.toDate();
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inDays < 1) {
      return '${difference.inHours}h ago';
    } else {
      return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    }
  }

  void _shareRideDetails({required double fare, Timestamp? completedAt}) {
    final driverName = _riderData?['name'] ?? 'N/A';
    final carModel = _riderData?['carModel'] ?? 'N/A';
    final plateNumber = _riderData?['plateNumber'] ?? 'N/A';
    final completedTime = completedAt != null
        ? completedAt.toDate().toString().substring(0, 16)
        : 'N/A';

    final shareText =
        '''
🚗 Xicar Ride Completed

📍 Pickup: ${widget.pickupLocation}
📍 Destination: ${widget.destination}

👤 Driver: $driverName
🚙 Vehicle: $carModel ($plateNumber)
💰 Fare: ₱${fare.toStringAsFixed(2)}
⏰ Completed: $completedTime

Booking ID: ${widget.bookingId}

---
Powered by Xicar - Your Trusted Ride
    '''
            .trim();

    final box = context.findRenderObject() as RenderBox?;
    Share.share(
      shareText,
      subject: 'Xicar Ride Details - Completed',
      sharePositionOrigin: box != null
          ? box.localToGlobal(Offset.zero) & box.size
          : Rect.fromLTWH(0, 0, MediaQuery.of(context).size.width, 80),
    );
  }

  // Show dialog to add/edit tip
  // Show in-ride rating modal
  Future<void> _showInRideRatingModal(int initialRating) async {
    int selectedRating = initialRating;
    final TextEditingController reviewController = TextEditingController();
    bool isSubmitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
            ),
          ),
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _submittedInRideRating != null
                          ? 'Edit Rating and Review'
                          : 'Rate Your Ride',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close),
                      padding: EdgeInsets.zero,
                      constraints: BoxConstraints(),
                    ),
                  ],
                ),

                SizedBox(height: 24),

                // Star rating
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (index) {
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          selectedRating = index + 1;
                        });
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(
                          Icons.star,
                          size: 42,
                          color: index < selectedRating
                              ? Colors.amber[600]
                              : Colors.grey[300],
                        ),
                      ),
                    );
                  }),
                ),

                SizedBox(height: 24),

                // Review text field (optional)
                TextField(
                  controller: reviewController,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: 'Write a review (optional)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey[300]!),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: ThemeService.c600,
                        width: 2,
                      ),
                    ),
                  ),
                ),

                SizedBox(height: 24),

                // Buttons
                Row(
                  children: [
                    // Cancel button
                    Expanded(
                      child: OutlinedButton(
                        onPressed: isSubmitting
                            ? null
                            : () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          side: BorderSide(color: Colors.grey[400]!),
                        ),
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[700],
                          ),
                        ),
                      ),
                    ),

                    SizedBox(width: 12),

                    // Rate button
                    Expanded(
                      child: ElevatedButton(
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                setState(() {
                                  isSubmitting = true;
                                });

                                await _submitInRideRating(
                                  selectedRating,
                                  reviewController.text.trim(),
                                );

                                if (mounted) {
                                  Navigator.pop(context);
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ThemeService.c600,
                          padding: EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: isSubmitting
                            ? SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : Text(
                                _submittedInRideRating != null
                                    ? 'Update'
                                    : 'Rate',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Submit in-ride rating to DriversRating collection
  Future<void> _submitInRideRating(int rating, String review) async {
    try {
      if (_riderData == null) {
        throw Exception('Driver data not available');
      }

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw Exception('User not logged in');
      }

      // Get booking data to fetch riderId
      final bookingDoc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .get();

      if (!bookingDoc.exists) {
        throw Exception('Booking not found');
      }

      final bookingData = bookingDoc.data() ?? {};
      final riderId = bookingData['riderId']?.toString();

      if (riderId == null || riderId.isEmpty) {
        throw Exception('Rider ID not found in booking');
      }

      // Get user data
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      final userData = userDoc.data() ?? {};

      // Create rating entry - contains ONLY CUSTOMER/USER info who is rating
      final ratingEntry = {
        'bookingId': widget.bookingId,
        'rating': rating,
        'review': review.isEmpty ? null : review,
        'userId': user.uid,
        'userName': userData['fullName'] ?? 'Anonymous',
        'userProfileImage': userData['profileImageUrl'] ?? '',
        'createdAt': Timestamp.now(),
      };

      try {
        // Add to DriversRating collection (nested under driver's ID)
        final docRef = FirebaseFirestore.instance
            .collection('DriversRating')
            .doc(riderId);

        // Check if rating already exists for this booking
        final existingDoc = await docRef.get();
        List<dynamic> existingRatings = [];

        if (existingDoc.exists) {
          final data = existingDoc.data() ?? {};
          existingRatings = List.from(data['ratings'] ?? []);
        }

        // Find and remove existing rating for this booking (if any)
        existingRatings.removeWhere(
          (r) => r['bookingId'] == widget.bookingId && r['userId'] == user.uid,
        );

        // Add the new/updated rating
        existingRatings.add(ratingEntry);

        // Outer document contains DRIVER info (not rider, driver!)
        final dataToWrite = {
          'driverId': riderId,
          'driverName': _riderData?['name'] ?? 'Driver',
          'driverProfileImage': _riderData?['profileImage'] ?? '',
          'vehicleModel': _riderData?['carModel'] ?? 'N/A',
          'plateNumber': _riderData?['plateNumber'] ?? 'N/A',
          'ratings': existingRatings,
          'updatedAt': FieldValue.serverTimestamp(),
        };

        await docRef.set(dataToWrite, SetOptions(merge: true));

        // Also update the booking document with userRating so booking history shows it
        await FirebaseFirestore.instance
            .collection('bookings')
            .doc(widget.bookingId)
            .update({
              'userRating': rating,
              'userReview': review.isEmpty ? '' : review,
              'ratedAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            });

        // Update UI to show submitted rating
        if (mounted) {
          setState(() {
            _submittedInRideRating = rating;
          });
        }
      } catch (firestoreError) {
        rethrow;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to submit rating: ${e.toString()}'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      rethrow; // Re-throw to see in console
    }
  }

  // Show Safety Hub modal
  void _showSafetyHubModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
        ),
      ),
      builder: (context) {
        bool showEmergencySOS = false;
        bool audioRecordingActive = false;

        return StatefulBuilder(
          builder: (context, setModalState) {
            return AnimatedContainer(
              duration: Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              height: showEmergencySOS
                  ? MediaQuery.of(context).size.height * 0.85
                  : MediaQuery.of(context).size.height * 0.65,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                ),
              ),
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: 300),
                switchInCurve: Curves.easeInOut,
                switchOutCurve: Curves.easeInOut,
                transitionBuilder: (Widget child, Animation<double> animation) {
                  return SlideTransition(
                    position: Tween<Offset>(
                      begin: Offset(showEmergencySOS ? 1.0 : -1.0, 0.0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  );
                },
                child: showEmergencySOS
                    ? _buildEmergencySOSScreen(() {
                        setModalState(() {
                          showEmergencySOS = false;
                        });
                      })
                    : _buildSafetyHubMainScreen(
                        onEmergencySOSTap: () {
                          setModalState(() {
                            showEmergencySOS = true;
                          });
                        },
                        audioRecordingActive: audioRecordingActive,
                        onAudioToggle: (value) {
                          setModalState(() {
                            audioRecordingActive = value;
                          });
                        },
                      ),
              ),
            );
          },
        );
      },
    );
  }

  // Safety Hub main screen
  Widget _buildSafetyHubMainScreen({
    required VoidCallback onEmergencySOSTap,
    required bool audioRecordingActive,
    required ValueChanged<bool> onAudioToggle,
  }) {
    return Column(
      children: [
        // Header with title and close button
        Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Safety Hub',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Colors.black,
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Icon(Icons.close, color: Colors.grey[700], size: 24),
              ),
            ],
          ),
        ),

        // Insurance Information Banner
        Container(
          margin: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1E88E5), Color(0xFF1565C0)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Color(0xFF1E88E5).withOpacity(0.3),
                blurRadius: 8,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.shield_outlined,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'You\'re Insured',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Covered up to ₱20,000 in case of accident',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.white.withOpacity(0.95),
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Audio Protection Toggle
        StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(FirebaseAuth.instance.currentUser?.uid)
              .snapshots(),
          builder: (context, snapshot) {
            final bool audioEnabledInSettings =
                snapshot.hasData &&
                snapshot.data!.exists &&
                (snapshot.data!.data()
                        as Map<String, dynamic>?)?['audioProtectionEnabled'] ==
                    true;

            return Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    audioEnabledInSettings && audioRecordingActive
                        ? Icons.mic_rounded
                        : Icons.mic_off_rounded,
                    color: audioEnabledInSettings
                        ? (audioRecordingActive
                              ? Color(0xFF1E88E5)
                              : Colors.black87)
                        : Colors.grey[350],
                    size: 22,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Audio Protection',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: audioEnabledInSettings
                                ? Colors.black87
                                : Colors.grey[400],
                          ),
                        ),
                        SizedBox(height: 1),
                        Text(
                          audioEnabledInSettings
                              ? (audioRecordingActive
                                    ? 'Recording in progress'
                                    : 'Tap to start recording')
                              : 'Enable in Safety settings before your ride',
                          style: TextStyle(
                            fontSize: 12,
                            color: audioEnabledInSettings
                                ? (audioRecordingActive
                                      ? Color(0xFF1E88E5)
                                      : Colors.grey[500])
                                : Colors.grey[400],
                          ),
                        ),
                      ],
                    ),
                  ),
                  CupertinoSwitch(
                    value: audioEnabledInSettings && audioRecordingActive,
                    activeTrackColor: Color(0xFF1E88E5),
                    onChanged: audioEnabledInSettings
                        ? (value) async {
                            onAudioToggle(value);
                            final uid = FirebaseAuth.instance.currentUser?.uid;
                            final bookingId =
                                _activeBookingId ?? widget.bookingId;
                            if (value) {
                              // Start actual recording
                              final started = await AudioRecordingService()
                                  .startRecording(bookingId);
                              if (started) {
                                _isAudioRecording = true;
                              }
                            } else {
                              // Stop recording
                              await _stopAudioRecording(showModal: true);
                            }
                            if (uid != null) {
                              FirebaseFirestore.instance
                                  .collection('users')
                                  .doc(uid)
                                  .update({'audioRecordingActive': value});
                            }
                          }
                        : null,
                  ),
                ],
              ),
            );
          },
        ),

        // Options
        Expanded(
          child: ListView(
            padding: EdgeInsets.symmetric(horizontal: 20),
            children: [
              // Report a Safety Issue
              InkWell(
                onTap: () {
                  Navigator.pop(context);
                  _showReportSafetyIssueModal();
                },
                highlightColor: Colors.grey[100],
                splashColor: Colors.grey[200],
                child: Container(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Colors.grey[200]!, width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.edit_outlined,
                        color: Colors.black87,
                        size: 24,
                      ),
                      SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Report a Safety Issue',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: Colors.black87,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Let us know any safety concerns during your trip.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey[600],
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: Colors.grey[400],
                        size: 24,
                      ),
                    ],
                  ),
                ),
              ),

              // Share Ride Details
              InkWell(
                onTap: () {
                  Navigator.pop(context);
                  _shareRideDetails(fare: _bookingFare);
                },
                highlightColor: Colors.grey[100],
                splashColor: Colors.grey[200],
                child: Container(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Colors.grey[200]!, width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.share_outlined,
                        color: Colors.black87,
                        size: 24,
                      ),
                      SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Share Ride Details',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: Colors.black87,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Share your trip information with friends and family.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey[600],
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: Colors.grey[400],
                        size: 24,
                      ),
                    ],
                  ),
                ),
              ),

              // Emergency SOS
              InkWell(
                onTap: onEmergencySOSTap,
                highlightColor: Colors.red[50],
                splashColor: Colors.red[100],
                child: Container(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.phone_outlined,
                        color: Colors.red[600],
                        size: 24,
                      ),
                      SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Emergency SOS',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: Colors.red[600],
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'We\'ll connect you to the police and notify your emergency contacts.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey[600],
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: Colors.grey[400],
                        size: 24,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Emergency SOS screen
  Widget _buildEmergencySOSScreen(VoidCallback onBack) {
    return Column(
      children: [
        // Header with back button and title
        Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Row(
            children: [
              GestureDetector(
                onTap: onBack,
                child: Icon(
                  Icons.arrow_back_ios,
                  color: Colors.grey[700],
                  size: 20,
                ),
              ),
              SizedBox(width: 12),
              Text(
                'Emergency SOS',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Colors.black,
                ),
              ),
            ],
          ),
        ),

        Divider(height: 1, thickness: 1, color: Colors.grey[200]),

        // Content
        Expanded(
          child: ListView(
            padding: EdgeInsets.all(20),
            children: [
              // Warning text
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.red[50],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red[200]!, width: 1),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, color: Colors.red[700], size: 20),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'We will connect you to the police and alert your emergency contacts.',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.red[900],
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 24),

              // Driver & Vehicle Information
              Text(
                'Driver & Vehicle Information',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                ),
              ),

              SizedBox(height: 12),

              // Vehicle details card
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.grey[50],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey[200]!, width: 1),
                ),
                child: Column(
                  children: [
                    _buildInfoRow(
                      'Driver Name',
                      (_riderData?['name']?.toString().trim().isNotEmpty ??
                              false)
                          ? _riderData!['name']
                          : 'N/A',
                    ),
                    Divider(height: 24, thickness: 1, color: Colors.grey[200]),
                    _buildInfoRow(
                      'Vehicle',
                      (_riderData?['carModel']?.toString().trim().isNotEmpty ??
                              false)
                          ? _riderData!['carModel']
                          : 'N/A',
                    ),
                    Divider(height: 24, thickness: 1, color: Colors.grey[200]),
                    _buildInfoRow('Color', () {
                      final c =
                          (_riderData?['vehicleColor'] ??
                                  _riderData?['color'] ??
                                  '')
                              .toString()
                              .trim();
                      return c.isEmpty ? 'N/A' : c;
                    }()),
                    Divider(height: 24, thickness: 1, color: Colors.grey[200]),
                    _buildInfoRow(
                      'Plate Number',
                      (_riderData?['plateNumber']
                                  ?.toString()
                                  .trim()
                                  .isNotEmpty ??
                              false)
                          ? _riderData!['plateNumber']
                          : 'N/A',
                    ),
                  ],
                ),
              ),

              SizedBox(height: 20),

              // Current Location
              Text(
                'Current Location',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                ),
              ),

              SizedBox(height: 12),

              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.grey[50],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey[200]!, width: 1),
                ),
                child: Row(
                  children: [
                    Icon(Icons.location_on, color: Color(0xFF1E88E5), size: 20),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.pickupLocation,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.black87,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 24),

              // Emergency Contacts Section
              StreamBuilder<DocumentSnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('EmergencyContacts')
                    .doc(FirebaseAuth.instance.currentUser?.uid)
                    .snapshots(),
                builder: (context, snapshot) {
                  final hasContacts =
                      snapshot.hasData &&
                      snapshot.data!.exists &&
                      (snapshot.data!.data()
                              as Map<String, dynamic>?)?['contacts'] !=
                          null &&
                      ((snapshot.data!.data()
                                  as Map<String, dynamic>?)?['contacts']
                              as List)
                          .isNotEmpty;

                  if (hasContacts) {
                    final contacts =
                        (snapshot.data!.data()
                                as Map<String, dynamic>)['contacts']
                            as List;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Emergency Contacts',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.black87,
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                _showAddEmergencyContactModal();
                              },
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.add,
                                    color: Color(0xFF1E88E5),
                                    size: 18,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Add',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF1E88E5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 12),
                        // Horizontal swipeable contact list
                        SizedBox(
                          height: 100,
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            itemCount: contacts.length,
                            itemBuilder: (context, index) {
                              final contact =
                                  contacts[index] as Map<String, dynamic>;
                              return Container(
                                width: 200,
                                margin: EdgeInsets.only(right: 12),
                                padding: EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.grey[50],
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.grey[200]!,
                                    width: 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: Color(
                                              0xFF1E88E5,
                                            ).withOpacity(0.1),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Icons.person,
                                            color: Color(0xFF1E88E5),
                                            size: 18,
                                          ),
                                        ),
                                        SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            contact['name'] ?? 'N/A',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.black87,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.phone,
                                          color: Colors.grey[600],
                                          size: 14,
                                        ),
                                        SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            contact['phone'] ?? 'N/A',
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: Colors.grey[700],
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        SizedBox(height: 24),
                      ],
                    );
                  } else {
                    return Column(
                      children: [
                        OutlinedButton(
                          onPressed: () {
                            _showAddEmergencyContactModal();
                          },
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            side: BorderSide(
                              color: Color(0xFF1E88E5),
                              width: 2,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.person_add_outlined,
                                color: Color(0xFF1E88E5),
                                size: 20,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Add Emergency Contacts',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1E88E5),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 12),
                      ],
                    );
                  }
                },
              ),

              // Nearby Police Stations Section
              _buildPoliceStationsSection(),

              // Report Now Button — alerts emergency contacts via SMS (Movider campaign)
              ElevatedButton(
                onPressed: () async {
                  // 1. Load emergency contacts first
                  final uid = FirebaseAuth.instance.currentUser?.uid;
                  if (uid == null) return;

                  List<Map<String, dynamic>> contacts = [];
                  try {
                    final doc = await FirebaseFirestore.instance
                        .collection('EmergencyContacts')
                        .doc(uid)
                        .get();
                    debugPrint(
                      '🚨 [SOS] EmergencyContacts/$uid exists=${doc.exists}',
                    );
                    if (doc.exists) {
                      final list = (doc.data()?['contacts'] as List?) ?? [];
                      contacts = list.cast<Map<String, dynamic>>();
                      debugPrint(
                        '🚨 [SOS] Loaded ${contacts.length} emergency contacts',
                      );
                    }
                  } catch (e) {
                    debugPrint('🚨 [SOS] Failed to load EmergencyContacts: $e');
                  }

                  if (contacts.isEmpty) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text(
                          'Add at least one emergency contact first.',
                        ),
                        backgroundColor: Colors.red[700],
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                    return;
                  }

                  // 2. Confirm before reporting
                  if (!mounted) return;
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      title: Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.red[600],
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          const Text('Report Now'),
                        ],
                      ),
                      content: Text(
                        'We\'ll send an SMS alert to your ${contacts.length} emergency contact${contacts.length == 1 ? "" : "s"} with your driver\'s details and current trip info.\n\nContinue?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(
                            'Cancel',
                            style: TextStyle(color: Colors.grey[600]),
                          ),
                        ),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red[600],
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Send Alert'),
                        ),
                      ],
                    ),
                  );
                  if (confirm != true) return;

                  // 3. Gather passenger name + phone
                  String passengerName = 'Your contact';
                  String passengerPhone = '';
                  try {
                    final u = await FirebaseFirestore.instance
                        .collection('users')
                        .doc(uid)
                        .get();
                    final udata = u.data() ?? {};
                    passengerName =
                        udata['fullName'] ??
                        udata['name'] ??
                        FirebaseAuth.instance.currentUser?.displayName ??
                        'Your contact';
                    passengerPhone =
                        (udata['phone'] ??
                                udata['phoneNumber'] ??
                                FirebaseAuth
                                    .instance
                                    .currentUser
                                    ?.phoneNumber ??
                                '')
                            .toString();
                  } catch (_) {}

                  // 4. Compose message — NO URL (PH carriers block https:// links via Campaign API)
                  final driverName = _riderData?['name'] ?? 'Driver';
                  final driverPhone =
                      (_riderData?['phone'] ?? _riderData?['phoneNumber'] ?? '')
                          .toString();
                  final plate = _riderData?['plateNumber'] ?? '';
                  final carModel = _riderData?['carModel'] ?? '';
                  final latStr = widget.pickupLat.toStringAsFixed(5);
                  final lngStr = widget.pickupLng.toStringAsFixed(5);

                  final vehicleBits = [
                    carModel,
                    plate,
                  ].where((s) => s.toString().isNotEmpty).join(' ');
                  final driverLine = driverPhone.isNotEmpty
                      ? '$driverName ($driverPhone)'
                      : driverName;

                  final message = [
                    'XICAR SOS: $passengerName needs help.',
                    '',
                    'Passenger: $passengerName',
                    if (passengerPhone.isNotEmpty)
                      'Phone Number: $passengerPhone',
                    '',
                    'Driver: $driverLine',
                    if (vehicleBits.isNotEmpty) 'Vehicle: $vehicleBits',
                    'Location: $latStr,$lngStr',
                    '',
                    'Track Live: ${_trackingUrl ?? "https://xicarv2.web.app/track/${widget.bookingId}"}',
                    '',
                    'If you received this please call the passenger or driver directly.',
                  ].join('\n');

                  final phones = contacts
                      .map((c) => (c['phone'] ?? '').toString())
                      .where((p) => p.isNotEmpty)
                      .toList();

                  // ── SOS DEBUG LOGS ──────────────────────────────────────
                  debugPrint('🚨 [SOS] Triggered by uid=$uid');
                  debugPrint(
                    '🚨 [SOS] Contacts raw: ${contacts.map((c) => {"name": c["name"], "phone": c["phone"]}).toList()}',
                  );
                  debugPrint('🚨 [SOS] Phones being sent: $phones');
                  debugPrint(
                    '🚨 [SOS] Driver: $driverName, plate=$plate, carModel=$carModel',
                  );
                  debugPrint('🚨 [SOS] Passenger: $passengerName');
                  debugPrint(
                    '🚨 [SOS] Location: ${widget.pickupLat},${widget.pickupLng}',
                  );
                  debugPrint(
                    '🚨 [SOS] Message (${message.length} chars): $message',
                  );
                  debugPrint(
                    '🚨 [SOS] Endpoint: ${ApiConfig.OTP_BACKEND_URL}/api/sms/send-bulk',
                  );

                  // 5. Send via backend (/api/sms/send-bulk)
                  try {
                    final stopwatch = Stopwatch()..start();
                    final res = await http
                        .post(
                          Uri.parse(
                            '${ApiConfig.OTP_BACKEND_URL}/api/sms/send-bulk',
                          ),
                          headers: {
                            'Content-Type': 'application/json',
                            'x-api-key': ApiConfig.API_SECRET_KEY,
                          },
                          body: jsonEncode({
                            'phones': phones,
                            'message': message,
                          }),
                        )
                        .timeout(const Duration(seconds: 20));
                    stopwatch.stop();

                    debugPrint(
                      '🚨 [SOS] Response in ${stopwatch.elapsedMilliseconds}ms — status ${res.statusCode}',
                    );
                    debugPrint('🚨 [SOS] Response body: ${res.body}');

                    if (!mounted) return;
                    if (res.statusCode == 200) {
                      // Parse backend response to show accurate counts
                      int sentCount = phones.length;
                      int failedCount = 0;
                      List<dynamic> sentTo = [];
                      List<dynamic> failedTo = [];
                      try {
                        final body =
                            jsonDecode(res.body) as Map<String, dynamic>;
                        sentCount =
                            (body['sent'] as num?)?.toInt() ?? sentCount;
                        failedCount = (body['failed'] as num?)?.toInt() ?? 0;
                        sentTo = (body['sentTo'] as List?) ?? [];
                        failedTo = (body['failedTo'] as List?) ?? [];
                        debugPrint('🚨 [SOS] ✅ Sent to: $sentTo');
                        if (failedTo.isNotEmpty) {
                          debugPrint('🚨 [SOS] ❌ Failed to: $failedTo');
                        }
                      } catch (e) {
                        debugPrint(
                          '🚨 [SOS] Could not parse response body: $e',
                        );
                      }

                      // Log the SOS event
                      try {
                        await FirebaseFirestore.instance
                            .collection('bookings')
                            .doc(widget.bookingId)
                            .collection('sosEvents')
                            .add({
                              'triggeredAt': FieldValue.serverTimestamp(),
                              'triggeredBy': uid,
                              'contactsNotified': phones,
                              'sentTo': sentTo,
                              'failedTo': failedTo,
                              'sentCount': sentCount,
                              'failedCount': failedCount,
                              'driverName': driverName,
                              'plateNumber': plate,
                              'message': message,
                              'location': {
                                'lat': widget.pickupLat,
                                'lng': widget.pickupLng,
                              },
                            });
                        debugPrint('🚨 [SOS] Firestore event logged');
                      } catch (e) {
                        debugPrint('🚨 [SOS] Firestore log failed: $e');
                      }

                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            failedCount > 0
                                ? 'Alert sent to $sentCount contact${sentCount == 1 ? "" : "s"}. $failedCount failed.'
                                : 'Alert sent to $sentCount contact${sentCount == 1 ? "" : "s"}.',
                          ),
                          backgroundColor: Colors.red[700],
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    } else {
                      debugPrint(
                        '🚨 [SOS] Non-200 response: ${res.statusCode} — ${res.body}',
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Could not send alert (${res.statusCode}). Please try again.',
                          ),
                          backgroundColor: Colors.red[700],
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } catch (e, st) {
                    debugPrint('🚨 [SOS] Exception: $e\n$st');
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Network error: ${e.toString().substring(0, e.toString().length > 80 ? 80 : e.toString().length)}',
                        ),
                        backgroundColor: Colors.red[700],
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red[600],
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.campaign_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Report Now',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Show Report Safety Issue modal
  void _showReportSafetyIssueModal() {
    String selectedIssueType = 'Driver Issue';
    final TextEditingController feedbackController = TextEditingController();
    bool isSubmitting = false;

    final issueTypes = [
      'Driver Issue',
      'Ride Issue',
      'Vehicle Issue',
      'Others',
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          return Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
              ),
            ),
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Handle bar
                    Center(
                      child: Container(
                        margin: EdgeInsets.only(bottom: 20),
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),

                    // Title
                    Row(
                      children: [
                        Icon(
                          Icons.report_problem_outlined,
                          color: Colors.red[600],
                          size: 28,
                        ),
                        SizedBox(width: 12),
                        Text(
                          'Report Safety Issue',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: Colors.black87,
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: 8),

                    Text(
                      'Help us improve safety by reporting any concerns.',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey[600],
                        height: 1.4,
                      ),
                    ),

                    SizedBox(height: 24),

                    // Issue Type Dropdown
                    Text(
                      'Issue Type',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    SizedBox(height: 8),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: Colors.grey[50],
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey[300]!),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedIssueType,
                          isExpanded: true,
                          icon: Icon(
                            Icons.keyboard_arrow_down,
                            color: Colors.grey[700],
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            color: Colors.black87,
                            fontWeight: FontWeight.w500,
                          ),
                          items: issueTypes.map((String type) {
                            return DropdownMenuItem<String>(
                              value: type,
                              child: Row(
                                children: [
                                  Icon(
                                    type == 'Driver Issue'
                                        ? Icons.person_outline
                                        : type == 'Ride Issue'
                                        ? Icons.directions_car_outlined
                                        : type == 'Vehicle Issue'
                                        ? Icons.build_outlined
                                        : Icons.more_horiz,
                                    color: ThemeService.c600,
                                    size: 20,
                                  ),
                                  SizedBox(width: 12),
                                  Text(type),
                                ],
                              ),
                            );
                          }).toList(),
                          onChanged: (String? newValue) {
                            if (newValue != null) {
                              setModalState(() {
                                selectedIssueType = newValue;
                              });
                            }
                          },
                        ),
                      ),
                    ),

                    SizedBox(height: 20),

                    // Feedback Text Field
                    Text(
                      'Describe the Issue',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    SizedBox(height: 8),
                    TextField(
                      controller: feedbackController,
                      maxLines: 5,
                      maxLength: 500,
                      decoration: InputDecoration(
                        hintText:
                            'Please provide details about the safety concern...',
                        hintStyle: TextStyle(
                          color: Colors.grey[400],
                          fontSize: 14,
                        ),
                        filled: true,
                        fillColor: Colors.grey[50],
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
                          borderSide: BorderSide(
                            color: ThemeService.c600,
                            width: 2,
                          ),
                        ),
                        counterStyle: TextStyle(
                          fontSize: 12,
                          color: Colors.grey[500],
                        ),
                      ),
                    ),

                    SizedBox(height: 24),

                    // Submit Button
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                if (feedbackController.text.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Please describe the issue',
                                      ),
                                      backgroundColor: Colors.orange[700],
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  return;
                                }

                                setModalState(() {
                                  isSubmitting = true;
                                });

                                try {
                                  final currentUser =
                                      FirebaseAuth.instance.currentUser;
                                  if (currentUser == null)
                                    throw Exception('User not logged in');

                                  // Get user data
                                  final userDoc = await FirebaseFirestore
                                      .instance
                                      .collection('users')
                                      .doc(currentUser.uid)
                                      .get();

                                  final userData = userDoc.data();
                                  final userName =
                                      userData?['fullName'] ??
                                      userData?['name'] ??
                                      'Unknown';
                                  final userEmail =
                                      userData?['email'] ??
                                      currentUser.email ??
                                      'No email';
                                  final userPhone =
                                      userData?['phoneNumber'] ??
                                      userData?['phone'] ??
                                      'No phone';

                                  // Get driver data from current ride (_riderData uses 'riderId' not 'uid')
                                  final driverName =
                                      _riderData?['name'] ?? 'Unknown Driver';
                                  final driverUid =
                                      _riderData?['riderId'] ?? 'unknown';

                                  // Create safety report in Firestore
                                  try {
                                    await FirebaseFirestore.instance
                                        .collection('SafetyHub')
                                        .doc(widget.bookingId)
                                        .set({
                                          'rideId': widget.bookingId,
                                          'reportedAt':
                                              FieldValue.serverTimestamp(),
                                          'issueType': selectedIssueType,
                                          'feedback': feedbackController.text
                                              .trim(),
                                          'user': {
                                            'uid': currentUser.uid,
                                            'name': userName,
                                            'email': userEmail,
                                            'phoneNumber': userPhone,
                                          },
                                          'driver': {
                                            'uid': driverUid,
                                            'name': driverName,
                                          },
                                          'status': 'pending',
                                        });
                                  } catch (e) {
                                    // Rethrow to show error to user
                                    rethrow;
                                  }

                                  // Send SMS to emergency contacts with ride details and tracking link
                                  try {
                                    final emergencyDoc = await FirebaseFirestore
                                        .instance
                                        .collection('EmergencyContacts')
                                        .doc(currentUser.uid)
                                        .get();

                                    if (emergencyDoc.exists) {
                                      final emergencyContacts =
                                          (emergencyDoc.data()?['contacts']
                                              as List?) ??
                                          [];
                                      final emergencyPhones = emergencyContacts
                                          .whereType<Map<String, dynamic>>()
                                          .map(
                                            (c) =>
                                                (c['phone'] ?? '').toString(),
                                          )
                                          .where((p) => p.isNotEmpty)
                                          .toList();

                                      if (emergencyPhones.isNotEmpty) {
                                        final driverPhone =
                                            (_riderData?['phone'] ??
                                                    _riderData?['phoneNumber'] ??
                                                    '')
                                                .toString();
                                        final plate =
                                            _riderData?['plateNumber'] ?? '';
                                        final carModel =
                                            _riderData?['carModel'] ?? '';
                                        final vehicleBits = [carModel, plate]
                                            .where(
                                              (s) => s.toString().isNotEmpty,
                                            )
                                            .join(' ');
                                        final driverLine =
                                            driverPhone.isNotEmpty
                                            ? '$driverName ($driverPhone)'
                                            : driverName;

                                        final safetyMessage = [
                                          'XICAR Safety Report: $userName reported a safety issue.',
                                          '',
                                          'Report Type: $selectedIssueType',
                                          'Issue: ${feedbackController.text.trim()}',
                                          '',
                                          'Ride Details:',
                                          'Pickup: ${widget.pickupLocation}',
                                          'Destination: ${widget.destination}',
                                          'Driver: $driverLine',
                                          if (vehicleBits.isNotEmpty)
                                            'Vehicle: $vehicleBits',
                                          '',
                                          'Track Live: ${_trackingUrl ?? "https://xicarv2.web.app/track/${widget.bookingId}"}',
                                        ].join('\n');

                                        try {
                                          await http
                                              .post(
                                                Uri.parse(
                                                  '${ApiConfig.OTP_BACKEND_URL}/api/sms/send-bulk',
                                                ),
                                                headers: {
                                                  'Content-Type':
                                                      'application/json',
                                                  'x-api-key':
                                                      ApiConfig.API_SECRET_KEY,
                                                },
                                                body: jsonEncode({
                                                  'phones': emergencyPhones,
                                                  'message': safetyMessage,
                                                }),
                                              )
                                              .timeout(
                                                const Duration(seconds: 15),
                                              );

                                          debugPrint(
                                            '📱 [Safety Report] SMS sent to ${emergencyPhones.length} emergency contacts',
                                          );
                                        } catch (e) {
                                          debugPrint(
                                            '📱 [Safety Report] Failed to send SMS: $e',
                                          );
                                        }
                                      }
                                    }
                                  } catch (e) {
                                    debugPrint(
                                      '📱 [Safety Report] Error loading emergency contacts: $e',
                                    );
                                  }

                                  Navigator.pop(context);

                                  // Show success modal
                                  showDialog(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (BuildContext context) {
                                      return Dialog(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: EdgeInsets.all(24),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              // Success animation icon
                                              Container(
                                                width: 80,
                                                height: 80,
                                                decoration: BoxDecoration(
                                                  color: Colors.green[50],
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Icon(
                                                  Icons.check_circle,
                                                  color: Colors.green[600],
                                                  size: 50,
                                                ),
                                              ),

                                              SizedBox(height: 20),

                                              // Success title
                                              Text(
                                                'Report Submitted!',
                                                style: TextStyle(
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.black87,
                                                ),
                                                textAlign: TextAlign.center,
                                              ),

                                              SizedBox(height: 12),

                                              // Success message
                                              Text(
                                                'Thank you for reporting this safety issue. Our team will review it and contact you if the problem is resolved.',
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  color: Colors.grey[700],
                                                  height: 1.5,
                                                ),
                                                textAlign: TextAlign.center,
                                              ),

                                              SizedBox(height: 24),

                                              // Close button
                                              SizedBox(
                                                width: double.infinity,
                                                height: 50,
                                                child: ElevatedButton(
                                                  onPressed: () {
                                                    Navigator.pop(context);
                                                  },
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        Colors.green[600],
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                    ),
                                                    elevation: 0,
                                                  ),
                                                  child: Text(
                                                    'Got It',
                                                    style: TextStyle(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  );
                                } catch (e) {
                                  setModalState(() {
                                    isSubmitting = false;
                                  });

                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Failed to submit report: ${e.toString()}',
                                      ),
                                      backgroundColor: Colors.red[600],
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isSubmitting
                              ? Colors.grey[400]
                              : Colors.red[600],
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        child: isSubmitting
                            ? SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.send,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Submit Report',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),

                    SizedBox(height: 12),

                    // Cancel Button
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: TextButton(
                        onPressed: isSubmitting
                            ? null
                            : () {
                                Navigator.pop(context);
                              },
                        style: TextButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[600],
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

  // Helper widget for info rows
  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            color: Colors.grey[600],
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            color: Colors.black87,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  // Build Nearby Police Stations section for Emergency SOS
  Widget _buildPoliceStationsSection() {
    final sortedStations = _getPoliceStationsSortedByDistance(
      userLat: widget.pickupLat,
      userLng: widget.pickupLng,
    );

    if (sortedStations.isEmpty) {
      return SizedBox.shrink();
    }

    final closestStation = sortedStations[0];
    final otherStations = sortedStations.length > 1
        ? sortedStations.sublist(1)
        : [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 24),

        // ═══════════════════════════════════════════════════════════════
        // CLOSEST POLICE STATION (Highlighted/Prominent)
        // ═══════════════════════════════════════════════════════════════
        Text(
          'Closest Police Station Available in your area',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.grey[700],
            letterSpacing: 0.3,
          ),
        ),
        SizedBox(height: 12),

        // Closest station card - prominent with green accent
        Container(
          margin: EdgeInsets.only(bottom: 16),
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xFF10B981).withOpacity(0.1),
                Color(0xFF059669).withOpacity(0.05),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Color(0xFF10B981), width: 2),
            boxShadow: [
              BoxShadow(
                color: Color(0xFF10B981).withOpacity(0.15),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: _buildPoliceStationCard(closestStation, isClosest: true),
        ),

        // ═══════════════════════════════════════════════════════════════
        // OTHER POLICE STATIONS
        // ═══════════════════════════════════════════════════════════════
        if (otherStations.isNotEmpty) ...[
          SizedBox(height: 8),
          Text(
            'Other Police Stations',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.grey[700],
              letterSpacing: 0.3,
            ),
          ),
          SizedBox(height: 12),

          // Other stations list
          ...otherStations.map((station) {
            return Container(
              margin: EdgeInsets.only(bottom: 10),
              padding: EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey[200]!, width: 1),
              ),
              child: _buildPoliceStationCard(station, isClosest: false),
            );
          }),
        ],
      ],
    );
  }

  // Helper widget to build individual police station card
  Widget _buildPoliceStationCard(
    Map<String, dynamic> station, {
    required bool isClosest,
  }) {
    final distance = station['distance'] as double;
    final distanceText = distance < 1.0
        ? '${(distance * 1000).toStringAsFixed(0)}m away'
        : '${distance.toStringAsFixed(1)}km away';

    return Row(
      children: [
        // Police icon with color based on closest status
        Container(
          padding: EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isClosest
                ? Color(0xFF10B981).withOpacity(0.15)
                : Colors.red[50],
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.local_police_rounded,
            color: isClosest ? Color(0xFF10B981) : Colors.red[600],
            size: 22,
          ),
        ),
        SizedBox(width: 14),

        // Station info
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Station name with "CLOSEST" badge
              Row(
                children: [
                  Expanded(
                    child: Text(
                      station['name'] as String,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.black87,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isClosest) ...[
                    SizedBox(width: 8),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Color(0xFF10B981),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'CLOSEST',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: 6),

              // Distance and phone
              Row(
                children: [
                  Icon(
                    Icons.location_on_outlined,
                    color: Colors.grey[500],
                    size: 14,
                  ),
                  SizedBox(width: 4),
                  Text(
                    distanceText,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(width: 14),
                  Icon(Icons.phone_outlined, color: Colors.grey[500], size: 14),
                  SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      station['phone'] as String,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey[700],
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(width: 12),

        // Call button
        GestureDetector(
          onTap: () async {
            final phone = station['phone'] as String;
            final telUri = Uri(scheme: 'tel', path: phone);
            if (await canLaunchUrl(telUri)) {
              await launchUrl(telUri);
            }
          },
          child: Container(
            padding: EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isClosest ? Color(0xFF10B981) : Colors.red[600],
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: (isClosest ? Color(0xFF10B981) : Colors.red[600]!)
                      .withOpacity(0.3),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Icon(Icons.phone, color: Colors.white, size: 18),
          ),
        ),
      ],
    );
  }

  // Get police stations sorted by distance from user's current location
  List<Map<String, dynamic>> _getPoliceStationsSortedByDistance({
    required double userLat,
    required double userLng,
  }) {
    final stationsWithDistance = _policeStations.map((station) {
      final distance = _calculateDistance(
        userLat,
        userLng,
        station['latitude'] as double,
        station['longitude'] as double,
      );
      return {...station, 'distance': distance};
    }).toList();

    // Sort by distance ascending
    stationsWithDistance.sort((a, b) {
      final distA = a['distance'] as double;
      final distB = b['distance'] as double;
      return distA.compareTo(distB);
    });

    return stationsWithDistance;
  }

  // Show Add Emergency Contact modal
  void _showAddEmergencyContactModal() {
    final TextEditingController nameController = TextEditingController();
    final TextEditingController phoneController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
        ),
      ),
      builder: (context) {
        bool isSubmitting = false;

        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                padding: EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(20),
                    topRight: Radius.circular(20),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Add Emergency Contact',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: Colors.black87,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Icon(
                            Icons.close,
                            color: Colors.grey[700],
                            size: 24,
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: 24),

                    // Name field
                    Text(
                      'Name',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    SizedBox(height: 8),
                    TextField(
                      controller: nameController,
                      decoration: InputDecoration(
                        hintText: 'Enter contact name',
                        filled: true,
                        fillColor: Colors.grey[50],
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
                          borderSide: BorderSide(
                            color: Color(0xFF1E88E5),
                            width: 2,
                          ),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),

                    SizedBox(height: 16),

                    // Phone field
                    Text(
                      'Phone Number',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    SizedBox(height: 8),
                    TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        hintText: 'Enter phone number',
                        filled: true,
                        fillColor: Colors.grey[50],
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
                          borderSide: BorderSide(
                            color: Color(0xFF1E88E5),
                            width: 2,
                          ),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),

                    SizedBox(height: 24),

                    // Add button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                if (nameController.text.trim().isEmpty ||
                                    phoneController.text.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Please fill in all fields',
                                      ),
                                      backgroundColor: Colors.red[700],
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  return;
                                }

                                setModalState(() {
                                  isSubmitting = true;
                                });

                                try {
                                  final user =
                                      FirebaseAuth.instance.currentUser;
                                  if (user == null) {
                                    throw Exception('User not logged in');
                                  }

                                  // Get existing contacts from user's document
                                  final userDoc = await FirebaseFirestore
                                      .instance
                                      .collection('EmergencyContacts')
                                      .doc(user.uid)
                                      .get();

                                  List<dynamic> existingContacts = [];
                                  if (userDoc.exists) {
                                    existingContacts = List.from(
                                      userDoc.data()?['contacts'] ?? [],
                                    );
                                  }

                                  // Add new contact
                                  existingContacts.add({
                                    'name': nameController.text.trim(),
                                    'phone': phoneController.text.trim(),
                                    'createdAt': Timestamp.now(),
                                  });

                                  // Save to Firestore under user's document ID
                                  await FirebaseFirestore.instance
                                      .collection('EmergencyContacts')
                                      .doc(user.uid)
                                      .set({
                                        'userId': user.uid,
                                        'contacts': existingContacts,
                                        'updatedAt':
                                            FieldValue.serverTimestamp(),
                                      }, SetOptions(merge: true));

                                  if (mounted) {
                                    Navigator.pop(context);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Emergency contact added successfully',
                                        ),
                                        backgroundColor: Colors.green[700],
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Failed to add contact: ${e.toString()}',
                                        ),
                                        backgroundColor: Colors.red[700],
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                } finally {
                                  if (mounted) {
                                    setModalState(() {
                                      isSubmitting = false;
                                    });
                                  }
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF1E88E5),
                          padding: EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        child: isSubmitting
                            ? SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : Text(
                                'Add',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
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

  void _showTipDialog(double originalFare) {
    _showTipPaymentMethodSheet(originalFare);
  }

  Future<double> _getUserWalletBalance() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return 0.0;

    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .get();
      final data = userDoc.data();
      final balance = data?['walletBalance'];
      return balance is num ? balance.toDouble() : 0.0;
    } catch (_) {
      return 0.0;
    }
  }

  void _showTipPaymentMethodSheet(double originalFare) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(28),
            topRight: Radius.circular(28),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Container(
              margin: EdgeInsets.only(top: 12, bottom: 20),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            // Title
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'How would you like to tip?',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: Colors.black87,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Choose a payment method for your tip',
                    style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),

            SizedBox(height: 24),

            // Payment method options
            FutureBuilder<double>(
              future: _getUserWalletBalance(),
              builder: (context, snapshot) {
                final walletSubtitle =
                    snapshot.connectionState == ConnectionState.waiting
                    ? 'Balance: loading...'
                    : 'Balance: ₱${(snapshot.data ?? 0.0).toStringAsFixed(2)}';

                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      _buildTipPaymentOption(
                        title: 'Cash',
                        subtitle: 'Pay your tip in cash',
                        onTap: () {
                          Navigator.pop(context);
                          _showTipAmountSheet(originalFare, 'cash');
                        },
                      ),

                      SizedBox(height: 12),

                      _buildTipPaymentOption(
                        title: 'Online Payment',
                        subtitle: 'Choose QRPH, Maya or GCash',
                        onTap: () {
                          Navigator.pop(context);
                          _showOnlinePaymentMethodSheet(originalFare);
                        },
                      ),

                      SizedBox(height: 12),

                      _buildTipPaymentOption(
                        title: 'Xicar Wallet',
                        subtitle: walletSubtitle,
                        onTap: () {
                          Navigator.pop(context);
                          _showTipAmountSheet(originalFare, 'wallet');
                        },
                      ),
                    ],
                  ),
                );
              },
            ),

            SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  void _showOnlinePaymentMethodSheet(double originalFare) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(28),
            topRight: Radius.circular(28),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Container(
              margin: EdgeInsets.only(top: 12, bottom: 20),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            // Back button and title
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      Navigator.pop(context);
                      _showTipPaymentMethodSheet(originalFare);
                    },
                    child: Icon(
                      Icons.arrow_back_ios,
                      size: 20,
                      color: Colors.grey[700],
                    ),
                  ),
                  SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Select Payment Method',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Colors.black87,
                        ),
                      ),
                      Text(
                        'Choose your online payment option',
                        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            SizedBox(height: 24),

            // Online payment options
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  // QRPH
                  _buildTipPaymentOption(
                    title: 'QRPH',
                    subtitle: 'Scan QR code to pay',
                    onTap: () {
                      Navigator.pop(context);
                      _showTipAmountSheet(originalFare, 'qrph');
                    },
                  ),

                  SizedBox(height: 12),

                  // Maya
                  _buildTipPaymentOption(
                    title: 'Maya',
                    subtitle: 'Pay via Maya wallet',
                    onTap: () {
                      Navigator.pop(context);
                      _showTipAmountSheet(originalFare, 'maya');
                    },
                  ),

                  SizedBox(height: 12),

                  // GCash
                  _buildTipPaymentOption(
                    title: 'GCash',
                    subtitle: 'Pay via GCash app',
                    onTap: () {
                      Navigator.pop(context);
                      _showTipAmountSheet(originalFare, 'gcash');
                    },
                  ),
                ],
              ),
            ),

            SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildTipPaymentOption({
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey[200]!),
          borderRadius: BorderRadius.circular(16),
          color: Colors.white,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.black87,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 18,
              color: Colors.grey[400],
            ),
          ],
        ),
      ),
    );
  }

  void _showTipAmountSheet(double originalFare, String paymentMethod) {
    final TextEditingController tipController = TextEditingController(
      text: _tipAmount > 0 ? _tipAmount.toStringAsFixed(2) : '',
    );

    String getPaymentMethodLabel(String method) {
      switch (method) {
        case 'cash':
          return 'Cash';
        case 'qrph':
          return 'QRPH';
        case 'maya':
          return 'Maya';
        case 'gcash':
          return 'GCash';
        case 'wallet':
          return 'Xicar Wallet';
        default:
          return method;
      }
    }

    String getPaymentMethodIcon(String method) {
      switch (method) {
        case 'cash':
          return 'assets/images/cash-removebg-preview.png';
        case 'qrph':
          return 'assets/images/qrph.png';
        case 'maya':
          return 'assets/images/maya.png';
        case 'gcash':
          return 'assets/images/gcash.png';
        default:
          return 'assets/images/cash-removebg-preview.png';
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(28),
              topRight: Radius.circular(28),
            ),
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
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
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                      margin: EdgeInsets.only(bottom: 20),
                    ),
                  ),

                  // Title
                  Text(
                    _tipAmount > 0 ? 'Edit Tip Amount' : 'Enter Tip Amount',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: Colors.black87,
                    ),
                  ),

                  SizedBox(height: 8),

                  // Payment method chip
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.blue[50],
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.blue[200]!),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (paymentMethod == 'wallet')
                          Icon(
                            Icons.wallet_giftcard_rounded,
                            size: 18,
                            color: Colors.green[700],
                          )
                        else if (paymentMethod != 'cash')
                          Image.asset(
                            getPaymentMethodIcon(paymentMethod),
                            width: 18,
                            height: 18,
                            fit: BoxFit.contain,
                          )
                        else
                          Icon(
                            Icons.payments_outlined,
                            size: 18,
                            color: Colors.green[700],
                          ),
                        SizedBox(width: 8),
                        Text(
                          'Payment: ${getPaymentMethodLabel(paymentMethod)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.blue[700],
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 24),

                  // Fare information
                  Container(
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.grey[50],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey[200]!),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Original fare',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey[600],
                              ),
                            ),
                            Text(
                              '₱${originalFare.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey[800],
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 20),

                  // Tip amount input
                  Text(
                    'Tip Amount',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                  ),

                  SizedBox(height: 8),

                  TextField(
                    controller: tipController,
                    autofocus: true,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (value) {
                      setModalState(() {});
                    },
                    decoration: InputDecoration(
                      prefixText: '₱ ',
                      hintText: '0.00',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: Colors.grey[300]!),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: Colors.blue[600]!,
                          width: 2,
                        ),
                      ),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d+\.?\d{0,2}'),
                      ),
                    ],
                  ),

                  SizedBox(height: 20),

                  // Total summary
                  if (tipController.text.isNotEmpty)
                    Container(
                      padding: EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.green[50]!, Colors.green[100]!],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.green[200]!),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'New Total',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.green[700],
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                '₱${(originalFare + (double.tryParse(tipController.text) ?? 0)).toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.green[700],
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.green[200],
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '+₱${(double.tryParse(tipController.text) ?? 0).toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.green[900],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  SizedBox(height: 24),

                  // Action buttons
                  Row(
                    children: [
                      if (_tipAmount > 0)
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              setState(() {
                                _tipAmount = 0.0;
                                _tipPaymentMethod = 'cash';
                              });
                              _updateTipInFirestore(0.0);
                              Navigator.pop(context);
                            },
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: Colors.red[300]!),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: EdgeInsets.symmetric(vertical: 14),
                            ),
                            child: Text(
                              'Remove',
                              style: TextStyle(
                                color: Colors.red[600],
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      if (_tipAmount > 0) SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: () async {
                            final double? tip = double.tryParse(
                              tipController.text,
                            );
                            if (tip != null && tip >= 0) {
                              Navigator.pop(context);

                              // Handle payment based on method
                              if (paymentMethod == 'cash') {
                                // Cash payment - save immediately
                                setState(() {
                                  _tipAmount = tip;
                                  _tipPaymentMethod = paymentMethod;
                                });
                                await _updateTipInFirestore(tip);

                                if (tip > 0) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Tip of ₱${tip.toStringAsFixed(2)} added via Cash! New total: ₱${(originalFare + tip).toStringAsFixed(2)}',
                                      ),
                                      backgroundColor: Colors.green[700],
                                      behavior: SnackBarBehavior.floating,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      duration: Duration(seconds: 4),
                                    ),
                                  );
                                }
                              } else if (paymentMethod == 'wallet') {
                                // Wallet payment - check balance and deduct
                                await _processTipWalletPayment(
                                  tip,
                                  originalFare,
                                  paymentMethod,
                                );
                              } else {
                                // Online payment (qrph, maya, gcash) - create payment
                                await _processTipOnlinePayment(
                                  tip,
                                  originalFare,
                                  paymentMethod,
                                );
                              }
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green[700],
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: EdgeInsets.symmetric(vertical: 14),
                            elevation: 0,
                          ),
                          child: Text(
                            _tipAmount > 0 ? 'Update Tip' : 'Add Tip',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Process and save tip
  void _processTip(String tipText, double originalFare) {
    final double? tip = double.tryParse(tipText);
    if (tip != null && tip >= 0) {
      setState(() {
        _tipAmount = tip;
      });
      _updateTipInFirestore(tip);

      if (tip > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Tip of ₱${tip.toStringAsFixed(2)} added! New total: ₱${(originalFare + tip).toStringAsFixed(2)}',
            ),
            backgroundColor: Colors.green[700],
            duration: Duration(seconds: 3),
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter a valid tip amount'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Update tip amount in Firestore
  Future<void> _updateTipInFirestore(double tip) async {
    try {
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .update({
            'tipAmount': tip,
            'tipPaymentMethod': _tipPaymentMethod,
            'totalAmount': _bookingFare + tip,
            'lastUpdated': FieldValue.serverTimestamp(),
          });
    } catch (e) {}
  }

  // Handle tip payment via Xicar Wallet
  Future<void> _processTipWalletPayment(
    double tip,
    double originalFare,
    String paymentMethod,
  ) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('User not authenticated'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    try {
      // Show loading dialog
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => Center(child: CircularProgressIndicator()),
      );

      // Get user's wallet balance
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .get();

      final rawWalletBalance = userDoc.data()?['walletBalance'];
      final walletBalance = rawWalletBalance is num
          ? rawWalletBalance.toDouble()
          : 0.0;

      Navigator.pop(context); // Close loading dialog

      // Check if wallet has sufficient balance
      if (walletBalance < tip) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Insufficient wallet balance. Available: ₱${walletBalance.toStringAsFixed(2)}',
            ),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      // Show confirmation dialog
      bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Confirm Wallet Payment'),
          content: Text(
            'Wallet balance: ₱${walletBalance.toStringAsFixed(2)}\n\n'
            'Deduct ₱${tip.toStringAsFixed(2)} from your wallet for this tip?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[700],
              ),
              child: Text('Confirm'),
            ),
          ],
        ),
      );

      if (confirmed == true) {
        // Deduct from wallet and update booking
        await FirebaseFirestore.instance.runTransaction((transaction) async {
          final userRef = FirebaseFirestore.instance
              .collection('users')
              .doc(userId);
          final bookingRef = FirebaseFirestore.instance
              .collection('bookings')
              .doc(widget.bookingId);

          // Update wallet balance
          transaction.update(userRef, {'walletBalance': walletBalance - tip});

          // Update booking with tip
          transaction.update(bookingRef, {
            'tipAmount': tip,
            'tipPaymentMethod': paymentMethod,
            'totalAmount': _bookingFare + tip,
            'tipPaymentStatus': 'completed', // Mark as completed for wallet
            'lastUpdated': FieldValue.serverTimestamp(),
          });
        });

        // Update local state
        setState(() {
          _tipAmount = tip;
          _tipPaymentMethod = paymentMethod;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Tip of ₱${tip.toStringAsFixed(2)} deducted from wallet! New total: ₱${(originalFare + tip).toStringAsFixed(2)}',
            ),
            backgroundColor: Colors.green[700],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            duration: Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error processing wallet payment: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Handle tip payment via online methods (QRPH, Maya, GCash)
  Future<void> _processTipOnlinePayment(
    double tip,
    double originalFare,
    String paymentMethod,
  ) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('User not authenticated'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    var loadingShown = false;
    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
      loadingShown = true;

      // Create a payment record in Firestore
      final paymentDocRef = FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .collection('tipPayments')
          .doc();

      await paymentDocRef.set({
        'tipAmount': tip,
        'paymentMethod': paymentMethod,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'userId': userId,
      });

      // ELLIECODE
      // Tip → Xendit (same as the ride payment). GCash/Maya = e-wallet redirect,
      // QRPh = QR string.
      final apiKey = await ApiConfig.getPaymentApiKey();
      final isQrph = paymentMethod == 'qrph';
      final ewalletType = paymentMethod == 'gcash' ? 'GCASH' : 'PAYMAYA';
      final path = isQrph
          ? '/api/payments/create-qr-payment'
          : '/api/payments/create-ewallet-payment';

      debugPrint(
        '[TIP_PAYMENT] Creating Xendit tip payment method=$paymentMethod',
      );
      final response = await http.post(
        Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}$path'),
        headers: {'Content-Type': 'application/json', 'x-api-key': apiKey},
        body: jsonEncode({
          'amount': tip,
          'orderId': 'tip_${widget.bookingId}_${paymentDocRef.id}',
          'userId': userId,
          if (!isQrph) 'ewalletType': ewalletType,
          'description': 'XICAR Driver Tip',
          'app': 'user',
          'metadata': {
            'type': 'tip',
            'userId': userId,
            'bookingId': widget.bookingId,
          },
        }),
      );

      if (loadingShown && mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
        loadingShown = false;
      }

      if (response.statusCode != 200) {
        Map<String, dynamic> errorBody = {};
        try {
          errorBody = jsonDecode(response.body);
        } catch (_) {}
        throw Exception(
          errorBody['message'] ??
              errorBody['error'] ??
              'Failed to create tip payment',
        );
      }

      final data = Map<String, dynamic>.from(jsonDecode(response.body));
      if (data['success'] != true) {
        throw Exception(data['error'] ??
            data['message'] ??
            'Failed to create tip payment');
      }
      final paymentId =
          (data['payment_id'] ??
                  data['paymentId'] ??
                  data['qr_id'] ??
                  data['reference_id'] ??
                  '')
              .toString();
      final paymentUrl =
          (data['payment_url'] ?? data['paymentUrl'] ?? '').toString();
      final qrString =
          (data['qr_string'] ?? data['qrString'] ?? '').toString();

      if (paymentId.isEmpty || (paymentUrl.isEmpty && qrString.isEmpty)) {
        throw Exception('Tip payment did not return a payment URL or QR code.');
      }

      await paymentDocRef.set({
        'paymentId': paymentId,
        'provider': isQrph ? 'xendit_qrph' : 'xendit_$ewalletType'.toLowerCase(),
        'status': 'created',
        'chargeId': paymentId,
        'qrId': data['qr_id'] ?? data['qrId'],
        'hasPaymentUrl': paymentUrl.isNotEmpty,
        'hasQrString': qrString.isNotEmpty,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final paid = qrString.isNotEmpty
          ? await _showTipQrPaymentDialog(
              qrString: qrString,
              paymentId: paymentId,
              tip: tip,
              paymentMethod: paymentMethod,
            )
          : await _showTipPaymentWebView(
              paymentUrl: paymentUrl,
              paymentId: paymentId,
              tip: tip,
              paymentMethod: paymentMethod,
            );

      if (!paid) {
        await paymentDocRef.set({
          'status': 'pending',
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Tip payment is not confirmed yet.'),
            backgroundColor: Colors.orange[700],
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final bookingRef = FirebaseFirestore.instance
            .collection('bookings')
            .doc(widget.bookingId);
        transaction.update(bookingRef, {
          'tipAmount': tip,
          'tipPaymentMethod': paymentMethod,
          'tipPaymentStatus': 'completed',
          'tipPaymentId': paymentId,
          'totalAmount': _bookingFare + tip,
          'lastUpdated': FieldValue.serverTimestamp(),
        });
        transaction.update(paymentDocRef, {
          'status': 'completed',
          'paidAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      if (!mounted) return;
      setState(() {
        _tipAmount = tip;
        _tipPaymentMethod = paymentMethod;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Tip of ₱${tip.toStringAsFixed(2)} added! New total: ₱${(originalFare + tip).toStringAsFixed(2)}',
          ),
          backgroundColor: Colors.green[700],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    } catch (e) {
      if (loadingShown && mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error processing payment: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<bool> _checkTipPaymentStatus(
    String paymentId,
    String paymentMethod,
  ) async {
    try {
      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http
          .get(
            Uri.parse(
              '${ApiConfig.XICAR_PAYMENT_URL}/api/maya/checkout/$paymentId',
            ),
            headers: {'Content-Type': 'application/json', 'x-api-key': apiKey},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) return false;
      final data = jsonDecode(response.body);
      final status = (data['status'] ?? data['paymentStatus'] ?? '')
          .toString()
          .toUpperCase();
      debugPrint(
        '[TIP_PAYMENT] status paymentId=$paymentId method=$paymentMethod status=$status',
      );
      return status == 'PAYMENT_SUCCESS' ||
          status == 'SUCCESS' ||
          status == 'AUTHORIZED' ||
          status == 'PAID' ||
          status == 'COMPLETED' ||
          status == 'CAPTURED';
    } catch (e) {
      debugPrint('[TIP_PAYMENT] status check error: $e');
      return false;
    }
  }

  Future<bool> _showTipPaymentWebView({
    required String paymentUrl,
    required String paymentId,
    required double tip,
    required String paymentMethod,
  }) async {
    bool success = false;
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final url = request.url.toLowerCase();
            if (url.contains('success') ||
                url.contains('/maya/checkout/success')) {
              success = true;
              Navigator.of(context, rootNavigator: true).pop();
              return NavigationDecision.prevent;
            }
            if (url.contains('failed') ||
                url.contains('failure') ||
                url.contains('cancel')) {
              Navigator.of(context, rootNavigator: true).pop();
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse(paymentUrl));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.92,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Pay Tip ₱${tip.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: WebViewWidget(controller: controller)),
          ],
        ),
      ),
    );

    if (success) return true;
    for (var i = 0; i < 12; i++) {
      final paid = await _checkTipPaymentStatus(paymentId, paymentMethod);
      if (paid) return true;
      await Future.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  Future<bool> _showTipQrPaymentDialog({
    required String qrString,
    required String paymentId,
    required double tip,
    required String paymentMethod,
  }) async {
    bool paid = false;
    bool polling = true;
    final title = paymentMethod == 'gcash' ? 'GCash QR Tip' : 'QRPH Tip';

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        var started = false;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            if (!started) {
              started = true;
              Future.microtask(() async {
                for (var i = 0; polling && i < 90; i++) {
                  await Future.delayed(const Duration(seconds: 2));
                  if (!polling) break;
                  final ok = await _checkTipPaymentStatus(
                    paymentId,
                    paymentMethod,
                  );
                  if (ok) {
                    paid = true;
                    polling = false;
                    if (dialogContext.mounted)
                      Navigator.of(dialogContext).pop();
                    break;
                  }
                }
              });
            }

            return Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            polling = false;
                            Navigator.of(dialogContext).pop();
                          },
                        ),
                      ],
                    ),
                    Text('Amount: ₱${tip.toStringAsFixed(2)}'),
                    const SizedBox(height: 16),
                    QrImageView(
                      data: qrString,
                      version: QrVersions.auto,
                      size: 220,
                      backgroundColor: Colors.white,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: const [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Text('Waiting for payment...'),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    return paid;
  }

  Widget _buildCircleButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.teal[100],
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.teal[700], size: 24),
          ),
          if (label.isNotEmpty) ...[
            SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: Colors.grey[700]),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // UI build silently
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(widget.pickupLat, widget.pickupLng),
              zoom: 18, // 45% zoomed in - shows both pickup and destination
            ),
            markers: _markers,
            polylines: _polylines,
            circles: _circles,
            onCameraMoveStarted: () {
              // Camera moved by the user (not by our follow logic) — back off
              // auto-follow for a few seconds so we don't fight their panning.
              if (!_isProgrammaticCameraMove) {
                _lastManualPan = DateTime.now();
              }
            },
            onCameraMove: (CameraPosition position) {
              _currentZoom = position.zoom;
            },
            onMapCreated: (controller) {
              _mapController = controller;

              // Draw searching route and update rider markers when map is ready
              if (_isSearching) {
                _updateAllRidersMarkers();
              }

              // Smoothly zoom to show both pickup and destination after map is ready
              // Use longer delay to ensure map is fully initialized
              Future.delayed(Duration(milliseconds: 1000), () {
                if (mounted) {
                  _adjustCameraToBounds();
                }
              });
            },
            // Use the native Google Maps blue dot for the user's location
            // (client preference). The custom-marker code path is gated on
            // _userLocationIcon being non-null — _loadUserLocationIcon() now
            // intentionally leaves it null so no custom marker is ever added.
            // ELLIECODE — hide the user blue dot once the trip is in transit so the
            // map focuses only on the driver's car icon.
            myLocationEnabled: !_isInTransitStatus(),
            myLocationButtonEnabled: false,
            // Hide POI labels (Gaisano, Mactan, etc.)
            mapType: MapType.normal,
            buildingsEnabled: false,
            compassEnabled: false,
            trafficEnabled: false,
            zoomControlsEnabled: false, // Hide default zoom controls
            mapToolbarEnabled: false, // Hide default map toolbar
            rotateGesturesEnabled: false, // Prevent rotation like Grab/Maxim
            tiltGesturesEnabled: false, // Prevent tilt
          ),

          // Top bar
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 16,
            right: 16,
            child: Container(
              padding: EdgeInsets.fromLTRB(6, 6, 16, 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 24,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  // Back button
                  GestureDetector(
                    onTap: () {
                      // Just pop back to whatever screen pushed us (usually the
                      // home screen with the fare computation still on it).
                      // The white Scaffold background prevents the black GL
                      // flash during the pop animation.
                      final nav = Navigator.of(context);
                      if (nav.canPop()) {
                        nav.pop();
                      } else {
                        nav.pushNamedAndRemoveUntil('/home', (route) => false);
                      }
                    },
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.arrow_back_rounded,
                        color: Color(0xFF374151),
                        size: 20,
                      ),
                    ),
                  ),
                  SizedBox(width: 12),
                  // Status section
                  Expanded(
                    child: Row(
                      children: [
                        if (_isSearching) ...[
                          // Animated dot indicator
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: Color(0xFF22C55E),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0xFF22C55E).withOpacity(0.4),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _isSearching
                                    ? 'Finding your driver'
                                    : 'Driver found',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF111827),
                                  letterSpacing: -0.3,
                                ),
                              ),
                              if (_isSearching)
                                Padding(
                                  padding: EdgeInsets.only(top: 2),
                                  child: Text(
                                    'Searching nearby drivers...',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF9CA3AF),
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

                  // RIGHT SIDE - Cancel Ride Button (only show when rider is found AND not picked up yet)
                  if (!_isSearching &&
                      _riderData != null &&
                      _bookingStatus != 'picked_up' &&
                      _bookingStatus != 'in_progress')
                    GestureDetector(
                      onTap: _cancelBooking,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                      ),
                    )
                  else if (_isSearching)
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(Color(0xFF6366F1)),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Bottom collapsible section
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _isTripSummaryExpanded = !_isTripSummaryExpanded;
                });
              },
              onVerticalDragUpdate: (details) {
                // Swipe down to collapse (positive delta)
                if (details.delta.dy > 5 && _isTripSummaryExpanded) {
                  setState(() {
                    _isTripSummaryExpanded = false;
                  });
                }
                // Swipe up to expand (negative delta)
                else if (details.delta.dy < -5 && !_isTripSummaryExpanded) {
                  setState(() {
                    _isTripSummaryExpanded = true;
                  });
                }
              },
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.15),
                      blurRadius: 20,
                      offset: Offset(0, -5),
                    ),
                  ],
                ),
                child: AnimatedSize(
                  duration: Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                  child: Container(
                    constraints: BoxConstraints(
                      maxHeight: _isTripSummaryExpanded ? 500 : 140,
                    ),
                    child: SingleChildScrollView(
                      physics: _isTripSummaryExpanded
                          ? BouncingScrollPhysics()
                          : NeverScrollableScrollPhysics(),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Drag handle
                          Container(
                            margin: EdgeInsets.only(top: 12, bottom: 8),
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.grey[400],
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),

                          // ALWAYS show Fare and Time at top when searching
                          if (_isSearching)
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: 12,
                                left: 20,
                                right: 20,
                                top: 8,
                              ),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: ThemeService.c50,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: ThemeService.c200,
                                    width: 1.5,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    // Estimated Time
                                    Icon(
                                      Icons.access_time,
                                      color: ThemeService.c700,
                                      size: 18,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      widget.estimatedTime,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: ThemeService.c900,
                                      ),
                                    ),
                                    SizedBox(width: 20),
                                    Container(
                                      height: 20,
                                      width: 1.5,
                                      color: ThemeService.c300,
                                    ),
                                    SizedBox(width: 20),
                                    // Fare
                                    Icon(
                                      Icons.payments,
                                      color: Colors.green[700],
                                      size: 18,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      '₱${widget.fare.round()}',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green[700],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // Collapsed state indicator
                          if (!_isTripSummaryExpanded)
                            _isSearching
                                ? Padding(
                                    padding: EdgeInsets.only(
                                      bottom: 16,
                                      left: 20,
                                      right: 20,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.search,
                                          color: ThemeService.c600,
                                          size: 20,
                                        ),
                                        SizedBox(width: 8),
                                        Text(
                                          'Searching for riders...',
                                          style: TextStyle(
                                            color: Colors.grey[700],
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : _buildCollapsedDriverSummary(),

                          // Expandable content
                          if (_isTripSummaryExpanded) ...[
                            if (_isSearching) ...[
                              // Trip details when searching
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 12,
                                ),
                                child: Container(
                                  padding: EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.grey[50],
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.grey[200]!,
                                    ),
                                  ),
                                  child: IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        // Timeline column (dots + line)
                                        Column(
                                          children: [
                                            // Green dot
                                            Container(
                                              width: 14,
                                              height: 14,
                                              decoration: BoxDecoration(
                                                color: Colors.green,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.green[100]!,
                                                  width: 3,
                                                ),
                                              ),
                                            ),
                                            // Continuous dashed line
                                            Expanded(
                                              child: Container(
                                                width: 2,
                                                margin: EdgeInsets.symmetric(
                                                  vertical: 4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.grey[300],
                                                  borderRadius:
                                                      BorderRadius.circular(1),
                                                ),
                                              ),
                                            ),
                                            // Stops dots + lines
                                            ...List.generate(
                                              widget.stops.length,
                                              (index) {
                                                return Column(
                                                  children: [
                                                    Container(
                                                      width: 12,
                                                      height: 12,
                                                      decoration: BoxDecoration(
                                                        color: Colors.orange,
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: Colors
                                                              .orange[100]!,
                                                          width: 2.5,
                                                        ),
                                                      ),
                                                    ),
                                                    Container(
                                                      width: 2,
                                                      height: 40,
                                                      margin:
                                                          EdgeInsets.symmetric(
                                                            vertical: 4,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.grey[300],
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              1,
                                                            ),
                                                      ),
                                                    ),
                                                  ],
                                                );
                                              },
                                            ),
                                            // Red dot
                                            Container(
                                              width: 14,
                                              height: 14,
                                              decoration: BoxDecoration(
                                                color: Colors.red,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.red[100]!,
                                                  width: 3,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        SizedBox(width: 14),
                                        // Address column
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              // Pickup
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'PICKUP',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.green[700],
                                                      letterSpacing: 1.2,
                                                    ),
                                                  ),
                                                  SizedBox(height: 3),
                                                  Text(
                                                    widget.pickupLocation,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Colors.grey[900],
                                                      height: 1.3,
                                                    ),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ),
                                              // Stops
                                              ...List.generate(widget.stops.length, (
                                                index,
                                              ) {
                                                return Padding(
                                                  padding: EdgeInsets.symmetric(
                                                    vertical: 8,
                                                  ),
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        'STOP ${index + 1}',
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: Colors
                                                              .orange[700],
                                                          letterSpacing: 1.2,
                                                        ),
                                                      ),
                                                      SizedBox(height: 3),
                                                      Text(
                                                        index <
                                                                widget
                                                                    .stopAddresses
                                                                    .length
                                                            ? widget
                                                                  .stopAddresses[index]
                                                            : 'Stop ${index + 1}',
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color:
                                                              Colors.grey[900],
                                                          height: 1.3,
                                                        ),
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              }),
                                              // Destination
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'DROP-OFF',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.red[700],
                                                      letterSpacing: 1.2,
                                                    ),
                                                  ),
                                                  SizedBox(height: 3),
                                                  Text(
                                                    widget.destination,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Colors.grey[900],
                                                      height: 1.3,
                                                    ),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),

                              // Cancel button
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 8,
                                ),
                                child: SizedBox(
                                  width: double.infinity,
                                  height: 50,
                                  child: ElevatedButton(
                                    onPressed: () async {
                                      // Show confirmation dialog before cancelling
                                      final shouldCancel = await showDialog<bool>(
                                        context: context,
                                        builder: (context) => AlertDialog(
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                          title: Row(
                                            children: [
                                              Icon(
                                                Icons.warning_amber_rounded,
                                                color: Colors.orange[700],
                                                size: 28,
                                              ),
                                              SizedBox(width: 12),
                                              Text('Cancel Ride?'),
                                            ],
                                          ),
                                          content: Text(
                                            'Are you sure you want to cancel this ride? We\'re still looking for a driver for you.',
                                            style: TextStyle(
                                              fontSize: 15,
                                              color: Colors.grey[700],
                                            ),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, false),
                                              child: Text(
                                                'Keep Searching',
                                                style: TextStyle(
                                                  color: Colors.grey[600],
                                                ),
                                              ),
                                            ),
                                            ElevatedButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, true),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor:
                                                    Colors.red[600],
                                                foregroundColor: Colors.white,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                              ),
                                              child: Text('Yes, Cancel'),
                                            ),
                                          ],
                                        ),
                                      );

                                      if (shouldCancel == true) {
                                        _cancelBooking();
                                      }
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.red[600],
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: Text(
                                      'Cancel Ride',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ] else if (_riderData != null) ...[
                              // Clean driver details layout
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 16),
                                child: Column(
                                  children: [
                                    // Status banner
                                    Container(
                                      width: double.infinity,
                                      padding: EdgeInsets.symmetric(
                                        vertical: 10,
                                      ),
                                      margin: EdgeInsets.only(
                                        top: 8,
                                        bottom: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            (_bookingStatus == 'picked_up' ||
                                                _bookingStatus == 'in_progress')
                                            ? Color(0xFF059669).withOpacity(0.1)
                                            : ThemeService.c50,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        (_bookingStatus == 'picked_up' ||
                                                _bookingStatus == 'in_progress')
                                            ? 'Heading to destination'
                                            : 'Arriving in ${_estimatedTimeToPickup.toLowerCase()}',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color:
                                              (_bookingStatus == 'picked_up' ||
                                                  _bookingStatus ==
                                                      'in_progress')
                                              ? Color(0xFF059669)
                                              : ThemeService.c700,
                                        ),
                                      ),
                                    ),

                                    // Main card
                                    Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(
                                              0.06,
                                            ),
                                            blurRadius: 12,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Column(
                                        children: [
                                          // ── Driver info header ──
                                          Padding(
                                            padding: EdgeInsets.fromLTRB(
                                              16,
                                              16,
                                              16,
                                              12,
                                            ),
                                            child: Row(
                                              children: [
                                                // Profile picture
                                                Container(
                                                  width: 56,
                                                  height: 56,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color: ThemeService.c200,
                                                      width: 2,
                                                    ),
                                                  ),
                                                  child: ClipOval(
                                                    child:
                                                        (_riderData?['profileImage']
                                                                ?.isNotEmpty ==
                                                            true)
                                                        ? Image.network(
                                                            _riderData?['profileImage'] ??
                                                                '',
                                                            fit: BoxFit.cover,
                                                            errorBuilder:
                                                                (
                                                                  _,
                                                                  __,
                                                                  ___,
                                                                ) => Container(
                                                                  color: Colors
                                                                      .grey[100],
                                                                  child: Icon(
                                                                    Icons
                                                                        .person,
                                                                    size: 30,
                                                                    color: Colors
                                                                        .grey[400],
                                                                  ),
                                                                ),
                                                          )
                                                        : Container(
                                                            color: Colors
                                                                .grey[100],
                                                            child: Icon(
                                                              Icons.person,
                                                              size: 30,
                                                              color: Colors
                                                                  .grey[400],
                                                            ),
                                                          ),
                                                  ),
                                                ),
                                                SizedBox(width: 12),
                                                // Name + rating + vehicle
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Row(
                                                        children: [
                                                          Flexible(
                                                            child: Text(
                                                              _riderData?['name'] ??
                                                                  'Driver',
                                                              style: TextStyle(
                                                                fontSize: 17,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: Color(
                                                                  0xFF1A1A2E,
                                                                ),
                                                              ),
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                            ),
                                                          ),
                                                          SizedBox(width: 6),
                                                          FutureBuilder<
                                                            DocumentSnapshot
                                                          >(
                                                            future: FirebaseFirestore
                                                                .instance
                                                                .collection(
                                                                  'bookings',
                                                                )
                                                                .doc(
                                                                  widget
                                                                      .bookingId,
                                                                )
                                                                .get(),
                                                            builder: (context, snapshot) {
                                                              double rating =
                                                                  5.0;
                                                              try {
                                                                if (snapshot
                                                                        .hasData &&
                                                                    snapshot.data !=
                                                                        null) {
                                                                  final data =
                                                                      snapshot.data!
                                                                              .data()
                                                                          as Map<
                                                                            String,
                                                                            dynamic
                                                                          >?;
                                                                  final rawRating =
                                                                      data?['driverRating'];
                                                                  final dr =
                                                                      (rawRating !=
                                                                              null &&
                                                                          rawRating >
                                                                              0)
                                                                      ? rawRating
                                                                      : (_riderData?['rating'] ??
                                                                            5.0);
                                                                  rating =
                                                                      (dr is int)
                                                                      ? dr.toDouble()
                                                                      : (dr as double?) ??
                                                                            5.0;
                                                                }
                                                              } catch (_) {
                                                                final fb =
                                                                    _riderData?['rating'] ??
                                                                    5.0;
                                                                rating =
                                                                    (fb is int)
                                                                    ? fb.toDouble()
                                                                    : (fb as double?) ??
                                                                          5.0;
                                                              }
                                                              return Container(
                                                                padding:
                                                                    EdgeInsets.symmetric(
                                                                      horizontal:
                                                                          6,
                                                                      vertical:
                                                                          2,
                                                                    ),
                                                                decoration: BoxDecoration(
                                                                  color: Colors
                                                                      .amber[50],
                                                                  borderRadius:
                                                                      BorderRadius.circular(
                                                                        6,
                                                                      ),
                                                                ),
                                                                child: Row(
                                                                  mainAxisSize:
                                                                      MainAxisSize
                                                                          .min,
                                                                  children: [
                                                                    Icon(
                                                                      Icons
                                                                          .star_rounded,
                                                                      size: 14,
                                                                      color: Colors
                                                                          .amber[600],
                                                                    ),
                                                                    SizedBox(
                                                                      width: 2,
                                                                    ),
                                                                    Text(
                                                                      rating
                                                                          .toStringAsFixed(
                                                                            1,
                                                                          ),
                                                                      style: TextStyle(
                                                                        fontSize:
                                                                            12,
                                                                        fontWeight:
                                                                            FontWeight.w700,
                                                                        color: Colors
                                                                            .amber[800],
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              );
                                                            },
                                                          ),
                                                        ],
                                                      ),
                                                      SizedBox(height: 4),
                                                      // Vehicle model + color
                                                      FutureBuilder<
                                                        DocumentSnapshot
                                                      >(
                                                        future: FirebaseFirestore
                                                            .instance
                                                            .collection(
                                                              'bookings',
                                                            )
                                                            .doc(
                                                              widget.bookingId,
                                                            )
                                                            .get(),
                                                        builder: (context, snapshot) {
                                                          final vehicleColor =
                                                              snapshot.data?.get(
                                                                'vehicleColor',
                                                              ) ??
                                                              _riderData?['color'] ??
                                                              '';
                                                          final carModel =
                                                              _riderData?['carModel'] ??
                                                              'Vehicle';
                                                          final colorStr =
                                                              vehicleColor
                                                                  .toString()
                                                                  .isNotEmpty
                                                              ? ' · $vehicleColor'
                                                              : '';
                                                          return Text(
                                                            '$carModel$colorStr',
                                                            style: TextStyle(
                                                              fontSize: 13,
                                                              color: Colors
                                                                  .grey[600],
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w500,
                                                            ),
                                                          );
                                                        },
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                // Plate + body number
                                                Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.end,
                                                  children: [
                                                    Container(
                                                      padding:
                                                          EdgeInsets.symmetric(
                                                            horizontal: 10,
                                                            vertical: 5,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Color(
                                                          0xFF1A1A2E,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              6,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        _riderData?['plateNumber'] ??
                                                            'N/A',
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          letterSpacing: 1,
                                                        ),
                                                      ),
                                                    ),
                                                    if ((_riderData?['bodyNumber'] ??
                                                            '')
                                                        .toString()
                                                        .isNotEmpty)
                                                      Padding(
                                                        padding:
                                                            EdgeInsets.only(
                                                              top: 4,
                                                            ),
                                                        child: Container(
                                                          padding:
                                                              EdgeInsets.symmetric(
                                                                horizontal: 8,
                                                                vertical: 4,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: ThemeService
                                                                .c600,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  6,
                                                                ),
                                                          ),
                                                          child: Text(
                                                            '#${_riderData!['bodyNumber']}',
                                                            style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),

                                          // ── Action buttons ──
                                          Container(
                                            decoration: BoxDecoration(
                                              border: Border(
                                                top: BorderSide(
                                                  color: Colors.grey[100]!,
                                                  width: 1,
                                                ),
                                                bottom: BorderSide(
                                                  color: Colors.grey[100]!,
                                                  width: 1,
                                                ),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                // Message
                                                Expanded(
                                                  child: GestureDetector(
                                                    onTap: () {
                                                      if (_riderData != null) {
                                                        Navigator.push(
                                                          context,
                                                          MaterialPageRoute(
                                                            builder: (context) => MessagesScreen(
                                                              booking: {
                                                                'bookingId': widget
                                                                    .bookingId,
                                                                'id': widget
                                                                    .bookingId,
                                                                'pickupLocation':
                                                                    widget
                                                                        .pickupLocation,
                                                                'destination':
                                                                    widget
                                                                        .destination,
                                                              },
                                                              riderData:
                                                                  _riderData!,
                                                            ),
                                                          ),
                                                        );
                                                      }
                                                    },
                                                    child: Container(
                                                      padding:
                                                          EdgeInsets.symmetric(
                                                            vertical: 12,
                                                          ),
                                                      child: Column(
                                                        children: [
                                                          Icon(
                                                            Icons
                                                                .chat_bubble_outline_rounded,
                                                            size: 20,
                                                            color: Colors
                                                                .grey[700],
                                                          ),
                                                          SizedBox(height: 4),
                                                          Text(
                                                            'Message',
                                                            style: TextStyle(
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: Colors
                                                                  .grey[700],
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  width: 1,
                                                  height: 40,
                                                  color: Colors.grey[100],
                                                ),
                                                // Call
                                                Expanded(
                                                  child: GestureDetector(
                                                    onTap: () async {
                                                      final phoneNumber =
                                                          (_riderData?['phone'] ??
                                                                  '')
                                                              .toString();
                                                      if (phoneNumber.isEmpty)
                                                        return;
                                                      final sanitized =
                                                          phoneNumber
                                                              .replaceAll(
                                                                RegExp(
                                                                  r'[^0-9+]',
                                                                ),
                                                                '',
                                                              );
                                                      if (sanitized.isEmpty)
                                                        return;
                                                      final phoneUri = Uri(
                                                        scheme: 'tel',
                                                        path: sanitized,
                                                      );
                                                      bool ok = false;
                                                      try {
                                                        ok = await launchUrl(
                                                          phoneUri,
                                                          mode: LaunchMode
                                                              .platformDefault,
                                                        );
                                                      } catch (_) {}
                                                      if (!ok) {
                                                        try {
                                                          ok = await launchUrl(
                                                            phoneUri,
                                                            mode: LaunchMode
                                                                .externalApplication,
                                                          );
                                                        } catch (_) {}
                                                      }
                                                      if (!ok) {
                                                        await Clipboard.setData(
                                                          ClipboardData(
                                                            text: phoneNumber,
                                                          ),
                                                        );
                                                        if (!mounted) return;
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        ).showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                              'No dialer — copied: $phoneNumber',
                                                            ),
                                                            duration: Duration(
                                                              seconds: 2,
                                                            ),
                                                            backgroundColor:
                                                                Colors
                                                                    .green[600],
                                                            behavior:
                                                                SnackBarBehavior
                                                                    .floating,
                                                          ),
                                                        );
                                                      }
                                                    },
                                                    child: Container(
                                                      padding:
                                                          EdgeInsets.symmetric(
                                                            vertical: 12,
                                                          ),
                                                      child: Column(
                                                        children: [
                                                          Icon(
                                                            Icons
                                                                .phone_outlined,
                                                            size: 20,
                                                            color: Colors
                                                                .green[600],
                                                          ),
                                                          SizedBox(height: 4),
                                                          Text(
                                                            'Call',
                                                            style: TextStyle(
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: Colors
                                                                  .green[600],
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  width: 1,
                                                  height: 40,
                                                  color: Colors.grey[100],
                                                ),
                                                // Safety
                                                Expanded(
                                                  child: GestureDetector(
                                                    onTap: () =>
                                                        _showSafetyHubModal(),
                                                    child: Container(
                                                      padding:
                                                          EdgeInsets.symmetric(
                                                            vertical: 12,
                                                          ),
                                                      child: Column(
                                                        children: [
                                                          Icon(
                                                            Icons
                                                                .shield_outlined,
                                                            size: 20,
                                                            color: Color(
                                                              0xFF1E88E5,
                                                            ),
                                                          ),
                                                          SizedBox(height: 4),
                                                          Text(
                                                            'Safety',
                                                            style: TextStyle(
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: Color(
                                                                0xFF1E88E5,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  width: 1,
                                                  height: 40,
                                                  color: Colors.grey[100],
                                                ),
                                                // Share
                                                Expanded(
                                                  child: GestureDetector(
                                                    onTap: () {
                                                      final shareText =
                                                          '🚗 Xicar Ride Details\n📍 Pickup: ${widget.pickupLocation}\n📍 Drop-off: ${widget.destination}\n👤 Driver: ${_riderData?['name'] ?? 'N/A'}\n🚙 ${_riderData?['carModel'] ?? 'N/A'} (${_riderData?['plateNumber'] ?? 'N/A'})\n💰 Fare: ₱${_bookingFare > 0 ? _bookingFare.toStringAsFixed(0) : '0'}\n📍 TRACK: ${_trackingUrl ?? 'Generating...'}\nRide with Xicar!';
                                                      final box =
                                                          context.findRenderObject()
                                                              as RenderBox?;
                                                      Share.share(
                                                        shareText,
                                                        sharePositionOrigin:
                                                            box != null
                                                            ? box.localToGlobal(
                                                                    Offset.zero,
                                                                  ) &
                                                                  box.size
                                                            : Rect.fromLTWH(
                                                                0,
                                                                0,
                                                                MediaQuery.of(
                                                                  context,
                                                                ).size.width,
                                                                80,
                                                              ),
                                                      );
                                                    },
                                                    child: Container(
                                                      padding:
                                                          EdgeInsets.symmetric(
                                                            vertical: 12,
                                                          ),
                                                      child: Column(
                                                        children: [
                                                          Icon(
                                                            Icons
                                                                .share_outlined,
                                                            size: 20,
                                                            color: ThemeService
                                                                .c600,
                                                          ),
                                                          SizedBox(height: 4),
                                                          Text(
                                                            'Share',
                                                            style: TextStyle(
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color:
                                                                  ThemeService
                                                                      .c600,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),

                                          // ── Route info ──
                                          Padding(
                                            padding: EdgeInsets.fromLTRB(
                                              16,
                                              14,
                                              16,
                                              0,
                                            ),
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                // Route dots
                                                Padding(
                                                  padding: EdgeInsets.only(
                                                    top: 2,
                                                  ),
                                                  child: Column(
                                                    children: [
                                                      Container(
                                                        width: 10,
                                                        height: 10,
                                                        decoration:
                                                            BoxDecoration(
                                                              color: Color(
                                                                0xFF059669,
                                                              ),
                                                              shape: BoxShape
                                                                  .circle,
                                                            ),
                                                      ),
                                                      Container(
                                                        width: 1.5,
                                                        height: 24,
                                                        color: Colors.grey[300],
                                                      ),
                                                      Icon(
                                                        Icons.location_on,
                                                        size: 14,
                                                        color: Colors.red[500],
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        widget.pickupLocation,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          color: Color(
                                                            0xFF1A1A2E,
                                                          ),
                                                          fontWeight:
                                                              FontWeight.w500,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      SizedBox(height: 18),
                                                      Text(
                                                        widget.destination,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          color: Color(
                                                            0xFF1A1A2E,
                                                          ),
                                                          fontWeight:
                                                              FontWeight.w500,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),

                                          // ── Fare section ──
                                          Padding(
                                            padding: EdgeInsets.fromLTRB(
                                              16,
                                              14,
                                              16,
                                              0,
                                            ),
                                            child: Column(
                                              children: [
                                                Divider(
                                                  height: 1,
                                                  color: Colors.grey[100],
                                                ),
                                                SizedBox(height: 12),
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .spaceBetween,
                                                  children: [
                                                    Text(
                                                      'Fare',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        color: Colors.grey[600],
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                                    ),
                                                    Text(
                                                      '₱${_bookingFare > 0 ? _bookingFare.toStringAsFixed(2) : '0.00'}',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        color: Color(
                                                          0xFF1A1A2E,
                                                        ),
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                if (_tipAmount > 0) ...[
                                                  SizedBox(height: 6),
                                                  Row(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .spaceBetween,
                                                    children: [
                                                      Text(
                                                        'Tip',
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          color:
                                                              Colors.grey[600],
                                                          fontWeight:
                                                              FontWeight.w500,
                                                        ),
                                                      ),
                                                      Text(
                                                        '₱${_tipAmount.toStringAsFixed(2)}',
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          color: Color(
                                                            0xFF059669,
                                                          ),
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                                SizedBox(height: 8),
                                                Divider(
                                                  height: 1,
                                                  color: Colors.grey[100],
                                                ),
                                                SizedBox(height: 8),
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .spaceBetween,
                                                  children: [
                                                    Text(
                                                      'Total',
                                                      style: TextStyle(
                                                        fontSize: 15,
                                                        color: Color(
                                                          0xFF1A1A2E,
                                                        ),
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                    Text(
                                                      '₱${(_bookingFare + _tipAmount).toStringAsFixed(2)}',
                                                      style: TextStyle(
                                                        fontSize: 18,
                                                        color: Color(
                                                          0xFF059669,
                                                        ),
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),

                                          // ── Tip button ──
                                          Padding(
                                            padding: EdgeInsets.fromLTRB(
                                              16,
                                              12,
                                              16,
                                              16,
                                            ),
                                            child: GestureDetector(
                                              onTap: () =>
                                                  _showTipDialog(_bookingFare),
                                              child: Container(
                                                width: double.infinity,
                                                padding: EdgeInsets.symmetric(
                                                  vertical: 12,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: ThemeService.c600,
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: Text(
                                                  'Add Tip for Driver',
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                    SizedBox(height: 10),

                                    // ── Rate your ride card ──
                                    Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(
                                              0.04,
                                            ),
                                            blurRadius: 8,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      padding: EdgeInsets.all(16),
                                      child: Column(
                                        children: [
                                          Text(
                                            'How\'s your ride?',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF1A1A2E),
                                            ),
                                          ),
                                          SizedBox(height: 12),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: List.generate(5, (index) {
                                              final isRated =
                                                  _submittedInRideRating !=
                                                      null &&
                                                  (index + 1) <=
                                                      _submittedInRideRating!;
                                              return GestureDetector(
                                                onTap: () =>
                                                    _showInRideRatingModal(
                                                      index + 1,
                                                    ),
                                                child: Padding(
                                                  padding: EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                  ),
                                                  child: Icon(
                                                    isRated
                                                        ? Icons.star_rounded
                                                        : Icons
                                                              .star_border_rounded,
                                                    size: 36,
                                                    color: isRated
                                                        ? Colors.amber[500]
                                                        : Colors.grey[300],
                                                  ),
                                                ),
                                              );
                                            }),
                                          ),
                                          if (_submittedInRideRating !=
                                              null) ...[
                                            SizedBox(height: 8),
                                            Text(
                                              'Thanks for rating!',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF059669),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),

                                    SizedBox(height: 10),

                                    // ── Driver ratings breakdown ──
                                    FutureBuilder<DocumentSnapshot>(
                                      future: FirebaseFirestore.instance
                                          .collection('bookings')
                                          .doc(widget.bookingId)
                                          .get(),
                                      builder: (context, bookingSnapshot) {
                                        if (!bookingSnapshot.hasData ||
                                            !bookingSnapshot.data!.exists) {
                                          return SizedBox.shrink();
                                        }
                                        final bookingData =
                                            bookingSnapshot.data!.data()
                                                as Map<String, dynamic>?;
                                        final riderId = bookingData?['riderId']
                                            ?.toString();
                                        if (riderId == null || riderId.isEmpty)
                                          return SizedBox.shrink();

                                        return FutureBuilder<DocumentSnapshot>(
                                          future: FirebaseFirestore.instance
                                              .collection('DriversRating')
                                              .doc(riderId)
                                              .get(),
                                          builder: (context, snapshot) {
                                            if (!snapshot.hasData ||
                                                !snapshot.data!.exists)
                                              return SizedBox.shrink();
                                            final data =
                                                snapshot.data!.data()
                                                    as Map<String, dynamic>?;
                                            if (data == null ||
                                                !data.containsKey('ratings'))
                                              return SizedBox.shrink();
                                            final allRatings =
                                                List<Map<String, dynamic>>.from(
                                                  data['ratings'] ?? [],
                                                );
                                            if (allRatings.isEmpty)
                                              return SizedBox.shrink();

                                            final totalReviews =
                                                allRatings.length;
                                            final avgRating =
                                                allRatings.fold<double>(
                                                  0,
                                                  (sum, r) =>
                                                      sum +
                                                      ((r['rating'] as int? ??
                                                              0)
                                                          .toDouble()),
                                                ) /
                                                totalReviews;
                                            final starCounts = List<int>.filled(
                                              5,
                                              0,
                                            );
                                            for (var r in allRatings) {
                                              final stars =
                                                  (r['rating'] as int? ?? 0);
                                              if (stars >= 1 && stars <= 5)
                                                starCounts[stars - 1]++;
                                            }

                                            return Container(
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: Colors.black
                                                        .withOpacity(0.04),
                                                    blurRadius: 8,
                                                    offset: Offset(0, 2),
                                                  ),
                                                ],
                                              ),
                                              padding: EdgeInsets.all(16),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Driver Ratings',
                                                    style: TextStyle(
                                                      fontSize: 15,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Color(0xFF1A1A2E),
                                                    ),
                                                  ),
                                                  SizedBox(height: 12),
                                                  Row(
                                                    children: [
                                                      Column(
                                                        children: [
                                                          Text(
                                                            avgRating
                                                                .toStringAsFixed(
                                                                  1,
                                                                ),
                                                            style: TextStyle(
                                                              fontSize: 32,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                              color: Color(
                                                                0xFF1A1A2E,
                                                              ),
                                                            ),
                                                          ),
                                                          Row(
                                                            children: List.generate(
                                                              5,
                                                              (i) => Icon(
                                                                i <
                                                                        avgRating
                                                                            .round()
                                                                    ? Icons
                                                                          .star_rounded
                                                                    : Icons
                                                                          .star_border_rounded,
                                                                size: 14,
                                                                color:
                                                                    i <
                                                                        avgRating
                                                                            .round()
                                                                    ? Colors
                                                                          .amber[500]
                                                                    : Colors
                                                                          .grey[300],
                                                              ),
                                                            ),
                                                          ),
                                                          SizedBox(height: 2),
                                                          Text(
                                                            '$totalReviews ${totalReviews == 1 ? 'rating' : 'ratings'}',
                                                            style: TextStyle(
                                                              fontSize: 11,
                                                              color: Colors
                                                                  .grey[500],
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                      SizedBox(width: 20),
                                                      Expanded(
                                                        child: Column(
                                                          children: List.generate(5, (
                                                            i,
                                                          ) {
                                                            final starLevel =
                                                                5 - i;
                                                            final count =
                                                                starCounts[starLevel -
                                                                    1];
                                                            final pct =
                                                                totalReviews > 0
                                                                ? count /
                                                                      totalReviews
                                                                : 0.0;
                                                            return Padding(
                                                              padding:
                                                                  EdgeInsets.symmetric(
                                                                    vertical:
                                                                        1.5,
                                                                  ),
                                                              child: Row(
                                                                children: [
                                                                  Text(
                                                                    '$starLevel',
                                                                    style: TextStyle(
                                                                      fontSize:
                                                                          11,
                                                                      color: Colors
                                                                          .grey[600],
                                                                    ),
                                                                  ),
                                                                  SizedBox(
                                                                    width: 4,
                                                                  ),
                                                                  Expanded(
                                                                    child: ClipRRect(
                                                                      borderRadius:
                                                                          BorderRadius.circular(
                                                                            3,
                                                                          ),
                                                                      child: LinearProgressIndicator(
                                                                        value:
                                                                            pct,
                                                                        backgroundColor:
                                                                            Colors.grey[100],
                                                                        valueColor:
                                                                            AlwaysStoppedAnimation<
                                                                              Color
                                                                            >(
                                                                              Colors.amber[500]!,
                                                                            ),
                                                                        minHeight:
                                                                            5,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            );
                                                          }),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        );
                                      },
                                    ),

                                    SizedBox(height: 10),

                                    // ── LTFRB credentials ──
                                    Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(
                                              0.04,
                                            ),
                                            blurRadius: 8,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      padding: EdgeInsets.all(16),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 36,
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: Color(
                                                0xFF059669,
                                              ).withOpacity(0.1),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Icon(
                                              Icons.verified_user_outlined,
                                              size: 18,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                          SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'LTFRB Verified',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF1A1A2E),
                                                  ),
                                                ),
                                                SizedBox(height: 2),
                                                FutureBuilder<DocumentSnapshot>(
                                                  future: FirebaseFirestore
                                                      .instance
                                                      .collection('bookings')
                                                      .doc(widget.bookingId)
                                                      .get(),
                                                  builder: (context, snapshot) {
                                                    final ltfrbCase =
                                                        snapshot.data?.get(
                                                          'ltfrbCaseNumber',
                                                        ) ??
                                                        'N/A';
                                                    return Text(
                                                      'Case No. $ltfrbCase',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        color: Colors.grey[500],
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                    SizedBox(height: 12),
                                  ],
                                ),
                              ),
                            ],
                          ],

                          SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Right side action buttons (centered vertically)
          if (!_isSearching && _riderData != null)
            Positioned(
              right: 16,
              top:
                  MediaQuery.of(context).size.height *
                  0.35, // Centered vertically
              child: Column(
                children: [
                  // Center Map Button
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.2),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: IconButton(
                      icon: Icon(
                        Icons.my_location,
                        color: ThemeService.c700,
                        size: 24,
                      ),
                      onPressed: () {
                        if (_currentRiderLocation != null) {
                          final lat =
                              _currentRiderLocation?['latitude'] as double;
                          final lng =
                              _currentRiderLocation?['longitude'] as double;
                          _mapController?.animateCamera(
                            CameraUpdate.newLatLngZoom(LatLng(lat, lng), 15),
                          );
                        }
                      },
                      tooltip: 'Center on Rider',
                    ),
                  ),

                  // Zoom button removed - was annoying for users
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// Stateful widget for completion rating to maintain state
class _CompletionRatingWidget extends StatefulWidget {
  final VoidCallback onRatingSubmitted;
  final Future<void> Function(int rating, String review) submitInRideRating;

  const _CompletionRatingWidget({
    required this.onRatingSubmitted,
    required this.submitInRideRating,
  });

  @override
  State<_CompletionRatingWidget> createState() =>
      _CompletionRatingWidgetState();
}

class _CompletionRatingWidgetState extends State<_CompletionRatingWidget> {
  int _tempRating = 0;
  String _tempReview = '';
  bool _isSubmitting = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Rate Your Ride (Optional)',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Colors.grey[800],
          ),
        ),
        SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(5, (index) {
            return GestureDetector(
              onTap: _isSubmitting
                  ? null
                  : () {
                      setState(() {
                        _tempRating = index + 1;
                      });
                    },
              child: Icon(
                Icons.star,
                size: 32,
                color: index < _tempRating ? Colors.amber : Colors.grey[300],
              ),
            );
          }),
        ),
        if (_tempRating > 0) ...[
          SizedBox(height: 12),
          TextField(
            onChanged: (value) {
              _tempReview = value;
            },
            enabled: !_isSubmitting,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Add a review (optional)',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              contentPadding: EdgeInsets.all(12),
            ),
          ),
          SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isSubmitting
                  ? null
                  : () async {
                      setState(() {
                        _isSubmitting = true;
                      });
                      try {
                        await widget.submitInRideRating(
                          _tempRating,
                          _tempReview,
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Rating submitted successfully!'),
                            backgroundColor: Colors.green,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        widget.onRatingSubmitted();
                      } catch (e) {
                        // Error already handled in submitInRideRating
                        setState(() {
                          _isSubmitting = false;
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: Color(0xFF1E88E5),
                padding: EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: _isSubmitting
                  ? SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : Text(
                      'Submit Rating',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
        ],
      ],
    );
  }
}
