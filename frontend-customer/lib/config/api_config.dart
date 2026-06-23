/// API Configuration for XICAR App
/// 
/// This file contains all backend API endpoints.
/// API keys are fetched from Firestore at runtime (not hardcoded).
/// Update MAPS_BACKEND_URL after deploying to Render.com
library;

import 'package:cloud_firestore/cloud_firestore.dart';

class ApiConfig {
  // ============================================================
  // MAPS BACKEND API - Using XICAR OSM Backend (shorter routes!)
  // Injected via --dart-define-from-file=.env
  // ============================================================

  /// New XICAR OSM API - geocoding, reverse geocoding, routing
  static const String OSM_API_BASE_URL = 'https://osm-api.xicar.net';

  /// XICAR OSM Backend - Uses OpenStreetMap for routing (legacy)
  static const String MAPS_BACKEND_URL = String.fromEnvironment(
    'MAPS_BACKEND_URL',
    defaultValue: 'https://apixicar.xicar.net',
  );

  /// Google Maps Backend (fallback/legacy)
  static const String GOOGLE_BACKEND_URL = String.fromEnvironment(
    'GOOGLE_BACKEND_URL',
    defaultValue: 'https://apixicar.xicar.net',
  );
  
  /// Google Maps API Key (for direct API calls — loaded from .env)
  static const String GOOGLE_MAPS_API_KEY = String.fromEnvironment(
    'GOOGLE_MAPS_API_KEY',
    defaultValue: 'AIzaSyClYJ51PzDwEL-A6RFNyyGlYFzLRGtlc_A',
    
  );
  
  // ============================================================
  // GOOGLE MAPS API ENDPOINTS (Places - Direct Google API)
  // ============================================================
  
  
  /// Health check endpoint
  static const String HEALTH_CHECK = '$OSM_API_BASE_URL/health';

  /// Places Autocomplete - Direct Google Places API
  static const String PLACES_AUTOCOMPLETE = 'https://maps.googleapis.com/maps/api/place/autocomplete/json';

  /// Places Text Search - Direct Google Places API (finds places autocomplete misses)
  static const String PLACES_TEXT_SEARCH = 'https://maps.googleapis.com/maps/api/place/textsearch/json';

  /// Place Details - Direct Google Places API
  static const String PLACE_DETAILS = 'https://maps.googleapis.com/maps/api/place/details/json';

  /// Directions/Route API - Calculate routes (XICAR OSM API)
  /// Query params: start=lat,lon&end=lat,lon
  static const String DIRECTIONS = '$OSM_API_BASE_URL/api/v1/route';

  /// Reverse Geocoding API - Get address from coordinates (XICAR OSM API)
  /// Query params: lat=&lon=
  static const String REVERSE_GEOCODE = '$OSM_API_BASE_URL/api/v1/reverse';
  
  /// Multi-stop Directions - Routes with multiple stops (uses Google backend)
  /// POST endpoint with JSON body
  static const String DIRECTIONS_MULTI_STOP = '$GOOGLE_BACKEND_URL/api/maps/directions/multi-stop';
  
  /// Static Maps - Generate map images for emails (uses Google backend)
  /// Query params: pickup_lat, pickup_lng, dest_lat, dest_lng, size
  static const String STATIC_MAPS = '$GOOGLE_BACKEND_URL/api/maps/static-maps';
  
  // ============================================================
  // OTHER BACKEND APIs
  // ============================================================
  
  /// Xendit Public Key (for client-side card tokenization)
  static const String XENDIT_PUBLIC_KEY = String.fromEnvironment(
    'XENDIT_PUBLIC_KEY',
    defaultValue: 'xnd_public_production_URpX8ek5HxH2p4tGdQZTKlIYvKg4MxYDohPPgYWMk_dLCfyoj4C4R7r8llHRByJ',
  );

  /// Xendit Payment Gateway
  static const String PAYMENT_BACKEND_URL = String.fromEnvironment(
    'PAYMENT_BACKEND_URL',
    defaultValue: 'https://apixicar.xicar.net',
  );
  
  /// XICAR Payment Backend (Xendit)
  static const String XICAR_PAYMENT_URL = String.fromEnvironment(
    'XICAR_PAYMENT_URL',
    defaultValue: 'https://apixicar.xicar.net',
  );
  
  /// XICAR OTP Backend (Movider/Twilio)
  static const String OTP_BACKEND_URL = String.fromEnvironment(
    'OTP_BACKEND_URL',
    defaultValue: 'https://apixicar.xicar.net',
  );
  
  /// XICAR Email Backend (Hostinger PHPMailer)
  static const String EMAIL_BACKEND_URL = String.fromEnvironment(
    'EMAIL_BACKEND_URL',
    defaultValue: 'https://xicar.net',
  );
  
  // ============================================================
  // SECURE API KEYS - Fetched from Firestore at runtime
  // Store in: Firestore > ApiKeys > keys (document)
  // Fields: paymentApiKey, otpApiKey
  // ============================================================
  
  static String? _cachedPaymentApiKey;
  static DateTime? _paymentKeyCacheTime;
  static const Duration _keysCacheDuration = Duration(minutes: 30);

  // ============================================================
  // OTP API KEY - XOR-obfuscated (users aren't authenticated
  // when sending OTP, so we can't fetch from Firestore)
  // ============================================================
  // ============================================================
  // UNIFIED API KEY (from .env via --dart-define-from-file)
  // Single key for all backend routes (OTP, Maps, AI, Payments)
  // ============================================================
  
  static const String API_SECRET_KEY = String.fromEnvironment(
    'API_SECRET_KEY',
    defaultValue: '21c37a62863bef98696f4e9790f510e5dc2ce0a2896b825a9edb70012dc712c7',
  );

  static const String EMAIL_API_KEY = String.fromEnvironment(
    'EMAIL_API_KEY',
    defaultValue: '9465d08c976c8a5b6dd7097d1edbc374b304a537c900b7a44f2c2fdf7ed83372',
  );

  /// Fetch Payment API key from Firestore (cached for 30 min)
  static Future<String> _fetchPaymentApiKey() async {
    if (_paymentKeyCacheTime != null &&
        DateTime.now().difference(_paymentKeyCacheTime!) < _keysCacheDuration &&
        _cachedPaymentApiKey != null) {
      return _cachedPaymentApiKey!;
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection('ApiKeys')
          .doc('keys')
          .get();

      if (doc.exists) {
        final data = doc.data()!;
        _cachedPaymentApiKey = data['paymentApiKey'] as String?;
        _paymentKeyCacheTime = DateTime.now();
        return _cachedPaymentApiKey ?? '';
      }
    } catch (e) {
    }

    return '';
  }

  /// Get Payment Backend API Key (from Firestore, requires auth)
  static Future<String> getPaymentApiKey() async {
    if (_cachedPaymentApiKey != null &&
        _paymentKeyCacheTime != null &&
        DateTime.now().difference(_paymentKeyCacheTime!) < _keysCacheDuration) {
      return _cachedPaymentApiKey!;
    }
    return _fetchPaymentApiKey();
  }

  /// Get OTP Backend API Key (unified API_SECRET_KEY, no auth needed)
  static String getOtpApiKey() => API_SECRET_KEY;

  /// Get Email Backend API Key (PHP/Hostinger)
  static String getEmailApiKey() => EMAIL_API_KEY.isNotEmpty ? EMAIL_API_KEY : API_SECRET_KEY;
  
  // ============================================================
  // HELPER METHODS
  // ============================================================
  
  /// Build XICAR OSM Geocode Search URL — returns { success, results: [...] }.
  static String getNominatimSearchUrl({
    required String query,
    double? lat,
    double? lng,
    String countryCode = 'ph',
    int limit = 7,
  }) {
    String url = '$OSM_API_BASE_URL/api/v1/geocode'
        '?q=${Uri.encodeComponent(query)}'
        '&limit=$limit'
        '&countrycodes=$countryCode';
    if (lat != null && lng != null) {
      const double delta = 0.5;
      url += '&viewbox=${(lng - delta)},${(lat + delta)},${(lng + delta)},${(lat - delta)}';
      url += '&bounded=0';
    }
    return url;
  }

  /// Build Places Autocomplete URL (direct Google API)
  /// Pass a [sessionToken] (UUID string) to group all keystrokes + the
  /// subsequent Place Details call into ONE billable session.
  static String getPlacesAutocompleteUrl({
    required String input,
    double? lat,
    double? lng,
    int radius = 50000,
    String country = 'ph',
    String? sessionToken, // <-- Session token for billing grouping
  }) {
    String url = '$PLACES_AUTOCOMPLETE?input=${Uri.encodeComponent(input)}&key=$GOOGLE_MAPS_API_KEY';
    if (lat != null && lng != null) {
      url += '&location=$lat,$lng';
    }
    url += '&radius=$radius&components=country:$country';
    if (sessionToken != null && sessionToken.isNotEmpty) {
      url += '&sessiontoken=${Uri.encodeComponent(sessionToken)}';
    }
    return url;
  }


  /// Build Places Text Search URL (finds places that autocomplete misses)
  static String getTextSearchUrl({
    required String query,
    double? lat,
    double? lng,
    int radius = 50000,
  }) {
    String url = '$PLACES_TEXT_SEARCH?query=${Uri.encodeComponent(query)}&key=$GOOGLE_MAPS_API_KEY';
    if (lat != null && lng != null) {
      url += '&location=$lat,$lng&radius=$radius';
    }
    url += '&region=ph';
    return url;
  }
  
  /// Build Place Details URL (direct Google API)
  /// Pass the SAME [sessionToken] used during autocomplete to complete the
  /// session — after this call the token is consumed and must be regenerated.
  static String getPlaceDetailsUrl({
    required String placeId,
    String fields = 'geometry,formatted_address,name',
    String? sessionToken, // <-- Same token used during autocomplete
  }) {
    String url = '$PLACE_DETAILS?place_id=${Uri.encodeComponent(placeId)}&fields=$fields&key=$GOOGLE_MAPS_API_KEY';
    if (sessionToken != null && sessionToken.isNotEmpty) {
      url += '&sessiontoken=${Uri.encodeComponent(sessionToken)}';
    }
    return url;
  }
  
  /// Build Route URL for XICAR OSM API
  /// Params: start=lat,lon&end=lat,lon
  static String getDirectionsUrl({
    required String origin,
    required String destination,
    String? waypoints,
    String mode = 'driving',
    bool alternatives = true,
    String routePreference = 'shortest',
  }) {
    return '$DIRECTIONS?start=${Uri.encodeComponent(origin)}&end=${Uri.encodeComponent(destination)}';
  }

  /// Build OSM Reverse Geocoding URL for XICAR OSM API
  /// Params: lat=&lon=
  static String getOsmGeocodeUrl({required String latlng}) {
    final parts = latlng.split(',');
    if (parts.length == 2) {
      return '$REVERSE_GEOCODE?lat=${parts[0].trim()}&lon=${parts[1].trim()}';
    }
    return '$REVERSE_GEOCODE?latlng=${Uri.encodeComponent(latlng)}';
  }
  
  /// Build Static Maps URL
  static String getStaticMapsUrl({
    required double pickupLat,
    required double pickupLng,
    required double destLat,
    required double destLng,
    String size = '600x300',
    int scale = 2,
    String maptype = 'roadmap',
  }) {
    return '$STATIC_MAPS?'
        'pickup_lat=$pickupLat&pickup_lng=$pickupLng&'
        'dest_lat=$destLat&dest_lng=$destLng&'
        'size=$size&scale=$scale&maptype=$maptype';
  }
}
