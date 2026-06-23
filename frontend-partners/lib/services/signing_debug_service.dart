import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Temporary debug service to log the actual signing certificate hash
/// at runtime. Writes to Firestore so you can check remotely.
/// DELETE THIS after resolving the production signing issue.
class SigningDebugService {
  static const _channel = MethodChannel('com.xicardriver/signing');

  static const List<String> _expectedHashes = [
    'mvn1wgZ2us7Ciratdk40VUtFowxz3cQo9pHULiUy/jI=', // Play Store app signing key
    'XL2BtJ+ubqh0GK4QBHqoSuYN+pitimymx3Agq4K/i+k=', // Upload key
  ];

  /// Gets the actual signing cert hash and logs it to Firestore.
  /// Also checks if it matches the expected freeRASP hashes.
  static Future<void> logSigningInfo() async {
    try {
      final String actualHash = await _channel.invokeMethod('getSigningCertHash');
      final bool matches = _expectedHashes.contains(actualHash);
      final user = FirebaseAuth.instance.currentUser;

      final logData = {
        'actualHash': actualHash,
        'expectedHashes': _expectedHashes,
        'hashMatches': matches,
        'message': matches
            ? 'SIGNING OK - Hash matches freeRASP config'
            : 'SIGNING MISMATCH - Unofficial version detected! Hash does NOT match freeRASP config.',
        'userId': user?.uid ?? 'not-logged-in',
        'timestamp': FieldValue.serverTimestamp(),
      };

      // Write to Firestore so you can check from Admin panel
      await FirebaseFirestore.instance
          .collection('_debug_signing_logs')
          .add(logData);
    } catch (e) {
      // Still try to log the error
      try {
        await FirebaseFirestore.instance
            .collection('_debug_signing_logs')
            .add({
          'error': e.toString(),
          'message': 'Failed to get signing cert hash',
          'timestamp': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }
}
