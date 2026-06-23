import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart' as geo;

class BookingPreviewPage extends StatefulWidget {
  final Map<String, dynamic> booking;
  final VoidCallback onAccept;

  const BookingPreviewPage({
    super.key,
    required this.booking,
    required this.onAccept,
  });

  @override
  _BookingPreviewPageState createState() => _BookingPreviewPageState();
}

class _BookingPreviewPageState extends State<BookingPreviewPage> {
  MapboxMap? mapboxMap;
  final String mapboxApiKey = 'pk.eyJ1IjoiZWxsaWUxMiIsImEiOiJjbWdicWR4NTUxNjk4Mmlxd2R6djkzY3l3In0.FdjMzzBOidceAcf5Dt_MkQ';
  List<Map<String, dynamic>> _routeCoordinates = [];
  bool _isLoadingRoute = true;
  double? _driverLat;
  double? _driverLng;

  @override
  void initState() {
    super.initState();
    _loadRoute();
  }

  Future<void> _loadRoute() async {
    try {
      final pickupLat = widget.booking['pickupLatitude'];
      final pickupLng = widget.booking['pickupLongitude'];
      final destLat = widget.booking['destinationLatitude'];
      final destLng = widget.booking['destinationLongitude'];
      
      if (pickupLat == null || pickupLng == null || destLat == null || destLng == null) {
        setState(() {
          _isLoadingRoute = false;
        });
        return;
      }

      // Get route from Mapbox Directions API
      final pickupLngDouble = pickupLng.toDouble();
      final pickupLatDouble = pickupLat.toDouble();
      final destLngDouble = destLng.toDouble();
      final destLatDouble = destLat.toDouble();
      
      final url = 'https://api.mapbox.com/directions/v5/mapbox/driving/$pickupLngDouble,$pickupLatDouble;$destLngDouble,$destLatDouble?geometries=geojson&access_token=$mapboxApiKey';
      
      final response = await http.get(Uri.parse(url));
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final routes = data['routes'] as List;
        
        if (routes.isNotEmpty) {
          final route = routes[0];
          final geometry = route['geometry'];
          final coordinates = geometry['coordinates'] as List;
          
          setState(() {
            _routeCoordinates = coordinates.map((coord) => {
              'longitude': coord[0].toDouble(),
              'latitude': coord[1].toDouble(),
            }).toList();
            // Route loaded successfully
            _isLoadingRoute = false;
          });
          
          _addRouteToMap();
        }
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

    final pickupLat = widget.booking['pickupLatitude'];
    final pickupLng = widget.booking['pickupLongitude'];
    final destLat = widget.booking['destinationLatitude'];
    final destLng = widget.booking['destinationLongitude'];

    if (pickupLat != null && pickupLng != null && destLat != null && destLng != null) {
      // Add driver's current location marker
      try {
        geo.Position? driverPos = await geo.Geolocator.getLastKnownPosition();
        driverPos ??= await geo.Geolocator.getCurrentPosition(
          desiredAccuracy: geo.LocationAccuracy.high,
        );
        _driverLat = driverPos.latitude;
        _driverLng = driverPos.longitude;
        await _addMarker(
          driverPos.latitude,
          driverPos.longitude,
          'driver',
          Color(0xFF1E40AF),
        );
            } catch (e) {
      }

      // Add pickup marker
      await _addMarker(
        pickupLat.toDouble(),
        pickupLng.toDouble(),
        'pickup',
        Colors.green,
      );

      // Add destination marker
      await _addMarker(
        destLat.toDouble(),
        destLng.toDouble(),
        'destination',
        Colors.red,
      );

      // Fit map to show both points
      await _fitMapToBounds();
    }
  }

  Future<void> _addMarker(double lat, double lng, String id, Color color) async {
    try {
      // Add a large colored circle
      await mapboxMap?.annotations.createCircleAnnotationManager().then((manager) async {
        final circleOptions = CircleAnnotationOptions(
          geometry: Point(coordinates: Position(lng, lat)),
          circleRadius: 12.0,
          circleColor: color.value,
          circleStrokeWidth: 3.0,
          circleStrokeColor: Colors.white.value,
          circleOpacity: 1.0,
        );
        await manager.create(circleOptions);
      });

      // Add text label on top
      await mapboxMap?.annotations.createPointAnnotationManager().then((manager) async {
        final textOptions = PointAnnotationOptions(
          geometry: Point(coordinates: Position(lng, lat)),
          textField: id == 'pickup' ? 'P' : id == 'destination' ? 'D' : 'Y',
          textSize: 13.0,
          textColor: Colors.white.value,
          textAnchor: TextAnchor.CENTER,
        );
        await manager.create(textOptions);
      });
    } catch (e) {
    }
  }

  Future<void> _addStopMarker(double lat, double lng) async {
    try {
      await mapboxMap?.annotations.createCircleAnnotationManager().then((manager) async {
        final circleOptions = CircleAnnotationOptions(
          geometry: Point(coordinates: Position(lng, lat)),
          circleRadius: 10.0,
          circleColor: Color(0xFFF59E0B).value,
          circleStrokeWidth: 3.0,
          circleStrokeColor: Colors.white.value,
          circleOpacity: 1.0,
        );
        await manager.create(circleOptions);
      });
      await mapboxMap?.annotations.createPointAnnotationManager().then((manager) async {
        final textOptions = PointAnnotationOptions(
          geometry: Point(coordinates: Position(lng, lat)),
          textField: 'S',
          textSize: 12.0,
          textColor: Colors.white.value,
          textAnchor: TextAnchor.CENTER,
        );
        await manager.create(textOptions);
      });
    } catch (e) {
    }
  }

  Future<void> _fitMapToBounds() async {
    final pickupLat = widget.booking['pickupLatitude'];
    final pickupLng = widget.booking['pickupLongitude'];
    final destLat = widget.booking['destinationLatitude'];
    final destLng = widget.booking['destinationLongitude'];

    if (pickupLat == null || pickupLng == null || destLat == null || destLng == null) return;

    final pickupLatDouble = pickupLat.toDouble();
    final pickupLngDouble = pickupLng.toDouble();
    final destLatDouble = destLat.toDouble();
    final destLngDouble = destLng.toDouble();

    final allLats = [pickupLatDouble, destLatDouble];
    final allLngs = [pickupLngDouble, destLngDouble];
    if (_driverLat != null && _driverLng != null) {
      allLats.add(_driverLat!);
      allLngs.add(_driverLng!);
    }

    final minLat = allLats.reduce((a, b) => a < b ? a : b);
    final maxLat = allLats.reduce((a, b) => a > b ? a : b);
    final minLng = allLngs.reduce((a, b) => a < b ? a : b);
    final maxLng = allLngs.reduce((a, b) => a > b ? a : b);

    try {
      await mapboxMap?.flyTo(
        CameraOptions(
          center: Point(coordinates: Position((minLng + maxLng) / 2, (minLat + maxLat) / 2)),
          zoom: 12.0,
        ),
        MapAnimationOptions(duration: 1000),
      );
    } catch (e) {
    }
  }

  Future<void> _addRouteToMap() async {
    if (mapboxMap == null || _routeCoordinates.isEmpty) return;

    try {
      // Create line coordinates for the route
      final lineCoordinates = _routeCoordinates
          .map((coord) => Position(coord['longitude']!, coord['latitude']!))
          .toList();

      await mapboxMap?.annotations.createPolylineAnnotationManager().then((manager) async {
        final polylineAnnotationOptions = PolylineAnnotationOptions(
          geometry: LineString(coordinates: lineCoordinates),
          lineColor: Colors.blue.value,
          lineWidth: 4.0,
        );
        await manager.create(polylineAnnotationOptions);
      });
    } catch (e) {
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Booking Preview'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
          // Map taking full screen
          MapWidget(
            key: ValueKey("previewMap"),
            onMapCreated: _onMapCreated,
          ),
          
          // Loading overlay
          if (_isLoadingRoute)
            Container(
              color: Colors.black26,
              child: Center(
                child: CircularProgressIndicator(
                  color: Color(0xFF1E40AF),
                ),
              ),
            ),
          
          // Action Buttons at bottom
          Positioned(
            bottom: 20,
            left: 20,
            right: 20,
            child: Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        side: BorderSide(color: Color(0xFF1E40AF)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        'Back',
                        style: TextStyle(
                          color: Color(0xFF1E40AF),
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onAccept();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF1E40AF),
                        padding: EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        'Accept Booking',
                        style: TextStyle(
                          color: Colors.white,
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
        ],
      ),
    );
  }
}