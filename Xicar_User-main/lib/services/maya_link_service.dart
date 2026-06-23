import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

/// Service for Maya Wallet Linking (Pay-with-Maya) and charging linked wallets.
///
/// Backend routes used:
///  • POST /api/maya/link/create      — create a wallet link (returns redirectUrl)
///  • GET  /api/maya/link/:linkId     — poll link status after user returns
///  • POST /api/maya/charge/create    — charge a linked wallet (one-tap)
///  • GET  /api/maya/charge/:chargeId — poll charge status
///
/// The linkId + mask are persisted on the user's Firestore doc under
/// `mayaLink` so it works across devices and survives re-install.
class MayaLinkService {
  static const _userField = 'mayaLink';
  // Subcollection holding all of the user's linked Maya wallets.
  // Each doc id is the Maya linkId.
  static const _linksCollection = 'mayaLinks';

  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  // In-memory cache so re-opening PaymentMethodPage is instant. Cleared
  // whenever we mutate the list (link/unlink).
  static List<Map<String, dynamic>>? _cachedLinks;

  /// Synchronous snapshot of the last known links. Returns an empty list
  /// if nothing has been loaded this session. Useful to paint the UI
  /// immediately while a fresh fetch runs in the background.
  static List<Map<String, dynamic>> cachedLinks() =>
      List<Map<String, dynamic>>.from(_cachedLinks ?? const []);

  /// Current user's linked Maya wallet record, or null.
  ///
  /// Shape: `{ linkId, status, maskedAccount, linkedAt }`.
  /// Returns the first wallet from the new `mayaLinks` subcollection, or
  /// the legacy single-wallet field if the subcollection is empty.
  static Future<Map<String, dynamic>?> getStoredLink() async {
    final all = await getAllLinks();
    if (all.isNotEmpty) return all.first;
    return null;
  }

  /// All linked Maya wallets for the current user.
  ///
  /// Reads the `mayaLinks` subcollection. If it's empty but the legacy
  /// single `mayaLink` field exists, returns a one-element list for
  /// backward compat. Result is cached in-memory so repeated calls in
  /// the same session are instant.
  static Future<List<Map<String, dynamic>>> getAllLinks() async {
    final user = _auth.currentUser;
    if (user == null) return const [];

    try {
      final snap = await _db
          .collection('users')
          .doc(user.uid)
          .collection(_linksCollection)
          .orderBy('linkedAt', descending: false)
          .get();

      if (snap.docs.isNotEmpty) {
        final list = snap.docs.map((d) {
          final data = Map<String, dynamic>.from(d.data());
          data['linkId'] ??= d.id;
          return data;
        }).toList();
        _cachedLinks = list;
        return list;
      }
    } catch (_) {
      // Fall through to legacy read.
    }

    // Legacy fallback.
    final userDoc = await _db.collection('users').doc(user.uid).get();
    final raw = userDoc.data()?[_userField];
    if (raw is Map) {
      final list = [Map<String, dynamic>.from(raw)];
      _cachedLinks = list;
      return list;
    }
    _cachedLinks = const [];
    return const [];
  }

  /// Create a Maya wallet link. Returns `{ linkId, redirectUrl }`.
  ///
  /// Throws on failure.
  static Future<Map<String, String>> createLink() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Not signed in');
    }

    final apiKey = await ApiConfig.getPaymentApiKey();
    final resp = await http.post(
      Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/maya/link/create'),
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': apiKey,
      },
      body: jsonEncode({'userId': user.uid}),
    );

    final body = _decode(resp.body);
    if (resp.statusCode != 200 || body['success'] != true) {
      throw Exception(
        body['error']?.toString() ??
            body['message']?.toString() ??
            'Failed to create Maya wallet link',
      );
    }

    return {
      'linkId': body['linkId'].toString(),
      'redirectUrl': body['redirectUrl'].toString(),
    };
  }

  /// Fetch the authoritative link status from Maya via our backend.
  static Future<Map<String, dynamic>> fetchLinkStatus(String linkId) async {
    final apiKey = await ApiConfig.getPaymentApiKey();
    final resp = await http.get(
      Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/maya/link/$linkId'),
      headers: {'x-api-key': apiKey},
    );
    return _decode(resp.body);
  }

  /// After the user has completed the linking in the WebView, confirm
  /// with Maya and persist to Firestore. Returns true on success.
  ///
  /// Maya returns a variety of values to indicate a successful link
  /// depending on the PayBy scope (SUCCESS, ACTIVE, LINKED,
  /// LINK_SUCCESS, WALLET_LINKED, etc.). We treat a 200 OK from the
  /// status endpoint as sufficient unless Maya explicitly returned a
  /// failure state — that's safe because we only reach this path after
  /// the WebView fired `xicaruser://maya-link-success`.
  /// Outcome of [confirmAndPersist].
  ///
  /// - `success`: link verified and saved.
  /// - `duplicate`: the same Maya account (matched by masked label or
  ///   phone fingerprint) is already linked; nothing was saved.
  /// - `failed`: Maya did not confirm the link or an error occurred.
  static Future<Map<String, dynamic>> confirmAndPersist(String linkId) async {
    try {
      final result = await fetchLinkStatus(linkId);
      final data = result['data'] as Map? ?? const {};
      final status = (result['status'] ?? data['status'] ?? '')
          .toString()
          .toUpperCase();

      const failureStates = <String>{
        'FAILED',
        'LINK_FAILED',
        'CANCELLED',
        'EXPIRED',
        'REVOKED',
      };
      final backendOk = result['success'] == true;
      if (!backendOk || failureStates.contains(status)) {
        return {'status': 'failed'};
      }

      final user = _auth.currentUser;
      if (user == null) return {'status': 'failed'};

      // Try to extract something user-recognisable to show in the UI.
      // Maya's link response shape:
      //   { profileId, card: { state }, customer: { firstName, lastName,
      //     contact: { phone, email } } }
      String masked = '';
      String phoneTail = '';
      try {
        final fund = data['fundSource'] as Map? ?? const {};
        masked = (fund['description'] ??
                fund['masked'] ??
                fund['id'] ??
                '')
            .toString();
        final customer = data['customer'] as Map? ?? const {};
        final contact = customer['contact'] as Map? ?? const {};
        final phone = (contact['phone'] ?? '').toString();
        if (phone.length >= 4) {
          phoneTail = phone.substring(phone.length - 4);
        }
        if (masked.isEmpty) {
          if (phoneTail.isNotEmpty) {
            masked = 'Maya ••••$phoneTail';
          } else {
            final firstName = (customer['firstName'] ?? '').toString();
            if (firstName.isNotEmpty) masked = 'Maya ($firstName)';
          }
        }
      } catch (_) {}

      // Duplicate detection — check existing links for the same fingerprint.
      try {
        final existing = await getAllLinks();
        for (final link in existing) {
          final existingId = (link['linkId'] ?? '').toString();
          if (existingId == linkId) continue; // ignore self
          final existingMasked = (link['maskedAccount'] ?? '').toString();
          final sameMasked = masked.isNotEmpty &&
              existingMasked.isNotEmpty &&
              existingMasked == masked;
          final sameTail = phoneTail.isNotEmpty &&
              existingMasked.endsWith(phoneTail);
          if (sameMasked || sameTail) {
            // Best-effort: remove the newly created duplicate link on
            // the server so the user isn't billed for two profiles.
            // Failure here is non-fatal — we still report duplicate.
            try {
              await _db
                  .collection('users')
                  .doc(user.uid)
                  .collection(_linksCollection)
                  .doc(linkId)
                  .delete();
            } catch (_) {}
            return {
              'status': 'duplicate',
              'masked': existingMasked,
              'existingLinkId': existingId,
            };
          }
        }
      } catch (_) {
        // Fall through — prefer saving over blocking on a read error.
      }

      await _db
          .collection('users')
          .doc(user.uid)
          .collection(_linksCollection)
          .doc(linkId)
          .set({
        'linkId': linkId,
        'status': status.isNotEmpty ? status : 'ACTIVE',
        'maskedAccount': masked,
        'linkedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Also mirror to the legacy single-wallet field so older client
      // builds keep working. Treat whichever link was most recently
      // confirmed as the "primary" for legacy purposes.
      await _db.collection('users').doc(user.uid).set({
        _userField: {
          'linkId': linkId,
          'status': status.isNotEmpty ? status : 'ACTIVE',
          'maskedAccount': masked,
          'linkedAt': FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));
      _cachedLinks = null; // Invalidate so next read picks up the new link.
      return {'status': 'success', 'masked': masked};
    } catch (_) {
      return {'status': 'failed'};
    }
  }

  /// Remove a specific Maya link by its linkId. If the same linkId was
  /// also stored in the legacy `mayaLink` field, that field is cleared
  /// too.
  static Future<void> unlinkById(String linkId) async {
    _cachedLinks = null;
    final user = _auth.currentUser;
    if (user == null) return;

    // Delete from the subcollection.
    try {
      await _db
          .collection('users')
          .doc(user.uid)
          .collection(_linksCollection)
          .doc(linkId)
          .delete();
    } catch (_) {}

    // Clear the legacy field if it matches this linkId.
    try {
      final snap = await _db.collection('users').doc(user.uid).get();
      final legacy = snap.data()?[_userField];
      if (legacy is Map && legacy['linkId']?.toString() == linkId) {
        await _db.collection('users').doc(user.uid).update({
          _userField: FieldValue.delete(),
        });
      }
    } catch (_) {}
  }

  /// Remove all linked Maya wallets for the current user.
  static Future<void> unlink() async {
    _cachedLinks = null;
    final user = _auth.currentUser;
    if (user == null) return;

    // Delete every doc in the subcollection.
    try {
      final snap = await _db
          .collection('users')
          .doc(user.uid)
          .collection(_linksCollection)
          .get();
      for (final d in snap.docs) {
        await d.reference.delete();
      }
    } catch (_) {}

    // Clear the legacy field.
    try {
      await _db.collection('users').doc(user.uid).update({
        _userField: FieldValue.delete(),
      });
    } catch (_) {}
  }

  /// Charge a linked Maya wallet. Returns the backend response, which
  /// typically contains `{ success, chargeId, status, data }`.
  static Future<Map<String, dynamic>> charge({
    required String linkId,
    required num amount,
    required String bookingId,
    String? requestReferenceNumber,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Not signed in');
    }

    final apiKey = await ApiConfig.getPaymentApiKey();
    final resp = await http.post(
      Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/maya/charge/create'),
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': apiKey,
      },
      body: jsonEncode({
        'linkId': linkId,
        'amount': amount,
        'userId': user.uid,
        'bookingId': bookingId,
        if (requestReferenceNumber != null)
          'requestReferenceNumber': requestReferenceNumber,
      }),
    );

    final body = _decode(resp.body);
    if (resp.statusCode != 200 || body['success'] != true) {
      throw Exception(
        body['error']?.toString() ??
            body['message']?.toString() ??
            'Failed to charge Maya wallet',
      );
    }
    return body;
  }

  /// Poll charge status.
  static Future<Map<String, dynamic>> fetchChargeStatus(String chargeId) async {
    final apiKey = await ApiConfig.getPaymentApiKey();
    final resp = await http.get(
      Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/maya/charge/$chargeId'),
      headers: {'x-api-key': apiKey},
    );
    return _decode(resp.body);
  }

  static Map<String, dynamic> _decode(String body) {
    try {
      final v = jsonDecode(body);
      if (v is Map<String, dynamic>) return v;
      if (v is Map) return Map<String, dynamic>.from(v);
    } catch (_) {}
    return <String, dynamic>{};
  }
}
