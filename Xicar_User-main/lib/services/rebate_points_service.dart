import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';

/// XICAR Rebate Points System — "Punto Kada Kilometro"
///
/// Conversion rates are now loaded dynamically from Firestore
/// (AppSettings/RebatePoints document), with fallback defaults.
///
/// Points are stored separately from wallet balance:
///   users/{uid}.rewardPoints  (double — total points balance)
///
/// Points can be redeemed as a fare discount on ANY payment method.
class RebatePointsService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // ── Dynamic settings (loaded from Firestore) ─────────────────────────
  static double pointsPerKm = 1.0;       // default: 1 km = 1 point
  static double pesosPerPoint = 1.0;      // default: 1 pt = ₱1
  static double minimumRedeemablePoints = 30.0;  // default: 30 pts
  static double pointsIncrement = 30.0;          // default: 30 pts step
  static bool _settingsLoaded = false;

  /// Load rebate settings from Firestore (call once at app start or before booking)
  static Future<void> loadSettings() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('AppSettings')
          .doc('RebatePoints')
          .get();
      if (doc.exists) {
        final data = doc.data()!;
        pointsPerKm = (data['pointsPerKm'] ?? 1.0).toDouble();
        pesosPerPoint = (data['pesosPerPoint'] ?? 1.0).toDouble();
        minimumRedeemablePoints = (data['minimumRedeemablePoints'] ?? 30).toDouble();
        pointsIncrement = (data['pointsIncrement'] ?? 30).toDouble();
        _settingsLoaded = true;
      }
    } catch (e) {
    }
  }

  /// Ensure settings are loaded (lazy load)
  static Future<void> ensureSettingsLoaded() async {
    if (!_settingsLoaded) await loadSettings();
  }

  /// Convert points → pesos
  static double pointsToPesos(double points) => points * pesosPerPoint;

  /// Convert pesos → points needed
  static double pesosToPoints(double pesos) => pesos / pesosPerPoint;

  /// Convert km → points earned (1 decimal precision)
  static double kmToPoints(double km) => double.parse((km * pointsPerKm).toStringAsFixed(1));

  // ── Read ──────────────────────────────────────────────────────────────

  /// Get current points balance for a user
  Future<double> getPointsBalance([String? userId]) async {
    try {
      final uid = userId ?? _auth.currentUser?.uid;
      if (uid == null) return 0.0;

      final doc = await _firestore.collection('users').doc(uid).get();
      return (doc.data()?['rewardPoints'] ?? 0.0).toDouble();
    } catch (e) {
      return 0.0;
    }
  }

  /// Stream the current user's points balance (for real-time UI)
  Stream<double> pointsBalanceStream() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value(0.0);

    return _firestore.collection('users').doc(uid).snapshots().map(
      (snap) => (snap.data()?['rewardPoints'] ?? 0.0).toDouble(),
    );
  }

  // ── Earn points (handled server-side by completeTrip CF) ────────────

  /// @deprecated — Points are now awarded server-side by the completeTrip
  /// Cloud Function. This method is kept only as a fallback reference.
  /// Do NOT call this from client code.
  Future<double> awardPoints({
    required String userId,
    required double distanceKm,
    required String bookingId,
  }) async {
    // No-op: awarding is handled by completeTrip Cloud Function
    return kmToPoints(distanceKm);
  }

  // ── Redeem points (via Cloud Function for security) ─────────────────

  /// Redeem points as a fare discount via secure Cloud Function.
  /// Returns the actual peso discount applied.
  ///
  /// [pointsToRedeem] — number of points to consume.
  /// Caller should ensure pointsToRedeem ≤ available balance and the peso
  /// equivalent does not exceed the fare.
  Future<double> redeemPoints({
    required String userId,
    required double pointsToRedeem,
    required String bookingId,
  }) async {
    try {
      if (pointsToRedeem <= 0) return 0;

      final callable = FirebaseFunctions.instanceFor(region: 'asia-southeast1')
          .httpsCallable('redeemRebatePoints');

      final result = await callable.call<Map<String, dynamic>>({
        'pointsToRedeem': pointsToRedeem,
        'bookingId': bookingId,
      });

      final data = result.data;
      if (data['success'] == true) {
        final pesoDiscount = (data['pesoDiscount'] ?? 0.0).toDouble();
        return pesoDiscount;
      }
      return 0;
    } catch (e) {
      return 0;
    }
  }

  /// Refund redeemed points when a ride is cancelled.
  /// Returns the number of points refunded.
  Future<double> refundPoints({
    required String userId,
    required double pointsToRefund,
    required String bookingId,
  }) async {
    try {
      if (pointsToRefund <= 0) return 0;

      final callable = FirebaseFunctions.instanceFor(region: 'asia-southeast1')
          .httpsCallable('refundRebatePoints');

      final result = await callable.call<Map<String, dynamic>>({
        'pointsToRefund': pointsToRefund,
        'bookingId': bookingId,
      });

      final data = result.data;
      if (data['success'] == true) {
        final refunded = (data['pointsRefunded'] ?? 0.0).toDouble();
        return refunded;
      }
      return 0;
    } catch (e) {
      return 0;
    }
  }

  // ── Points history ────────────────────────────────────────────────────

  /// Fetch recent points transactions
  Future<List<Map<String, dynamic>>> getPointsHistory({int limit = 20}) async {
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) return [];

      final query = await _firestore
          .collection('users')
          .doc(uid)
          .collection('pointsHistory')
          .orderBy('timestamp', descending: true)
          .limit(limit)
          .get();

      return query.docs.map((doc) {
        final data = doc.data();
        return {'id': doc.id, ...data};
      }).toList();
    } catch (e) {
      return [];
    }
  }
}
