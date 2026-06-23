import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'auth_service.dart';
import 'fare_calculation_service.dart';
import 'rebate_points_service.dart';
import 'voucher_service.dart';
import 'geofence_service.dart';
import 'place_discount_service.dart';
import 'dart:math' as math;
import '../config/api_config.dart';

class BookingService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final AuthService _authService = AuthService();
  
  // Xendit Payment Backend URL (from .env)
  static const String _paymentBackendUrl = ApiConfig.XICAR_PAYMENT_URL;

  // Calculate fare using new comprehensive competitive pricing system
  Future<double> calculateFare(double pickupLat, double pickupLng, double destLat, double destLng) async {
    final fareBreakdown = await FareCalculationService.calculateFare(
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      destLat: destLat,
      destLng: destLng,
    );
    
    return fareBreakdown.finalTotal;
  }
  
  // Get detailed fare breakdown for UI display
  Future<FareBreakdown> getFareBreakdown(
    double pickupLat, 
    double pickupLng, 
    double destLat, 
    double destLng, {
    double? actualDistanceKm, // Optional: actual road distance from Directions API
    String? destinationName, // Destination address for geofence checking
    List<String>? stopNames, // Stop addresses for geofence checking
    List<Map<String, double>>? stopCoordinates, // Stop coordinates for geofence checking
  }) async {
    // Check geofence for destination and stops
    double geofenceMultiplier = 1.0;
    String? geofenceName;
    String? geofenceType;
    
    if (destinationName != null) {
      final geofenceResult = await GeofenceService.checkMultipleLocations(
        destinationName: destinationName,
        destLatitude: destLat,
        destLongitude: destLng,
        stopNames: stopNames,
        stopCoordinates: stopCoordinates,
      );
      
      if (geofenceResult.isInGeofence) {
        geofenceMultiplier = geofenceResult.fareMultiplier;
        geofenceName = geofenceResult.geofenceName;
        geofenceType = geofenceResult.geofenceType;
      }
    }
    
    final fareBreakdown = await FareCalculationService.calculateFare(
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      destLat: destLat,
      destLng: destLng,
      actualDistanceKm: actualDistanceKm,
      geofenceMultiplier: geofenceMultiplier,
      geofenceName: geofenceName,
      geofenceType: geofenceType,
    );

    // Check for place-based destination discount
    final placeResult = await PlaceDiscountService.checkDestination(
      destLat: destLat,
      destLng: destLng,
      fareAmount: fareBreakdown.userFare,
    );

    if (placeResult.hasDiscount) {
      final discountedUserFare = (fareBreakdown.userFare - placeResult.discountAmount).roundToDouble();
      final discountedDriverFare = (fareBreakdown.driverFare - (placeResult.discountAmount * (1 - fareBreakdown.driverCommissionRate))).roundToDouble();
      return FareBreakdown(
        baseFare: fareBreakdown.baseFare,
        distanceKm: fareBreakdown.distanceKm,
        distanceCharge: fareBreakdown.distanceCharge,
        estimatedTimeMinutes: fareBreakdown.estimatedTimeMinutes,
        timeCharge: fareBreakdown.timeCharge,
        tollFee: fareBreakdown.tollFee,
        baseTotalFare: fareBreakdown.baseTotalFare,
        driverFare: discountedDriverFare,
        userFare: discountedUserFare,
        driverCommission: fareBreakdown.driverCommission,
        userBookingFee: fareBreakdown.userBookingFee,
        driverCommissionRate: fareBreakdown.driverCommissionRate,
        geofenceMultiplier: fareBreakdown.geofenceMultiplier,
        geofenceName: fareBreakdown.geofenceName,
        geofenceType: fareBreakdown.geofenceType,
        fareBeforeMultiplier: fareBreakdown.fareBeforeMultiplier,
        isNighttime: fareBreakdown.isNighttime,
        nighttimeDiscount: fareBreakdown.nighttimeDiscount,
        placeDiscountAmount: placeResult.discountAmount,
        placeDiscountName: placeResult.placeName,
        placeDiscountType: placeResult.discountType,
        placeDiscountValue: placeResult.discountValue,
      );
    }

    return fareBreakdown;
  }
  String calculateEstimatedTime(double pickupLat, double pickupLng, double destLat, double destLng) {
    const double earthRadius = 6371; // km
    
    double lat1Rad = pickupLat * math.pi / 180;
    double lat2Rad = destLat * math.pi / 180;
    double deltaLat = (destLat - pickupLat) * math.pi / 180;
    double deltaLng = (destLng - pickupLng) * math.pi / 180;
    
    double a = math.sin(deltaLat / 2) * math.sin(deltaLat / 2) +
        math.cos(lat1Rad) * math.cos(lat2Rad) *
        math.sin(deltaLng / 2) * math.sin(deltaLng / 2);
    
    double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    double distance = earthRadius * c; // Distance in km
    
    // Assume average speed of 30 km/h in city traffic
    const double averageSpeed = 30.0;
    double timeInHours = distance / averageSpeed;
    int timeInMinutes = (timeInHours * 60).round();
    
    if (timeInMinutes < 1) {
      return '1 min';
    } else if (timeInMinutes < 60) {
      return '$timeInMinutes mins';
    } else {
      int hours = timeInMinutes ~/ 60;
      int mins = timeInMinutes % 60;
      if (mins == 0) {
        return '$hours hr';
      }
      return '$hours hr $mins mins';
    }
  }

  // Create a new booking order
  Future<String> createBooking({
    required String pickupLocation,
    required String destination,
    required double pickupLat,
    required double pickupLng,
    required double destLat,
    required double destLng,
    required double fare,
    FareBreakdown? fareBreakdown, // Detailed fare breakdown
    String? bookingType, // 'now' or 'later'
    DateTime? scheduledDateTime,
    String? paymentMethod, // 'cash', 'online', 'wallet', 'maya', 'gcash', 'qrph'
    String? chargeId, // Xendit charge ID for refunds (e-wallet/card payments)
    String? notes,
    bool? quietRide, // Quiet ride preference
    List<String>? stopAddresses, // Multiple stop addresses
    List<Map<String, double>>? stops, // Multiple stop coordinates [{latitude, longitude}, ...]
    String? pickupDetails, // Pickup instructions (e.g., "Near at gate")
    String? destinationDetails, // Destination instructions
    String? voucherCode, // Applied voucher code
    double? voucherDiscount, // Discount amount from voucher
    double? originalFare, // Original fare before voucher discount
    List<String>? voucherIds, // List of voucher document IDs (for restore on cancellation)
    bool? hasFirstRideDiscount, // Whether first-ride discount was used
    double? pointsDiscount, // Discount amount from rebate points
    double? pointsRedeemed, // Number of points redeemed
    double? referralWalletDiscount, // Discount from referral wallet
  }) async {
    try {
      // Get current user
      final user = _authService.currentUser;
      if (user == null) {
        throw Exception('User not logged in');
      }

      // Get user data
      final userData = await _authService.getUserData();
      if (userData == null) {
        throw Exception('User data not found');
      }

      // Create booking document
      final bookingData = {
        // User information
        'userId': user.uid,
        'userName': userData['fullName'] ?? 'Unknown User',
        'userEmail': userData['email'] ?? '',
        'userPhone': userData['phoneNumber'] ?? '',
        'userProfileImage': userData['profileImageUrl'] ?? '',
        'userRating': userData['totalRating'] ?? 0.0,
        'userFcmToken': userData['fcmToken'] ?? '', // For push notifications
        
        // Location information
        'pickupLocation': pickupLocation,
        'pickupLatitude': pickupLat,
        'pickupLongitude': pickupLng,
        'pickupDetails': pickupDetails ?? '', // Pickup instructions
        'destination': destination,
        'destinationLatitude': destLat,
        'destinationLongitude': destLng,
        'destinationDetails': destinationDetails ?? '', // Destination instructions
        'stops': stops ?? [], // Array of stop coordinates
        'stopAddresses': stopAddresses ?? [], // Array of stop addresses
        // Individual stop fields for driver app compatibility
        'stopDestination': (stopAddresses != null && stopAddresses.isNotEmpty) ? stopAddresses[0] : null,
        'stopLatitude': (stops != null && stops.isNotEmpty) ? stops[0]['latitude'] : null,
        'stopLongitude': (stops != null && stops.isNotEmpty) ? stops[0]['longitude'] : null,
        
        // Booking details
        'fare': fare,
        'fareBreakdown': fareBreakdown?.toMap(), // Store detailed fare breakdown
        'bookingType': bookingType ?? 'now', // 'now' or 'later'
        'scheduledDateTime': scheduledDateTime,
        'scheduledDate': scheduledDateTime != null ? Timestamp.fromDate(DateTime(scheduledDateTime.year, scheduledDateTime.month, scheduledDateTime.day)) : null,
        'scheduledTime': scheduledDateTime != null ? '${scheduledDateTime.hour.toString().padLeft(2, '0')}:${scheduledDateTime.minute.toString().padLeft(2, '0')}' : null,
        'status': (bookingType == 'later' && scheduledDateTime != null) ? 'scheduled' : 'pending',
        'paymentMethod': paymentMethod ?? 'cash', // Use selected payment method or default to cash
        'chargeId': chargeId, // Xendit charge ID for refunds (e-wallet/card payments)
        'isPaid': (paymentMethod == 'online' || paymentMethod == 'wallet' || paymentMethod == 'card' || paymentMethod?.startsWith('card_') == true || paymentMethod?.startsWith('linked_') == true || paymentMethod?.startsWith('maya_card_') == true || paymentMethod == 'maya' || paymentMethod == 'gcash' || paymentMethod == 'qrph' || paymentMethod == 'maya_linked' || paymentMethod?.startsWith('maya_linked_') == true), // true if paid online/wallet/card/ewallet, false if cash
        'paymentStatus': (paymentMethod == 'online' || paymentMethod == 'wallet' || paymentMethod == 'card' || paymentMethod?.startsWith('card_') == true || paymentMethod?.startsWith('linked_') == true || paymentMethod?.startsWith('maya_card_') == true || paymentMethod == 'maya' || paymentMethod == 'gcash' || paymentMethod == 'qrph' || paymentMethod == 'maya_linked' || paymentMethod?.startsWith('maya_linked_') == true) ? 'paid' : 'unpaid',
        'refundStatus': null, // Will be set to 'refunded' after successful refund
        'refundId': null, // Xendit refund ID
        'refundAmount': null, // Amount refunded
        'refundedAt': null, // Timestamp of refund
        'notes': notes ?? '',
        'quietRide': quietRide ?? false, // Quiet ride preference
        
        // Voucher information
        'voucherCode': voucherCode, // Applied voucher code
        'voucherDiscount': voucherDiscount ?? 0.0, // Discount amount from voucher
        'originalFare': originalFare ?? fare, // Original fare before voucher discount
        'voucherIds': voucherIds ?? [], // Voucher doc IDs for restore on expiry/cancel
        'hasFirstRideDiscount': hasFirstRideDiscount ?? false, // First-ride discount used
        
        // Rebate points information
        'pointsDiscount': pointsDiscount ?? 0.0, // Peso discount from points
        'pointsRedeemed': pointsRedeemed ?? 0.0, // Number of points used
        
        // Referral wallet information
        'referralWalletDiscount': referralWalletDiscount ?? 0.0,
        
        // Notification tracking
        'notificationSent': false, // For 30-min reminder
        'notificationSentAt': null,
        'rideReadyNotificationSent': false, // For when ride time arrives
        'rideReadyNotificationSentAt': null,
        
        // Timestamps
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        
        // Rider information (will be filled when rider accepts)
        'riderId': null,
        'riderName': null,
        'riderPhone': null,
        'riderPlateNumber': null,
        'riderCarModel': null,
        'riderRating': null,
        'riderProfileImage': null,
        
        // Trip information (will be filled during trip)
        'acceptedAt': null,
        'startedAt': null,
        'completedAt': null,
        'cancelledAt': null,
        'cancellationReason': null,
      };

      // Add to Firestore
      final docRef = await _firestore
          .collection('bookings')
          .add(bookingData);

      // Add to booking history for quick access
      await _addToBookingHistory(
        user.uid,
        pickupLocation,
        destination,
        pickupLat,
        pickupLng,
        destLat,
        destLng,
      );

      // Send confirmation SMS if it is a scheduled booking ('later') scheduled at least 30 minutes in the future.
      if (bookingType == 'later' && scheduledDateTime != null) {
        final now = DateTime.now();
        final diffInMinutes = scheduledDateTime.difference(now).inMinutes;
        if (diffInMinutes >= 30) {
          final rawPhone = (userData['phoneNumber'] ?? userData['phone'] ?? user.phoneNumber ?? '').toString();
          if (rawPhone.isNotEmpty) {
            final formattedDate = "${scheduledDateTime.year}-${scheduledDateTime.month.toString().padLeft(2, '0')}-${scheduledDateTime.day.toString().padLeft(2, '0')} ${scheduledDateTime.hour.toString().padLeft(2, '0')}:${scheduledDateTime.minute.toString().padLeft(2, '0')}";
            final message = 'XICAR: Your scheduled ride has been created!\n\n'
                'Pickup: $pickupLocation\n'
                'Destination: $destination\n'
                'Scheduled: $formattedDate\n'
                'Fare: ₱${fare.toStringAsFixed(2)}';
            
            // Send via backend (/api/sms/send-bulk) in the background
            try {
              // ELLIECODE — no-emoji scheduled-booking SMS logs.
              print('[SCHED_SMS] scheduled booking created — sending confirmation SMS to $rawPhone (scheduledFor=$formattedDate)');
              print('[SCHED_SMS] message: $message');

              http.post(
                Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/sms/send-bulk'),
                headers: {
                  'Content-Type': 'application/json',
                  'x-api-key': ApiConfig.API_SECRET_KEY,
                },
                body: jsonEncode({
                  'phones': [rawPhone],
                  'message': message,
                }),
              ).then((res) {
                print('[SCHED_SMS] response status=${res.statusCode}');
                print('[SCHED_SMS] response body=${res.body}');
              }).catchError((err) {
                print('[SCHED_SMS] send error: $err');
              });
            } catch (e) {
              print('[SCHED_SMS] failed to send scheduled booking SMS: $e');
            }
          }
        }
      }

      return docRef.id;
    } catch (e) {
      throw Exception('Failed to create booking: $e');
    }
  }

  // Rate a completed booking
  Future<void> rateBooking({
    required String bookingId,
    required String riderId,
    required int rating,
    String? review,
  }) async {
    try {
      final user = _authService.currentUser;
      if (user == null) {
        throw Exception('User not logged in');
      }

      // Get user data for the rating
      final userData = await _authService.getUserData();
      if (userData == null) {
        throw Exception('User data not found');
      }

      // Get booking data to fetch driver/rider info
      final bookingDoc = await _firestore.collection('bookings').doc(bookingId).get();
      if (!bookingDoc.exists) {
        throw Exception('Booking not found');
      }
      final bookingData = bookingDoc.data() ?? {};

      // Create rating entry - contains ONLY CUSTOMER/USER info who is rating
      final ratingEntry = {
        'bookingId': bookingId,
        'rating': rating,
        'review': review?.isEmpty == true ? null : review,
        'userId': user.uid,
        'userName': userData['fullName'] ?? 'Anonymous',
        'userProfileImage': userData['profileImageUrl'] ?? '',
        'createdAt': Timestamp.now(),
      };
      
      
      final docRef = _firestore.collection('DriversRating').doc(riderId);
      
      // Check if rating already exists for this booking
      final existingDoc = await docRef.get();
      List<dynamic> existingRatings = [];
      
      if (existingDoc.exists) {
        final data = existingDoc.data() ?? {};
        existingRatings = List.from(data['ratings'] ?? []);
      }
      
      // Find and remove existing rating for this booking (if any)
      existingRatings.removeWhere((r) => 
        r['bookingId'] == bookingId && r['userId'] == user.uid
      );
      
      // Add the new/updated rating
      existingRatings.add(ratingEntry);
      
      // Get rider/driver data from booking
      final riderName = bookingData['riderName'] ?? 'Driver';
      final vehicleModel = bookingData['riderCarModel'] ?? 'N/A';
      final plateNumber = bookingData['riderPlateNumber'] ?? 'N/A';
      
      // Outer document contains DRIVER info
      final dataToWrite = {
        'driverId': riderId,
        'driverName': riderName,
        'driverProfileImage': '',
        'vehicleModel': vehicleModel,
        'plateNumber': plateNumber,
        'ratings': existingRatings,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      
      await docRef.set(dataToWrite, SetOptions(merge: true));

      // Also update the booking to mark it as rated
      await _firestore
          .collection('bookings')
          .doc(bookingId)
          .update({
        'userRating': rating,
        'userReview': review ?? '',
        'ratedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

    } catch (e) {
      throw Exception('Failed to rate booking: $e');
    }
  }

  // Get rider ratings and reviews
  Future<Map<String, dynamic>?> getRiderRating(String riderId) async {
    try {
      final doc = await _firestore
          .collection('RatingsAndReview')
          .doc(riderId)
          .get();

      if (doc.exists) {
        return doc.data();
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  // Add booking to user's history collection
  Future<void> _addToBookingHistory(
    String userId,
    String pickupLocation,
    String destination,
    double pickupLat,
    double pickupLng,
    double destLat,
    double destLng,
  ) async {
    try {
      await _firestore
          .collection('users')
          .doc(userId)
          .collection('booking_history')
          .add({
        'pickupLocation': pickupLocation,
        'pickupLatitude': pickupLat,
        'pickupLongitude': pickupLng,
        'destination': destination,
        'destinationLatitude': destLat,
        'destinationLongitude': destLng,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // Don't throw error, history is optional
    }
  }

  // Get user's recent destinations from history
  Future<List<Map<String, dynamic>>> getRecentDestinations({int limit = 5}) async {
    try {
      final user = _authService.currentUser;
      if (user == null) {
        return [];
      }

      final querySnapshot = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('booking_history')
          .orderBy('timestamp', descending: true)
          .limit(limit)
          .get();

      return querySnapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();
    } catch (e) {
      return [];
    }
  }

  // Get user's booking history
  Future<List<Map<String, dynamic>>> getUserBookings() async {
    try {
      final user = _authService.currentUser;
      if (user == null) {
        throw Exception('User not logged in');
      }

      final querySnapshot = await _firestore
          .collection('bookings')
          .where('userId', isEqualTo: user.uid)
          .orderBy('createdAt', descending: true)
          .get();

      return querySnapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();
    } catch (e) {
      return [];
    }
  }

  // Get real-time stream of user bookings
  Stream<List<Map<String, dynamic>>> getUserBookingsStream() {
    try {
      final user = _authService.currentUser;
      if (user == null) {
        return Stream.value([]);
      }

      return _firestore
          .collection('bookings')
          .where('userId', isEqualTo: user.uid)
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map((snapshot) {
        return snapshot.docs.map((doc) {
          final data = doc.data();
          data['id'] = doc.id;
          return data;
        }).toList();
      });
    } catch (e) {
      return Stream.value([]);
    }
  }

  // Cancel a booking with automatic refund for e-wallet payments
  Future<Map<String, dynamic>> cancelBooking(String bookingId, String reason) async {
    try {
      // First, get the booking to check if it was paid with e-wallet
      final bookingDoc = await _firestore
          .collection('bookings')
          .doc(bookingId)
          .get();
      
      if (!bookingDoc.exists) {
        throw Exception('Booking not found');
      }
      
      final bookingData = bookingDoc.data()!;
      final paymentMethod = bookingData['paymentMethod'] as String?;
      // A ride is considered paid if either the flag is true OR Maya's
      // webhook has already stamped PAYMENT_SUCCESS on the doc. The flag
      // is sometimes false for legacy Maya-card bookings that were
      // created before the webhook arrived.
      final rawIsPaid = bookingData['isPaid'] as bool? ?? false;
      final mayaStatus = (bookingData['mayaPaymentStatus'] as String? ?? '').toUpperCase();
      final hasMayaPaymentId = (bookingData['mayaPaymentId'] as String? ?? '').isNotEmpty;
      final isPaid = rawIsPaid || mayaStatus == 'SUCCESS' || hasMayaPaymentId;
      final chargeId = bookingData['chargeId'] as String?;
      final refundStatus = bookingData['refundStatus'] as String?;
      
      // Update booking status to cancelled
      await _firestore
          .collection('bookings')
          .doc(bookingId)
          .update({
        'status': 'cancelled',
        'cancelledBy': 'user',
        'cancelledAt': FieldValue.serverTimestamp(),
        'cancellationReason': reason,
        'updatedAt': FieldValue.serverTimestamp(),
      });


      // Refund rebate points only if cancelled while still searching (no driver found)
      final pointsRedeemed = (bookingData['pointsRedeemed'] as num?)?.toDouble() ?? 0.0;
      final userId = bookingData['userId'] as String?;
      final bookingStatus = bookingData['status'] as String?;
      final riderId = bookingData['riderId'] as String?;
      final hasDriverAssigned = riderId != null && riderId.isNotEmpty;
      // Only refund if no driver was assigned (still in searching/pending state)
      if (pointsRedeemed > 0 && userId != null && !hasDriverAssigned) {
        try {
          await RebatePointsService().refundPoints(
            userId: userId,
            pointsToRefund: pointsRedeemed,
            bookingId: bookingId,
          );
          // Mark points as refunded on the booking
          await _firestore.collection('bookings').doc(bookingId).update({
            'pointsRefunded': true,
          });
        } catch (e) {
        }
      }

      // Revert voucher usage if cancelled before driver was found
      final voucherIds = (bookingData['voucherIds'] as List<dynamic>?)?.cast<String>() ?? [];
      if (voucherIds.isNotEmpty && !hasDriverAssigned) {
        final voucherService = VoucherService();
        for (final vid in voucherIds) {
          try {
            await voucherService.revertVoucherUsage(vid);
          } catch (e) {
          }
        }
        await _firestore.collection('bookings').doc(bookingId).update({
          'vouchersReverted': true,
        });
      }

      // Check if we need to process a refund
      Map<String, dynamic> result = {
        'cancelled': true,
        'refunded': false,
        'refundMessage': null,
      };
      
      // Process automatic refund for e-wallet and card payments
      final refundablePayments = ['gcash', 'maya', 'paymaya', 'maya_linked', 'maya_card', 'card', 'credit_card', 'debit_card', 'online'];
      final pm = (paymentMethod ?? '').toLowerCase();
      print('🧾 [cancelBooking] booking=$bookingId paymentMethod=$pm isPaid=$isPaid refundStatus=$refundStatus');
      if (isPaid &&
          refundStatus != 'refunded' &&
          paymentMethod != null &&
          (refundablePayments.contains(pm) ||
              pm.startsWith('card_') ||
              pm.startsWith('maya_linked_') ||
              pm.startsWith('maya_card_') ||
              pm.startsWith('linked_'))) {
        print('🧾 [cancelBooking] → will call processAutoRefund');
        
        
        try {
          final refundResult = await processAutoRefund(bookingId, reason);
          result['refunded'] = refundResult['refunded'] ?? false;
          result['refundMessage'] = refundResult['message'];
          result['refundId'] = refundResult['refundId'];
          
          if (result['refunded']) {
          } else {
          }
        } catch (refundError) {
          result['refundError'] = refundError.toString();
        }
      }
      
      return result;
    } catch (e) {
      throw Exception('Failed to cancel booking: $e');
    }
  }
  
  // Process automatic refund via Xendit backend.
  //
  // Routes refunds to the correct backend API for the payment type:
  //  • Native Maya (Maya wallet/card linking) → /api/maya/refund/void. These
  //    have no Xendit chargeId, so the Xendit refund path can't process them —
  //    they must be voided/refunded via Maya's direct API.
  //  • GCash / card / legacy Xendit e-wallet → /api/payments/refunds/auto,
  //    which refunds via Xendit or credits the in-app wallet as a fallback.
  Future<Map<String, dynamic>> processAutoRefund(String bookingId, String reason) async {
    try {
      final paymentApiKey = await ApiConfig.getPaymentApiKey();

      // Detect an OLD native-Maya booking (Maya wallet/card linking) from its
      // stored Maya ids or a maya_* provider/method. GCash/Maya/QRPH are now
      // charged via Xendit (provider `xendit_*`), so the method name alone must
      // NOT route to the Maya void — they refund through Xendit.
      bool isNativeMaya = false;
      try {
        final bookingSnap =
            await _firestore.collection('bookings').doc(bookingId).get();
        final b = bookingSnap.data() ?? {};
        final pm = (b['paymentMethod'] ?? '').toString().toLowerCase();
        final provider = (b['paymentProvider'] ?? '').toString().toLowerCase();
        isNativeMaya = b['mayaPaymentId'] != null ||
            b['mayaTransactionReferenceNo'] != null ||
            b['mayaRequestReferenceNumber'] != null ||
            provider.startsWith('maya') ||
            pm.startsWith('maya_');
      } catch (_) {}

      final endpoint = isNativeMaya
          ? '/api/maya/refund/void'
          : '/api/payments/refunds/auto';

      print('🧾 [processAutoRefund] POST $endpoint bookingId=$bookingId (nativeMaya=$isNativeMaya)');
      final response = await http.post(
        Uri.parse('$_paymentBackendUrl$endpoint'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': paymentApiKey,
        },
        body: jsonEncode({
          'bookingId': bookingId,
          'reason': reason,
        }),
      );
      print('🧾 [processAutoRefund] status=${response.statusCode} body=${response.body}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return {
          'refunded': data['refunded'] ?? false,
          'refundId': data['refundId'] ?? data['refundRequestReferenceNo'],
          'message': data['message'],
          'amount': data['amount'],
          // Xendit path uses `requiresManualRefund`; the Maya void path uses
          // `requires_manual` — accept either.
          'requires_manual':
              data['requiresManualRefund'] == true || data['requires_manual'] == true,
          'refunded_to': data['refundedTo'],
        };
      } else {
        final errorData = jsonDecode(response.body);
        return {
          'refunded': false,
          'message': errorData['message'] ?? 'Refund request failed',
        };
      }
    } catch (e) {
      return {
        'refunded': false,
        'message': 'Network error: $e',
      };
    }
  }

  // Listen to booking status changes
  Stream<DocumentSnapshot> listenToBooking(String bookingId) {
    return _firestore
        .collection('bookings')
        .doc(bookingId)
        .snapshots();
  }

  // Rate a completed ride
  Future<void> rateRide(String bookingId, double rating, String? review) async {
    try {
      await _firestore
          .collection('bookings')
          .doc(bookingId)
          .update({
        'userRating': rating,
        'userReview': review ?? '',
        'ratedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

    } catch (e) {
      throw Exception('Failed to rate ride: $e');
    }
  }
}
