import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../../services/auth_service.dart';

class PaymentMethodsScreen extends StatefulWidget {
  const PaymentMethodsScreen({super.key});

  @override
  State<PaymentMethodsScreen> createState() => _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends State<PaymentMethodsScreen> {
  final AuthService _authService = AuthService();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  List<Map<String, dynamic>> _savedCards = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSavedCards();
  }

  Future<void> _loadSavedCards() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        final cardsSnapshot = await _firestore
            .collection('users')
            .doc(currentUser.uid)
            .collection('saved_cards')
            .get();

        setState(() {
          _savedCards = cardsSnapshot.docs
              .map((doc) => {
                    'id': doc.id,
                    ...doc.data(),
                  })
              .toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment Methods'),
        backgroundColor: Colors.blue[600],
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      backgroundColor: const Color(0xFFF5F5F5),
      body: _isLoading
          ? Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Text(
                    'Saved Cards',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Manage your payment methods',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey[600],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Saved Cards List
                  if (_savedCards.isEmpty)
                    _buildEmptyState()
                  else
                    ..._savedCards.map((card) => _buildCardItem(card)),

                  const SizedBox(height: 24),

                  // Add Card Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        _showAddCardDialog();
                      },
                      icon: Icon(Icons.add_card, size: 20),
                      label: Text('Add New Card'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue[600],
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Security Info
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.blue[50],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue[200]!),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.security, color: Colors.blue[600], size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Your card information is encrypted and secure',
                            style: TextStyle(
                              color: Colors.blue[900],
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.grey[200]!,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.grey[100],
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.credit_card_outlined,
              size: 48,
              color: Colors.grey[400],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'No saved cards',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.grey[800],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Add a card for faster checkout',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey[600],
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildCardItem(Map<String, dynamic> card) {
    final cardNumber = card['cardNumber'] ?? '';
    final cardType = card['cardType'] ?? 'Unknown';
    final cardholderName = card['cardholderName'] ?? '';
    final expiryDate = card['expiryDate'] ?? '';
    final isDefault = card['isDefault'] ?? false;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDefault ? Colors.blue[600]! : Colors.grey[300]!,
          width: isDefault ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Card Icon
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _getCardTypeColor(cardType).withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              _getCardTypeIcon(cardType),
              color: _getCardTypeColor(cardType),
              size: 28,
            ),
          ),
          const SizedBox(width: 16),
          
          // Card Details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      cardType,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    if (isDefault) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.blue[100],
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Default',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Colors.blue[700],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '•••• •••• •••• ${cardNumber.substring(cardNumber.length - 4)}',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  cardholderName,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[500],
                  ),
                ),
                Text(
                  'Expires $expiryDate',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[500],
                  ),
                ),
              ],
            ),
          ),
          
          // Actions
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'default') {
                _setAsDefault(card['id']);
              } else if (value == 'delete') {
                _deleteCard(card['id']);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'default',
                child: Row(
                  children: [
                    Icon(Icons.star, size: 16),
                    const SizedBox(width: 8),
                    Text(isDefault ? 'Default Card' : 'Set as Default'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(Icons.delete, size: 16, color: Colors.red),
                    const SizedBox(width: 8),
                    Text('Delete', style: TextStyle(color: Colors.red)),
                  ],
                ),
              ),
            ],
            child: Icon(Icons.more_vert, color: Colors.grey[600]),
          ),
        ],
      ),
    );
  }

  IconData _getCardTypeIcon(String cardType) {
    switch (cardType.toLowerCase()) {
      case 'visa':
        return Icons.credit_card;
      case 'mastercard':
        return Icons.credit_card;
      case 'amex':
        return Icons.credit_card;
      case 'discover':
        return Icons.credit_card;
      default:
        return Icons.credit_card;
    }
  }

  Color _getCardTypeColor(String cardType) {
    switch (cardType.toLowerCase()) {
      case 'visa':
        return Colors.blue;
      case 'mastercard':
        return Colors.red;
      case 'amex':
        return Colors.green;
      case 'discover':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  void _showAddCardDialog() {
    final cardNumberController = TextEditingController();
    final cardholderController = TextEditingController();
    final expiryController = TextEditingController();
    final cvvController = TextEditingController();
    String detectedCardType = '';

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Icon(Icons.credit_card, color: Colors.blue[600]),
              const SizedBox(width: 12),
              Text('Add New Card'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
            // Card scanner removed due to package conflicts
              // Card Number with formatting
              TextField(
                controller: cardNumberController,
                decoration: InputDecoration(
                  labelText: 'Card Number',
                  hintText: '1234 5678 9012 3456',
                  prefixIcon: Icon(Icons.credit_card),
                  suffixIcon: detectedCardType.isNotEmpty
                      ? Container(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            detectedCardType.toUpperCase(),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: _getCardTypeColor(detectedCardType),
                            ),
                          ),
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(19),
                  CardNumberInputFormatter(),
                ],
                onChanged: (value) {
                  final cardType = _detectCardType(value.replaceAll(' ', ''));
                  setDialogState(() {
                    detectedCardType = cardType;
                  });
                },
              ),
              const SizedBox(height: 16),
              
              // Cardholder Name
              TextField(
                controller: cardholderController,
                decoration: InputDecoration(
                  labelText: 'Cardholder Name',
                  hintText: 'John Doe',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 16),
              
              // Expiry and CVV
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: expiryController,
                      decoration: InputDecoration(
                        labelText: 'Expiry',
                        hintText: 'MM/YY',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                        ExpiryDateInputFormatter(),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: cvvController,
                      decoration: InputDecoration(
                        labelText: 'CVV',
                        hintText: '123',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (_validateCardForm(
                  cardNumberController.text,
                  cardholderController.text,
                  expiryController.text,
                  cvvController.text,
                )) {
                  await _saveCard(
                    cardNumberController.text,
                    cardholderController.text,
                    expiryController.text,
                    cvvController.text,
                    detectedCardType,
                  );
                  Navigator.pop(context);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue[600],
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text('Add Card'),
            ),
          ],
        ),
      ),
    );
  }

  bool _validateCardForm(String cardNumber, String cardholder, String expiry, String cvv) {
    if (cardNumber.replaceAll(' ', '').length < 13) {
      _showError('Please enter a valid card number');
      return false;
    }
    if (cardholder.trim().isEmpty) {
      _showError('Please enter cardholder name');
      return false;
    }
    if (expiry.length != 5) {
      _showError('Please enter valid expiry date (MM/YY)');
      return false;
    }
    if (cvv.length < 3) {
      _showError('Please enter valid CVV');
      return false;
    }
    return true;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
      ),
    );
  }

  Future<void> _saveCard(String cardNumber, String cardholder, String expiry, String cvv, String cardType) async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;

      // Show loading indicator
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => Center(
          child: CircularProgressIndicator(),
        ),
      );

      // Tokenize the card with Xendit
      final expiryParts = expiry.split('/');
      final expiryMonth = expiryParts[0].trim();
      final expiryYear = expiryParts[1].trim();

      final publicKey = 'xnd_public_production_URpX8ek5HxH2p4tGdQZTKlIYvKg4MxYDohPPgYWMk_dLCfyoj4C4R7r8llHRByJ';

      // Encode the API key with Basic auth (key + colon)
      final basicAuth = base64Encode(utf8.encode('$publicKey:'));

      final requestBody = {
        'card_data': {
          'account_number': cardNumber.replaceAll(' ', ''),
          'card_number': cardNumber.replaceAll(' ', ''),
          'exp_month': expiryMonth,
          'exp_year': expiryYear.length == 2 ? '20$expiryYear' : expiryYear,
          'cvv': cvv,
        },
        'is_single_use': false, // false = multiple use (can be charged multiple times)
        'should_authenticate': false,
      };

      final tokenResponse = await http.post(
        Uri.parse('https://api.xendit.co/v2/credit_card_tokens'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Basic $basicAuth',
        },
        body: jsonEncode(requestBody),
      );


      // Close loading dialog
      if (mounted) Navigator.pop(context);

      if (tokenResponse.statusCode != 200) {
        final errorData = jsonDecode(tokenResponse.body);
        throw Exception('Failed to tokenize card: ${errorData['error_code']} - ${errorData['message']}');
      }

      final tokenData = jsonDecode(tokenResponse.body);
      final cardToken = tokenData['id'];

      // If this is the first card, set it as default
      final isDefault = _savedCards.isEmpty;

      await _firestore
          .collection('users')
          .doc(currentUser.uid)
          .collection('saved_cards')
          .add({
        'cardNumber': cardNumber.replaceAll(' ', ''),
        'cardholderName': cardholder,
        'expiryDate': expiry,
        'cardType': cardType,
        'cardToken': cardToken, // Save the Xendit token
        'isDefault': isDefault,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await _loadSavedCards();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Card saved successfully!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      _showError('Failed to save card: $e');
    }
  }

  Future<void> _setAsDefault(String cardId) async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;

      // Remove default from all cards
      final batch = _firestore.batch();
      for (final card in _savedCards) {
        if (card['isDefault'] == true) {
          batch.update(
            _firestore
                .collection('users')
                .doc(currentUser.uid)
                .collection('saved_cards')
                .doc(card['id']),
            {'isDefault': false},
          );
        }
      }

      // Set new default
      batch.update(
        _firestore
            .collection('users')
            .doc(currentUser.uid)
            .collection('saved_cards')
            .doc(cardId),
        {'isDefault': true},
      );

      await batch.commit();
      await _loadSavedCards();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Default card updated!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      _showError('Failed to update default card: $e');
    }
  }

  Future<void> _deleteCard(String cardId) async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;

      await _firestore
          .collection('users')
          .doc(currentUser.uid)
          .collection('saved_cards')
          .doc(cardId)
          .delete();

      await _loadSavedCards();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Card deleted successfully!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      _showError('Failed to delete card: $e');
    }
  }

  String _detectCardType(String cardNumber) {
    if (cardNumber.startsWith('4')) return 'visa';
    if (cardNumber.startsWith('5') || cardNumber.startsWith('2')) return 'mastercard';
    if (cardNumber.startsWith('3')) return 'amex';
    if (cardNumber.startsWith('6')) return 'discover';
    return 'unknown';
  }
}

// Custom input formatters
class CardNumberInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.length <= 4) return newValue;
    
    final buffer = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(text[i]);
    }
    
    return TextEditingValue(
      text: buffer.toString(),
      selection: TextSelection.collapsed(offset: buffer.length),
    );
  }
}

class ExpiryDateInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text.replaceAll('/', ''); // Remove any existing slashes
    
    if (text.isEmpty) {
      return newValue;
    }
    
    if (text.length <= 2) {
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    
    // Format as MM/YY
    final month = text.substring(0, 2);
    final year = text.substring(2, text.length > 4 ? 4 : text.length);
    final formatted = '$month/$year';
    
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}