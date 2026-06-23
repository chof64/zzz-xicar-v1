import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

/// Persistent payment recovery: saves online payment context to disk
/// so that if the app crashes/closes during payment, we can detect
/// and recover the transaction on app resume.
class PaymentRecoveryService {
  static const String _pendingPaymentKey = 'xicar_pending_payment';

  /// Save pending payment intent to SharedPreferences (call BEFORE opening WebView).
  /// Returns the saved payment ID for reference.
  static Future<void> savePendingPayment({
    required String orderId,
    required String paymentId,
    required String paymentMethod,
    required double amount,
    required String userId,
    required String pickupLocation,
    required String destination,
    required double pickupLat,
    required double pickupLng,
    required double destLat,
    required double destLng,
    required String bookingType,
    required Map<String, dynamic> bookingData,
    required Map<String, dynamic> fareBreakdown,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final payment = {
      'orderId': orderId,
      'paymentId': paymentId,
      'paymentMethod': paymentMethod,
      'amount': amount,
      'userId': userId,
      'pickupLocation': pickupLocation,
      'destination': destination,
      'pickupLat': pickupLat,
      'pickupLng': pickupLng,
      'destLat': destLat,
      'destLng': destLng,
      'bookingType': bookingType,
      'bookingData': bookingData,
      'fareBreakdown': fareBreakdown,
      'savedAt': DateTime.now().toIso8601String(),
    };
    await prefs.setString(_pendingPaymentKey, jsonEncode(payment));
    debugLog('[PaymentRecovery] 💾 saved pending payment: orderId=$orderId paymentId=$paymentId');
  }

  /// Check payment status with Hostinger backend.
  static Future<bool> checkPaymentStatus(String paymentId, String paymentMethod) async {
    try {
      final apiKey = await ApiConfig.getPaymentApiKey();
      // QRPH is a Xendit QR (payment_request) — poll the Xendit QR status
      // endpoint. Other methods use the generic Xendit payment status. The old
      // Maya checkout endpoint is gone, so never route there.
      final url = paymentMethod == 'qrph'
          ? '${ApiConfig.XICAR_PAYMENT_URL}/api/payments/qr-payment-status/$paymentId'
          : '${ApiConfig.XICAR_PAYMENT_URL}/api/payments/status/$paymentId';
      
      final response = await http.get(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
      ).timeout(Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final status = (data['status'] ?? data['paymentStatus'] ?? '')
            .toString()
            .toUpperCase();
        debugLog('[PaymentRecovery] 📊 payment status: $paymentId → $status');
        return status == 'COMPLETED' ||
            status == 'SUCCEEDED' ||
            status == 'CAPTURED' ||
            status == 'AUTHORIZED' ||
            status == 'SUCCESS' ||
            status == 'PAYMENT_SUCCESS' ||
            status == 'PAID';
      } else {
        debugLog('[PaymentRecovery] ⚠️ status check failed: statusCode=${response.statusCode}');
        return false;
      }
    } catch (e) {
      debugLog('[PaymentRecovery] ❌ check error: $e');
      return false;
    }
  }

  /// Get pending payment (if any) from SharedPreferences.
  static Future<Map<String, dynamic>?> getPendingPayment() async {
    final prefs = await SharedPreferences.getInstance();
    final paymentJson = prefs.getString(_pendingPaymentKey);
    if (paymentJson == null) return null;
    
    try {
      return jsonDecode(paymentJson) as Map<String, dynamic>;
    } catch (e) {
      debugLog('[PaymentRecovery] ❌ decode error: $e');
      return null;
    }
  }

  /// Clear pending payment from SharedPreferences.
  static Future<void> clearPendingPayment() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingPaymentKey);
    debugLog('[PaymentRecovery] 🗑️ cleared pending payment');
  }

  /// Check for and recover a pending payment (call on app resume/init).
  /// Returns true if a payment was recovered and booking was created.
  static Future<bool> recoverPendingPayment() async {
    final payment = await getPendingPayment();
    if (payment == null) {
      return false; // No pending payment
    }

    final savedAt = DateTime.tryParse(payment['savedAt'] as String? ?? '');
    final ageSeconds = DateTime.now().difference(savedAt ?? DateTime.now()).inSeconds;
    
    // Only recover if the payment is less than 30 minutes old (WebView timeout window)
    if (ageSeconds > 1800) {
      debugLog('[PaymentRecovery] ⏰ payment too old ($ageSeconds s), discarding');
      await clearPendingPayment();
      return false;
    }

    debugLog('[PaymentRecovery] 🔍 found pending payment: ${payment['orderId']} (age: ${ageSeconds}s)');

    final paymentId = payment['paymentId'] as String?;
    final paymentMethod = payment['paymentMethod'] as String?;
    
    if (paymentId == null || paymentMethod == null) {
      debugLog('[PaymentRecovery] ❌ invalid payment data, discarding');
      await clearPendingPayment();
      return false;
    }

    // Check with backend if payment succeeded
    final succeeded = await checkPaymentStatus(paymentId, paymentMethod);
    
    if (!succeeded) {
      debugLog('[PaymentRecovery] ⏳ payment not yet confirmed, keeping pending');
      return false; // Still pending — keep for next app launch
    }

    // Payment succeeded! Create the booking.
    debugLog('[PaymentRecovery] ✅ payment confirmed, creating booking...');
    try {
      final bookingData = payment['bookingData'] as Map<String, dynamic>?;
      if (bookingData == null) {
        debugLog('[PaymentRecovery] ❌ missing bookingData');
        await clearPendingPayment();
        return false;
      }

      // Reconstruct booking details and create
      final bookingId = await _createRecoveryBooking(payment, bookingData);
      debugLog('[PaymentRecovery] ✅ booking created: $bookingId');
      
      await clearPendingPayment();
      return true;
    } catch (e) {
      debugLog('[PaymentRecovery] ❌ booking creation failed: $e');
      // Keep the pending payment for next attempt
      return false;
    }
  }

  // elliecode — Dont touch this shit. This is the IMPROVED recovery path: on
  // every app open we look for a saved pending payment, ask the backend if it
  // was actually PAID, and (only if paid) hand it back so the UI can prompt the
  // user "You paid but the app closed — Continue?" instead of silently booking.
  //
  /// Returns the saved payment ONLY if it was paid and not yet booked, else null.
  /// Does NOT create the booking (the UI confirms first via a dialog).
  static Future<Map<String, dynamic>?> getPaidPendingPayment() async {
    final payment = await getPendingPayment();
    if (payment == null) return null;

    final paymentId = payment['paymentId'] as String?;
    final paymentMethod = payment['paymentMethod'] as String?;
    if (paymentId == null || paymentId.isEmpty || paymentMethod == null) {
      await clearPendingPayment();
      return null;
    }

    // Already turned into a booking? Don't prompt again.
    if (await _bookingAlreadyExists(payment)) {
      debugLog('[PaymentRecovery] booking already exists — clearing pending');
      await clearPendingPayment();
      return null;
    }

    final paid = await checkPaymentStatus(paymentId, paymentMethod);
    if (paid) {
      debugLog('[PaymentRecovery] ✅ pending payment is PAID — prompting user to continue');
      return payment; // honor a paid booking regardless of age
    }

    // Not paid yet: keep waiting, but give up on stale unpaid intents (30 min).
    final savedAt = DateTime.tryParse(payment['savedAt'] as String? ?? '');
    final ageSeconds = DateTime.now().difference(savedAt ?? DateTime.now()).inSeconds;
    if (ageSeconds > 1800) {
      debugLog('[PaymentRecovery] ⏰ unpaid intent too old ($ageSeconds s) — discarding');
      await clearPendingPayment();
    }
    return null;
  }

  // elliecode — Dont touch this shit. Called when the user taps "Continue" on the
  /// recovery prompt: builds the booking from the saved payment, then clears it.
  static Future<String> completeRecoveredBooking(Map<String, dynamic> payment) async {
    final bookingData = (payment['bookingData'] as Map<String, dynamic>?) ?? {};
    final bookingId = await _createRecoveryBooking(payment, bookingData);
    await clearPendingPayment();
    debugLog('[PaymentRecovery] ✅ recovered booking created on user confirm: $bookingId');
    return bookingId;
  }

  // elliecode — Dont touch this shit. Dedupe guard so a paid payment never
  /// creates (or prompts for) two bookings.
  static Future<bool> _bookingAlreadyExists(Map<String, dynamic> payment) async {
    try {
      final db = FirebaseFirestore.instance;
      final orderId = payment['orderId'];
      final paymentId = payment['paymentId'];
      if (orderId != null) {
        final byOrder = await db.collection('bookings').where('bookingId', isEqualTo: orderId).limit(1).get();
        if (byOrder.docs.isNotEmpty) return true;
      }
      if (paymentId != null && paymentId.toString().isNotEmpty) {
        final byPayment = await db.collection('bookings').where('paymentId', isEqualTo: paymentId).limit(1).get();
        if (byPayment.docs.isNotEmpty) return true;
      }
    } catch (_) {}
    return false;
  }

  /// Create booking from recovery data (mirrors the normal booking flow).
  static Future<String> _createRecoveryBooking(
    Map<String, dynamic> payment,
    Map<String, dynamic> bookingData,
  ) async {
    final db = FirebaseFirestore.instance;
    final orderId = payment['orderId'];
    final paymentId = payment['paymentId'];

    final existingByOrder = await db
        .collection('bookings')
        .where('bookingId', isEqualTo: orderId)
        .limit(1)
        .get();
    if (existingByOrder.docs.isNotEmpty) {
      final existingId = existingByOrder.docs.first.id;
      debugLog('[PaymentRecovery] booking already exists for orderId=$orderId id=$existingId');
      return existingId;
    }

    if (paymentId != null && paymentId.toString().isNotEmpty) {
      final existingByPayment = await db
          .collection('bookings')
          .where('paymentId', isEqualTo: paymentId)
          .limit(1)
          .get();
      if (existingByPayment.docs.isNotEmpty) {
        final existingId = existingByPayment.docs.first.id;
        debugLog('[PaymentRecovery] booking already exists for paymentId=$paymentId id=$existingId');
        return existingId;
      }
    }
    
    final docRef = db.collection('bookings').doc();
    await docRef.set({
      'id': docRef.id,
      'bookingId': orderId,
      'userId': payment['userId'],
      'pickupLocation': payment['pickupLocation'],
      'destination': payment['destination'],
      'pickupLat': payment['pickupLat'],
      'pickupLng': payment['pickupLng'],
      'destLat': payment['destLat'],
      'destLng': payment['destLng'],
      'fare': payment['amount'],
      'paymentMethod': payment['paymentMethod'],
      'paymentId': paymentId,
      'mayaPaymentId': bookingData['mayaPaymentId'] ?? paymentId,
      'paymentProvider': bookingData['paymentProvider'],
      'isPaid': true,
      'paymentStatus': 'paid',
      'bookingType': payment['bookingType'],
      'status': 'searching_driver',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
      ...bookingData,
      // Mark as recovered from payment restart
      'recoveredFromPaymentCrash': true,
      'recoveredAt': Timestamp.now(),
    });
    
    return docRef.id;
  }
}

void debugLog(String msg) {
  print(msg);
}
