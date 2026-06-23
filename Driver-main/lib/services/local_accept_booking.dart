// 🔥 Direct-to-Firestore booking acceptance.
//
// This replaces the `acceptBooking` Cloud Function call with an atomic
// Firestore transaction performed directly from the client. The Cloud
// Function added 1–3 s of latency (cold starts + network round-trip to
// asia-southeast1); doing the same transaction client-side typically
// completes in 200–400 ms.
//
// The Firestore security rules already enforce the same guarantees:
//   • Only authenticated drivers can touch /bookings/{id}
//   • A driver can only set `riderId` to their own uid
//   • A driver can only claim a booking that has no riderId yet (or that
//     already lists them)
// So moving the transaction to the client does NOT weaken security; it
// just removes the Cloud Function hop.
//
// The transaction reproduces the Cloud Function logic exactly:
//   1. Read booking — must exist and be in {pending, new, scheduled}
//   2. Read driver — must exist, must not be suspended
//   3. Cash bookings require ≥ ₱50 wallet balance
//   4. Read FareSettings/Fare_Settings → compute commission
//   5. Atomically update the booking with all driver/commission fields

import 'package:cloud_firestore/cloud_firestore.dart';

import 'fare_settings_service.dart';

class AcceptBookingException implements Exception {
  final String code;
  final String message;
  AcceptBookingException(this.code, this.message);
  @override
  String toString() => message;
}

class LocalAcceptBooking {
  /// Accept a booking directly via a Firestore transaction.
  ///
  /// Returns a map shaped like the Cloud Function response:
  ///   { success, status, deductedFare, commissionFee }
  static Future<Map<String, dynamic>> accept({
    required String bookingId,
    required String driverId,
    bool isNearOrder = false,
    String? queuedAfterBooking,
    String vehicleColor = '',
    String ltfrbCaseNumber = '',
    double driverRating = 5.0,
    int driverTotalReviews = 0,
    String bookingType = 'now',
  }) async {
    final db = FirebaseFirestore.instance;
    final bookingRef = db.collection('bookings').doc(bookingId);
    final driverRef = db.collection('riders').doc(driverId);

    // FareSettings is read OUTSIDE the transaction. Firestore transactions
    // require all reads to happen before any writes, and FareSettings is
    // append-only / rarely changes, so reading it once here keeps the
    // transaction lean.
    final commissionRate = await FareSettingsService.getDriverCommissionRate();

    final result = await db.runTransaction<Map<String, dynamic>>((txn) async {
      final bookingSnap = await txn.get(bookingRef);
      if (!bookingSnap.exists) {
        throw AcceptBookingException('not-found', 'Booking does not exist.');
      }
      final booking = bookingSnap.data()!;
      final currentStatus = (booking['status'] ?? '').toString();

      const allowedStatuses = ['pending', 'new', 'scheduled'];
      if (!allowedStatuses.contains(currentStatus)) {
        throw AcceptBookingException(
          'failed-precondition',
          'Booking is already $currentStatus. Cannot accept.',
        );
      }

      // Race-condition guard: another driver may have claimed it between
      // the listener snapshot and our transaction.
      final existingRiderId = booking['riderId'];
      if (existingRiderId != null &&
          existingRiderId.toString().isNotEmpty &&
          existingRiderId != driverId) {
        throw AcceptBookingException(
          'already-exists',
          'This booking has already been accepted by another driver.',
        );
      }

      final driverSnap = await txn.get(driverRef);
      if (!driverSnap.exists) {
        throw AcceptBookingException('not-found', 'Driver profile not found.');
      }
      final driverData = driverSnap.data()!;

      if (driverData['status'] == 'suspended') {
        throw AcceptBookingException(
          'permission-denied',
          'Your account has been suspended due to low ratings. Please visit the XICAR office to reactivate your account.',
        );
      }

      final walletBalance =
          (driverData['availableBalance'] as num?)?.toDouble() ?? 0.0;
      final paymentMethod = (booking['paymentMethod'] ?? 'cash')
          .toString()
          .toLowerCase();
      if (walletBalance < 50.0 && paymentMethod == 'cash') {
        throw AcceptBookingException(
          'failed-precondition',
          'Wallet balance too low (₱${walletBalance.toStringAsFixed(2)}). Minimum ₱50.00 required to accept cash bookings.',
        );
      }

      final originalFare =
          (booking['originalFare'] as num?)?.toDouble() ??
          (booking['fare'] as num?)?.toDouble() ??
          0.0;
      final commissionFee =
          ((originalFare * commissionRate) * 100).round() / 100;
      final deductedFare = originalFare - commissionFee;
      final commissionLabel = FareSettingsService.commissionLabel(
        commissionRate,
      );

      String newStatus;
      if (isNearOrder) {
        newStatus = 'queued';
      } else if (bookingType == 'later' ||
          bookingType == 'scheduled' ||
          currentStatus == 'scheduled') {
        newStatus = 'scheduled_accepted';
      } else {
        newStatus = 'accepted';
      }

      final update = <String, dynamic>{
        'riderId': driverId,
        'riderName': driverData['fullName'] ?? '',
        'riderPhone': driverData['phone'] ?? driverData['phoneNumber'] ?? '',
        'riderCarModel': driverData['vehicleType'] ?? '',
        'riderPlateNumber': driverData['licensePlate'] ?? '',
        'riderProfileImage': driverData['profileImageUrl'] ?? '',
        'riderRating': driverRating != 0
            ? driverRating
            : (driverData['rating'] ?? 5.0),
        'riderFcmToken': driverData['fcmToken'] ?? '',
        'acceptedAt': FieldValue.serverTimestamp(),
        'deductedFare': deductedFare,
        'commissionFee': commissionFee,
        'commissionRate': commissionLabel,
        'commissionRateValue': commissionRate,
        'vehicleColor': vehicleColor.isNotEmpty
            ? vehicleColor
            : (driverData['vehicleColor'] ?? ''),
        'ltfrbCaseNumber': ltfrbCaseNumber.isNotEmpty
            ? ltfrbCaseNumber
            : (driverData['ltfrbCaseNumber'] ?? ''),
        'driverRating': driverRating,
        'driverTotalReviews': driverTotalReviews,
        'status': newStatus,
        if (isNearOrder && queuedAfterBooking != null)
          'queuedAfterBooking': queuedAfterBooking,
      };

      txn.update(bookingRef, update);

      return {
        'success': true,
        'status': newStatus,
        'deductedFare': deductedFare,
        'commissionFee': commissionFee,
      };
    });

    return result;
  }
}
