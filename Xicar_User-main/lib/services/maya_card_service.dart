import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

/// Client for the Maya Vault "Pay & Save a Card" flow.
///
/// Backend routes used (all require `x-api-key`):
///  • POST   /api/maya/cards/customer                   create customer
///  • POST   /api/maya/cards/token                      tokenize raw PAN
///  • POST   /api/maya/cards/customer/:cid/card         bind token → customer
///  • POST   /api/maya/cards/customer/:cid/card/:ct/pay charge vaulted card
///  • GET    /api/maya/cards/list/:userId               list vaulted cards
///  • DELETE /api/maya/cards/customer/:cid/card/:ct     unlink vaulted card
class MayaCardService {
  static const _cardsCollection = 'mayaCards';

  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  // In-memory snapshot so PaymentMethodPage can paint tiles instantly.
  static List<Map<String, dynamic>>? _cachedCards;
  static List<Map<String, dynamic>> cachedCards() =>
      List<Map<String, dynamic>>.from(_cachedCards ?? const []);

  static Future<Map<String, String>> _headers() async {
    final key = await ApiConfig.getPaymentApiKey();
    return {
      'Content-Type': 'application/json',
      'x-api-key': key,
    };
  }

  static String get _base => ApiConfig.XICAR_PAYMENT_URL;

  /// Fetch all of the user's vaulted cards. Also refreshes the cache.
  static Future<List<Map<String, dynamic>>> listCards() async {
    final user = _auth.currentUser;
    if (user == null) return const [];
    try {
      final snap = await _db
          .collection('users')
          .doc(user.uid)
          .collection(_cardsCollection)
          .orderBy('linkedAt', descending: true)
          .get();
      final list = snap.docs
          .map((d) => {...d.data(), 'cardTokenId': d.id})
          .toList();
      _cachedCards = list;
      return list;
    } catch (_) {
      return _cachedCards ?? const [];
    }
  }

  /// Returns the user's Maya customerId, creating one on the fly if needed.
  static Future<String?> ensureCustomer({
    required String userId,
    String? firstName,
    String? lastName,
    String? email,
    String? phone,
  }) async {
    final resp = await http.post(
      Uri.parse('$_base/api/maya/cards/customer'),
      headers: await _headers(),
      body: jsonEncode({
        'userId': userId,
        'firstName': firstName,
        'lastName': lastName,
        'email': email,
        'phone': phone,
      }),
    );
    if (resp.statusCode != 200) return null;
    final data = jsonDecode(resp.body);
    return data['customerId']?.toString();
  }

  /// Link + vault a new card in a single call.
  ///
  /// Returns `{status: 'success'|'duplicate'|'failed', cardTokenId?, last4?, message?}`.
  static Future<Map<String, dynamic>> linkCard({
    required String userId,
    required String customerId,
    required String cardNumber,
    required String expMonth,
    required String expYear,
    required String cvc,
  }) async {
    try {
      // 1. Tokenize.
      final tokenResp = await http.post(
        Uri.parse('$_base/api/maya/cards/token'),
        headers: await _headers(),
        body: jsonEncode({
          'card': {
            'number': cardNumber.replaceAll(RegExp(r'\s+'), ''),
            'expMonth': expMonth.padLeft(2, '0'),
            'expYear': expYear.length == 2 ? '20$expYear' : expYear,
            'cvc': cvc,
          },
        }),
      );
      if (tokenResp.statusCode != 200) {
        return {
          'status': 'failed',
          'message': _extractError(tokenResp.body, fallback: 'Could not tokenize card.'),
        };
      }
      final tokenData = (jsonDecode(tokenResp.body)['data'] ?? {}) as Map;
      final paymentTokenId = tokenData['paymentTokenId']?.toString();
      if (paymentTokenId == null || paymentTokenId.isEmpty) {
        return {'status': 'failed', 'message': 'Token missing from Maya response.'};
      }

      // 2. Duplicate check — same last4 already vaulted?
      final cleanNumber = cardNumber.replaceAll(RegExp(r'\s+'), '');
      final last4 = cleanNumber.substring(cleanNumber.length - 4);
      // Lightweight brand detection (mirrors UI logic).
      String scheme = 'CARD';
      if (cleanNumber.startsWith('4')) {
        scheme = 'VISA';
      } else if (RegExp(r'^(5[1-5]|2[2-7])').hasMatch(cleanNumber)) {
        scheme = 'MASTERCARD';
      } else if (RegExp(r'^3[47]').hasMatch(cleanNumber)) {
        scheme = 'AMEX';
      } else if (cleanNumber.startsWith('35')) {
        scheme = 'JCB';
      } else if (cleanNumber.startsWith('6011') || cleanNumber.startsWith('65')) {
        scheme = 'DISCOVER';
      } else if (cleanNumber.startsWith('62')) {
        scheme = 'UNIONPAY';
      }
      final existing = await listCards();
      final dup = existing.firstWhere(
        (c) => (c['last4'] ?? '').toString() == last4,
        orElse: () => const {},
      );
      if (dup.isNotEmpty) {
        return {
          'status': 'duplicate',
          'masked': (dup['maskedPan'] ?? '').toString().isNotEmpty
              ? dup['maskedPan']
              : '${dup['scheme'] ?? scheme} •••• $last4',
          'existingCardTokenId': dup['cardTokenId'],
        };
      }

      // 3. Bind token → customer.
      final linkResp = await http.post(
        Uri.parse('$_base/api/maya/cards/customer/$customerId/card'),
        headers: await _headers(),
        body: jsonEncode({
          'userId': userId,
          'paymentTokenId': paymentTokenId,
          'isDefault': existing.isEmpty,
          // Hints so backend can persist last4/scheme even when Maya's
          // vault response omits them.
          'last4': last4,
          'scheme': scheme,
          'expMonth': expMonth.padLeft(2, '0'),
          'expYear': expYear.length == 2 ? '20$expYear' : expYear,
        }),
      );
      if (linkResp.statusCode != 200) {
        return {
          'status': 'failed',
          'message': _extractError(linkResp.body, fallback: 'Could not link card.'),
        };
      }
      final linkData = jsonDecode(linkResp.body);
      // Backend may respond with {duplicate:true} if another vaulted
      // card already matches this last4 (e.g. added from another device).
      if (linkData['duplicate'] == true) {
        final card = (linkData['data']?['card'] ?? {}) as Map;
        return {
          'status': 'duplicate',
          'masked': (card['maskedPan'] ?? '').toString().isNotEmpty
              ? card['maskedPan']
              : '${card['scheme'] ?? scheme} •••• $last4',
          'existingCardTokenId': linkData['cardTokenId'],
        };
      }
      _cachedCards = null; // invalidate
      await listCards();
      return {
        'status': 'success',
        'cardTokenId': linkData['cardTokenId'],
        'last4': last4,
      };
    } catch (e) {
      return {'status': 'failed', 'message': 'Network error: $e'};
    }
  }

  /// Run a tiny "verification" charge against a freshly-vaulted card so
  /// the issuer/cardholder actually authenticates the card. Returns
  /// `{paymentId, status, verificationUrl?}` — identical shape to
  /// [charge]. The caller is expected to run the 3DS WebView (if the
  /// status is `FOR_AUTHENTICATION`) and then call [voidPayment].
  ///
  /// No bookingId is attached, so nothing is stitched into any ride.
  static Future<Map<String, dynamic>> verifyCharge({
    required String userId,
    required String customerId,
    required String cardTokenId,
    double amount = 1.0,
  }) async {
    final ref = 'VERIFY-${customerId.substring(0, customerId.length.clamp(0, 6))}-${DateTime.now().millisecondsSinceEpoch}';
    final url =
        '$_base/api/maya/cards/customer/$customerId/card/$cardTokenId/pay';
    // ignore: avoid_print
    print('🧾 [MayaCardService.verifyCharge] POST $url amount=$amount ref=$ref');
    final resp = await http.post(
      Uri.parse(url),
      headers: await _headers(),
      body: jsonEncode({
        'userId': userId,
        'amount': amount,
        'requestReferenceNumber': ref,
      }),
    );
    // ignore: avoid_print
    print('🧾 [MayaCardService.verifyCharge] status=${resp.statusCode} body=${resp.body}');
    if (resp.statusCode != 200) {
      throw Exception(_extractError(resp.body, fallback: 'Card verification failed.'));
    }
    return Map<String, dynamic>.from(jsonDecode(resp.body));
  }

  /// Void a Maya payment (used after verification 3DS completes to
  /// refund the ₱1 card-verification charge). Best-effort — callers
  /// should not gate UX on the void succeeding since Maya will
  /// auto-settle-then-refund if the void window has already passed.
  static Future<Map<String, dynamic>> voidPayment({
    required String paymentId,
    String reason = 'Card verification — auto-refund',
  }) async {
    final url = '$_base/api/maya/cards/payment/$paymentId/void';
    // ignore: avoid_print
    print('🧾 [MayaCardService.voidPayment] POST $url');
    final resp = await http.post(
      Uri.parse(url),
      headers: await _headers(),
      body: jsonEncode({'reason': reason}),
    );
    // ignore: avoid_print
    print('🧾 [MayaCardService.voidPayment] status=${resp.statusCode} body=${resp.body}');
    // 200 = void/refund succeeded immediately.
    // 202 = queued for retry after Maya cutoff — treat as success for UX.
    if (resp.statusCode != 200 && resp.statusCode != 202) {
      throw Exception(_extractError(resp.body, fallback: 'Void failed.'));
    }
    return Map<String, dynamic>.from(jsonDecode(resp.body));
  }

  /// Charge a vaulted card.
  static Future<Map<String, dynamic>> charge({
    required String userId,
    required String customerId,
    required String cardTokenId,
    required double amount,
    required String bookingId,
    required String requestReferenceNumber,
  }) async {
    final url =
        '$_base/api/maya/cards/customer/$customerId/card/$cardTokenId/pay';
    // ignore: avoid_print
    print('🧾 [MayaCardService.charge] POST $url amount=$amount bookingId=$bookingId ref=$requestReferenceNumber');
    final resp = await http.post(
      Uri.parse(url),
      headers: await _headers(),
      body: jsonEncode({
        'userId': userId,
        'amount': amount,
        'bookingId': bookingId,
        'requestReferenceNumber': requestReferenceNumber,
      }),
    );
    // ignore: avoid_print
    print('🧾 [MayaCardService.charge] status=${resp.statusCode} body=${resp.body}');
    if (resp.statusCode != 200) {
      throw Exception(_extractError(resp.body, fallback: 'Card payment failed.'));
    }
    return Map<String, dynamic>.from(jsonDecode(resp.body));
  }

  /// Poll the current status of a Maya payment (used after 3DS).
  static Future<Map<String, dynamic>> pollPayment(String paymentId) async {
    final resp = await http.get(
      Uri.parse('$_base/api/maya/cards/payment/$paymentId'),
      headers: await _headers(),
    );
    // ignore: avoid_print
    print('🧾 [MayaCardService.pollPayment] paymentId=$paymentId status=${resp.statusCode} body=${resp.body}');
    if (resp.statusCode != 200) {
      throw Exception(_extractError(resp.body, fallback: 'Failed to fetch payment status.'));
    }
    return Map<String, dynamic>.from(jsonDecode(resp.body));
  }

  /// Unlink a vaulted card.
  static Future<void> unlinkCard({
    required String userId,
    required String customerId,
    required String cardTokenId,
  }) async {
    _cachedCards = null;
    try {
      await http.delete(
        Uri.parse(
            '$_base/api/maya/cards/customer/$customerId/card/$cardTokenId'),
        headers: await _headers(),
        body: jsonEncode({'userId': userId}),
      );
    } catch (_) {}
    try {
      final user = _auth.currentUser;
      if (user != null) {
        await _db
            .collection('users')
            .doc(user.uid)
            .collection(_cardsCollection)
            .doc(cardTokenId)
            .delete();
      }
    } catch (_) {}
  }

  static String _extractError(String body, {required String fallback}) {
    try {
      final data = jsonDecode(body);
      final details = data['details'];
      if (details is Map) {
        final inner = details['message'] ?? details['error'] ?? details['errors'];
        if (inner != null) return inner.toString();
      }
      return (data['error'] ?? data['message'] ?? fallback).toString();
    } catch (_) {
      return fallback;
    }
  }
}
