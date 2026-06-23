import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class PaymentService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Add wallet balance to user document
  Future<void> addWalletBalance(String userId, double amount) async {
    try {
      await _firestore.collection('users').doc(userId).update({
        'walletBalance': FieldValue.increment(amount),
        'lastTopUp': FieldValue.serverTimestamp(),
        'lastTopUpAmount': amount,
      });
    } catch (e) {
      throw Exception('Failed to update wallet balance');
    }
  }

  // Get current wallet balance
  Future<double> getWalletBalance(String userId) async {
    try {
      final doc = await _firestore.collection('users').doc(userId).get();
      return (doc.data()?['walletBalance'] ?? 0.0).toDouble();
    } catch (e) {
      return 0.0;
    }
  }

  // Create payment record
  Future<String> createPaymentRecord({
    required String userId,
    required String orderId,
    required double amount,
    required String paymentMethod,
    required String status,
    required String paymentId,
    String? externalId,
    String? description,
  }) async {
    try {
      final paymentData = {
        'userId': userId,
        'orderId': orderId,
        'amount': amount,
        'paymentMethod': paymentMethod,
        'status': status, // 'pending', 'paid', 'failed', 'expired'
        'paymentId': paymentId,
        'externalId': externalId,
        'description': description ?? 'Wallet Top-up',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'processedAt': status == 'paid' ? FieldValue.serverTimestamp() : null,
      };

      final docRef = await _firestore.collection('payments').add(paymentData);
      return docRef.id;
    } catch (e) {
      throw Exception('Failed to create payment record');
    }
  }

  // Update payment status
  Future<void> updatePaymentStatus(String paymentId, String status, {Map<String, dynamic>? additionalData}) async {
    try {
      final updateData = {
        'status': status,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (status == 'paid') {
        updateData['processedAt'] = FieldValue.serverTimestamp();
      }

      if (additionalData != null) {
        updateData.addAll(additionalData.map((key, value) => MapEntry(key, value as Object)));
      }

      // Find payment by paymentId (Xendit payment ID)
      final query = await _firestore
          .collection('payments')
          .where('paymentId', isEqualTo: paymentId)
          .limit(1)
          .get();

      if (query.docs.isNotEmpty) {
        await query.docs.first.reference.update(updateData);
      } else {
      }
    } catch (e) {
      throw Exception('Failed to update payment status');
    }
  }

  // Process successful payment
  Future<void> processSuccessfulPayment({
    required String paymentId,
    required String externalId,
    required double amount,
    required String paymentMethod,
  }) async {
    try {
      // Update payment status
      await updatePaymentStatus(paymentId, 'paid', additionalData: {
        'paymentMethod': paymentMethod,
        'processedAmount': amount,
      });

      // Extract userId from externalId (format: topup_userId_timestamp)
      final parts = externalId.split('_');
      if (parts.length >= 2) {
        final userId = parts[1];
        
        // Add amount to wallet balance
        await addWalletBalance(userId, amount);
        
      } else {
      }
    } catch (e) {
      throw Exception('Failed to process successful payment');
    }
  }

  // Process failed payment
  Future<void> processFailedPayment({
    required String paymentId,
    required String reason,
  }) async {
    try {
      await updatePaymentStatus(paymentId, 'failed', additionalData: {
        'failureReason': reason,
      });
      
    } catch (e) {
      throw Exception('Failed to process failed payment');
    }
  }

  // Get payment history for user
  Future<List<Map<String, dynamic>>> getPaymentHistory(String userId, {int limit = 20}) async {
    try {
      final query = await _firestore
          .collection('payments')
          .where('userId', isEqualTo: userId)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();

      return query.docs.map((doc) {
        final data = doc.data();
        return {
          'id': doc.id,
          ...data,
        };
      }).toList();
    } catch (e) {
      return [];
    }
  }

  // Get recent payments (for admin/monitoring)
  Future<List<Map<String, dynamic>>> getRecentPayments({int limit = 50}) async {
    try {
      final query = await _firestore
          .collection('payments')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();

      return query.docs.map((doc) {
        final data = doc.data();
        return {
          'id': doc.id,
          ...data,
        };
      }).toList();
    } catch (e) {
      return [];
    }
  }

  // Deduct wallet balance (for ride payments)
  Future<bool> deductWalletBalance(String userId, double amount) async {
    try {
      final currentBalance = await getWalletBalance(userId);
      
      if (currentBalance < amount) {
        return false;
      }

      await _firestore.collection('users').doc(userId).update({
        'walletBalance': FieldValue.increment(-amount),
        'lastDeduction': FieldValue.serverTimestamp(),
        'lastDeductionAmount': amount,
      });

      return true;
    } catch (e) {
      return false;
    }
  }

  // Create ride payment record
  Future<String> createRidePayment({
    required String userId,
    required String bookingId,
    required double amount,
    required String paymentMethod,
    String? description,
  }) async {
    try {
      final paymentData = {
        'userId': userId,
        'bookingId': bookingId,
        'amount': amount,
        'paymentMethod': paymentMethod,
        'status': 'paid',
        'type': 'ride_payment',
        'description': description ?? 'Ride Payment',
        'createdAt': FieldValue.serverTimestamp(),
        'processedAt': FieldValue.serverTimestamp(),
      };

      final docRef = await _firestore.collection('payments').add(paymentData);
      
      // Deduct from wallet if using wallet payment
      if (paymentMethod == 'wallet') {
        await deductWalletBalance(userId, amount);
      }

      return docRef.id;
    } catch (e) {
      throw Exception('Failed to create ride payment record');
    }
  }
}
