import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'live_activity_service.dart';
import 'chat_notification_service.dart';

/// Global singleton that tracks active bookings across all screens.
/// Keeps local notifications and iOS Live Activity alive even when
/// the user navigates away from BookingFlowScreen.
class GlobalTripTracker {
  GlobalTripTracker._();
  static final GlobalTripTracker instance = GlobalTripTracker._();

  StreamSubscription<DocumentSnapshot>? _bookingListener;
  StreamSubscription<DocumentSnapshot>? _driverLocationListener;

  String? _activeBookingId;
  String? _currentStatus;
  String? _previousStatus;

  // Booking metadata (set once when tracking starts)
  String _pickupAddress = '';
  String _destinationAddress = '';
  double _pickupLat = 0;
  double _pickupLng = 0;
  double _destLat = 0;
  double _destLng = 0;

  // Driver info (populated when driver accepts)
  String? _driverName;
  String? _vehicleInfo;
  String? _riderId;

  // Driver location for ETA
  double? _driverLat;
  double? _driverLng;

  // Live Activity progress state — used so the car icon glides smoothly
  // with every Firestore driver-location update (instead of only when
  // the directions API recomputes ETA from BookingFlowScreen).
  double? _initialLegDistanceKm;
  String? _progressLegKey; // resets when status leg changes
  String _currentEta = 'Calculating...';

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  /// Whether the tracker is actively monitoring a booking
  bool get isTracking => _activeBookingId != null;

  /// The booking ID currently being tracked
  String? get activeBookingId => _activeBookingId;

  /// Current booking status
  String? get currentStatus => _currentStatus;

  /// Start tracking a booking globally.
  /// Called from BookingFlowScreen when a booking is created.
  void startTracking({
    required String bookingId,
    required String pickupAddress,
    required String destinationAddress,
    required double pickupLat,
    required double pickupLng,
    required double destLat,
    required double destLng,
  }) {
    // Don't restart if already tracking same booking
    if (_activeBookingId == bookingId) return;

    // Stop any previous tracking
    stopTracking(endLiveActivity: false);

    _activeBookingId = bookingId;
    _pickupAddress = pickupAddress;
    _destinationAddress = destinationAddress;
    _pickupLat = pickupLat;
    _pickupLng = pickupLng;
    _destLat = destLat;
    _destLng = destLng;
    _previousStatus = null;
    _currentStatus = 'pending';

    _listenToBooking();

    // Start listening for chat messages from the driver
    ChatNotificationService.instance.startListening(bookingId);
  }

  /// Stop tracking (called when ride completes, cancels, or user logs out)
  void stopTracking({bool endLiveActivity = true}) {
    _bookingListener?.cancel();
    _bookingListener = null;
    _driverLocationListener?.cancel();
    _driverLocationListener = null;

    if (endLiveActivity) {
      LiveActivityService.endRideActivity();
    }

    // Stop chat message listener
    ChatNotificationService.instance.stopListening();

    _activeBookingId = null;
    _currentStatus = null;
    _previousStatus = null;
    _driverName = null;
    _vehicleInfo = null;
    _riderId = null;
    _driverLat = null;
    _driverLng = null;
  }

  /// Update driver info (called from BookingFlowScreen when driver details load)
  void updateDriverInfo({
    required String driverName,
    required String vehicleInfo,
    required String riderId,
  }) {
    _driverName = driverName;
    _vehicleInfo = vehicleInfo;
    _riderId = riderId;
  }

  /// Update driver location from BookingFlowScreen's rider location listener
  void updateDriverLocation(double lat, double lng) {
    _driverLat = lat;
    _driverLng = lng;
  }

  /// Update the latest ETA string (set by BookingFlowScreen's directions
  /// calculation) so subsequent Live Activity pushes from this tracker
  /// keep showing a real ETA instead of "Calculating...".
  void updateEta(String eta) {
    if (eta.isEmpty) return;
    _currentEta = eta;
  }

  /// Listen to booking document for status changes
  void _listenToBooking() {
    if (_activeBookingId == null) return;

    _bookingListener?.cancel();
    _bookingListener = FirebaseFirestore.instance
        .collection('bookings')
        .doc(_activeBookingId)
        .snapshots()
        .listen((snapshot) {
          if (!snapshot.exists) return;
          final data = snapshot.data();
          if (data == null) return;

          final newStatus = (data['status'] as String? ?? 'pending')
              .trim()
              .toLowerCase();
          _currentStatus = newStatus;

          // Detect status change → fire notification
          if (newStatus != _previousStatus && _previousStatus != null) {
            _onStatusChanged(newStatus, data);
            // Reset progress baseline when the leg changes so the car icon
            // restarts at ~0 for the new leg (e.g. arrived → picked_up).
            if (newStatus == 'picked_up' ||
                newStatus == 'in_progress' ||
                newStatus == 'arrived' ||
                newStatus == 'started') {
              _resetProgressLeg();
            }
          }
          _previousStatus = newStatus;

          // Terminal states → stop tracking
          if (LiveActivityService.isTerminalBookingStatus(newStatus)) {
            // Notification already fired above
            // Small delay so notification fires before cleanup
            Future.delayed(const Duration(seconds: 1), () {
              stopTracking();
            });
            return;
          }

          // If driver just assigned, populate driver info and start location listener
          if (data['riderId'] != null && _riderId == null) {
            _fetchDriverAndStartLocationListener(
              data['riderId'] as String,
              data,
            );
          }
        });
  }

  /// Fetch driver details + start listening to driver location
  Future<void> _fetchDriverAndStartLocationListener(
    String riderId,
    Map<String, dynamic> bookingData,
  ) async {
    try {
      final riderDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(riderId)
          .get();

      if (!riderDoc.exists) return;
      if (_activeBookingId == null ||
          LiveActivityService.isTerminalBookingStatus(_currentStatus)) {
        await LiveActivityService.endRideActivity();
        return;
      }
      final rd = riderDoc.data()!;

      final name = rd['fullName'] ?? 'Driver';
      final vehicle = rd['vehicleModel'] ?? rd['vehicleType'] ?? '';
      final plate = rd['plateNumber'] ?? rd['licensePlate'] ?? '';
      final info = '$vehicle • $plate';

      _driverName = name;
      _vehicleInfo = info;
      _riderId = riderId;

      // Start Live Activity if not already active
      if (!LiveActivityService.isActive) {
        LiveActivityService.startRideActivity(
          bookingId: _activeBookingId!,
          pickupAddress: _pickupAddress,
          destinationAddress: _destinationAddress,
          driverName: name,
          vehicleInfo: info,
          status: LiveActivityService.getLiveActivityStatus(
            bookingData['status'] ?? 'accepted',
          ),
          statusText: LiveActivityService.getStatusText(
            bookingData['status'] ?? 'accepted',
          ),
        );
      }

      // Listen to driver location for Live Activity ETA updates
      _startDriverLocationListener(riderId);
    } catch (e) {}
  }

  /// Listen to driver location and update Live Activity
  void _startDriverLocationListener(String riderId) {
    _driverLocationListener?.cancel();
    _driverLocationListener = FirebaseFirestore.instance
        .collection('riders')
        .doc(riderId)
        .snapshots()
        .listen((snapshot) {
          if (!snapshot.exists) return;
          final data = snapshot.data();
          if (data == null || data['location'] == null) return;

          final loc = data['location'] as Map<String, dynamic>;
          final lat = loc['latitude'] as double?;
          final lng = loc['longitude'] as double?;

          if (lat == null || lng == null) return;

          _driverLat = lat;
          _driverLng = lng;

          // Push a Live Activity update on every driver-location change so
          // the car icon glides smoothly toward the target. Progress is
          // computed from straight-line distance to the current leg's
          // target (pickup or destination) so it stays in sync with the
          // driver's actual movement, not just the directions API.
          _pushLiveActivityProgress();
        });
  }

  /// Compute progress for the current leg and push to the Live Activity.
  void _pushLiveActivityProgress() {
    if (!LiveActivityService.isActive) return;
    if (_driverLat == null || _driverLng == null) return;
    if (_driverName == null) return;
    final status = _currentStatus ?? 'accepted';
    if (LiveActivityService.isTerminalBookingStatus(status)) {
      LiveActivityService.endRideActivity();
      return;
    }

    // Determine the current leg target.
    final bool toDestination = status == 'picked_up' || status == 'in_progress';
    final double targetLat = toDestination ? _destLat : _pickupLat;
    final double targetLng = toDestination ? _destLng : _pickupLng;
    if (targetLat == 0 && targetLng == 0) return;

    final remainKm = _haversineKm(
      _driverLat!,
      _driverLng!,
      targetLat,
      targetLng,
    );

    // Reset the leg baseline when the leg (pickup vs destination)
    // changes — progress should restart from ~0 for the next leg.
    final legKey = toDestination ? 'dest' : 'pickup';
    if (_progressLegKey != legKey) {
      _progressLegKey = legKey;
      _initialLegDistanceKm = remainKm;
    }
    _initialLegDistanceKm ??= remainKm;

    double progress = 0.05;
    final initial = _initialLegDistanceKm;
    if (initial != null && initial > 0.01) {
      progress = (1 - (remainKm / initial)).clamp(0.05, 0.97);
    }
    // If the driver has moved further than baseline (took a long
    // detour), bump the baseline so progress doesn't go negative.
    if (initial != null && remainKm > initial) {
      _initialLegDistanceKm = remainKm;
      progress = 0.05;
    }

    LiveActivityService.updateRideActivity(
      status: LiveActivityService.getLiveActivityStatus(status),
      statusText: LiveActivityService.getStatusText(status),
      driverName: _driverName!,
      vehicleInfo: _vehicleInfo ?? '',
      eta: _currentEta,
      progress: progress,
    );
  }

  /// Haversine great-circle distance in kilometers.
  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const earthKm = 6371.0;
    final dLat = _deg2rad(lat2 - lat1);
    final dLng = _deg2rad(lng2 - lng1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_deg2rad(lat1)) *
            math.cos(_deg2rad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthKm * c;
  }

  double _deg2rad(double d) => d * math.pi / 180.0;

  void _resetProgressLeg() {
    _initialLegDistanceKm = null;
    _progressLegKey = null;
  }

  /// Handle booking status transition → fire local notification + update Live Activity
  void _onStatusChanged(String newStatus, Map<String, dynamic> bookingData) {
    _showStatusNotification(newStatus, bookingData);

    // NOTE: Do NOT call updateRideActivity here without progress/eta.
    // BookingFlowScreen handles Live Activity updates with proper values.
    // Calling it here resets progress to 0.0 and eta to "Calculating...".

    // Referrer reward: Cloud Function `creditReferrerOnRideComplete` handles
    // crediting automatically via Firestore trigger when booking status → completed.
    // No client-side action needed.
    if (newStatus == 'completed') {}
  }

  /// Show a local notification for the status change
  Future<void> _showStatusNotification(
    String status,
    Map<String, dynamic> bookingData,
  ) async {
    String title;
    String body;
    final driver =
        _driverName ?? bookingData['riderName'] as String? ?? 'Your driver';

    switch (status) {
      case 'accepted':
      case 'scheduled_accepted':
        title = '🚗 Driver Found!';
        body =
            '$driver has accepted your ride and is on the way to pick you up.';
        break;
      case 'arrived':
        title = '📍 Driver Has Arrived!';
        body = '$driver is waiting at your pickup location.';
        break;
      case 'started':
        title = '📍 Driver Is On The Way!';
        body = '$driver is heading to your pickup location.';
        break;
      case 'picked_up':
      case 'in_progress':
        title = '🚀 Ride Started!';
        body = 'You\'re on your way to $_destinationAddress. Enjoy your ride!';
        break;
      case 'completed':
        title = '✅ Ride Completed!';
        body =
            'You\'ve arrived at $_destinationAddress. Please check your things before leaving the vehicle. Thank you for riding with Xicar!';
        break;
      case 'cancelled':
        title = '❌ Ride Cancelled';
        body = 'Your ride has been cancelled.';
        break;
      default:
        return;
    }

    const androidDetails = AndroidNotificationDetails(
      'ride_status',
      'Ride Status Updates',
      channelDescription: 'Real-time updates about your ride status',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      playSound: true,
      enableVibration: true,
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

    await _notifications.show(
      status.hashCode,
      title,
      body,
      details,
      payload: 'ride:$_activeBookingId',
    );
  }

  /// Check Firestore for any in-progress booking on app launch
  /// and resume tracking automatically.
  Future<void> resumeIfActiveBooking() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    if (_activeBookingId != null) return; // Already tracking

    try {
      // Query for active bookings belonging to this user
      final activeStatuses = [
        'pending',
        'accepted',
        'scheduled_accepted',
        'started',
        'arrived',
        'picked_up',
        'in_progress',
      ];

      final query = await FirebaseFirestore.instance
          .collection('bookings')
          .where('userId', isEqualTo: user.uid)
          .where('status', whereIn: activeStatuses)
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get();

      if (query.docs.isEmpty) {
        await LiveActivityService.endRideActivity();
        return;
      }

      final doc = query.docs.first;
      final data = doc.data();

      startTracking(
        bookingId: doc.id,
        pickupAddress: data['pickupLocation'] as String? ?? '',
        destinationAddress: data['destination'] as String? ?? '',
        pickupLat: (data['pickupLatitude'] as num?)?.toDouble() ?? 0,
        pickupLng: (data['pickupLongitude'] as num?)?.toDouble() ?? 0,
        destLat: (data['destinationLatitude'] as num?)?.toDouble() ?? 0,
        destLng: (data['destinationLongitude'] as num?)?.toDouble() ?? 0,
      );

      // Skip the initial status notification (don't re-notify on app resume)
      _previousStatus = _currentStatus;
    } catch (e) {}
  }
}
