import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart'; // Changed from mapbox to google maps
import 'package:geolocator/geolocator.dart' as geo;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'chat_page.dart';
import 'services/chat_notification_service.dart';
import 'services/audio_recording_service.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:http/http.dart' as http;
import 'package:flutter_polyline_points/flutter_polyline_points.dart'; // For drawing routes
import 'earnings_service.dart';
// 🔥 FOR NAVIGATION TO BOOKING HISTORY
// 🔥 FOR NAVIGATION BACK TO HOME PAGE
import 'config/api_config.dart';
import 'maplibre_navigation_screen.dart';
import 'services/fare_settings_service.dart';
import 'package:flutter/cupertino.dart';
import 'safety_settings_screen.dart';

class NavigationPage extends StatefulWidget {
  final Map<String, dynamic> booking;

  const NavigationPage({super.key, required this.booking});

  @override
  _NavigationPageState createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  GoogleMapController? _googleMapController; // Changed from MapboxMap
  final String googleMapsApiKey = ApiConfig.GOOGLE_MAPS_API_KEY;

  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};
  PolylinePoints polylinePoints = PolylinePoints();

  // Cache of the last full route Google Directions returned. We
  // trim this list on every GPS tick so the blue polyline shrinks
  // toward the destination as the driver drives — without calling
  // the Directions API on every tick.
  List<LatLng> _fullRoutePoints = [];
  Color _activeRouteColor = Colors.blue;
  int _activeRouteWidth = 6;

  String _currentStatus =
      'accepted'; // accepted, arrived, picked_up, in_progress, completed
  bool _isLoading = false;
  double _commissionRate = FareSettingsService.defaultDriverCommissionRate;
  StreamSubscription<geo.Position>? _positionStreamSubscription;
  StreamSubscription<DocumentSnapshot>?
  _bookingStatusListener; // NEW: Listen to booking status changes
  geo.Position? _currentRiderPosition;
  // Publish the driver's live position to Firestore from the trip screen too,
  // so the passenger map updates even when the background service is paused
  // (e.g. during MapLibre navigation handoff). Throttled to ~2s.
  DateTime? _lastFirestoreLocationWrite;
  bool _firestoreLocationWriteInFlight = false;
  bool _isBottomSheetExpanded = true; // Start with expanded view
  late AnimationController _bottomSheetController;
  late Animation<double> _bottomSheetAnimation;
  bool _isAtStop = false; // Track if rider is at stop or going to destination

  // ELLIECODE — Sticky flag: once the driver has been physically inside the
  // _arrivedRadiusMeters of pickup at least once, the ARRIVED button stays
  // enabled even if they later drift back outside the radius (so a driver who
  // reached pickup then moved a bit isn't locked out of marking arrived).
  bool _hasReachedPickupRadius = false;

  // Audio recording state
  bool _isAudioRecording = false;

  // Arrival timer state
  Timer? _arrivalTimer;
  int _arrivalCountdownSeconds = 300; // 5 minutes = 300 seconds
  bool _hasExtendedTimer = false; // Track if timer was already extended once

  // 🔥 USER LOCATION MARKER — smooth interpolation
  StreamSubscription<DocumentSnapshot>? _userLocationListener;
  LatLng? _userMarkerPosition;
  LatLng? _userMarkerTargetPosition;
  AnimationController? _userMarkerAnimController;
  Animation<double>? _userMarkerAnimation;
  BitmapDescriptor? _userLocationIcon;
  // elliecodes
  BitmapDescriptor? _driverArrowIcon;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Initialize status from the actual booking data
    final bookingStatus = widget.booking['status'] ?? 'accepted';
    // Treat 'queued' and 'scheduled_accepted' as 'accepted' for the navigation flow
    _currentStatus =
        (bookingStatus == 'queued' || bookingStatus == 'scheduled_accepted')
        ? 'accepted'
        : bookingStatus;

    // ELLIECODE — restore the sticky pickup-reached flag so the ARRIVED button
    // stays unlocked after a hot restart / page reopen. Any status past
    // 'accepted' implicitly means pickup was already reached.
    if (widget.booking['reachedPickupAt'] != null ||
        (_currentStatus != 'accepted' &&
            _currentStatus != 'scheduled_accepted')) {
      _hasReachedPickupRadius = true;
    }

    // Resume arrival timer if already in 'arrived' status
    if (_currentStatus == 'arrived') {
      _resumeArrivalTimer();
    }

    // 🔥 Hide Android system navigation bar so it doesn't cover the sticky button
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

    // Note: screen wakelock is managed by home_page.dart while the driver is online,
    // so we don't toggle it here — popping back to the still-online home would otherwise
    // turn the screen back off.

    // Start listening to booking status changes in real-time
    _startListeningToBookingStatus();
    _loadCommissionRate();

    // Start listening for chat messages from passenger
    final bookingId = widget.booking['id'] ?? widget.booking['bookingId'];
    if (bookingId != null) {
      ChatNotificationService.instance.startListening(bookingId);
    }

    // Start tracking rider's location
    _startLocationTracking();

    // 🔥 Load user icon and start listening to user's live location
    _loadUserLocationIcon();
    _loadDriverArrowIcon();
    _startUserLocationTracking();

    // Auto-start audio if already in trip and audio protection is enabled
    if (_currentStatus == 'accepted' ||
        _currentStatus == 'picked_up' ||
        _currentStatus == 'in_progress') {
      _autoStartAudioIfEnabled();
    }
  }

  Future<void> _loadCommissionRate() async {
    final rate = await FareSettingsService.getDriverCommissionRate();
    if (mounted) {
      setState(() => _commissionRate = rate);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // 🔥 Restore Android system navigation bar when leaving navigation page
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    _stopLocationTracking();
    _bookingStatusListener?.cancel(); // Cancel booking status listener
    _arrivalTimer?.cancel(); // Cancel arrival timer
    _userLocationListener?.cancel(); // Cancel user location listener
    _userMarkerAnimController?.dispose(); // Dispose animation controller
    ChatNotificationService.instance.stopListening(); // Stop chat notifications
    // Stop audio recording if still active
    if (_isAudioRecording) {
      AudioRecordingService().stopRecording();
      _isAudioRecording = false;
    }
    super.dispose();
  }

  // Keep Audio Protection alive across app switches (e.g. driver opening
  // Google Maps for navigation). When we come back to the foreground, verify
  // the recorder is still capturing — restart it if iOS/Android killed it
  // during a long background interruption.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && _isAudioRecording) {
      AudioRecordingService().ensureStillRecording();
    }
  }

  // NEW: Listen to booking status changes from Firestore in real-time
  void _startListeningToBookingStatus() {
    final bookingId = widget.booking['id'];
    if (bookingId == null) {
      return;
    }

    _bookingStatusListener = FirebaseFirestore.instance
        .collection('bookings')
        .doc(bookingId)
        .snapshots()
        .listen((DocumentSnapshot snapshot) {
          if (snapshot.exists) {
            final data = snapshot.data() as Map<String, dynamic>;
            final newStatus = data['status'] ?? 'accepted';
            final tipAmount = data['tipAmount'] ?? 0.0;
            final previousTip = widget.booking['tipAmount'] ?? 0.0;

            // 🔥 CHECK FOR TIP CHANGES (including removal — tipAmount can be 0)
            if (tipAmount != previousTip) {
              if (tipAmount > 0) {
              } else {}

              // Update widget.booking with new tip (or 0 if removed)
              widget.booking['tipAmount'] = tipAmount;
              widget.booking['totalAmount'] =
                  data['totalAmount'] ??
                  ((widget.booking['fare'] ?? 0) + tipAmount);

              if (mounted) {
                setState(() {
                  // Force UI update to show tip change
                });
              }
            }

            // 🔥 SYNC DESTINATION CHANGES — user can update drop-off after booking
            _syncLocationChanges(data);

            // 🔥 SYNC FARE CHANGES — fare may update when user changes destination
            final newFare = data['fare'];
            if (newFare != null && newFare != widget.booking['fare']) {
              widget.booking['fare'] = newFare;
              if (data['fareBreakdown'] != null) {
                widget.booking['fareBreakdown'] = data['fareBreakdown'];
              }
            }

            // 🔥 SYNC VOUCHER/DISCOUNT FIELDS
            if (data['originalFare'] != null)
              widget.booking['originalFare'] = data['originalFare'];
            if (data['voucherDiscount'] != null)
              widget.booking['voucherDiscount'] = data['voucherDiscount'];
            if (data['pointsDiscount'] != null)
              widget.booking['pointsDiscount'] = data['pointsDiscount'];

            if (mounted && _currentStatus != newStatus) {
              setState(() {
                _currentStatus = newStatus;
              });

              // Cancel arrival timer when passenger is picked up
              if (newStatus == 'picked_up' ||
                  newStatus == 'in_progress' ||
                  newStatus == 'completed') {
                _arrivalTimer?.cancel();
                _removeUserMarker(); // Remove user marker once passenger is picked up
              }

              // Auto-start audio recording when trip begins
              if ((newStatus == 'accepted' ||
                      newStatus == 'picked_up' ||
                      newStatus == 'in_progress') &&
                  !_isAudioRecording) {
                _autoStartAudioIfEnabled();
              }

              // Auto-stop audio recording when trip completes or is cancelled
              if (newStatus == 'completed' ||
                  newStatus == 'cancelled' ||
                  newStatus == 'canceled') {
                _stopAudioRecording();
              }

              // Handle passenger cancellation (only show if driver didn't initiate it)
              if (newStatus == 'cancelled' ||
                  newStatus == 'canceled' ||
                  newStatus == 'passenger_cancelled') {
                final cancelledBy = data['cancelledBy'] ?? '';
                if (cancelledBy != 'driver' && cancelledBy != 'rider') {
                  _showBookingCancelledDialog();
                } else {}
              }
            }

            // Also handle if booking was already cancelled when listener starts
            if (!snapshot.exists) {
              if (mounted) _showBookingCancelledDialog();
            }
          }
        }, onError: (error) {});
  }

  // 🔥 SYNC LOCATION CHANGES: Update destination/pickup when user modifies them
  void _syncLocationChanges(Map<String, dynamic> data) {
    bool needsRouteUpdate = false;

    // Check if destination was updated by the user
    final newDestLat = _toDouble(data['destinationLatitude']);
    final newDestLng = _toDouble(data['destinationLongitude']);
    final oldDestLat = _toDouble(widget.booking['destinationLatitude']);
    final oldDestLng = _toDouble(widget.booking['destinationLongitude']);

    if (newDestLat != null &&
        newDestLng != null &&
        (newDestLat != oldDestLat || newDestLng != oldDestLng)) {
      // Update stored booking data
      widget.booking['destinationLatitude'] = newDestLat;
      widget.booking['destinationLongitude'] = newDestLng;
      if (data['destination'] != null) {
        widget.booking['destination'] = data['destination'];
      }
      needsRouteUpdate = true;

      // Update the destination marker on the map
      _updateDestinationMarker(newDestLat, newDestLng);

      // Show notification to driver
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.location_on, color: Colors.white, size: 20),
                SizedBox(width: 8),
                Expanded(child: Text('Passenger updated drop-off location')),
              ],
            ),
            backgroundColor: Colors.orange[700],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            duration: Duration(seconds: 4),
          ),
        );
      }
    }

    // Check if pickup was updated by the user
    final newPickupLat = _toDouble(data['pickupLatitude']);
    final newPickupLng = _toDouble(data['pickupLongitude']);
    final oldPickupLat = _toDouble(widget.booking['pickupLatitude']);
    final oldPickupLng = _toDouble(widget.booking['pickupLongitude']);

    if (newPickupLat != null &&
        newPickupLng != null &&
        (newPickupLat != oldPickupLat || newPickupLng != oldPickupLng)) {
      widget.booking['pickupLatitude'] = newPickupLat;
      widget.booking['pickupLongitude'] = newPickupLng;
      if (data['pickupLocation'] != null) {
        widget.booking['pickupLocation'] = data['pickupLocation'];
      }
      needsRouteUpdate = true;

      // Update the pickup marker on the map
      if (_isGoingToPickup) {
        _updatePickupMarker(newPickupLat, newPickupLng);
      }

      // Show notification to driver
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.my_location, color: Colors.white, size: 20),
                Expanded(child: Text('Passenger updated pickup location')),
              ],
            ),
            backgroundColor: Colors.blue[700],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            duration: Duration(seconds: 4),
          ),
        );
      }
    }

    // Redraw route if any location changed
    if (needsRouteUpdate && _currentRiderPosition != null) {
      _redrawRouteAfterLocationChange();
    }
  }

  // 🔥 UPDATE DESTINATION MARKER on the Google Map
  void _updateDestinationMarker(double lat, double lng) {
    if (!mounted) return;
    setState(() {
      _markers.removeWhere((m) => m.markerId.value == "destination-location");
      // Phase rule: destination marker is only visible AFTER pickup.
      if (_currentStatus == 'picked_up' || _currentStatus == 'in_progress') {
        _markers.add(
          Marker(
            markerId: MarkerId("destination-location"),
            position: LatLng(lat, lng),
            infoWindow: InfoWindow(title: "Destination (Updated)"),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueRed,
            ),
          ),
        );
      }
    });
  }

  // 🔥 UPDATE PICKUP MARKER on the Google Map
  void _updatePickupMarker(double lat, double lng) {
    if (!mounted) return;
    setState(() {
      _markers.removeWhere((m) => m.markerId.value == "pickup-location");
      // Phase rule: pickup marker only visible BEFORE pickup.
      if (_currentStatus == 'accepted' || _currentStatus == 'arrived') {
        _markers.add(
          Marker(
            markerId: MarkerId("pickup-location"),
            position: LatLng(lat, lng),
            infoWindow: InfoWindow(title: "Pickup (Updated)"),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueGreen,
            ),
          ),
        );
      }
    });
  }

  // 🔥 REDRAW ROUTE after user changed pickup or destination
  Future<void> _redrawRouteAfterLocationChange() async {
    if (!mounted) return;
    // Clear old route
    setState(() {
      _polylines.clear();
      _fullRoutePoints = [];
    });

    final pickupLat = _toDouble(widget.booking['pickupLatitude']);
    final pickupLng = _toDouble(widget.booking['pickupLongitude']);
    final destLat = _toDouble(widget.booking['destinationLatitude']);
    final destLng = _toDouble(widget.booking['destinationLongitude']);

    if (_isGoingToPickup && pickupLat != null && pickupLng != null) {
      // Route to updated pickup
      await _addRouteLine(
        _currentRiderPosition!.latitude,
        _currentRiderPosition!.longitude,
        pickupLat,
        pickupLng,
        waypoints: [],
      );
      await _fitMapToMarkers(
        _currentRiderPosition!.latitude,
        _currentRiderPosition!.longitude,
        pickupLat,
        pickupLng,
      );
    } else if (destLat != null && destLng != null) {
      // Route to updated destination
      await _addRouteLine(
        _currentRiderPosition!.latitude,
        _currentRiderPosition!.longitude,
        destLat,
        destLng,
        waypoints: [],
      );
      await _fitMapToMarkers(
        _currentRiderPosition!.latitude,
        _currentRiderPosition!.longitude,
        destLat,
        destLng,
      );
    }
  }

  // Show dialog when passenger cancels the booking
  bool _isCancellationDialogShown = false;
  void _showBookingCancelledDialog() {
    if (_isCancellationDialogShown || !mounted) return;
    _isCancellationDialogShown = true;

    // Stop location tracking since trip is cancelled
    _stopLocationTracking();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => WillPopScope(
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
                // Cancel Icon
                Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    color: Colors.red[600],
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.cancel_rounded,
                    color: Colors.white,
                    size: 40,
                  ),
                ),

                SizedBox(height: 20),

                Text(
                  'Ride Cancelled',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),

                SizedBox(height: 12),

                Text(
                  'The passenger has cancelled this ride.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                ),

                SizedBox(height: 16),

                // Cancellation fee notice
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Color(0xFF059669).withOpacity(0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.account_balance_wallet,
                        color: Color(0xFF059669),
                        size: 22,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Cancellation Fee: ₱30.00',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF059669),
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'This has been added to your wallet balance.',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF6B7280),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: 8),

                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.orange[50],
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.orange[200]!),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: Colors.orange[700],
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'You will be redirected back to the home screen.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.orange[900],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: 24),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pop(); // Close dialog
                      // Pop back to existing HomePage (preserves online state & notifier)
                      Navigator.of(context).pop(); // Pop NavigationPage
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Color(0xFF1E40AF),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      'OK',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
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

  Future<void> _startLocationTracking() async {
    try {
      // Request location permission
      geo.LocationPermission permission =
          await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
      }

      if (permission == geo.LocationPermission.whileInUse ||
          permission == geo.LocationPermission.always) {
        // Get initial position
        _currentRiderPosition = await geo.Geolocator.getCurrentPosition();
        await _addRiderLocationMarker();

        // If map was already created but route wasn't drawn (due to missing position), draw it now
        if (_googleMapController != null && _polylines.isEmpty) {
          await _addPickupAndDestinationMarkers();
        }

        // Start listening to position changes
        _positionStreamSubscription =
            geo.Geolocator.getPositionStream(
              locationSettings: geo.LocationSettings(
                accuracy: geo.LocationAccuracy.high,
                distanceFilter: 5, // Update every 5 meters
              ),
            ).listen((geo.Position position) {
              final wasAtPickup = _isAtPickup;
              _currentRiderPosition = position;
              _updateRiderLocationMarker();
              _publishLocationToFirestore(position);

              // ELLIECODE — latch the sticky pickup-reached flag the first time
              // the driver enters the radius, and log it. Once latched the
              // ARRIVED button stays enabled even if they leave the radius.
              if (!_hasReachedPickupRadius) {
                final d = _distanceToPickupMeters;
                if (d != null && d <= _arrivedRadiusMeters) {
                  _hasReachedPickupRadius = true;
                  debugPrint(
                      '[ARRIVE] driver entered pickup radius: ${d.toStringAsFixed(0)}m '
                      '<= ${_arrivedRadiusMeters.toStringAsFixed(0)}m — ARRIVED unlocked');
                  _persistReachedPickupAt();
                }
              }

              // While the driver is heading to pickup, rebuild whenever the
              // "within pickup radius" state flips so the ARRIVED button can
              // enable/disable in real time.
              if (mounted &&
                  (_currentStatus == 'accepted' ||
                      _currentStatus == 'scheduled_accepted')) {
                final nowAtPickup = _isAtPickup;
                if (wasAtPickup != nowAtPickup) {
                  setState(() {});
                }
              }
            });
      }
    } catch (e) {}
  }

  void _stopLocationTracking() {
    _positionStreamSubscription?.cancel();
  }

  /// Publishes the driver's live position to `riders/{uid}` so the passenger
  /// app's live map keeps moving. Throttled to ~2s and guarded against
  /// overlapping writes; never blocks the GPS stream.
  void _publishLocationToFirestore(geo.Position position) {
    if (_firestoreLocationWriteInFlight) return;
    final now = DateTime.now();
    if (_lastFirestoreLocationWrite != null &&
        now.difference(_lastFirestoreLocationWrite!) <
            const Duration(seconds: 2)) {
      return;
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    _lastFirestoreLocationWrite = now;
    _firestoreLocationWriteInFlight = true;
    FirebaseFirestore.instance.collection('riders').doc(uid).update({
      'location': {
        'latitude': position.latitude,
        'longitude': position.longitude,
        'accuracy': position.accuracy,
        'heading': position.heading,
        'speed': position.speed,
        'timestamp': FieldValue.serverTimestamp(),
      },
      'lastLocationUpdate': FieldValue.serverTimestamp(),
      'isOnline': true,
      'lastStatusUpdate': FieldValue.serverTimestamp(),
    }).catchError((Object e) {
      debugPrint('[NavComplete] Firestore location write failed: $e');
    }).whenComplete(() {
      _firestoreLocationWriteInFlight = false;
    });
  }

  Future<void> _addRiderLocationMarker() async {
    // Rider location is already shown by Google Maps blue dot
    // No need to add a custom marker for rider location
  }

  // elliecodes
  Future<void> _loadDriverArrowIcon() async {
    try {
      const double s = 54;
      final recorder = ui.PictureRecorder();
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
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null && mounted) {
        setState(() {
          _driverArrowIcon = BitmapDescriptor.bytes(byteData.buffer.asUint8List());
        });
        if (_currentRiderPosition != null) {
          _updateRiderLocationMarker();
        }
      }
    } catch (e) {
      _driverArrowIcon = BitmapDescriptor.defaultMarker;
    }
  }

  // elliecodes
  Future<void> _updateRiderLocationMarker() async {
    _trimRouteToCurrentPosition();
    final pos = _currentRiderPosition;
    if (pos == null) return;
    final latLng = LatLng(pos.latitude, pos.longitude);
    _markers.removeWhere((m) => m.markerId.value == 'driver-self');
    _markers.add(
      Marker(
        markerId: const MarkerId('driver-self'),
        position: latLng,
        icon: _driverArrowIcon ?? BitmapDescriptor.defaultMarker,
        rotation: pos.heading >= 0 ? pos.heading : 0,
        flat: true,
        anchor: const Offset(0.5, 0.5),
      ),
    );
    if (mounted) setState(() {});
    if (_googleMapController != null) {
      _googleMapController!.animateCamera(CameraUpdate.newLatLng(latLng));
    }
  }

  /// Rebuild the "route" polyline so it starts at the driver's
  /// current GPS position instead of where the route was originally
  /// drawn from. Keeps the full Directions-API polyline cached in
  /// `_fullRoutePoints`, finds the closest point on that line, and
  /// drops every vertex before it.
  void _trimRouteToCurrentPosition() {
    if (!mounted) return;
    if (_currentRiderPosition == null) return;
    if (_fullRoutePoints.length < 2) return;

    final driver = LatLng(
      _currentRiderPosition!.latitude,
      _currentRiderPosition!.longitude,
    );

    // Find the segment of the cached polyline that the driver is
    // closest to, and project the driver onto it. We skip trimming
    // when the projection moves backwards (GPS jitter / tight turns).
    int closestIdx = 0;
    double bestDist = double.infinity;
    LatLng bestProjection = _fullRoutePoints.first;

    for (int i = 0; i < _fullRoutePoints.length - 1; i++) {
      final a = _fullRoutePoints[i];
      final b = _fullRoutePoints[i + 1];
      final proj = _projectOntoSegment(driver, a, b);
      final d = _haversineMeters(driver, proj);
      if (d < bestDist) {
        bestDist = d;
        closestIdx = i;
        bestProjection = proj;
      }
    }

    // If the driver has drifted far from the planned route (> 80 m),
    // don't trim — let `_redrawRouteAfterLocationChange` handle it
    // via the booking listener. Prevents weird visual jumps when GPS
    // is noisy or the driver took a detour.
    if (bestDist > 80) return;

    // Build the trimmed polyline: driver's projected point followed
    // by every remaining vertex after the closest segment.
    final trimmed = <LatLng>[
      bestProjection,
      ..._fullRoutePoints.sublist(closestIdx + 1),
    ];
    if (trimmed.length < 2) return;

    final newRoute = Polyline(
      polylineId: const PolylineId('route'),
      color: _activeRouteColor,
      width: _activeRouteWidth,
      points: trimmed,
    );

    setState(() {
      _polylines.removeWhere((p) => p.polylineId.value == 'route');
      _polylines.add(newRoute);
    });
  }

  /// Project point `p` onto the finite segment a→b and return the
  /// projected LatLng. Uses a flat-earth approximation which is fine
  /// at the scales we care about (≤10 km polylines).
  LatLng _projectOntoSegment(LatLng p, LatLng a, LatLng b) {
    final ax = a.longitude, ay = a.latitude;
    final bx = b.longitude, by = b.latitude;
    final px = p.longitude, py = p.latitude;
    final dx = bx - ax, dy = by - ay;
    final lenSq = dx * dx + dy * dy;
    if (lenSq == 0) return a;
    double t = ((px - ax) * dx + (py - ay) * dy) / lenSq;
    if (t < 0) t = 0;
    if (t > 1) t = 1;
    return LatLng(ay + t * dy, ax + t * dx);
  }

  /// Rough great-circle distance in meters between two LatLngs.
  double _haversineMeters(LatLng a, LatLng b) {
    const r = 6371000.0;
    final lat1 = a.latitude * math.pi / 180.0;
    final lat2 = b.latitude * math.pi / 180.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
    final dLng = (b.longitude - a.longitude) * math.pi / 180.0;
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
  }

  // ── 🔥 USER LOCATION MARKER WITH SMOOTH INTERPOLATION ──────────────

  /// Create a small person-pin marker icon
  Future<void> _loadUserLocationIcon() async {
    try {
      final size = 64.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      final pinColor = const Color(0xFF1565C0);
      final cx = size / 2;

      // Drop shadow
      canvas.drawCircle(
        Offset(cx, size * 0.88),
        size * 0.12,
        Paint()
          ..color = Colors.black.withOpacity(0.15)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );

      // Pin pointer (triangle at bottom)
      final pointerPath = Path()
        ..moveTo(cx - 6, size * 0.58)
        ..lineTo(cx, size * 0.78)
        ..lineTo(cx + 6, size * 0.58)
        ..close();
      canvas.drawPath(pointerPath, Paint()..color = pinColor);

      // Circle background
      canvas.drawCircle(Offset(cx, size * 0.38), 14, Paint()..color = pinColor);
      // White inner circle
      canvas.drawCircle(
        Offset(cx, size * 0.38),
        11,
        Paint()..color = Colors.white,
      );

      // Person: head
      canvas.drawCircle(
        Offset(cx, size * 0.32),
        3.5,
        Paint()..color = pinColor,
      );
      // Person: body
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, size * 0.43), width: 8, height: 6),
          const Radius.circular(2),
        ),
        Paint()..color = pinColor,
      );

      final picture = recorder.endRecording();
      final img = await picture.toImage(size.toInt(), size.toInt());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        _userLocationIcon = BitmapDescriptor.bytes(
          byteData.buffer.asUint8List(),
        );
      }
    } catch (e) {
      _userLocationIcon = BitmapDescriptor.defaultMarkerWithHue(
        BitmapDescriptor.hueAzure,
      );
    }
  }

  /// Listen to live_tracking/{bookingId} for the user's real-time GPS
  void _startUserLocationTracking() {
    final bookingId = widget.booking['id'] ?? widget.booking['bookingId'];
    if (bookingId == null) {
      return;
    }

    final docRef = FirebaseFirestore.instance
        .collection('live_tracking')
        .doc(bookingId);

    // 🔥 Restore the last known passenger position immediately so the marker
    // doesn't blink off when the driver pops back into this page. Without
    // this we'd have to wait up to several seconds for the next snapshot
    // from the user app's periodic writer.
    docRef
        .get()
        .then((snapshot) {
          if (!mounted) return;
          // If the live listener already populated a position, don't override it.
          if (_userMarkerPosition != null) return;
          if (!_isGoingToPickup) return;

          double? lat;
          double? lng;
          if (snapshot.exists) {
            final data = snapshot.data();
            if (data != null) {
              lat = _toDouble(data['latitude']);
              lng = _toDouble(data['longitude']);
            }
          }

          // Fallback: if live_tracking has no data yet (passenger app
          // backgrounded / never started), seed the marker with the booking's
          // pickup coordinates so the icon never appears missing.
          lat ??= _toDouble(widget.booking['pickupLatitude']);
          lng ??= _toDouble(widget.booking['pickupLongitude']);
          if (lat == null || lng == null) return;

          final initial = LatLng(lat, lng);
          _userMarkerPosition = initial;
          _userMarkerTargetPosition = initial;
          _updateUserMarkerOnMap(initial);
        })
        .catchError((_) {});

    _userLocationListener = docRef.snapshots().listen((snapshot) {
      if (!snapshot.exists || !mounted) return;
      final data = snapshot.data();
      if (data == null) return;

      final lat = _toDouble(data['latitude']);
      final lng = _toDouble(data['longitude']);
      // 🔥 Don't hide the existing marker just because this particular
      // snapshot is missing coordinates — keep the last known position.
      if (lat == null || lng == null) return;

      final newTarget = LatLng(lat, lng);

      // Only show user marker while going to pickup
      if (!_isGoingToPickup) {
        _removeUserMarker();
        return;
      }

      if (_userMarkerPosition == null) {
        // First position — place marker immediately
        _userMarkerPosition = newTarget;
        _userMarkerTargetPosition = newTarget;
        _updateUserMarkerOnMap(newTarget);
      } else {
        // Subsequent positions — animate smoothly
        _animateUserMarker(newTarget);
      }
    }, onError: (e) {});
  }

  /// Animate the user marker from current position to target with smooth interpolation
  void _animateUserMarker(LatLng target) {
    _userMarkerAnimController?.dispose();
    _userMarkerAnimController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );
    _userMarkerAnimation = CurvedAnimation(
      parent: _userMarkerAnimController!,
      curve: Curves.easeInOut,
    );

    final startPos = _userMarkerPosition!;
    _userMarkerTargetPosition = target;

    _userMarkerAnimController!.addListener(() {
      if (!mounted) return;
      final t = _userMarkerAnimation!.value;
      final interpolated = LatLng(
        startPos.latitude + (target.latitude - startPos.latitude) * t,
        startPos.longitude + (target.longitude - startPos.longitude) * t,
      );
      _userMarkerPosition = interpolated;
      _updateUserMarkerOnMap(interpolated);
    });

    _userMarkerAnimController!.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _userMarkerPosition = target;
      }
    });

    _userMarkerAnimController!.forward();
  }

  /// Update/add the user marker on the Google Map
  void _updateUserMarkerOnMap(LatLng position) {
    if (!mounted) return;
    setState(() {
      _markers.removeWhere((m) => m.markerId.value == 'user-location');
      _markers.add(
        Marker(
          markerId: const MarkerId('user-location'),
          position: position,
          icon:
              _userLocationIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
          anchor: const Offset(0.5, 0.5),
          infoWindow: const InfoWindow(title: 'Passenger'),
          zIndex: 10,
        ),
      );
    });
  }

  /// Remove the user marker from the map
  void _removeUserMarker() {
    if (!mounted) return;
    _userMarkerAnimController?.stop();
    setState(() {
      _markers.removeWhere((m) => m.markerId.value == 'user-location');
    });
    _userMarkerPosition = null;
    _userMarkerTargetPosition = null;
  }

  // ── Arrival Timer ───────────────────────────────────────────────────
  void _resumeArrivalTimer() {
    // Resume timer from arrivedAt timestamp if page reopens
    final arrivedAt = widget.booking['arrivedAt'];
    final extended = widget.booking['arrivalTimerExtended'] == true;
    _hasExtendedTimer = extended;

    if (arrivedAt != null) {
      DateTime arrivedTime;
      if (arrivedAt is Timestamp) {
        arrivedTime = arrivedAt.toDate();
      } else {
        arrivedTime = DateTime.now();
      }
      final totalWait = extended ? 600 : 300; // 10 or 5 minutes total
      final elapsed = DateTime.now().difference(arrivedTime).inSeconds;
      final remaining = totalWait - elapsed;

      if (remaining <= 0) {
        _arrivalCountdownSeconds = 0;
        // Timer already expired, show modal
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _showArrivalTimerExpiredModal();
        });
      } else {
        _arrivalCountdownSeconds = remaining;
        _startArrivalTimer();
      }
    } else {
      _startArrivalTimer();
    }
  }

  void _startArrivalTimer({int? seconds}) {
    _arrivalTimer?.cancel();
    if (seconds != null) {
      setState(() {
        _arrivalCountdownSeconds = seconds;
      });
    } else if (_arrivalCountdownSeconds <= 0) {
      setState(() {
        _arrivalCountdownSeconds = 300; // 5 minutes
      });
    }
    _arrivalTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      // Stop timer if passenger was picked up
      if (_currentStatus == 'picked_up' ||
          _currentStatus == 'in_progress' ||
          _currentStatus == 'completed') {
        timer.cancel();
        return;
      }
      setState(() {
        _arrivalCountdownSeconds--;
      });
      if (_arrivalCountdownSeconds <= 0) {
        timer.cancel();
        _showArrivalTimerExpiredModal();
      }
    });
  }

  String _formatCountdown(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _sendTimerExpiredNotification() async {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      const androidDetails = AndroidNotificationDetails(
        'booking_channel',
        'Booking Notifications',
        channelDescription: 'Notifications for bookings',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      const details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );
      await plugin.show(
        99,
        '⏰ Passenger Wait Time Expired',
        'The 5-minute wait time has ended. You may cancel without penalty.',
        details,
      );
    } catch (e) {}
  }

  void _showArrivalTimerExpiredModal() {
    if (!mounted) return;
    HapticFeedback.heavyImpact();

    // 🔔 Send local notification so driver knows even if app is backgrounded
    _sendTimerExpiredNotification();

    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'ArrivalTimerExpired',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (ctx, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (ctx, anim1, anim2, child) {
        final curved = CurvedAnimation(
          parent: anim1,
          curve: Curves.easeOutCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.3),
            end: Offset.zero,
          ).animate(curved),
          child: FadeTransition(
            opacity: curved,
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(ctx).size.width * 0.85,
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
                      // Header
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFFFF9800), Color(0xFFE65100)],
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
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.2),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.timer_off,
                                color: Colors.white,
                                size: 36,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Passenger hasn\'t arrived',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'The 5-minute wait time has ended',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.9),
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            if (!_hasExtendedTimer) ...[
                              // First expiry: only extend — no cancel option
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
                                child: const Text(
                                  'Would you like to wait another 5 minutes for the passenger?',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Color(0xFF5D4037),
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton(
                                  onPressed: () {
                                    Navigator.of(ctx).pop();
                                    _extendArrivalTimer();
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF4CAF50),
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    elevation: 0,
                                  ),
                                  child: const Text(
                                    'WAIT 5 MORE MINUTES',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                            ] else ...[
                              // Second expiry: cancel or keep waiting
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
                                child: const Text(
                                  'You\'ve already waited an extra 5 minutes. You may cancel this ride. A ₱40 no-show fee will be charged to the passenger.',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Color(0xFF5D4037),
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton(
                                  onPressed: () {
                                    Navigator.of(ctx).pop();
                                    _cancelDueToNoShow();
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.red,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    elevation: 0,
                                  ),
                                  child: const Text(
                                    'CANCEL RIDE',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: OutlinedButton(
                                  onPressed: () {
                                    Navigator.of(ctx).pop();
                                    // Just keep waiting, no timer
                                  },
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.grey[700],
                                    side: BorderSide(color: Colors.grey[400]!),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  child: const Text(
                                    'KEEP WAITING',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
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

  void _extendArrivalTimer() async {
    setState(() {
      _hasExtendedTimer = true;
    });
    // Notify Cloud Function about the extension
    try {
      final functions = FirebaseFunctions.instanceFor(
        region: 'asia-southeast1',
      );
      await functions.httpsCallable('extendArrivalTimer').call({
        'bookingId': widget.booking['id'],
      });
    } catch (e) {}
    _startArrivalTimer(seconds: 300); // Restart 5-minute countdown
  }

  void _cancelDueToNoShow() async {
    // Show loading overlay
    if (mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => WillPopScope(
          onWillPop: () async => false,
          child: Center(
            child: Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 20)],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.red),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Cancelling Ride...',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Please wait',
                    style: TextStyle(
                      fontSize: 13,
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
    }

    try {
      final functions = FirebaseFunctions.instanceFor(
        region: 'asia-southeast1',
      );
      await functions.httpsCallable('cancelDueToNoShow').call({
        'bookingId': widget.booking['id'],
      });
      if (mounted) {
        Navigator.of(context).pop(); // Dismiss loading
        Navigator.of(context).pop(); // Go back to home
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop(); // Dismiss loading
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error cancelling ride: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Start trip from arrived — go to picked_up if there's a stop, otherwise straight to in_progress
  Future<void> _startTripFromArrived() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
    });
    _arrivalTimer?.cancel();

    // Check if booking has a stop
    final stopsArr = widget.booking['stops'];
    final hasStop =
        (widget.booking['stopDestination'] != null &&
            widget.booking['stopDestination'].toString().isNotEmpty) ||
        (stopsArr is List && stopsArr.isNotEmpty);

    final newStatus = hasStop ? 'picked_up' : 'in_progress';

    try {
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.booking['id'])
          .update({
            'status': newStatus,
            'startedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });

      // Remove pickup marker and update route (to stop if exists, else destination)
      await _removePickupMarkerAndUpdateRoute();

      if (mounted)
        setState(() {
          _currentStatus = newStatus;
        });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error starting trip: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted)
        setState(() {
          _isLoading = false;
        });
    }
  }

  /// ELLIECODE — persist the "driver entered pickup radius" timestamp to the
  /// booking so the sticky unlock survives app restarts. Best-effort.
  Future<void> _persistReachedPickupAt() async {
    try {
      final bookingId = widget.booking['id'] ?? widget.booking['bookingId'];
      if (bookingId == null) return;
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .update({'reachedPickupAt': FieldValue.serverTimestamp()});
    } catch (_) {
      // Non-fatal — the in-memory flag still holds for this session.
    }
  }

  Future<void> _updateBookingStatus(String newStatus) async {
    setState(() {
      _isLoading = true;
    });

    try {
      Map<String, dynamic> updateData = {
        'status': newStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (newStatus == 'arrived') {
        updateData['arrivedAt'] = FieldValue.serverTimestamp();
        // Start 5-minute arrival timer via Cloud Function
        try {
          final functions = FirebaseFunctions.instanceFor(
            region: 'asia-southeast1',
          );
          await functions.httpsCallable('startArrivalTimer').call({
            'bookingId': widget.booking['id'],
          });
        } catch (e) {}
        // Start local countdown as UI fallback
        _startArrivalTimer(seconds: 300);
      } else if (newStatus == 'picked_up') {
        updateData['startedAt'] = FieldValue.serverTimestamp();
        // Remove pickup marker and update route to destination
        await _removePickupMarkerAndUpdateRoute();
      } else if (newStatus == 'completed') {
        updateData['completedAt'] = FieldValue.serverTimestamp();

        // Write booking status FIRST (fast), then fire Cloud Function in background
        await FirebaseFirestore.instance
            .collection('bookings')
            .doc(widget.booking['id'])
            .update(updateData);

        if (mounted) {
          setState(() {
            _currentStatus = newStatus;
          });
        }

        // 🔥 Fire Cloud Function in background (fire-and-forget) — don't block UI
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          final isPaid = widget.booking['isPaid'] ?? false;
          final paymentMethod = widget.booking['paymentMethod'] ?? 'cash';
          final originalFare =
              (widget.booking['originalFare'] ?? widget.booking['fare'] ?? 0.0)
                  .toDouble();
          final tipAmount = (widget.booking['tipAmount'] ?? 0.0).toDouble();
          final bookingId = widget.booking['id'] ?? '';
          Map<String, dynamic> walletCreditResult = {
            'credited': false,
            'amount': 0.0,
            'reason': 'not_attempted',
          };

          if (bookingId.isNotEmpty) {
            try {
              walletCreditResult =
                  await _creditOnlinePaymentToDriverWalletIfNeeded(
                    bookingId: bookingId,
                    driverId: user.uid,
                    originalFare: originalFare,
                    tipAmount: tipAmount,
                  );
              debugPrint(
                '[COMPLETE_TRIP] Online wallet pre-credit result: $walletCreditResult',
              );
            } catch (e) {
              debugPrint('[COMPLETE_TRIP] Online wallet pre-credit failed: $e');
            }
          }

          // Extract pickup location
          Map<String, dynamic> pickupLocation = {};
          if (widget.booking['pickupLocation'] is Map) {
            pickupLocation = Map<String, dynamic>.from(
              widget.booking['pickupLocation'],
            );
          } else if (widget.booking['pickup'] is Map) {
            pickupLocation = Map<String, dynamic>.from(
              widget.booking['pickup'],
            );
          } else {
            pickupLocation = {
              'address':
                  widget.booking['pickupLocation']?.toString() ??
                  widget.booking['pickup']?.toString() ??
                  'Unknown',
              'latitude': widget.booking['pickupLatitude'],
              'longitude': widget.booking['pickupLongitude'],
            };
          }

          // Extract destination
          Map<String, dynamic> destination = {};
          if (widget.booking['destination'] is Map) {
            destination = Map<String, dynamic>.from(
              widget.booking['destination'],
            );
          } else {
            destination = {
              'address': widget.booking['destination']?.toString() ?? 'Unknown',
              'latitude': widget.booking['destinationLatitude'],
              'longitude': widget.booking['destinationLongitude'],
            };
          }

          // Fire-and-forget: Cloud Function handles wallet, earnings, receipts
          FirebaseFunctions.instanceFor(region: 'asia-southeast1')
              .httpsCallable('completeTrip')
              .call({
                'bookingId': bookingId,
                'paymentMethod': paymentMethod,
                'isPaid': isPaid,
                'fare': originalFare,
                'tipAmount': tipAmount,
                'pickupLocation': pickupLocation,
                'destination': destination,
                'driverWalletPreCredited':
                    walletCreditResult['credited'] == true,
                'driverWalletCreditAmount': walletCreditResult['amount'] ?? 0.0,
                'driverWalletCreditSource': 'driver_app_pre_complete_trip',
              })
              .then((result) {
                print(
                  '[COMPLETE_TRIP] OK bookingId=$bookingId '
                  'data=${result.data}',
                );
              })
              .catchError((Object e) async {
                print(
                  '[COMPLETE_TRIP] FAILED bookingId=$bookingId error=$e',
                );
                print(
                  '[COMPLETE_TRIP] Trying local earnings fallback (Firestore)...',
                );
                try {
                  final commissionFee =
                      (widget.booking['commissionFee'] as num?)?.toDouble() ??
                      (originalFare *
                          ((widget.booking['commissionRateValue'] as num?)
                                  ?.toDouble() ??
                              0.15));
                  await EarningsService.recordEarnings(
                    bookingId: bookingId,
                    fare: originalFare,
                    customerId:
                        widget.booking['userId']?.toString() ??
                        widget.booking['customerId']?.toString() ??
                        '',
                    pickupLocation: pickupLocation,
                    destination: destination,
                    completedAt: DateTime.now(),
                    paymentMethod: paymentMethod.toString(),
                    isPaid: isPaid == true,
                    commissionFee: commissionFee,
                  );
                  await FirebaseFirestore.instance
                      .collection('bookings')
                      .doc(bookingId)
                      .set({
                    'earningsRecorded': true,
                    'earningsRecordedAt': FieldValue.serverTimestamp(),
                  }, SetOptions(merge: true));
                  print(
                    '[COMPLETE_TRIP] Local earnings fallback OK for $bookingId',
                  );
                } catch (fallbackError) {
                  print(
                    '[COMPLETE_TRIP] Local earnings fallback FAILED: '
                    '$fallbackError',
                  );
                }
              });
        }

        // Show completion dialog immediately
        _showTripCompletedDialog();
        return; // Skip the generic Firestore update + setState below
      }

      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.booking['id'])
          .update(updateData);

      if (mounted) {
        setState(() {
          _currentStatus = newStatus;
        });
      }

      if (newStatus == 'completed') {
        _showTripCompletedDialog();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error updating trip status: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _removePickupMarkerAndUpdateRoute() async {
    if (_googleMapController == null || !mounted) return;

    try {
      // Remove pickup marker — pickup phase is over, now showing destination phase.
      if (mounted) {
        setState(() {
          _markers.removeWhere(
            (marker) => marker.markerId.value == "pickup-location",
          );
        });
      }

      // 🔥 PHASE TRANSITION: now show the red destination marker (was hidden
      // during the pickup phase so the driver only saw one marker at a time).
      final destLat = widget.booking['destinationLatitude'];
      final destLng = widget.booking['destinationLongitude'];
      if (destLat != null && destLng != null && mounted) {
        setState(() {
          _markers.removeWhere(
            (m) => m.markerId.value == "destination-location",
          );
          _markers.add(
            Marker(
              markerId: MarkerId("destination-location"),
              position: LatLng(destLat, destLng),
              infoWindow: InfoWindow(title: "Destination"),
              icon: BitmapDescriptor.defaultMarkerWithHue(
                BitmapDescriptor.hueRed,
              ),
            ),
          );
        });
      }

      // Remove old route
      if (mounted) {
        setState(() {
          _polylines.clear();
          _fullRoutePoints = [];
        });
      }

      // Check if booking has a stop
      var stopLat = widget.booking['stopLatitude'];
      var stopLng = widget.booking['stopLongitude'];
      // Fallback: extract from stops array if individual fields are missing
      if (stopLat == null || stopLng == null) {
        final stopsArray = widget.booking['stops'];
        if (stopsArray is List && stopsArray.isNotEmpty) {
          stopLat = stopsArray[0]['latitude'];
          stopLng = stopsArray[0]['longitude'];
        }
      }
      final hasStop =
          (widget.booking['stopDestination'] != null &&
              widget.booking['stopDestination'].toString().isNotEmpty) ||
          (stopLat != null && stopLng != null);

      // Create new route from rider's current location
      if (_currentRiderPosition != null) {
        final destLat = widget.booking['destinationLatitude'];
        final destLng = widget.booking['destinationLongitude'];

        if (hasStop && stopLat != null && stopLng != null) {
          // Route to STOP first
          await _addRouteLine(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            stopLat,
            stopLng,
            waypoints: [],
          );

          // Fit map to show rider location and stop
          await _fitMapToMarkers(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            stopLat,
            stopLng,
          );
        } else if (destLat != null && destLng != null) {
          // No stop, route directly to destination
          await _addRouteLine(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            destLat,
            destLng,
            waypoints: [],
          );

          // Fit map to show rider location and destination
          await _fitMapToMarkers(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            destLat,
            destLng,
          );
        }
      }
    } catch (e) {}
  }

  void _showTripCompletedDialog() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => WillPopScope(
        onWillPop: () async => false,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.9,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Check Icon
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: Color(0xFF1E40AF),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 36,
                    ),
                  ),

                  SizedBox(height: 16),

                  Text(
                    'Trip Completed',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Here\'s the full breakdown',
                    style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                  ),

                  SizedBox(height: 20),

                  // Detailed breakdown
                  Builder(
                    builder: (context) {
                      final originalFare =
                          (widget.booking['originalFare'] ??
                                  widget.booking['fare'] ??
                                  0.0)
                              .toDouble();
                      final cRate =
                          widget.booking['commissionRateValue'] != null
                          ? (widget.booking['commissionRateValue'] as num)
                                .toDouble()
                          : _commissionRate;
                      final commissionFee =
                          (widget.booking['commissionFee'] ??
                                  originalFare * cRate)
                              .toDouble();
                      final driverEarnings = originalFare - commissionFee;
                      final tipAmount = (widget.booking['tipAmount'] ?? 0.0)
                          .toDouble();
                      final voucherDiscount =
                          (widget.booking['voucherDiscount'] ?? 0.0).toDouble();
                      final voucherCode = (widget.booking['voucherCode'] ?? '')
                          .toString();
                      final pointsDiscount =
                          (widget.booking['pointsDiscount'] ?? 0.0).toDouble();
                      final referralWalletDiscount =
                          (widget.booking['referralWalletDiscount'] ?? 0.0)
                              .toDouble();
                      final totalDiscount =
                          voucherDiscount +
                          pointsDiscount +
                          referralWalletDiscount;
                      final passengerPaid = (originalFare - totalDiscount)
                          .clamp(0.0, originalFare);
                      final paymentMethod =
                          (widget.booking['paymentMethod'] ?? 'cash')
                              .toString()
                              .toLowerCase();
                      final isCash = paymentMethod == 'cash';

                      return Column(
                        children: [
                          // Driver earnings hero card
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFDCFCE7), Color(0xFFBBF7D0)],
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  'YOUR EARNINGS',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF166534),
                                    letterSpacing: 1.5,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  '₱${(driverEarnings + tipAmount).toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF14532D),
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                if (tipAmount > 0) ...[
                                  SizedBox(height: 4),
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.7),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      'Includes ₱${tipAmount.toStringAsFixed(2)} tip',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF92400E),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),

                          SizedBox(height: 16),

                          // Passenger paid callout
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isCash
                                  ? Color(0xFFFFFBEB)
                                  : Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isCash
                                    ? Color(0xFFF59E0B)
                                    : Color(0xFF60A5FA),
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      isCash
                                          ? Icons.payments_rounded
                                          : Icons.verified_rounded,
                                      size: 18,
                                      color: isCash
                                          ? Color(0xFFB45309)
                                          : Color(0xFF1E40AF),
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      isCash
                                          ? 'PASSENGER PAID YOU (CASH)'
                                          : 'PASSENGER PAID ONLINE',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.1,
                                        color: isCash
                                            ? Color(0xFFB45309)
                                            : Color(0xFF1E40AF),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 6),
                                Text(
                                  '₱${passengerPaid.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w900,
                                    color: isCash
                                        ? Color(0xFF92400E)
                                        : Color(0xFF1E3A8A),
                                  ),
                                ),
                                if (totalDiscount > 0) ...[
                                  SizedBox(height: 4),
                                  Text(
                                    'Passenger had ₱${totalDiscount.toStringAsFixed(2)} discount — XICAR covered it.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: isCash
                                          ? Color(0xFF78350F)
                                          : Color(0xFF1E3A8A),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),

                          SizedBox(height: 16),

                          // Itemised breakdown
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Color(0xFFE2E8F0)),
                            ),
                            child: Column(
                              children: [
                                _buildFareRow(
                                  'Original fare',
                                  '₱${originalFare.toStringAsFixed(2)}',
                                  Color(0xFF0F172A),
                                ),
                                if (voucherDiscount > 0) ...[
                                  SizedBox(height: 6),
                                  _buildFareRow(
                                    voucherCode.isNotEmpty
                                        ? 'Voucher ($voucherCode)'
                                        : 'Voucher discount',
                                    '- ₱${voucherDiscount.toStringAsFixed(2)}',
                                    Color(0xFFB91C1C),
                                  ),
                                ],
                                if (pointsDiscount > 0) ...[
                                  SizedBox(height: 6),
                                  _buildFareRow(
                                    'Points discount',
                                    '- ₱${pointsDiscount.toStringAsFixed(2)}',
                                    Color(0xFFB91C1C),
                                  ),
                                ],
                                if (referralWalletDiscount > 0) ...[
                                  SizedBox(height: 6),
                                  _buildFareRow(
                                    'Referral credit',
                                    '- ₱${referralWalletDiscount.toStringAsFixed(2)}',
                                    Color(0xFFB91C1C),
                                  ),
                                ],
                                if (totalDiscount > 0) ...[
                                  SizedBox(height: 8),
                                  Divider(height: 1, color: Color(0xFFE2E8F0)),
                                  SizedBox(height: 8),
                                  _buildFareRow(
                                    'Passenger paid',
                                    '₱${passengerPaid.toStringAsFixed(2)}',
                                    Color(0xFF1E40AF),
                                  ),
                                ],
                                // ELLIECODE — XICAR commission hidden in the
                                // booking view; shown only in booking history.
                                if (tipAmount > 0) ...[
                                  SizedBox(height: 6),
                                  _buildFareRow(
                                    'Tip',
                                    '+ ₱${tipAmount.toStringAsFixed(2)}',
                                    Color(0xFF166534),
                                  ),
                                ],
                                SizedBox(height: 8),
                                Divider(height: 1, color: Color(0xFFE2E8F0)),
                                SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Total Earnings',
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: Color(0xFF059669),
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      '₱${(driverEarnings + tipAmount).toStringAsFixed(2)}',
                                      style: TextStyle(
                                        fontSize: 17,
                                        color: Color(0xFF059669),
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  SizedBox(height: 20),

                  // Continue Button
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () async {
                        Navigator.of(context).pop(); // Close dialog
                        Navigator.of(
                          context,
                        ).pop(); // Pop NavigationPage back to existing HomePage
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF1E40AF),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        'CONTINUE',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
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

  void _copyPhoneNumber(String phoneNumber) {
    _callPhoneNumber(phoneNumber);
  }

  /// Open the native phone dialer with the rider's number pre-filled.
  /// Works on both Android and iOS. Falls back to copying + toast if
  /// the device has no dialer (rare — tablets without SIM, simulators).
  Future<void> _callPhoneNumber(String phoneNumber) async {
    final sanitized = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    if (sanitized.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: sanitized);
    bool ok = false;
    try {
      // platformDefault is the most reliable across Android OEMs for tel:
      ok = await launchUrl(uri, mode: LaunchMode.platformDefault);
    } catch (_) {}
    if (!ok) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!ok) {
      // No dialer available — fall back to clipboard so the driver
      // can still reach the rider.
      await Clipboard.setData(ClipboardData(text: phoneNumber));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No dialer available — copied: $phoneNumber'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _openMessageModal() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatPage(booking: widget.booking),
      ),
    );
  }

  /// Safely convert a dynamic Firestore value to double
  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  bool _isOnlinePaidBooking(Map<String, dynamic> booking) {
    final paymentMethod = (booking['paymentMethod'] ?? 'cash')
        .toString()
        .trim()
        .toLowerCase();
    final paidStatus = (booking['paymentStatus'] ?? '')
        .toString()
        .trim()
        .toLowerCase();

    return booking['isPaid'] == true ||
        paidStatus == 'paid' ||
        paidStatus == 'completed' ||
        (paymentMethod.isNotEmpty &&
            paymentMethod != 'cash' &&
            paymentMethod != 'cod');
  }

  double _roundMoney(double value) => (value * 100).round() / 100;

  Future<Map<String, dynamic>> _creditOnlinePaymentToDriverWalletIfNeeded({
    required String bookingId,
    required String driverId,
    required double originalFare,
    required double tipAmount,
  }) async {
    final db = FirebaseFirestore.instance;
    final bookingRef = db.collection('bookings').doc(bookingId);
    final driverRef = db.collection('riders').doc(driverId);

    return db.runTransaction<Map<String, dynamic>>((txn) async {
      final bookingSnap = await txn.get(bookingRef);
      if (!bookingSnap.exists) {
        return {'credited': false, 'amount': 0.0, 'reason': 'booking_missing'};
      }

      final booking = bookingSnap.data()!;

      // Check with fresh Firestore data, not stale widget.booking
      if (!_isOnlinePaidBooking(booking)) {
        return {'credited': false, 'amount': 0.0, 'reason': 'not_online_paid'};
      }

      if (booking['driverWalletCredited'] == true) {
        return {
          'credited': false,
          'amount': _toDouble(booking['driverWalletCreditAmount']) ?? 0.0,
          'reason': 'already_credited',
        };
      }

      final fare =
          _toDouble(booking['originalFare']) ??
          _toDouble(booking['fare']) ??
          originalFare;
      final commissionRate =
          _toDouble(booking['commissionRateValue']) ?? _commissionRate;
      final commissionFee =
          _toDouble(booking['commissionFee']) ??
          _roundMoney(fare * commissionRate);
      final tip = _toDouble(booking['tipAmount']) ?? tipAmount;
      final walletCredit = _roundMoney(
        (fare - commissionFee + tip).clamp(0, double.infinity).toDouble(),
      );

      if (walletCredit <= 0) {
        txn.update(bookingRef, {
          'driverWalletCredited': true,
          'driverWalletCreditAmount': 0,
          'driverWalletCreditSkippedReason': 'zero_or_negative_credit',
          'driverWalletCreditedAt': FieldValue.serverTimestamp(),
        });
        return {'credited': false, 'amount': 0.0, 'reason': 'zero_credit'};
      }

      txn.update(driverRef, {
        'walletBalance': FieldValue.increment(walletCredit),
        'availableBalance': FieldValue.increment(walletCredit),
        'lastOnlineRideCreditAt': FieldValue.serverTimestamp(),
        'lastOnlineRideCreditAmount': walletCredit,
      });

      txn.update(bookingRef, {
        'driverWalletCredited': true,
        'driverWalletCreditAmount': walletCredit,
        'driverWalletCreditSource': 'driver_app_pre_complete_trip',
        'driverWalletCreditVersion': 1,
        'driverWalletCreditedAt': FieldValue.serverTimestamp(),
        'settlementStatus': 'driver_wallet_credited',
        'settlementUpdatedAt': FieldValue.serverTimestamp(),
        'isPaid': true,
        'paymentStatus': 'paid',
      });

      return {'credited': true, 'amount': walletCredit, 'reason': 'credited'};
    });
  }

  /// Check if driver is still heading to pickup (not yet picked up passenger)
  bool get _isGoingToPickup {
    return _currentStatus == 'accepted' ||
        _currentStatus == 'arrived' ||
        _currentStatus == 'scheduled_accepted';
  }

  /// Maximum distance (in meters) the driver can be from the pickup location
  /// before the "ARRIVED" button is enabled. Prevents drivers from marking
  /// themselves as arrived from kilometers away.
  static const double _arrivedRadiusMeters = 200.0;

  /// Distance in meters from the driver's current GPS to the pickup location.
  /// Returns null if either the driver position or pickup coords are missing.
  double? get _distanceToPickupMeters {
    if (_currentRiderPosition == null) return null;
    final pickupLat = _toDouble(widget.booking['pickupLatitude']);
    final pickupLng = _toDouble(widget.booking['pickupLongitude']);
    if (pickupLat == null || pickupLng == null) return null;
    if (pickupLat == 0 && pickupLng == 0) return null;
    return geo.Geolocator.distanceBetween(
      _currentRiderPosition!.latitude,
      _currentRiderPosition!.longitude,
      pickupLat,
      pickupLng,
    );
  }

  /// True when the driver is currently within [_arrivedRadiusMeters] of the
  /// pickup location, OR has already entered that radius at least once during
  /// this booking (sticky). ELLIECODE — the sticky behaviour means a driver who
  /// reached pickup then drifted back out can still tap ARRIVED.
  bool get _isAtPickup {
    if (_hasReachedPickupRadius) return true;
    final d = _distanceToPickupMeters;
    return d != null && d <= _arrivedRadiusMeters;
  }

  /// Human-readable distance for the pickup-proximity hint.
  String _formatPickupDistance(double meters) {
    if (meters < 1000) return '${meters.toStringAsFixed(0)} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  /// Show a smooth confirmation modal before marking the booking as
  /// "arrived". Displays the driver's live distance to the pickup and lets
  /// them either confirm or cancel.
  Future<void> _confirmArrivedAtPickup() async {
    final distance = _distanceToPickupMeters;
    if (distance == null) return;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.45),
      builder: (sheetCtx) {
        return _ArriveConfirmSheet(
          getDistance: () => _distanceToPickupMeters,
          radiusMeters: _arrivedRadiusMeters,
          hasReachedRadius: _hasReachedPickupRadius,
          formatDistance: _formatPickupDistance,
        );
      },
    );

    if (confirmed == true) {
      await _updateBookingStatus('arrived');
    }
  }

  /// Launch the free in-app MapLibre turn-by-turn navigation to whichever
  /// target is active right now (pickup while heading to pickup, otherwise
  /// the destination).
  void _startInAppNavigation() {
    final pickupLat = _toDouble(widget.booking['pickupLatitude']);
    final pickupLng = _toDouble(widget.booking['pickupLongitude']);
    final destLat = _toDouble(widget.booking['destinationLatitude']);
    final destLng = _toDouble(widget.booking['destinationLongitude']);

    double? targetLat;
    double? targetLng;
    String label;
    // Match MapLibre: pickup until Start Trip (picked_up / in_progress).
    final goingToPickup = _currentStatus != 'picked_up' &&
        _currentStatus != 'in_progress';
    if (goingToPickup && pickupLat != null && pickupLng != null) {
      targetLat = pickupLat;
      targetLng = pickupLng;
      label = 'the pickup location';
    } else {
      targetLat = destLat;
      targetLng = destLng;
      label = 'your destination';
    }

    if (targetLat == null || targetLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No valid coordinates to navigate to')),
      );
      return;
    }

    final bookingPayload = Map<String, dynamic>.from(widget.booking);
    bookingPayload['status'] = _currentStatus;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MapLibreNavigationScreen(
          destLat: targetLat!,
          destLng: targetLng!,
          destLabel: label,
          booking: bookingPayload,
        ),
      ),
    );
  }

  void _openNavigationModal() {
    final pickupLat = _toDouble(widget.booking['pickupLatitude']);
    final pickupLng = _toDouble(widget.booking['pickupLongitude']);
    final destLat = _toDouble(widget.booking['destinationLatitude']);
    final destLng = _toDouble(widget.booking['destinationLongitude']);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              SizedBox(height: 14),
              Text(
                'Navigate to',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _buildNavOption(
                      icon: Icons.map_rounded,
                      color: Color(0xFF16A34A),
                      label: 'Google Maps',
                      onTap: () {
                        Navigator.pop(context);
                        _openGoogleMaps(pickupLat, pickupLng, destLat, destLng);
                      },
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: _buildNavOption(
                      icon: Icons.navigation_rounded,
                      color: Color(0xFF2563EB),
                      label: 'Waze',
                      onTap: () {
                        Navigator.pop(context);
                        _openWaze(pickupLat, pickupLng, destLat, destLng);
                      },
                    ),
                  ),
                ],
              ),
              SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Cancel',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Extract a clean address string from a booking field that could be String or Map
  String _extractAddress(dynamic value) {
    if (value == null) return '';
    if (value is String) return value;
    if (value is Map) {
      return (value['address'] ?? value['name'] ?? '').toString();
    }
    return '';
  }

  Future<void> _openGoogleMaps(
    double? pickupLat,
    double? pickupLng,
    double? destLat,
    double? destLng,
  ) async {
    // Determine target based on booking status
    double? targetLat;
    double? targetLng;
    String targetLabel;
    String targetAddress;

    if (_isGoingToPickup && pickupLat != null && pickupLng != null) {
      targetLat = pickupLat;
      targetLng = pickupLng;
      targetLabel = 'Pickup Location';
      targetAddress = _extractAddress(widget.booking['pickupLocation']);
      if (targetAddress.isEmpty) {
        targetAddress = _extractAddress(widget.booking['pickup']);
      }
    } else if (destLat != null && destLng != null) {
      targetLat = destLat;
      targetLng = destLng;
      targetLabel = 'Destination';
      targetAddress = _extractAddress(widget.booking['destination']);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('No valid coordinates available')));
      return;
    }

    final coordsStr = '$targetLat,$targetLng';

    try {
      // Use google.navigation: URI on BOTH iOS and Android
      // This auto-starts turn-by-turn navigation immediately (no need to press Start)
      final Uri navUri = Uri.parse('google.navigation:q=$coordsStr&mode=d');
      try {
        final launched = await launchUrl(
          navUri,
          mode: LaunchMode.externalApplication,
        );
        if (launched) {
          return;
        }
      } catch (_) {}

      if (Platform.isIOS) {
        // iOS fallback: comgooglemaps:// (route preview, user presses Start)
        // ALWAYS use coordinates for daddr to avoid geocoding mismatch
        final Uri googleMapsIOSUri = Uri.parse(
          'comgooglemaps://?daddr=$coordsStr&directionsmode=driving',
        );
        try {
          final launched = await launchUrl(
            googleMapsIOSUri,
            mode: LaunchMode.externalApplication,
          );
          if (launched) {
            return;
          }
        } catch (_) {}

        // Last fallback: Apple Maps
        final Uri appleMapsUri = Uri.parse(
          'https://maps.apple.com/?daddr=$coordsStr&dirflg=d',
        );
        await launchUrl(appleMapsUri, mode: LaunchMode.externalApplication);
      } else {
        // Android fallback: Google Maps URL with dir_action=navigate
        final Uri webUri = Uri.parse(
          'https://www.google.com/maps/dir/?api=1&destination=$coordsStr&travelmode=driving&dir_action=navigate',
        );
        await launchUrl(webUri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not open Google Maps')));
    }
  }

  Future<void> _openWaze(
    double? pickupLat,
    double? pickupLng,
    double? destLat,
    double? destLng,
  ) async {
    // Determine target coordinates based on booking status
    double? targetLat;
    double? targetLng;
    String targetLabel;

    if (_isGoingToPickup && pickupLat != null && pickupLng != null) {
      targetLat = pickupLat;
      targetLng = pickupLng;
      targetLabel = 'Pickup Location';
    } else if (destLat != null && destLng != null) {
      targetLat = destLat;
      targetLng = destLng;
      targetLabel = 'Destination';
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('No valid coordinates available')));
      return;
    }

    // Strategy: Try Waze app → Waze universal link → show error
    // Use try/catch instead of canLaunchUrl (unreliable on Android 11+)

    // 1. Try Waze app deep link directly
    try {
      final Uri wazeAppUri = Uri.parse(
        'waze://?ll=$targetLat,$targetLng&navigate=yes',
      );
      final launched = await launchUrl(
        wazeAppUri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) {
        return;
      }
    } catch (e) {}

    // 2. Try Waze universal link (opens Waze if installed, browser if not)
    try {
      final Uri wazeWebUri = Uri.parse(
        'https://waze.com/ul?ll=$targetLat,$targetLng&navigate=yes&z=10',
      );
      final launched = await launchUrl(
        wazeWebUri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) {
        return;
      }
    } catch (e) {}

    // 3. All failed - show error
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Could not open Waze. Please make sure Waze is installed.',
        ),
      ),
    );
  }

  void _onMapCreated(GoogleMapController controller) {
    _googleMapController = controller;

    // Initialize map and add route
    _initializeMap();
  }

  Future<void> _initializeMap() async {
    if (_googleMapController == null) return;

    try {
      // Force update rider location marker
      if (_currentRiderPosition != null) {
        await _addRiderLocationMarker();
      } else {
        // Wait a bit and try again
        await Future.delayed(Duration(seconds: 2));
        if (_currentRiderPosition != null) {
          await _addRiderLocationMarker();
        }
      }

      // Add markers for pickup and destination
      await _addPickupAndDestinationMarkers();
    } catch (e) {}
  }

  Future<void> _addPickupAndDestinationMarkers() async {
    if (_googleMapController == null) return;

    final pickupLat = widget.booking['pickupLatitude'];
    final pickupLng = widget.booking['pickupLongitude'];
    final destLat = widget.booking['destinationLatitude'];
    final destLng = widget.booking['destinationLongitude'];

    if (pickupLat == null ||
        pickupLng == null ||
        destLat == null ||
        destLng == null) {
      return;
    }

    try {
      // Only add pickup marker if status is still 'accepted'
      if (_currentStatus == 'accepted') {
        // Add pickup marker (green)
        final pickupMarker = Marker(
          markerId: MarkerId("pickup-location"),
          position: LatLng(pickupLat, pickupLng),
          infoWindow: InfoWindow(title: "Pickup Location"),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueGreen,
          ),
        );

        setState(() {
          _markers.add(pickupMarker);
        });
      }

      // Add stop marker (orange) if it exists
      var stopLat = widget.booking['stopLatitude'];
      var stopLng = widget.booking['stopLongitude'];
      final stopDest = widget.booking['stopDestination'];
      // Fallback: extract from stops array
      if (stopLat == null || stopLng == null) {
        final stopsArray = widget.booking['stops'];
        if (stopsArray is List && stopsArray.isNotEmpty) {
          stopLat = stopsArray[0]['latitude'];
          stopLng = stopsArray[0]['longitude'];
        }
      }
      final hasStop =
          (stopLat != null && stopLng != null) &&
          ((stopDest != null && stopDest.toString().isNotEmpty) ||
              (widget.booking['stopAddresses'] is List &&
                  (widget.booking['stopAddresses'] as List).isNotEmpty));

      if (hasStop) {
        final stopMarker = Marker(
          markerId: MarkerId("stop-location"),
          position: LatLng(stopLat, stopLng),
          infoWindow: InfoWindow(title: "Stop Location"),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueOrange,
          ),
        );

        setState(() {
          _markers.add(stopMarker);
        });
      }

      // Add destination marker (red) - ONLY after pickup phase begins.
      // Phase rule: while status is 'accepted'/'arrived' the driver only sees
      // the green pickup marker. Once status flips to 'picked_up' /
      // 'in_progress' (or no pickup is needed yet), we show the red
      // destination marker.
      if (_currentStatus == 'picked_up' || _currentStatus == 'in_progress') {
        final destMarker = Marker(
          markerId: MarkerId("destination-location"),
          position: LatLng(destLat, destLng),
          infoWindow: InfoWindow(title: "Destination"),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        );

        setState(() {
          _markers.add(destMarker);
        });
      }

      // Smart route logic: Show route to pickup first, then to stop (if exists), then to destination
      // ELLIECODE — route to PICKUP for the whole pickup phase (accepted/arrived/
      // scheduled_accepted), and to the destination only AFTER Start Trip
      // (picked_up/in_progress). Previously 'arrived' wrongly routed to the
      // destination because the check was `== 'accepted'`.
      if (_isGoingToPickup && _currentRiderPosition != null) {
        // Route from rider's current location to pickup
        await _addRouteLine(
          _currentRiderPosition!.latitude,
          _currentRiderPosition!.longitude,
          pickupLat,
          pickupLng,
          waypoints: [], // No waypoints when going to pickup
        );

        // Fit map to show rider location and pickup
        await _fitMapToMarkers(
          _currentRiderPosition!.latitude,
          _currentRiderPosition!.longitude,
          pickupLat,
          pickupLng,
        );
      } else if (!_isGoingToPickup &&
          _currentRiderPosition != null) {
        // After pickup: Route to stop first (if exists and not finished), then destination
        if (hasStop && !_isAtStop) {
          // Route from rider → stop (direct, no waypoints)
          await _addRouteLine(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            stopLat,
            stopLng,
            waypoints: [],
          );

          // Fit map to show rider location and stop
          await _fitMapToMarkers(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            stopLat,
            stopLng,
          );
        } else if (hasStop && _isAtStop) {
          // After finishing stop: Route from rider → destination
          await _addRouteLine(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            destLat,
            destLng,
            waypoints: [],
          );

          // Fit map to show rider location and destination
          await _fitMapToMarkers(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            destLat,
            destLng,
          );
        } else {
          // No stop: Route from rider → destination
          await _addRouteLine(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            destLat,
            destLng,
            waypoints: [],
          );

          // Fit map to show rider location and destination
          await _fitMapToMarkers(
            _currentRiderPosition!.latitude,
            _currentRiderPosition!.longitude,
            destLat,
            destLng,
          );
        }
      } else if (_currentStatus != 'accepted' && _currentStatus != 'arrived') {
        // Fallback: route between pickup and destination (only for active trip states)
        if (hasStop) {
          await _addRouteLine(
            pickupLat,
            pickupLng,
            destLat,
            destLng,
            waypoints: [LatLng(stopLat, stopLng)],
          );
        } else {
          await _addRouteLine(
            pickupLat,
            pickupLng,
            destLat,
            destLng,
            waypoints: [],
          );
        }
        await _fitMapToMarkers(pickupLat, pickupLng, destLat, destLng);
      } else {
        // Status is accepted/arrived but no rider position yet — just show markers, route will be drawn once GPS is available
        await _fitMapToMarkers(pickupLat, pickupLng, destLat, destLng);
      }
    } catch (e) {}
  }

  Future<void> _addRouteLine(
    double pickupLat,
    double pickupLng,
    double destLat,
    double destLng, {
    List<LatLng> waypoints = const [],
  }) async {
    try {
      // Get real directions from Google Directions API instead of straight line
      await _getGoogleDirections(
        pickupLat,
        pickupLng,
        destLat,
        destLng,
        waypoints: waypoints,
      );
    } catch (e) {
      // Fallback to straight line if API fails
      await _addStraightLineRoute(pickupLat, pickupLng, destLat, destLng);
    }
  }

  Future<void> _getGoogleDirections(
    double pickupLat,
    double pickupLng,
    double destLat,
    double destLng, {
    List<LatLng> waypoints = const [],
  }) async {
    try {
      // Build URL for self-hosted OSM API (format: start=lat,lon&via=lat,lon&end=lat,lon)
      const osmApiBase = 'https://osm-api.xicar.net';
      String url =
          '$osmApiBase/api/v1/route?start=$pickupLat,$pickupLng';
      for (final wp in waypoints) {
        url += '&via=${wp.latitude},${wp.longitude}';
      }
      url += '&end=$destLat,$destLng&alternatives=false';

      final response = await http.get(
        Uri.parse(url),
        headers: {'User-Agent': 'XicarDriverApp/1.0'},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['success'] == true &&
            data['routes'] != null &&
            data['routes'].isNotEmpty) {
          final route = data['routes'][0];
          final polyline = route['geometry']['encoded'];

          // Decode polyline points
          List<PointLatLng> result = polylinePoints.decodePolyline(polyline);
          List<LatLng> polylineCoordinates = result
              .map((point) => LatLng(point.latitude, point.longitude))
              .toList();

          // Add polyline to map
          final routePolyline = Polyline(
            polylineId: PolylineId("route"),
            color: Colors.blue,
            width: 6,
            points: polylineCoordinates,
          );

          setState(() {
            _polylines.removeWhere((p) => p.polylineId.value == 'route');
            _polylines.add(routePolyline);
            _fullRoutePoints = List<LatLng>.from(polylineCoordinates);
            _activeRouteColor = Colors.blue;
            _activeRouteWidth = 6;
          });
        } else {
          throw Exception('No routes found from OSRM');
        }
      } else {
        throw Exception('HTTP ${response.statusCode}: ${response.body}');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> _addStraightLineRoute(
    double pickupLat,
    double pickupLng,
    double destLat,
    double destLng,
  ) async {
    try {
      final points = [LatLng(pickupLat, pickupLng), LatLng(destLat, destLng)];
      final routePolyline = Polyline(
        polylineId: PolylineId("route"),
        color: Colors.orange,
        width: 4,
        points: points,
      );

      setState(() {
        _polylines.removeWhere((p) => p.polylineId.value == 'route');
        _polylines.add(routePolyline);
        _fullRoutePoints = List<LatLng>.from(points);
        _activeRouteColor = Colors.orange;
        _activeRouteWidth = 4;
      });
    } catch (e) {}
  }

  Future<void> _fitMapToMarkers(
    double pickupLat,
    double pickupLng,
    double destLat,
    double destLng,
  ) async {
    try {
      // Calculate bounds to fit both markers
      LatLngBounds bounds;
      if (pickupLat > destLat && pickupLng > destLng) {
        bounds = LatLngBounds(
          southwest: LatLng(destLat, destLng),
          northeast: LatLng(pickupLat, pickupLng),
        );
      } else if (pickupLng > destLng) {
        bounds = LatLngBounds(
          southwest: LatLng(pickupLat, destLng),
          northeast: LatLng(destLat, pickupLng),
        );
      } else if (pickupLat > destLat) {
        bounds = LatLngBounds(
          southwest: LatLng(destLat, pickupLng),
          northeast: LatLng(pickupLat, destLng),
        );
      } else {
        bounds = LatLngBounds(
          southwest: LatLng(pickupLat, pickupLng),
          northeast: LatLng(destLat, destLng),
        );
      }

      CameraUpdate cameraUpdate = CameraUpdate.newLatLngBounds(bounds, 100);
      await _googleMapController?.animateCamera(cameraUpdate);
    } catch (e) {}
  }

  void _toggleBottomSheet() {
    setState(() {
      _isBottomSheetExpanded = !_isBottomSheetExpanded;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Calculate if we have extra content (notes or quiet ride)
    final bool hasQuietRide = widget.booking['quietRide'] == true;
    final bool hasNotes = widget.booking['notes']?.isNotEmpty == true;
    final bool hasExtraContent = hasQuietRide || hasNotes;
    final bottomSafeArea = MediaQuery.of(context).padding.bottom;
    final screenHeight = MediaQuery.of(context).size.height;

    // Pre-compute fare values
    final totalFare = (widget.booking['fare'] ?? 0).toDouble();
    final originalFare = (widget.booking['originalFare'] ?? totalFare)
        .toDouble();
    final isPaid = widget.booking['isPaid'] ?? false;
    final paymentMethod = widget.booking['paymentMethod'] ?? 'cash';
    final isCash = !isPaid || paymentMethod == 'cash';
    final cRateValue = widget.booking['commissionRateValue'] != null
        ? (widget.booking['commissionRateValue'] as num).toDouble()
        : _commissionRate;
    final commissionFee =
        (widget.booking['commissionFee'] ?? originalFare * cRateValue)
            .toDouble();
    final netEarnings = originalFare - commissionFee;
    final tipAmount = (widget.booking['tipAmount'] ?? 0).toDouble();
    final voucherDiscount = (widget.booking['voucherDiscount'] ?? 0.0)
        .toDouble();
    final voucherCode = (widget.booking['voucherCode'] ?? '').toString();
    final pointsDiscount = (widget.booking['pointsDiscount'] ?? 0.0).toDouble();
    final referralWalletDiscount =
        (widget.booking['referralWalletDiscount'] ?? 0.0).toDouble();
    final totalDiscount =
        voucherDiscount + pointsDiscount + referralWalletDiscount;
    final passengerPaid = (originalFare - totalDiscount).clamp(
      0.0,
      originalFare,
    );

    return Scaffold(
      body: Stack(
        children: [
          // Map
          GoogleMap(
            onMapCreated: _onMapCreated,
            initialCameraPosition: CameraPosition(
              target: LatLng(0, 0),
              zoom: 14.0,
            ),
            markers: _markers,
            polylines: _polylines,
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
          ),

          // Back button only
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 10,
            child: IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: Icon(
                Icons.arrow_back,
                color: Color(0xFF1E40AF),
                size: 22,
                shadows: [
                  Shadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),

          // Center on MY (driver) location — always visible
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            right: 10,
            child: GestureDetector(
              onTap: () {
                if (_currentRiderPosition != null) {
                  _googleMapController?.animateCamera(
                    CameraUpdate.newCameraPosition(
                      CameraPosition(
                        target: LatLng(
                          _currentRiderPosition!.latitude,
                          _currentRiderPosition!.longitude,
                        ),
                        zoom: 17.0,
                      ),
                    ),
                  );
                }
              },
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.15),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.my_location_rounded,
                  color: Color(0xFF1E40AF),
                  size: 24,
                ),
              ),
            ),
          ),

          // Center on passenger button — appears below once passenger GPS loads
          if (_userMarkerPosition != null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 64,
              right: 10,
              child: GestureDetector(
                onTap: () {
                  if (_userMarkerPosition != null) {
                    _googleMapController?.animateCamera(
                      CameraUpdate.newCameraPosition(
                        CameraPosition(
                          target: _userMarkerPosition!,
                          zoom: 17.0,
                        ),
                      ),
                    );
                  }
                },
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.15),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.person_pin_circle,
                    color: Color(0xFF1E40AF),
                    size: 26,
                  ),
                ),
              ),
            ),

          // ─── BOTTOM PANEL ───
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: AnimatedSize(
              duration: Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              clipBehavior: Clip.antiAlias,
              child: Container(
                decoration: BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(24),
                    topRight: Radius.circular(24),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.12),
                      blurRadius: 24,
                      offset: Offset(0, -4),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // ── Handle bar ──
                      GestureDetector(
                        onTap: _toggleBottomSheet,
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          width: double.infinity,
                          alignment: Alignment.center,
                          padding: EdgeInsets.only(top: 12, bottom: 8),
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.grey[350],
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),

                      // ── COLLAPSED: Fare + Quick actions ──
                      if (!_isBottomSheetExpanded) ...[
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              // Fare (including tip) - show driver earnings after commission
                              Text(
                                '₱${(netEarnings + tipAmount).toStringAsFixed(0)}',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              if (tipAmount > 0)
                                Padding(
                                  padding: EdgeInsets.only(left: 4),
                                  child: Text(
                                    '(+₱${tipAmount.toStringAsFixed(0)} tip)',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.orange[700],
                                    ),
                                  ),
                                ),
                              if (isCash)
                                Padding(
                                  padding: EdgeInsets.only(left: 6),
                                  child: Icon(
                                    Icons.payments_outlined,
                                    size: 18,
                                    color: Colors.green[600],
                                  ),
                                ),
                              Spacer(),
                              // Quick action icons
                              _buildQuickAction(
                                Icons.phone,
                                Color(0xFF059669),
                                () {
                                  if (widget.booking['userPhone'] != null)
                                    _copyPhoneNumber(
                                      widget.booking['userPhone'],
                                    );
                                },
                              ),
                              SizedBox(width: 6),
                              _buildQuickAction(
                                Icons.message_rounded,
                                Color(0xFF2563EB),
                                () => _openMessageModal(),
                              ),
                              SizedBox(width: 6),
                              _buildQuickAction(
                                Icons.navigation_rounded,
                                Color(0xFF7C3AED),
                                () => _openNavigationModal(),
                              ),
                              SizedBox(width: 6),
                              _buildQuickAction(
                                Icons.keyboard_arrow_up_rounded,
                                Color(0xFF64748B),
                                _toggleBottomSheet,
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 12),
                      ],

                      // ── EXPANDED CONTENT ──
                      if (_isBottomSheetExpanded) ...[
                        // Constrain expanded content to not exceed ~60% screen height
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: screenHeight * 0.55,
                          ),
                          child: SingleChildScrollView(
                            physics: BouncingScrollPhysics(),
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // ── Status chip ──
                                Container(
                                  margin: EdgeInsets.only(bottom: 12),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _getStatusColor().withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: _getStatusColor(),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        _getStatusText(),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: _getStatusColor(),
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // ── Customer card ──
                                Container(
                                  padding: EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.grey[200]!,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 22,
                                        backgroundImage:
                                            (widget.booking['userProfileImage'] !=
                                                    null &&
                                                widget
                                                    .booking['userProfileImage']
                                                    .toString()
                                                    .isNotEmpty)
                                            ? NetworkImage(
                                                widget
                                                    .booking['userProfileImage'],
                                              )
                                            : null,
                                        backgroundColor: Color(0xFF1E40AF),
                                        child:
                                            (widget.booking['userProfileImage'] ==
                                                    null ||
                                                widget
                                                    .booking['userProfileImage']
                                                    .toString()
                                                    .isEmpty)
                                            ? Icon(
                                                Icons.person,
                                                color: Colors.white,
                                                size: 22,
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
                                              widget.booking['userName'] ??
                                                  'Customer',
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                            SizedBox(height: 2),
                                            Text(
                                              widget.booking['userPhone'] ?? '',
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: Color(0xFF64748B),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Safety Hub icon
                                      GestureDetector(
                                        onTap: () =>
                                            _showDriverSafetyHubModal(),
                                        child: Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: Color(0xFFFEE2E2),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Icons.shield_rounded,
                                            size: 18,
                                            color: Color(0xFFDC2626),
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: 6),
                                      _buildQuickAction(
                                        Icons.phone,
                                        Color(0xFF059669),
                                        () {
                                          if (widget.booking['userPhone'] !=
                                              null)
                                            _copyPhoneNumber(
                                              widget.booking['userPhone'],
                                            );
                                        },
                                      ),
                                      SizedBox(width: 6),
                                      _buildQuickAction(
                                        Icons.message_rounded,
                                        Color(0xFF2563EB),
                                        () => _openMessageModal(),
                                      ),
                                      SizedBox(width: 6),
                                      _buildQuickAction(
                                        Icons.navigation_rounded,
                                        Color(0xFF7C3AED),
                                        () => _openNavigationModal(),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: 12),

                                // ── Quiet ride / Notes badges ──
                                if (hasQuietRide)
                                  Padding(
                                    padding: EdgeInsets.only(bottom: 8),
                                    child: Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Color(0xFFFFF7ED),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: Color(0xFFFDBA74),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.volume_off_rounded,
                                            size: 18,
                                            color: Color(0xFFEA580C),
                                          ),
                                          SizedBox(width: 8),
                                          Text(
                                            'Quiet Ride — minimal conversation preferred',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF9A3412),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (hasNotes)
                                  Padding(
                                    padding: EdgeInsets.only(bottom: 8),
                                    child: Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: Color(0xFF93C5FD),
                                        ),
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Padding(
                                            padding: EdgeInsets.only(top: 1),
                                            child: Icon(
                                              Icons.sticky_note_2_rounded,
                                              size: 16,
                                              color: Color(0xFF2563EB),
                                            ),
                                          ),
                                          SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              widget.booking['notes'] ?? '',
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: Color(0xFF1E3A5F),
                                              ),
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                // ── Route card ──
                                Container(
                                  padding: EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.grey[200]!,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      // Pickup
                                      _buildRouteRow(
                                        color: Color(0xFF22C55E),
                                        icon: Icons.circle,
                                        iconSize: 10,
                                        label: 'PICKUP',
                                        address:
                                            widget.booking['pickupLocation'] ??
                                            'Unknown',
                                        detail: widget.booking['pickupDetails'],
                                        showLine: true,
                                      ),
                                      // Stop (if exists)
                                      if (widget.booking['stopDestination'] !=
                                              null &&
                                          widget.booking['stopDestination']
                                              .toString()
                                              .isNotEmpty)
                                        _buildRouteRow(
                                          color: Color(0xFFF59E0B),
                                          icon: Icons.circle,
                                          iconSize: 10,
                                          label: 'STOP',
                                          address:
                                              widget.booking['stopDestination'],
                                          showLine: true,
                                          badge: 'REQUIRED',
                                        ),
                                      // Destination
                                      _buildRouteRow(
                                        color: Color(0xFFEF4444),
                                        icon: Icons.location_on_rounded,
                                        iconSize: 16,
                                        label: 'DROP-OFF',
                                        address:
                                            widget.booking['destination'] ??
                                            'Unknown',
                                        detail: widget
                                            .booking['destinationDetails'],
                                        showLine: false,
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: 12),

                                // ── Fare card ──
                                Container(
                                  padding: EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.grey[200]!,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      // Payment badge + fare
                                      Row(
                                        children: [
                                          Container(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isCash
                                                  ? Color(0xFFDCFCE7)
                                                  : Color(0xFFDBEAFE),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  isCash
                                                      ? Icons.payments_outlined
                                                      : Icons.credit_card,
                                                  size: 14,
                                                  color: isCash
                                                      ? Color(0xFF16A34A)
                                                      : Color(0xFF2563EB),
                                                ),
                                                SizedBox(width: 4),
                                                Text(
                                                  isCash ? 'Cash' : 'Online',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: isCash
                                                        ? Color(0xFF16A34A)
                                                        : Color(0xFF2563EB),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Spacer(),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                '₱${originalFare.toStringAsFixed(2)}',
                                                style: TextStyle(
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF0F172A),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        child: Divider(
                                          height: 1,
                                          color: Colors.grey[200],
                                        ),
                                      ),
                                      // Full Fare
                                      _buildFareRow(
                                        'Full Fare',
                                        '₱${originalFare.toStringAsFixed(2)}',
                                        Color(0xFF0F172A),
                                      ),
                                      if (voucherDiscount > 0) ...[
                                        SizedBox(height: 6),
                                        _buildFareRow(
                                          voucherCode.isNotEmpty
                                              ? 'Voucher ($voucherCode)'
                                              : 'Voucher discount',
                                          '-₱${voucherDiscount.toStringAsFixed(2)}',
                                          Color(0xFFB91C1C),
                                        ),
                                      ],
                                      if (pointsDiscount > 0) ...[
                                        SizedBox(height: 6),
                                        _buildFareRow(
                                          'Points discount',
                                          '-₱${pointsDiscount.toStringAsFixed(2)}',
                                          Color(0xFFB91C1C),
                                        ),
                                      ],
                                      if (referralWalletDiscount > 0) ...[
                                        SizedBox(height: 6),
                                        _buildFareRow(
                                          'Referral credit',
                                          '-₱${referralWalletDiscount.toStringAsFixed(2)}',
                                          Color(0xFFB91C1C),
                                        ),
                                      ],
                                      if (totalDiscount > 0) ...[
                                        SizedBox(height: 8),
                                        Container(
                                          width: double.infinity,
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Color(0xFFEFF6FF),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color: Color(0xFFBFDBFE),
                                            ),
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Icon(
                                                Icons.shield_rounded,
                                                size: 14,
                                                color: Color(0xFF1E40AF),
                                              ),
                                              SizedBox(width: 6),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'Babayaran ito ng XICAR sa wallet mo',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: Color(
                                                          0xFF1E3A8A,
                                                        ),
                                                      ),
                                                    ),
                                                    SizedBox(height: 1),
                                                    Text(
                                                      'XICAR will cover the ₱${totalDiscount.toStringAsFixed(2)} discount — your earnings are based on the FULL fare.',
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        color: Color(
                                                          0xFF1E40AF,
                                                        ),
                                                        height: 1.3,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        SizedBox(height: 8),
                                        _buildFareRow(
                                          'Passenger pays',
                                          '₱${passengerPaid.toStringAsFixed(2)}',
                                          Color(0xFF1E40AF),
                                          bold: true,
                                        ),
                                      ],
                                      SizedBox(height: 6),
                                      // ELLIECODE — XICAR commission hidden in the
                                      // booking view; shown only in booking history.
                                      _buildFareRow(
                                        'Driver Earnings',
                                        '₱${netEarnings.toStringAsFixed(2)}',
                                        Color(0xFF16A34A),
                                        bold: true,
                                      ),
                                      if (tipAmount > 0) ...[
                                        SizedBox(height: 6),
                                        Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Color(0xFFFFF7ED),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Row(
                                                children: [
                                                  Icon(
                                                    Icons.volunteer_activism,
                                                    size: 14,
                                                    color: Color(0xFFEA580C),
                                                  ),
                                                  SizedBox(width: 6),
                                                  Text(
                                                    'Tip',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Color(0xFFEA580C),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              Text(
                                                '+₱${tipAmount.toStringAsFixed(2)}',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFFEA580C),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                      Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        child: Divider(
                                          height: 1,
                                          color: Colors.grey[200],
                                        ),
                                      ),
                                      SizedBox(height: 8),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            'Total Earnings',
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                          Text(
                                            '₱${(netEarnings + tipAmount).toStringAsFixed(2)}',
                                            style: TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                        ],
                                      ),

                                      // ── Passenger payment banner (EN + TL) ──
                                      // Big, dead-simple banner so drivers can
                                      // instantly see how much cash to collect
                                      // (or that the trip was prepaid online).
                                      SizedBox(height: 12),
                                      Container(
                                        width: double.infinity,
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 14,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isCash
                                              ? Color(0xFFFFFBEB)
                                              : Color(0xFFECFDF5),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          border: Border.all(
                                            color: isCash
                                                ? Color(0xFFF59E0B)
                                                : Color(0xFF10B981),
                                            width: 2,
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  isCash
                                                      ? Icons.payments_rounded
                                                      : Icons.verified_rounded,
                                                  size: 22,
                                                  color: isCash
                                                      ? Color(0xFFB45309)
                                                      : Color(0xFF047857),
                                                ),
                                                SizedBox(width: 8),
                                                Text(
                                                  isCash
                                                      ? 'COLLECT FROM PASSENGER'
                                                      : 'ALREADY PAID ONLINE',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w800,
                                                    letterSpacing: 1.2,
                                                    color: isCash
                                                        ? Color(0xFFB45309)
                                                        : Color(0xFF047857),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            SizedBox(height: 8),
                                            Text(
                                              isCash
                                                  ? '₱${(passengerPaid + tipAmount).toStringAsFixed(2)}'
                                                  : '₱0.00',
                                              style: TextStyle(
                                                fontSize: 38,
                                                fontWeight: FontWeight.w900,
                                                color: isCash
                                                    ? Color(0xFF92400E)
                                                    : Color(0xFF065F46),
                                                height: 1.0,
                                              ),
                                            ),
                                            if (isCash &&
                                                totalDiscount > 0) ...[
                                              SizedBox(height: 4),
                                              Text(
                                                'Original fare ₱${originalFare.toStringAsFixed(2)} − ₱${totalDiscount.toStringAsFixed(2)} discount',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF78350F),
                                                ),
                                              ),
                                            ],
                                            SizedBox(height: 8),
                                            Text(
                                              isCash
                                                  ? 'Passenger will pay you in cash'
                                                  : 'No need to collect cash from passenger',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: isCash
                                                    ? Color(0xFF78350F)
                                                    : Color(0xFF065F46),
                                              ),
                                            ),
                                            SizedBox(height: 2),
                                            Text(
                                              isCash
                                                  ? 'Babayaran ka ng pasahero ng cash'
                                                  : 'Hindi mo na kailangan singilin ang pasahero',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                                fontStyle: FontStyle.italic,
                                                color: isCash
                                                    ? Color(0xFF92400E)
                                                    : Color(0xFF047857),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),

                                      // Cancel ride button (only for normal bookings before trip starts)
                                      if ((_currentStatus == 'accepted' ||
                                              _currentStatus ==
                                                  'scheduled_accepted' ||
                                              _currentStatus == 'arrived') &&
                                          widget.booking['bookingType'] !=
                                              'qr') ...[
                                        SizedBox(height: 14),
                                        SizedBox(
                                          width: double.infinity,
                                          height: 42,
                                          child: OutlinedButton.icon(
                                            onPressed: _isLoading
                                                ? null
                                                : _showCancelDialog,
                                            icon: Icon(
                                              Icons.cancel_outlined,
                                              size: 18,
                                            ),
                                            label: Text(
                                              'Cancel Ride',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Color(
                                                0xFFEF4444,
                                              ),
                                              side: BorderSide(
                                                color: Color(
                                                  0xFFEF4444,
                                                ).withValues(alpha: 0.5),
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                SizedBox(height: 8),

                                // Collapse button
                                Center(
                                  child: TextButton.icon(
                                    onPressed: _toggleBottomSheet,
                                    icon: Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      color: Color(0xFF94A3B8),
                                    ),
                                    label: Text(
                                      'Collapse',
                                      style: TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      // ── ARRIVAL COUNTDOWN TIMER ──
                      if (_currentStatus == 'arrived')
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 14,
                            ),
                            decoration: BoxDecoration(
                              color: _arrivalCountdownSeconds <= 60
                                  ? const Color(0xFFFFEBEE)
                                  : const Color(0xFFFFF8E1),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _arrivalCountdownSeconds <= 60
                                    ? const Color(0xFFEF9A9A)
                                    : const Color(0xFFFFE082),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.timer,
                                  size: 20,
                                  color: _arrivalCountdownSeconds <= 60
                                      ? const Color(0xFFE53935)
                                      : const Color(0xFFF9A825),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Waiting for passenger  ${_formatCountdown(_arrivalCountdownSeconds)}',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: _arrivalCountdownSeconds <= 60
                                        ? const Color(0xFFC62828)
                                        : const Color(0xFF5D4037),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // ── CANCEL BUTTON — removed from here, now inside expanded fare card ──

                      // ── ACTION BUTTON — always visible ──
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Hint when ARRIVED button is disabled because the
                            // driver isn't at the pickup yet.
                            if ((_currentStatus == 'accepted' ||
                                    _currentStatus == 'scheduled_accepted') &&
                                !_isAtPickup)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF8E1),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0xFFFFE082),
                                      width: 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.location_searching,
                                        size: 18,
                                        color: Color(0xFFF9A825),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _distanceToPickupMeters == null
                                              ? 'Waiting for GPS… get to the pickup to enable Arrived.'
                                              : 'You are ${_formatPickupDistance(_distanceToPickupMeters!)} from pickup. Move within ${_arrivedRadiusMeters.toInt()} m to mark as Arrived.',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF6D4C41),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton(
                                onPressed: _isLoading ? null : _getNextAction(),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _getActionButtonColor(),
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor: Colors.grey[400],
                                  disabledForegroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  elevation: 0,
                                ),
                                child: _isLoading
                                    ? SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          valueColor: AlwaysStoppedAnimation(
                                            Colors.white,
                                          ),
                                        ),
                                      )
                                    : Text(
                                        _getActionButtonText(),
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.5,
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
        ],
      ),
    );
  }

  // ── Driver cancellation ──
  void _showCancelDialog() {
    final reasons = [
      'Passenger is unreachable',
      'Passenger has too many items/luggage',
      'Wrong pickup location',
      'Vehicle issue / breakdown',
      'Emergency situation',
      'Passenger requested cancellation',
      'Long wait time at pickup',
      'Safety concern',
      'Other',
    ];
    String? selectedReason;
    final otherController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.cancel_outlined, color: Color(0xFFE53935), size: 28),
              SizedBox(width: 12),
              Text('Cancel Ride', style: TextStyle(fontSize: 18)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Please select a reason for cancellation:',
                  style: TextStyle(fontSize: 14, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                ...reasons.map(
                  (reason) => RadioListTile<String>(
                    title: Text(reason, style: const TextStyle(fontSize: 14)),
                    value: reason,
                    groupValue: selectedReason,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onChanged: (val) =>
                        setDialogState(() => selectedReason = val),
                  ),
                ),
                if (selectedReason == 'Other') ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: otherController,
                    decoration: InputDecoration(
                      hintText: 'Enter your reason...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    maxLines: 2,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Go Back'),
            ),
            ElevatedButton(
              onPressed: selectedReason == null
                  ? null
                  : () {
                      final finalReason = selectedReason == 'Other'
                          ? (otherController.text.trim().isNotEmpty
                                ? otherController.text.trim()
                                : 'Other')
                          : selectedReason!;
                      Navigator.of(ctx).pop();
                      _cancelBookingByDriver(finalReason);
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE53935),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Cancel Ride'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cancelBookingByDriver(String reason) async {
    setState(() => _isLoading = true);
    try {
      final bookingId = widget.booking['id'] ?? widget.booking['bookingId'];
      if (bookingId == null) return;

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Stop audio recording if active
      await _stopAudioRecording();

      // Update booking in Firestore
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .update({
            'status': 'cancelled',
            'cancelledBy': 'driver',
            'cancellationReason': reason,
            'cancelledAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });

      if (mounted) {
        // Show confirmation and go back to home
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: const Row(
              children: [
                Icon(Icons.check_circle_outline, color: Colors.green, size: 28),
                SizedBox(width: 12),
                Text('Ride Cancelled'),
              ],
            ),
            content: Text('The ride has been cancelled.\n\nReason: $reason'),
            actions: [
              ElevatedButton(
                onPressed: () {
                  Navigator.of(ctx).pop(); // close the dialog
                  // Pop only the navigation screen back to Home. Using
                  // popUntil(isFirst) could pop past HomePage and drop the
                  // driver onto the auth gate (looked like a logout).
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF3B82F6),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to cancel: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Audio recording helpers ──
  Future<void> _autoStartAudioIfEnabled() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      final riderDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(uid)
          .get();
      final audioEnabled = riderDoc.data()?['audioProtectionEnabled'] == true;

      if (audioEnabled) {
        final bookingId = widget.booking['id'] ?? widget.booking['bookingId'];
        if (bookingId == null) return;
        final started = await AudioRecordingService().startRecording(bookingId);
        if (started && mounted) {
          setState(() => _isAudioRecording = true);
        }
      }
    } catch (e) {}
  }

  Future<void> _stopAudioRecording() async {
    if (!_isAudioRecording) return;
    _isAudioRecording = false;

    try {
      await AudioRecordingService().stopRecording();
      final bookingId = widget.booking['id'] ?? widget.booking['bookingId'];
      if (bookingId != null) {
        await AudioRecordingService().markRecordingComplete(bookingId);
      }
    } catch (e) {}
  }

  // ── Driver Safety Hub Modal ──
  static const List<Map<String, dynamic>> _policeStations = [
    {
      'name': 'PS2 La Paz',
      'phone': '9985986244',
      'latitude': 10.710641,
      'longitude': 122.570665,
    },
    {
      'name': 'PS3 Ungka',
      'phone': '9985986246',
      'latitude': 10.726005,
      'longitude': 122.557817,
    },
    {
      'name': 'PS4 Molo',
      'phone': '9985986248',
      'latitude': 10.696918,
      'longitude': 122.544571,
    },
    {
      'name': 'PS5 Mandurriao',
      'phone': '9985986250',
      'latitude': 10.716647,
      'longitude': 122.536539,
    },
    {
      'name': 'PS6 Arevalo',
      'phone': '9985986252',
      'latitude': 10.687625,
      'longitude': 122.516569,
    },
    {
      'name': 'PS7 Tanza',
      'phone': '9479966568',
      'latitude': 10.693496,
      'longitude': 122.557937,
    },
    {
      'name': 'PS8 Bo. Obrero',
      'phone': '9086896098',
      'latitude': 10.696252,
      'longitude': 122.585033,
    },
    {
      'name': 'PS9 MH Del Pilar',
      'phone': '9083228457',
      'latitude': 10.726476,
      'longitude': 122.565097,
    },
    {
      'name': 'PS10 Icare Gaisano',
      'phone': '9689832529',
      'latitude': 10.705459,
      'longitude': 122.565229,
    },
  ];

  List<Map<String, dynamic>> _nearestPoliceStations() {
    final current = _currentRiderPosition;
    final stations = _policeStations.map((station) {
      final distanceMeters = current == null
          ? null
          : geo.Geolocator.distanceBetween(
              current.latitude,
              current.longitude,
              station['latitude'] as double,
              station['longitude'] as double,
            );
      return {...station, 'distanceMeters': distanceMeters};
    }).toList();

    stations.sort((a, b) {
      final aDistance = a['distanceMeters'] as double?;
      final bDistance = b['distanceMeters'] as double?;
      if (aDistance == null && bDistance == null) return 0;
      if (aDistance == null) return 1;
      if (bDistance == null) return -1;
      return aDistance.compareTo(bDistance);
    });

    return stations;
  }

  String _formatPolicePhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 10 && digits.startsWith('9')) {
      return '0$digits';
    }
    return digits.isNotEmpty ? digits : phone;
  }

  void _showDriverSafetyHubModal() {
    bool isTogglingAudio = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.9,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                ),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header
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
                              child: Icon(
                                Icons.close,
                                color: Colors.grey[700],
                                size: 24,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Audio Protection Toggle
                      StreamBuilder<DocumentSnapshot>(
                        stream: FirebaseFirestore.instance
                            .collection('riders')
                            .doc(FirebaseAuth.instance.currentUser?.uid)
                            .snapshots(),
                        builder: (context, snapshot) {
                          final bool audioEnabledInSettings =
                              snapshot.hasData &&
                              snapshot.data!.exists &&
                              (snapshot.data!.data()
                                      as Map<
                                        String,
                                        dynamic
                                      >?)?['audioProtectionEnabled'] ==
                                  true;

                          return Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            child: Container(
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.grey[50],
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.grey[200]!),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    audioEnabledInSettings && _isAudioRecording
                                        ? Icons.mic_rounded
                                        : Icons.mic_off_rounded,
                                    color: audioEnabledInSettings
                                        ? (_isAudioRecording
                                              ? Color(0xFF1E40AF)
                                              : Colors.black87)
                                        : Colors.grey[350],
                                    size: 22,
                                  ),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                              ? (_isAudioRecording
                                                    ? 'Recording in progress'
                                                    : 'Tap to start recording')
                                              : 'Enable in Safety Settings first',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: audioEnabledInSettings
                                                ? (_isAudioRecording
                                                      ? Color(0xFF1E40AF)
                                                      : Colors.grey[500])
                                                : Colors.grey[400],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  isTogglingAudio
                                      ? SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.5,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                  Color(0xFF1E40AF),
                                                ),
                                          ),
                                        )
                                      : CupertinoSwitch(
                                          value:
                                              audioEnabledInSettings &&
                                              _isAudioRecording,
                                          activeTrackColor: Color(0xFF1E40AF),
                                          onChanged: audioEnabledInSettings
                                              ? (value) async {
                                                  setModalState(
                                                    () =>
                                                        isTogglingAudio = true,
                                                  );
                                                  final bookingId =
                                                      widget.booking['id'] ??
                                                      widget
                                                          .booking['bookingId'];
                                                  if (value) {
                                                    if (bookingId != null) {
                                                      final started =
                                                          await AudioRecordingService()
                                                              .startRecording(
                                                                bookingId,
                                                              );
                                                      if (started && mounted) {
                                                        setState(
                                                          () =>
                                                              _isAudioRecording =
                                                                  true,
                                                        );
                                                        setModalState(
                                                          () =>
                                                              isTogglingAudio =
                                                                  false,
                                                        );
                                                      } else {
                                                        setModalState(
                                                          () =>
                                                              isTogglingAudio =
                                                                  false,
                                                        );
                                                      }
                                                    } else {
                                                      setModalState(
                                                        () => isTogglingAudio =
                                                            false,
                                                      );
                                                    }
                                                  } else {
                                                    await _stopAudioRecording();
                                                    if (mounted) {
                                                      setState(() {});
                                                      setModalState(
                                                        () => isTogglingAudio =
                                                            false,
                                                      );
                                                    }
                                                  }
                                                }
                                              : null,
                                        ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),

                      // Nearby police stations
                      Padding(
                        padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
                        child: Container(
                          padding: EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Color(0xFFFDE68A)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.local_police_rounded,
                                    color: Color(0xFFB45309),
                                    size: 21,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Nearby Police Stations',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF78350F),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_currentRiderPosition == null) ...[
                                SizedBox(height: 6),
                                Text(
                                  'Waiting for your current location to sort by distance.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ],
                              SizedBox(height: 10),
                              ..._nearestPoliceStations().take(5).map((
                                station,
                              ) {
                                final distance =
                                    station['distanceMeters'] as double?;
                                final phone = _formatPolicePhone(
                                  station['phone'] as String,
                                );
                                return Padding(
                                  padding: EdgeInsets.only(bottom: 8),
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: Color(0xFFF3F4F6),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                station['name'] as String,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF111827),
                                                ),
                                              ),
                                              SizedBox(height: 2),
                                              Text(
                                                distance == null
                                                    ? phone
                                                    : '$phone • ${_formatPickupDistance(distance)} away',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: Color(0xFF6B7280),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        SizedBox(width: 8),
                                        InkWell(
                                          onTap: () => _callPhoneNumber(phone),
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                          child: Container(
                                            width: 36,
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: Color(0xFF059669),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.call_rounded,
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),

                      // Settings link
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          8,
                          20,
                          MediaQuery.of(context).padding.bottom + 20,
                        ),
                        child: GestureDetector(
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    _buildSafetySettingsPage(),
                              ),
                            );
                          },
                          child: Container(
                            width: double.infinity,
                            padding: EdgeInsets.symmetric(vertical: 14),
                            decoration: BoxDecoration(
                              color: Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.settings_rounded,
                                  size: 18,
                                  color: Color(0xFF64748B),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Safety Settings',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF475569),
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
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSafetySettingsPage() {
    // Lazy import to avoid circular — returns the driver safety settings screen
    return const DriverSafetySettingsScreen();
  }

  // ── Helper: quick action circle button ──
  Widget _buildQuickAction(IconData icon, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 18, color: color),
      ),
    );
  }

  // ── Helper: route row ──
  Widget _buildRouteRow({
    required Color color,
    required IconData icon,
    required double iconSize,
    required String label,
    required String address,
    String? detail,
    String? badge,
    required bool showLine,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Timeline indicator
          Column(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: iconSize, color: color),
              ),
              if (showLine)
                Expanded(child: Container(width: 2, color: Colors.grey[250])),
            ],
          ),
          SizedBox(width: 12),
          // Content
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: showLine ? 16 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF94A3B8),
                          letterSpacing: 1,
                        ),
                      ),
                      if (badge != null) ...[
                        SizedBox(width: 6),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: 3),
                  Text(
                    address,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF334155),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (detail != null && detail.isNotEmpty) ...[
                    SizedBox(height: 4),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 12,
                            color: Color(0xFF64748B),
                          ),
                          SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              detail,
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                                fontStyle: FontStyle.italic,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Helper: navigation option card ──
  Widget _buildNavOption({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 18),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Column(
          children: [
            Icon(icon, size: 28, color: color),
            SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Helper: fare row ──
  Widget _buildFareRow(
    String label,
    String value,
    Color valueColor, {
    bool bold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: valueColor,
          ),
        ),
      ],
    );
  }

  Color _getStatusColor() {
    switch (_currentStatus) {
      case 'accepted':
      case 'scheduled_accepted':
        return Colors.blue;
      case 'picked_up':
        return Colors.orange;
      case 'in_progress':
        return Colors.purple;
      case 'completed':
        return Colors.green;
      default:
        return Colors.grey;
    }
  }

  String _getStatusText() {
    switch (_currentStatus) {
      case 'accepted':
      case 'scheduled_accepted':
        return 'ACCEPTED';
      case 'arrived':
        return 'ARRIVED';
      case 'picked_up':
        return 'PICKED UP';
      case 'in_progress':
        return 'IN PROGRESS';
      case 'completed':
        return 'COMPLETED';
      default:
        return 'UNKNOWN';
    }
  }

  Color _getActionButtonColor() {
    switch (_currentStatus) {
      case 'accepted':
      case 'scheduled_accepted':
        return Colors.green;
      case 'arrived':
        return Colors.orange;
      case 'picked_up':
        return Colors.blue;
      case 'in_progress':
        return Colors.blue;
      default:
        return Colors.grey;
    }
  }

  String _getActionButtonText() {
    // Check if booking has a stop
    final stopsArr2 = widget.booking['stops'];
    final hasStop =
        (widget.booking['stopDestination'] != null &&
            widget.booking['stopDestination'].toString().isNotEmpty) ||
        (stopsArr2 is List && stopsArr2.isNotEmpty);

    switch (_currentStatus) {
      case 'accepted':
      case 'scheduled_accepted':
        return 'ARRIVED';
      case 'arrived':
        return 'START TRIP';
      case 'picked_up':
        // If there's a stop and we haven't finished it yet
        if (hasStop && !_isAtStop) {
          return 'FINISH STOP';
        }
        return 'CONTINUE TO DESTINATION';
      case 'in_progress':
        return 'COMPLETE TRIP';
      default:
        return 'TRIP COMPLETED';
    }
  }

  VoidCallback? _getNextAction() {
    if (_isLoading) return null;

    // Check if booking has a stop
    final stopsArr3 = widget.booking['stops'];
    final hasStop =
        (widget.booking['stopDestination'] != null &&
            widget.booking['stopDestination'].toString().isNotEmpty) ||
        (stopsArr3 is List && stopsArr3.isNotEmpty);

    switch (_currentStatus) {
      case 'accepted':
      case 'scheduled_accepted':
        // Block "ARRIVED" until driver is physically at the pickup location.
        if (!_isAtPickup) return null;
        return () => _confirmArrivedAtPickup();
      case 'arrived':
        return () => _startTripFromArrived();
      case 'picked_up':
        // If there's a stop and we haven't finished it yet
        if (hasStop && !_isAtStop) {
          return () => _finishStop();
        }
        return () => _updateBookingStatus('in_progress');
      case 'in_progress':
        return () => _updateBookingStatus('completed');
      default:
        return null;
    }
  }

  // Update map route based on current state
  Future<void> _updateMapRoute() async {
    if (_currentRiderPosition == null) return;

    final destLat = widget.booking['destinationLatitude'];
    final destLng = widget.booking['destinationLongitude'];
    var stopLat = widget.booking['stopLatitude'];
    var stopLng = widget.booking['stopLongitude'];
    // Fallback: extract from stops array
    if (stopLat == null || stopLng == null) {
      final stopsArray = widget.booking['stops'];
      if (stopsArray is List && stopsArray.isNotEmpty) {
        stopLat = stopsArray[0]['latitude'];
        stopLng = stopsArray[0]['longitude'];
      }
    }
    final hasStop =
        (widget.booking['stopDestination'] != null &&
            widget.booking['stopDestination'].toString().isNotEmpty) ||
        (stopLat != null && stopLng != null);

    // Clear existing polylines
    setState(() {
      _polylines.clear();
    });

    if (hasStop && !_isAtStop) {
      // Route to stop
      await _addRouteLine(
        _currentRiderPosition!.latitude,
        _currentRiderPosition!.longitude,
        stopLat,
        stopLng,
        waypoints: [],
      );

      await _fitMapToMarkers(
        _currentRiderPosition!.latitude,
        _currentRiderPosition!.longitude,
        stopLat,
        stopLng,
      );
    } else {
      // Route to destination (either no stop or stop finished)
      await _addRouteLine(
        _currentRiderPosition!.latitude,
        _currentRiderPosition!.longitude,
        destLat,
        destLng,
        waypoints: [],
      );

      await _fitMapToMarkers(
        _currentRiderPosition!.latitude,
        _currentRiderPosition!.longitude,
        destLat,
        destLng,
      );
    }
  }

  // Handle finishing the stop and updating route to destination
  Future<void> _finishStop() async {
    setState(() {
      _isAtStop = true;
    });

    // Update route to now go to final destination
    await _updateMapRoute();
  }
}

/// Bottom-sheet shown when the driver presses ARRIVED at the pickup.
/// Displays a live, smoothly-updating distance reading and lets them confirm
/// or cancel.
class _ArriveConfirmSheet extends StatefulWidget {
  final double? Function() getDistance;
  final double radiusMeters;
  final String Function(double) formatDistance;
  // ELLIECODE — once the driver has already reached the pickup radius, allow
  // Continue even if their live distance now reads outside the zone (sticky).
  final bool hasReachedRadius;

  const _ArriveConfirmSheet({
    required this.getDistance,
    required this.radiusMeters,
    required this.formatDistance,
    this.hasReachedRadius = false,
  });

  @override
  State<_ArriveConfirmSheet> createState() => _ArriveConfirmSheetState();
}

class _ArriveConfirmSheetState extends State<_ArriveConfirmSheet> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Refresh the distance reading every second so the driver sees a live value.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final distance = widget.getDistance();
    final withinRadius = distance != null && distance <= widget.radiusMeters;
    // Sticky: reaching the radius once keeps Continue enabled.
    final canConfirm = withinRadius || widget.hasReachedRadius;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Icon + title
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.green.withOpacity(0.18),
                            Colors.green.withOpacity(0.08),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.green.withOpacity(0.25),
                          width: 1,
                        ),
                      ),
                      child: const Icon(
                        Icons.location_on_rounded,
                        color: Colors.green,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Confirm arrival at pickup',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Distance card
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: withinRadius
                        ? const Color(0xFFE8F5E9)
                        : const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: withinRadius
                          ? const Color(0xFF81C784)
                          : const Color(0xFFFFB74D),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        withinRadius
                            ? Icons.check_circle_rounded
                            : Icons.warning_amber_rounded,
                        size: 28,
                        color: withinRadius
                            ? const Color(0xFF2E7D32)
                            : const Color(0xFFEF6C00),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Your distance to pickup',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey[700],
                              ),
                            ),
                            const SizedBox(height: 2),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: Text(
                                distance == null
                                    ? '—'
                                    : widget.formatDistance(distance),
                                key: ValueKey(
                                  distance == null
                                      ? 'na'
                                      : (distance / 5).round(),
                                ),
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                  color: withinRadius
                                      ? const Color(0xFF1B5E20)
                                      : const Color(0xFFE65100),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  withinRadius
                      ? 'You\'re at the pickup location. Tap continue to mark this booking as arrived and notify the passenger.'
                      : canConfirm
                          ? 'You already reached the pickup zone. You can mark this booking as arrived and notify the passenger.'
                          : 'You are outside the ${widget.radiusMeters.toInt()} m pickup zone. Move closer to the pickup before marking arrived.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey[700],
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),

                // ⚠️ Anti-abuse warning notice
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFFFD54F),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.gpp_maybe_rounded,
                        size: 20,
                        color: Color(0xFFE65100),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: RichText(
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.grey[850],
                              height: 1.4,
                            ),
                            children: const [
                              TextSpan(
                                text: 'Important: ',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFE65100),
                                ),
                              ),
                              TextSpan(
                                text:
                                    'Only tap Continue when you have actually arrived at the pickup point. Marking arrived from far away misleads the passenger and may result in penalties, low ratings, or account suspension.',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: Colors.grey[400]!),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.grey[800],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: canConfirm
                            ? () => Navigator.of(context).pop(true)
                            : null,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: Colors.grey[400],
                          disabledForegroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: const Text(
                          'Continue',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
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
}
