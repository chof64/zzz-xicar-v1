import 'package:flutter/material.dart';
import 'services/theme_service.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:geocoding/geocoding.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'config/api_config.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'services/booking_service.dart';
import 'services/fare_calculation_service.dart';

// Helper class to store location data
class LocationData {
  final double latitude;
  final double longitude;

  LocationData(this.latitude, this.longitude);
}

// Override for buildings where center coords confuse drivers
class _LocationOverride {
  final String name;
  final double centerLat, centerLng;
  final double entranceLat, entranceLng;
  final double radiusMeters;
  /// Lower-case substrings. The override is ONLY applied when the selected
  /// place name/address contains at least one of these keywords. This
  /// prevents nearby places (e.g. streets around SM City Iloilo) from being
  /// accidentally snapped to the mall entrance.
  final List<String> nameKeywords;
  const _LocationOverride({
    required this.name,
    required this.centerLat, required this.centerLng,
    required this.entranceLat, required this.entranceLng,
    required this.radiusMeters,
    required this.nameKeywords,
  });
}

// Google Places search result
class PlaceSearchResult {
  final String placeName;
  final String placeId;
  final double? latitude;
  final double? longitude;

  PlaceSearchResult({
    required this.placeName,
    required this.placeId,
    this.latitude,
    this.longitude,
  });
}

class MapScreen extends StatefulWidget {
  final String type;
  final LocationData? initialLocation;
  final String? initialDetails;
  final LocationData? pickupLocation; // Pickup location for fare calculation when selecting destination

  const MapScreen({super.key, required this.type, this.initialLocation, this.initialDetails, this.pickupLocation});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  LocationData? _centerLocation;
  String _locationName = 'Move map to select location';
  bool _isPlaceSelectedFromSearch = false; // Flag to prevent overwriting search selection
  bool _isFlyingTo = false; // True during programmatic camera animations
  Timer? _flyToResetTimer; // Timer to reset _isFlyingTo after animation ends
  bool _isReverseGeocoding = false; // True while fetching location name
  bool _isLocating = false; // True while fetching GPS for center button

  // Check if two places are the same based on coordinates (~50m threshold)
  bool _isSamePlace(Map<String, dynamic> p, {double? lat, double? lng, Map<String, dynamic>? other}) {
    final pLat = (p['latitude'] as num).toDouble();
    final pLng = (p['longitude'] as num).toDouble();
    final targetLat = lat ?? (other!['latitude'] as num).toDouble();
    final targetLng = lng ?? (other!['longitude'] as num).toDouble();
    // ~50m threshold (0.0005 degrees ≈ 55m at equator)
    return (pLat - targetLat).abs() < 0.0005 && (pLng - targetLng).abs() < 0.0005;
  }

  /// Wrapper for animateCamera that sets _isFlyingTo flag during animation
  /// Select a place with a known name (search, recents, favorites). Clears geocode
  /// loading so the bottom sheet does not stay stuck on skeleton placeholders.
  void _applyKnownPlaceSelection(LocationData location, String name) {
    _debounceTimer?.cancel();
    _geocodeGeneration++;
    setState(() {
      _centerLocation = location;
      _locationName = name;
      _isPlaceSelectedFromSearch = true;
      _isReverseGeocoding = false;
    });
  }

  void _animateToLocation(LatLng target, {double zoom = 16.0, int durationMs = 1000}) {
    _flyToResetTimer?.cancel();
    _isFlyingTo = true;
    _googleMapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: target, zoom: zoom),
      ),
    );
    _flyToResetTimer = Timer(Duration(milliseconds: durationMs + 200), () {
      _isFlyingTo = false;
    });
  }
  final LocationData _initialPosition = LocationData(14.5995, 120.9842);
  Timer? _debounceTimer;
  Timer? _searchDebounceTimer; // Debounce for place search (reduces API billing)
  // Billing controls: don't hit search APIs until the user has typed enough,
  // and wait until they pause typing. Tunable per client cost requirements.
  static const int _minSearchChars = 3; // Require at least 3 characters
  static const Duration _searchDebounce = Duration(seconds: 2); // Wait 2s idle
  GoogleMapController? _googleMapController;
  final TextEditingController _searchController = TextEditingController();
  List<PlaceSearchResult> _searchResults = [];
  bool _isSearching = false;
  bool _isFetchingPlaceDetails = false; // Loading when user taps a search result
  int _searchGeneration = 0; // Increment on each search to ignore stale responses
  int _geocodeGeneration = 0; // Increment on each geocode to ignore stale responses
  bool _isSearchBarFocused = false;
  String? _placesSessionToken; // Session token — groups all keystrokes + place details into 1 billable call
  final FocusNode _searchFocusNode = FocusNode();
  String _pickupDetails = ''; // Store pickup details/instructions
  String? _lastOverrideName; // Name of the place if location was overridden
  
  // Recent and Favorites
  bool _showRecentsAndFavorites = false;
  String _selectedTab = 'recent'; // 'recent' or 'favorites'
  List<Map<String, dynamic>> _recentPlaces = [];
  List<Map<String, dynamic>> _favoritePlaces = [];
  bool _isLoadingPlaces = false;
  Set<Marker> _favoriteMarkers = {};

  @override
  void initState() {
    super.initState();
    _centerLocation = widget.initialLocation ?? _initialPosition;
    _pickupDetails = widget.initialDetails ?? ''; // Initialize with existing details
    
    // Load saved places
    _loadSavedPlaces();
    
    // Always try to get current location for initial positioning
    _getCurrentLocation();
    
    if (_centerLocation != null && widget.initialLocation != null) {
      _updateLocationName(_centerLocation!);
    }
    
    // Listen to focus changes
    _searchFocusNode.addListener(() {
      setState(() {
        _isSearchBarFocused = _searchFocusNode.hasFocus;
        // Show recents/favorites when search bar is focused and empty
        _showRecentsAndFavorites = _searchFocusNode.hasFocus && _searchController.text.isEmpty;
      });
    });
    
    // Listen to search text changes
    _searchController.addListener(() {
      setState(() {
        _showRecentsAndFavorites = _searchFocusNode.hasFocus && _searchController.text.isEmpty;
      });
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchDebounceTimer?.cancel();
    _flyToResetTimer?.cancel();
    _googleMapController?.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _getCurrentLocation({bool fromButton = false}) async {
    if (fromButton) setState(() => _isLocating = true);
    try {
      bool serviceEnabled = await geo.Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      geo.LocationPermission permission = await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
        if (permission == geo.LocationPermission.denied) return;
      }

      if (permission == geo.LocationPermission.deniedForever) return;

      geo.Position? position;
      try {
        position = await geo.Geolocator.getCurrentPosition(
          desiredAccuracy: geo.LocationAccuracy.medium,
        ).timeout(const Duration(seconds: 5));
      } catch (_) {
        // Timeout or error — fall back to last known position
        position = await geo.Geolocator.getLastKnownPosition();
      }

      if (position == null) return;

      LocationData currentLocation = LocationData(position.latitude, position.longitude);
      
      if (fromButton) {
        // Button tap: always center on current location
        _isPlaceSelectedFromSearch = false;
        setState(() {
          _centerLocation = currentLocation;
        });
        _animateToLocation(
          LatLng(currentLocation.latitude, currentLocation.longitude),
          zoom: 15.0,
        );
        _updateLocationName(currentLocation);
      } else {
        // initState: only center if no initial location was provided
        if (widget.initialLocation == null) {
          setState(() {
            _centerLocation = currentLocation;
          });
          _animateToLocation(
            LatLng(currentLocation.latitude, currentLocation.longitude),
            zoom: 15.0,
          );
        }
      }
    } finally {
      if (fromButton && mounted) setState(() => _isLocating = false);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SEARCH — Nominatim first (free, returns lat/lng), Google as fallback
  // ─────────────────────────────────────────────────────────────────────────

  /// Turns a verbose Nominatim display_name into a concise label:
  /// e.g. "SM City Iloilo, Benigno Aquino Avenue, Mandurriao, Iloilo City, 5000, Philippines"
  ///   → "SM City Iloilo, Mandurriao, Iloilo City"
  String _formatNominatimName(Map<String, dynamic> hit) {
    final addr = hit['address'] as Map<String, dynamic>? ?? {};
    // Prefer a meaningful name from the address object
    final name = (hit['name'] as String?)?.trim() ?? '';
    final road = (addr['road'] as String?)?.trim() ?? '';
    final suburb = (addr['suburb'] as String? ?? addr['village'] as String? ?? addr['hamlet'] as String?)?.trim() ?? '';
    final city = (addr['city'] as String? ?? addr['town'] as String? ?? addr['municipality'] as String?)?.trim() ?? '';
    final province = (addr['province'] as String? ?? addr['state'] as String?)?.trim() ?? '';

    final parts = <String>[];
    if (name.isNotEmpty) parts.add(name);
    if (road.isNotEmpty && road != name) parts.add(road);
    if (suburb.isNotEmpty && !parts.contains(suburb)) parts.add(suburb);
    if (city.isNotEmpty && !parts.contains(city)) parts.add(city);
    if (parts.length < 3 && province.isNotEmpty && !parts.contains(province)) parts.add(province);

    if (parts.isEmpty) {
      // Last resort: take the first 3 segments of display_name
      final raw = (hit['display_name'] as String? ?? '').split(',');
      return raw.take(3).map((s) => s.trim()).join(', ');
    }
    return parts.join(', ');
  }

  /// Debounced entry point for the search field. Keeps Google/OSM API calls
  /// down by (1) only searching once the user has typed [_minSearchChars]+
  /// characters and (2) waiting [_searchDebounce] of idle time before firing,
  /// so a burst of keystrokes results in a single billed request.
  void _onSearchChanged(String query) {
    _searchDebounceTimer?.cancel();
    final trimmed = query.trim();

    // Cleared field — reset immediately, no API call.
    if (trimmed.isEmpty) {
      _searchLocation('');
      return;
    }

    // Below the minimum length: show nothing and don't hit any API.
    if (trimmed.length < _minSearchChars) {
      _searchGeneration++; // invalidate any in-flight request
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    // Show a spinner immediately for responsiveness, but defer the actual
    // network request until typing pauses.
    setState(() => _isSearching = true);
    _searchDebounceTimer = Timer(_searchDebounce, () {
      _searchLocation(query);
    });
  }

  Future<void> _searchLocation(String query) async {
    if (query.isEmpty) {
      _searchGeneration++;
      setState(() {
        _searchResults = [];
        _isSearching = false;
        _placesSessionToken = null; // Reset session on clear
      });
      return;
    }

    // Session token for Google fallback — generated lazily on first use
    _placesSessionToken ??= const Uuid().v4();

    _searchGeneration++;
    final currentGeneration = _searchGeneration;

    setState(() => _isSearching = true);

    try {
      // ── Step 1: Nominatim (OpenStreetMap) — free, returns lat/lng directly ──
      List<PlaceSearchResult> results = [];

      try {
        final nomUrl = Uri.parse(
          ApiConfig.getNominatimSearchUrl(
            query: query,
            lat: _centerLocation?.latitude,
            lng: _centerLocation?.longitude,
          ),
        );
        final nomResponse = await http.get(nomUrl, headers: {
          // Nominatim policy requires a descriptive User-Agent
          'User-Agent': 'XicarApp/1.0 (support@xicar.net)',
          'Accept-Language': 'en',
        });

        if (currentGeneration != _searchGeneration) return;

        if (nomResponse.statusCode == 200) {
          final body = json.decode(nomResponse.body);
          final hits = (body['results'] as List?) ?? [];
          for (final hit in hits) {
            final coords = hit['coordinates'] as Map<String, dynamic>?;
            final lat = (coords?['lat'] as num?)?.toDouble();
            final lng = (coords?['lon'] as num?)?.toDouble();
            if (lat == null || lng == null) continue;
            results.add(PlaceSearchResult(
              placeName: _formatNominatimName(hit as Map<String, dynamic>),
              placeId: 'osm:${hit['osm_type']}:${hit['osm_id']}',
              latitude: lat,
              longitude: lng,
            ));
          }
        }
      } catch (_) {}

      if (currentGeneration != _searchGeneration) return;

      // ── Step 2: Google Places Autocomplete fallback (only if Nominatim sparse) ──
      if (results.length < 3) {
        try {
          final googleUrl = Uri.parse(
            ApiConfig.getPlacesAutocompleteUrl(
              input: query,
              lat: _centerLocation?.latitude ?? 10.7202,
              lng: _centerLocation?.longitude ?? 122.5621,
              radius: 50000,
              country: 'ph',
              sessionToken: _placesSessionToken,
            ),
          );
          final googleResponse = await http.get(googleUrl);

          if (currentGeneration != _searchGeneration) return;

          if (googleResponse.statusCode == 200) {
            final data = json.decode(googleResponse.body);
            if (data['status'] == 'OK' && data['predictions'] != null) {
              final existingNames = results.map((r) => r.placeName.toLowerCase()).toSet();
              for (final p in data['predictions'] as List) {
                final name = (p['description'] ?? 'Unknown location') as String;
                // Deduplicate against Nominatim results
                if (!existingNames.contains(name.toLowerCase())) {
                  results.add(PlaceSearchResult(
                    placeName: name,
                    placeId: p['place_id'] as String,
                    // No lat/lng — will trigger Place Details call on tap
                  ));
                  existingNames.add(name.toLowerCase());
                }
              }
            }
          }
        } catch (_) {}
      }

      if (currentGeneration != _searchGeneration) return;

      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
    } catch (e) {
      if (currentGeneration == _searchGeneration) {
        setState(() {
          _searchResults = [];
          _isSearching = false;
        });
      }
    }
  }
  
  // ====================================
  // KNOWN LOCATION OVERRIDES
  // ====================================
  // Some large buildings (malls, airports, etc.) have their Google Maps marker
  // at the center of the building, which confuses drivers. This maps known
  // building-center coordinates to their entrance / drop-off area.
  static const List<_LocationOverride> _locationOverrides = [
    _LocationOverride(
      name: 'SM City Iloilo',
      centerLat: 10.7144, centerLng: 122.5510,
      // Drop-off area on Benigno Aquino Ave, just outside the mall entrance
      entranceLat: 10.7130, entranceLng: 122.5515,
      radiusMeters: 300,
      nameKeywords: ['sm city iloilo', 'sm iloilo'],
    ),
  ];

  /// Snap coordinates to the entrance if they fall inside a known building
  /// zone AND the selected place name matches the override's keywords.
  /// Pass the place name/address that the user actually selected — without
  /// a name match we won't override (prevents neighboring addresses from
  /// being incorrectly snapped).
  LocationData _applyLocationOverride(LocationData loc, {String? name}) {
    final lname = (name ?? '').toLowerCase();
    for (final override in _locationOverrides) {
      // Name guard: the selected place must clearly be this building.
      final nameMatches =
          override.nameKeywords.any((kw) => lname.contains(kw));
      if (!nameMatches) continue;
      final dLat = loc.latitude - override.centerLat;
      final dLng = loc.longitude - override.centerLng;
      // Rough meter conversion at ~10°N: 1° lat ≈ 111,320 m, 1° lng ≈ 109,640 m
      final distSqM = ((dLat * 111320) * (dLat * 111320) +
                       (dLng * 109640) * (dLng * 109640));
      final radiusSq = override.radiusMeters * override.radiusMeters;
      if (distSqM < radiusSq) {
        return LocationData(override.entranceLat, override.entranceLng);
      }
    }
    return loc;
  }

  // Get place details to retrieve lat/lng (direct Google API).
  // Passing the session token here completes the billing session — Google
  // charges ONE session fee instead of per-request fees for all the preceding
  // autocomplete calls. The token must be cleared after this call.
  Future<LocationData?> _getPlaceDetails(String placeId, {String? sessionToken}) async {
    try {
      final url = Uri.parse(
        ApiConfig.getPlaceDetailsUrl(
          placeId: placeId,
          fields: 'geometry',
          sessionToken: sessionToken, // <-- Completes the session
        )
      );
      
      final response = await http.get(url);
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['status'] == 'OK' && data['result'] != null) {
          final location = data['result']['geometry']['location'];
          return LocationData(
            location['lat'].toDouble(),
            location['lng'].toDouble(),
          );
        }
      }
    } catch (e) {
    }
    return null;
  }

  Future<void> _updateLocationName(LocationData location) async {
    _geocodeGeneration++;
    final thisGeneration = _geocodeGeneration;
    
    debugPrint('[GEOCODE] #$thisGeneration START lat=${location.latitude.toStringAsFixed(6)}, lng=${location.longitude.toStringAsFixed(6)}');
    
    if (mounted) setState(() => _isReverseGeocoding = true);
    
    try {
      final url = Uri.parse(
        ApiConfig.getOsmGeocodeUrl(latlng: '${location.latitude},${location.longitude}')
      );
      
      final response = await http
          .get(url, headers: {'x-api-key': ApiConfig.API_SECRET_KEY})
          .timeout(const Duration(seconds: 12));
      if (thisGeneration != _geocodeGeneration) {
        debugPrint('[GEOCODE] #$thisGeneration STALE after OSM request (current=$_geocodeGeneration)');
        return;
      }
      
      String? conciseAddress;
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        debugPrint('[GEOCODE] #$thisGeneration status=${data['success']}, hasResult=${data['result'] != null}');

        if (data['success'] == true && data['result'] != null) {
          final firstResult = data['result'] as Map<String, dynamic>;
          debugPrint('[GEOCODE] #$thisGeneration display_name=${firstResult['display_name']}');
          final parsed = _parseOsmGeocodingResult(firstResult);
          conciseAddress = parsed.address;
          debugPrint('[GEOCODE] #$thisGeneration parsed="$conciseAddress"');
        }
      } else {
        debugPrint('[GEOCODE] #$thisGeneration HTTP ${response.statusCode}');
      }
      
      if (thisGeneration != _geocodeGeneration) {
        debugPrint('[GEOCODE] #$thisGeneration STALE before setState (current=$_geocodeGeneration)');
        return;
      }
      
      if (conciseAddress != null && conciseAddress.isNotEmpty && mounted) {
        debugPrint('[GEOCODE] #$thisGeneration FINAL="$conciseAddress"');
        setState(() {
          _locationName = conciseAddress!;
        });
        return;
      }
      
      // Fallback to OS geocoder
      List<Placemark> placemarks = await placemarkFromCoordinates(
        location.latitude,
        location.longitude,
      ).timeout(
        const Duration(seconds: 8),
        onTimeout: () => <Placemark>[],
      );
      if (thisGeneration != _geocodeGeneration) return; // Stale
      
      if (placemarks.isNotEmpty) {
        Placemark place = placemarks.first;
        List<String> addressParts = [];
        
        bool nameIsValid = place.name != null && 
            place.name!.isNotEmpty && 
            !RegExp(r'^[\d\.\-,\s]+$').hasMatch(place.name!);
        
        if (place.street != null && place.street!.isNotEmpty && 
            !RegExp(r'^[\d\.\-,\s]+$').hasMatch(place.street!)) {
          addressParts.add(place.street!);
        } else if (nameIsValid && place.name != place.street) {
          addressParts.add(place.name!);
        }
        
        if (place.subLocality != null && place.subLocality!.isNotEmpty &&
            !addressParts.contains(place.subLocality)) {
          addressParts.add(place.subLocality!);
        }
        
        if (place.locality != null && place.locality!.isNotEmpty &&
            !addressParts.contains(place.locality)) {
          addressParts.add(place.locality!);
        }
        
        if (addressParts.length < 2 && place.administrativeArea != null && 
            place.administrativeArea!.isNotEmpty) {
          addressParts.add(place.administrativeArea!);
        }
        
        String address = addressParts.join(', ');
        
        if (mounted) {
          setState(() {
            _locationName = address.isNotEmpty ? address : 'Location found';
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _locationName = 'Location found';
          });
        }
      }
    } catch (e) {
      debugPrint('[GEOCODE] #$thisGeneration ERROR: $e');
      if (thisGeneration != _geocodeGeneration) return;
      if (mounted) {
        setState(() {
          _locationName = 'Location found';
        });
      }
    } finally {
      if (thisGeneration == _geocodeGeneration && mounted) {
        debugPrint('[GEOCODE] #$thisGeneration DONE, clearing loading');
        setState(() => _isReverseGeocoding = false);
      }
    }
  }

  /// Parse a single OSM/Nominatim Geocoding result into a concise address string.
  /// Returns a record: (address, hasStreetLevel) where hasStreetLevel means
  /// we found a specific street-level detail (road, amenity, shop, etc.).
  ({String? address, bool hasStreetLevel}) _parseOsmGeocodingResult(Map<String, dynamic> result) {
    final addressMap = result['address'] as Map<String, dynamic>? ?? {};

    String? establishment = addressMap['amenity'] ?? 
                            addressMap['building'] ?? 
                            addressMap['shop'] ?? 
                            addressMap['tourism'] ?? 
                            addressMap['historic'] ?? 
                            addressMap['office'] ?? 
                            addressMap['industrial'];
    String? houseNumber = addressMap['house_number'];
    String? route = addressMap['road'] ?? 
                    addressMap['pedestrian'] ?? 
                    addressMap['footway'] ?? 
                    addressMap['cycleway'] ?? 
                    addressMap['path'];
    String? neighborhood = addressMap['neighbourhood'] ?? 
                           addressMap['suburb'];
    String? sublocality = addressMap['city_district'] ?? 
                          addressMap['subdistrict'] ?? 
                          addressMap['quarter'];
    String? locality = addressMap['city'] ?? 
                       addressMap['town'] ?? 
                       addressMap['village'] ?? 
                       addressMap['municipality'];

    final bool hasStreetLevel = establishment != null || route != null;

    List<String> parts = [];
    if (establishment != null) {
      parts.add(establishment);
    } else if (route != null) {
      parts.add(houseNumber != null ? '$houseNumber $route' : route);
    } else if (neighborhood != null) {
      parts.add(neighborhood);
    }
    
    if (sublocality != null && !parts.contains(sublocality)) {
      parts.add(sublocality);
    }
    if (locality != null && !parts.contains(locality)) {
      parts.add(locality);
    }
    
    // Fallback to display_name (cleaning up common long suffixes)
    if (!hasStreetLevel && parts.length <= 2) {
      final formatted = result['display_name'] as String? ?? '';
      if (formatted.isNotEmpty) {
        List<String> fParts = formatted.split(', ');
        if (fParts.length > 2) {
          if (fParts.last.toLowerCase().contains('philippines') || fParts.last.toLowerCase().contains('pilipinas')) {
            fParts.removeLast();
          }
          if (fParts.isNotEmpty && RegExp(r'^\d{4}$').hasMatch(fParts.last.trim())) {
            fParts.removeLast();
          }
          return (address: fParts.join(', '), hasStreetLevel: false);
        }
        return (address: formatted, hasStreetLevel: false);
      }
    }
    
    return (address: parts.isNotEmpty ? parts.join(', ') : null, hasStreetLevel: hasStreetLevel);
  }

  // Load saved places from Firestore
  Future<void> _loadSavedPlaces() async {
    setState(() => _isLoadingPlaces = true);
    
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      
      final doc = await FirebaseFirestore.instance
          .collection('savedPlaces')
          .doc(user.uid)
          .get();
      
      if (doc.exists) {
        final data = doc.data();
        setState(() {
          _recentPlaces = List<Map<String, dynamic>>.from(data?['recent'] ?? []);
          _favoritePlaces = List<Map<String, dynamic>>.from(data?['favorites'] ?? []);
        });
      }
    } finally {
      setState(() => _isLoadingPlaces = false);
      _buildFavoriteMarkers();
    }
  }

  /// Create a custom star marker with label as a BitmapDescriptor
  Future<BitmapDescriptor> _createStarMarkerBitmap(String label) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final dpr = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
    
    // Measure text width
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: 11 * dpr,
          fontWeight: FontWeight.w600,
          color: const Color(0xFFEA580C),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    
    final starSize = 16 * dpr;
    final padding = 6 * dpr;
    final gap = 3 * dpr;
    final totalWidth = starSize + gap + textPainter.width + padding * 2;
    final totalHeight = (starSize > textPainter.height ? starSize : textPainter.height) + padding * 2;
    
    // Draw subtle shadow only (no background, no border - clean like Grab)
    final shadowPaint = Paint()
      ..color = Colors.black.withOpacity(0.08)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2 * dpr);
    
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 2 * dpr, totalWidth, totalHeight),
      Radius.circular(8 * dpr),
    );
    canvas.drawRRect(rect.shift(Offset(0, 1 * dpr)), shadowPaint);
    // White pill background for readability
    canvas.drawRRect(rect, Paint()..color = Colors.white.withOpacity(0.92));
    
    // Draw star icon
    final starX = padding;
    final starY = 2 * dpr + (totalHeight - starSize) / 2;
    final starPath = Path();
    final cx = starX + starSize / 2;
    final cy = starY + starSize / 2;
    final outerR = starSize / 2;
    final innerR = outerR * 0.4;
    for (int i = 0; i < 5; i++) {
      final outerAngle = (i * 72 - 90) * 3.14159265 / 180;
      final innerAngle = ((i * 72) + 36 - 90) * 3.14159265 / 180;
      if (i == 0) {
        starPath.moveTo(cx + outerR * math.cos(outerAngle), cy + outerR * math.sin(outerAngle));
      } else {
        starPath.lineTo(cx + outerR * math.cos(outerAngle), cy + outerR * math.sin(outerAngle));
      }
      starPath.lineTo(cx + innerR * math.cos(innerAngle), cy + innerR * math.sin(innerAngle));
    }
    starPath.close();
    canvas.drawPath(starPath, Paint()..color = const Color(0xFFF97316));
    
    // Draw label text
    textPainter.paint(
      canvas,
      Offset(starX + starSize + gap, 2 * dpr + (totalHeight - textPainter.height) / 2),
    );
    
    final picture = recorder.endRecording();
    final img = await picture.toImage(totalWidth.ceil(), (totalHeight + 4 * dpr).ceil());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    
    return BitmapDescriptor.fromBytes(byteData!.buffer.asUint8List());
  }

  /// Build markers for all favorite places
  Future<void> _buildFavoriteMarkers() async {
    if (_favoritePlaces.isEmpty) {
      setState(() => _favoriteMarkers = {});
      return;
    }
    
    final markers = <Marker>{};
    for (final place in _favoritePlaces) {
      final lat = (place['latitude'] as num).toDouble();
      final lng = (place['longitude'] as num).toDouble();
      final name = place['name'] ?? place['label'] ?? 'Favorite';
      // Truncate long names for map display
      final shortLabel = name.length > 25 ? '${name.substring(0, 23)}...' : name;
      
      final icon = await _createStarMarkerBitmap(shortLabel);
      markers.add(
        Marker(
          markerId: MarkerId('fav_${lat}_$lng'),
          position: LatLng(lat, lng),
          icon: icon,
          anchor: const Offset(0.0, 0.5),
          onTap: () {
            _animateToLocation(LatLng(lat, lng), zoom: 16.0);
            _applyKnownPlaceSelection(
              LocationData(lat, lng),
              place['name'] ?? 'Favorite',
            );
          },
        ),
      );
    }
    
    if (mounted) {
      setState(() => _favoriteMarkers = markers);
    }
  }

  // Save a place to recent (auto-called when user selects location)
  Future<void> _saveToRecent(String name, double lat, double lng) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      
      final newPlace = {
        'name': name,
        'latitude': lat,
        'longitude': lng,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      
      // Remove if already exists
      _recentPlaces.removeWhere((p) => _isSamePlace(p, lat: lat, lng: lng));
      // Add to beginning
      _recentPlaces.insert(0, newPlace);
      // Keep only last 10
      if (_recentPlaces.length > 10) {
        _recentPlaces = _recentPlaces.sublist(0, 10);
      }
      
      await FirebaseFirestore.instance
          .collection('savedPlaces')
          .doc(user.uid)
          .set({
        'recent': _recentPlaces,
        'favorites': _favoritePlaces,
      }, SetOptions(merge: true));
      
      setState(() {});
    } catch (e) {
    }
  }

  // Delete a saved place (from favorites)
  Future<void> _deleteSavedPlace(Map<String, dynamic> place) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      _favoritePlaces.removeWhere((p) => _isSamePlace(p, other: place));

      await FirebaseFirestore.instance
          .collection('savedPlaces')
          .doc(user.uid)
          .set({
        'recent': _recentPlaces,
        'favorites': _favoritePlaces,
      }, SetOptions(merge: true));

      _buildFavoriteMarkers();
      setState(() {});
    } catch (e) {
    }
  }

  // Toggle favorite status
  Future<void> _toggleFavorite(Map<String, dynamic> place) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      
      final isFavorite = _favoritePlaces.any((p) => _isSamePlace(p, other: place));
      
      if (isFavorite) {
        // Remove from favorites
        _favoritePlaces.removeWhere((p) => _isSamePlace(p, other: place));
        await _savePlacesToFirestore();
        _buildFavoriteMarkers();
        setState(() {});
      } else {
        // Show naming modal
        _showFavoriteNamingModal(place);
      }
    } catch (e) {
    }
  }

  void _showFavoriteNamingModal(Map<String, dynamic> place) {
    final nameController = TextEditingController();
    final placeName = place['name'] ?? 'Unknown location';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          padding: EdgeInsets.fromLTRB(24, 8, 24, MediaQuery.of(ctx).padding.bottom + 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 36, height: 4,
                  margin: const EdgeInsets.only(bottom: 24),
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // Title
              const Text(
                'Save place',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Color(0xFF1A1A1A), letterSpacing: -0.5),
              ),
              const SizedBox(height: 4),
              Text(
                'Give this place a name you\'ll remember',
                style: TextStyle(fontSize: 14, color: Colors.grey[500], fontWeight: FontWeight.w400),
              ),
              const SizedBox(height: 20),
              // Address preview
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.grey[50],
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.grey[100]!),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32, height: 32,
                      decoration: BoxDecoration(
                        color: Colors.grey[200],
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.location_on_rounded, size: 16, color: Colors.grey[600]),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        placeName,
                        style: TextStyle(fontSize: 13, color: Colors.grey[700], fontWeight: FontWeight.w500),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Label
              Text(
                'Label',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey[800]),
              ),
              const SizedBox(height: 8),
              // Name input
              TextField(
                controller: nameController,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  hintText: 'e.g. Home, Office, Mom\'s Place',
                  hintStyle: TextStyle(color: Colors.grey[400], fontWeight: FontWeight.w400),
                  filled: true,
                  fillColor: Colors.grey[50],
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.grey[200]!),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.grey[200]!),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: ThemeService.c600, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              // Buttons row
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.grey[700],
                          side: BorderSide(color: Colors.grey[300]!),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('Cancel', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        onPressed: () async {
                          final label = nameController.text.trim();
                          if (label.isEmpty) return;
                          Navigator.pop(ctx);
                          
                          _favoritePlaces.add({
                            'label': label,
                            'name': placeName,
                            'latitude': place['latitude'],
                            'longitude': place['longitude'],
                            'timestamp': DateTime.now().millisecondsSinceEpoch,
                          });

                          await _savePlacesToFirestore();
                          _buildFavoriteMarkers();
                          setState(() {});
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ThemeService.c600,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('Save', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _savePlacesToFirestore() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await FirebaseFirestore.instance
        .collection('savedPlaces')
        .doc(user.uid)
        .set({
      'recent': _recentPlaces,
      'favorites': _favoritePlaces,
    }, SetOptions(merge: true));
  }

  void _onCameraMove(CameraPosition position) {
    _debounceTimer?.cancel();

    final newLocation = LocationData(position.target.latitude, position.target.longitude);
    
    if (_isFlyingTo) {
      // During programmatic animation — don't overwrite _centerLocation or reverse geocode
      // Also don't increment _geocodeGeneration — the center button already started a geocode
      return;
    }
    
    _geocodeGeneration++; // Invalidate any in-flight geocode requests
    
    if (_isPlaceSelectedFromSearch) {
      // Don't overwrite the overridden/search-selected location until user actually drags
      return;
    }
    
    if (mounted) {
      setState(() {
        _centerLocation = newLocation;
        _isReverseGeocoding = true;
      });
    }
  }

  void _onCameraIdle() {
    if (_isFlyingTo || _centerLocation == null) return;
    // Don't overwrite the place name if user just selected from search/recent/favorites
    if (_isPlaceSelectedFromSearch) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      _updateLocationName(_centerLocation!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isPickup = widget.type == 'pickup';
    const accentColor = Color(0xFF0EA5E9);
    final topPadding = MediaQuery.of(context).padding.top;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // ── Map ──
          Listener(
            onPointerDown: (_) {
              _isPlaceSelectedFromSearch = false;
            },
            child: GoogleMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(
                _centerLocation?.latitude ?? _initialPosition.latitude,
                _centerLocation?.longitude ?? _initialPosition.longitude,
              ),
              zoom: 15.0,
            ),
            myLocationEnabled: true,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            markers: _favoriteMarkers,
            onMapCreated: (GoogleMapController controller) {
              _googleMapController = controller;
            },
            onCameraMove: _onCameraMove,
            onCameraIdle: _onCameraIdle,
          ),
          ),

          // ── Back button + Search bar ──
          Positioned(
            top: topPadding + 8,
            left: 16,
            right: 16,
            child: Column(
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 46,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.06),
                              blurRadius: 16,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1A1A1A), size: 22),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Search bar inline
                    Expanded(
                      child: Container(
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.06),
                              blurRadius: 16,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: accentColor.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: const Icon(Icons.search_rounded, color: accentColor, size: 18),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                focusNode: _searchFocusNode,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Color(0xFF1A1A1A)),
                                decoration: InputDecoration(
                                  hintText: isPickup ? 'Where\'s the pickup?' : 'Where to?',
                                  hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14, fontWeight: FontWeight.w400),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                onChanged: (query) {
                                  _onSearchChanged(query);
                                },
                              ),
                            ),
                            if (_searchController.text.isNotEmpty)
                              GestureDetector(
                                onTap: () {
                                  _searchController.clear();
                                  _searchLocation('');
                                },
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: Colors.grey[100],
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(Icons.close_rounded, size: 16, color: Colors.grey[500]),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // Search results dropdown
                if (_searchResults.isNotEmpty || _isSearching)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    constraints: const BoxConstraints(maxHeight: 260),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 20,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isSearching)
                            Padding(
                              padding: const EdgeInsets.all(18),
                              child: Row(
                                children: [
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: accentColor),
                                  ),
                                  const SizedBox(width: 12),
                                  Text('Searching...', style: TextStyle(fontSize: 13, color: Colors.grey[500])),
                                ],
                              ),
                            )
                          else
                            Flexible(
                              child: ListView.separated(
                                shrinkWrap: true,
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                itemCount: _searchResults.length,
                                separatorBuilder: (_, __) => Divider(height: 1, color: Colors.grey[100], indent: 58),
                                itemBuilder: (context, index) {
                                  final result = _searchResults[index];
                                  return InkWell(
                                    onTap: () async {
                                      LocationData? location;
                                      if (result.latitude != null && result.longitude != null) {
                                        location = LocationData(result.latitude!, result.longitude!);
                                        // No Place Details call needed — token consumed on next search
                                        _placesSessionToken = null;
                                      } else {
                                        // Capture and clear the token before the async gap so it
                                        // can't accidentally be reused by a concurrent search.
                                        final sessionToken = _placesSessionToken;
                                        _placesSessionToken = null; // Clear now — session is ending
                                        setState(() {
                                          _isFetchingPlaceDetails = true;
                                          _searchResults = [];
                                          _isSearchBarFocused = false;
                                        });
                                        _searchFocusNode.unfocus();
                                        location = await _getPlaceDetails(result.placeId, sessionToken: sessionToken);
                                        setState(() => _isFetchingPlaceDetails = false);
                                      }
                                      if (location != null) {
                                        location = _applyLocationOverride(location, name: result.placeName);
                                        final loc = location;
                                        await _saveToRecent(result.placeName, loc.latitude, loc.longitude);
                                        _animateToLocation(LatLng(loc.latitude, loc.longitude), zoom: 16.0);
                                        _searchGeneration++;
                                        _applyKnownPlaceSelection(loc, result.placeName);
                                        setState(() {
                                          _searchResults = [];
                                          _searchController.clear();
                                          _isSearchBarFocused = false;
                                          _showRecentsAndFavorites = false;
                                        });
                                        _searchFocusNode.unfocus();
                                        
                                        // ✅ FIX: Show fare preview modal for destination selection (fetches route distance FIRST)
                                        if ((widget.type == 'destination' || widget.type == 'stop') && _centerLocation != null) {
                                          Future.delayed(Duration(milliseconds: 500), () {
                                            _showFarePreviewModal(context, result.placeName, overrideName: _lastOverrideName);
                                          });
                                        }
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 36,
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: accentColor.withOpacity(0.08),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: const Icon(Icons.location_on_rounded, color: accentColor, size: 18),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              result.placeName,
                                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Color(0xFF1A1A1A)),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Icon(Icons.north_west_rounded, size: 14, color: Colors.grey[400]),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                // Recent & Favorites dropdown
                if (_showRecentsAndFavorites)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    constraints: const BoxConstraints(maxHeight: 380),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 20,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Tabs
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            child: Row(
                              children: [
                                _miniTab('Recent', Icons.access_time_rounded, _selectedTab == 'recent', () => setState(() => _selectedTab = 'recent')),
                                const SizedBox(width: 8),
                                _miniTab('Favorites', Icons.star_rounded, _selectedTab == 'favorites', () => setState(() => _selectedTab = 'favorites')),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: Colors.grey[100]),
                          Expanded(
                            child: _isLoadingPlaces
                                ? const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: accentColor)))
                                : _selectedTab == 'recent'
                                    ? _buildRecentList()
                                    : _buildFavoritesList(),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // ── My Location FAB ──
          Positioned(
            right: 16,
            top: 0,
            bottom: 0,
            child: Center(
              child: GestureDetector(
                onTap: _isLocating ? null : () => _getCurrentLocation(fromButton: true),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 12,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: _isLocating
                      ? Padding(
                          padding: const EdgeInsets.all(12),
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: ThemeService.c600),
                        )
                      : Icon(Icons.my_location_rounded, color: ThemeService.c600, size: 22),
                ),
              ),
            ),
          ),

          // ── Center pin ──
          if (!_isSearchBarFocused && _searchResults.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 46),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: accentColor.withOpacity(0.3),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(
                        isPickup ? Icons.person_pin_circle_rounded : Icons.flag_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    // Pin stem
                    Container(
                      width: 3,
                      height: 14,
                      decoration: BoxDecoration(
                        color: accentColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    // Pin shadow
                    Container(
                      width: 10,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // ── Loading overlay ──
          if (_isFetchingPlaceDetails)
            Container(
              color: Colors.black.withOpacity(0.3),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 24,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: CircularProgressIndicator(strokeWidth: 3, color: accentColor),
                      ),
                      const SizedBox(height: 14),
                      const Text('Getting location...', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Color(0xFF64748B))),
                    ],
                  ),
                ),
              ),
            ),

          // ── Bottom panel ──
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Handle bar
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey[300],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Location name + heart save button
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(
                            isPickup ? Icons.trip_origin_rounded : Icons.location_on_rounded,
                            color: accentColor,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _isReverseGeocoding
                                ? Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 160,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: Colors.grey[200],
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Container(
                                        width: 100,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color: Colors.grey[100],
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    _locationName,
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF1A1A1A)),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              if (_centerLocation == null) return;
                              _toggleFavorite({
                                'name': _locationName,
                                'latitude': _centerLocation!.latitude,
                                'longitude': _centerLocation!.longitude,
                              });
                            },
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: (_centerLocation != null && _favoritePlaces.any((p) => _isSamePlace(p, lat: _centerLocation!.latitude, lng: _centerLocation!.longitude)))
                                    ? Colors.red[50]
                                    : Colors.grey[100],
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                (_centerLocation != null && _favoritePlaces.any((p) => _isSamePlace(p, lat: _centerLocation!.latitude, lng: _centerLocation!.longitude)))
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 20,
                                color: (_centerLocation != null && _favoritePlaces.any((p) => _isSamePlace(p, lat: _centerLocation!.latitude, lng: _centerLocation!.longitude)))
                                    ? Colors.red[400]
                                    : Colors.grey[400],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Favorite places horizontal chips
                      if (_favoritePlaces.isNotEmpty) ...[                        SizedBox(
                          height: 36,
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: _favoritePlaces.length,
                            itemBuilder: (context, index) {
                              final place = _favoritePlaces[index];
                              final label = place['label'] ?? place['name'] ?? 'Favorite';
                              return GestureDetector(
                                onTap: () {
                                  final lat = (place['latitude'] as num).toDouble();
                                  final lng = (place['longitude'] as num).toDouble();
                                  _animateToLocation(LatLng(lat, lng), zoom: 16.0);
                                  _applyKnownPlaceSelection(
                                    LocationData(lat, lng),
                                    place['name'] ?? 'Favorite',
                                  );
                                  
                                  // ✅ FIX: Show fare preview modal for favorite selection (fetches route distance FIRST)
                                  if ((widget.type == 'destination' || widget.type == 'stop') && _centerLocation != null) {
                                    Future.delayed(Duration(milliseconds: 500), () {
                                      _showFarePreviewModal(context, place['name'] ?? 'Favorite');
                                    });
                                  }
                                },
                                child: Container(
                                  margin: EdgeInsets.only(right: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.red[50],
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.favorite_rounded, size: 14, color: Colors.red[400]),
                                      const SizedBox(width: 5),
                                      Text(
                                        label,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.red[700],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],

                      Divider(height: 1, color: Colors.grey[200]),
                      const SizedBox(height: 12),

                      // Compact details field + confirm button
                      GestureDetector(
                        onTap: () => _showAddDetailsModal(context),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _pickupDetails.isNotEmpty
                                      ? _pickupDetails
                                      : 'Add ${isPickup ? 'pickup' : 'destination'} details for the driver...',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: _pickupDetails.isNotEmpty ? const Color(0xFF1A1A1A) : Colors.grey[400],
                                    fontWeight: _pickupDetails.isNotEmpty ? FontWeight.w500 : FontWeight.w400,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.edit_rounded,
                                size: 18,
                                color: accentColor,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Confirm button
                      GestureDetector(
                        onTap: (_centerLocation != null && !_isReverseGeocoding) ? () => _onDonePressed(context) : null,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: double.infinity,
                          height: 54,
                          decoration: BoxDecoration(
                            gradient: (_centerLocation != null && !_isReverseGeocoding)
                                ? LinearGradient(
                                    colors: [accentColor, accentColor.withOpacity(0.85)],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  )
                                : null,
                            color: (_centerLocation == null || _isReverseGeocoding) ? Colors.grey[300] : null,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: (_centerLocation != null && !_isReverseGeocoding)
                                ? [
                                    BoxShadow(
                                      color: accentColor.withOpacity(0.3),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ]
                                : [],
                          ),
                          child: Center(
                            child: _isReverseGeocoding
                                ? Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        'Getting location...',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    isPickup ? 'Choose this pickup' : 'Choose this destination',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      color: _centerLocation != null ? Colors.white : Colors.grey[600],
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
        ],
      ),
    );
  }

  Widget _miniTab(String label, IconData icon, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? ThemeService.c600.withOpacity(0.1) : Colors.grey[100],
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: active ? ThemeService.c600 : Colors.grey[500]),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? ThemeService.c600 : Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Build Recent places list
  Widget _buildRecentList() {
    if (_recentPlaces.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.access_time, size: 48, color: Colors.grey[400]),
              const SizedBox(height: 12),
              Text(
                'No recent places',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Your recent locations will appear here',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey[500],
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: _recentPlaces.length,
      itemBuilder: (context, index) {
        final place = _recentPlaces[index];
        final isFavorite = _favoritePlaces.any((p) => _isSamePlace(p, other: place));
        
        return ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: ThemeService.c50,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.location_on, color: ThemeService.c600, size: 22),
          ),
          title: Text(
            place['name'],
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: place['name'].length > 40
              ? Text(
                  place['name'],
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                )
              : null,
          trailing: IconButton(
            icon: Icon(
              isFavorite ? Icons.star : Icons.star_border,
              color: isFavorite ? Colors.orange[600] : Colors.grey[400],
              size: 28,
            ),
            onPressed: () => _toggleFavorite(place),
          ),
          onTap: () async {
            final location = LocationData(
              place['latitude'],
              place['longitude'],
            );
            
            _animateToLocation(
              LatLng(location.latitude, location.longitude),
              zoom: 16.0,
            );
            
            _searchGeneration++; // Invalidate any in-flight search requests
            _applyKnownPlaceSelection(location, place['name']);
            setState(() {
              _searchResults = [];
              _searchController.clear();
              _showRecentsAndFavorites = false;
            });
            
            _searchFocusNode.unfocus();
          },
        );
      },
    );
  }

  // Build Favorites list
  Widget _buildFavoritesList() {
    if (_favoritePlaces.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.star_border, size: 48, color: Colors.grey[400]),
              const SizedBox(height: 12),
              Text(
                'No favorite places',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tap the star icon to save your favorite locations',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey[500],
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: _favoritePlaces.length,
      itemBuilder: (context, index) {
        final place = _favoritePlaces[index];
        
        return ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.orange[50],
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.location_on, color: Colors.orange[600], size: 22),
          ),
          title: Text(
            place['label'] ?? place['name'],
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            place['name'],
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            icon: Icon(
              Icons.star,
              color: Colors.orange[600],
              size: 28,
            ),
            onPressed: () => _toggleFavorite(place),
          ),
          onTap: () async {
            final location = LocationData(
              place['latitude'],
              place['longitude'],
            );
            
            _animateToLocation(
              LatLng(location.latitude, location.longitude),
              zoom: 16.0,
            );
            
            _searchGeneration++; // Invalidate any in-flight search requests
            _applyKnownPlaceSelection(location, place['name']);
            setState(() {
              _searchResults = [];
              _searchController.clear();
              _showRecentsAndFavorites = false;
            });
            
            _searchFocusNode.unfocus();
          },
        );
      },
    );
  }

  void _onDonePressed(BuildContext context) async {
    if (_centerLocation != null) {
      // Check if address is not properly fetched (default message, coordinates pattern, or unknown)
      bool isInvalidAddress = _locationName == 'Move map to select location' || 
          _locationName == 'Unknown location' ||
          _locationName == 'Location found' ||
          RegExp(r'^[\d\.\-,\s]+$').hasMatch(_locationName);
      
      if (isInvalidAddress) {
        await _updateLocationName(_centerLocation!);
        // Give it more time to update
        await Future.delayed(Duration(milliseconds: 1000));
      }
      
      // Check if location is water
      if (_locationName == 'WATER_LOCATION') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Icon(Icons.water_drop, color: Colors.white),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Cannot select this location. It appears to be in the water. Please choose a location on land.',
                      style: TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ),
              backgroundColor: Colors.orange[700],
              duration: Duration(seconds: 4),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return; // Don't proceed with water location
      }
      
      String addressToReturn = _locationName;
      
      // Last resort fallback - check again if still invalid
      isInvalidAddress = _locationName == 'Move map to select location' || 
          _locationName == 'Unknown location' ||
          _locationName == 'Location found' ||
          RegExp(r'^[\d\.\-,\s]+$').hasMatch(_locationName);
          
      if (isInvalidAddress) {
        addressToReturn = '${_centerLocation!.latitude.toStringAsFixed(6)}, ${_centerLocation!.longitude.toStringAsFixed(6)}';
      }
      
      // Snap to entrance for known buildings (e.g. malls) before returning.
      // Guarded by place-name match so only users who actually selected the
      // mall get snapped — nearby addresses are left alone.
      final beforeOverride = _centerLocation!;
      _centerLocation = _applyLocationOverride(_centerLocation!, name: _locationName);
      _lastOverrideName = (beforeOverride.latitude != _centerLocation!.latitude || beforeOverride.longitude != _centerLocation!.longitude)
          ? _locationOverrides.firstWhere(
              (o) {
                final dLat = beforeOverride.latitude - o.centerLat;
                final dLng = beforeOverride.longitude - o.centerLng;
                final distSqM = (dLat * 111320) * (dLat * 111320) + (dLng * 109640) * (dLng * 109640);
                return distSqM < o.radiusMeters * o.radiusMeters;
              },
            ).name
          : null;
      
      
      // If selecting destination, show preview with map and fare breakdown
      if ((widget.type == 'destination' || widget.type == 'stop') && _centerLocation != null) {
        _showFarePreviewModal(context, addressToReturn, overrideName: _lastOverrideName);
      } else {
        // Show alert for pickup if override was applied
        if (_lastOverrideName != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.white, size: 18),
                  SizedBox(width: 8),
                  Expanded(child: Text('Pin moved to the nearest drop-off point for $_lastOverrideName.')),
                ],
              ),
              backgroundColor: Colors.blue[600],
              duration: Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          );
        }
        Navigator.of(context).pop({
          'location': _centerLocation,
          'address': addressToReturn,
          'details': _pickupDetails,
        });
      }
    }
  }

  /// Show a bottom sheet with map preview and fare breakdown
  void _showFarePreviewModal(BuildContext context, String addressToReturn, {String? overrideName}) {
    FareBreakdown? fareResult;
    bool isLoading = true;
    bool hasError = false;
    String? routePolyline; // Store polyline to pass back for home screen map
    double? routeDistanceKm; // Store actual route distance

    // Determine pickup location
    LocationData? pickupLoc = widget.pickupLocation;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: true,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            // Start fare calculation on first build
            if (isLoading && fareResult == null && !hasError) {
              () async {
                try {
                  LocationData effectivePickup;
                  if (pickupLoc != null) {
                    effectivePickup = pickupLoc;
                  } else {
                    final position = await geo.Geolocator.getCurrentPosition(
                      desiredAccuracy: geo.LocationAccuracy.high,
                    );
                    effectivePickup = LocationData(position.latitude, position.longitude);
                  }

                  // Fetch the road route FIRST so the fare is based on the
                  // actual road distance. Using the straight-line (Haversine)
                  // distance under-charges by ~30-40% — that was the "low fare".
                  final routeUrl = Uri.parse(
                    ApiConfig.getDirectionsUrl(
                      origin: '${effectivePickup.latitude},${effectivePickup.longitude}',
                      destination: '${_centerLocation!.latitude},${_centerLocation!.longitude}',
                    ),
                  );
                  try {
                    final routeResponse = await http
                        .get(routeUrl, headers: {'x-api-key': ApiConfig.API_SECRET_KEY})
                        .timeout(const Duration(seconds: 15));
                    if (routeResponse.statusCode == 200) {
                      final routeData = json.decode(routeResponse.body);
                      if (routeData['success'] == true && routeData['routes'] != null && (routeData['routes'] as List).isNotEmpty) {
                        routePolyline = routeData['routes'][0]['geometry']['encoded'];
                        final distance = routeData['routes'][0]['distance'];
                        if (distance != null && distance['meters'] != null) {
                          routeDistanceKm = (distance['meters'] as num).toDouble() / 1000.0;
                        }
                      }
                    }
                  } catch (_) {}

                  // Now compute the fare using the real road distance (falls
                  // back to Haversine inside calculateFare only if the route
                  // distance couldn't be fetched).
                  final bookingService = BookingService();
                  final result = await bookingService
                      .getFareBreakdown(
                        effectivePickup.latitude,
                        effectivePickup.longitude,
                        _centerLocation!.latitude,
                        _centerLocation!.longitude,
                        destinationName: addressToReturn,
                        actualDistanceKm: routeDistanceKm,
                      )
                      .timeout(const Duration(seconds: 20));

                  if (ctx.mounted) {
                    setModalState(() {
                      fareResult = result;
                      isLoading = false;
                    });
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    setModalState(() {
                      isLoading = false;
                      hasError = true;
                    });
                  }
                }
              }();
              // Prevent re-triggering
              isLoading = true;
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Handle bar
                    Center(
                      child: Container(
                        margin: EdgeInsets.only(top: 12),
                        width: 40, height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    SizedBox(height: 12),

                    // Title
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Icon(Icons.receipt_long, color: ThemeService.c600, size: 22),
                          SizedBox(width: 8),
                          Text(
                            'Fare Estimate',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey[800],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 12),

                    // Location override alert
                    if (overrideName != null)
                      Padding(
                        padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.blue[50],
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.blue[200]!, width: 1),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline, color: Colors.blue[600], size: 18),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Pin moved to the nearest drop-off point for $overrideName.',
                                  style: TextStyle(fontSize: 12, color: Colors.blue[800]),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Destination info
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Icon(Icons.location_on, color: Colors.red[600], size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              addressToReturn,
                              style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 16),

                    // Fare breakdown section
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Container(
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
                        child: fareResult != null
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.receipt_long, color: ThemeService.c600, size: 20),
                                      SizedBox(width: 8),
                                      Text(
                                        'Fare Breakdown',
                                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.grey[800]),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 12),
                                  // Only show detailed breakdown for non-out-of-town areas
                                  if (!fareResult!.hasGeofenceMultiplier) ...[
                                    _fareRow('Base Fare', '₱${fareResult!.baseFare.round()}'),
                                    SizedBox(height: 8),
                                    _fareRow('Distance (${fareResult!.distanceKm.toStringAsFixed(1)} km)', '₱${fareResult!.distanceCharge.round()}'),
                                    SizedBox(height: 8),
                                    _fareRow('Time (${fareResult!.estimatedTimeMinutes.round()} min)', '₱${fareResult!.timeCharge.round()}'),
                                    if (fareResult!.tollFee > 0) ...[
                                      SizedBox(height: 8),
                                      _fareRow('Toll Fee', '₱${fareResult!.tollFee.round()}'),
                                    ],
                                    if (fareResult!.discountAmount > 0) ...[
                                      SizedBox(height: 8),
                                      _fareRow('Discount (${fareResult!.discountRate.toStringAsFixed(0)}%)', '-₱${fareResult!.discountAmount.round()}'),
                                    ],
                                    if (fareResult!.hasPlaceDiscount) ...[
                                      SizedBox(height: 8),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            fareResult!.placeDiscountType == "percentage"
                                                ? 'Special Discount (${fareResult!.placeDiscountValue.toStringAsFixed(0)}%)'
                                                : 'Special Discount',
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: const Color(0xFF0EA5E9),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            '-₱${fareResult!.placeDiscountAmount.round()}',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF0EA5E9),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                    SizedBox(height: 12),
                                    Divider(color: Colors.grey[300], thickness: 1.5),
                                    SizedBox(height: 12),
                                  ],
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('Total Fare', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.grey[800])),
                                      Text('₱${fareResult!.finalTotal.toStringAsFixed(2)}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: ThemeService.c700)),
                                    ],
                                  ),
                                  if (fareResult!.savings > 0) ...[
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
                                          Text('You save ₱${fareResult!.savings.round()}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.green[700])),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              )
                            : hasError
                                ? Column(
                                    children: [
                                      Icon(Icons.error_outline, color: Colors.orange[600], size: 32),
                                      SizedBox(height: 8),
                                      Text('Could not calculate fare', style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                                      SizedBox(height: 4),
                                      Text('Fare will be calculated on the next screen', style: TextStyle(color: Colors.grey[500], fontSize: 11)),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      SizedBox(height: 12),
                                      SizedBox(
                                        height: 24, width: 24,
                                        child: CircularProgressIndicator(color: ThemeService.c400, strokeWidth: 2.5),
                                      ),
                                      SizedBox(height: 12),
                                      Text('Calculating fare...', style: TextStyle(color: Colors.grey[600], fontSize: 13, fontWeight: FontWeight.w500)),
                                      SizedBox(height: 12),
                                    ],
                                  ),
                      ),
                    ),
                    SizedBox(height: 20),

                    // Confirm button
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.of(modalContext).pop(); // Close modal
                            Navigator.of(context).pop({
                              'location': _centerLocation,
                              'address': addressToReturn,
                              'details': _pickupDetails,
                              if (fareResult != null) 'fareBreakdown': fareResult,
                              if (routePolyline != null) 'routePolyline': routePolyline,
                              if (routeDistanceKm != null) 'routeDistanceKm': routeDistanceKm,
                            });
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ThemeService.c600,
                            foregroundColor: Colors.white,
                            elevation: 4,
                            shadowColor: Colors.black.withOpacity(0.3),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: Text(
                            fareResult != null ? 'Confirm Destination' : (hasError ? 'Continue Anyway' : 'Please wait...'),
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: MediaQuery.of(ctx).padding.bottom + 16),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Helper to build a fare row
  Widget _fareRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: Colors.grey[700])),
        Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey[800])),
      ],
    );
  }

  void _showAddDetailsModal(BuildContext context) {
    final TextEditingController detailsController = TextEditingController(text: _pickupDetails);
    
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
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
                      Icon(Icons.edit_note, color: ThemeService.c700, size: 28),
                      const SizedBox(width: 12),
                      Text(
                        '${_pickupDetails.isEmpty ? 'Add' : 'Edit'} ${widget.type == 'pickup' ? 'Pickup' : 'Destination'} Details',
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
                    'Add specific instructions to help the driver find you',
                    style: TextStyle(
                      fontSize: 14,
                      color: ThemeService.c700,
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
                      controller: detailsController,
                      maxLines: 4,
                      maxLength: 150,
                      autofocus: true,
                      style: const TextStyle(fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'e.g., Near the gate, Building 5, Room 201',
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
                  
                  // Done button
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: () {
                        setState(() {
                          _pickupDetails = detailsController.text.trim();
                        });
                        Navigator.pop(context);
                        
                        // Show confirmation
                        if (_pickupDetails.isNotEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Row(
                                children: [
                                  Icon(Icons.check_circle, color: Colors.white),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      '${widget.type == 'pickup' ? 'Pickup' : 'Destination'} details saved!',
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
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ThemeService.c600,
                        foregroundColor: Colors.white,
                        elevation: 4,
                        shadowColor: ThemeService.primary.withOpacity(0.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        'Done',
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
  }
}
