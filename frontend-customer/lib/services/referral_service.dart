import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'device_security_service.dart';

/// Result of applying a referral code, with success/failure status.
class ReferralResult {
  final bool success;
  final String title;
  final String message;

  const ReferralResult({required this.success, required this.title, required this.message});
}

class ReferralService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static const double _defaultRewardAmount = 5.0;

  /// Generate a unique referral code for a user.
  /// Format: XICAR-[NAME PREFIX]-[4 RANDOM CHARS]
  static Future<String> generateReferralCode(String fullName) async {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random.secure();
    final namePrefix = fullName
        .replaceAll(RegExp(r'[^a-zA-Z]'), '')
        .toUpperCase()
        .padRight(3, 'X')
        .substring(0, 3);

    // Try up to 10 times to generate a unique code
    for (int attempt = 0; attempt < 10; attempt++) {
      final randomPart = List.generate(4, (_) => chars[random.nextInt(chars.length)]).join();
      final code = 'XICAR-$namePrefix-$randomPart';

      // Check uniqueness
      final existing = await _firestore
          .collection('users')
          .where('referralCode', isEqualTo: code)
          .limit(1)
          .get();

      if (existing.docs.isEmpty) {
        return code;
      }
    }

    // Fallback: use timestamp-based code
    final ts = DateTime.now().millisecondsSinceEpoch.toString().substring(7);
    return 'XICAR-$namePrefix-$ts';
  }

  /// Get referral settings from Firestore (with defaults)
  static Future<Map<String, dynamic>> _getSettings() async {
    try {
      final doc = await _firestore.collection('AppSettings').doc('Referral').get();
      if (doc.exists) return doc.data()!;
    } catch (_) {}
    return {
      'enabled': true,
      'rewardAmount': _defaultRewardAmount,
      'requireFirstRide': true,
    };
  }

  /// Validate a referral code during signup.
  /// Returns the referrer's uid if valid, null if invalid.
  /// Returns 'SELF' if the user is trying to use their own code.
  static Future<String?> validateReferralCode(String code, {String? currentUserPhone}) async {
    if (code.trim().isEmpty) return null;

    final settings = await _getSettings();
    if (settings['enabled'] != true) return null;

    final query = await _firestore
        .collection('users')
        .where('referralCode', isEqualTo: code.trim().toUpperCase())
        .limit(1)
        .get();

    if (query.docs.isEmpty) return null;

    final referrerDoc = query.docs.first;
    final referrerUid = referrerDoc.id;
    final referrerPhone = referrerDoc.data()['phoneNumber'] as String? ?? '';

    // Can't refer yourself (phone match check)
    if (currentUserPhone != null &&
        currentUserPhone.isNotEmpty &&
        referrerPhone == currentUserPhone) {
      return 'SELF';
    }

    return referrerUid;
  }

  /// Create a referral record after signup. 
  /// Called after the new user's Firestore doc is created.
  static Future<void> createReferralRecord({
    required String referrerUid,
    required String referredUid,
    required String referralCode,
  }) async {
    // Store device ID for anti-abuse (admin can review later)
    String deviceId = 'unknown';
    try {
      final deviceDetails = await DeviceSecurityService().getDeviceDetails();
      deviceId = deviceDetails['identifier'] ?? 'unknown';
    } catch (_) {}

    final settings = await _getSettings();
    final rewardAmount = (settings['rewardAmount'] as num?)?.toDouble() ?? _defaultRewardAmount;

    // Use a batch so all writes succeed or fail together
    final batch = _firestore.batch();

    // 1. Create the referral doc
    final referralRef = _firestore.collection('referrals').doc();
    batch.set(referralRef, {
      'referrerUid': referrerUid,
      'referredUid': referredUid,
      'referralCode': referralCode,
      'deviceId': deviceId,
      'status': 'pending',
      'referrerCredited': false,
      'referredCredited': true,
      'createdAt': FieldValue.serverTimestamp(),
      'completedAt': null,
      'creditedAt': null,
    });

    // 2. Credit the new user's referral wallet
    batch.update(_firestore.collection('users').doc(referredUid), {
      'referralWalletBalance': FieldValue.increment(rewardAmount),
      'referredBy': referralCode,
      'referredByUid': referrerUid,
    });

    // 3. Add referral wallet history record
    final txnRef = _firestore
        .collection('users')
        .doc(referredUid)
        .collection('referralWalletHistory')
        .doc();
    batch.set(txnRef, {
      'type': 'earned',
      'amount': rewardAmount,
      'description': 'Welcome bonus - referral code applied',
      'referralCode': referralCode,
      'timestamp': FieldValue.serverTimestamp(),
    });

    // 4. Update referrer's count
    batch.update(_firestore.collection('users').doc(referrerUid), {
      'referralCount': FieldValue.increment(1),
    });

    await batch.commit();
  }

  /// Check and credit referral reward after a user's first completed ride.
  /// Call this when a booking status changes to 'completed'.
  static Future<void> checkAndCreditReferral(String userId) async {
    try {
      // Find a pending referral for this user
      final referralQuery = await _firestore
          .collection('referrals')
          .where('referredUid', isEqualTo: userId)
          .where('status', isEqualTo: 'pending')
          .limit(1)
          .get();

      if (referralQuery.docs.isEmpty) return;

      final referralDoc = referralQuery.docs.first;
      final referralData = referralDoc.data();
      final referrerUid = referralData['referrerUid'] as String;

      // Skip if the device was flagged suspicious
      if (referralData['deviceSuspicious'] == true) {
        await referralDoc.reference.update({'status': 'rejected_device'});
        return;
      }

      final settings = await _getSettings();
      final rewardAmount = (settings['rewardAmount'] as num?)?.toDouble() ?? _defaultRewardAmount;

      // Option A: Only credit the REFERRER here (new user already got ₱5 at signup)
      final batch = _firestore.batch();

      // Credit referrer's referral wallet
      batch.update(_firestore.collection('users').doc(referrerUid), {
        'referralWalletBalance': FieldValue.increment(rewardAmount),
        'referralCreditsEarned': FieldValue.increment(rewardAmount),
      });

      // Update referral status
      batch.update(referralDoc.reference, {
        'status': 'credited',
        'referrerCredited': true,
        'referredCredited': true,
        'completedAt': FieldValue.serverTimestamp(),
        'creditedAt': FieldValue.serverTimestamp(),
        'rewardAmount': rewardAmount,
      });

      // Add transaction record for referrer only
      final now = FieldValue.serverTimestamp();

      batch.set(
        _firestore.collection('users').doc(referrerUid).collection('referralWalletHistory').doc(),
        {
          'type': 'earned',
          'amount': rewardAmount,
          'description': 'Referral reward - friend completed first ride',
          'referralCode': referralData['referralCode'] ?? '',
          'timestamp': now,
        },
      );

      await batch.commit();
    } catch (e) {
      // ignore: avoid_print
      print('ReferralService.checkAndCreditReferral error: $e');
    }
  }

  /// Get current user's existing referral code (null if not generated yet).
  static Future<String?> getExistingReferralCode() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;

    final userDoc = await _firestore.collection('users').doc(uid).get();
    if (!userDoc.exists) return null;

    final code = userDoc.data()?['referralCode'] as String?;
    return (code != null && code.isNotEmpty) ? code : null;
  }

  /// Get current user's referral code. Generates one if missing.
  static Future<String> getOrCreateReferralCode() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return '';

    final userDoc = await _firestore.collection('users').doc(uid).get();
    if (!userDoc.exists) return '';

    final data = userDoc.data()!;
    final existingCode = data['referralCode'] as String?;
    if (existingCode != null && existingCode.isNotEmpty) return existingCode;

    // Generate and save
    final fullName = data['fullName'] as String? ?? 'USER';
    final code = await generateReferralCode(fullName);
    await _firestore.collection('users').doc(uid).update({'referralCode': code});
    return code;
  }

  /// Get referral history for the current user (people they referred).
  static Future<List<Map<String, dynamic>>> getReferralHistory() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return [];

    try {
      final query = await _firestore
          .collection('referrals')
          .where('referrerUid', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .get();

      final results = <Map<String, dynamic>>[];
      for (final doc in query.docs) {
        final data = doc.data();
        // Fetch referred user's name
        final referredUid = data['referredUid'] as String;
        final referredUser = await _firestore.collection('users').doc(referredUid).get();
        final referredName = referredUser.data()?['fullName'] as String? ?? 'User';

        results.add({
          'id': doc.id,
          'referredName': referredName,
          'status': data['status'],
          'createdAt': data['createdAt'],
          'creditedAt': data['creditedAt'],
          'rewardAmount': data['rewardAmount'],
        });
      }
      return results;
    } catch (e) {
      // If composite index missing, fetch without ordering
      try {
        final query = await _firestore
            .collection('referrals')
            .where('referrerUid', isEqualTo: uid)
            .get();

        final results = <Map<String, dynamic>>[];
        for (final doc in query.docs) {
          final data = doc.data();
          final referredUid = data['referredUid'] as String;
          final referredUser = await _firestore.collection('users').doc(referredUid).get();
          final referredName = referredUser.data()?['fullName'] as String? ?? 'User';

          results.add({
            'id': doc.id,
            'referredName': referredName,
            'status': data['status'],
            'createdAt': data['createdAt'],
            'creditedAt': data['creditedAt'],
            'rewardAmount': data['rewardAmount'],
          });
        }
        // Sort client-side
        results.sort((a, b) {
          final aTime = a['createdAt'] as Timestamp?;
          final bTime = b['createdAt'] as Timestamp?;
          if (aTime == null && bTime == null) return 0;
          if (aTime == null) return 1;
          if (bTime == null) return -1;
          return bTime.compareTo(aTime);
        });
        return results;
      } catch (e2) {
        return [];
      }
    }
  }

  /// Get total referral credits earned by current user.
  static Future<double> getTotalCreditsEarned() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return 0;

    final doc = await _firestore.collection('users').doc(uid).get();
    return (doc.data()?['referralCreditsEarned'] as num?)?.toDouble() ?? 0;
  }

  /// Get the share message with a referral link.
  static String getShareMessage(String referralCode) {
    return 'Join Xicar and get \u20b15 off your first ride! Tap my link to claim: https://web.xicar.net/refer/$referralCode';
  }

  /// Get the referral link URL for a code.
  static String getReferralLink(String referralCode) {
    return 'https://web.xicar.net/refer/$referralCode';
  }

  // --- Pending referral (stored locally until applied) ---

  static const String _pendingReferralKey = 'pending_referral_code';

  /// Save a referral code from a deep link to apply later.
  static Future<void> savePendingReferral(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingReferralKey, code.trim().toUpperCase());
  }

  /// Get and clear any pending referral code.
  static Future<String?> consumePendingReferral() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_pendingReferralKey);
    if (code != null) {
      await prefs.remove(_pendingReferralKey);
    }
    return code;
  }

  /// Apply a referral from a deep link for a logged-in user.
  /// Calls the applyReferral Cloud Function which runs with admin privileges.
  /// Returns a [ReferralResult] with success/failure info.
  static Future<ReferralResult> applyReferralFromLink(String code) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      // Not logged in — save for later
      await savePendingReferral(code);
      return const ReferralResult(
        success: false,
        title: 'Sign In Required',
        message: 'Sign in to claim your referral reward!',
      );
    }

    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('applyReferral');

      final result = await callable.call<Map<String, dynamic>>({
        'code': code.trim().toUpperCase(),
      });

      final data = result.data;
      return ReferralResult(
        success: data['success'] == true,
        title: data['title'] ?? 'Referral',
        message: data['message'] ?? '',
      );
    } catch (e) {
      return const ReferralResult(
        success: false,
        title: 'Something Went Wrong',
        message: 'Could not apply referral. Please try again later.',
      );
    }
  }

  // --- Clipboard-based referral detection ---
  // When a user clicks the store button on the referral web page, the code
  // is copied to their clipboard. After installing and opening the app,
  // this method checks the clipboard for a valid XICAR referral code.

  static const String _clipboardCheckedKey = 'clipboard_referral_checked';

  /// Check clipboard for a referral code on first launch after install.
  /// Only checks once to avoid repeated paste prompts on iOS.
  static Future<void> checkClipboardForReferral() async {
    final prefs = await SharedPreferences.getInstance();

    // Only check once per install
    if (prefs.getBool(_clipboardCheckedKey) == true) return;
    await prefs.setBool(_clipboardCheckedKey, true);

    // Skip if there's already a pending referral from deep link
    final existing = prefs.getString(_pendingReferralKey);
    if (existing != null && existing.isNotEmpty) return;

    try {
      final clipData = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clipData?.text?.trim().toUpperCase() ?? '';

      // Match XICAR referral code pattern: XICAR-XXX-XXXX
      if (RegExp(r'^XICAR-[A-Z0-9]{3}-[A-Z0-9]{4}$').hasMatch(text)) {
        await savePendingReferral(text);
      }
    } catch (_) {
      // Clipboard access may fail on some platforms — silently ignore
    }
  }
}
