import 'package:flutter/material.dart';
import 'services/theme_service.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'map_screen.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'config/api_config.dart';

class RoutePreviewScreen extends StatefulWidget {
  final LocationData pickupLocation;
  final LocationData destinationLocation;
  final String pickupAddress;
  final String destinationAddress;

  const RoutePreviewScreen({
    super.key,
    required this.pickupLocation,
    required this.destinationLocation,
    required this.pickupAddress,
    required this.destinationAddress,
  });

  @override
  State<RoutePreviewScreen> createState() => _RoutePreviewScreenState();
}

class _RoutePreviewScreenState extends State<RoutePreviewScreen> {
  GoogleMapController? _mapController;
  bool _isLoadingRoute = true;
  String? _duration;
  String? _distance;
  List<LatLng> _routeCoordinates = [];
  bool _isSummaryExpanded = true;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};

  final String _googleMapsApiKey = 'AIzaSyClYJ51PzDwEL-A6RFNyyGlYFzLRGtlc_A';

  @override
  void initState() {
    super.initState();
    _initializeMarkers();
    _fetchRoute();
  }

  void _initializeMarkers() {
    _markers = {
      Marker(
        markerId: const MarkerId('pickup'),
        position: LatLng(
          widget.pickupLocation.latitude,
          widget.pickupLocation.longitude,
        ),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: InfoWindow(title: 'Pickup', snippet: widget.pickupAddress),
      ),
      Marker(
        markerId: const MarkerId('destination'),
        position: LatLng(
          widget.destinationLocation.latitude,
          widget.destinationLocation.longitude,
        ),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        infoWindow: InfoWindow(title: 'Destination', snippet: widget.destinationAddress),
      ),
    };
  }

  Future<void> _fetchRoute() async {
    
    try {
      final origin = '${widget.pickupLocation.latitude},${widget.pickupLocation.longitude}';
      final destination = '${widget.destinationLocation.latitude},${widget.destinationLocation.longitude}';
      
      
      final url = Uri.parse(
        ApiConfig.getDirectionsUrl(origin: origin, destination: destination)
      );

      final response = await http.get(url, headers: {'x-api-key': ApiConfig.API_SECRET_KEY}).timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          throw Exception('Request timeout - please check your internet connection');
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['success'] == true && data['routes'] != null && data['routes'].isNotEmpty) {
          final route = data['routes'][0];
          
          // Get route polyline
          final polylineString = route['overview_polyline']['points'];
          _routeCoordinates = _decodePolyline(polylineString);
          
          // Get duration and distance from legs
          final leg = route['legs'][0];
          final durationSeconds = leg['duration']['value'] as int;
          final distanceMeters = leg['distance']['value'] as int;
          
          
          if (mounted) {
            setState(() {
              _duration = _formatDuration(durationSeconds);
              _distance = _formatDistance(distanceMeters.toDouble());
              _isLoadingRoute = false;
              
              // Add polyline to map
              _polylines = {
                Polyline(
                  polylineId: const PolylineId('route'),
                  points: _routeCoordinates,
                  color: ThemeService.primary,
                  width: 5,
                  patterns: [],
                ),
              };
            });
            
            // Fit bounds after route is loaded
            _fitBoundsToRoute();
          }
        } else {
          if (mounted) {
            setState(() {
              _isLoadingRoute = false;
              _duration = "N/A";
              _distance = "N/A";
            });
          }
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoadingRoute = false;
            _duration = "Error";
            _distance = "Error";
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingRoute = false;
          _duration = "Error";
          _distance = "Error";
        });
      }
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

  String _formatDuration(int seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) {
      return '$minutes min';
    } else {
      final hours = (minutes / 60).floor();
      final remainingMinutes = minutes % 60;
      return '$hours hr $remainingMinutes min';
    }
  }

  String _formatDistance(double meters) {
    final km = meters / 1000;
    if (km < 1) {
      return '${meters.round()} m';
    } else {
      return '${km.toStringAsFixed(1)} km';
    }
  }

  void _fitBoundsToRoute() async {
    if (_mapController == null || _routeCoordinates.isEmpty) return;

    try {
      // Calculate bounds
      double minLat = _routeCoordinates[0].latitude;
      double maxLat = _routeCoordinates[0].latitude;
      double minLng = _routeCoordinates[0].longitude;
      double maxLng = _routeCoordinates[0].longitude;

      for (var point in _routeCoordinates) {
        if (point.latitude < minLat) minLat = point.latitude;
        if (point.latitude > maxLat) maxLat = point.latitude;
        if (point.longitude < minLng) minLng = point.longitude;
        if (point.longitude > maxLng) maxLng = point.longitude;
      }

      final bounds = LatLngBounds(
        southwest: LatLng(minLat, minLng),
        northeast: LatLng(maxLat, maxLng),
      );

      await _mapController!.animateCamera(
        CameraUpdate.newLatLngBounds(bounds, 80), // 80px padding
      );
    } catch (e) {
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Google Map - Full screen
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(
                widget.pickupLocation.latitude,
                widget.pickupLocation.longitude,
              ),
              zoom: 12.0,
            ),
            markers: _markers,
            polylines: _polylines,
            mapType: MapType.normal,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            onMapCreated: (GoogleMapController controller) {
              _mapController = controller;
              
              // Fit bounds after map is created if route is already loaded
              if (_routeCoordinates.isNotEmpty) {
                Future.delayed(const Duration(milliseconds: 500), () {
                  _fitBoundsToRoute();
                });
              }
            },
          ),

          // Top bar with back button
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 10,
                left: 16,
                right: 16,
                bottom: 10,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.pop(context),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 16),
                  const Text(
                    'Route Preview',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Collapsible Route info card at bottom
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _isSummaryExpanded = !_isSummaryExpanded;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
                constraints: BoxConstraints(
                  minHeight: 80,
                  maxHeight: _isSummaryExpanded ? MediaQuery.of(context).size.height * 0.6 : 80,
                ),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(20),
                    topRight: Radius.circular(20),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 10,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Drag handle / Collapse indicator
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 12),
                      
                      // Summary header (always visible)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _isSummaryExpanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up,
                                color: Colors.grey[600],
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Trip Summary',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.grey[800],
                                ),
                              ),
                            ],
                          ),
                          if (!_isSummaryExpanded && _duration != null && _distance != null)
                            Row(
                              children: [
                              Icon(Icons.access_time, color: ThemeService.c600, size: 16),
                              const SizedBox(width: 4),
                              Text(
                                _duration!,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: ThemeService.c600,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Icon(Icons.straighten, color: ThemeService.c600, size: 16),
                              const SizedBox(width: 4),
                              Text(
                                _distance!,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: ThemeService.c600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),

                      // Expanded content
                      if (_isSummaryExpanded) ...[
                        const SizedBox(height: 16),
                        
                        // Duration and distance
                        if (_isLoadingRoute)
                          const Padding(
                            padding: EdgeInsets.all(20),
                            child: CircularProgressIndicator(),
                          )
                        else if (_duration != null && _distance != null)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.access_time, color: ThemeService.c600, size: 20),
                              const SizedBox(width: 8),
                              Text(
                                _duration!,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 24),
                              Icon(Icons.straighten, color: ThemeService.c600, size: 20),
                              const SizedBox(width: 8),
                              Text(
                                _distance!,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        const SizedBox(height: 16),
                        const Divider(),
                        const SizedBox(height: 16),

                        // Pickup location
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 12,
                              height: 12,
                              margin: const EdgeInsets.only(top: 4),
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
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Pickup',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    widget.pickupAddress,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Destination location
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 12,
                              height: 12,
                              margin: const EdgeInsets.only(top: 4),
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
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Destination',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    widget.destinationAddress,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Close button
                        SizedBox(
                          width: double.infinity,
                          child: TextButton(
                            onPressed: () {
                              Navigator.pop(context);
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: ThemeService.c700,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: const Text(
                              'Close Preview',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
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
}
