import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';

/// Referral Wallet Service — works like rebate points but funded by referrals.
///
/// Settings are loaded from Firestore (AppSettings/Referral document):
///   - rewardAmount: ₱ earned per successful referral
///   - minimumRedeemable: minimum wallet balance to start redeeming
///   - redeemIncrement: redemption slider step size
///   - pesosPerUnit: peso value of each wallet unit
///
/// Balance stored at: users/{uid}.referralWalletBalance (double)
/// History stored at: users/{uid}/referralWalletHistory/{docId}
class ReferralWalletService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // ── Dynamic settings (loaded from Firestore) ─────────────────────────
  static double rewardAmount = 5.0;
  static double minimumRedeemable = 20.0;
  static double redeemIncrement = 5.0;
  static double pesosPerUnit = 1.0;
  static bool _settingsLoaded = false;

  /// Load referral wallet settings from Firestore
  static Future<void> loadSettings() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('AppSettings')
          .doc('Referral')
          .get();
      if (doc.exists) {
        final data = doc.data()!;
        rewardAmount = (data['rewardAmount'] ?? 5.0).toDouble();
        minimumRedeemable = (data['minimumRedeemable'] ?? 20).toDouble();
        redeemIncrement = (data['redeemIncrement'] ?? 5).toDouble();
        pesosPerUnit = (data['pesosPerUnit'] ?? 1.0).toDouble();
        _settingsLoaded = true;
      }
    } catch (e) {
      // Use defaults
    }
  }

  /// Ensure settings are loaded
  static Future<void> ensureSettingsLoaded() async {
    if (!_settingsLoaded) await loadSettings();
  }

  /// Convert wallet units to pesos
  static double unitsToPesos(double units) => units * pesosPerUnit;

  // ── Read ──────────────────────────────────────────────────────────────

  /// Get current referral wallet balance
  Future<double> getWalletBalance([String? userId]) async {
    try {
      final uid = userId ?? _auth.currentUser?.uid;
      if (uid == null) return 0.0;

      final doc = await _firestore.collection('users').doc(uid).get();
      return (doc.data()?['referralWalletBalance'] ?? 0.0).toDouble();
    } catch (e) {
      return 0.0;
    }
  }

  /// Stream the current user's referral wallet balance (for real-time UI)
  Stream<double> walletBalanceStream() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value(0.0);

    return _firestore.collection('users').doc(uid).snapshots().map(
      (snap) => (snap.data()?['referralWalletBalance'] ?? 0.0).toDouble(),
    );
  }

  // ── Redeem ────────────────────────────────────────────────────────────

  /// Redeem referral wallet balance as a fare discount via Cloud Function.
  /// Returns the actual peso discount applied.
  Future<double> redeemWallet({
    required String userId,
    required double amountToRedeem,
    required String bookingId,
  }) async {
    try {
      if (amountToRedeem <= 0) return 0;

      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('redeemReferralWallet');

      final result = await callable.call<Map<String, dynamic>>({
        'amountToRedeem': amountToRedeem,
        'bookingId': bookingId,
      });

      final data = result.data;
      if (data['success'] == true) {
        return (data['pesoDiscount'] ?? 0.0).toDouble();
      }
      return 0;
    } catch (e) {
      return 0;
    }
  }

  /// Refund redeemed wallet amount when a ride is cancelled.
  Future<double> refundWallet({
    required String userId,
    required double amountToRefund,
    required String bookingId,
  }) async {
    try {
      if (amountToRefund <= 0) return 0;

      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('refundReferralWallet');

      final result = await callable.call<Map<String, dynamic>>({
        'amountToRefund': amountToRefund,
        'bookingId': bookingId,
      });

      final data = result.data;
      if (data['success'] == true) {
        return (data['amountRefunded'] ?? 0.0).toDouble();
      }
      return 0;
    } catch (e) {
      return 0;
    }
  }

  // ── History ───────────────────────────────────────────────────────────

  /// Fetch recent wallet transactions
  Future<List<Map<String, dynamic>>> getWalletHistory({int limit = 20}) async {
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) return [];

      final query = await _firestore
          .collection('users')
          .doc(uid)
          .collection('referralWalletHistory')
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
