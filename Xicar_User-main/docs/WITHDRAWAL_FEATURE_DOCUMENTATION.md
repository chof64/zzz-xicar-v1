# Withdrawal Feature Documentation

## Overview

The Xicar Driver app has a complete withdrawal/payout system that allows drivers to withdraw their earnings to GCash, Maya (PayMaya), or bank accounts. The system supports both **automatic payouts** via Xendit payment gateway and **manual payouts** processed by admin.

---

## Files Involved

1. **`lib/withdrawal_service.dart`** - Core service handling all withdrawal logic
2. **`lib/withdrawal_request_page.dart`** - UI for requesting a new withdrawal
3. **`lib/withdrawal_history_page.dart`** - UI for viewing withdrawal history
4. **`lib/wallet_page.dart`** - Wallet overview that links to withdrawal features

---

## Database Collections (Firestore)

### `payoutRequest` Collection
Stores all withdrawal requests:
```json
{
  "driverId": "string",
  "driverName": "string",
  "driverPhone": "string",
  "driverProfileImage": "string",
  "amount": 500.0,
  "paymentMethod": "GCash",
  "channelCode": "PH_GCASH",
  "accountNumber": "09171234567",
  "accountHolderName": "Juan Dela Cruz",
  "paymentDetails": {
    "channelCode": "PH_GCASH",
    "accountNumber": "09171234567",
    "accountHolderName": "Juan Dela Cruz"
  },
  "status": "pending",
  "type": "automatic",
  "requestedAt": "Timestamp",
  "updatedAt": "Timestamp",
  "completedAt": null,
  "rejectionReason": null,
  "xenditPayoutId": "string",
  "xenditStatus": "string"
}
```

### `riders` Collection (Driver Profile)
Wallet-related fields:
```json
{
  "availableBalance": 1500.0,
  "pendingWithdrawal": 500.0,
  "totalEarnings": 5000.0,
  "totalWithdrawn": 3000.0,
  "lastWithdrawalRequest": "Timestamp"
}
```

---

## Full Code

### 1. withdrawal_service.dart

```dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class WithdrawalService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  
  // Xendit Payment Backend Server URL
  static const String _serverUrl = 'https://xicar-payment-backend.onrender.com';

  /// Request a payout (Manual - Admin processes)
  static Future<Map<String, dynamic>> requestWithdrawal({
    required double amount,
    required String paymentMethod,
    required Map<String, dynamic> paymentDetails,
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
      if (amount > currentBalance) throw Exception('Insufficient balance');

      // Create payout request in payoutRequest collection
      final payoutData = {
        'driverId': driverId,
        'driverName': driverDoc.data()?['fullName'] ?? 'Unknown',
        'driverPhone': driverDoc.data()?['phone'] ?? 'Unknown',
        'driverProfileImage': driverDoc.data()?['profileImageUrl'] ?? '',
        'amount': amount,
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
      print('Error requesting payout: $e');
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
      print('Error getting payout history: $e');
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
      print('Error getting pending payouts count: $e');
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
        };
      }

      final data = driverDoc.data()!;
      return {
        'availableBalance': (data['availableBalance'] ?? 0.0).toDouble(),
        'pendingWithdrawal': (data['pendingWithdrawal'] ?? 0.0).toDouble(),
        'totalEarnings': (data['totalEarnings'] ?? 0.0).toDouble(),
        'totalWithdrawn': (data['totalWithdrawn'] ?? 0.0).toDouble(),
      };
    } catch (e) {
      print('Error getting wallet balance: $e');
      return {
        'availableBalance': 0.0,
        'pendingWithdrawal': 0.0,
        'totalEarnings': 0.0,
        'totalWithdrawn': 0.0,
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
      print('Error cancelling payout: $e');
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
        return 'GCash';
      case 'paymaya':
        return 'PayMaya';
      case 'bank':
        return 'Bank Transfer';
      case 'cash':
        return 'Cash Pickup';
      default:
        return method;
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
      final response = await http.get(
        Uri.parse('$_serverUrl/api/driver-payouts/channels'),
      );
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['channels'] ?? {};
      } else {
        throw Exception('Failed to get payout channels');
      }
    } catch (e) {
      print('Error getting payout channels: $e');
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
      if (amount > currentBalance) throw Exception('Insufficient balance. Available: P${currentBalance.toStringAsFixed(2)}');

      // Minimum withdrawal amount
      if (amount < 50) throw Exception('Minimum withdrawal amount is P50');

      // Create payout request in Firestore first
      final payoutData = {
        'driverId': driverId,
        'driverName': driverDoc.data()?['fullName'] ?? driverDoc.data()?['name'] ?? 'Unknown',
        'driverPhone': driverDoc.data()?['phone'] ?? 'Unknown',
        'driverProfileImage': driverDoc.data()?['profileImageUrl'] ?? '',
        'amount': amount,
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
        final response = await http.post(
          Uri.parse('$_serverUrl/api/driver-payouts/withdraw'),
          headers: {'Content-Type': 'application/json'},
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
          print('Automatic payout initiated: ${responseData['payout']['id']}');
          return {
            'success': true,
            'withdrawalId': withdrawalId,
            'xenditPayoutId': responseData['payout']['id'],
            'status': responseData['payout']['status'],
            'estimatedArrival': responseData['payout']['estimatedArrival'],
            'message': 'Withdrawal is being processed. You will receive the money shortly.',
          };
        } else {
          // Server returned an error, but withdrawal request is created
          print('Payout API error: ${responseData['error']}');
          return {
            'success': true,
            'withdrawalId': withdrawalId,
            'message': 'Withdrawal request submitted. Processing may take a few minutes.',
            'warning': responseData['error'],
          };
        }
      } catch (serverError) {
        // Server is unavailable, withdrawal request is still in Firestore
        print('Server unavailable: $serverError');
        return {
          'success': true,
          'withdrawalId': withdrawalId,
          'message': 'Withdrawal request submitted. It will be processed automatically.',
          'warning': 'Server temporarily unavailable. Your request is queued.',
        };
      }
    } catch (e) {
      print('Error requesting automatic payout: $e');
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
          final response = await http.get(
            Uri.parse('$_serverUrl/api/driver-payouts/status/$xenditPayoutId'),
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
          print('Error getting Xendit payout status: $e');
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
      print('Error getting withdrawal status: $e');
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
```

---

### 2. withdrawal_request_page.dart

```dart
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'withdrawal_service.dart';

class WithdrawalRequestPage extends StatefulWidget {
  final double availableBalance;

  const WithdrawalRequestPage({Key? key, required this.availableBalance}) : super(key: key);

  @override
  _WithdrawalRequestPageState createState() => _WithdrawalRequestPageState();
}

class _WithdrawalRequestPageState extends State<WithdrawalRequestPage> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  
  String? _selectedPaymentMethod;
  String? _selectedChannelCode; // For Xendit channel code
  bool _isSubmitting = false;
  bool _useAutomaticPayout = true; // Toggle for automatic vs manual

  // Payment method fields
  final _accountNameController = TextEditingController();
  final _accountNumberController = TextEditingController();
  final _bankNameController = TextEditingController();
  final _gcashNumberController = TextEditingController();
  final _paymayaNumberController = TextEditingController();

  // Payment methods with Xendit channel codes
  final List<Map<String, dynamic>> _paymentMethods = [
    {
      'id': 'gcash',
      'name': 'GCash',
      'icon': Icons.phone_android,
      'imagePath': 'images/gcash.png',
      'color': Colors.blue,
      'channelCode': 'PH_GCASH',
    },
    {
      'id': 'paymaya',
      'name': 'Maya',
      'icon': Icons.payment,
      'imagePath': 'images/maya.png',
      'color': Colors.green,
      'channelCode': 'PH_PAYMAYA',
    },
    {
      'id': 'bdo',
      'name': 'BDO',
      'icon': Icons.account_balance,
      'imagePath': null,
      'color': Colors.red,
      'channelCode': 'PH_BDO',
    },
    {
      'id': 'bpi',
      'name': 'BPI',
      'icon': Icons.account_balance,
      'imagePath': null,
      'color': Colors.red[800],
      'channelCode': 'PH_BPI',
    },
    {
      'id': 'unionbank',
      'name': 'UnionBank',
      'icon': Icons.account_balance,
      'imagePath': null,
      'color': Colors.orange,
      'channelCode': 'PH_UNIONBANK',
    },
    {
      'id': 'metrobank',
      'name': 'Metrobank',
      'icon': Icons.account_balance,
      'imagePath': null,
      'color': Colors.purple,
      'channelCode': 'PH_METROBANK',
    },
    {
      'id': 'landbank',
      'name': 'Landbank',
      'icon': Icons.account_balance,
      'imagePath': null,
      'color': Colors.green[800],
      'channelCode': 'PH_LANDBANK',
    },
  ];

  @override
  void dispose() {
    _amountController.dispose();
    _accountNameController.dispose();
    _accountNumberController.dispose();
    _bankNameController.dispose();
    _gcashNumberController.dispose();
    _paymayaNumberController.dispose();
    super.dispose();
  }

  Future<void> _submitWithdrawalRequest() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedPaymentMethod == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please select a payment method'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final amount = double.parse(_amountController.text);
      
      // Use automatic payout via Xendit if enabled
      if (_useAutomaticPayout && _selectedChannelCode != null) {
        // Get account number based on payment method
        String accountNumber = '';
        if (_selectedPaymentMethod == 'gcash') {
          accountNumber = _gcashNumberController.text.trim();
        } else if (_selectedPaymentMethod == 'paymaya') {
          accountNumber = _paymayaNumberController.text.trim();
        } else {
          accountNumber = _accountNumberController.text.trim();
        }
        
        final result = await WithdrawalService.requestAutomaticWithdrawal(
          amount: amount,
          channelCode: _selectedChannelCode!,
          accountNumber: accountNumber,
          accountHolderName: _accountNameController.text.trim(),
        );

        if (result['success']) {
          Navigator.pop(context, true);
          
          String message = 'Success: ${result['message']}';
          if (result['warning'] != null) {
            message += '\nWarning: ${result['warning']}';
          }
          
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(message),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 4),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error: ${result['message']}'),
              backgroundColor: Colors.red,
              duration: Duration(seconds: 4),
            ),
          );
        }
      } else {
        // Manual withdrawal request (admin processes)
        Map<String, dynamic> paymentDetails = {};
        
        switch (_selectedPaymentMethod) {
          case 'gcash':
            paymentDetails = {
              'accountName': _accountNameController.text,
              'gcashNumber': _gcashNumberController.text,
            };
            break;
          case 'paymaya':
            paymentDetails = {
              'accountName': _accountNameController.text,
              'paymayaNumber': _paymayaNumberController.text,
            };
            break;
          default:
            paymentDetails = {
              'accountName': _accountNameController.text,
              'accountNumber': _accountNumberController.text,
              'bankName': _bankNameController.text.isNotEmpty 
                  ? _bankNameController.text 
                  : _selectedPaymentMethod,
            };
            break;
        }

        final result = await WithdrawalService.requestWithdrawal(
          amount: amount,
          paymentMethod: _selectedPaymentMethod!,
          paymentDetails: paymentDetails,
        );

        if (result['success']) {
          Navigator.pop(context, true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Success: ${result['message']}'),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 3),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error: ${result['message']}'),
              backgroundColor: Colors.red,
              duration: Duration(seconds: 4),
            ),
          );
        }
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() => _isSubmitting = false);
    }
  }

  // ... UI Building methods (payment method tiles, form fields, etc.)

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Request Payout'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: EdgeInsets.all(16),
          children: [
            // Available Balance Card
            // Amount Input Field
            // Payment Method Selection
            // Payment Details Form
            // Submit Button
          ],
        ),
      ),
    );
  }
}
```

---

### 3. withdrawal_history_page.dart

```dart
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'withdrawal_service.dart';

class WithdrawalHistoryPage extends StatefulWidget {
  @override
  _WithdrawalHistoryPageState createState() => _WithdrawalHistoryPageState();
}

class _WithdrawalHistoryPageState extends State<WithdrawalHistoryPage> {
  List<Map<String, dynamic>> _withdrawals = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadWithdrawalHistory();
  }

  Future<void> _loadWithdrawalHistory() async {
    setState(() => _isLoading = true);
    
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final withdrawals = await WithdrawalService.getWithdrawalHistory(user.uid);
      
      setState(() {
        _withdrawals = withdrawals;
        _isLoading = false;
      });
    } catch (e) {
      print('Error loading withdrawal history: $e');
      setState(() => _isLoading = false);
    }
  }

  Future<void> _cancelWithdrawal(String withdrawalId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Cancel Payout'),
        content: Text('Are you sure you want to cancel this payout request?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('No'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Yes, Cancel', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final result = await WithdrawalService.cancelWithdrawal(withdrawalId);
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['message']),
          backgroundColor: result['success'] ? Colors.green : Colors.red,
        ),
      );

      if (result['success']) {
        _loadWithdrawalHistory();
      }
    }
  }

  // ... UI Building methods for withdrawal cards

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Payout History'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator())
          : _withdrawals.isEmpty
              ? Center(child: Text('No withdrawal history'))
              : RefreshIndicator(
                  onRefresh: _loadWithdrawalHistory,
                  child: ListView.builder(
                    itemCount: _withdrawals.length,
                    itemBuilder: (context, index) {
                      return _buildWithdrawalCard(_withdrawals[index]);
                    },
                  ),
                ),
    );
  }
}
```

---

## Features Summary

### Supported Payment Methods:
| Method | Channel Code | Type |
|--------|--------------|------|
| GCash | PH_GCASH | E-Wallet |
| Maya (PayMaya) | PH_PAYMAYA | E-Wallet |
| BDO | PH_BDO | Bank |
| BPI | PH_BPI | Bank |
| UnionBank | PH_UNIONBANK | Bank |
| Metrobank | PH_METROBANK | Bank |
| Landbank | PH_LANDBANK | Bank |

### Withdrawal Statuses:
| Status | Color | Description |
|--------|-------|-------------|
| pending | Orange | Waiting to be processed |
| processing | Blue | Being processed by Xendit |
| completed | Green | Money sent successfully |
| rejected | Red | Rejected by admin or failed |
| cancelled | Grey | Cancelled by driver |

### Key Features:
1. **Automatic Payouts** - Instant transfer via Xendit API
2. **Manual Payouts** - Admin-processed withdrawals
3. **Balance Validation** - Prevents overdraft
4. **Minimum Amount** - P50 minimum withdrawal
5. **Cancel Feature** - Drivers can cancel pending requests
6. **History Tracking** - Full withdrawal history with status

### Backend Server:
- URL: `https://xicar-payment-backend.onrender.com`
- Endpoints:
  - `GET /api/driver-payouts/channels` - Get available payout channels
  - `POST /api/driver-payouts/withdraw` - Process withdrawal
  - `GET /api/driver-payouts/status/:id` - Check withdrawal status

---

## Flow Diagram

```
Driver Opens Wallet
        |
        v
Views Available Balance
        |
        v
Clicks "Request Payout"
        |
        v
Enters Amount & Payment Details
        |
        v
Submits Request
        |
        +---> Automatic Mode (Xendit)
        |           |
        |           v
        |     API calls backend server
        |           |
        |           v
        |     Xendit processes payout
        |           |
        |           v
        |     Money sent to GCash/Maya/Bank
        |
        +---> Manual Mode
                    |
                    v
              Request saved to Firestore
                    |
                    v
              Admin reviews & processes
                    |
                    v
              Admin marks as completed
```
