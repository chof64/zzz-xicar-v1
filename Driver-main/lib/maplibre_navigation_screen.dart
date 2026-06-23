import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:http/http.dart' as http;
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Free in-app turn-by-turn navigation.
///
/// Stack:
///   - Map display: MapLibre + OpenFreeMap tiles
///   - Routing: self-hosted OSRM at osm-api.xicar.net
///   - Voice: flutter_tts
class MapLibreNavigationScreen extends StatefulWidget {
  final double destLat;
  final double destLng;
  final String destLabel;
  final bool simulateMovement;

  /// Full booking document — used to pick pickup vs destination routing target.
  /// Trip actions (arrived / start / complete) stay on the main trip screen.
  final Map<String, dynamic>? booking;

  const MapLibreNavigationScreen({
    super.key,
    required this.destLat,
    required this.destLng,
    this.destLabel = 'Destination',
    this.booking,
    this.simulateMovement = const bool.fromEnvironment(
      'XICAR_SIM_NAV',
      defaultValue: false,
    ),
  });

  @override
  State<MapLibreNavigationScreen> createState() =>
      _MapLibreNavigationScreenState();
}

class _MapLibreNavigationScreenState extends State<MapLibreNavigationScreen>
    with SingleTickerProviderStateMixin {
  static const String _styleUrl =
      'https://tiles.openfreemap.org/styles/liberty';
  static const String _osmApiBase = 'https://osm-api.xicar.net';

  MapLibreMapController? _map;
  bool _styleReady = false;
  bool _routeLoaded = false;

  final PolylinePoints _polyline = PolylinePoints();

  geo.Position? _pos;
  StreamSubscription<geo.Position>? _posSub;

  // While navigation owns the GPS stream the background location service pauses
  // its own writes, so the nav screen must push the driver's live position to
  // Firestore itself — otherwise the passenger app sees a frozen driver.
  DateTime? _lastFirestoreLocationWrite;
  bool _firestoreLocationWriteInFlight = false;

  List<LatLng> _routePoints = [];
  Line? _routeLine;
  final List<Circle> _offRoadDotCircles = [];
  double _offRoadGapMeters = 0;
  static const double _offRoadConnectorThresholdMeters = 12;
  DateTime? _lastRouteTrimUpdate;
  bool _routeTrimInFlight = false;
  int _lastNearestRouteIndex = 0;

  double _lastBearing = 0;
  geo.Position? _lastPosForBearing;
  Symbol? _driverSymbol;
  Circle? _driverPulseCircle;
  bool _arrowReady = false;
  bool _driverSymbolUpdateInFlight = false;
  bool _pendingDriverSymbolUpdate = false;
  Timer? _driverSymbolHealthTimer;
  late final AnimationController _pulseController;
  DateTime? _lastPulseUpdate;
  bool _pulseUpdateInFlight = false;

  Timer? _simulationTimer;
  bool _simulationStarted = false;
  bool _manualSimulationEnabled = false;
  int _simSegmentIndex = 0;
  double _simSegmentT = 0.0;
  static const double _simSpeedMps = 9.5; // ~34 km/h test speed
  DateTime? _lastGyroDebugLogAt;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  StreamSubscription<CompassEvent>? _compassSub;
  DateTime? _lastGyroSampleAt;
  double _gyroIntegratedHeading = 0;
  bool _gyroHeadingReady = false;
  double? _compassHeading;
  bool _compassReady = false;
  static const double _gyroToDeg = 57.29577951308232;

  List<Map<String, dynamic>> _steps = [];
  int _stepIndex = 0;
  double _distToNext = 0;
  double _remainingMeters = 0;
  int _remainingEta = 0;
  bool _arrived = false;
  String? _navIssue;

  // Trip phase (when launched with a booking). The current navigation target
  // (_targetLat/_targetLng) switches from pickup → destination across phases.
  String _tripStatus = 'accepted';
  double _targetLat = 0;
  double _targetLng = 0;
  String _targetLabel = 'Destination';
  bool _mapStartupComplete = false;
  bool _bookingListenerStarted = false;
  bool _pulseListenerAttached = false;
  bool _pendingRouteReload = false;
  bool _following = true;
  bool _navEngaged = false;

  FlutterTts? _tts;
  bool _voiceOn = true;
  int _spokenApproach = -1;
  int _spokenImminent = -1;
  bool _spokenArrival = false;

  bool _rerouting = false;
  DateTime? _lastReroute;
  int _offRouteTicks = 0;

  /// Live booking from Firestore (kept in sync with the main trip screen).
  Map<String, dynamic>? _liveBooking;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _bookingSub;
  Timer? _routeReloadDebounce;

  bool _locationInitStarted = false;
  bool _intentionalLocationStop = false;
  int _locationStreamRestartAttempts = 0;
  DateTime? _lastGpsTickAt;
  static const String _navActivePrefsKey = 'maplibre_navigation_active';
  static const int _maxLocationStreamRestarts = 6;
  bool _loadRouteInFlight = false;
  int _routeLoadGeneration = 0;
  final int _mapInstanceId = DateTime.now().millisecondsSinceEpoch;

  Symbol? _pickupFlagSymbol;
  Symbol? _destinationFlagSymbol;
  bool _flagImagesReady = false;
  bool _registerMapImagesInFlight = false;

  DateTime? _lastCameraFollow;

  /// True once the screen is torn down — guards async map callbacks so they
  /// never touch the native MapLibre view after it's been destroyed.
  bool _disposed = false;

  /// Route to pickup until the driver taps **Start Trip** on the main screen.
  /// `arrived` = waiting at pickup (still pickup leg, not drop-off yet).
  static const Set<String> _destinationLegStatuses = {
    'picked_up',
    'in_progress',
  };

  bool get _headingToPickup =>
      !_destinationLegStatuses.contains(_tripStatus);

  Map<String, dynamic>? get _bookingData => _liveBooking ?? widget.booking;

  double? _toD(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  LatLng? _coordsFromBooking(
    Map<String, dynamic> b, {
    required String latKey,
    required String lngKey,
    required String locationKey,
  }) {
    var lat = _toD(b[latKey]);
    var lng = _toD(b[lngKey]);
    if ((lat == null || lng == null || (lat == 0 && lng == 0)) &&
        b[locationKey] is Map) {
      final loc = Map<String, dynamic>.from(b[locationKey] as Map);
      lat ??= _toD(loc['latitude'] ?? loc['lat']);
      lng ??= _toD(loc['longitude'] ?? loc['lng'] ?? loc['lon']);
    }
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
    return LatLng(lat, lng);
  }

  /// Pick routing target from booking phase; fall back to launch-time target.
  void _recomputeTarget() {
    final b = _bookingData;
    if (b != null && _headingToPickup) {
      final pickup = _coordsFromBooking(
        b,
        latKey: 'pickupLatitude',
        lngKey: 'pickupLongitude',
        locationKey: 'pickupLocation',
      );
      if (pickup != null) {
        _targetLat = pickup.latitude;
        _targetLng = pickup.longitude;
        _targetLabel = 'the pickup location';
        return;
      }
      _targetLat = widget.destLat;
      _targetLng = widget.destLng;
      _targetLabel = widget.destLabel;
      return;
    }
    if (b != null && !_headingToPickup) {
      final dest = _coordsFromBooking(
        b,
        latKey: 'destinationLatitude',
        lngKey: 'destinationLongitude',
        locationKey: 'destination',
      );
      if (dest != null) {
        _targetLat = dest.latitude;
        _targetLng = dest.longitude;
        _targetLabel = 'your destination';
        return;
      }
    }
    _targetLat = widget.destLat;
    _targetLng = widget.destLng;
    _targetLabel = widget.destLabel;
  }

  void _seedLiveBooking() {
    if (widget.booking == null) return;
    _liveBooking = Map<String, dynamic>.from(widget.booking!);
  }

  void _startBookingListener() {
    if (_bookingListenerStarted || _disposed) return;
    final id =
        widget.booking?['id'] ?? widget.booking?['bookingId'];
    if (id == null) return;

    _bookingListenerStarted = true;
    _bookingSub?.cancel();
    _bookingSub = FirebaseFirestore.instance
        .collection('bookings')
        .doc(id.toString())
        .snapshots()
        .listen(
      (snapshot) {
        if (_disposed || !snapshot.exists) return;
        final data = snapshot.data();
        if (data == null) return;
        _applyBookingSnapshot(data);
      },
      onError: (Object e) {
        debugPrint('[MapLibreNav] booking listener error: $e');
      },
    );
  }

  void _applyBookingSnapshot(Map<String, dynamic> data) {
    if (_disposed) return;

    final merged = Map<String, dynamic>.from(_bookingData ?? {});
    merged.addAll(data);
    final id = widget.booking?['id'] ?? widget.booking?['bookingId'];
    if (id != null) merged['id'] = id;

    final newStatus = (data['status'] ?? 'accepted').toString();
    final oldStatus = _tripStatus;
    final oldHeadingToPickup = _headingToPickup;
    final oldTargetLat = _targetLat;
    final oldTargetLng = _targetLng;

    _liveBooking = merged;
    _tripStatus = newStatus;
    _recomputeTarget();

    // First Firestore event often races map init right after accept — only merge.
    if (!_mapStartupComplete) {
      return;
    }

    final targetMoved =
        (_targetLat - oldTargetLat).abs() > 0.00001 ||
        (_targetLng - oldTargetLng).abs() > 0.00001;
    final phaseChanged = oldHeadingToPickup != _headingToPickup;
    final statusChanged = newStatus != oldStatus;

    if (!phaseChanged && !targetMoved && !statusChanged) {
      return;
    }

    debugPrint(
      '[MapLibreNav] Booking sync: status=$newStatus '
      'headingToPickup=$_headingToPickup target=$_targetLat,$_targetLng',
    );

    if (mounted) setState(() {});
    if (phaseChanged || targetMoved) {
      if (phaseChanged) {
        unawaited(_drawEndpointMarkers());
      }
      _scheduleRouteReload();
    } else if (statusChanged && mounted) {
      unawaited(_drawEndpointMarkers());
    }
  }

  /// Avoid reload spam while a load is already running (common on destination leg).
  bool get _shouldSkipOffRouteReroute =>
      _loadRouteInFlight ||
      _hasOffRoadTargetGap ||
      (_trueTargetCoords != null &&
          _pos != null &&
          geo.Geolocator.distanceBetween(
                _pos!.latitude,
                _pos!.longitude,
                _trueTargetCoords!.latitude,
                _trueTargetCoords!.longitude,
              ) <
              150);

  void _scheduleRouteReload() {
    if (!_mapStartupComplete || _loadRouteInFlight) {
      if (_loadRouteInFlight) _pendingRouteReload = true;
      return;
    }
    _routeReloadDebounce?.cancel();
    _routeReloadDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!_disposed && mounted && _mapStartupComplete) {
        unawaited(_resetAndReloadRoute());
      }
    });
  }

  Future<void> _waitForRouteIdle() async {
    var spins = 0;
    while (_loadRouteInFlight && !_disposed && spins < 60) {
      await Future.delayed(const Duration(milliseconds: 80));
      spins++;
    }
  }

  Future<void> _resetAndReloadRoute() async {
    if (_disposed || !_mapStartupComplete) return;
    await _waitForRouteIdle();
    if (_disposed) return;
    _routeLoadGeneration++;
    _routeLoaded = false;
    _arrived = false;
    _spokenArrival = false;
    _spokenApproach = -1;
    _spokenImminent = -1;
    _offRouteTicks = 0;
    _steps = [];
    _routePoints = [];
    _stepIndex = 0;
    _lastNearestRouteIndex = 0;
    _remainingMeters = 0;
    _remainingEta = 0;
    _offRoadGapMeters = 0;

    await _clearRouteOverlay();
    if (!_disposed && _styleReady && _pos != null) {
      await _loadRoute(initial: true);
    }
  }

  void _startPulseAnimation() {
    if (_pulseListenerAttached || _disposed) return;
    _pulseController.addListener(_updatePulseCircle);
    if (!_pulseController.isAnimating) {
      _pulseController.repeat();
    }
    _pulseListenerAttached = true;
  }

  void _startGyroHeadingFusion() {
    _gyroSub?.cancel();
    _lastGyroSampleAt = null;
    _gyroSub = gyroscopeEventStream().listen((event) {
      if (_disposed) return;
      final now = DateTime.now();
      if (_lastGyroSampleAt == null) {
        _lastGyroSampleAt = now;
        return;
      }
      final dt =
          now.difference(_lastGyroSampleAt!).inMicroseconds / 1000000.0;
      _lastGyroSampleAt = now;
      if (dt <= 0 || dt > 0.35) return;

      // z is rad/s around device-normal axis. Invert for map clockwise.
      final deltaDeg = -event.z * dt * _gyroToDeg;
      _gyroIntegratedHeading = _normalizeHeading(_gyroIntegratedHeading + deltaDeg);
      _gyroHeadingReady = true;
    });
  }

  void _startCompassFusion() {
    _compassSub?.cancel();
    _compassSub = FlutterCompass.events?.listen((event) {
      if (_disposed) return;
      final heading = event.heading;
      if (heading == null || !heading.isFinite) return;
      _compassHeading = _normalizeHeading(heading);
      _compassReady = true;
    });
  }

  double _normalizeHeading(double value) {
    final normalized = value % 360;
    return normalized < 0 ? normalized + 360 : normalized;
  }

  double _shortestAngularDelta(double from, double to) {
    return (to - from + 540) % 360 - 180;
  }

  double _blendHeading(double from, double to, double alpha) {
    return _normalizeHeading(from + _shortestAngularDelta(from, to) * alpha);
  }

  void _updateFusedHeadingFromPosition(geo.Position position) {
    final heading = position.heading;
    final speed = position.speed.isFinite ? position.speed : 0.0;
    final gpsHeadingValid = heading.isFinite && heading >= 0 && speed > 2.0;

    if (gpsHeadingValid) {
      final target = _normalizeHeading(heading);
      if (!_gyroHeadingReady) {
        _gyroIntegratedHeading = target;
        _gyroHeadingReady = true;
      } else {
        _gyroIntegratedHeading = _blendHeading(_gyroIntegratedHeading, target, 0.32);
      }
      _lastBearing = _blendHeading(_lastBearing, _gyroIntegratedHeading, 0.28);
      return;
    }

    // At low speed, compass should dominate (with gyro as anti-jitter helper).
    if (_compassReady && _compassHeading != null) {
      _lastBearing = _blendHeading(_lastBearing, _compassHeading!, 0.30);
      if (_gyroHeadingReady) {
        _lastBearing = _blendHeading(_lastBearing, _gyroIntegratedHeading, 0.12);
      }
      return;
    }

    if (_gyroHeadingReady) {
      _lastBearing = _blendHeading(_lastBearing, _gyroIntegratedHeading, 0.22);
    }
  }

  void _maybeLogGyroStatus(geo.Position position) {
    final now = DateTime.now();
    if (_lastGyroDebugLogAt != null &&
        now.difference(_lastGyroDebugLogAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastGyroDebugLogAt = now;
    final gpsHeading = position.heading.isFinite ? position.heading : -1;
    final speedKph = (position.speed.isFinite ? position.speed : 0.0) * 3.6;
    debugPrint(
      '[MapLibreNav][GYRO] gps=${gpsHeading.toStringAsFixed(1)} '
      'compass=${(_compassHeading ?? -1).toStringAsFixed(1)} '
      'gyro=${_gyroIntegratedHeading.toStringAsFixed(1)} '
      'fused=${_lastBearing.toStringAsFixed(1)} '
      'speed=${speedKph.toStringAsFixed(1)}km/h '
      'gyroReady=$_gyroHeadingReady compassReady=$_compassReady',
    );
  }

  void _stopPulseAnimation() {
    if (!_pulseListenerAttached) return;
    _pulseController.removeListener(_updatePulseCircle);
    _pulseController.stop();
    _pulseListenerAttached = false;
  }

  Future<void> _clearRouteOverlay() async {
    if (_disposed || _map == null) return;
    try {
      if (_routeLine != null) {
        await _map!.removeLine(_routeLine!);
        _routeLine = null;
      }
      await _clearOffRoadDots();
      await _clearEndpointMarkers();
    } catch (e) {
      debugPrint('[MapLibreNav] clearRouteOverlay failed: $e');
      _routeLine = null;
      _pickupFlagSymbol = null;
      _destinationFlagSymbol = null;
    }
  }

  Future<void> _clearEndpointMarkers() async {
    if (_map == null) return;
    try {
      if (_pickupFlagSymbol != null) {
        await _map!.removeSymbol(_pickupFlagSymbol!);
        _pickupFlagSymbol = null;
      }
      if (_destinationFlagSymbol != null) {
        await _map!.removeSymbol(_destinationFlagSymbol!);
        _destinationFlagSymbol = null;
      }
    } catch (e) {
      debugPrint('[MapLibreNav] clearEndpointMarkers failed: $e');
      _pickupFlagSymbol = null;
      _destinationFlagSymbol = null;
    }
  }

  LatLng? get _pickupCoords {
    final b = _bookingData;
    if (b == null) return null;
    return _coordsFromBooking(
      b,
      latKey: 'pickupLatitude',
      lngKey: 'pickupLongitude',
      locationKey: 'pickupLocation',
    );
  }

  LatLng? get _destinationCoords {
    final b = _bookingData;
    if (b == null) return null;
    return _coordsFromBooking(
      b,
      latKey: 'destinationLatitude',
      lngKey: 'destinationLongitude',
      locationKey: 'destination',
    );
  }

  /// Pin location for the active leg (may be off the road network).
  LatLng? get _trueTargetCoords {
    if (_headingToPickup) {
      return _pickupCoords ?? LatLng(_targetLat, _targetLng);
    }
    return _destinationCoords ?? LatLng(_targetLat, _targetLng);
  }

  bool get _hasOffRoadTargetGap => _offRoadGapMeters > _offRoadConnectorThresholdMeters;

  void _computeOffRoadGap(List<LatLng> routePts) {
    _offRoadGapMeters = 0;
    final pin = _trueTargetCoords;
    if (pin == null || routePts.isEmpty) return;
    final roadEnd = routePts.last;
    _offRoadGapMeters = geo.Geolocator.distanceBetween(
      roadEnd.latitude,
      roadEnd.longitude,
      pin.latitude,
      pin.longitude,
    );
  }

  @override
  void initState() {
    super.initState();
    debugPrint('[MapLibreNav] session=$_mapInstanceId created');
    _targetLat = widget.destLat;
    _targetLng = widget.destLng;
    _targetLabel = widget.destLabel;
    _seedLiveBooking();
    _tripStatus = (_bookingData?['status'] ?? 'accepted').toString();
    _recomputeTarget();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _initTts();
    _startGyroHeadingFusion();
    _startCompassFusion();
    unawaited(_setNavigationActive(true));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && mounted) {
        Future<void>.delayed(const Duration(milliseconds: 250), () {
          if (!_disposed && mounted) {
            unawaited(_initLocation());
          }
        });
      }
    });
  }

  Future<void> _setNavigationActive(bool active) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_navActivePrefsKey, active);
    } catch (_) {}
  }

  geo.LocationSettings _navigationLocationSettings() {
    if (Platform.isIOS) {
      return geo.AppleSettings(
        accuracy: geo.LocationAccuracy.bestForNavigation,
        activityType: geo.ActivityType.automotiveNavigation,
        distanceFilter: 4,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    }
    return const geo.LocationSettings(
      accuracy: geo.LocationAccuracy.bestForNavigation,
      distanceFilter: 4,
    );
  }

  bool _isBenignLocationStreamError(Object error) {
    if (error is TimeoutException) return true;
    if (error is PlatformException) {
      final code = error.code.toLowerCase();
      if (code.contains('cancel') || code.contains('denied')) return true;
      // kCLErrorDomain 0/1 are often transient on iOS (unknown / denied).
      if (code.contains('location_unknown') || code == '1') return true;
    }
    final text = error.toString().toLowerCase();
    return text.contains('cancel') ||
        text.contains('kclerrordomain error 0') ||
        text.contains('kclerrordomain error 1');
  }

  Future<void> _teardownMapAnnotations(MapLibreMapController map) async {
    try {
      if (_driverSymbol != null) {
        await map.removeSymbol(_driverSymbol!);
      }
      if (_driverPulseCircle != null) {
        await map.removeCircle(_driverPulseCircle!);
      }
      if (_routeLine != null) {
        await map.removeLine(_routeLine!);
      }
      for (final dot in List<Circle>.from(_offRoadDotCircles)) {
        await map.removeCircle(dot);
      }
      _offRoadDotCircles.clear();
      if (_pickupFlagSymbol != null) {
        await map.removeSymbol(_pickupFlagSymbol!);
      }
      if (_destinationFlagSymbol != null) {
        await map.removeSymbol(_destinationFlagSymbol!);
      }
    } catch (e) {
      debugPrint('[MapLibreNav] teardown annotations: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _intentionalLocationStop = true;
    unawaited(_setNavigationActive(false));
    _styleReady = false;
    _routeLoadGeneration++;
    _routeReloadDebounce?.cancel();
    _bookingSub?.cancel();
    _driverSymbolHealthTimer?.cancel();
    _simulationTimer?.cancel();
    _gyroSub?.cancel();
    _compassSub?.cancel();
    _gyroSub = null;
    _compassSub = null;
    _posSub?.cancel();
    _posSub = null;
    _stopPulseAnimation();
    _pulseController.dispose();
    _tts?.stop();
    final map = _map;
    _map = null;
    _driverSymbol = null;
    _driverPulseCircle = null;
    _routeLine = null;
    _offRoadDotCircles.clear();
    _offRoadGapMeters = 0;
    _pickupFlagSymbol = null;
    _destinationFlagSymbol = null;
    _arrowReady = false;
    _flagImagesReady = false;
    if (map != null) {
      unawaited(_teardownMapAnnotations(map));
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(MapLibreNavigationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newStatus = (widget.booking?['status'] ?? 'accepted').toString();
    if (newStatus == _tripStatus) return;
    _tripStatus = newStatus;
    if (widget.booking != null) {
      _liveBooking = Map<String, dynamic>.from(widget.booking!);
    }
    _recomputeTarget();
    _scheduleRouteReload();
  }

  Future<void> _initTts() async {
    try {
      final t = FlutterTts();
      await t.setLanguage('en-US');
      await t.setSpeechRate(0.5);
      await t.setVolume(1.0);
      await t.setPitch(1.0);
      try {
        await t.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
          IosTextToSpeechAudioCategoryOptions.duckOthers,
          IosTextToSpeechAudioCategoryOptions.mixWithOthers,
        ]);
      } catch (_) {}
      _tts = t;
    } catch (_) {}
  }

  Future<void> _speak(String text) async {
    if (!_voiceOn || _tts == null || text.trim().isEmpty) return;
    try {
      await _tts!.stop();
      await _tts!.speak(text);
    } catch (_) {}
  }

  Future<void> _initLocation() async {
    if (_locationInitStarted || _disposed) return;
    _locationInitStarted = true;
    try {
      debugPrint('[MapLibreNav] Initializing location for navigation');
      geo.LocationPermission perm = await geo.Geolocator.checkPermission();
      if (perm == geo.LocationPermission.denied) {
        perm = await geo.Geolocator.requestPermission();
      }
      if (perm == geo.LocationPermission.denied ||
          perm == geo.LocationPermission.deniedForever) {
        _setNavIssue('Location permission denied');
        debugPrint('[MapLibreNav] Navigation not starting: permission=$perm');
        return;
      }

      // Bootstrap from cache only — calling getCurrentPosition() before the
      // stream is a known iOS issue that can kill getPositionStream updates.
      _pos = await geo.Geolocator.getLastKnownPosition();
      if (_pos != null) {
        debugPrint(
          '[MapLibreNav] GPS bootstrap (last known): '
          '${_pos!.latitude},${_pos!.longitude}',
        );
        _onTick(_pos!);
      }

      _startPositionStream();
    } catch (e, st) {
      _setNavIssue('Could not get current location');
      debugPrint('[MapLibreNav] Navigation not starting: $e\n$st');
    }
  }

  void _startPositionStream() {
    if (_disposed || _intentionalLocationStop || _shouldSimulateMovement) {
      return;
    }
    _posSub?.cancel();
    _posSub = geo.Geolocator.getPositionStream(
      locationSettings: _navigationLocationSettings(),
    ).listen(
      _onTick,
      onError: (Object e, StackTrace st) {
        debugPrint('[MapLibreNav] Location stream error: $e\n$st');
        if (_intentionalLocationStop || _disposed) return;
        if (_isBenignLocationStreamError(e)) {
          unawaited(_restartPositionStream());
          return;
        }
        final recent =
            _lastGpsTickAt != null &&
            DateTime.now().difference(_lastGpsTickAt!) <
                const Duration(seconds: 20);
        if (!recent) {
          unawaited(_restartPositionStream());
        }
      },
      onDone: () {
        debugPrint('[MapLibreNav] Location stream closed');
        if (!_intentionalLocationStop && !_disposed) {
          unawaited(_restartPositionStream());
        }
      },
      cancelOnError: false,
    );
    debugPrint('[MapLibreNav] Location stream started');
  }

  Future<void> _restartPositionStream() async {
    if (_intentionalLocationStop || _disposed || _shouldSimulateMovement) {
      return;
    }
    _locationStreamRestartAttempts++;
    final delayMs = (250 * _locationStreamRestartAttempts).clamp(250, 2000);
    await Future<void>.delayed(Duration(milliseconds: delayMs));
    if (_intentionalLocationStop || _disposed) return;

    final recent =
        _lastGpsTickAt != null &&
        DateTime.now().difference(_lastGpsTickAt!) <
            const Duration(seconds: 25);
    if (recent) {
      if (_navIssue != null && mounted) {
        setState(() => _navIssue = null);
      }
      return;
    }

    if (_locationStreamRestartAttempts > _maxLocationStreamRestarts) {
      _setNavIssue('GPS signal weak — check location settings');
      return;
    }

    _startPositionStream();
  }

  void _onMapCreated(MapLibreMapController controller) {
    if (_disposed) return;
    final previousMap = _map;
    _map = controller;
    if (previousMap != null && previousMap != controller) {
      _invalidateMapAnnotations();
    }
    debugPrint('[MapLibreNav] MapLibre controller created');
  }

  void _invalidateMapAnnotations() {
    _driverSymbol = null;
    _driverPulseCircle = null;
    _routeLine = null;
    _pickupFlagSymbol = null;
    _destinationFlagSymbol = null;
    _arrowReady = false;
    _flagImagesReady = false;
    _registerMapImagesInFlight = false;
    _styleReady = false;
    _mapStartupComplete = false;
  }

  Future<void> _onStyleLoaded() async {
    if (_disposed || _styleReady) return;
    _styleReady = true;
    debugPrint('[MapLibreNav] MapLibre style loaded');
    try {
      await _registerMapImages();
      if (_disposed) return;
      if (_pos != null) {
        await _updateDriverSymbol();
        if (_disposed) return;
        _startPulseAnimation();
        await _updatePulseCircle();
      }
      if (_disposed) return;
      _maybeLoadRoute();
      if (_disposed) return;
      if (_pos != null) {
        await _followCamera(force: true);
      }
    } catch (e, st) {
      debugPrint('[MapLibreNav] onStyleLoaded failed: $e\n$st');
    } finally {
      if (!_disposed) {
        _mapStartupComplete = true;
        _startDriverSymbolHealthCheck();
        _startBookingListener();
        if (_pendingRouteReload) {
          _pendingRouteReload = false;
          _scheduleRouteReload();
        }
        _maybeLoadRoute();
      }
    }
  }

  bool get _shouldSimulateMovement {
    // Auto-move only runs when explicitly requested (XICAR_SIM_NAV / param).
    // No longer auto-triggers on a mocked emulator location.
    return widget.simulateMovement || _manualSimulationEnabled;
  }

  static const double _driverArrowIconSize = 1.14;

  Future<Uint8List> _buildArrowImage() async {
    const s = 148.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final center = Offset(s / 2, s / 2);

    canvas.drawCircle(center, s * 0.42, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      s * 0.42,
      Paint()
        ..color = const Color(0xFF1E66E0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );

    final arrow = Path()
      ..moveTo(s * 0.50, s * 0.20)
      ..lineTo(s * 0.73, s * 0.77)
      ..lineTo(s * 0.50, s * 0.64)
      ..lineTo(s * 0.27, s * 0.77)
      ..close();
    canvas.drawPath(arrow, Paint()..color = const Color(0xFF1E66E0));

    final image = await recorder.endRecording().toImage(s.toInt(), s.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  static const double _flagIconSize = 1.42;

  Future<Uint8List> _buildFlagImage({
    required Color flagColor,
    required Color poleColor,
  }) async {
    const w = 144.0;
    const h = 184.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final pinPath = Path()
      ..moveTo(w * 0.5, h * 0.06)
      ..cubicTo(w * 0.80, h * 0.06, w * 0.90, h * 0.30, w * 0.90, h * 0.43)
      ..cubicTo(w * 0.90, h * 0.68, w * 0.70, h * 0.86, w * 0.5, h * 0.98)
      ..cubicTo(w * 0.30, h * 0.86, w * 0.10, h * 0.68, w * 0.10, h * 0.43)
      ..cubicTo(w * 0.10, h * 0.30, w * 0.20, h * 0.06, w * 0.50, h * 0.06)
      ..close();
    canvas.drawPath(pinPath, Paint()..color = flagColor);
    canvas.drawPath(
      pinPath,
      Paint()
        ..color = poleColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );

    canvas.drawCircle(
      Offset(w * 0.5, h * 0.40),
      20,
      Paint()..color = Colors.white.withValues(alpha: 0.96),
    );
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.40),
      9,
      Paint()..color = poleColor.withValues(alpha: 0.65),
    );

    final image = await recorder.endRecording().toImage(w.toInt(), h.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Future<void> _ensureDriverArrowImage({bool force = false}) async {
    if (_disposed || _map == null) return;
    if (_arrowReady && !force) return;
    try {
      await _map!.addImage('driver-arrow', await _buildArrowImage());
      if (!_disposed) _arrowReady = true;
    } catch (e) {
      final msg = e.toString().toLowerCase();
      // Style already has this image — still safe to use driver-arrow.
      if (msg.contains('exists') || msg.contains('duplicate')) {
        _arrowReady = true;
      } else {
        debugPrint('[MapLibreNav] driver arrow register failed: $e');
        _arrowReady = false;
      }
    }
  }

  void _startDriverSymbolHealthCheck() {
    _driverSymbolHealthTimer?.cancel();
    _driverSymbolHealthTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_disposed || _map == null || !_styleReady || _pos == null) return;
      if (_driverSymbol == null) {
        unawaited(_updateDriverSymbol());
      }
    });
  }

  Future<Uint8List?> _fetchGeoapifyMarkerBytes(String url) async {
    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) return res.bodyBytes;
    } catch (_) {}
    return null;
  }

  Future<void> _registerMapImages() async {
    if (_disposed || _map == null) return;
    if (_registerMapImagesInFlight) return;
    _registerMapImagesInFlight = true;
    try {
      await _ensureDriverArrowImage();
      if (_flagImagesReady || _disposed || _map == null) return;

      Uint8List pickupBytes;
      Uint8List destBytes;

      const apiKey = 'b1e116b694b442fe80a7688608bdf28c';
      const base = 'https://api.geoapify.com/v1/icon?type=awesome&size=x-large&noWhiteCircle=true&scaleFactor=2';
      final fetchedPickup = await _fetchGeoapifyMarkerBytes(
        '$base&color=%2322c55e&icon=flag&apiKey=$apiKey',
      );
      final fetchedDest = await _fetchGeoapifyMarkerBytes(
        '$base&color=%23ef4444&icon=map-marker&apiKey=$apiKey',
      );
      pickupBytes = fetchedPickup ??
          await _buildFlagImage(flagColor: const Color(0xFF22C55E), poleColor: const Color(0xFF166534));
      destBytes = fetchedDest ??
          await _buildFlagImage(flagColor: const Color(0xFFEF4444), poleColor: const Color(0xFF991B1B));

      if (_disposed || _map == null) return;
      await _map!.addImage('pickup-flag', pickupBytes);
      await _map!.addImage('dest-flag', destBytes);
      if (!_disposed) _flagImagesReady = true;
    } catch (e) {
      debugPrint('[MapLibreNav] flag images register: $e');
      _flagImagesReady = true;
    } finally {
      _registerMapImagesInFlight = false;
    }
  }

  Future<void> _registerArrow() async => _registerMapImages();

  void _maybeLoadRoute() {
    if (_disposed ||
        !_mapStartupComplete ||
        !_styleReady ||
        _pos == null ||
        _routeLoaded ||
        _loadRouteInFlight) {
      return;
    }
    unawaited(_loadRoute(initial: true));
  }

  Future<void> _loadRoute({bool initial = false}) async {
    if (_disposed || _map == null || _pos == null) return;
    if (_loadRouteInFlight) return;
    _loadRouteInFlight = true;
    final loadGen = ++_routeLoadGeneration;
    try {
      final url =
          '$_osmApiBase/api/v1/route?start=${_pos!.latitude},${_pos!.longitude}'
          '&end=$_targetLat,$_targetLng'
          '&alternatives=false&steps=true';
      debugPrint('[MapLibreNav] Loading route: $url');

      final res = await http.get(
        Uri.parse(url),
        headers: {'User-Agent': 'XicarDriverApp/1.0'},
      );
      if (_disposed || loadGen != _routeLoadGeneration) return;

      if (res.statusCode != 200) {
        _routeLoaded = false;
        _setNavIssue('Route server error ${res.statusCode}');
        debugPrint(
          '[MapLibreNav] Navigation route failed: HTTP ${res.statusCode} ${res.body}',
        );
        return;
      }

      final data = json.decode(res.body);
      if (_disposed || loadGen != _routeLoadGeneration) return;

      if (data['success'] != true ||
          data['routes'] == null ||
          (data['routes'] as List).isEmpty) {
        _routeLoaded = false;
        _setNavIssue('No route found');
        debugPrint('[MapLibreNav] Navigation route failed: no routes in $data');
        return;
      }

      final route = data['routes'][0];
      final encoded = route['geometry']['encoded'] as String;
      final pts = _polyline
          .decodePolyline(encoded)
          .map((p) => LatLng(p.latitude, p.longitude))
          .toList();

      final legs = route['legs'] as List? ?? [];
      final steps = legs.isNotEmpty
          ? (legs[0]['steps'] as List? ?? []).cast<Map<String, dynamic>>()
          : <Map<String, dynamic>>[];

      _routePoints = pts;
      _computeOffRoadGap(pts);
      _steps = steps;
      _stepIndex = 0;
      _lastNearestRouteIndex = 0;
      _distToNext = 0;
      _spokenApproach = -1;
      _spokenImminent = -1;
      _offRouteTicks = 0;
      _remainingMeters = _metersFromRouteValue(route['distance']);
      _remainingEta = _secondsFromRouteValue(route['duration']);
      if (_hasOffRoadTargetGap) {
        _remainingMeters += _offRoadGapMeters;
        _remainingEta += (_offRoadGapMeters / 1.4).round();
      }
      _navIssue = null;

      debugPrint(
        '[MapLibreNav] Route loaded: ${_routePoints.length} points, '
        '${_steps.length} steps, ${_remainingMeters.round()} m, '
        '${_remainingEta}s',
      );

      if (_disposed || loadGen != _routeLoadGeneration) return;

      await _drawRoute();
      if (_disposed || loadGen != _routeLoadGeneration) return;

      if (initial) {
        await _drawEndpointMarkers();
        if (_disposed || loadGen != _routeLoadGeneration) return;
        _startPulseAnimation();
        await _updateDriverSymbol();
        if (_disposed || loadGen != _routeLoadGeneration) return;
        await _updatePulseCircle();
        if (_disposed || loadGen != _routeLoadGeneration) return;
        await _followCamera(force: true);
        if (steps.isNotEmpty) _speak(_spokenInstruction(steps.first));
      }
      if (!_disposed && loadGen == _routeLoadGeneration) {
        _routeLoaded = true;
      }
      if (mounted && !_disposed) {
        setState(() => _navEngaged = true);
      }
      _startSimulationIfNeeded();
    } catch (e, st) {
      if (!_disposed) {
        _routeLoaded = false;
        _setNavIssue('Route failed to start');
      }
      debugPrint('[MapLibreNav] Navigation route exception: $e\n$st');
    } finally {
      _loadRouteInFlight = false;
      if (_pendingRouteReload && !_disposed && _mapStartupComplete) {
        _pendingRouteReload = false;
        unawaited(_resetAndReloadRoute());
      }
    }
  }

  Future<void> _drawRoute() async {
    if (_disposed || _map == null || _routePoints.isEmpty) return;
    try {
      final visibleRoute = _remainingRoutePoints();
      if (_routeLine != null) {
        await _map!.removeLine(_routeLine!);
        _routeLine = null;
      }
      _routeLine = await _map!.addLine(
        LineOptions(
          geometry: visibleRoute,
          lineColor: '#1E66E0',
          lineWidth: 7.0,
          lineOpacity: 0.85,
        ),
      );
      await _drawOffRoadConnector();
    } catch (e) {
      debugPrint('[MapLibreNav] drawRoute failed: $e');
    }
  }

  List<LatLng> _interpolateConnectorDots(LatLng from, LatLng to) {
    final total = geo.Geolocator.distanceBetween(
      from.latitude,
      from.longitude,
      to.latitude,
      to.longitude,
    );
    if (total < 4) return [to];

    const stepMeters = 7.0;
    final count = math.max(2, (total / stepMeters).ceil());
    final dots = <LatLng>[];
    for (var i = 1; i <= count; i++) {
      final t = i / count;
      dots.add(
        LatLng(
          from.latitude + (to.latitude - from.latitude) * t,
          from.longitude + (to.longitude - from.longitude) * t,
        ),
      );
    }
    return dots;
  }

  Future<void> _clearOffRoadDots() async {
    if (_map == null || _offRoadDotCircles.isEmpty) return;
    try {
      for (final dot in List<Circle>.from(_offRoadDotCircles)) {
        await _map!.removeCircle(dot);
      }
    } catch (e) {
      debugPrint('[MapLibreNav] clearOffRoadDots failed: $e');
    } finally {
      _offRoadDotCircles.clear();
    }
  }

  Future<void> _drawOffRoadConnector() async {
    if (_disposed || _map == null) return;
    final pin = _trueTargetCoords;
    if (pin == null || _routePoints.isEmpty) return;

    try {
      await _clearOffRoadDots();
      if (_disposed || !_hasOffRoadTargetGap) return;

      final roadEnd = _routePoints.last;
      final dotColor = _headingToPickup ? '#22C55E' : '#EF4444';
      final dots = _interpolateConnectorDots(roadEnd, pin);

      for (final point in dots) {
        if (_disposed || _map == null) break;
        final circle = await _map!.addCircle(
          CircleOptions(
            geometry: point,
            circleRadius: 5.2,
            circleColor: dotColor,
            circleOpacity: 0.95,
            circleStrokeColor: '#FFFFFF',
            circleStrokeWidth: 1.5,
          ),
        );
        _offRoadDotCircles.add(circle);
      }
    } catch (e) {
      debugPrint('[MapLibreNav] off-road connector failed: $e');
      await _clearOffRoadDots();
    }
  }

  Future<void> _drawEndpointMarkers() async {
    if (_disposed || _map == null) return;
    try {
      await _clearEndpointMarkers();
      if (_disposed) return;

      // One flag per navigation phase — pickup leg vs destination leg.
      // Ensure custom flag images are registered before drawing
      if (!_flagImagesReady) await _registerMapImages();
      if (_disposed || _map == null) return;

      if (_headingToPickup) {
        final pickup = _pickupCoords ?? LatLng(_targetLat, _targetLng);
        _pickupFlagSymbol = await _map!.addSymbol(
          SymbolOptions(
            geometry: pickup,
            iconImage: 'pickup-flag',
            iconSize: _flagIconSize,
            iconAnchor: 'bottom',
          ),
        );
        debugPrint('[MapLibreNav] Pickup marker only (heading to pickup)');
      } else {
        final dest = _destinationCoords ?? LatLng(_targetLat, _targetLng);
        _destinationFlagSymbol = await _map!.addSymbol(
          SymbolOptions(
            geometry: dest,
            iconImage: 'dest-flag',
            iconSize: _flagIconSize,
            iconAnchor: 'bottom',
          ),
        );
        debugPrint('[MapLibreNav] Destination marker only (heading to drop-off)');
      }
    } catch (e) {
      debugPrint('[MapLibreNav] endpoint markers failed: $e');
    }
  }

  SymbolOptions _driverSymbolOptions(double bearing) {
    final useArrow = _arrowReady;
    if (useArrow) {
      return SymbolOptions(
        geometry: LatLng(_pos!.latitude, _pos!.longitude),
        iconImage: 'driver-arrow',
        iconSize: _driverArrowIconSize,
        iconRotate: bearing,
      );
    }
    return SymbolOptions(
      geometry: LatLng(_pos!.latitude, _pos!.longitude),
      iconImage: 'marker-15',
      iconColor: '#1E66E0',
      iconSize: 1.8,
      iconRotate: bearing,
    );
  }

  Future<void> _updateDriverSymbol() async {
    if (_disposed || _map == null || !_styleReady || _pos == null) return;
    if (_driverSymbolUpdateInFlight) {
      _pendingDriverSymbolUpdate = true;
      return;
    }
    _driverSymbolUpdateInFlight = true;
    try {
      final bearing = _pos!.heading >= 0 ? _pos!.heading : _lastBearing;
      if (bearing >= 0) _lastBearing = bearing;
      final options = _driverSymbolOptions(bearing);

      if (_driverSymbol == null) {
        _driverSymbol = await _map!.addSymbol(options);
        return;
      }

      // Update in-place — no remove/add so the arrow never disappears mid-move.
      try {
        await _map!.updateSymbol(_driverSymbol!, options);
      } catch (_) {
        // Symbol handle went stale (e.g. style reload). Re-add without
        // re-registering the image — that would cause a style flash.
        final stale = _driverSymbol;
        _driverSymbol = null;
        try { await _map!.removeSymbol(stale!); } catch (_) {}
        if (!_disposed && _map != null && _pos != null) {
          _driverSymbol = await _map!.addSymbol(options);
        }
      }
    } catch (e) {
      debugPrint('[MapLibreNav] Driver arrow update failed: $e');
    } finally {
      _driverSymbolUpdateInFlight = false;
      if (_pendingDriverSymbolUpdate && !_disposed) {
        _pendingDriverSymbolUpdate = false;
        unawaited(_updateDriverSymbol());
      }
    }
  }



  Future<void> _updatePulseCircle() async {
    if (_disposed || _map == null || !_styleReady || _pos == null) {
      return;
    }
    if (_pulseUpdateInFlight) return;
    final now = DateTime.now();
    if (_lastPulseUpdate != null &&
        now.difference(_lastPulseUpdate!) < const Duration(milliseconds: 90)) {
      return;
    }
    _lastPulseUpdate = now;
    _pulseUpdateInFlight = true;
    try {
      final t = _pulseController.value;
      final radius = 20.0 + (t * 22.0);
      final opacity = (0.32 * (1.0 - t)).clamp(0.06, 0.32);
      final options = CircleOptions(
        geometry: LatLng(_pos!.latitude, _pos!.longitude),
        circleRadius: radius,
        circleColor: '#1E66E0',
        circleOpacity: opacity,
        circleStrokeColor: '#1E66E0',
        circleStrokeWidth: 1.5,
        circleStrokeOpacity: opacity,
      );

      if (_driverPulseCircle == null) {
        _driverPulseCircle = await _map!.addCircle(options);
        debugPrint('[MapLibreNav] Driver pulsing radius added at GPS location');
      } else {
        await _map!.updateCircle(_driverPulseCircle!, options);
      }
    } catch (e) {
      debugPrint('[MapLibreNav] Driver pulsing radius update failed: $e');
    } finally {
      _pulseUpdateInFlight = false;
    }
  }

  Future<void> _trimRouteBehindDriver() async {
    if (_disposed ||
        _map == null ||
        _routeLine == null ||
        _pos == null ||
        _routePoints.length < 2) {
      return;
    }
    if (_routeTrimInFlight) return;
    final now = DateTime.now();
    if (_lastRouteTrimUpdate != null &&
        now.difference(_lastRouteTrimUpdate!) <
            const Duration(milliseconds: 450)) {
      return;
    }
    _lastRouteTrimUpdate = now;
    _routeTrimInFlight = true;
    try {
      final visibleRoute = _remainingRoutePoints();
      if (visibleRoute.length < 2) return;
      await _map!.updateLine(_routeLine!, LineOptions(geometry: visibleRoute));
      if (!_disposed) {
        await _drawOffRoadConnector();
      }
    } catch (e) {
      debugPrint('[MapLibreNav] Route trail trim failed: $e');
    } finally {
      _routeTrimInFlight = false;
    }
  }

  List<LatLng> _remainingRoutePoints() {
    if (_pos == null || _routePoints.length < 2) return _routePoints;

    var nearestIndex = _lastNearestRouteIndex.clamp(0, _routePoints.length - 1);
    var nearestDistance = double.infinity;
    final searchStart = math.max(0, nearestIndex - 4);
    final searchEnd = math.min(_routePoints.length - 1, nearestIndex + 80);

    for (var i = searchStart; i <= searchEnd; i++) {
      final point = _routePoints[i];
      final distance = geo.Geolocator.distanceBetween(
        _pos!.latitude,
        _pos!.longitude,
        point.latitude,
        point.longitude,
      );
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestIndex = i;
      }
    }

    _lastNearestRouteIndex = math.max(_lastNearestRouteIndex, nearestIndex);
    final current = LatLng(_pos!.latitude, _pos!.longitude);
    final startIndex = math.min(
      _lastNearestRouteIndex + 1,
      _routePoints.length - 1,
    );
    return [current, ..._routePoints.sublist(startIndex)];
  }

  void _startSimulationIfNeeded() {
    if (_simulationStarted ||
        !_shouldSimulateMovement ||
        _routePoints.length < 2) {
      return;
    }
    _simulationStarted = true;
    _intentionalLocationStop = true;
    _posSub?.cancel();
    _posSub = null;
    _simSegmentIndex = 0;
    _simSegmentT = 0;
    debugPrint(
      '[MapLibreNav] Starting simulated driver movement with '
      '${_routePoints.length} route points',
    );

    _simulationTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted || _routePoints.isEmpty) return;
      if (_simSegmentIndex >= _routePoints.length - 1) {
        _simulationTimer?.cancel();
        return;
      }

      final current = _routePoints[_simSegmentIndex];
      final next = _routePoints[_simSegmentIndex + 1];
      final bearing = _bearingBetween(current, next);
      final segmentMeters = geo.Geolocator.distanceBetween(
        current.latitude,
        current.longitude,
        next.latitude,
        next.longitude,
      );
      final dtSeconds = 0.1;
      final stepRatio = segmentMeters <= 0.01
          ? 1.0
          : (_simSpeedMps * dtSeconds) / segmentMeters;
      _simSegmentT = (_simSegmentT + stepRatio).clamp(0.0, 1.0);
      final lat =
          current.latitude + (next.latitude - current.latitude) * _simSegmentT;
      final lng =
          current.longitude + (next.longitude - current.longitude) * _simSegmentT;

      _pos = geo.Position(
        latitude: lat,
        longitude: lng,
        timestamp: DateTime.now(),
        accuracy: 5,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: bearing,
        headingAccuracy: 5,
        speed: _simSpeedMps,
        speedAccuracy: 1,
        isMocked: true,
      );
      _updateFusedHeadingFromPosition(_pos!);
      _maybeLogGyroStatus(_pos!);

      if (_simSegmentT >= 0.999) {
        _simSegmentIndex++;
        _simSegmentT = 0;
      }
      _onTick(_pos!);
    });
  }

  void _toggleManualSimulation() {
    if (_manualSimulationEnabled) {
      setState(() => _manualSimulationEnabled = false);
      _simulationTimer?.cancel();
      _simulationStarted = false;
      _intentionalLocationStop = false;
      _startPositionStream();
      debugPrint('[MapLibreNav] Manual simulation disabled');
      return;
    }

    setState(() => _manualSimulationEnabled = true);
    _simulationTimer?.cancel();
    _simulationStarted = false;
    _intentionalLocationStop = true;
    _posSub?.cancel();
    _posSub = null;
    debugPrint('[MapLibreNav] Manual simulation enabled');
    _startSimulationIfNeeded();
    if (!_routeLoaded) {
      _maybeLoadRoute();
    }
  }

  double _bearingBetween(LatLng start, LatLng end) {
    final lat1 = start.latitude * math.pi / 180;
    final lat2 = end.latitude * math.pi / 180;
    final dLng = (end.longitude - start.longitude) * math.pi / 180;
    final y = math.sin(dLng) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  void _onTick(geo.Position position) {
    if (_disposed || !mounted) return;
    if (_lastPosForBearing != null) {
      final heading = position.heading;
      final hasValidHeading = heading.isFinite && heading >= 0;
      if (!hasValidHeading) {
        final movedMeters = geo.Geolocator.distanceBetween(
          _lastPosForBearing!.latitude,
          _lastPosForBearing!.longitude,
          position.latitude,
          position.longitude,
        );
        if (movedMeters >= 2.5) {
          final derived = _bearingBetween(
            LatLng(_lastPosForBearing!.latitude, _lastPosForBearing!.longitude),
            LatLng(position.latitude, position.longitude),
          );
          if (derived.isFinite) {
            _lastBearing = _blendHeading(_lastBearing, derived, 0.25);
          }
        }
      } else {
        _lastBearing = _blendHeading(_lastBearing, heading, 0.25);
      }
    } else if (position.heading.isFinite && position.heading >= 0) {
      _lastBearing = _blendHeading(_lastBearing, position.heading, 0.25);
    }

    _updateFusedHeadingFromPosition(position);
    _maybeLogGyroStatus(position);
    _lastPosForBearing = position;
    _pos = position;
    _lastGpsTickAt = DateTime.now();
    _locationStreamRestartAttempts = 0;

    // Keep the passenger's live map in sync — the background service is paused
    // during navigation, so we publish the driver's position here (throttled).
    _publishLocationToFirestore(position);
    if (_navIssue != null) {
      setState(() => _navIssue = null);
    }
    if (!_routeLoaded && _styleReady && _mapStartupComplete) {
      _maybeLoadRoute();
    }
    if (_disposed) return;
    unawaited(_updateDriverSymbol());
    unawaited(_updatePulseCircle());
    unawaited(_trimRouteBehindDriver());
    unawaited(_followCamera());
    _updateStep();
    _checkOffRoute();
    _checkArrival();
  }

  /// Publishes the driver's live position to `riders/{uid}` so the passenger
  /// app's live map updates during navigation. Throttled to ~2s and guarded
  /// against overlapping writes. Never blocks the GPS tick.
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
    unawaited(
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
        debugPrint('[MapLibreNav] Firestore location write failed: $e');
      }).whenComplete(() {
        _firestoreLocationWriteInFlight = false;
      }),
    );
  }

  Future<void> _followCamera({bool force = false}) async {
    if (_disposed || !_following || _map == null || _pos == null) return;
    final now = DateTime.now();
    if (!force &&
        _lastCameraFollow != null &&
        now.difference(_lastCameraFollow!) <
            const Duration(milliseconds: 180)) {
      return;
    }
    _lastCameraFollow = now;
    _updateFusedHeadingFromPosition(_pos!);
    try {
      await _map!.moveCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(_pos!.latitude, _pos!.longitude),
            zoom: 19,
            tilt: 32,
            bearing: _lastBearing,
          ),
        ),
      );
      if (mounted && (force || !_navEngaged)) {
        setState(() => _navEngaged = true);
      }
    } catch (e) {
      debugPrint('[MapLibreNav] Camera follow failed: $e');
    }
  }

  void _onUserCameraMove(CameraPosition _) {
    // Keep auto-follow enabled continuously (requested behavior).
  }

  void _recenterOnDriver() {
    setState(() => _following = true);
    _followCamera(force: true);
  }

  void _updateStep() {
    if (_steps.isEmpty || _pos == null) return;
    final nextIdx = _stepIndex + 1;
    if (nextIdx >= _steps.length) return;

    final loc = (_steps[nextIdx]['maneuver'] as Map?)?['location'] as Map?;
    if (loc == null) return;

    final dist = geo.Geolocator.distanceBetween(
      _pos!.latitude,
      _pos!.longitude,
      (loc['lat'] as num).toDouble(),
      (loc['lon'] as num).toDouble(),
    );

    double remaining = dist;
    int eta = 0;
    for (int i = nextIdx; i < _steps.length; i++) {
      remaining += _metersFromRouteValue(_steps[i]['distance']);
      eta += _secondsFromRouteValue(_steps[i]['duration']);
    }

    final phrase = _spokenInstruction(_steps[nextIdx]);
    if (dist <= 250 && dist > 60 && _spokenApproach != nextIdx) {
      _spokenApproach = nextIdx;
      _speak('In ${_roundForSpeech(dist)} meters, $phrase');
    }
    if (dist <= 60 && _spokenImminent != nextIdx) {
      _spokenImminent = nextIdx;
      _speak(phrase);
    }

    if (mounted) {
      setState(() {
        _distToNext = dist;
        _remainingMeters = remaining;
        _remainingEta = eta;
        if (dist < 30) _stepIndex = nextIdx;
      });
    }
  }

  void _checkOffRoute() {
    if (_rerouting ||
        _pos == null ||
        _routePoints.length < 2 ||
        _shouldSkipOffRouteReroute) {
      return;
    }
    double minD = double.infinity;
    for (final p in _routePoints) {
      final d = geo.Geolocator.distanceBetween(
        _pos!.latitude,
        _pos!.longitude,
        p.latitude,
        p.longitude,
      );
      if (d < minD) minD = d;
    }
    if (minD <= 50) {
      _offRouteTicks = 0;
      return;
    }
    _offRouteTicks++;
    if (_offRouteTicks < 2) return;
    if (_lastReroute != null &&
        DateTime.now().difference(_lastReroute!) <
            const Duration(seconds: 12)) {
      return;
    }
    _rerouting = true;
    _lastReroute = DateTime.now();
    _offRouteTicks = 0;
    _speak('Recalculating route');
    unawaited(
      _loadRoute().whenComplete(() {
        if (!_disposed) _rerouting = false;
      }),
    );
  }

  void _checkArrival() {
    if (_arrived || _pos == null) return;
    final d = geo.Geolocator.distanceBetween(
      _pos!.latitude,
      _pos!.longitude,
      _targetLat,
      _targetLng,
    );
    if (d <= 30) {
      _arrived = true;
      if (!_spokenArrival) {
        _spokenArrival = true;
        _speak('You have arrived at $_targetLabel');
      }
      if (mounted) setState(() {});
    }
  }

  void _setNavIssue(String message) {
    if (!mounted) {
      _navIssue = message;
      return;
    }
    setState(() => _navIssue = message);
  }

  double _metersFromRouteValue(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is Map) {
      final meters = value['meters'] ?? value['value'];
      if (meters is num) return meters.toDouble();
      final textMeters = double.tryParse(meters?.toString() ?? '');
      if (textMeters != null) return textMeters;
    }
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  int _secondsFromRouteValue(dynamic value) {
    if (value is num) return value.toInt();
    if (value is Map) {
      final seconds = value['seconds'] ?? value['value'];
      if (seconds is num) return seconds.toInt();
      final textSeconds = double.tryParse(seconds?.toString() ?? '');
      if (textSeconds != null) return textSeconds.round();
    }
    return (double.tryParse(value?.toString() ?? '') ?? 0).round();
  }

  double _stepDistanceMeters(Map<String, dynamic> step) {
    return _metersFromRouteValue(step['distance']);
  }

  int _roundForSpeech(double m) {
    if (m >= 1000) return (m / 100).round() * 100;
    if (m >= 100) return (m / 50).round() * 50;
    return (m / 10).round() * 10;
  }

  String _spokenInstruction(Map<String, dynamic> step) {
    var raw = (step['instruction'] as String? ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final unnamed = raw.contains('unnamed road');
    raw = raw
        .replaceAll(' onto unnamed road', '')
        .replaceAll(' on unnamed road', '');
    raw = raw.replaceAll('unnamed road', 'the road').trim();

    if (raw.isEmpty) return 'Continue straight';
    if (unnamed &&
        (raw == 'Head' || raw == 'Continue' || raw.startsWith('Head '))) {
      return 'Continue straight';
    }
    return raw;
  }

  IconData _maneuverIcon(String type, String? modifier) {
    switch (type) {
      case 'depart':
        return Icons.arrow_upward_rounded;
      case 'arrive':
        return Icons.flag_rounded;
      case 'turn':
        switch (modifier) {
          case 'right':
            return Icons.turn_right;
          case 'left':
            return Icons.turn_left;
          case 'slight right':
            return Icons.turn_slight_right;
          case 'slight left':
            return Icons.turn_slight_left;
          case 'sharp right':
            return Icons.turn_sharp_right;
          case 'sharp left':
            return Icons.turn_sharp_left;
          case 'uturn':
            return Icons.u_turn_left;
          default:
            return Icons.turn_right;
        }
      case 'fork':
        return modifier == 'left' ? Icons.fork_left : Icons.fork_right;
      case 'merge':
        return Icons.merge;
      case 'roundabout':
      case 'rotary':
        return Icons.roundabout_right;
      default:
        return Icons.arrow_upward_rounded;
    }
  }

  String _fmtDist(double m) =>
      m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';

  String _fmtSpeedKph() {
    final speedMps = (_pos?.speed.isFinite == true) ? _pos!.speed : 0.0;
    final speedKph = (speedMps * 3.6).clamp(0, 180);
    return '${speedKph.toStringAsFixed(0)} km/h';
  }

  String _fmtEta(int sec) {
    final min = (sec / 60).ceil();
    return min < 60 ? '$min min' : '${min ~/ 60}h ${min % 60}m';
  }

  String _arrivalClock([int? seconds]) {
    final t = DateTime.now().add(Duration(seconds: seconds ?? _remainingEta));
    final h = t.hour == 0 ? 12 : (t.hour > 12 ? t.hour - 12 : t.hour);
    final m = t.minute.toString().padLeft(2, '0');
    final ap = t.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ap';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _disposed = true;
          _intentionalLocationStop = true;
          unawaited(_setNavigationActive(false));
          _posSub?.cancel();
          _posSub = null;
        }
      },
      child: Scaffold(
      body: Stack(
        children: [
          MapLibreMap(
            key: ValueKey('maplibre-nav-$_mapInstanceId'),
            styleString: _styleUrl,
            onMapCreated: _onMapCreated,
            onStyleLoadedCallback: _onStyleLoaded,
            onCameraMove: _onUserCameraMove,
            initialCameraPosition: CameraPosition(
              target: LatLng(
                _targetLat.abs() > 0.0001 ? _targetLat : widget.destLat,
                _targetLng.abs() > 0.0001 ? _targetLng : widget.destLng,
              ),
              zoom: 15,
            ),
            myLocationEnabled: false,
            compassEnabled: false,
            rotateGesturesEnabled: true,
            tiltGesturesEnabled: true,
          ),
          SafeArea(
            child: Align(alignment: Alignment.topCenter, child: _buildBanner()),
          ),
          Positioned(
            right: 12,
            top: 0,
            bottom: 0,
            child: Center(
              child: Material(
                elevation: 4,
                shadowColor: Colors.black26,
                shape: const CircleBorder(),
                color: Colors.white,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _recenterOnDriver,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(
                      _following
                          ? Icons.navigation_rounded
                          : Icons.my_location_rounded,
                      color: const Color(0xFF1E66E0),
                      size: 22,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Test Move button hidden — keep _toggleManualSimulation for future use
          Align(alignment: Alignment.bottomCenter, child: _buildBottomBar()),
        ],
      ),
    ),
    );
  }

  Widget _buildBanner() {
    if (_arrived) {
      return Container(
        margin: const EdgeInsets.all(10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF1B873F),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: const [
            Icon(Icons.flag_rounded, color: Colors.white, size: 34),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'You have arrived',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_steps.isEmpty) {
      return Container(
        margin: const EdgeInsets.all(10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF1B873F),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: const [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Colors.white,
              ),
            ),
            SizedBox(width: 14),
            Text(
              'Finding route...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    var displayIndex = _stepIndex;
    if (_steps.length > 1 &&
        _stepIndex == 0 &&
        _stepDistanceMeters(_steps[0]) <= 1) {
      displayIndex = 1;
    }
    final step = _steps[displayIndex];
    final maneuver = (step['maneuver'] as Map?) ?? {};
    final icon = _maneuverIcon(
      maneuver['type'] as String? ?? 'continue',
      maneuver['modifier'] as String?,
    );
    final instruction = _spokenInstruction(step);
    final nextIdx = displayIndex + 1;
    final stepMeters = _stepDistanceMeters(step);
    final distText = (_distToNext > 0 && nextIdx < _steps.length)
        ? _fmtDist(_distToNext)
        : ((step['distance'] as Map?)?['text'] as String? ??
              (stepMeters > 0 ? _fmtDist(stepMeters) : ''));

    return Container(
      margin: const EdgeInsets.all(10),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1B873F),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (distText.isNotEmpty)
                  Text(
                    distText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                    ),
                  ),
                const SizedBox(height: 3),
                Text(
                  instruction,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.15,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  'Speed: ${_fmtSpeedKph()}',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () {
              setState(() => _voiceOn = !_voiceOn);
              if (!_voiceOn) _tts?.stop();
            },
            child: Container(
              padding: const EdgeInsets.all(8),
              margin: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.18),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _voiceOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final fallbackMeters = _pos == null
        ? 0.0
        : geo.Geolocator.distanceBetween(
            _pos!.latitude,
            _pos!.longitude,
            _targetLat,
            _targetLng,
          );
    final displayMeters = _remainingMeters > 0 ? _remainingMeters : fallbackMeters;
    final displayEta = _remainingEta > 0
        ? _remainingEta
        : (displayMeters > 0 ? (displayMeters / 7.5).round() : 0);
    final ready = _navEngaged && displayMeters > 0;

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        16,
        10 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(26),
          topRight: Radius.circular(26),
        ),
        boxShadow: [
          BoxShadow(color: Colors.black26, blurRadius: 20, offset: Offset(0, -4)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Colors.grey[300],
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // ── ETA / status info (TOP of the modal) ──
          Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_navIssue != null) ...[
                  Text(
                    _navIssue!,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFEF4444),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Check GPS or route service logs',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ] else if (ready) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _fmtEta(displayEta),
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E66E0),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _fmtSpeedKph(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_fmtDist(displayMeters)}  ·  ${_arrivalClock(displayEta)}',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ] else
                  Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.grey[400],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Starting navigation...',
                        style: TextStyle(
                          fontSize: 15,
                          color: Colors.grey[600],
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pop(_arrived),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFEF4444),
                side: const BorderSide(color: Color(0xFFEF4444)),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.close_rounded, size: 20),
              label: const Text(
                'Exit',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
