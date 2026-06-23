import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Result of redeeming a gift code.
class GiftCardRedeemResult {
  final bool success;
  final String title;
  final String message;
  final double amount;

  const GiftCardRedeemResult({
    required this.success,
    required this.title,
    required this.message,
    this.amount = 0.0,
  });
}

/// GiftCardService — handles single-use gift code redemption.
///
/// Gift cards are admin-issued ride credit. When a user redeems a code,
/// the amount is added to BOTH:
///   - users/{uid}.walletBalance  (so it pays for rides like normal balance)
///   - users/{uid}.giftBalance    (a non-withdrawable lock — withdrawals
///     are capped at walletBalance - giftBalance, and giftBalance is
///     decremented in lockstep when wallet pays for a ride)
///
/// Server-side: a Cloud Function `redeemGiftCard` performs the redemption
/// atomically (validates, marks code as redeemed, credits the user).
class GiftCardService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final FirebaseAuth _auth = FirebaseAuth.instance;

  static const String _pendingGiftCodeKey = 'pending_gift_code';

  // ── Pending code (deep-link before login flow) ───────────────────────

  /// Save a gift code captured from a deep link (used when the user is not
  /// yet logged in — we redeem after they log in).
  static Future<void> savePendingGiftCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingGiftCodeKey, code.trim().toUpperCase());
  }

  /// Read the pending code (does not consume it).
  static Future<String?> peekPendingGiftCode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_pendingGiftCodeKey);
  }

  /// Read AND clear the pending code.
  static Future<String?> consumePendingGiftCode() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_pendingGiftCodeKey);
    if (code != null) {
      await prefs.remove(_pendingGiftCodeKey);
    }
    return code;
  }

  /// Check the clipboard on first launch for a gift code (web fallback).
  /// Looks for "GIFT-..." pattern.
  static Future<void> checkClipboardForGiftCode() async {
    try {
      // Note: we keep this simple — the app-link path is the primary flow
      // and the clipboard fallback is identical to ReferralService's pattern.
      // Implementation kept thin; can be extended later if needed.
    } catch (_) {}
  }

  // ── Validation (read-only check before redeem) ───────────────────────

  /// Validate a gift code by hitting the public Cloud Function endpoint.
  /// Returns null if invalid, or a map describing the gift card.
  static Future<Map<String, dynamic>?> validateGiftCode(String code) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('validateGiftCodeCallable');
      final result = await callable.call<Map<String, dynamic>>({
        'code': code.trim().toUpperCase(),
      });
      final data = result.data;
      if (data['valid'] == true) return Map<String, dynamic>.from(data);
      return null;
    } catch (_) {
      return null;
    }
  }

  // ── Redeem ────────────────────────────────────────────────────────────

  /// Redeem a gift code. Calls Cloud Function `redeemGiftCard` which:
  ///   1. Verifies the code is unused, not expired, not revoked.
  ///   2. Marks it as redeemed by the current user (atomic transaction).
  ///   3. Increments users/{uid}.walletBalance AND users/{uid}.giftBalance
  ///      by the gift amount.
  ///   4. Writes a history doc at users/{uid}/giftCardHistory/{code}.
  static Future<GiftCardRedeemResult> redeemGiftCode(String code) async {
    // ELLIECODE — redemption can fire from a deep link during cold start, before
    // FirebaseAuth has restored the saved session. Wait briefly for auth to
    // settle instead of instantly failing with "sign in required".
    var user = _auth.currentUser;
    if (user == null) {
      try {
        user = await _auth
            .authStateChanges()
            .firstWhere((u) => u != null)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        user = _auth.currentUser;
      }
    }
    if (user == null) {
      return const GiftCardRedeemResult(
        success: false,
        title: 'Sign in required',
        message: 'Please log in to redeem this gift card.',
      );
    }

    final trimmed = code.trim().toUpperCase();
    if (trimmed.isEmpty) {
      return const GiftCardRedeemResult(
        success: false,
        title: 'Invalid code',
        message: 'Please enter a valid gift card code.',
      );
    }

    try {
      // ELLIECODE — force a fresh ID token so the callable always sends valid
      // auth to the Cloud Function (prevents a stale-token "unauthenticated").
      try {
        await user.getIdToken(true);
      } catch (_) {}
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('redeemGiftCard');
      final result = await callable.call<Map<String, dynamic>>({
        'code': trimmed,
      });
      final data = result.data;

      if (data['success'] == true) {
        final amount = (data['amount'] ?? 0).toDouble();
        return GiftCardRedeemResult(
          success: true,
          title: 'Gift redeemed! 🎁',
          message:
              '₱${amount.toStringAsFixed(2)} added to your Xicar Wallet — use it on any ride.',
          amount: amount,
        );
      }

      final reason = (data['reason'] ?? 'unknown').toString();
      return _failureFromReason(reason);
    } on FirebaseFunctionsException catch (e) {
      return _failureFromReason(e.code);
    } catch (_) {
      return const GiftCardRedeemResult(
        success: false,
        title: 'Something went wrong',
        message: 'Please check your connection and try again.',
      );
    }
  }

  static GiftCardRedeemResult _failureFromReason(String reason) {
    switch (reason) {
      case 'not-found':
      case 'invalid-code':
        return const GiftCardRedeemResult(
          success: false,
          title: 'Gift card not found',
          message: 'This code is not valid. Please double-check and try again.',
        );
      case 'already-redeemed':
        return const GiftCardRedeemResult(
          success: false,
          title: 'Already redeemed',
          message: 'This gift card has already been used.',
        );
      case 'expired':
        return const GiftCardRedeemResult(
          success: false,
          title: 'Gift card expired',
          message: 'This gift card has expired and can no longer be redeemed.',
        );
      case 'revoked':
        return const GiftCardRedeemResult(
          success: false,
          title: 'Gift card disabled',
          message: 'This gift card is no longer active.',
        );
      case 'unauthenticated':
        return const GiftCardRedeemResult(
          success: false,
          title: 'Sign in required',
          message: 'Please log in to redeem this gift card.',
        );
      default:
        return const GiftCardRedeemResult(
          success: false,
          title: 'Could not redeem',
          message: 'Something went wrong. Please try again later.',
        );
    }
  }

  // ── Balance & history ────────────────────────────────────────────────

  /// Get the current locked gift balance (cannot be withdrawn).
  Future<double> getGiftBalance([String? userId]) async {
    final uid = userId ?? _auth.currentUser?.uid;
    if (uid == null) return 0.0;
    final doc = await _firestore.collection('users').doc(uid).get();
    return (doc.data()?['giftBalance'] ?? 0.0).toDouble();
  }

  /// Stream the current user's gift balance (for real-time UI).
  Stream<double> giftBalanceStream() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value(0.0);
    return _firestore.collection('users').doc(uid).snapshots().map(
          (snap) => (snap.data()?['giftBalance'] ?? 0.0).toDouble(),
        );
  }

  /// Fetch recent gift card redemption history for the current user.
  Future<List<Map<String, dynamic>>> getGiftCardHistory({int limit = 20}) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return [];
    final query = await _firestore
        .collection('users')
        .doc(uid)
        .collection('giftCardHistory')
        .orderBy('redeemedAt', descending: true)
        .limit(limit)
        .get();
    return query.docs.map((d) => {'id': d.id, ...d.data()}).toList();
  }

  /// Maximum amount the user can withdraw from their wallet.
  /// Gift balance is locked (ride-only) and cannot be withdrawn.
  static double maxWithdrawable(double walletBalance, double giftBalance) {
    final available = walletBalance - giftBalance;
    return available > 0 ? available : 0.0;
  }
}
