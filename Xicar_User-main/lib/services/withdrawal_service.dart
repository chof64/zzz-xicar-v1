import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../config/api_config.dart';

class WithdrawalService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  
  // Xendit Payment Backend Server URL
  static const String _serverUrl = ApiConfig.XICAR_PAYMENT_URL;

  /// Request a payout (Manual - Admin processes)
  static Future<Map<String, dynamic>> requestWithdrawal({
    required double amount,
    required String paymentMethod,
    required Map<String, dynamic> paymentDetails,
    double processingFee = 0.0,
    double? netAmount,
    String? feeType,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('User not authenticated');

      final userId = user.uid;

      // Get user's current balance
      final userDoc = await _firestore.collection('users').doc(userId).get();
      if (!userDoc.exists) throw Exception('User profile not found');

      final currentBalance = (userDoc.data()?['walletBalance'] ?? 0.0).toDouble();

      // Validate payout amount
      if (amount <= 0) throw Exception('Invalid payout amount');
      if (amount > currentBalance) throw Exception('Insufficient balance');

      // Create payout request in payoutRequest collection
      final payoutData = {
        'userId': userId,
        'userName': userDoc.data()?['fullName'] ?? userDoc.data()?['name'] ?? 'Unknown',
        'userPhone': userDoc.data()?['phone'] ?? 'Unknown',
        'userProfileImage': userDoc.data()?['profileImageUrl'] ?? '',
        'amount': amount,
        'processingFee': processingFee,
        'netAmount': netAmount ?? (amount - processingFee),
        'feeType': feeType ?? 'none',
        'paymentMethod': paymentMethod,
        'paymentDetails': paymentDetails,
        'status': 'pending',
        'type': 'user_withdrawal',
        'requestedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': null,
        'rejectionReason': null,
        'adminNotes': null,
        'transactionId': null,
      };

      final docRef = await _firestore.collection('payoutRequest').add(payoutData);

      // Update user's wallet balance (deduct immediately, will be refunded if rejected)
      await _firestore.collection('users').doc(userId).update({
        'walletBalance': FieldValue.increment(-amount),
        'pendingWithdrawal': FieldValue.increment(amount),
        'lastWithdrawalRequest': FieldValue.serverTimestamp(),
      });

      // Record transaction
      await _firestore.collection('users').doc(userId).collection('transactions').add({
        'type': 'withdrawal',
        'amount': -amount,
        'description': 'Withdrawal to $paymentMethod',
        'paymentMethod': paymentMethod,
        'timestamp': FieldValue.serverTimestamp(),
        'status': 'pending',
        'withdrawalId': docRef.id,
      });

      return {
        'success': true,
        'withdrawalId': docRef.id,
        'message': 'Payout request submitted successfully',
      };
    } catch (e) {
      return {
        'success': false,
        'message': e.toString(),
      };
    }
  }

  /// Get payout history for a user
  static Future<List<Map<String, dynamic>>> getWithdrawalHistory(String userId) async {
    try {
      final query = await _firestore
          .collection('payoutRequest')
          .where('userId', isEqualTo: userId)
          .orderBy('requestedAt', descending: true)
          .limit(50)
          .get();

      List<Map<String, dynamic>> withdrawals = [];
      for (var doc in query.docs) {
        final data = doc.data();
        withdrawals.add({
          'id': doc.id,
          'amount': data['amount'],
          'paymentMethod': data['paymentMethod'],
          'paymentDetails': data['paymentDetails'] ?? {},
          'status': data['status'],
          'requestedAt': (data['requestedAt'] as Timestamp?)?.toDate(),
          'completedAt': (data['completedAt'] as Timestamp?)?.toDate(),
          'rejectionReason': data['rejectionReason'],
          'adminNotes': data['adminNotes'],
          'transactionId': data['transactionId'],
        });
      }

      return withdrawals;
    } catch (e) {
      return [];
    }
  }

  /// Get pending payouts count
  static Future<int> getPendingWithdrawalsCount(String userId) async {
    try {
      final query = await _firestore
          .collection('payoutRequest')
          .where('userId', isEqualTo: userId)
          .where('status', whereIn: ['pending', 'processing'])
          .get();

      return query.docs.length;
    } catch (e) {
      return 0;
    }
  }

  /// Get user's wallet balance
  static Future<Map<String, dynamic>> getWalletBalance(String userId) async {
    try {
      final userDoc = await _firestore.collection('users').doc(userId).get();
      
      if (!userDoc.exists) {
        return {
          'walletBalance': 0.0,
          'pendingWithdrawal': 0.0,
        };
      }

      final data = userDoc.data()!;
      return {
        'walletBalance': (data['walletBalance'] ?? 0.0).toDouble(),
        'pendingWithdrawal': (data['pendingWithdrawal'] ?? 0.0).toDouble(),
      };
    } catch (e) {
      return {
        'walletBalance': 0.0,
        'pendingWithdrawal': 0.0,
      };
    }
  }

  /// Cancel a pending payout request
  static Future<Map<String, dynamic>> cancelWithdrawal(String withdrawalId) async {
    try {
      final withdrawalDoc = await _firestore.collection('payoutRequest').doc(withdrawalId).get();
      
      if (!withdrawalDoc.exists) throw Exception('Payout request not found');
      
      final data = withdrawalDoc.data()!;
      final status = data['status'];
      
      if (status != 'pending') {
        throw Exception('Cannot cancel payout with status: $status');
      }

      final amount = (data['amount'] as num).toDouble();
      final userId = data['userId'];

      // Update payout status
      await _firestore.collection('payoutRequest').doc(withdrawalId).update({
        'status': 'cancelled',
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': FieldValue.serverTimestamp(),
      });

      // Refund the amount to user's wallet balance
      await _firestore.collection('users').doc(userId).update({
        'walletBalance': FieldValue.increment(amount),
        'pendingWithdrawal': FieldValue.increment(-amount),
      });

      return {
        'success': true,
        'message': 'Payout request cancelled successfully',
      };
    } catch (e) {
      return {
        'success': false,
        'message': e.toString(),
      };
    }
  }

  /// Get payment method icon
  static String getPaymentMethodIcon(String method) {
    switch (method.toLowerCase()) {
      case 'gcash': return '💳 GCash';
      case 'paymaya': case 'maya': return '💳 Maya';
      case 'bank': return '🏦 Bank Transfer';
      case 'card': return '💳 Card';
      default: return '💰 $method';
    }
  }

  /// Get status color
  static Color getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'pending': return Colors.orange;
      case 'processing': return Colors.blue;
      case 'completed': return Colors.green;
      case 'rejected': case 'failed': return Colors.red;
      case 'cancelled': return Colors.grey;
      default: return Colors.grey;
    }
  }

  // ==================== XENDIT PAYOUT V2 METHODS ====================

  /// Get available payout channels from server
  static Future<Map<String, dynamic>> getPayoutChannels() async {
    try {
      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http.get(
        Uri.parse('$_serverUrl/api/driver-payouts/channels'),
        headers: {'x-api-key': apiKey},
      );
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['channels'] ?? {};
      } else {
        throw Exception('Failed to get payout channels');
      }
    } catch (e) {
      return {
        'ewallets': [
          {'code': 'PH_GCASH', 'name': 'GCash', 'min': 1, 'max': 50000},
          {'code': 'PH_PAYMAYA', 'name': 'Maya', 'min': 1, 'max': 50000},
        ],
        'banks': [
          {'code': 'PH_BDO', 'name': 'BDO', 'min': 1, 'max': 500000},
          {'code': 'PH_BPI', 'name': 'BPI', 'min': 1, 'max': 500000},
          {'code': 'PH_UNIONBANK', 'name': 'UnionBank', 'min': 1, 'max': 500000},
          {'code': 'PH_METROBANK', 'name': 'Metrobank', 'min': 1, 'max': 500000},
          {'code': 'PH_LANDBANK', 'name': 'Landbank', 'min': 1, 'max': 500000},
        ]
      };
    }
  }

  /// Request an automatic payout via Xendit
  static Future<Map<String, dynamic>> requestAutomaticWithdrawal({
    required double amount,
    required String channelCode,
    required String accountNumber,
    required String accountHolderName,
    String? email,
    double processingFee = 0.0,
    double? netAmount,
    String? feeType,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('User not authenticated');

      final userId = user.uid;

      final userDoc = await _firestore.collection('users').doc(userId).get();
      if (!userDoc.exists) throw Exception('User profile not found');

      final currentBalance = (userDoc.data()?['walletBalance'] ?? 0.0).toDouble();

      if (amount <= 0) throw Exception('Invalid payout amount');
      if (amount > currentBalance) throw Exception('Insufficient balance. Available: ₱${currentBalance.toStringAsFixed(2)}');
      if (amount < 50) throw Exception('Minimum withdrawal amount is ₱50');

      final payoutData = {
        'userId': userId,
        'userName': userDoc.data()?['fullName'] ?? userDoc.data()?['name'] ?? 'Unknown',
        'userPhone': userDoc.data()?['phone'] ?? 'Unknown',
        'userProfileImage': userDoc.data()?['profileImageUrl'] ?? '',
        'amount': amount,
        'processingFee': processingFee,
        'netAmount': netAmount ?? (amount - processingFee),
        'feeType': feeType ?? 'none',
        'paymentMethod': _getPaymentMethodName(channelCode),
        'channelCode': channelCode,
        'accountNumber': accountNumber,
        'accountHolderName': accountHolderName,
        'email': email,
        'paymentDetails': {
          'channelCode': channelCode,
          'accountNumber': accountNumber,
          'accountHolderName': accountHolderName,
        },
        'status': 'pending',
        'type': 'automatic',
        'requestedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': null,
        'rejectionReason': null,
        'xenditPayoutId': null,
        'xenditStatus': null,
      };

      final docRef = await _firestore.collection('payoutRequest').add(payoutData);
      final withdrawalId = docRef.id;

      await _firestore.collection('users').doc(userId).update({
        'walletBalance': FieldValue.increment(-amount),
        'pendingWithdrawal': FieldValue.increment(amount),
        'lastWithdrawalRequest': FieldValue.serverTimestamp(),
      });

      await _firestore.collection('users').doc(userId).collection('transactions').add({
        'type': 'withdrawal',
        'amount': -amount,
        'description': 'Withdrawal to ${_getPaymentMethodName(channelCode)}',
        'paymentMethod': _getPaymentMethodName(channelCode),
        'timestamp': FieldValue.serverTimestamp(),
        'status': 'processing',
        'withdrawalId': withdrawalId,
      });

      try {
        final apiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('$_serverUrl/api/driver-payouts/withdraw'),
          headers: {'Content-Type': 'application/json', 'x-api-key': apiKey},
          body: json.encode({
            'userId': userId,
            'withdrawalId': withdrawalId,
            'amount': amount,
            'channelCode': channelCode,
            'accountNumber': accountNumber,
            'accountHolderName': accountHolderName,
            'email': email,
          }),
        );

        final responseData = json.decode(response.body);

        if (response.statusCode == 200 && responseData['success'] == true) {
          return {
            'success': true,
            'withdrawalId': withdrawalId,
            'xenditPayoutId': responseData['payout']['id'],
            'status': responseData['payout']['status'],
            'estimatedArrival': responseData['payout']['estimatedArrival'],
            'message': 'Withdrawal submitted. Verifying with payment provider...',
            'awaitVerification': true,
          };
        } else {
          await _firestore.collection('users').doc(userId).update({
            'walletBalance': FieldValue.increment(amount),
            'pendingWithdrawal': FieldValue.increment(-amount),
          });
          await docRef.update({
            'status': 'failed',
            'updatedAt': FieldValue.serverTimestamp(),
            'rejectionReason': responseData['error'] ?? 'Payout processing failed',
          });
          return {
            'success': false,
            'withdrawalId': withdrawalId,
            'message': responseData['error'] ?? 'Withdrawal failed. Please try again later.',
          };
        }
      } catch (serverError) {
        await _firestore.collection('users').doc(userId).update({
          'walletBalance': FieldValue.increment(amount),
          'pendingWithdrawal': FieldValue.increment(-amount),
        });
        await docRef.update({
          'status': 'failed',
          'updatedAt': FieldValue.serverTimestamp(),
          'rejectionReason': 'Server temporarily unavailable',
        });
        return {
          'success': false,
          'withdrawalId': withdrawalId,
          'message': 'Server unavailable. Please try again later.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': e.toString().replaceAll('Exception: ', ''),
      };
    }
  }

  /// Get payment method name from channel code
  static String _getPaymentMethodName(String channelCode) {
    switch (channelCode) {
      case 'PH_GCASH': return 'GCash';
      case 'PH_PAYMAYA': return 'Maya';
      case 'PH_GRABPAY': return 'GrabPay';
      case 'PH_BDO': return 'BDO';
      case 'PH_BPI': return 'BPI';
      case 'PH_UNIONBANK': return 'UnionBank';
      case 'PH_METROBANK': return 'Metrobank';
      case 'PH_LANDBANK': return 'Landbank';
      case 'PH_RCBC': return 'RCBC';
      case 'PH_SECURITYBANK': return 'Security Bank';
      case 'PH_CHINABANK': return 'Chinabank';
      case 'PH_PNB': return 'PNB';
      case 'PH_EASTWEST': return 'EastWest';
      case 'PH_VISA': return 'Card';
      default: return channelCode.replaceAll('PH_', '');
    }
  }

  /// Get channel code icon
  static IconData getChannelIcon(String channelCode) {
    if (channelCode.contains('GCASH') || channelCode.contains('PAYMAYA') || channelCode.contains('GRABPAY')) {
      return Icons.account_balance_wallet;
    }
    return Icons.account_balance;
  }
}
