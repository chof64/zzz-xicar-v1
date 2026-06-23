import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:xicar_user/services/movider_service.dart';
import 'package:xicar_user/services/email_otp_service.dart';

enum OtpMethod { none, sms, email }

class PhoneVerificationScreen extends StatefulWidget {
  final String? phoneNumber;
  final String? userId;

  const PhoneVerificationScreen({
    super.key,
    this.phoneNumber,
    this.userId,
  });

  @override
  State<PhoneVerificationScreen> createState() => _PhoneVerificationScreenState();
}

class _PhoneVerificationScreenState extends State<PhoneVerificationScreen> {
  final List<TextEditingController> _codeControllers = List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _codeFocusNodes = List.generate(6, (_) => FocusNode());

  bool _isLoading = false;
  bool _isVerifying = false;
  String? _userPhoneNumber;
  String? _userEmail;
  String? _userName;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;
  OtpMethod _selectedMethod = OtpMethod.none;
  bool _codeSent = false;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  /// Load user data (phone + email) from Firestore
  Future<void> _loadUserData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      setState(() => _isLoading = true);

      try {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();

        final data = userDoc.data();
        if (data != null) {
          setState(() {
            _userPhoneNumber = (data['phoneNumber'] as String?)?.isNotEmpty == true
                ? data['phoneNumber']
                : null;
            _userEmail = user.email ?? data['email'];
            _userName = data['fullName'] ?? data['name'];
          });
        }
      } catch (e) {
        debugPrint('Error loading user data: $e');
      }

      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    for (var controller in _codeControllers) {
      controller.dispose();
    }
    for (var node in _codeFocusNodes) {
      node.dispose();
    }
    _cooldownTimer?.cancel();
    super.dispose();
  }

  /// Show the OTP method chooser (SMS or Email)
  void _showOtpMethodChooser() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                Text(
                  'Choose Verification Method',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  'How would you like to receive your verification code?',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                  ),
                ),

                const SizedBox(height: 24),

                // SMS Option
                _OtpMethodTile(
                  icon: Icons.sms_outlined,
                  iconColor: Colors.green[600]!,
                  title: 'SMS',
                  subtitle: _userPhoneNumber != null
                      ? 'Send code to ${_maskPhone(_userPhoneNumber!)}'
                      : 'No phone number on file',
                  enabled: _userPhoneNumber != null,
                  onTap: () {
                    Navigator.pop(context);
                    _sendOtp(OtpMethod.sms);
                  },
                ),

                const SizedBox(height: 12),

                // Email Option
                _OtpMethodTile(
                  icon: Icons.email_outlined,
                  iconColor: Colors.blue[600]!,
                  title: 'Email',
                  subtitle: _userEmail != null
                      ? 'Send code to ${_maskEmail(_userEmail!)}'
                      : 'No email address on file',
                  enabled: _userEmail != null,
                  onTap: () {
                    Navigator.pop(context);
                    _sendOtp(OtpMethod.email);
                  },
                ),

                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Mask phone number for display: +63917****89
  String _maskPhone(String phone) {
    if (phone.length <= 6) return phone;
    return '${phone.substring(0, phone.length - 6)}****${phone.substring(phone.length - 2)}';
  }

  /// Mask email for display: j***e@gmail.com
  String _maskEmail(String email) {
    final parts = email.split('@');
    if (parts.length != 2) return email;
    final name = parts[0];
    final domain = parts[1];
    if (name.length <= 2) return '${name[0]}***@$domain';
    return '${name[0]}***${name[name.length - 1]}@$domain';
  }

  /// Send OTP via the chosen method
  Future<void> _sendOtp(OtpMethod method) async {
    // Validate availability
    if (method == OtpMethod.sms && _userPhoneNumber == null) {
      _showErrorDialog('No phone number found on your account. Please add a phone number in Settings, or use Email OTP instead.');
      return;
    }
    if (method == OtpMethod.email && _userEmail == null) {
      _showErrorDialog('No email address found on your account. Please use SMS OTP instead.');
      return;
    }

    setState(() {
      _isLoading = true;
      _selectedMethod = method;
    });

    Map<String, dynamic> result;

    if (method == OtpMethod.sms) {
      final moviderService = MoviderService();
      result = await moviderService.sendVerificationCode(_userPhoneNumber!);
    } else {
      final emailOtpService = EmailOtpService();
      result = await emailOtpService.sendVerificationCode(
        _userEmail!,
        userName: _userName,
      );
    }

    setState(() => _isLoading = false);

    if (result['success'] == true) {
      setState(() {
        _codeSent = true;
        _cooldownSeconds = 120;
        // Clear any previous code
        _codeControllers[0].clear();
      });

      _cooldownTimer?.cancel();
      _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_cooldownSeconds > 0) {
          setState(() => _cooldownSeconds--);
        } else {
          timer.cancel();
        }
      });

      final destination = method == OtpMethod.sms
          ? _maskPhone(_userPhoneNumber!)
          : _maskEmail(_userEmail!);
      _showSuccessSnackBar('Verification code sent to $destination');
      _codeFocusNodes[0].requestFocus();
    } else {
      setState(() => _selectedMethod = OtpMethod.none);
      _showErrorDialog(result['error'] ?? 'Failed to send verification code. Please try again.');
    }
  }

  /// Resend code using the same method
  Future<void> _resendCode() async {
    if (_cooldownSeconds > 0) {
      _showErrorDialog('Please wait $_cooldownSeconds seconds');
      return;
    }
    await _sendOtp(_selectedMethod);
  }

  /// Verify the entered code
  Future<void> _verifyCode() async {
    final code = _codeControllers[0].text;
    if (code.length != 6) {
      _showErrorDialog('Please enter the complete 6-digit code');
      return;
    }

    setState(() => _isVerifying = true);

    bool verified = false;

    if (_selectedMethod == OtpMethod.sms) {
      if (_userPhoneNumber == null) {
        setState(() => _isVerifying = false);
        _showErrorDialog('Phone number not found. Please try again.');
        return;
      }
      final moviderService = MoviderService();
      verified = await moviderService.verifyCode(_userPhoneNumber!, code);
    } else if (_selectedMethod == OtpMethod.email) {
      if (_userEmail == null) {
        setState(() => _isVerifying = false);
        _showErrorDialog('Email not found. Please try again.');
        return;
      }
      final emailOtpService = EmailOtpService();
      verified = await emailOtpService.verifyCode(_userEmail!, code);
    }

    setState(() => _isVerifying = false);

    if (verified) {
      // Update user document
      final userId = widget.userId ?? FirebaseAuth.instance.currentUser?.uid;
      if (userId != null) {
        final updateData = <String, dynamic>{
          'phoneVerified': true,
          'phoneVerifiedAt': FieldValue.serverTimestamp(),
        };
        // If it was SMS verification, make sure phone is saved
        if (_selectedMethod == OtpMethod.sms && _userPhoneNumber != null) {
          updateData['phoneNumber'] = _userPhoneNumber;
        }
        // Store the method used
        updateData['lastVerificationMethod'] = _selectedMethod == OtpMethod.sms ? 'sms' : 'email';

        await FirebaseFirestore.instance.collection('users').doc(userId).update(updateData);
      }

      if (mounted) {
        if (widget.phoneNumber != null && widget.userId != null) {
          // Settings flow - go back
          Navigator.of(context).pop(true);
        } else {
          // Post-login flow - go to home
          Navigator.of(context).pushReplacementNamed('/home');
        }
      }
    } else {
      _showErrorDialog('Invalid verification code');
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Error'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green[600],
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            children: [
              // Back button
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back, color: Colors.black87),
                  padding: EdgeInsets.zero,
                ),
              ),

              const SizedBox(height: 20),

              // Main content
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Security icon
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: _selectedMethod == OtpMethod.email
                            ? Colors.blue[50]
                            : _selectedMethod == OtpMethod.sms
                                ? Colors.green[50]
                                : Colors.blue[50],
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _selectedMethod == OtpMethod.email
                            ? Icons.email_outlined
                            : _selectedMethod == OtpMethod.sms
                                ? Icons.sms_outlined
                                : Icons.security,
                        size: 40,
                        color: _selectedMethod == OtpMethod.email
                            ? Colors.blue[600]
                            : _selectedMethod == OtpMethod.sms
                                ? Colors.green[600]
                                : Colors.blue[600],
                      ),
                    ),

                    const SizedBox(height: 32),

                    // Title
                    Text(
                      _codeSent
                          ? (_selectedMethod == OtpMethod.email
                              ? 'Email Verification'
                              : 'Phone Verification')
                          : 'Identity Verification',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                        letterSpacing: -0.5,
                      ),
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: 12),

                    // Subtitle
                    Text(
                      _codeSent
                          ? 'Enter the 6-digit code sent to ${_selectedMethod == OtpMethod.sms ? _maskPhone(_userPhoneNumber!) : _maskEmail(_userEmail!)}'
                          : 'Tap the button below to receive a verification code via SMS or Email',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.grey[600],
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: 48),

                    // Loading state
                    if (_isLoading || _isVerifying) ...[
                      Column(
                        children: [
                          CircularProgressIndicator(
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.blue[600]!),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _isVerifying
                                ? 'Verifying code...'
                                : 'Sending verification code...',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey[600],
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ]
                    // Code input (after code is sent)
                    else if (_codeSent) ...[
                      // Verification code input
                      TextField(
                        controller: _codeControllers[0],
                        focusNode: _codeFocusNodes[0],
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        enabled: !_isLoading && !_isVerifying,
                        style: TextStyle(
                          color: Colors.blue[700],
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Verification Code',
                          labelStyle: TextStyle(color: Colors.blue[600]),
                          hintText: 'Enter 6-digit code',
                          hintStyle: TextStyle(color: Colors.blue[300]),
                          prefixIcon: Icon(Icons.verified_user, color: Colors.blue[600]),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey[300]!),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.blue[600]!, width: 2),
                          ),
                        ),
                        onChanged: (value) {
                          if (value.length == 6) {
                            _verifyCode();
                          }
                        },
                      ),

                      const SizedBox(height: 32),

                      // Verify button
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton(
                          onPressed: (_isLoading || _isVerifying) ? null : _verifyCode,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue[600],
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          child: const Text(
                            'Verify & Continue',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Resend / Switch method row
                      if (_cooldownSeconds > 0) ...[
                        Text(
                          'Resend code in $_cooldownSeconds seconds',
                          style: TextStyle(
                            color: Colors.grey[500],
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ] else ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            TextButton(
                              onPressed: _resendCode,
                              child: Text(
                                'Resend Code',
                                style: TextStyle(
                                  color: Colors.blue[600],
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(' | ', style: TextStyle(color: Colors.grey[400])),
                            TextButton(
                              onPressed: () {
                                // Reset and show method chooser
                                setState(() {
                                  _codeSent = false;
                                  _selectedMethod = OtpMethod.none;
                                  _codeControllers[0].clear();
                                });
                                _showOtpMethodChooser();
                              },
                              child: Text(
                                'Try Another Method',
                                style: TextStyle(
                                  color: Colors.grey[600],
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ]
                    // Initial state: Get OTP button
                    else ...[
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton.icon(
                          onPressed: _isLoading ? null : _showOtpMethodChooser,
                          icon: const Icon(Icons.lock_outline, color: Colors.white),
                          label: const Text(
                            'Get Verification Code',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue[600],
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // Available methods hint
                      Text(
                        _userPhoneNumber != null && _userEmail != null
                            ? 'You can verify via SMS or Email'
                            : _userPhoneNumber != null
                                ? 'You can verify via SMS'
                                : _userEmail != null
                                    ? 'You can verify via Email'
                                    : 'No verification method available',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey[500],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Bottom spacing
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tile widget for OTP method selection
class _OtpMethodTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;

  const _OtpMethodTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled ? Colors.white : Colors.grey[50],
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: enabled ? onTap : () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                title == 'SMS'
                    ? 'No phone number on your account. Please add one in Settings.'
                    : 'No email address on your account.',
              ),
              backgroundColor: Colors.orange[700],
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(
              color: enabled ? Colors.grey[300]! : Colors.grey[200]!,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              // Icon
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: enabled ? iconColor.withOpacity(0.1) : Colors.grey[100],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: enabled ? iconColor : Colors.grey[400],
                  size: 24,
                ),
              ),

              const SizedBox(width: 16),

              // Text
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: enabled ? Colors.black87 : Colors.grey[400],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: enabled ? Colors.grey[600] : Colors.grey[400],
                      ),
                    ),
                  ],
                ),
              ),

              // Arrow
              Icon(
                Icons.chevron_right,
                color: enabled ? Colors.grey[400] : Colors.grey[200],
              ),
            ],
          ),
        ),
      ),
    );
  }
}