import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'config/api_config.dart';

class WithdrawalService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  
  // 🔥 Xendit Payment Backend Server URL
  static const String _serverUrl = ApiConfig.PAYMENT_BACKEND_URL;

  /// Request a payout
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

      final driverId = user.uid;

      // Get driver's current balance
      final driverDoc = await _firestore.collection('riders').doc(driverId).get();
      if (!driverDoc.exists) throw Exception('Driver profile not found');

      final currentBalance = (driverDoc.data()?['availableBalance'] ?? 0.0).toDouble();
      final nonWithdrawable =
          (driverDoc.data()?['nonWithdrawableCredits'] ?? 0.0).toDouble();
      // Compensation credits are usable for paying commissions but cannot
      // be cashed out — match user-app gift-balance semantics.
      final maxWithdrawable =
          (currentBalance - nonWithdrawable).clamp(0.0, currentBalance);

      // Validate payout amount
      if (amount <= 0) throw Exception('Invalid payout amount');
      if (amount > maxWithdrawable) {
        if (nonWithdrawable > 0) {
          throw Exception(
            'Withdrawable amount is ₱${maxWithdrawable.toStringAsFixed(2)}. '
            '₱${nonWithdrawable.toStringAsFixed(2)} of your wallet is XICAR '
            'compensation and cannot be cashed out.',
          );
        }
        throw Exception('Insufficient balance');
      }

      // Create payout request in payoutRequest collection
      final payoutData = {
        'driverId': driverId,
        'driverName': driverDoc.data()?['fullName'] ?? 'Unknown',
        'driverPhone': driverDoc.data()?['phone'] ?? 'Unknown',
        'driverProfileImage': driverDoc.data()?['profileImageUrl'] ?? '',
        'amount': amount,
        'processingFee': processingFee,
        'netAmount': netAmount ?? (amount - processingFee),
        'feeType': feeType ?? 'none',
        'paymentMethod': paymentMethod,
        'paymentDetails': paymentDetails,
        'status': 'pending', // pending, processing, completed, rejected
        'requestedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': null,
        'rejectionReason': null,
        'adminNotes': null,
        'transactionId': null, // Will be filled by admin
      };

      final docRef = await _firestore.collection('payoutRequest').add(payoutData);

      // Update driver's available balance (deduct immediately, will be refunded if rejected)
      await _firestore.collection('riders').doc(driverId).update({
        'availableBalance': FieldValue.increment(-amount),
        'pendingWithdrawal': FieldValue.increment(amount),
        'lastWithdrawalRequest': FieldValue.serverTimestamp(),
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

  /// Get payout history for a driver
  static Future<List<Map<String, dynamic>>> getWithdrawalHistory(String driverId) async {
    try {
      final query = await _firestore
          .collection('payoutRequest')
          .where('driverId', isEqualTo: driverId)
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
          'paymentDetails': data['paymentDetails'],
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
  static Future<int> getPendingWithdrawalsCount(String driverId) async {
    try {
      final query = await _firestore
          .collection('payoutRequest')
          .where('driverId', isEqualTo: driverId)
          .where('status', whereIn: ['pending', 'processing'])
          .get();

      return query.docs.length;
    } catch (e) {
      return 0;
    }
  }

  /// Get driver's wallet balance
  static Future<Map<String, dynamic>> getWalletBalance(String driverId) async {
    try {
      final driverDoc = await _firestore.collection('riders').doc(driverId).get();
      
      if (!driverDoc.exists) {
        return {
          'availableBalance': 0.0,
          'pendingWithdrawal': 0.0,
          'totalEarnings': 0.0,
          'totalWithdrawn': 0.0,
          'nonWithdrawableCredits': 0.0,
        };
      }

      final data = driverDoc.data()!;
      return {
        'availableBalance': (data['availableBalance'] ?? 0.0).toDouble(),
        'pendingWithdrawal': (data['pendingWithdrawal'] ?? 0.0).toDouble(),
        'totalEarnings': (data['totalEarnings'] ?? 0.0).toDouble(),
        'totalWithdrawn': (data['totalWithdrawn'] ?? 0.0).toDouble(),
        'nonWithdrawableCredits': (data['nonWithdrawableCredits'] ?? 0.0).toDouble(),
      };
    } catch (e) {
      return {
        'availableBalance': 0.0,
        'pendingWithdrawal': 0.0,
        'totalEarnings': 0.0,
        'totalWithdrawn': 0.0,
        'nonWithdrawableCredits': 0.0,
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

      final amount = data['amount'];
      final driverId = data['driverId'];

      // Update payout status
      await _firestore.collection('payoutRequest').doc(withdrawalId).update({
        'status': 'cancelled',
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': FieldValue.serverTimestamp(),
      });

      // Refund the amount to driver's available balance
      await _firestore.collection('riders').doc(driverId).update({
        'availableBalance': FieldValue.increment(amount),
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
      case 'gcash':
        return '💳 GCash';
      case 'paymaya':
        return '💳 PayMaya';
      case 'bank':
        return '🏦 Bank Transfer';
      case 'cash':
        return '💵 Cash Pickup';
      default:
        return '💰 $method';
    }
  }

  /// Get status color
  static Color getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return Colors.orange;
      case 'processing':
        return Colors.blue;
      case 'completed':
        return Colors.green;
      case 'rejected':
      case 'failed':
        return Colors.red;
      case 'cancelled':
        return Colors.grey;
      default:
        return Colors.grey;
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
      // Return default channels if server is unavailable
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
  /// This will instantly send money to the driver's GCash, Maya, or bank account
  static Future<Map<String, dynamic>> requestAutomaticWithdrawal({
    required double amount,
    required String channelCode, // PH_GCASH, PH_PAYMAYA, PH_BDO, etc.
    required String accountNumber, // Phone number or bank account
    required String accountHolderName, // Name on the account
    String? email, // Optional: for receipt notification
    double processingFee = 0.0,
    double? netAmount,
    String? feeType,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('User not authenticated');

      final driverId = user.uid;

      // Get driver's current balance
      final driverDoc = await _firestore.collection('riders').doc(driverId).get();
      if (!driverDoc.exists) throw Exception('Driver profile not found');

      final currentBalance = (driverDoc.data()?['availableBalance'] ?? 0.0).toDouble();

      // Validate payout amount
      if (amount <= 0) throw Exception('Invalid payout amount');
      if (amount > currentBalance) throw Exception('Insufficient balance. Available: ₱${currentBalance.toStringAsFixed(2)}');

      // Minimum withdrawal amount
      if (amount < 50) throw Exception('Minimum withdrawal amount is ₱50');

      // Create payout request in Firestore first
      final payoutData = {
        'driverId': driverId,
        'driverName': driverDoc.data()?['fullName'] ?? driverDoc.data()?['name'] ?? 'Unknown',
        'driverPhone': driverDoc.data()?['phone'] ?? 'Unknown',
        'driverProfileImage': driverDoc.data()?['profileImageUrl'] ?? '',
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
        'type': 'automatic', // automatic = Xendit payout, manual = admin processes
        'requestedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': null,
        'rejectionReason': null,
        'xenditPayoutId': null,
        'xenditStatus': null,
      };

      final docRef = await _firestore.collection('payoutRequest').add(payoutData);
      final withdrawalId = docRef.id;

      // Deduct from available balance, add to pending
      await _firestore.collection('riders').doc(driverId).update({
        'availableBalance': FieldValue.increment(-amount),
        'pendingWithdrawal': FieldValue.increment(amount),
        'lastWithdrawalRequest': FieldValue.serverTimestamp(),
      });

      // Call the backend server to process the payout via Xendit
      try {
        final apiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('$_serverUrl/api/driver-payouts/withdraw'),
          headers: {'Content-Type': 'application/json', 'x-api-key': apiKey},
          body: json.encode({
            'driverId': driverId,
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
            'message': 'Withdrawal is being processed. You will receive the money shortly.',
          };
        } else {
          // Server returned an error — revert balance changes
          await _firestore.collection('riders').doc(driverId).update({
            'availableBalance': FieldValue.increment(amount),
            'pendingWithdrawal': FieldValue.increment(-amount),
          });
          // Mark payout request as failed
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
        // Server is unavailable — revert balance changes
        await _firestore.collection('riders').doc(driverId).update({
          'availableBalance': FieldValue.increment(amount),
          'pendingWithdrawal': FieldValue.increment(-amount),
        });
        // Mark payout request as failed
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

  /// Get the status of a withdrawal from Xendit
  static Future<Map<String, dynamic>> getWithdrawalStatus(String withdrawalId) async {
    try {
      // First check Firestore for the withdrawal request
      final withdrawalDoc = await _firestore.collection('payoutRequest').doc(withdrawalId).get();
      
      if (!withdrawalDoc.exists) {
        throw Exception('Withdrawal request not found');
      }

      final data = withdrawalDoc.data()!;
      final xenditPayoutId = data['xenditPayoutId'];

      // If we have a Xendit payout ID, get the latest status from server
      if (xenditPayoutId != null) {
        try {
          final apiKey = await ApiConfig.getPaymentApiKey();
          final response = await http.get(
            Uri.parse('$_serverUrl/api/driver-payouts/status/$xenditPayoutId'),
            headers: {'x-api-key': apiKey},
          );

          if (response.statusCode == 200) {
            final responseData = json.decode(response.body);
            if (responseData['success'] == true) {
              return {
                'success': true,
                'status': responseData['payout']['status'],
                'amount': responseData['payout']['amount'],
                'channelCode': responseData['payout']['channelCode'],
                'estimatedArrival': responseData['payout']['estimatedArrival'],
                'failureCode': responseData['payout']['failureCode'],
              };
            }
          }
        } catch (e) {
        }
      }

      // Return Firestore data as fallback
      return {
        'success': true,
        'status': data['status'] ?? data['xenditStatus'] ?? 'pending',
        'amount': data['amount'],
        'channelCode': data['channelCode'],
        'estimatedArrival': data['xenditEstimatedArrival'],
        'failureCode': data['failureCode'],
      };
    } catch (e) {
      return {
        'success': false,
        'message': e.toString(),
      };
    }
  }

  /// Get payment method name from channel code
  static String _getPaymentMethodName(String channelCode) {
    switch (channelCode) {
      case 'PH_GCASH':
        return 'GCash';
      case 'PH_PAYMAYA':
        return 'Maya';
      case 'PH_GRABPAY':
        return 'GrabPay';
      case 'PH_BDO':
        return 'BDO';
      case 'PH_BPI':
        return 'BPI';
      case 'PH_UNIONBANK':
        return 'UnionBank';
      case 'PH_METROBANK':
        return 'Metrobank';
      case 'PH_LANDBANK':
        return 'Landbank';
      case 'PH_RCBC':
        return 'RCBC';
      case 'PH_SECURITYBANK':
        return 'Security Bank';
      case 'PH_CHINABANK':
        return 'Chinabank';
      case 'PH_PNB':
        return 'PNB';
      case 'PH_EASTWEST':
        return 'EastWest';
      default:
        return channelCode.replaceAll('PH_', '');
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
