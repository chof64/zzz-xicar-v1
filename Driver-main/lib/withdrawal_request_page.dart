import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'withdrawal_service.dart';

class WithdrawalRequestPage extends StatefulWidget {
  final double availableBalance;

  const WithdrawalRequestPage({super.key, required this.availableBalance});

  @override
  _WithdrawalRequestPageState createState() => _WithdrawalRequestPageState();
}

class _WithdrawalRequestPageState extends State<WithdrawalRequestPage> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  
  String? _selectedPaymentMethod;
  String? _selectedChannelCode;
  bool _isSubmitting = false;

  // Saved payment details per method
  Map<String, Map<String, String>> _savedDetails = {};

  // Payment method fields
  final _accountNameController = TextEditingController();
  final _accountNumberController = TextEditingController();
  final _bankNameController = TextEditingController();
  final _gcashNumberController = TextEditingController();
  final _paymayaNumberController = TextEditingController();

  // Xendit disbursement fee structure
  static const double _disbursementFee = 10.0; // ₱10 disbursement fee
  static const double _vatFee = 1.2;           // ₱1.20 VAT
  static const double _xenditFeePercent = 2.3; // 2.3% Xendit fee

  // Payment methods: GCash and Maya (via Xendit disbursement)
  final List<Map<String, dynamic>> _paymentMethods = [
    {
      'id': 'gcash',
      'name': 'GCash',
      'icon': Icons.phone_android,
      'imagePath': 'images/gcash.png',
      'color': Colors.blue,
      'channelCode': 'PH_GCASH',
      'description': 'Instant transfer via Xendit',
    },
    {
      'id': 'paymaya',
      'name': 'Maya',
      'icon': Icons.payment,
      'imagePath': 'images/maya.png',
      'color': Colors.green,
      'channelCode': 'PH_PAYMAYA',
      'description': 'Instant transfer via Xendit',
    },
  ];

  @override
  void initState() {
    super.initState();
    _amountController.addListener(() {
      setState(() {});
    });
    _loadSavedDetails();
  }

  Future<void> _loadSavedDetails() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final doc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .collection('savedPaymentMethods')
          .doc('withdrawal')
          .get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final Map<String, Map<String, String>> loaded = {};
        for (final key in data.keys) {
          if (data[key] is Map) {
            loaded[key] = Map<String, String>.from(
              (data[key] as Map).map((k, v) => MapEntry(k.toString(), v.toString())),
            );
          }
        }
        setState(() => _savedDetails = loaded);
      }
    } catch (_) {}
  }

  void _fillSavedDetails(String methodId) {
    final saved = _savedDetails[methodId];
    if (saved == null) return;
    _accountNameController.text = saved['accountName'] ?? '';
    if (methodId == 'gcash') {
      _gcashNumberController.text = saved['accountNumber'] ?? '';
    } else if (methodId == 'paymaya') {
      _paymayaNumberController.text = saved['accountNumber'] ?? '';
    } else {
      _accountNumberController.text = saved['accountNumber'] ?? '';
    }
  }

  Future<void> _saveDetails(String methodId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      String accountNumber = '';
      if (methodId == 'gcash') {
        accountNumber = _gcashNumberController.text.trim();
      } else if (methodId == 'paymaya') {
        accountNumber = _paymayaNumberController.text.trim();
      } else {
        accountNumber = _accountNumberController.text.trim();
      }
      await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .collection('savedPaymentMethods')
          .doc('withdrawal')
          .set({
        methodId: {
          'accountName': _accountNameController.text.trim(),
          'accountNumber': accountNumber,
        },
      }, SetOptions(merge: true));
      _savedDetails[methodId] = {
        'accountName': _accountNameController.text.trim(),
        'accountNumber': accountNumber,
      };
    } catch (_) {}
  }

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

  /// Calculate processing fee: ₱10 disbursement + ₱1.20 VAT + 2.3% Xendit fee
  double _calculateFee(double amount) {
    if (_selectedPaymentMethod == null) return 0.0;
    return _disbursementFee + _vatFee + (amount * (_xenditFeePercent / 100));
  }

  /// Get the Xendit percentage fee only
  double _getXenditFee(double amount) {
    return amount * (_xenditFeePercent / 100);
  }

  /// Get the net amount the driver will receive
  double _getNetAmount(double amount) {
    return amount - _calculateFee(amount);
  }

  /// Show confirmation dialog with fee breakdown before submitting
  Future<bool> _showFeeConfirmationDialog(double amount) async {
    final netAmount = _getNetAmount(amount);

    return await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header icon
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Color(0xFF1E40AF).withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.receipt_long, color: Color(0xFF1E40AF), size: 36),
                ),
                SizedBox(height: 16),
                Text(
                  'Payout Summary',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                ),
                SizedBox(height: 20),

                // Fee breakdown
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey[200]!),
                  ),
                  child: Column(
                    children: [
                      _feeRow('Payout Amount', '₱${amount.toStringAsFixed(2)}', isBold: false),
                      SizedBox(height: 10),
                      _feeRow('Disbursement Fee', '-₱${_disbursementFee.toStringAsFixed(2)}', isBold: false, color: Colors.red[700]),
                      SizedBox(height: 6),
                      _feeRow('VAT', '-₱${_vatFee.toStringAsFixed(2)}', isBold: false, color: Colors.red[700]),
                      SizedBox(height: 6),
                      _feeRow('Xendit Fee ($_xenditFeePercent%)', '-₱${_getXenditFee(amount).toStringAsFixed(2)}', isBold: false, color: Colors.red[700]),
                      SizedBox(height: 8),
                      Divider(thickness: 1),
                      SizedBox(height: 8),
                      _feeRow('You Will Receive', '₱${netAmount.toStringAsFixed(2)}', isBold: true, color: Colors.green[700]),
                    ],
                  ),
                ),

                SizedBox(height: 12),

                // Fee note
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.amber[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.amber[200]!),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: Colors.amber[800], size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Fee: ₱${_disbursementFee.toStringAsFixed(0)} disbursement + ₱${_vatFee.toStringAsFixed(1)} VAT + $_xenditFeePercent% Xendit fee.',
                          style: TextStyle(fontSize: 12, color: Colors.amber[900]),
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: 20),

                // Buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context, false),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: Colors.grey[400]!),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text('Cancel', style: TextStyle(color: Colors.grey[700], fontSize: 15)),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF1E40AF),
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 2,
                        ),
                        child: Text('Confirm', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ) ?? false;
  }

  Widget _feeRow(String label, String value, {bool isBold = false, Color? color}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(
          fontSize: isBold ? 14 : 13,
          fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? Color(0xFF64748B),
        )),
        Text(value, style: TextStyle(
          fontSize: isBold ? 15 : 13,
          fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? Color(0xFF334155),
        )),
      ],
    );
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
      final fee = _calculateFee(amount);
      final netAmount = _getNetAmount(amount);

      // Show confirmation dialog with fee breakdown
      final confirmed = await _showFeeConfirmationDialog(amount);
      if (!confirmed) {
        setState(() => _isSubmitting = false);
        return;
      }
      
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
        channelCode: _selectedChannelCode ??
            (_selectedPaymentMethod == 'gcash' ? 'PH_GCASH' : 'PH_PAYMAYA'),
        accountNumber: accountNumber,
        accountHolderName: _accountNameController.text.trim(),
        processingFee: fee,
        netAmount: netAmount,
        feeType: 'flat_plus_vat_plus_xendit',
      );

      if (result['success']) {
        await _saveDetails(_selectedPaymentMethod!);
        await _showWithdrawalSubmittedDialog(amount, netAmount);
        if (mounted) Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ ${result['message']}'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 4),
          ),
        );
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

  Future<void> _showWithdrawalSubmittedDialog(double amount, double netAmount) async {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 48),
              ),
              const SizedBox(height: 16),
              const Text(
                'Withdrawal Submitted!',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Amount deducted', style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                        Text('₱${amount.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('You will receive', style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                        Text('₱${netAmount.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF15803D))),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.blue[100]!),
                ),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, color: Colors.blue[700], size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Your withdrawal is being processed. An admin will review and approve your request.',
                            style: TextStyle(fontSize: 13, color: Color(0xFF1E40AF)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.schedule, color: Colors.blue[700], size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Processing time: within minutes via Xendit.',
                            style: TextStyle(fontSize: 13, color: Color(0xFF1E40AF)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.cancel_outlined, color: Colors.blue[700], size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'You can cancel this request from your withdrawal history while it is still pending.',
                            style: TextStyle(fontSize: 13, color: Color(0xFF1E40AF)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E40AF),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Got it', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveFeeBreakdown() {
    final amountText = _amountController.text;
    final amount = double.tryParse(amountText);
    if (amount == null || amount <= 0 || _selectedPaymentMethod == null) {
      return SizedBox.shrink();
    }

    final netAmount = _getNetAmount(amount);
    final xenditFee = _getXenditFee(amount);
    final totalFee = _calculateFee(amount);

    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Color(0xFF1E40AF).withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.receipt_outlined, color: Color(0xFF1E40AF), size: 16),
              ),
              SizedBox(width: 8),
              Text('Fee Summary', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1E293B))),
            ],
          ),
          SizedBox(height: 16),
          _feeRow('Payout amount', '\u20b1${amount.toStringAsFixed(2)}'),
          SizedBox(height: 8),
          _feeRow('Disbursement', '-\u20b1${_disbursementFee.toStringAsFixed(2)}', color: Color(0xFF94A3B8)),
          SizedBox(height: 4),
          _feeRow('VAT', '-\u20b1${_vatFee.toStringAsFixed(2)}', color: Color(0xFF94A3B8)),
          SizedBox(height: 4),
          _feeRow('Xendit fee ($_xenditFeePercent%)', '-\u20b1${xenditFee.toStringAsFixed(2)}', color: Color(0xFF94A3B8)),
          SizedBox(height: 6),
          _feeRow('Total fee', '-\u20b1${totalFee.toStringAsFixed(2)}', color: Colors.red[400]),
          SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            decoration: BoxDecoration(
              color: Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('You\u2019ll receive', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF15803D))),
                Text('\u20b1${netAmount.toStringAsFixed(2)}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentMethodTile(Map<String, dynamic> method) {
    final isSelected = _selectedPaymentMethod == method['id'];
    final hasImage = method['imagePath'] != null;
    final Color methodColor = method['color'] as Color;
    final hasSaved = _savedDetails.containsKey(method['id']);
    
    return AnimatedContainer(
      duration: Duration(milliseconds: 200),
      decoration: BoxDecoration(
        gradient: isSelected
            ? LinearGradient(
                colors: [methodColor.withOpacity(0.08), methodColor.withOpacity(0.03)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: isSelected ? null : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected ? methodColor : Colors.grey[200]!,
          width: isSelected ? 2 : 1,
        ),
        boxShadow: isSelected
            ? [BoxShadow(color: methodColor.withOpacity(0.15), blurRadius: 12, offset: Offset(0, 4))]
            : [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 4, offset: Offset(0, 2))],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedPaymentMethod = method['id'];
              _selectedChannelCode = method['channelCode'];
            });
            _fillSavedDetails(method['id']);
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isSelected ? methodColor.withOpacity(0.15) : Colors.grey[100],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: hasImage
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.asset(
                              method['imagePath'],
                              width: 30,
                              height: 30,
                              errorBuilder: (context, error, stackTrace) {
                                return Icon(method['icon'], color: isSelected ? methodColor : Colors.grey[500], size: 26);
                              },
                            ),
                          )
                        : Icon(method['icon'], color: isSelected ? methodColor : Colors.grey[500], size: 26),
                  ),
                ),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        method['name'],
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? methodColor : Colors.black87,
                        ),
                      ),
                      if (method['description'] != null)
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                method['description'],
                                style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                              ),
                            ),
                            if (hasSaved)
                              Container(
                                margin: EdgeInsets.only(left: 6),
                                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Color(0xFF15803D).withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text('Saved', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF15803D))),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                AnimatedSwitcher(
                  duration: Duration(milliseconds: 200),
                  child: isSelected
                      ? Container(
                          key: ValueKey('selected'),
                          padding: EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: methodColor,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.check, color: Colors.white, size: 18),
                        )
                      : Container(
                          key: ValueKey('unselected'),
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.grey[300]!, width: 2),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentDetailsForm() {
    if (_selectedPaymentMethod == null) return SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 24),
        _sectionLabel('Account Details'),
        SizedBox(height: 10),

        Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: Offset(0, 2))],
          ),
          child: Column(
            children: [
              // Account Name (common for all methods)
              TextFormField(
                controller: _accountNameController,
                decoration: _modernInputDecoration(
                  label: 'Account Name',
                  hint: 'Enter your full name',
                  icon: Icons.person_outline,
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) return 'Please enter your account name';
                  return null;
                },
              ),
              SizedBox(height: 14),

              // Method-specific fields
              if (_selectedPaymentMethod == 'gcash')
                TextFormField(
                  controller: _gcashNumberController,
                  decoration: _modernInputDecoration(
                    label: 'GCash Number',
                    hint: '09XX XXX XXXX',
                    icon: Icons.phone_outlined,
                  ),
                  keyboardType: TextInputType.phone,
                  validator: (value) {
                    if (value == null || value.isEmpty) return 'Please enter your GCash number';
                    if (!value.startsWith('09') || value.length != 11) return 'Invalid GCash number';
                    return null;
                  },
                )
              else if (_selectedPaymentMethod == 'paymaya')
                TextFormField(
                  controller: _paymayaNumberController,
                  decoration: _modernInputDecoration(
                    label: 'Maya Number',
                    hint: '09XX XXX XXXX',
                    icon: Icons.phone_outlined,
                  ),
                  keyboardType: TextInputType.phone,
                  validator: (value) {
                    if (value == null || value.isEmpty) return 'Please enter your Maya number';
                    if (!value.startsWith('09') || value.length != 11) return 'Invalid Maya number';
                    return null;
                  },
                )
              else if (_selectedPaymentMethod == 'card')
                TextFormField(
                  controller: _accountNumberController,
                  decoration: _modernInputDecoration(
                    label: 'Card Number',
                    hint: 'Enter your card number',
                    icon: Icons.credit_card_outlined,
                  ),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    if (value == null || value.isEmpty) return 'Please enter card number';
                    return null;
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  InputDecoration _modernInputDecoration({required String label, required String hint, required IconData icon}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w500),
      hintStyle: TextStyle(color: Colors.grey[300]),
      prefixIcon: Icon(icon, color: Color(0xFF94A3B8), size: 20),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Color(0xFFE2E8F0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Color(0xFF1E40AF), width: 1.5),
      ),
      filled: true,
      fillColor: Color(0xFFF8FAFC),
      contentPadding: EdgeInsets.symmetric(vertical: 14, horizontal: 16),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFFF5F7FA),
      appBar: AppBar(
        title: Text('Withdraw Funds', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18)),
        backgroundColor: Colors.white,
        foregroundColor: Color(0xFF1E293B),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Container(height: 1, color: Colors.grey[200]),
        ),
      ),
      body: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Balance header
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(24, 28, 24, 28),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF1E40AF), Color(0xFF3B82F6), Color(0xFF60A5FA)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.account_balance_wallet_outlined, color: Colors.white60, size: 18),
                        SizedBox(width: 6),
                        Text('Available Balance', style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w500)),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(
                      '₱${widget.availableBalance.toStringAsFixed(2)}',
                      style: TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w800, letterSpacing: -1),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: EdgeInsets.fromLTRB(20, 24, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Amount input section
                    _sectionLabel('Amount'),
                    SizedBox(height: 10),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: Offset(0, 2))],
                      ),
                      child: TextFormField(
                        controller: _amountController,
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                        decoration: InputDecoration(
                          hintText: '0.00',
                          hintStyle: TextStyle(color: Colors.grey[300], fontSize: 22, fontWeight: FontWeight.w700),
                          prefixIcon: Padding(
                            padding: EdgeInsets.only(left: 16, right: 4),
                            child: Text('₱', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Color(0xFF1E40AF))),
                          ),
                          prefixIconConstraints: BoxConstraints(minWidth: 36),
                          suffixIcon: Container(
                            margin: EdgeInsets.only(right: 8),
                            child: TextButton(
                              onPressed: () {
                                _amountController.text = widget.availableBalance.toStringAsFixed(2);
                              },
                              style: TextButton.styleFrom(
                                backgroundColor: Color(0xFF1E40AF).withOpacity(0.08),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                padding: EdgeInsets.symmetric(horizontal: 12),
                              ),
                              child: Text('MAX', style: TextStyle(color: Color(0xFF1E40AF), fontWeight: FontWeight.w700, fontSize: 12)),
                            ),
                          ),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                        ),
                        keyboardType: TextInputType.numberWithOptions(decimal: true),
                        validator: (value) {
                          if (value == null || value.isEmpty) return 'Enter payout amount';
                          final amount = double.tryParse(value);
                          if (amount == null || amount <= 0) return 'Enter a valid amount';
                          if (amount > widget.availableBalance) return 'Insufficient balance';
                          if (amount < 50) return 'Minimum payout is ₱50.00';
                          return null;
                        },
                      ),
                    ),

                    SizedBox(height: 28),

                    // Payment method section
                    _sectionLabel('Send to'),
                    SizedBox(height: 10),
                    ..._paymentMethods.map((method) => Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: _buildPaymentMethodTile(method),
                    )),

                    // Payment details form
                    _buildPaymentDetailsForm(),

                    SizedBox(height: 24),

                    // Live fee breakdown
                    _buildLiveFeeBreakdown(),

                    SizedBox(height: 24),

                    // Info card
                    Container(
                      padding: EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Color(0xFFF0F4FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          _infoItem(Icons.bolt_outlined, 'Arrives within minutes'),
                          _infoItem(Icons.shield_outlined, 'Powered by Xendit disbursement'),
                          _infoItem(Icons.receipt_long_outlined, '₱${_disbursementFee.toStringAsFixed(0)} + ₱${_vatFee.toStringAsFixed(1)} VAT + $_xenditFeePercent% fee per transaction'),
                        ],
                      ),
                    ),

                    SizedBox(height: 28),

                    // Submit button
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _isSubmitting ? null : _submitWithdrawalRequest,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF1E40AF),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: Color(0xFF1E40AF).withOpacity(0.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 0,
                        ),
                        child: _isSubmitting
                            ? SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.send_rounded, size: 20),
                                  SizedBox(width: 8),
                                  Text('Submit Request', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                ],
                              ),
                      ),
                    ),

                    SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF64748B), letterSpacing: 0.3),
    );
  }

  Widget _infoItem(IconData icon, String text) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Color(0xFF1E40AF)),
          SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: Color(0xFF475569), fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }
}
