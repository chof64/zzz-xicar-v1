// ignore_for_file: unused_element, unused_field
// Some legacy card helpers (_processCardPayment, _saveCard, etc.) are kept
// for fallback paths.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'dart:convert';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_config.dart';
import 'config/api_config.dart';
import 'topup_receipt_page.dart';

class WalletTopUpPage extends StatefulWidget {
  const WalletTopUpPage({super.key});

  @override
  _WalletTopUpPageState createState() => _WalletTopUpPageState();
}

class _WalletTopUpPageState extends State<WalletTopUpPage> {
  final TextEditingController _amountController = TextEditingController();
  String _selectedMethod = 'GCASH';
  bool _isLoading = false;
  
  // 🔥 Card Payment Controllers
  final TextEditingController _cardNumberController = TextEditingController();
  final TextEditingController _cardExpiryController = TextEditingController();
  final TextEditingController _cardCvcController = TextEditingController();
  final TextEditingController _cardHolderNameController = TextEditingController();
  bool _saveCardForLater = false;
  String? _selectedSavedCardId;
  List<Map<String, dynamic>> _savedCards = [];
  bool _loadingSavedCards = true;
  
  // 🔥 UPDATED: Payment methods with custom image paths (QRPH removed, Card added)
  final List<Map<String, dynamic>> _paymentMethods = [
    {
      'id': 'GCASH',
      'name': 'GCash',
      'icon': Icons.account_balance_wallet, // Fallback icon
      'imagePath': 'images/gcash.png', // Custom image
      'color': Color(0xFF007DFF),
    },
    {
      'id': 'PAYMAYA',
      'name': 'Maya',
      'icon': Icons.payment,
      'imagePath': 'images/maya.png', // Custom image
      'color': Color(0xFF00C853),
    },
    {
      'id': 'QRPH',
      'name': 'QRPH',
      'icon': Icons.qr_code_2,
      'imagePath': null, // icon fallback (no asset)
      'color': Color(0xFFEF5350),
    },
    {
      'id': 'CARD',
      'name': 'Credit/Debit Card',
      'icon': Icons.credit_card,
      'imagePath': 'images/card_icon.png', // Custom card icon
      'color': Color(0xFF9C27B0), // Purple color for card
    },
  ];
  
  final List<double> _quickAmounts = [100, 200, 500, 1000, 2000, 5000];
  
  @override
  void initState() {
    super.initState();
    _loadSavedCards();
  }
  
  @override
  void dispose() {
    _amountController.dispose();
    _cardNumberController.dispose();
    _cardExpiryController.dispose();
    _cardCvcController.dispose();
    _cardHolderNameController.dispose();
    super.dispose();
  }
  
  // 🔥 Load saved cards from Firestore
  Future<void> _loadSavedCards() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        setState(() => _loadingSavedCards = false);
        return;
      }
      
      final snapshot = await FirebaseFirestore.instance
          .collection('driversSavedCards')
          .doc(user.uid)
          .collection('cards')
          .orderBy('createdAt', descending: true)
          .get();
      
      setState(() {
        _savedCards = snapshot.docs.map((doc) {
          return {
            'id': doc.id,
            ...doc.data(),
          };
        }).toList();
        _loadingSavedCards = false;
      });
    } catch (e) {
      setState(() => _loadingSavedCards = false);
    }
  }
  
  // 🔥 Format card number with spaces every 4 digits
  String _formatCardNumber(String text) {
    text = text.replaceAll(RegExp(r'\D'), '');
    if (text.length > 16) text = text.substring(0, 16);
    
    final buffer = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      buffer.write(text[i]);
      if ((i + 1) % 4 == 0 && i != text.length - 1) {
        buffer.write(' ');
      }
    }
    return buffer.toString();
  }
  
  // 🔥 Format expiry date as MM/YY
  String _formatExpiryDate(String text) {
    text = text.replaceAll(RegExp(r'\D'), '');
    if (text.length > 4) text = text.substring(0, 4);
    
    if (text.length >= 2) {
      return '${text.substring(0, 2)}/${text.substring(2)}';
    }
    return text;
  }
  
  // 🔥 Detect card type from number
  String _getCardType(String cardNumber) {
    final cleanNumber = cardNumber.replaceAll(RegExp(r'\D'), '');
    
    if (cleanNumber.startsWith('4')) return 'Visa';
    if (cleanNumber.startsWith('5') || cleanNumber.startsWith('2')) return 'Mastercard';
    if (cleanNumber.startsWith('34') || cleanNumber.startsWith('37')) return 'American Express';
    if (cleanNumber.startsWith('6')) return 'Discover';
    if (cleanNumber.startsWith('35')) return 'JCB';
    return 'Card';
  }
  
  // 🔥 Save card to Firestore
  Future<void> _saveCard(String maskedNumber, String cardType, String cardHolderName, String expiryMonth, String expiryYear) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      
      await FirebaseFirestore.instance
          .collection('driversSavedCards')
          .doc(user.uid)
          .collection('cards')
          .add({
        'maskedNumber': maskedNumber, // e.g., "**** **** **** 1234"
        'cardType': cardType, // e.g., "Visa", "Mastercard"
        'cardHolderName': cardHolderName,
        'expiryMonth': expiryMonth,
        'expiryYear': expiryYear,
        'createdAt': FieldValue.serverTimestamp(),
      });
      
      // Reload saved cards
      await _loadSavedCards();
    } catch (e) {
    }
  }
  
  // 🔥 Delete saved card
  Future<void> _deleteSavedCard(String cardId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      
      await FirebaseFirestore.instance
          .collection('driversSavedCards')
          .doc(user.uid)
          .collection('cards')
          .doc(cardId)
          .delete();
      
      await _loadSavedCards();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Card removed successfully'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove card'), backgroundColor: Colors.red),
        );
      }
    }
  }
  
  // 🔥 Process Card Payment - Opens Xendit's secure card payment page
  Future<void> _processCardPayment(double amount) async {
    setState(() {
      _isLoading = true;
    });
    
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw Exception('User not logged in');
      }
      
      // Get user data
      final userDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .get();
      
      if (!userDoc.exists) {
        throw Exception('User data not found');
      }
      
      final userData = userDoc.data()!;
      final userName = userData['fullName'] ?? userData['name'] ?? 'Driver';
      final userEmail = userData['email'] ?? user.email ?? 'driver@xicar.com';
      
      final orderId = 'topup_${user.uid}_${DateTime.now().millisecondsSinceEpoch}';
      
      // Create card payment request - returns Xendit's secure card payment URL
      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http.post(
        Uri.parse('${ApiConfig.PAYMENT_BACKEND_URL}/api/payments/create-card-charge'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'amount': amount,
          'orderId': orderId,
          'cardHolderName': userName,
          'customerEmail': userEmail,
          'description': 'Wallet Top-up - XICAR Driver',
          'metadata': {
            'user_id': user.uid,
            'user_type': 'driver',
            'isDriver': true,
          },
        }),
      );
      
      final responseData = jsonDecode(response.body);
      
      if (response.statusCode != 200) {
        throw Exception(responseData['message'] ?? responseData['error'] ?? 'Card payment failed');
      }
      
      // Open Xendit's secure card payment page
      final paymentUrl = responseData['payment_url'] ?? responseData['authentication_url'];
      
      if (paymentUrl != null) {
        
        // Navigate to WebView for card payment
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PaymentWebView(
              paymentUrl: paymentUrl,
              orderId: responseData['external_id'] ?? orderId,
              amount: amount,
            ),
          ),
        ).then((result) {
          if (result == true) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => TopUpReceiptPage(
                  amount: amount,
                  orderId: responseData['external_id'] ?? orderId,
                  method: 'CARD',
                  date: DateTime.now(),
                ),
              ),
            ).then((_) {
              if (mounted) Navigator.pop(context, true);
            });
          } else if (result == false) {
            _showErrorDialog('Payment was cancelled or failed. Please try again.');
          }
        });
      } else {
        throw Exception('No payment URL received from server');
      }
      
    } catch (e) {
      _showErrorDialog('Card payment failed: ${e.toString()}');
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }
  
  void _showSuccessDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_circle, color: Colors.green, size: 50),
            ),
            SizedBox(height: 20),
            Text(
              'Top-up Successful!',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 14),
            ),
            SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(context); // Close dialog
                  Navigator.pop(context, true); // Go back to wallet
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  padding: EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('Done', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  // 🔥 Card → Xendit one-time hosted card payment.
  // Uses Xendit Invoice API with payment_methods=['CREDIT_CARD'] which opens
  // their PCI-compliant card form. No tokenization, no save — one-time only.
  Future<void> _processXenditCardCharge(double amount) async {
    setState(() {
      _isLoading = true;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('User not logged in');

      final userDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .get();
      final userData = userDoc.data() ?? {};
      final fullName =
          (userData['fullName'] ?? userData['name'] ?? 'XICAR Driver') as String;
      final email =
          (userData['email'] ?? user.email ?? 'driver@xicar.com') as String;

      final orderId =
          'topup_${user.uid}_${DateTime.now().millisecondsSinceEpoch}';

      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http.post(
        Uri.parse(
            '${ApiConfig.PAYMENT_BACKEND_URL}/api/payments/create-card-charge'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'amount': amount,
          'orderId': orderId,
          'cardHolderName': fullName,
          'customerEmail': email,
          'description': 'XICAR Driver Wallet Top-up via Card',
          'app': 'driver',
          'metadata': {
            'user_id': user.uid,
            'user_type': 'driver',
            'isDriver': true,
            'payment_method': 'card',
          },
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode != 200 || data['success'] != true) {
        throw Exception(data['error'] ??
            data['message'] ??
            'Failed to create card payment');
      }

      final paymentUrl = data['payment_url'] ?? data['authentication_url'];
      final refNum = data['external_id'] ?? orderId;
      if (paymentUrl == null || paymentUrl.toString().isEmpty) {
        throw Exception('No payment URL received');
      }

      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => PaymentWebView(
            paymentUrl: paymentUrl,
            orderId: refNum,
            amount: amount,
          ),
        ),
      ).then((result) {
        if (result == true) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TopUpReceiptPage(
                amount: amount,
                orderId: refNum,
                method: 'CARD',
                date: DateTime.now(),
              ),
            ),
          ).then((_) {
            if (mounted) Navigator.pop(context, true);
          });
        } else if (result == false) {
          _showErrorDialog(
              'Payment was cancelled or failed. Please try again.');
        }
      });
    } catch (e) {
      _showErrorDialog('Failed to create payment: ${e.toString()}');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _createPayment() async {
    final amount = double.tryParse(_amountController.text);
    
    if (amount == null || amount < AppConfig.MIN_TOPUP_AMOUNT) {
      _showErrorDialog('Please enter an amount of at least ₱${AppConfig.MIN_TOPUP_AMOUNT.toStringAsFixed(2)}');
      return;
    }
    
    // Route to the correct Xendit flow for the selected method.
    switch (_selectedMethod) {
      case 'CARD':
        await _processXenditCardCharge(amount);
        break;
      case 'QRPH':
        await _processXenditQrph(amount);
        break;
      case 'PAYMAYA':
      case 'GCASH':
      default:
        await _processXenditEwallet(amount, _selectedMethod);
        break;
    }
  }

  // GCash / Maya → Xendit one-time e-wallet top-up (hosted redirect).
  Future<void> _processXenditEwallet(double amount, String ewalletType) async {
    setState(() {
      _isLoading = true;
    });
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('User not logged in');

      final orderId =
          'topup_${user.uid}_${DateTime.now().millisecondsSinceEpoch}';
      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http.post(
        Uri.parse(
            '${ApiConfig.PAYMENT_BACKEND_URL}/api/payments/create-ewallet-payment'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'amount': amount,
          'orderId': orderId,
          'userId': user.uid,
          'ewalletType': ewalletType, // GCASH or PAYMAYA
          'description': 'XICAR Driver Wallet Top-up',
          'app': 'driver',
          'metadata': {
            'user_id': user.uid,
            'user_type': 'driver',
            'isDriver': true,
            'type': 'topup',
          },
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode != 200 || data['success'] != true) {
        throw Exception(
            data['error'] ?? data['message'] ?? 'Failed to create payment');
      }

      final paymentUrl = data['payment_url'] ?? data['paymentUrl'];
      final refNum =
          (data['reference_id'] ?? data['payment_id'] ?? orderId).toString();
      if (paymentUrl == null || paymentUrl.toString().isEmpty) {
        throw Exception('No payment URL received from server');
      }

      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => PaymentWebView(
            paymentUrl: paymentUrl,
            orderId: refNum,
            amount: amount,
          ),
        ),
      ).then((result) {
        if (result == true) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TopUpReceiptPage(
                amount: amount,
                orderId: refNum,
                method: ewalletType,
                date: DateTime.now(),
              ),
            ),
          ).then((_) {
            if (mounted) Navigator.pop(context, true);
          });
        } else if (result == false) {
          _showErrorDialog('Payment was cancelled or failed. Please try again.');
        }
      });
    } catch (e) {
      _showErrorDialog('Failed to create payment: ${e.toString()}');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // QRPH → Xendit QR top-up (renders a QR string for the user to scan).
  Future<void> _processXenditQrph(double amount) async {
    setState(() {
      _isLoading = true;
    });
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('User not logged in');

      final orderId =
          'topup_${user.uid}_${DateTime.now().millisecondsSinceEpoch}';
      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http.post(
        Uri.parse(
            '${ApiConfig.PAYMENT_BACKEND_URL}/api/payments/create-qr-payment'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'amount': amount,
          'orderId': orderId,
          'userId': user.uid,
          'description': 'XICAR Driver Wallet Top-up',
          'app': 'driver',
          'metadata': {
            'user_id': user.uid,
            'user_type': 'driver',
            'isDriver': true,
            'type': 'topup',
          },
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode != 200 || data['success'] != true) {
        throw Exception(
            data['error'] ?? data['message'] ?? 'Failed to create QR payment');
      }

      final qrString = (data['qr_string'] ?? data['qrString'] ?? '').toString();
      final refNum =
          (data['qr_id'] ?? data['reference_id'] ?? orderId).toString();
      if (qrString.isEmpty) {
        throw Exception('No QR code received from server');
      }

      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TopUpQrScreen(
            qrString: qrString,
            amount: amount,
            orderId: refNum,
            riderId: user.uid,
          ),
        ),
      ).then((result) {
        if (result == true) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TopUpReceiptPage(
                amount: amount,
                orderId: refNum,
                method: 'QRPH',
                date: DateTime.now(),
              ),
            ),
          ).then((_) {
            if (mounted) Navigator.pop(context, true);
          });
        }
      });
    } catch (e) {
      _showErrorDialog('Failed to create QR payment: ${e.toString()}');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }
  
  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.error_outline, color: Colors.red, size: 50),
            ),
            SizedBox(height: 20),
            Text(
              'Top-up Failed',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 14),
            ),
            SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  padding: EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('Try Again', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  // 🔥 Build Card Payment Form Widget
  Widget _buildCardPaymentForm() {
    final cardColor = Color(0xFF9C27B0);
    
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardColor.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Saved Cards Section (if any)
          if (_savedCards.isNotEmpty) ...[
            Row(
              children: [
                Icon(Icons.credit_card, color: cardColor, size: 20),
                SizedBox(width: 8),
                Text(
                  'Saved Cards',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: cardColor,
                  ),
                ),
              ],
            ),
            SizedBox(height: 12),
            ..._savedCards.map((card) {
              final isSelected = _selectedSavedCardId == card['id'];
              return GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedSavedCardId = isSelected ? null : card['id'];
                    if (!isSelected) {
                      // Clear manual inputs when selecting saved card
                      _cardNumberController.clear();
                      _cardExpiryController.clear();
                      _cardHolderNameController.clear();
                    }
                  });
                },
                child: Container(
                  margin: EdgeInsets.only(bottom: 8),
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isSelected ? cardColor.withOpacity(0.1) : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSelected ? cardColor : Colors.grey[300]!,
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _getCardIcon(card['cardType'] ?? 'Card'),
                        color: cardColor,
                        size: 28,
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              card['maskedNumber'] ?? '**** **** **** ****',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              '${card['cardType'] ?? 'Card'} • ${card['cardHolderName'] ?? ''}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline, color: Colors.red, size: 20),
                        onPressed: () => _showDeleteCardConfirmation(card['id']),
                      ),
                      if (isSelected)
                        Icon(Icons.check_circle, color: cardColor, size: 24),
                    ],
                  ),
                ),
              );
            }),
            Divider(height: 24),
            Text(
              'Or enter new card details',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[600],
              ),
            ),
            SizedBox(height: 12),
          ],
          
          // Card Number Field
          Text(
            'Card Number',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colors.grey[700],
            ),
          ),
          SizedBox(height: 6),
          TextField(
            controller: _cardNumberController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(16),
            ],
            onChanged: (value) {
              final formatted = _formatCardNumber(value);
              if (formatted != _cardNumberController.text) {
                _cardNumberController.value = TextEditingValue(
                  text: formatted,
                  selection: TextSelection.collapsed(offset: formatted.length),
                );
              }
              // Clear saved card selection when typing
              if (_selectedSavedCardId != null) {
                setState(() => _selectedSavedCardId = null);
              }
            },
            decoration: InputDecoration(
              hintText: '0000 0000 0000 0000',
              prefixIcon: Icon(Icons.credit_card, color: cardColor),
              suffixIcon: _cardNumberController.text.isNotEmpty
                  ? Text(
                      _getCardType(_cardNumberController.text),
                      style: TextStyle(
                        color: cardColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  : null,
              suffixIconConstraints: BoxConstraints(minWidth: 80),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: cardColor, width: 2),
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            ),
          ),
          SizedBox(height: 16),
          
          // Expiry and CVC Row
          Row(
            children: [
              // Expiry Date
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Expiry Date',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.grey[700],
                      ),
                    ),
                    SizedBox(height: 6),
                    TextField(
                      controller: _cardExpiryController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                      onChanged: (value) {
                        final formatted = _formatExpiryDate(value);
                        if (formatted != _cardExpiryController.text) {
                          _cardExpiryController.value = TextEditingValue(
                            text: formatted,
                            selection: TextSelection.collapsed(offset: formatted.length),
                          );
                        }
                      },
                      decoration: InputDecoration(
                        hintText: 'MM/YY',
                        prefixIcon: Icon(Icons.calendar_today, color: cardColor, size: 20),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: cardColor, width: 2),
                        ),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 16),
              // CVC
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CVC',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.grey[700],
                      ),
                    ),
                    SizedBox(height: 6),
                    TextField(
                      controller: _cardCvcController,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                      decoration: InputDecoration(
                        hintText: '•••',
                        prefixIcon: Icon(Icons.lock, color: cardColor, size: 20),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: cardColor, width: 2),
                        ),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          
          // Cardholder Name
          Text(
            'Cardholder Name',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colors.grey[700],
            ),
          ),
          SizedBox(height: 6),
          TextField(
            controller: _cardHolderNameController,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'JUAN DELA CRUZ',
              prefixIcon: Icon(Icons.person, color: cardColor),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: cardColor, width: 2),
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            ),
          ),
          SizedBox(height: 16),
          
          // Save Card Checkbox
          Row(
            children: [
              Checkbox(
                value: _saveCardForLater,
                onChanged: (value) {
                  setState(() {
                    _saveCardForLater = value ?? false;
                  });
                },
                activeColor: cardColor,
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    setState(() {
                      _saveCardForLater = !_saveCardForLater;
                    });
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Save this card for later',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        'Your card details are securely stored',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Icon(Icons.security, color: Colors.green, size: 20),
            ],
          ),
          
          // Security Note
          SizedBox(height: 12),
          Container(
            padding: EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline, color: Colors.green, size: 18),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Your payment information is encrypted and secure',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey[700],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
  
  // Get card icon based on card type
  IconData _getCardIcon(String cardType) {
    switch (cardType.toLowerCase()) {
      case 'visa':
        return Icons.credit_card;
      case 'mastercard':
        return Icons.credit_card;
      case 'american express':
        return Icons.credit_card;
      default:
        return Icons.credit_card;
    }
  }
  
  // Show delete card confirmation dialog
  void _showDeleteCardConfirmation(String cardId) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove Card'),
        content: Text('Are you sure you want to remove this saved card?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _deleteSavedCard(cardId);
            },
            child: Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Top Up Wallet'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Amount Input Section
            Text(
              'Enter Amount',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                prefixText: '₱ ',
                hintText: '0.00',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Color(0xFF1E40AF)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2),
                ),
                filled: true,
                fillColor: Colors.grey[50],
              ),
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            
            // Quick Amount Buttons
            SizedBox(height: 16),
            Text(
              'Quick Amount',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.black54,
              ),
            ),
            SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _quickAmounts.map((amount) {
                return InkWell(
                  onTap: () {
                    setState(() {
                      _amountController.text = amount.toStringAsFixed(0);
                    });
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: Color(0xFF1E40AF)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '₱${amount.toStringAsFixed(0)}',
                      style: TextStyle(
                        color: Color(0xFF1E40AF),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            
            SizedBox(height: 32),
            
            // Payment Method Selection
            Text(
              'Payment Method',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            SizedBox(height: 12),
            
            ..._paymentMethods.map((method) {
              final isSelected = _selectedMethod == method['id'];
              final hasImage = method['imagePath'] != null;
              return Container(
                margin: EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: isSelected ? method['color'] : Colors.grey[300]!,
                    width: isSelected ? 2 : 1,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  color: isSelected ? method['color'].withOpacity(0.05) : Colors.white,
                ),
                child: RadioListTile<String>(
                  value: method['id'],
                  groupValue: _selectedMethod,
                  onChanged: (value) {
                    setState(() {
                      _selectedMethod = value!;
                    });
                  },
                  activeColor: method['color'],
                  title: Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(hasImage ? 4 : 8),
                        decoration: BoxDecoration(
                          color: method['color'].withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: hasImage
                            ? Image.asset(
                                method['imagePath'],
                                width: 32,
                                height: 32,
                                errorBuilder: (context, error, stackTrace) {
                                  return Icon(
                                    method['icon'],
                                    color: method['color'],
                                    size: 24,
                                  );
                                },
                              )
                            : Icon(
                                method['icon'],
                                color: method['color'],
                                size: 24,
                              ),
                      ),
                      SizedBox(width: 12),
                      Text(
                        method['name'],
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            
            // Note: Card payment opens Xendit's secure page - no form needed here
            
            SizedBox(height: 24),
            
            // Info Box
            Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.blue[50],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.blue[200]!),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: Colors.blue[700], size: 20),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Important Information',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.blue[900],
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '• Minimum top-up: ₱${AppConfig.MIN_TOPUP_AMOUNT.toStringAsFixed(2)}\n'
                          '• Funds will be added instantly after payment\n'
                          '• You will be redirected to the payment gateway',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.blue[800],
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            
            SizedBox(height: 32),
            
            // Top Up Button
            SizedBox(
              width: double.infinity,
              height: 56,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _createPayment,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFF1E40AF),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 2,
                ),
                child: _isLoading
                    ? SizedBox(
                        height: 24,
                        width: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_card, size: 24),
                          SizedBox(width: 12),
                          Text(
                            'Proceed to Payment',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PaymentWebView extends StatefulWidget {
  final String paymentUrl;
  final String orderId;
  final double amount;
  
  const PaymentWebView({
    super.key,
    required this.paymentUrl,
    required this.orderId,
    required this.amount,
  });
  
  @override
  _PaymentWebViewState createState() => _PaymentWebViewState();
}

class _PaymentWebViewState extends State<PaymentWebView> {
  late final WebViewController _controller;
  bool _isLoading = true;
  bool _paymentHandled = false; // Prevent multiple triggers
  
  @override
  void initState() {
    super.initState();
    
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // JavaScript channel for deep links from injected JS
      ..addJavaScriptChannel(
        'FlutterDeepLink',
        onMessageReceived: (JavaScriptMessage message) async {
          await _launchDeepLink(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) async {
            final url = request.url;
            final lowerUrl = url.toLowerCase();
            
            // Handle GCash, Maya, and other payment app deep links
            if (url.startsWith('gcash://') || 
                url.startsWith('paymaya://') ||
                url.startsWith('maya://') ||
                url.startsWith('intent://') ||
                lowerUrl.contains('gcash://') ||
                lowerUrl.contains('paymaya://') ||
                lowerUrl.contains('maya://') ||
                url.contains('gcash.com/gcash-app') ||
                url.contains('apps.apple.com') ||
                url.contains('play.google.com')) {
              
              
              // Extract actual deep link if it's in a parameter
              String deepLinkUrl = url;
              if (lowerUrl.contains('gcash://') && !url.startsWith('gcash://')) {
                final match = RegExp(r'(gcash://[^&\s]+)').firstMatch(url);
                if (match != null) {
                  deepLinkUrl = Uri.decodeComponent(match.group(1)!);
                }
              } else if ((lowerUrl.contains('paymaya://') || lowerUrl.contains('maya://')) && 
                         !url.startsWith('paymaya://') && !url.startsWith('maya://')) {
                final match = RegExp(r'((?:paymaya|maya)://[^&\s]+)').firstMatch(url);
                if (match != null) {
                  deepLinkUrl = Uri.decodeComponent(match.group(1)!);
                }
              }
              
              await _launchDeepLink(deepLinkUrl);
              return NavigationDecision.prevent;
            }

            // Check for success/failure redirect URLs from payment gateway
            if (_checkAndHandlePaymentUrl(url)) {
              return NavigationDecision.prevent;
            }
            
            return NavigationDecision.navigate;
          },
          onPageStarted: (String url) {
            setState(() => _isLoading = true);
          },
          onPageFinished: (String url) {
            setState(() => _isLoading = false);
            
            // Inject JavaScript to intercept deep link clicks
            _injectDeepLinkInterceptor();
          },
          onWebResourceError: (WebResourceError error) {
          },
          onUrlChange: (UrlChange change) {
            if (change.url != null) {
              _checkAndHandlePaymentUrl(change.url!);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.paymentUrl));
  }

  /// Check URL for success/failure patterns and handle accordingly.
  /// Returns true if payment result was detected.
  bool _checkAndHandlePaymentUrl(String url) {
    if (_paymentHandled) return false;
    
    final lowerUrl = url.toLowerCase();
    
    // Only match specific payment callback paths — not generic words
    if (lowerUrl.contains('payment-success') ||
        lowerUrl.contains('payment/success') ||
        lowerUrl.contains('driver-payment/success') ||
        lowerUrl.contains('status=completed') ||
        lowerUrl.contains('status=paid') ||
        lowerUrl.contains('payment_status=paid')) {
      _paymentHandled = true;
      Navigator.pop(context, true); // Return success to parent
      return true;
    }
    
    if (lowerUrl.contains('payment-failed') ||
        lowerUrl.contains('payment/failed') ||
        lowerUrl.contains('payment/cancelled') ||
        lowerUrl.contains('driver-payment/failed') ||
        lowerUrl.contains('driver-payment/cancelled') ||
        lowerUrl.contains('status=failed') ||
        lowerUrl.contains('status=cancelled')) {
      _paymentHandled = true;
      Navigator.pop(context, false); // Return failure to parent
      return true;
    }
    
    return false;
  }
  
  // 🔥 NEW: Inject JavaScript to intercept GCash/Maya deep link clicks
  void _injectDeepLinkInterceptor() {
    _controller.runJavaScript('''
      (function() {
        console.log('🔧 Injecting deep link interceptor...');
        
        // Override window.open to catch deep links
        var originalWindowOpen = window.open;
        window.open = function(url, target, features) {
          console.log('window.open intercepted: ' + url);
          if (url && (url.startsWith('gcash://') || url.startsWith('paymaya://') || url.startsWith('maya://'))) {
            window.FlutterDeepLink.postMessage(url);
            return null;
          }
          return originalWindowOpen ? originalWindowOpen.call(window, url, target, features) : null;
        };
        
        // Intercept all link clicks
        document.addEventListener('click', function(e) {
          var target = e.target;
          while (target && target.tagName !== 'A') {
            target = target.parentElement;
          }
          if (target && target.href) {
            var href = target.href;
            console.log('Link clicked: ' + href);
            if (href.startsWith('gcash://') || href.startsWith('paymaya://') || href.startsWith('maya://')) {
              e.preventDefault();
              e.stopPropagation();
              console.log('Sending deep link to Flutter: ' + href);
              window.FlutterDeepLink.postMessage(href);
              return false;
            }
          }
        }, true);
        
        // Intercept button clicks with deep links
        document.addEventListener('click', function(e) {
          var target = e.target;
          while (target && target.tagName !== 'BUTTON') {
            target = target.parentElement;
          }
          if (target) {
            var onclickAttr = target.getAttribute('onclick');
            if (onclickAttr) {
              var match = onclickAttr.match(/(gcash|paymaya|maya):\\/\\/[^'"\\\\s]+/i);
              if (match) {
                e.preventDefault();
                e.stopPropagation();
                console.log('Button click intercepted: ' + match[0]);
                window.FlutterDeepLink.postMessage(match[0]);
                return false;
              }
            }
          }
        }, true);
        
        // Also check for data attributes on buttons
        document.querySelectorAll('button, a, [role="button"]').forEach(function(el) {
          var deepLink = el.getAttribute('data-deep-link') || 
                         el.getAttribute('data-url') || 
                         el.getAttribute('data-href');
          if (deepLink && (deepLink.includes('gcash://') || deepLink.includes('paymaya://') || deepLink.includes('maya://'))) {
            el.addEventListener('click', function(e) {
              e.preventDefault();
              e.stopPropagation();
              console.log('Data attribute deep link: ' + deepLink);
              window.FlutterDeepLink.postMessage(deepLink);
              return false;
            });
          }
        });
        
        console.log('✅ Deep link interceptor installed');
      })();
    ''');
  }
  
  // 🔥 ENHANCED: Launch deep links with better error handling
  Future<void> _launchDeepLink(String deepLinkUrl) async {
    try {
      final uri = Uri.parse(deepLinkUrl);
      
      // Only allow known payment app schemes (GCash, Maya, etc.)
      final allowedSchemes = ['gcash', 'paymaya', 'maya', 'https', 'http'];
      if (!allowedSchemes.contains(uri.scheme.toLowerCase())) {
        return;
      }
      
      final canLaunch = await canLaunchUrl(uri);
      
      if (canLaunch) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        // Try alternative launch modes
        try {
          await launchUrl(uri, mode: LaunchMode.externalNonBrowserApplication);
        } catch (e2) {
          // Try platform default
          try {
            await launchUrl(uri, mode: LaunchMode.platformDefault);
          } catch (e3) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Please install the payment app to continue'),
                  backgroundColor: Colors.orange,
                  action: SnackBarAction(
                    label: 'OK',
                    onPressed: () {},
                    textColor: Colors.white,
                  ),
                ),
              );
            }
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open payment app. Please try again.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Complete Payment'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: Icon(Icons.close),
          onPressed: () {
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: Text('Cancel Payment?'),
                content: Text('Are you sure you want to cancel this payment?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('No, Continue'),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context); // Close dialog
                      Navigator.pop(context, null); // Close webview without result
                    },
                    child: Text('Yes, Cancel', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading)
            Container(
              color: Colors.white,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF1E40AF)),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Loading payment...',
                      style: TextStyle(fontSize: 16, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// 🔥 NEW: Special WebView for 3DS Card Authentication
// This shows only the 3DS verification page (OTP, etc.) from the bank
class Card3DSWebView extends StatefulWidget {
  final String authenticationUrl;
  final String tokenId;
  final double amount;
  final String orderId;
  final String cardCvn;
  final String customerEmail;
  final String cardHolderName;
  
  const Card3DSWebView({
    super.key,
    required this.authenticationUrl,
    required this.tokenId,
    required this.amount,
    required this.orderId,
    required this.cardCvn,
    required this.customerEmail,
    required this.cardHolderName,
  });
  
  @override
  _Card3DSWebViewState createState() => _Card3DSWebViewState();
}

class _Card3DSWebViewState extends State<Card3DSWebView> {
  late final WebViewController _controller;
  bool _isLoading = true;
  bool _authenticationHandled = false;
  
  @override
  void initState() {
    super.initState();
    
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final url = request.url.toLowerCase();
            
            // Check for Xendit's callback URLs that indicate completion
            if (url.contains('xendit.co/') && 
                (url.contains('callback') || 
                 url.contains('result') || 
                 url.contains('complete') ||
                 url.contains('finish'))) {
              _handle3DSComplete(true);
              return NavigationDecision.prevent;
            }
            
            return NavigationDecision.navigate;
          },
          onPageStarted: (String url) {
            _check3DSStatus(url);
          },
          onPageFinished: (String url) {
            setState(() => _isLoading = false);
            _check3DSStatus(url);
          },
          onUrlChange: (UrlChange change) {
            if (change.url != null) {
              _check3DSStatus(change.url!);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.authenticationUrl));
  }
  
  void _check3DSStatus(String url) {
    if (_authenticationHandled) return;
    
    final lowerUrl = url.toLowerCase();
    
    // Success patterns for 3DS authentication
    if (lowerUrl.contains('status=verified') ||
        lowerUrl.contains('status=success') ||
        lowerUrl.contains('authenticated=true') ||
        lowerUrl.contains('authentication_status=success') ||
        (lowerUrl.contains('xendit') && lowerUrl.contains('callback') && !lowerUrl.contains('fail'))) {
      _handle3DSComplete(true);
    } 
    // Failure patterns
    else if (lowerUrl.contains('status=failed') ||
             lowerUrl.contains('status=error') ||
             lowerUrl.contains('authentication_status=failed') ||
             lowerUrl.contains('authenticated=false')) {
      _handle3DSComplete(false);
    }
  }
  
  void _handle3DSComplete(bool success) async {
    if (_authenticationHandled) return;
    _authenticationHandled = true;
    
    if (success) {
      // 3DS successful - now complete the charge
      setState(() => _isLoading = true);
      
      try {
        final apiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('${ApiConfig.PAYMENT_BACKEND_URL}/api/payments/complete-card-charge'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': apiKey,
          },
          body: jsonEncode({
            'tokenId': widget.tokenId,
            'amount': widget.amount,
            'orderId': widget.orderId,
            'cardCvn': widget.cardCvn,
            'customerEmail': widget.customerEmail,
            'cardHolderName': widget.cardHolderName,
          }),
        );
        
        final responseData = jsonDecode(response.body);
        
        if (response.statusCode == 200 && 
            (responseData['success'] == true || 
             responseData['status'] == 'CAPTURED' ||
             responseData['status'] == 'AUTHORIZED')) {
          // Show success and return
          if (mounted) {
            _showResultDialog(
              success: true,
              message: 'Payment of ₱${widget.amount.toStringAsFixed(2)} successful!',
            );
          }
        } else {
          throw Exception(responseData['message'] ?? 'Charge failed after 3DS');
        }
      } catch (e) {
        if (mounted) {
          _showResultDialog(
            success: false,
            message: 'Payment failed: ${e.toString()}',
          );
        }
      }
    } else {
      // 3DS failed
      if (mounted) {
        _showResultDialog(
          success: false,
          message: '3DS authentication failed. Please try again.',
        );
      }
    }
  }
  
  void _showResultDialog({required bool success, required String message}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(
              success ? Icons.check_circle : Icons.error_outline,
              color: success ? Colors.green : Colors.red,
              size: 32,
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(success ? 'Payment Successful!' : 'Payment Failed'),
            ),
          ],
        ),
        content: Text(message),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context); // Close dialog
              Navigator.pop(context, success); // Return result to caller
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: success ? Colors.green : Color(0xFF1E40AF),
              foregroundColor: Colors.white,
            ),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Verify Your Card'),
        backgroundColor: Color(0xFF9C27B0), // Purple for card
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: Icon(Icons.close),
          onPressed: () {
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: Text('Cancel Verification?'),
                content: Text('Are you sure you want to cancel the card verification?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('No, Continue'),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context); // Close dialog
                      Navigator.pop(context, null); // Return null (cancelled)
                    },
                    child: Text('Yes, Cancel', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading)
            Container(
              color: Colors.white.withOpacity(0.8),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF9C27B0)),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Processing...',
                      style: TextStyle(
                        fontSize: 16,
                        color: Color(0xFF9C27B0),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.grey[100],
          border: Border(top: BorderSide(color: Colors.grey[300]!)),
        ),
        child: Row(
          children: [
            Icon(Icons.security, color: Colors.green, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Complete the verification from your bank to authorize the payment of ₱${widget.amount.toStringAsFixed(2)}',
                style: TextStyle(fontSize: 12, color: Colors.grey[700]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Displays a Xendit QRPH code for the driver to scan, and auto-detects credit
/// by watching the rider's walletBalance for the expected increase.
class TopUpQrScreen extends StatefulWidget {
  final String qrString;
  final double amount;
  final String orderId;
  final String riderId;

  const TopUpQrScreen({
    Key? key,
    required this.qrString,
    required this.amount,
    required this.orderId,
    required this.riderId,
  }) : super(key: key);

  @override
  State<TopUpQrScreen> createState() => _TopUpQrScreenState();
}

class _TopUpQrScreenState extends State<TopUpQrScreen> {
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;
  double? _initialBalance;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _sub = FirebaseFirestore.instance
        .collection('riders')
        .doc(widget.riderId)
        .snapshots()
        .listen((snap) {
      final bal = (snap.data()?['walletBalance'] ?? 0.0).toDouble();
      // Capture the balance at the moment the QR is shown, then watch for the
      // webhook to credit it by (at least) the top-up amount.
      _initialBalance ??= bal;
      if (!_done && bal >= (_initialBalance! + widget.amount - 0.01)) {
        _done = true;
        if (mounted) Navigator.pop(context, true);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      appBar: AppBar(
        title: const Text('Scan to Pay'),
        backgroundColor: const Color(0xFF1E40AF),
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '₱${widget.amount.toStringAsFixed(2)}',
                style: const TextStyle(
                    fontSize: 30, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Scan this QR with any QRPh-enabled bank or e-wallet app',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey[600], fontSize: 14),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade300),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: QrImageView(
                  data: widget.qrString,
                  size: 240,
                  version: QrVersions.auto,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text('Waiting for payment...',
                      style: TextStyle(color: Colors.grey[700])),
                ],
              ),
              const SizedBox(height: 24),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}