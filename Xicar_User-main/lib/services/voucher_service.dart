import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class VoucherResult {
  final bool isValid;
  final String message;
  final double discountAmount;
  final Map<String, dynamic>? voucher;
  final String? voucherId;
  final String? title;
  final String? discountType; // 'percentage' or 'fixed'
  final double? discountValue;
  final double? maximumDiscount;
  final double? minimumAmount;

  VoucherResult({
    required this.isValid,
    required this.message,
    this.discountAmount = 0,
    this.voucher,
    this.voucherId,
    this.title,
    this.discountType,
    this.discountValue,
    this.maximumDiscount,
    this.minimumAmount,
  });

  factory VoucherResult.invalid(String message) {
    return VoucherResult(isValid: false, message: message, discountAmount: 0);
  }

  factory VoucherResult.valid({
    required String voucherId,
    required String title,
    required String discountType,
    required double discountValue,
    required double discountAmount,
    required String message,
    required Map<String, dynamic> voucher,
    double? maximumDiscount,
    double? minimumAmount,
  }) {
    return VoucherResult(
      isValid: true,
      message: message,
      discountAmount: discountAmount,
      voucher: voucher,
      voucherId: voucherId,
      title: title,
      discountType: discountType,
      discountValue: discountValue,
      maximumDiscount: maximumDiscount,
      minimumAmount: minimumAmount,
    );
  }

  // Calculate discount amount for a given fare
  double calculateDiscount(double fareAmount) {
    if (!isValid || discountType == null || discountValue == null) return 0;

    double discount = 0;
    if (discountType == 'percentage') {
      discount = fareAmount * (discountValue! / 100);
      // Apply maximum discount cap if set
      if (maximumDiscount != null && maximumDiscount! > 0 && discount > maximumDiscount!) {
        discount = maximumDiscount!;
      }
    } else {
      // Fixed amount discount
      discount = discountValue!;
    }

    // Don't allow discount to exceed fare
    if (discount > fareAmount) {
      discount = fareAmount;
    }

    return discount;
  }
}

class VoucherService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Singleton pattern
  static final VoucherService _instance = VoucherService._internal();
  factory VoucherService() => _instance;
  VoucherService._internal();

  /// Validate a voucher code and return the voucher details if valid
  Future<VoucherResult> validateVoucher(String code, double fareAmount) async {
    try {
      final uppercaseCode = code.trim().toUpperCase();
      
      if (uppercaseCode.isEmpty) {
        return VoucherResult.invalid('Please enter a voucher code');
      }

      // Query for the voucher by code
      final querySnapshot = await _firestore
          .collection('PromotionOrDiscount')
          .where('code', isEqualTo: uppercaseCode)
          .limit(1)
          .get();

      if (querySnapshot.docs.isEmpty) {
        return VoucherResult.invalid('Invalid voucher code');
      }

      final doc = querySnapshot.docs.first;
      final data = doc.data();

      // Check status
      final status = data['status'] as String?;
      if (status != 'active') {
        return VoucherResult.invalid('This voucher is no longer active');
      }

      // Check dates
      final now = DateTime.now();
      final startDate = (data['startDate'] as Timestamp?)?.toDate();
      final endDate = (data['endDate'] as Timestamp?)?.toDate();

      if (startDate != null && now.isBefore(startDate)) {
        return VoucherResult.invalid('This voucher is not yet valid');
      }

      if (endDate != null && now.isAfter(endDate)) {
        return VoucherResult.invalid('This voucher has expired');
      }

      // Check usage limit
      final usageLimit = (data['usageLimit'] as num?)?.toInt() ?? 0;
      final usedCount = (data['usedCount'] as num?)?.toInt() ?? 0;
      
      if (usageLimit > 0 && usedCount >= usageLimit) {
        return VoucherResult.invalid('This voucher has reached its usage limit');
      }

      // Check per-user usage limit
      final perUserLimit = (data['perUserLimit'] as num?)?.toInt() ?? 0;
      if (perUserLimit > 0) {
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          final userUsage = data['userUsage'] as Map<String, dynamic>? ?? {};
          final userUsedCount = (userUsage[user.uid] as num?)?.toInt() ?? 0;
          if (userUsedCount >= perUserLimit) {
            return VoucherResult.invalid('You have already used this voucher $perUserLimit time${perUserLimit > 1 ? 's' : ''}');
          }
        }
      }

      // Check minimum amount
      final minimumAmount = (data['minimumAmount'] as num?)?.toDouble() ?? 0;
      if (fareAmount < minimumAmount) {
        return VoucherResult.invalid('Minimum fare of ₱${minimumAmount.toStringAsFixed(0)} required for this voucher');
      }

      // Calculate discount amount
      final discountType = data['discountType'] as String? ?? 'percentage';
      final discountValue = (data['discountValue'] as num?)?.toDouble() ?? 0;
      final maximumDiscount = (data['maximumDiscount'] as num?)?.toDouble();
      
      double calculatedDiscount = 0;
      if (discountType == 'percentage') {
        calculatedDiscount = fareAmount * (discountValue / 100);
        if (maximumDiscount != null && maximumDiscount > 0 && calculatedDiscount > maximumDiscount) {
          calculatedDiscount = maximumDiscount;
        }
      } else {
        calculatedDiscount = discountValue;
      }
      if (calculatedDiscount > fareAmount) {
        calculatedDiscount = fareAmount;
      }

      // Build voucher map with id
      final voucherData = {
        'id': doc.id,
        'code': uppercaseCode,
        ...data,
      };

      // Voucher is valid!
      return VoucherResult.valid(
        voucherId: doc.id,
        title: data['title'] as String? ?? 'Discount',
        discountType: discountType,
        discountValue: discountValue,
        discountAmount: calculatedDiscount,
        message: discountType == 'percentage' 
            ? '${discountValue.toStringAsFixed(0)}% discount applied!' 
            : '₱${discountValue.toStringAsFixed(0)} discount applied!',
        voucher: voucherData,
        maximumDiscount: maximumDiscount,
        minimumAmount: minimumAmount,
      );

    } catch (e) {
      return VoucherResult.invalid('Failed to validate voucher. Please try again.');
    }
  }

  /// Mark a voucher as used (increment usage count + per-user tracking)
  Future<bool> useVoucher(String voucherId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final updateData = <String, dynamic>{
        'usedCount': FieldValue.increment(1),
        'lastUsedAt': FieldValue.serverTimestamp(),
      };
      
      // Track per-user usage
      if (user != null) {
        updateData['userUsage.${user.uid}'] = FieldValue.increment(1);
      }
      
      await _firestore.collection('PromotionOrDiscount').doc(voucherId).update(updateData);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Revert voucher usage (decrement usage count + per-user tracking)
  /// Used when a booking is cancelled before a driver is found.
  Future<bool> revertVoucherUsage(String voucherId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final updateData = <String, dynamic>{
        'usedCount': FieldValue.increment(-1),
      };

      if (user != null) {
        updateData['userUsage.${user.uid}'] = FieldValue.increment(-1);
      }

      await _firestore.collection('PromotionOrDiscount').doc(voucherId).update(updateData);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Get all active vouchers (for displaying available promotions)
  Future<List<Map<String, dynamic>>> getActiveVouchers() async {
    try {
      final now = Timestamp.now();
      final querySnapshot = await _firestore
          .collection('PromotionOrDiscount')
          .where('status', isEqualTo: 'active')
          .get();

      final vouchers = <Map<String, dynamic>>[];
      final currentUid = FirebaseAuth.instance.currentUser?.uid;
      for (final doc in querySnapshot.docs) {
        final data = doc.data();
        final startDate = data['startDate'] as Timestamp?;
        final endDate = data['endDate'] as Timestamp?;
        
        // Filter by date
        if (startDate != null && now.compareTo(startDate) < 0) continue;
        if (endDate != null && now.compareTo(endDate) > 0) continue;
        
        // Skip vouchers assigned to a different user
        final assignedTo = data['assignedTo'] as String?;
        if (assignedTo != null && assignedTo.isNotEmpty && assignedTo != currentUid) continue;

        // Check usage limit
        final usageLimit = (data['usageLimit'] as num?)?.toInt() ?? 0;
        final usedCount = (data['usedCount'] as num?)?.toInt() ?? 0;
        if (usageLimit > 0 && usedCount >= usageLimit) continue;

        // Check per-user usage limit
        final perUserLimit = (data['perUserLimit'] as num?)?.toInt() ?? 0;
        if (perUserLimit > 0) {
          final user = FirebaseAuth.instance.currentUser;
          if (user != null) {
            final userUsage = data['userUsage'] as Map<String, dynamic>? ?? {};
            final userUsedCount = (userUsage[user.uid] as num?)?.toInt() ?? 0;
            if (userUsedCount >= perUserLimit) continue;
          }
        }

        vouchers.add({
          'id': doc.id,
          ...data,
        });
      }

      return vouchers;
    } catch (e) {
      return [];
    }
  }

  /// Auto-detect the best applicable promotion for a given fare
  /// Returns the promotion that gives the highest discount
  Future<VoucherResult?> getAutoApplyPromotion(double fareAmount) async {
    try {
      final activeVouchers = await getActiveVouchers();
      
      if (activeVouchers.isEmpty) {
        return null;
      }

      VoucherResult? bestPromotion;
      double bestDiscount = 0;

      for (final voucher in activeVouchers) {
        // Check if auto-apply is enabled (promotions without code or with autoApply flag)
        final code = voucher['code'] as String?;
        final autoApply = voucher['autoApply'] as bool? ?? (code == null || code.isEmpty);
        
        if (!autoApply) continue;

        // Check minimum amount
        final minimumAmount = (voucher['minimumAmount'] as num?)?.toDouble() ?? 0;
        if (fareAmount < minimumAmount) continue;

        // Calculate discount
        final discountType = voucher['discountType'] as String? ?? 'percentage';
        final discountValue = (voucher['discountValue'] as num?)?.toDouble() ?? 0;
        final maximumDiscount = (voucher['maximumDiscount'] as num?)?.toDouble();

        double calculatedDiscount = 0;
        if (discountType == 'percentage') {
          calculatedDiscount = fareAmount * (discountValue / 100);
          if (maximumDiscount != null && maximumDiscount > 0 && calculatedDiscount > maximumDiscount) {
            calculatedDiscount = maximumDiscount;
          }
        } else {
          calculatedDiscount = discountValue;
        }
        if (calculatedDiscount > fareAmount) {
          calculatedDiscount = fareAmount;
        }

        // Track the best promotion (highest discount)
        if (calculatedDiscount > bestDiscount) {
          bestDiscount = calculatedDiscount;
          bestPromotion = VoucherResult.valid(
            voucherId: voucher['id'] as String,
            title: voucher['title'] as String? ?? 'Discount',
            discountType: discountType,
            discountValue: discountValue,
            discountAmount: calculatedDiscount,
            message: discountType == 'percentage' 
                ? '${discountValue.toStringAsFixed(0)}% discount auto-applied!' 
                : '₱${discountValue.toStringAsFixed(0)} discount auto-applied!',
            voucher: voucher,
            maximumDiscount: maximumDiscount,
            minimumAmount: minimumAmount,
          );
        }
      }

      return bestPromotion;
    } catch (e) {
      return null;
    }
  }

  /// Check if the current user is eligible for the first-ride discount
  /// Tracks actual usage of the discount (not just completed rides)
  Future<VoucherResult?> getFirstRideDiscount(double fareAmount) async {
    try {
      // 1. Load settings from AppSettings/firstRideDiscount
      final settingsDoc = await _firestore
          .collection('AppSettings')
          .doc('firstRideDiscount')
          .get();

      if (!settingsDoc.exists) return null;
      final settings = settingsDoc.data()!;
      final enabled = settings['enabled'] as bool? ?? false;
      if (!enabled) return null;

      final discountAmount = (settings['discountAmount'] as num?)?.toDouble() ?? 10;
      final eligibleRides = (settings['eligibleRides'] as num?)?.toInt() ?? 3;

      // 2. Get current user
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;

      // 3. Check per-user usage tracker (users/{uid}/discountTracking/firstRideDiscount)
      final trackingDoc = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('discountTracking')
          .doc('firstRideDiscount')
          .get();

      final usedCount = trackingDoc.exists
          ? (trackingDoc.data()?['usedCount'] as num?)?.toInt() ?? 0
          : 0;


      if (usedCount >= eligibleRides) {
        return null; // User has used up all their first-ride discounts
      }

      final ridesRemaining = eligibleRides - usedCount;
      final actualDiscount = discountAmount > fareAmount ? fareAmount : discountAmount;

      return VoucherResult.valid(
        voucherId: 'first_ride_discount',
        title: '₱${discountAmount.toStringAsFixed(0)} New User Discount',
        discountType: 'fixed',
        discountValue: discountAmount,
        discountAmount: actualDiscount,
        message: '₱${discountAmount.toStringAsFixed(0)} off — $ridesRemaining ride${ridesRemaining == 1 ? '' : 's'} remaining!',
        voucher: {
          'id': 'first_ride_discount',
          'title': '₱${discountAmount.toStringAsFixed(0)} New User Discount',
          'discountType': 'fixed',
          'discountValue': discountAmount,
          'autoApply': true,
          'isFirstRideDiscount': true,
        },
      );
    } catch (e) {
      return null;
    }
  }

  /// Increment the first-ride discount usage counter for the current user
  Future<void> useFirstRideDiscount() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final trackingRef = _firestore
          .collection('users')
          .doc(user.uid)
          .collection('discountTracking')
          .doc('firstRideDiscount');

      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(trackingRef);
        if (snapshot.exists) {
          transaction.update(trackingRef, {
            'usedCount': FieldValue.increment(1),
            'lastUsedAt': FieldValue.serverTimestamp(),
          });
        } else {
          transaction.set(trackingRef, {
            'usedCount': 1,
            'createdAt': FieldValue.serverTimestamp(),
            'lastUsedAt': FieldValue.serverTimestamp(),
          });
        }
      });
    } catch (e) {
    }
  }
}
