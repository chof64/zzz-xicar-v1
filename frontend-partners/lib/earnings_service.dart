import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'services/fare_settings_service.dart';

class EarningsService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Always visible in Xcode / `flutter run` terminal output.
  static void _log(String message) {
    print('[Earnings] $message');
  }

  static String? _extractIndexUrlFromError(FirebaseException e) {
    final raw = '${e.message ?? ''}\n${e.toString()}';
    return RegExp(
      r'https://console\.firebase\.google\.com[^\s\]"<>]+',
    ).firstMatch(raw)?.group(0);
  }

  /// Prints the Firebase Console index-creation link to the terminal (visible in
  /// Xcode / flutter run output).
  static void _logFirestoreIndexLink(FirebaseException e) {
    final link = _extractIndexUrlFromError(e);
    // print() so it shows in device logs / release terminal, not only debug builds.
    print('');
    print('══════════════════════════════════════════════════════════════');
    print('[Earnings] FIRESTORE INDEX REQUIRED');
    print('[Earnings] Collection: earnings');
    print('[Earnings] Fields: driverId (Ascending), completedAt (Descending)');
    if (link != null) {
      print('[Earnings] Open this link to create the index:');
      print(link);
    } else {
      print('[Earnings] Firebase error (no link parsed): ${e.message}');
      print('[Earnings] Full error: $e');
    }
    print('══════════════════════════════════════════════════════════════');
    print('');
  }

  static void _logFirestoreError(
    String context,
    Object error, [
    StackTrace? stackTrace,
  ]) {
    if (error is FirebaseException && error.code == 'failed-precondition') {
      _logFirestoreIndexLink(error);
      return;
    }
    _log('$context: $error');
    if (stackTrace != null) _log('$stackTrace');
  }

  /// Loads earnings docs for a driver; falls back without orderBy if index missing.
  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  _fetchEarningsDocs(String driverId) async {
    try {
      final snap = await _firestore
          .collection('earnings')
          .where('driverId', isEqualTo: driverId)
          .orderBy('completedAt', descending: true)
          .get();
      _log(
        'Indexed query OK — ${snap.docs.length} doc(s) for driverId=$driverId',
      );
      return snap.docs;
    } on FirebaseException catch (e, st) {
      _logFirestoreError('Indexed earnings query failed', e, st);
      if (e.code != 'failed-precondition') rethrow;

      _log('Retrying WITHOUT orderBy (no composite index needed)...');
      final snap = await _firestore
          .collection('earnings')
          .where('driverId', isEqualTo: driverId)
          .get();
      final docs = snap.docs.toList()
        ..sort((a, b) {
          final aTs = a.data()['completedAt'];
          final bTs = b.data()['completedAt'];
          if (aTs is! Timestamp) return 1;
          if (bTs is! Timestamp) return -1;
          return bTs.compareTo(aTs);
        });
      _log(
        'Fallback query returned ${docs.length} doc(s) — '
        'create index (driverId ASC, completedAt DESC) for production',
      );
      return docs;
    }
  }

  /// Some legacy rows may use riderId instead of driverId.
  static Future<int> _countEarningsWithRiderId(String uid) async {
    try {
      final snap = await _firestore
          .collection('earnings')
          .where('riderId', isEqualTo: uid)
          .limit(5)
          .get();
      return snap.docs.length;
    } catch (_) {
      return 0;
    }
  }

  /// Record earnings when a ride is completed
  static Future<void> recordEarnings({
    required String bookingId,
    required double fare,
    required String customerId,
    required dynamic pickupLocation,
    required dynamic destination,
    required DateTime completedAt,
    String paymentMethod = 'cash', // 'cash' or 'online'
    bool isPaid = false, // true if customer paid online, false if cash
    double commissionFee = 0.0, // commission deducted from fare
    double commissionRate = FareSettingsService.defaultDriverCommissionRate,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('User not authenticated');

      final driverId = user.uid;

      // Commission model: fare is the full passenger fare
      final driverEarnings = fare - commissionFee;

      // Determine payment type based on isPaid flag
      final paymentType = isPaid ? 'online' : 'cash';

      // Create earnings record
      final earningsData = {
        'driverId': driverId,
        'customerId': customerId,
        'bookingId': bookingId,
        'totalFare': fare,
        'driverEarnings': driverEarnings,
        'commissionFee': commissionFee,
        'commissionRate': commissionRate,
        'pickupLocation': pickupLocation,
        'destination': destination,
        'completedAt': Timestamp.fromDate(completedAt),
        'createdAt': FieldValue.serverTimestamp(),
        'paymentMethod': paymentMethod,
        'paymentType': paymentType,
        'isPaid': isPaid,
        'paymentStatus': isPaid ? 'paid' : 'cash_collected',
      };

      // Add to earnings collection
      final ref = await _firestore.collection('earnings').add(earningsData);
      _log(
        'recordEarnings wrote ${ref.id} booking=$bookingId '
        'driverEarnings=$driverEarnings paymentType=$paymentType',
      );

      // Update driver's balances
      await _updateDriverTotalEarnings(
        driverId,
        driverEarnings,
        isCash: !isPaid,
      );
    } catch (e) {
      rethrow;
    }
  }

  /// Update driver's cumulative earnings
  static Future<void> _updateDriverTotalEarnings(
    String driverId,
    double earnings, {
    bool isCash = false,
  }) async {
    try {
      final driverRef = _firestore.collection('riders').doc(driverId);

      await _firestore.runTransaction((transaction) async {
        final driverDoc = await transaction.get(driverRef);

        double currentTotal = 0.0;
        int currentTrips = 0;
        double currentCashEarnings = 0.0; // Total cash collected
        double currentOnlineEarnings = 0.0; // Total online earnings

        if (driverDoc.exists) {
          final data = driverDoc.data()!;
          currentTotal = (data['totalEarnings'] ?? 0.0).toDouble();
          currentTrips = (data['completedTrips'] ?? 0);
          currentCashEarnings = (data['cashEarnings'] ?? 0.0).toDouble();
          currentOnlineEarnings = (data['onlineEarnings'] ?? 0.0).toDouble();
        }

        // Update earnings stats only (wallet balance is handled separately in navigation_page_complete.dart)
        Map<String, dynamic> updateData = {
          'totalEarnings': currentTotal + earnings,
          'completedTrips': currentTrips + 1,
          'lastEarningAt': FieldValue.serverTimestamp(),
        };

        if (isCash) {
          // Cash payment - add driver earnings to cashEarnings
          updateData['cashEarnings'] = currentCashEarnings + earnings;
        } else {
          // Online payment - add to onlineEarnings only
          // Note: availableBalance is handled in navigation_page_complete.dart
          updateData['onlineEarnings'] = currentOnlineEarnings + earnings;
        }

        transaction.update(driverRef, updateData);
      });
    } catch (e) {
      _log('_updateDriverTotalEarnings failed for $driverId: $e');
    }
  }

  /// Get earnings summary for a driver
  static Future<Map<String, dynamic>> getEarningsSummary(
    String driverId,
  ) async {
    _log('────────────────────────────────────────────────────────');
    _log('getEarningsSummary START');
    _log('driverId (Firebase Auth uid) = $driverId');

    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final weekStart = today.subtract(Duration(days: now.weekday - 1));
      final monthStart = DateTime(now.year, now.month, 1);
      _log(
        'Date windows: today>=$today week>=$weekStart month>=$monthStart',
      );

      final earningsDocs = await _fetchEarningsDocs(driverId);

      if (earningsDocs.isEmpty) {
        final legacyRiderIdCount = await _countEarningsWithRiderId(driverId);
        if (legacyRiderIdCount > 0) {
          _log(
            'WARNING: Found $legacyRiderIdCount earnings with riderId=$driverId '
            'but NONE with driverId — data may use old field name "riderId"',
          );
        } else {
          _log(
            'No earnings documents for driverId=$driverId. '
            'After completing a ride, check [COMPLETE_TRIP] logs — '
            'completeTrip Cloud Function should write earnings/{bookingId}',
          );
        }
      }

      double todayEarnings = 0.0;
      double weeklyEarnings = 0.0;
      double monthlyEarnings = 0.0;
      double totalEarnings = 0.0;

      // 🔥 NEW: Separate cash and online earnings
      double todayCash = 0.0, todayOnline = 0.0;
      double weeklyCash = 0.0, weeklyOnline = 0.0;
      double monthlyCash = 0.0, monthlyOnline = 0.0;
      double totalCash = 0.0, totalOnline = 0.0;

      int todayTrips = 0;
      int weeklyTrips = 0;
      int monthlyTrips = 0;
      int totalTrips = 0;

      List<Map<String, dynamic>> recentEarnings = [];
      var skippedInvalid = 0;
      var loggedSamples = 0;

      for (var doc in earningsDocs) {
        final data = doc.data();
        final completedAtRaw = data['completedAt'];
        if (completedAtRaw is! Timestamp) {
          skippedInvalid++;
          _log(
            'SKIP doc ${doc.id}: invalid completedAt=$completedAtRaw '
            'bookingId=${data['bookingId']} keys=${data.keys.toList()}',
          );
          continue;
        }
        final completedAt = completedAtRaw.toDate();

        final earnings = (data['driverEarnings'] ?? data['amount'] ?? 0.0)
            .toDouble();

        if (loggedSamples < 3) {
          loggedSamples++;
          _log(
            'Sample doc ${doc.id}: bookingId=${data['bookingId']} '
            'driverEarnings=$earnings completedAt=$completedAt '
            'paymentType=${data['paymentType']} isPaid=${data['isPaid']}',
          );
        }

        // 🔥 NEW: Check if cash or online payment
        final isPaid = data['isPaid'] ?? false;
        final paymentType = data['paymentType'] ?? (isPaid ? 'online' : 'cash');
        final isCashPayment = paymentType == 'cash' || !isPaid;

        totalEarnings += earnings;
        totalTrips++;

        // 🔥 NEW: Track cash vs online separately
        if (isCashPayment) {
          totalCash += earnings;
        } else {
          totalOnline += earnings;
        }

        // Add to recent earnings list
        recentEarnings.add({
          'id': doc.id,
          'bookingId': data['bookingId'],
          'earnings': earnings,
          'driverEarnings': earnings,
          'totalFare': data['totalFare'] ?? 0.0,
          'commissionFee': data['commissionFee'] ?? data['platformFee'] ?? 0.0,
          'commissionRate':
              data['commissionRate'] ??
              FareSettingsService.commissionLabel(
                FareSettingsService.defaultDriverCommissionRate,
              ),
          // Passenger-side breakdown (filled by completeTrip cloud fn).
          // Older earnings docs may not have these — receipt UI tolerates 0/null.
          'originalFare': data['originalFare'] ?? data['totalFare'] ?? 0.0,
          'passengerPaid': data['passengerPaid'],
          'voucherDiscount': data['voucherDiscount'] ?? 0.0,
          'voucherCode': data['voucherCode'],
          'pointsDiscount': data['pointsDiscount'] ?? 0.0,
          'referralWalletDiscount': data['referralWalletDiscount'] ?? 0.0,
          'totalDiscount': data['totalDiscount'] ?? 0.0,
          'tip': data['tip'] ?? 0.0,
          'completedAt': completedAt,
          'pickupLocation': data['pickupLocation'],
          'destination': data['destination'],
          'paymentStatus': data['paymentStatus'] ?? 'paid',
          'paymentType': paymentType,
          'paymentMethod': data['paymentMethod'] ?? paymentType,
          'isPaid': isPaid,
        });

        // Today's earnings
        if (completedAt.isAfter(today)) {
          todayEarnings += earnings;
          todayTrips++;
          if (isCashPayment) {
            todayCash += earnings;
          } else {
            todayOnline += earnings;
          }
        }

        // This week's earnings
        if (completedAt.isAfter(weekStart)) {
          weeklyEarnings += earnings;
          weeklyTrips++;
          if (isCashPayment) {
            weeklyCash += earnings;
          } else {
            weeklyOnline += earnings;
          }
        }

        // This month's earnings
        if (completedAt.isAfter(monthStart)) {
          monthlyEarnings += earnings;
          monthlyTrips++;
          if (isCashPayment) {
            monthlyCash += earnings;
          } else {
            monthlyOnline += earnings;
          }
        }
      }

      // 🔥 NEW: Get withdrawable balance from driver document
      double withdrawableBalance = 0.0;
      double riderDocTotalEarnings = 0.0;
      int riderDocCompletedTrips = 0;
      try {
        final driverDoc = await _firestore
            .collection('riders')
            .doc(driverId)
            .get();
        if (driverDoc.exists) {
          final riderData = driverDoc.data()!;
          withdrawableBalance = (riderData['availableBalance'] ?? 0.0)
              .toDouble();
          riderDocTotalEarnings = (riderData['totalEarnings'] ?? 0.0)
              .toDouble();
          riderDocCompletedTrips =
              ((riderData['completedTrips'] as num?) ?? 0).toInt();
          _log(
            'riders/$driverId profile: totalEarnings=$riderDocTotalEarnings '
            'completedTrips=$riderDocCompletedTrips '
            'cashEarnings=${riderData['cashEarnings']} '
            'onlineEarnings=${riderData['onlineEarnings']} '
            'availableBalance=$withdrawableBalance',
          );
        } else {
          _log('riders/$driverId document DOES NOT EXIST');
        }
      } catch (e) {
        _log('Failed to read riders/$driverId: $e');
      }

      if (skippedInvalid > 0) {
        _log('Skipped $skippedInvalid doc(s) with missing completedAt');
      }

      _log(
        'SUMMARY from earnings collection: docs=${earningsDocs.length} '
        'countedTrips=$totalTrips totalEarnings=$totalEarnings '
        'today=$todayEarnings weekly=$weeklyEarnings monthly=$monthlyEarnings',
      );
      if (totalTrips == 0 && riderDocCompletedTrips > 0) {
        _log(
          'NOTE: riders doc shows $riderDocCompletedTrips completed trip(s) '
          'but earnings query returned 0 — index, rules, or driverId mismatch',
        );
      }
      _log('getEarningsSummary END');
      _log('────────────────────────────────────────────────────────');

      return {
        'todayEarnings': todayEarnings,
        'weeklyEarnings': weeklyEarnings,
        'monthlyEarnings': monthlyEarnings,
        'totalEarnings': totalEarnings,
        // 🔥 NEW: Cash earnings (non-withdrawable)
        'todayCash': todayCash,
        'weeklyCash': weeklyCash,
        'monthlyCash': monthlyCash,
        'totalCash': totalCash,
        // 🔥 NEW: Online earnings (withdrawable)
        'todayOnline': todayOnline,
        'weeklyOnline': weeklyOnline,
        'monthlyOnline': monthlyOnline,
        'totalOnline': totalOnline,
        // 🔥 NEW: Withdrawable balance
        'withdrawableBalance': withdrawableBalance,
        'todayTrips': todayTrips,
        'weeklyTrips': weeklyTrips,
        'monthlyTrips': monthlyTrips,
        'totalTrips': totalTrips,
        'recentEarnings': recentEarnings.take(20).toList(),
        'averagePerTrip': totalTrips > 0 ? totalEarnings / totalTrips : 0.0,
      };
    } catch (e, st) {
      _logFirestoreError('getEarningsSummary failed', e, st);
      _log('getEarningsSummary END (error — returning zeros)');
      _log('────────────────────────────────────────────────────────');
      return {
        'todayEarnings': 0.0,
        'weeklyEarnings': 0.0,
        'monthlyEarnings': 0.0,
        'totalEarnings': 0.0,
        'todayCash': 0.0,
        'weeklyCash': 0.0,
        'monthlyCash': 0.0,
        'totalCash': 0.0,
        'todayOnline': 0.0,
        'weeklyOnline': 0.0,
        'monthlyOnline': 0.0,
        'totalOnline': 0.0,
        'withdrawableBalance': 0.0,
        'todayTrips': 0,
        'weeklyTrips': 0,
        'monthlyTrips': 0,
        'totalTrips': 0,
        'recentEarnings': [],
        'averagePerTrip': 0.0,
      };
    }
  }

  /// Get pending payments (earnings not yet paid out)
  static Future<Map<String, dynamic>> getPendingPayments(
    String driverId,
  ) async {
    try {
      final query = await _firestore
          .collection('earnings')
          .where('driverId', isEqualTo: driverId)
          .where('paymentStatus', isEqualTo: 'pending')
          .get();

      double pendingAmount = 0.0;
      int pendingCount = 0;

      for (var doc in query.docs) {
        final data = doc.data();
        pendingAmount += (data['driverEarnings'] ?? 0.0).toDouble();
        pendingCount++;
      }

      return {'pendingAmount': pendingAmount, 'pendingCount': pendingCount};
    } catch (e) {
      return {'pendingAmount': 0.0, 'pendingCount': 0};
    }
  }

  /// Mark earnings as paid
  static Future<void> markEarningsAsPaid(String earningsId) async {
    try {
      await _firestore.collection('earnings').doc(earningsId).update({
        'paymentStatus': 'paid',
        'paidAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {}
  }
}
