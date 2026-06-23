import 'package:cloud_firestore/cloud_firestore.dart';

/// Centralized API key & URL management.
///
/// URLs and Firebase keys are loaded from .env via --dart-define-from-file.
/// API keys for OTP (SMS) and Email backends are XOR-obfuscated in source.
/// Payment API Key is fetched from Firestore at runtime (requires auth).
///
/// Run with: flutter run --dart-define-from-file=.env
class ApiConfig {
  // ==================== ENVIRONMENT VARIABLES ====================
  // Loaded at compile-time from .env via --dart-define-from-file

  static const String OTP_BACKEND_URL = String.fromEnvironment(
    'OTP_BACKEND_URL',
    defaultValue: 'https://apixicar.xicar.net',
  );

  static const String EMAIL_BACKEND_URL = String.fromEnvironment(
    'EMAIL_BACKEND_URL',
    defaultValue: 'https://xicar.net',
  );

  static const String PAYMENT_BACKEND_URL = String.fromEnvironment(
    'PAYMENT_BACKEND_URL',
    defaultValue: 'https://apixicar.xicar.net',
  );

  static const String MAPS_BACKEND_URL = String.fromEnvironment(
    'MAPS_BACKEND_URL',
    defaultValue: 'https://apixicar.xicar.net',
  );

  static const String OSM_API_URL = String.fromEnvironment(
    'OSM_API_URL',
    defaultValue: 'https://osm-api.xicar.net',
  );

  static const String GOOGLE_MAPS_API_KEY = String.fromEnvironment(
    'GOOGLE_MAPS_API_KEY',
    defaultValue: '',
  );

  // ==================== FIREBASE CONFIG (from .env) ====================

  static const String FIREBASE_API_KEY = String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: '',
  );
  static const String FIREBASE_APP_ID_ANDROID = String.fromEnvironment(
    'FIREBASE_APP_ID_ANDROID',
    defaultValue: '',
  );
  static const String FIREBASE_APP_ID_IOS = String.fromEnvironment(
    'FIREBASE_APP_ID_IOS',
    defaultValue: '',
  );
  static const String FIREBASE_APP_ID_WEB = String.fromEnvironment(
    'FIREBASE_APP_ID_WEB',
    defaultValue: '',
  );
  static const String FIREBASE_MESSAGING_SENDER_ID = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '',
  );
  static const String FIREBASE_PROJECT_ID = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: '',
  );
  static const String FIREBASE_AUTH_DOMAIN = String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
    defaultValue: '',
  );
  static const String FIREBASE_STORAGE_BUCKET = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
    defaultValue: '',
  );

  // ==================== PAYMENT API KEY (Firestore) ====================

  static String? _cachedPaymentKey;
  static DateTime? _paymentKeyCacheTime;
  static const Duration _cacheDuration = Duration(minutes: 30);

  /// Fetches the payment API key from Firestore with 30-minute caching.
  /// Requires the user to be authenticated (Firestore rules enforce this).
  static Future<String> getPaymentApiKey() async {
    if (_cachedPaymentKey != null && _paymentKeyCacheTime != null) {
      if (DateTime.now().difference(_paymentKeyCacheTime!) < _cacheDuration) {
        return _cachedPaymentKey!;
      }
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection('ApiKeys')
          .doc('keys')
          .get();

      if (!doc.exists || doc.data() == null) {
        throw Exception('API keys document not found in Firestore');
      }

      final key = doc.data()!['paymentApiKey'] as String?;
      if (key == null || key.isEmpty) {
        throw Exception('paymentApiKey field is empty');
      }

      _cachedPaymentKey = key;
      _paymentKeyCacheTime = DateTime.now();
      return key;
    } catch (e) {
      rethrow;
    }
  }

  /// Clears the cached payment key (e.g., on logout).
  static void clearCache() {
    _cachedPaymentKey = null;
    _paymentKeyCacheTime = null;
    _cachedGeoapifyKey = null;
    _geoapifyKeyCacheTime = null;
  }

  // ==================== GEOAPIFY API KEY (Firestore) ====================

  static String? _cachedGeoapifyKey;
  static DateTime? _geoapifyKeyCacheTime;

  /// Fetches the Geoapify API key from Firestore with 30-minute caching.
  /// Returns null if not configured — callers should fall back gracefully.
  static Future<String?> getGeoapifyApiKey() async {
    if (_cachedGeoapifyKey != null && _geoapifyKeyCacheTime != null) {
      if (DateTime.now().difference(_geoapifyKeyCacheTime!) < _cacheDuration) {
        return _cachedGeoapifyKey;
      }
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('ApiKeys')
          .doc('keys')
          .get();
      if (!doc.exists || doc.data() == null) return null;
      final key = doc.data()!['geoapifyApiKey'] as String?;
      if (key == null || key.isEmpty) return null;
      _cachedGeoapifyKey = key;
      _geoapifyKeyCacheTime = DateTime.now();
      return key;
    } catch (e) {
      return null;
    }
  }

  // ==================== UNIFIED API KEY (from .env) ====================
  // Single API key for all backend routes (OTP, Maps, AI, Payment auth)
  // Loaded from .env via --dart-define-from-file

  static const String API_SECRET_KEY = String.fromEnvironment(
    'API_SECRET_KEY',
    defaultValue: '',
  );

  static const String EMAIL_API_KEY = String.fromEnvironment(
    'EMAIL_API_KEY',
    defaultValue: '',
  );

  /// Returns the backend API key for all routes.
  static String getOtpApiKey() => API_SECRET_KEY;

  /// Returns the email backend API key (PHP/Hostinger).
  static String getEmailApiKey() => EMAIL_API_KEY.isNotEmpty ? EMAIL_API_KEY : API_SECRET_KEY;
}
