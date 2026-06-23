import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:http/http.dart' as http;
import 'earnings_service.dart';
import 'services/fare_settings_service.dart';

class NavigationInstruction {
  final String instruction;
  final String direction;
  final double distance;
  final String roadName;
  final IconData icon;

  NavigationInstruction({
    required this.instruction,
    required this.direction,
    required this.distance,
    required this.roadName,
    required this.icon,
  });
}

class NavigationPage extends StatefulWidget {
  final Map<String, dynamic> booking;

  const NavigationPage({super.key, required this.booking});

  @override
  _NavigationPageState createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  MapboxMap? mapboxMap;
  bool _isNavigationActive = false;
  bool _isBottomSheetExpanded = false;
  double _bottomSheetHeight = 400.0;
  final double _maxBottomSheetHeight = 700.0;

  StreamSubscription<geo.Position>? _positionStream;
  geo.Position? _currentPosition;
  Timer? _locationTimer;

  final String mapboxApiKey =
      'pk.eyJ1IjoiZWxsaWUxMiIsImEiOiJjbWdicWR4NTUxNjk4Mmlxd2R6djkzY3l3In0.FdjMzzBOidceAcf5Dt_MkQ';
  List<Map<String, dynamic>> _routeCoordinates = [];
  bool _isLoadingRoute = true;
  String _navigationPhase = 'pickup'; // 'pickup' or 'destination'
  double _commissionRate = FareSettingsService.defaultDriverCommissionRate;

  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
    _loadCommissionRate();
  }

  Future<void> _loadCommissionRate() async {
    final rate = await FareSettingsService.getDriverCommissionRate();
    if (mounted) {
      setState(() => _commissionRate = rate);
    }
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _locationTimer?.cancel();
    super.dispose();
  }

  Future<void> _getCurrentLocation() async {
    try {
      _currentPosition = await geo.Geolocator.getCurrentPosition(
        desiredAccuracy: geo.LocationAccuracy.high,
      );

      // Start listening to position updates for navigation
      _positionStream =
          geo.Geolocator.getPositionStream(
            locationSettings: geo.LocationSettings(
              accuracy: geo.LocationAccuracy.high,
              distanceFilter: 5, // Update every 5 meters
            ),
          ).listen((geo.Position position) {
            setState(() {
              _currentPosition = position;
            });
            _updateLocationOnMap();
            _checkArrival();
          });

      setState(() {
        _isNavigationActive = true;
      });

      // Load route to pickup location after getting current position
      await _loadRoute();
    } catch (e) {}
  }

  Future<void> _loadRoute() async {
    try {
      final pickupLat = widget.booking['pickupLatitude'];
      final pickupLng = widget.booking['pickupLongitude'];

      if (pickupLat == null || pickupLng == null || _currentPosition == null) {
        setState(() {
          _isLoadingRoute = false;
        });
        return;
      }

      final currentLat = _currentPosition!.latitude;
      final currentLng = _currentPosition!.longitude;

      final url =
          'https://api.mapbox.com/directions/v5/mapbox/driving/$currentLng,$currentLat;$pickupLng,$pickupLat?geometries=geojson&access_token=$mapboxApiKey';

      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final routes = data['routes'] as List;

        if (routes.isNotEmpty) {
          final route = routes[0];
          final geometry = route['geometry'];
          final coordinates = geometry['coordinates'] as List;

          setState(() {
            _routeCoordinates = coordinates
                .map(
                  (coord) => {
                    'longitude': coord[0].toDouble(),
                    'latitude': coord[1].toDouble(),
                  },
                )
                .toList();
            // Route loaded successfully
            _isLoadingRoute = false;
          });

          if (mapboxMap != null) {
            await _addRouteToMap();
            await _addDestinationMarker();
            await _fitMapToBounds();
          }
        } else {
          setState(() {
            _isLoadingRoute = false;
          });
        }
      } else {
        setState(() {
          _isLoadingRoute = false;
        });
      }
    } catch (e) {
      setState(() {
        _isLoadingRoute = false;
      });
    }
  }

  void _onMapCreated(MapboxMap mapboxMap) {
    this.mapboxMap = mapboxMap;
    _setupMap();
  }

  Future<void> _setupMap() async {
    if (mapboxMap == null) return;

    // Wait a bit for map to fully initialize
    await Future.delayed(Duration(milliseconds: 500));

    if (_routeCoordinates.isNotEmpty) {
      await _addRouteToMap();
    }

    await _updateLocationOnMap();
    await _addDestinationMarker();
    await _fitMapToBounds();
  }

  Future<void> _updateLocationOnMap() async {
    if (mapboxMap == null || _currentPosition == null) return;

    try {
      // Remove existing location marker
      try {
        await mapboxMap!.style.removeStyleLayer("user-location");
        await mapboxMap!.style.removeStyleSource("user-location");
      } catch (e) {
        // Layer might not exist yet
      }

      // Add current location marker
      final geoJsonSource = GeoJsonSource(
        id: "user-location",
        data: json.encode({
          "type": "Point",
          "coordinates": [
            _currentPosition!.longitude,
            _currentPosition!.latitude,
          ],
        }),
      );

      await mapboxMap!.style.addSource(geoJsonSource);

      final circleLayer = CircleLayer(
        id: "user-location",
        sourceId: "user-location",
        circleRadius: 12.0,
        circleColor: Colors.blue.value,
        circleStrokeWidth: 3.0,
        circleStrokeColor: Colors.white.value,
      );

      await mapboxMap!.style.addLayer(circleLayer);
    } catch (e) {}
  }

  Future<void> _addDestinationMarker() async {
    if (mapboxMap == null) return;

    try {
      final targetLat = _navigationPhase == 'pickup'
          ? widget.booking['pickupLatitude']?.toDouble()
          : widget.booking['destinationLatitude']?.toDouble();
      final targetLng = _navigationPhase == 'pickup'
          ? widget.booking['pickupLongitude']?.toDouble()
          : widget.booking['destinationLongitude']?.toDouble();

      if (targetLat == null || targetLng == null) return;

      // Remove existing destination marker
      try {
        await mapboxMap!.style.removeStyleLayer("destination-marker");
        await mapboxMap!.style.removeStyleSource("destination-marker");
      } catch (e) {
        // Layer might not exist yet
      }

      final geoJsonSource = GeoJsonSource(
        id: "destination-marker",
        data: json.encode({
          "type": "Point",
          "coordinates": [targetLng, targetLat],
        }),
      );

      await mapboxMap!.style.addSource(geoJsonSource);

      final circleLayer = CircleLayer(
        id: "destination-marker",
        sourceId: "destination-marker",
        circleRadius: 15.0,
        circleColor: _navigationPhase == 'pickup'
            ? Colors.green.value
            : Colors.red.value,
        circleStrokeWidth: 4.0,
        circleStrokeColor: Colors.white.value,
      );

      await mapboxMap!.style.addLayer(circleLayer);
    } catch (e) {}
  }

  Future<void> _addRouteToMap() async {
    if (mapboxMap == null || _routeCoordinates.isEmpty) return;

    try {
      // Remove existing route
      try {
        await mapboxMap!.style.removeStyleLayer("route");
        await mapboxMap!.style.removeStyleSource("route");
      } catch (e) {
        // Layer might not exist yet
      }

      final lineCoordinates = _routeCoordinates
          .map((coord) => [coord['longitude']!, coord['latitude']!])
          .toList();

      final geoJsonSource = GeoJsonSource(
        id: "route",
        data: json.encode({
          "type": "LineString",
          "coordinates": lineCoordinates,
        }),
      );

      await mapboxMap!.style.addSource(geoJsonSource);

      final lineLayer = LineLayer(
        id: "route",
        sourceId: "route",
        lineColor: Color(0xFF1E40AF).value,
        lineWidth: 6.0,
        lineOpacity: 0.8,
      );

      await mapboxMap!.style.addLayer(lineLayer);
    } catch (e) {}
  }

  Future<void> _fitMapToBounds() async {
    if (mapboxMap == null || _currentPosition == null) return;

    final targetLat = _navigationPhase == 'pickup'
        ? widget.booking['pickupLatitude']?.toDouble()
        : widget.booking['destinationLatitude']?.toDouble();
    final targetLng = _navigationPhase == 'pickup'
        ? widget.booking['pickupLongitude']?.toDouble()
        : widget.booking['destinationLongitude']?.toDouble();

    if (targetLat == null || targetLng == null) return;

    final currentLat = _currentPosition!.latitude;
    final currentLng = _currentPosition!.longitude;

    final centerLat = (currentLat + targetLat) / 2;
    final centerLng = (currentLng + targetLng) / 2;

    try {
      await mapboxMap!.flyTo(
        CameraOptions(
          center: Point(coordinates: Position(centerLng, centerLat)),
          zoom: 14.0,
        ),
        MapAnimationOptions(duration: 1000),
      );
    } catch (e) {}
  }

  void _checkArrival() {
    if (_currentPosition == null) return;

    final targetLat = _navigationPhase == 'pickup'
        ? widget.booking['pickupLatitude']?.toDouble()
        : widget.booking['destinationLatitude']?.toDouble();
    final targetLng = _navigationPhase == 'pickup'
        ? widget.booking['pickupLongitude']?.toDouble()
        : widget.booking['destinationLongitude']?.toDouble();

    if (targetLat == null || targetLng == null) return;

    final distance = geo.Geolocator.distanceBetween(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
      targetLat,
      targetLng,
    );

    // Check if within 50 meters of destination
    if (distance <= 50 && _isNavigationActive) {
      _handleArrival();
    }
  }

  void _handleArrival() {
    setState(() {
      _isNavigationActive = false;
    });

    if (_navigationPhase == 'pickup') {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Arrived at Pickup Location'),
          content: Text(
            'You have arrived at the pickup location. Contact the passenger.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _showPickupConfirmation();
              },
              child: Text('OK'),
            ),
          ],
        ),
      );
    } else {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Arrived at Destination'),
          content: Text(
            'You have arrived at the destination. Complete the trip.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _showTripCompletionDialog();
              },
              child: Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  void _showPickupConfirmation() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text('Pickup Confirmation'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_pin_circle, size: 60, color: Color(0xFF1E40AF)),
            SizedBox(height: 16),
            Text('Have you picked up the passenger?'),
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
              _confirmPickup();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF1E40AF)),
            child: Text(
              'Confirm Pickup',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmPickup() async {
    try {
      // Update booking status to picked_up
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.booking['id'])
          .update({
            'status': 'picked_up',
            'pickedUpAt': FieldValue.serverTimestamp(),
          });

      setState(() {
        _navigationPhase = 'destination';
        _isNavigationActive = true;
      });

      // Load new route to destination
      await _loadDestinationRoute();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Passenger picked up! Navigating to destination...'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error confirming pickup: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _loadDestinationRoute() async {
    if (_currentPosition == null) return;

    try {
      final destLat = widget.booking['destinationLatitude'];
      final destLng = widget.booking['destinationLongitude'];

      if (destLat == null || destLng == null) return;

      final currentLat = _currentPosition!.latitude;
      final currentLng = _currentPosition!.longitude;

      final url =
          'https://api.mapbox.com/directions/v5/mapbox/driving/$currentLng,$currentLat;$destLng,$destLat?geometries=geojson&access_token=$mapboxApiKey';

      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final routes = data['routes'] as List;

        if (routes.isNotEmpty) {
          final route = routes[0];
          final geometry = route['geometry'];
          final coordinates = geometry['coordinates'] as List;

          setState(() {
            _routeCoordinates = coordinates
                .map(
                  (coord) => {
                    'longitude': coord[0].toDouble(),
                    'latitude': coord[1].toDouble(),
                  },
                )
                .toList();
            // Destination route loaded
          });

          if (mapboxMap != null) {
            await _addRouteToMap();
            await _addDestinationMarker();
            await _fitMapToBounds();
          }
        }
      }
    } catch (e) {}
  }

  void _showTripCompletionDialog() {
    final fullFare = (widget.booking['fare'] ?? 0.0).toDouble();
    final commissionRate = widget.booking['commissionRateValue'] != null
        ? (widget.booking['commissionRateValue'] as num).toDouble()
        : _commissionRate;
    final commissionFee =
        (widget.booking['commissionFee'] ?? fullFare * commissionRate)
            .toDouble();
    final driverEarnings = fullFare - commissionFee;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.check_circle, color: Colors.green, size: 28),
            SizedBox(width: 8),
            Text('Ride Completed!'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.flag, size: 60, color: Colors.green),
            SizedBox(height: 16),
            Text(
              'Trip completed successfully!',
              style: TextStyle(fontSize: 16),
            ),
            SizedBox(height: 20),
            Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  // ELLIECODE — show only the driver's take-home pay; the XICAR
                  // commission appears only in booking history.
                  _buildFareRow(
                    'Your Earnings',
                    '₱${driverEarnings.toStringAsFixed(2)}',
                    isBold: true,
                    color: Colors.green[700],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                _completeTrip();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                padding: EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                'Complete Trip',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFareRow(
    String label,
    String value, {
    bool isBold = false,
    Color? color,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: color ?? Colors.grey[800],
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: color ?? Colors.grey[800],
          ),
        ),
      ],
    );
  }

  Future<void> _completeTrip() async {
    try {
      final completedAt = DateTime.now();

      // Update booking status to completed
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.booking['id'])
          .update({
            'status': 'completed',
            'completedAt': FieldValue.serverTimestamp(),
          });

      // 🔥 NEW: Get payment info from booking
      final paymentMethod =
          widget.booking['paymentMethod']?.toString() ?? 'cash';
      final isPaid =
          widget.booking['isPaid'] ?? false; // true if customer paid online

      // Commission model: driver sees full fare, commission is deducted
      final fullFare = (widget.booking['fare'] ?? 0.0).toDouble();
      final commissionRate = widget.booking['commissionRateValue'] != null
          ? (widget.booking['commissionRateValue'] as num).toDouble()
          : await FareSettingsService.getDriverCommissionRate();
      final commissionFee =
          (widget.booking['commissionFee'] ?? fullFare * commissionRate)
              .toDouble();
      final driverEarnings = fullFare - commissionFee;

      // Record earnings with commission
      await EarningsService.recordEarnings(
        bookingId: widget.booking['id'],
        fare: fullFare,
        customerId: widget.booking['userId'] ?? '',
        pickupLocation: widget.booking['pickupLocation'] ?? '',
        destination: widget.booking['destination'] ?? '',
        completedAt: completedAt,
        paymentMethod: paymentMethod,
        isPaid: isPaid,
        commissionFee: commissionFee,
        commissionRate: commissionRate,
      );

      // Navigate back to home
      Navigator.of(context).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Trip completed! Earned ₱${driverEarnings.toStringAsFixed(2)} (${isPaid ? "Online" : "Cash"}).',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error completing trip: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _toggleBottomSheet() {
    setState(() {
      _isBottomSheetExpanded = !_isBottomSheetExpanded;
      _bottomSheetHeight = _isBottomSheetExpanded
          ? _maxBottomSheetHeight
          : 400.0;
    });
  }

  void _endNavigation() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('End Navigation'),
        content: Text('Are you sure you want to end navigation?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: Text(
              'End Navigation',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Map View
          SizedBox(
            height: MediaQuery.of(context).size.height - _bottomSheetHeight,
            child: MapWidget(
              key: ValueKey("navigationMap"),
              onMapCreated: _onMapCreated,
              cameraOptions: CameraOptions(
                center: Point(
                  coordinates: Position(
                    widget.booking['pickupLongitude']?.toDouble() ??
                        123.96474139999997,
                    widget.booking['pickupLatitude']?.toDouble() ??
                        10.291801800000052,
                  ),
                ),
                zoom: 15.0,
              ),
            ),
          ),

          // Loading overlay
          if (_isLoadingRoute)
            Container(
              height: MediaQuery.of(context).size.height - _bottomSheetHeight,
              color: Colors.black26,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF1E40AF)),
                    SizedBox(height: 16),
                    Text(
                      'Loading Navigation...',
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),

          // Top Controls
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 20,
            right: 20,
            child: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(25),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: IconButton(
                    onPressed: _endNavigation,
                    icon: Icon(Icons.close, color: Colors.red),
                  ),
                ),
                Spacer(),
                if (_isNavigationActive)
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.green,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.navigation,
                              color: Colors.white,
                              size: 16,
                            ),
                            SizedBox(width: 8),
                            Text(
                              _navigationPhase == 'pickup'
                                  ? 'To Pickup'
                                  : 'To Destination',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: 8),
                      if (_navigationPhase == 'pickup')
                        Container(
                          decoration: BoxDecoration(
                            color: Color(0xFF1E40AF),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black26,
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: TextButton(
                            onPressed: _showPickupConfirmation,
                            child: Text(
                              'Arrived at Pickup',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.green,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black26,
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: TextButton(
                            onPressed: _showTripCompletionDialog,
                            child: Text(
                              'Complete Trip',
                              style: TextStyle(
                                color: Colors.white,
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

          // Bottom Sheet with Booking Details
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: AnimatedContainer(
              duration: Duration(milliseconds: 300),
              height: _bottomSheetHeight,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 20,
                    offset: Offset(0, -5),
                  ),
                ],
              ),
              child: Column(
                children: [
                  // Handle and Header
                  GestureDetector(
                    onTap: _toggleBottomSheet,
                    child: Container(
                      padding: EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.grey[300],
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          SizedBox(height: 12),
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 25,
                                backgroundImage:
                                    widget.booking['userProfileImage'] != null
                                    ? NetworkImage(
                                        widget.booking['userProfileImage'],
                                      )
                                    : null,
                                backgroundColor: Color(0xFF1E40AF),
                                child:
                                    widget.booking['userProfileImage'] == null
                                    ? Icon(Icons.person, color: Colors.white)
                                    : null,
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.booking['userName'] ??
                                          'Unknown User',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      'Tap for details',
                                      style: TextStyle(
                                        color: Colors.grey[600],
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.green,
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: Text(
                                  '₱${widget.booking['fare']?.toStringAsFixed(0) ?? '0'}',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Icon(
                                _isBottomSheetExpanded
                                    ? Icons.keyboard_arrow_down
                                    : Icons.keyboard_arrow_up,
                                color: Colors.grey[600],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Expanded Content
                  if (_isBottomSheetExpanded)
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Divider(),

                            // Contact Information
                            _buildDetailRow(
                              Icons.phone,
                              'Phone',
                              widget.booking['userPhone'] ?? 'No phone number',
                              onTap: () {
                                // TODO: Implement phone call functionality
                              },
                            ),

                            SizedBox(height: 16),

                            // Trip Details
                            _buildDetailRow(
                              Icons.location_on,
                              'Pickup Location',
                              widget.booking['pickupLocation'] ??
                                  'Unknown location',
                            ),

                            SizedBox(height: 12),

                            _buildDetailRow(
                              Icons.flag,
                              'Destination',
                              widget.booking['destination'] ??
                                  'Unknown destination',
                            ),

                            SizedBox(height: 16),

                            // Payment Details
                            _buildDetailRow(
                              Icons.payment,
                              'Payment Method',
                              widget.booking['paymentMethod']?.toUpperCase() ??
                                  'CASH',
                            ),

                            SizedBox(height: 16),

                            // Fare Breakdown with Commission
                            Builder(
                              builder: (context) {
                                final fullFare = (widget.booking['fare'] ?? 0.0)
                                    .toDouble();
                                final commissionRate =
                                    widget.booking['commissionRateValue'] !=
                                        null
                                    ? (widget.booking['commissionRateValue']
                                              as num)
                                          .toDouble()
                                    : _commissionRate;
                                final commissionFee =
                                    (widget.booking['commissionFee'] ??
                                            fullFare * commissionRate)
                                        .toDouble();
                                final driverEarnings = fullFare - commissionFee;

                                return Container(
                                  padding: EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      // ELLIECODE — driver sees only take-home pay;
                                      // the XICAR commission is shown only in
                                      // booking history.
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            'Your Earnings',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                          Text(
                                            '₱${driverEarnings.toStringAsFixed(2)}',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),

                            if (widget.booking['notes']?.isNotEmpty ==
                                true) ...[
                              SizedBox(height: 12),
                              _buildDetailRow(
                                Icons.note,
                                'Notes',
                                widget.booking['notes'],
                              ),
                            ],

                            SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(
    IconData icon,
    String label,
    String value, {
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Color(0xFF1E40AF).withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 20, color: Color(0xFF1E40AF)),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey[400]),
        ],
      ),
    );
  }
}
