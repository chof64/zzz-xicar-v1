import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'home_page.dart';
import 'user_service.dart';
import 'config/api_config.dart';
import 'services/email_otp_service.dart';
import 'services/device_security_service.dart';

class AuthSelectionScreen extends StatelessWidget {
  const AuthSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0F172A), Color(0xFF1E40AF), Color(0xFF3B82F6)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              children: [
                // Back button - only show if there's a previous route
                Row(
                  children: [
                    if (Navigator.canPop(context))
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.arrow_back, color: Colors.white),
                      ),
                  ],
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Logo
                      ClipRRect(
                        borderRadius: BorderRadius.circular(60),
                        child: Image.asset(
                          'images/driver logo.png',
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                        ),
                      ),
                      SizedBox(height: 30),
                      Text(
                        'Welcome to XICAR',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 10),
                      Text(
                        'Choose how you\'d like to continue',
                        style: TextStyle(fontSize: 16, color: Colors.white70),
                      ),
                      SizedBox(height: 60),

                      // Login Button
                      SizedBox(
                        width: double.infinity,
                        height: 55,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => LoginScreen(),
                              ),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Color(0xFF1E40AF),
                            elevation: 8,
                            shadowColor: Colors.black.withOpacity(0.2),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                          child: Text(
                            'LOGIN',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                      ),

                      SizedBox(height: 20),

                      // Register Button
                      SizedBox(
                        width: double.infinity,
                        height: 55,
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => RegisterScreen(),
                              ),
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(color: Colors.white, width: 2),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                          child: Text(
                            'CREATE ACCOUNT',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _smsCodeController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _isCodeSent = false;
  String? _emailError;
  String? _passwordError;
  String? _phoneError;
  String? _smsCodeError;
  int _countdown = 0;
  Timer? _timer;
  String _otpMethod = 'sms'; // 'sms' or 'email'

  // Movider credentials removed — now fetched via ApiConfig (XOR-obfuscated)

  // Secure storage for OTP codes (encrypted keychain/keystore)
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  // OTP generation helpers
  String _generateOtp() {
    final random = Random();
    return (100000 + random.nextInt(900000)).toString();
  }

  Future<void> _storeOtpCode(String phoneNumber, String code) async {
    await _secureStorage.write(key: 'verify_code_$phoneNumber', value: code);
    final expiry = DateTime.now().add(Duration(minutes: 5)).millisecondsSinceEpoch;
    await _secureStorage.write(key: 'verify_expiry_$phoneNumber', value: expiry.toString());
  }

  Future<String?> _getStoredOtpCode(String phoneNumber) async {
    final expiryStr = await _secureStorage.read(key: 'verify_expiry_$phoneNumber');
    final expiry = int.tryParse(expiryStr ?? '') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch > expiry) {
      await _clearOtpData(phoneNumber);
      return null;
    }
    return await _secureStorage.read(key: 'verify_code_$phoneNumber');
  }

  Future<void> _clearOtpData(String phoneNumber) async {
    await _secureStorage.delete(key: 'verify_code_$phoneNumber');
    await _secureStorage.delete(key: 'verify_expiry_$phoneNumber');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Color(0xFF1E40AF)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Login',
          style: TextStyle(
            color: Color(0xFF1E40AF),
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Welcome Back!',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1E40AF),
              ),
            ),
            SizedBox(height: 8),
            Text(
              'Sign in to continue',
              style: TextStyle(fontSize: 16, color: Colors.grey[600]),
            ),
            SizedBox(height: 40),

            // Email Field
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your email';
                }
                if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(value)) {
                  return 'Please enter a valid email address';
                }
                return null;
              },
              decoration: InputDecoration(
                labelText: 'Email Address',
                hintText: 'your@email.com',
                prefixIcon: Icon(Icons.email, color: _emailError != null ? Colors.red : Color(0xFF1E40AF)),
                errorText: _emailError,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: _emailError != null ? Colors.red : Colors.grey),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: _emailError != null ? Colors.red : Color(0xFF1E40AF), width: 2),
                ),
              ),
            ),

            SizedBox(height: 20),

            // Password Field
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your password';
                }
                return null;
              },
              decoration: InputDecoration(
                labelText: 'Password',
                hintText: 'Enter your password',
                prefixIcon: Icon(Icons.lock, color: _passwordError != null ? Colors.red : Color(0xFF1E40AF)),
                errorText: _passwordError,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off : Icons.visibility,
                    color: Color(0xFF64748B),
                  ),
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: _passwordError != null ? Colors.red : Colors.grey),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: _passwordError != null ? Colors.red : Color(0xFF1E40AF), width: 2),
                ),
              ),
            ),

            SizedBox(height: 20),

            // Phone Number Field with Get Code Button
            TextFormField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your phone number';
                }
                if (value.length != 10) {
                  return 'Please enter a valid 10-digit phone number';
                }
                return null;
              },
              decoration: InputDecoration(
                labelText: 'Phone Number',
                hintText: '9123456789',
                prefixText: '+63 ',
                prefixIcon: Icon(Icons.phone, color: _phoneError != null ? Colors.red : Color(0xFF1E40AF)),
                suffixIcon: Container(
                  width: 100,
                  height: 20,
                  margin: EdgeInsets.only(right: 8),
                  child: ElevatedButton(
                    onPressed: _isLoading || _countdown > 0 ? null : _showOtpMethodChooser,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isCodeSent ? Colors.green : Color(0xFF1E40AF),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                      minimumSize: Size(80, 36),
                    ),
                    child: _countdown > 0
                        ? Text(
                            '${_countdown}s',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          )
                        : Text(
                            _isCodeSent ? 'Resend' : 'Get Code',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ),
                errorText: _phoneError,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: _phoneError != null ? Colors.red : Colors.grey),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: _phoneError != null ? Colors.red : Color(0xFF1E40AF), width: 2),
                ),
              ),
            ),

            SizedBox(height: 20),

            // SMS Code Field (only show if code is sent)
            if (_isCodeSent)
              TextFormField(
                controller: _smsCodeController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 6,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter the verification code';
                  }
                  if (value.length != 6) {
                    return 'Please enter the complete 6-digit code';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: 'SMS Verification Code',
                  hintText: '123456',
                  prefixIcon: Icon(Icons.sms, color: _smsCodeError != null ? Colors.red : Color(0xFF1E40AF)),
                  errorText: _smsCodeError,
                  counterText: '',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: _smsCodeError != null ? Colors.red : Colors.grey),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: _smsCodeError != null ? Colors.red : Color(0xFF1E40AF), width: 2),
                  ),
                ),
              ),

            if (_isCodeSent) SizedBox(height: 20),

            // Forgot Password Button
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _showForgotPasswordModal,
                child: Text(
                  'Forgot Password?',
                  style: TextStyle(
                    color: Color(0xFF1E40AF),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),

            SizedBox(height: 10),

            // Login Button
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _loginUser,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFF1E40AF),
                  elevation: 8,
                  shadowColor: Color(0xFF1E40AF).withOpacity(0.3),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: _isLoading
                    ? SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : Text(
                        'LOGIN',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),

            SizedBox(height: 20),

            Center(
              child: TextButton(
                onPressed: () {
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (context) => RegisterScreen()),
                  );
                },
                child: Text(
                  'Don\'t have an account? Sign Up',
                  style: TextStyle(color: Color(0xFF1E40AF), fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  // Show forgot password modal
  void _showForgotPasswordModal() {
    final TextEditingController forgotEmailController = TextEditingController();
    bool isSendingReset = false;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black54,
      transitionDuration: Duration(milliseconds: 300),
      pageBuilder: (context, animation1, animation2) {
        return Container();
      },
      transitionBuilder: (context, animation1, animation2, child) {
        return ScaleTransition(
          scale: CurvedAnimation(
            parent: animation1,
            curve: Curves.easeOutBack,
          ),
          child: FadeTransition(
            opacity: animation1,
            child: StatefulBuilder(
              builder: (context, setState) {
                return AlertDialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  contentPadding: EdgeInsets.zero,
                  content: Container(
                    width: MediaQuery.of(context).size.width * 0.9,
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Icon
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            color: Color(0xFF1E40AF).withOpacity(0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.lock_reset,
                            color: Color(0xFF1E40AF),
                            size: 40,
                          ),
                        ),
                        SizedBox(height: 20),
                        // Title
                        Text(
                          'Reset Password',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E40AF),
                          ),
                        ),
                        SizedBox(height: 10),
                        // Description
                        Text(
                          'Enter your email address and we\'ll send you a link to reset your password.',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[600],
                          ),
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: 25),
                        // Email Field
                        TextField(
                          controller: forgotEmailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: 'Email Address',
                            hintText: 'your@email.com',
                            prefixIcon: Icon(
                              Icons.email,
                              color: Color(0xFF1E40AF),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: Color(0xFF1E40AF),
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 25),
                        // Send Reset Link Button
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: isSendingReset
                                ? null
                                : () async {
                                    if (forgotEmailController.text.isEmpty) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                              'Please enter your email address'),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                      return;
                                    }

                                    if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$')
                                        .hasMatch(forgotEmailController.text)) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content:
                                              Text('Please enter a valid email'),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                      return;
                                    }

                                    setState(() {
                                      isSendingReset = true;
                                    });

                                    try {
                                      await FirebaseAuth.instance
                                          .sendPasswordResetEmail(
                                        email: forgotEmailController.text.trim(),
                                      );

                                      // Close the forgot password modal
                                      Navigator.of(context).pop();

                                      // Show success confirmation
                                      _showPasswordResetConfirmation();
                                    } catch (e) {
                                      setState(() {
                                        isSendingReset = false;
                                      });

                                      String errorMessage =
                                          'Failed to send reset email. Please try again.';
                                      if (e.toString().contains('user-not-found')) {
                                        errorMessage =
                                            'No account found with this email address.';
                                      } else if (e
                                          .toString()
                                          .contains('network-request-failed')) {
                                        errorMessage =
                                            'Network error. Please check your connection.';
                                      }

                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(errorMessage),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Color(0xFF1E40AF),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: isSendingReset
                                ? SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                          Colors.white),
                                    ),
                                  )
                                : Text(
                                    'Send Reset Link',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                        ),
                        SizedBox(height: 15),
                        // Cancel Button
                        TextButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                          },
                          child: Text(
                            'Cancel',
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  // Show password reset confirmation
  void _showPasswordResetConfirmation() {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black54,
      transitionDuration: Duration(milliseconds: 300),
      pageBuilder: (context, animation1, animation2) {
        return Container();
      },
      transitionBuilder: (context, animation1, animation2, child) {
        return Transform.scale(
          scale: animation1.value,
          child: Opacity(
            opacity: animation1.value,
            child: AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Success icon
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_circle,
                      color: Colors.green,
                      size: 50,
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    'Email Sent!',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.green[700],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 15),
                  Text(
                    'We\'ve sent a password reset link to your email. Please check your inbox and follow the instructions.',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 25),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        padding: EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        'OK',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // Show success modal and navigate to homepage
  void _showSuccessModal() {
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: '',
      barrierColor: Colors.black54,
      transitionDuration: Duration(milliseconds: 300),
      pageBuilder: (context, animation1, animation2) {
        return Container();
      },
      transitionBuilder: (context, animation1, animation2, child) {
        return Transform.scale(
          scale: animation1.value,
          child: Opacity(
            opacity: animation1.value,
            child: AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Success icon
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_circle,
                      color: Colors.green,
                      size: 50,
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    'Welcome Back!',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E40AF),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 15),
                  Text(
                    'Login successful! Welcome back to XICAR.',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 25),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).pop(); // Close modal
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(builder: (context) => HomePage()),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF1E40AF),
                        padding: EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        'Continue',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ==================== 2-WAY OTP VERIFICATION ====================

  // Show bottom sheet to choose SMS or Email OTP
  void _showOtpMethodChooser() {
    if (_phoneController.text.length != 10) {
      _showErrorModal(
        'Invalid Phone Number',
        'Please enter a valid 10-digit phone number (without the +63 prefix).',
      );
      return;
    }

    final phone = '+63${_phoneController.text.trim()}';
    final email = _emailController.text.trim();
    final maskedPhone = '+63${_phoneController.text.trim().substring(0, 3)}****${_phoneController.text.trim().substring(7)}';
    final maskedEmail = email.isNotEmpty ? EmailOtpService.maskEmail(email) : '';

    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle bar
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                SizedBox(height: 20),
                Text(
                  'Choose Verification Method',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87),
                ),
                SizedBox(height: 8),
                Text(
                  'How would you like to receive your verification code?',
                  style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 24),
                // SMS Option
                _buildOtpMethodTile(
                  icon: Icons.sms_outlined,
                  iconColor: Colors.green[600]!,
                  title: 'SMS',
                  subtitle: 'Send code to $maskedPhone',
                  enabled: true,
                  onTap: () {
                    Navigator.pop(context);
                    _sendVerificationCode('sms');
                  },
                ),
                SizedBox(height: 12),
                // Email Option
                _buildOtpMethodTile(
                  icon: Icons.email_outlined,
                  iconColor: Colors.blue[600]!,
                  title: 'Email',
                  subtitle: email.isNotEmpty
                      ? 'Send code to $maskedEmail'
                      : 'No email address provided',
                  enabled: email.isNotEmpty,
                  onTap: () {
                    if (email.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Please enter your email address first.'),
                          backgroundColor: Colors.orange,
                        ),
                      );
                      return;
                    }
                    Navigator.pop(context);
                    _sendVerificationCode('email');
                  },
                ),
                SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildOtpMethodTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: enabled ? onTap : () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Please enter your email address first.'),
            backgroundColor: Colors.orange,
          ),
        );
      },
      child: Container(
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: enabled ? Colors.grey[300]! : Colors.grey[200]!),
          borderRadius: BorderRadius.circular(12),
          color: enabled ? Colors.white : Colors.grey[50],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: (enabled ? iconColor : Colors.grey[400]!).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: enabled ? iconColor : Colors.grey[400], size: 24),
            ),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: enabled ? Colors.black87 : Colors.grey[400])),
                  SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 13, color: enabled ? Colors.grey[600] : Colors.grey[400])),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: enabled ? Colors.grey[400] : Colors.grey[300]),
          ],
        ),
      ),
    );
  }

  // Send Verification Code via SMS or Email
    Future<void> _sendVerificationCode(String method) async {
    setState(() {
      _isLoading = true;
      _otpMethod = method;
    });

    try {
      final phoneNumber = '+63${_phoneController.text.trim()}';
      final formattedPhone = '63${_phoneController.text.trim()}';
      final email = _emailController.text.trim();

      // Demo account bypass for App Store / Play Store review
      const demoPhones = ['+639171234567', '+639390870362'];
      const demoEmail = 'xicarapp@gmail.com';
      if (demoPhones.contains(phoneNumber) || (method == 'email' && email == demoEmail)) {
        await _storeOtpCode(phoneNumber, '123456');
        setState(() {
          _isCodeSent = true;
          _isLoading = false;
          _countdown = 120;
        });
        _startCountdown();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Verification sent. If you have an account registered to this phone number, you will login successfully.'),
            backgroundColor: Colors.green,
          ),
        );
        return;
      }

      if (method == 'email') {
        // Send OTP via Email backend
        final success = await EmailOtpService.sendCode(email: email);
        if (success) {
          setState(() {
            _isCodeSent = true;
            _isLoading = false;
            _countdown = 120;
          });
          _startCountdown();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Verification code sent to ${EmailOtpService.maskEmail(email)}'),
              backgroundColor: Colors.green,
            ),
          );
        } else {
          throw Exception('Email backend returned failure');
        }
      } else {
        // Send OTP via SMS backend (Movider)
        final otpCode = _generateOtp();
        final otpApiKey = ApiConfig.getOtpApiKey();
        print('[DEBUG AUTH OTP-1] url=${ApiConfig.OTP_BACKEND_URL}/api/otp/send, apiKey=${otpApiKey.isEmpty ? "EMPTY" : "${otpApiKey.substring(0, 8)}..."}');
        final response = await http.post(
          Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/otp/send'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': otpApiKey,
          },
          body: jsonEncode({
            'phoneNumber': formattedPhone,
            'from': 'XICAR',
            'message': 'Your XICAR verification code is: $otpCode. Valid for 5 minutes.',
          }),
        );
        print('[DEBUG AUTH OTP-1] response status=${response.statusCode}, body=${response.body}');

        if (response.statusCode == 200 || response.statusCode == 201) {
          // Use the OTP code from backend response (backend generates its own OTP)
          final responseData = jsonDecode(response.body);
          final actualOtp = responseData['debug_code']?.toString() ?? otpCode;
          await _storeOtpCode(phoneNumber, actualOtp);
          setState(() {
            _isCodeSent = true;
            _isLoading = false;
            _countdown = 120;
          });
          _startCountdown();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Verification sent. If you have an account registered to this phone number, you will login successfully.'),
              backgroundColor: Colors.green,
            ),
          );
        } else {
          throw Exception('Failed to send verification code: ${response.body}');
        }
      }
    } catch (e) {
      print('[DEBUG AUTH OTP] ERROR: $e');
      setState(() { _isLoading = false; });
      _showErrorModal(
        'Verification Failed',
        method == 'email'
            ? 'Unable to send verification code to your email. Please try again.'
            : 'Unable to send verification code. Please check your phone number and try again.',
      );
    }
  }

  // Start countdown timer
  void _startCountdown() {
    _timer = Timer.periodic(Duration(seconds: 1), (timer) {
      if (_countdown > 0) {
        setState(() {
          _countdown--;
        });
      } else {
        timer.cancel();
      }
    });
  }

  // Verify OTP Code (SMS: backend Movider Verify, Email: backend verify)
  Future<bool> _verifySmsCodeWithMovider(String code) async {
    final phoneNumber = '+63${_phoneController.text.trim()}';
    final formattedPhone = '63${_phoneController.text.trim()}';
    final email = _emailController.text.trim();

    // Demo account bypass
    const demoPhones = ['+639171234567', '+639390870362'];
    if ((demoPhones.contains(phoneNumber) || email == 'xicarapp@gmail.com') && code == '123456') {
      return true;
    }

    try {
      if (_otpMethod == 'email' && email.isNotEmpty) {
        return await EmailOtpService.verifyCode(email: email, code: code);
      }

      // SMS: verify via backend (Movider Verify owns the code).
      final otpApiKey = ApiConfig.getOtpApiKey();
      final response = await http.post(
        Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/otp/verify'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': otpApiKey,
        },
        body: jsonEncode({
          'phoneNumber': formattedPhone,
          'code': code,
        }),
      );
      if (response.statusCode != 200) return false;
      final data = jsonDecode(response.body);
      return data['verified'] == true;
    } catch (e) {
      return false;
    }
  }

  // Show professional error modal
  void _showErrorModal(String title, String message) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black54,
      transitionDuration: Duration(milliseconds: 300),
      pageBuilder: (context, animation1, animation2) {
        return Container();
      },
      transitionBuilder: (context, animation1, animation2, child) {
        return Transform.scale(
          scale: animation1.value,
          child: Opacity(
            opacity: animation1.value,
            child: AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Error icon
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.red.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.error_outline,
                      color: Colors.red,
                      size: 50,
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.red[700],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 15),
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 25),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).pop(); // Close modal
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        padding: EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        'OK',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // Login method
  Future<void> _loginUser() async {
    if (!_formKey.currentState!.validate()) return;

    // Check if SMS verification is required
    if (!_isCodeSent) {
      _showErrorModal(
        'Phone Verification Required',
        'Please verify your phone number by requesting and entering the SMS verification code first.'
      );
      return;
    }

    if (_smsCodeController.text.length != 6) {
      _showErrorModal(
        'Invalid Verification Code',
        'Please enter the complete 6-digit verification code sent to your phone.'
      );
      return;
    }

    setState(() {
      _isLoading = true;
      _emailError = null;
      _passwordError = null;
      _phoneError = null;
      _smsCodeError = null;
    });

    try {
      // Initialize Firebase if needed
      try {
        if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp(
            options: FirebaseOptions(
              apiKey: ApiConfig.FIREBASE_API_KEY,
              appId: ApiConfig.FIREBASE_APP_ID_WEB,
              messagingSenderId: ApiConfig.FIREBASE_MESSAGING_SENDER_ID,
              projectId: ApiConfig.FIREBASE_PROJECT_ID,
              authDomain: ApiConfig.FIREBASE_AUTH_DOMAIN,
              storageBucket: ApiConfig.FIREBASE_STORAGE_BUCKET,
            ),
          );
        }
      } catch (e) {
        if (e.toString().contains('already initialized')) {
        } else {
          rethrow;
        }
      }

      // Verify SMS code with Movider
      bool isValidCode = await _verifySmsCodeWithMovider(_smsCodeController.text.trim());

      if (!isValidCode) {
        if (mounted) {
          _showErrorModal(
            'Invalid Verification Code',
            'The SMS verification code you entered is incorrect. Please check the code and try again.'
          );
        }
        return;
      }

      // Check if email and phone number match in Firestore
      String phoneNumber = '+63${_phoneController.text.trim()}';
      String email = _emailController.text.trim();

      // ✅ Sign in FIRST before querying Firestore (Firestore rules require auth)
      UserCredential userCredential;

      try {
        userCredential = await FirebaseAuth.instance
            .signInWithEmailAndPassword(
          email: email,
          password: _passwordController.text.trim(),
        );
      } catch (authError) {
        // If user doesn't exist in Firebase Auth, create them
        if (authError.toString().contains('user-not-found')) {
          try {
            userCredential = await FirebaseAuth.instance
                .createUserWithEmailAndPassword(
              email: email,
              password: _passwordController.text.trim(),
            );
          } catch (createError) {
            throw authError;
          }
        } else {
          rethrow;
        }
      }

      // ✅ NOW query Firestore — we're authenticated
      try {
        QuerySnapshot userQuery = await FirebaseFirestore.instance
            .collection('riders')
            .where('email', isEqualTo: email)
            .where('phone', isEqualTo: phoneNumber)
            .limit(1)
            .get();

        if (userQuery.docs.isEmpty) {
          // No matching rider doc — but user might still be valid
          // Check if there's a doc by email only (phone mismatch)
          final emailOnlyQuery = await FirebaseFirestore.instance
              .collection('riders')
              .where('email', isEqualTo: email)
              .limit(1)
              .get();

          if (emailOnlyQuery.docs.isNotEmpty) {
            final userData = emailOnlyQuery.docs.first.data();
            final accountPhone = userData['phone'] as String?;
            if (accountPhone != null && accountPhone != phoneNumber) {
              // Phone mismatch — sign out and block
              await FirebaseAuth.instance.signOut();
              if (mounted) {
                _showErrorModal(
                  'Phone Number Mismatch',
                  'The phone number does not match this account. Please check your credentials.'
                );
              }
              return;
            }
          } else {
            // No rider doc at all — sign out and block
            await FirebaseAuth.instance.signOut();
            if (mounted) {
              _showErrorModal(
                'Account Not Found',
                'No account found with this email and phone number combination. Please check your credentials or register first.'
              );
            }
            return;
          }
        } else {
          // Found matching doc — check if we need to update UID for newly created auth user
          if (userQuery.docs.first.id != userCredential.user!.uid) {
            Map<String, dynamic> userData = userQuery.docs.first.data() as Map<String, dynamic>;
            await FirebaseFirestore.instance
                .collection('riders')
                .doc(userCredential.user!.uid)
                .set(userData, SetOptions(merge: true));
            await FirebaseFirestore.instance
                .collection('riders')
                .doc(userCredential.user!.uid)
                .update({'uid': userCredential.user!.uid});
          }
        }
      } catch (firestoreError) {
        // If Firestore lookup fails, still allow login since auth succeeded
      }

      // Save user session
      await UserService.saveUserSession(userCredential.user!);

      // Check device & send alert if new device detected
      final riderDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(userCredential.user!.uid)
          .get();
      final riderData = riderDoc.data();
      final driverName = riderData != null
          ? '${riderData['firstName'] ?? ''} ${riderData['lastName'] ?? ''}'.trim()
          : 'Driver';
      DeviceSecurityService().checkAndRecordDevice(
        userId: userCredential.user!.uid,
        userEmail: _emailController.text.trim(),
        userName: driverName.isNotEmpty ? driverName : 'Driver',
      );

      // Show success and navigate to homepage
      if (mounted) {
        _showSuccessModal();
      }

    } catch (e) {

      String errorTitle = 'Login Failed';
      String errorMessage = 'An unexpected error occurred during login.';

      if (e.toString().contains('wrong-password') || e.toString().contains('invalid-credential')) {
        errorTitle = 'Invalid Credentials';
        errorMessage = 'The email and password combination is incorrect. Please try again.';
      } else if (e.toString().contains('user-disabled')) {
        errorTitle = 'Account Disabled';
        errorMessage = 'This account has been disabled. Please contact support.';
      } else if (e.toString().contains('too-many-requests')) {
        errorTitle = 'Too Many Attempts';
        errorMessage = 'Too many failed login attempts. Please try again later.';
      } else if (e.toString().contains('network-request-failed')) {
        errorTitle = 'Network Error';
        errorMessage = 'Please check your internet connection and try again.';
      }

      if (mounted) {
        _showErrorModal(errorTitle, errorMessage);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _smsCodeController.dispose();
    _timer?.cancel();
    super.dispose();
  }
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  _RegisterScreenState createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _smsCodeController = TextEditingController();

  bool _isLoading = false;
  bool _isCodeSent = false;
  int _countdown = 0;
  Timer? _timer;
  String _otpMethod = 'sms'; // 'sms' or 'email'
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  File? _profileImage; // Store selected profile image
  final ImagePicker _imagePicker = ImagePicker();

  // Movider credentials removed — now fetched via ApiConfig (XOR-obfuscated)

  // Secure storage for OTP codes (encrypted keychain/keystore)
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  // OTP generation helpers
  String _generateOtp() {
    final random = Random();
    return (100000 + random.nextInt(900000)).toString();
  }

  Future<void> _storeOtpCode(String phoneNumber, String code) async {
    await _secureStorage.write(key: 'verify_code_$phoneNumber', value: code);
    final expiry = DateTime.now().add(Duration(minutes: 5)).millisecondsSinceEpoch;
    await _secureStorage.write(key: 'verify_expiry_$phoneNumber', value: expiry.toString());
  }

  Future<String?> _getStoredOtpCode(String phoneNumber) async {
    final expiryStr = await _secureStorage.read(key: 'verify_expiry_$phoneNumber');
    final expiry = int.tryParse(expiryStr ?? '') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch > expiry) {
      await _clearOtpData(phoneNumber);
      return null;
    }
    return await _secureStorage.read(key: 'verify_code_$phoneNumber');
  }

  Future<void> _clearOtpData(String phoneNumber) async {
    await _secureStorage.delete(key: 'verify_code_$phoneNumber');
    await _secureStorage.delete(key: 'verify_expiry_$phoneNumber');
  }

  @override
  void initState() {
    super.initState();
    _phoneController.addListener(() {
      setState(() {}); // Rebuild to update button state
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Color(0xFF1E40AF)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Create Account',
          style: TextStyle(
            color: Color(0xFF1E40AF),
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Join as a Rider',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E40AF),
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Fill in your details to get started',
                style: TextStyle(fontSize: 16, color: Colors.grey[600]),
              ),
              SizedBox(height: 30),

              // Profile Picture Upload
              Center(
                child: GestureDetector(
                  onTap: _pickProfileImage,
                  child: Stack(
                    children: [
                      Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.grey[200],
                          border: Border.all(
                            color: Color(0xFF1E40AF),
                            width: 3,
                          ),
                          image: _profileImage != null
                              ? DecorationImage(
                                  image: FileImage(_profileImage!),
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: _profileImage == null
                            ? Icon(
                                Icons.person,
                                size: 60,
                                color: Colors.grey[400],
                              )
                            : null,
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Color(0xFF1E40AF),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white,
                              width: 3,
                            ),
                          ),
                          child: Icon(
                            Icons.camera_alt,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SizedBox(height: 10),
              
              Center(
                child: Text(
                  _profileImage == null ? 'Tap to add profile photo' : 'Tap to change photo',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                  ),
                ),
              ),

              SizedBox(height: 30),

              // First Name
              TextFormField(
                controller: _firstNameController,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter your first name';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: 'First Name',
                  hintText: 'Enter your first name',
                  prefixIcon: Icon(Icons.person, color: Color(0xFF1E40AF)),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2),
                  ),
                ),
              ),

              SizedBox(height: 20),

              // Last Name
              TextFormField(
                controller: _lastNameController,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter your last name';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: 'Last Name',
                  hintText: 'Enter your last name',
                  prefixIcon: Icon(
                    Icons.person_outline,
                    color: Color(0xFF1E40AF),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2),
                  ),
                ),
              ),

              SizedBox(height: 20),

              // Phone Number
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter your phone number';
                  }
                  if (value.length != 10) {
                    return 'Please enter a valid 10-digit phone number';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: 'Phone Number',
                  hintText: '9123456789',
                  prefixText: '+63 ',
                  prefixIcon: Icon(Icons.phone, color: Color(0xFF1E40AF)),
                  suffixIcon: Container(
                    margin: EdgeInsets.all(4),
                    child: ElevatedButton(
                      onPressed: _isLoading || _phoneController.text.length != 10 || _countdown > 0
                          ? null
                          : _showOtpMethodChooser,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF1E40AF),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: Text(
                        _countdown > 0 ? '$_countdown s' : 'Get Code',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2),
                  ),
                ),
              ),



              if (_isCodeSent) ...[
                SizedBox(height: 20),
                
                // SMS Code Field
                TextFormField(
                  controller: _smsCodeController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 6,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter the verification code';
                    }
                    if (value.length != 6) {
                      return 'Please enter the complete 6-digit code';
                    }
                    return null;
                  },
                  decoration: InputDecoration(
                    labelText: 'Verification Code',
                    hintText: 'Enter 6-digit code',
                    prefixIcon: Icon(Icons.sms, color: Color(0xFF1E40AF)),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2),
                    ),
                    counterText: '',
                  ),
                ),
              ],

              SizedBox(height: 20),

              // Email
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter your email address';
                  }
                  if (!RegExp(
                    r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$',
                  ).hasMatch(value)) {
                    return 'Please enter a valid email address';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: 'Email Address',
                  hintText: 'your.email@example.com',
                  prefixIcon: Icon(Icons.email, color: Color(0xFF1E40AF)),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2),
                  ),
                ),
              ),

              SizedBox(height: 20),

              // Password
              TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please create a password';
                  }
                  if (value.length < 6) {
                    return 'Password must be at least 6 characters';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: 'Password',
                  hintText: 'Create a password',
                  prefixIcon: Icon(Icons.lock, color: Color(0xFF1E40AF)),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: Color(0xFF64748B),
                    ),
                    onPressed: () {
                      setState(() {
                        _obscurePassword = !_obscurePassword;
                      });
                    },
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2),
                  ),
                ),
              ),

              SizedBox(height: 20),

              // Confirm Password
              TextFormField(
                controller: _confirmPasswordController,
                obscureText: _obscureConfirmPassword,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please confirm your password';
                  }
                  if (value != _passwordController.text) {
                    return 'Passwords do not match';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: 'Confirm Password',
                  hintText: 'Re-enter your password',
                  prefixIcon:
                      Icon(Icons.lock_outline, color: Color(0xFF1E40AF)),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureConfirmPassword
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: Color(0xFF64748B),
                    ),
                    onPressed: () {
                      setState(() {
                        _obscureConfirmPassword = !_obscureConfirmPassword;
                      });
                    },
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        BorderSide(color: Color(0xFF1E40AF), width: 2),
                  ),
                ),
              ),

              SizedBox(height: 30),

              // Register Button
              SizedBox(
                width: double.infinity,
                height: 55,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _registerUser,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Color(0xFF1E40AF),
                    elevation: 8,
                    shadowColor: Color(0xFF1E40AF).withOpacity(0.3),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: _isLoading
                      ? SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Text(
                          _isCodeSent ? 'VERIFY & CREATE ACCOUNT' : 'CREATE ACCOUNT',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),

              SizedBox(height: 20),

              Center(
                child: TextButton(
                  onPressed: () {
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(builder: (context) => LoginScreen()),
                    );
                  },
                  child: Text(
                    'Already have an account? Sign In',
                    style: TextStyle(color: Color(0xFF1E40AF), fontSize: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _registerUser() async {
    if (_formKey.currentState!.validate()) {
      // Check if phone verification is required
      if (!_isCodeSent) {
        _showErrorModal(
          'Phone Verification Required',
          'Please verify your phone number by requesting and entering the SMS verification code first.'
        );
        return;
      }

      if (_smsCodeController.text.length != 6) {
        _showErrorModal(
          'Invalid Verification Code',
          'Please enter the complete 6-digit verification code sent to your phone.'
        );
        return;
      }

      setState(() {
        _isLoading = true;
      });

      try {
        // Ensure Firebase is initialized
        if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp(
            options: FirebaseOptions(
              apiKey: ApiConfig.FIREBASE_API_KEY,
              appId: ApiConfig.FIREBASE_APP_ID_WEB,
              messagingSenderId: ApiConfig.FIREBASE_MESSAGING_SENDER_ID,
              projectId: ApiConfig.FIREBASE_PROJECT_ID,
              authDomain: ApiConfig.FIREBASE_AUTH_DOMAIN,
              storageBucket: ApiConfig.FIREBASE_STORAGE_BUCKET,
            ),
          );
        }
        
        // Verify SMS code with Movider
        bool isValidCode = await _verifySmsCodeWithMovider(_smsCodeController.text.trim());
        
        if (!isValidCode) {
          if (mounted) {
            _showErrorModal(
              'Invalid Verification Code',
              'The SMS verification code you entered is incorrect. Please check the code and try again.'
            );
          }
          return;
        }
        
        // ✅ Create/Sign-in Firebase Auth FIRST (before Firestore queries)
        final String emailToCheck = _emailController.text.trim();
        UserCredential? userCredential;
        
        try {
          userCredential = await FirebaseAuth.instance
              .createUserWithEmailAndPassword(
                email: emailToCheck,
                password: _passwordController.text.trim(),
              );

        } catch (authError) {
          if (authError.toString().contains('email-already-in-use')) {
            // Email exists in Firebase Auth — try signing in
            try {
              userCredential = await FirebaseAuth.instance
                  .signInWithEmailAndPassword(
                    email: emailToCheck,
                    password: _passwordController.text.trim(),
                  );
            } catch (signInError) {
              if (mounted) {
                _showErrorModal(
                  'Authentication Failed',
                  'This email is already registered. Please use the correct password for your existing account.'
                );
              }
              return;
            }
          } else {
            rethrow;
          }
        }

        // ✅ NOW check Firestore for duplicates — we're authenticated
        try {
          // Check if email already exists in riders collection
          final emailQuery = await FirebaseFirestore.instance
              .collection('riders')
              .where('email', isEqualTo: emailToCheck)
              .get();
              
          if (emailQuery.docs.isNotEmpty) {
            await FirebaseAuth.instance.signOut();
            if (mounted) {
              _showErrorModal(
                'Email Already Exists',
                'This email address is already registered with XICAR. If you believe this is an error, please email Contact@xicarapp.com'
              );
            }
            return;
          }
          
          // Check if phone number already exists in riders collection
          final phoneQuery = await FirebaseFirestore.instance
              .collection('riders')
              .where('phone', isEqualTo: '+63${_phoneController.text.trim()}')
              .get();
              
          if (phoneQuery.docs.isNotEmpty) {
            await FirebaseAuth.instance.signOut();
            if (mounted) {
              _showErrorModal(
                'Phone Number Already Registered',
                'This phone number is already registered with XICAR. Please use a different phone number or try logging in instead.'
              );
            }
            return;
          }
        } catch (firestoreError) {
          // Continue with registration — Firebase Auth already succeeded
        }
        
        // Store phone number in user profile (since we're not linking phone credential anymore)
        await userCredential.user!.updateDisplayName('${_firstNameController.text.trim()} ${_lastNameController.text.trim()}');

        // Upload profile image if selected
        String? profileImageUrl;
        if (_profileImage != null) {
          try {
            final storageRef = FirebaseStorage.instance
                .ref()
                .child('rider_profiles')
                .child('${userCredential.user!.uid}.jpg');
            
            await storageRef.putFile(_profileImage!);
            profileImageUrl = await storageRef.getDownloadURL();
          } catch (uploadError) {
            // Continue registration even if image upload fails
          }
        }

        // Save user data to Firestore riders collection
        await FirebaseFirestore.instance
            .collection('riders')
            .doc(userCredential.user!.uid)
            .set({
          'firstName': _firstNameController.text.trim(),
          'lastName': _lastNameController.text.trim(),
          'phone': '+63${_phoneController.text.trim()}',
          'email': _emailController.text.trim(),
          'profileImage': profileImageUrl ?? '', // Add profile image URL
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'status': 'pending', // pending, approved, rejected
          'profileComplete': false,
          'rating': 0.0,
          'totalReviews': 0,
          'reviews': [], // Array of review objects
          'uid': userCredential.user!.uid,
          'isOnline': false, // Default offline
          'lastSeen': FieldValue.serverTimestamp(),
        });
        
        
        // Save user session
        await UserService.saveUserSession(userCredential.user!);

        // Record first device (no alert on signup)
        DeviceSecurityService().checkAndRecordDevice(
          userId: userCredential.user!.uid,
          userEmail: _emailController.text.trim(),
          userName: '${_firstNameController.text.trim()} ${_lastNameController.text.trim()}',
          isSignup: true,
        );
        
        // Show success modal and navigate to homepage
        if (mounted) {
          _showSuccessModal();
        }
              
      } catch (e) {
        // Show error message
        if (mounted) {
          _showErrorModal(
            'Registration Error',
            'An unexpected error occurred. Please try again later.'
          );
        }
      } finally {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    }
  }

  // Show professional error modal
  void _showErrorModal(String title, String message) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black54,
      transitionDuration: Duration(milliseconds: 300),
      pageBuilder: (context, animation1, animation2) {
        return Container();
      },
      transitionBuilder: (context, animation1, animation2, child) {
        return Transform.scale(
          scale: animation1.value,
          child: Opacity(
            opacity: animation1.value,
            child: AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Error icon
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.red.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.error_outline,
                      color: Colors.red,
                      size: 50,
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.red[700],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 15),
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 25),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).pop(); // Close modal
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        padding: EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        'OK',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // Show success modal and navigate to homepage
  void _showSuccessModal() {
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: '',
      barrierColor: Colors.transparent,
      transitionDuration: Duration(milliseconds: 500),
      pageBuilder: (context, animation1, animation2) {
        return Container();
      },
      transitionBuilder: (context, animation1, animation2, child) {
        // Fade in animation
        return FadeTransition(
          opacity: animation1,
          child: Container(
            width: double.infinity,
            height: double.infinity,
            color: Colors.white,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Success image with fade in
                  Image.asset(
                    'images/registered.png',
                    width: 200,
                    height: 200,
                    fit: BoxFit.contain,
                  ),
                  SizedBox(height: 30),
                  // Success text
                  Text(
                    'Registration Complete!',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E40AF),
                    ),
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Welcome to XICAR',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    // Auto dismiss with fade out and navigate to home
    Future.delayed(Duration(milliseconds: 2000), () {
      if (mounted && Navigator.canPop(context)) {
        Navigator.of(context).pop(); // This will trigger fade out animation
        // Navigate to home after fade out completes
        Future.delayed(Duration(milliseconds: 300), () {
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (context) => HomePage()),
            );
          }
        });
      }
    });
  }

  // ==================== 2-WAY OTP VERIFICATION ====================

  void _showOtpMethodChooser() {
    if (_phoneController.text.length != 10) {
      _showErrorModal(
        'Invalid Phone Number',
        'Please enter a valid 10-digit phone number (without the +63 prefix).',
      );
      return;
    }

    final phone = '+63${_phoneController.text.trim()}';
    final email = _emailController.text.trim();
    final maskedPhone = '+63${_phoneController.text.trim().substring(0, 3)}****${_phoneController.text.trim().substring(7)}';
    final maskedEmail = email.isNotEmpty ? EmailOtpService.maskEmail(email) : '';

    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                SizedBox(height: 20),
                Text(
                  'Choose Verification Method',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87),
                ),
                SizedBox(height: 8),
                Text(
                  'How would you like to receive your verification code?',
                  style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 24),
                _buildOtpMethodTile(
                  icon: Icons.sms_outlined,
                  iconColor: Colors.green[600]!,
                  title: 'SMS',
                  subtitle: 'Send code to $maskedPhone',
                  enabled: true,
                  onTap: () {
                    Navigator.pop(context);
                    _sendVerificationCode('sms');
                  },
                ),
                SizedBox(height: 12),
                _buildOtpMethodTile(
                  icon: Icons.email_outlined,
                  iconColor: Colors.blue[600]!,
                  title: 'Email',
                  subtitle: email.isNotEmpty
                      ? 'Send code to $maskedEmail'
                      : 'No email address provided',
                  enabled: email.isNotEmpty,
                  onTap: () {
                    if (email.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Please enter your email address first.'), backgroundColor: Colors.orange),
                      );
                      return;
                    }
                    Navigator.pop(context);
                    _sendVerificationCode('email');
                  },
                ),
                SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildOtpMethodTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: enabled ? onTap : () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Please enter your email address first.'), backgroundColor: Colors.orange),
        );
      },
      child: Container(
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: enabled ? Colors.grey[300]! : Colors.grey[200]!),
          borderRadius: BorderRadius.circular(12),
          color: enabled ? Colors.white : Colors.grey[50],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: (enabled ? iconColor : Colors.grey[400]!).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: enabled ? iconColor : Colors.grey[400], size: 24),
            ),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: enabled ? Colors.black87 : Colors.grey[400])),
                  SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 13, color: enabled ? Colors.grey[600] : Colors.grey[400])),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: enabled ? Colors.grey[400] : Colors.grey[300]),
          ],
        ),
      ),
    );
  }

  Future<void> _sendVerificationCode(String method) async {
    setState(() {
      _isLoading = true;
      _otpMethod = method;
    });

    try {
      final phoneNumber = '+63${_phoneController.text.trim()}';
      final formattedPhone = '63${_phoneController.text.trim()}';
      final email = _emailController.text.trim();

      // Demo account bypass for App Store / Play Store review
      const demoPhones2 = ['+639171234567', '+639390870362'];
      const demoEmail2 = 'xicarapp@gmail.com';
      if (demoPhones2.contains(phoneNumber) || (method == 'email' && email == demoEmail2)) {
        await _storeOtpCode(phoneNumber, '123456');
        setState(() {
          _isCodeSent = true;
          _isLoading = false;
          _countdown = 120;
        });
        _startCountdown();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Verification code sent to $phoneNumber'), backgroundColor: Colors.green),
        );
        return;
      }

      if (method == 'email') {
        final success = await EmailOtpService.sendCode(email: email);
        if (success) {
          setState(() {
            _isCodeSent = true;
            _isLoading = false;
            _countdown = 120;
          });
          _startCountdown();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Verification code sent to ${EmailOtpService.maskEmail(email)}'),
              backgroundColor: Colors.green,
            ),
          );
        } else {
          throw Exception('Email backend returned failure');
        }
      } else {
        final otpCode = _generateOtp();
        final otpApiKey = ApiConfig.getOtpApiKey();
        print('[DEBUG AUTH OTP-2] url=${ApiConfig.OTP_BACKEND_URL}/api/otp/send, apiKey=${otpApiKey.isEmpty ? "EMPTY" : "${otpApiKey.substring(0, 8)}..."}');
        final response = await http.post(
          Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/otp/send'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': otpApiKey,
          },
          body: jsonEncode({
            'phoneNumber': formattedPhone,
            'from': 'XICAR',
            'message': 'Your XICAR verification code is: $otpCode. Valid for 5 minutes.',
          }),
        );

        if (response.statusCode == 200 || response.statusCode == 201) {
          // Use the OTP code from backend response (backend generates its own OTP)
          final responseData = jsonDecode(response.body);
          final actualOtp = responseData['debug_code']?.toString() ?? otpCode;
          await _storeOtpCode(phoneNumber, actualOtp);
          setState(() {
            _isCodeSent = true;
            _isLoading = false;
            _countdown = 120;
          });
          _startCountdown();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Verification code sent to $phoneNumber'), backgroundColor: Colors.green),
          );
        } else {
          throw Exception('Failed to send verification code: ${response.body}');
        }
      }
    } catch (e) {
      setState(() { _isLoading = false; });
      if (mounted) {
        _showErrorModal(
          'Verification Failed',
          method == 'email'
              ? 'Unable to send verification code to your email. Please try again.'
              : 'Unable to send verification code. Please check your phone number and try again.',
        );
      }
    }
  }

  // Verify OTP Code (SMS: backend Movider Verify, Email: backend verify)
  Future<bool> _verifySmsCodeWithMovider(String code) async {
    final phoneNumber = '+63${_phoneController.text.trim()}';
    final formattedPhone = '63${_phoneController.text.trim()}';
    final email = _emailController.text.trim();

    // Demo account bypass
    const demoPhones = ['+639171234567', '+639390870362'];
    if ((demoPhones.contains(phoneNumber) || email == 'xicarapp@gmail.com') && code == '123456') {
      return true;
    }

    try {
      if (_otpMethod == 'email' && email.isNotEmpty) {
        return await EmailOtpService.verifyCode(email: email, code: code);
      }

      // SMS: verify via backend (Movider Verify owns the code).
      final otpApiKey = ApiConfig.getOtpApiKey();
      final response = await http.post(
        Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/otp/verify'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': otpApiKey,
        },
        body: jsonEncode({
          'phoneNumber': formattedPhone,
          'code': code,
        }),
      );
      if (response.statusCode != 200) return false;
      final data = jsonDecode(response.body);
      return data['verified'] == true;
    } catch (e) {
      return false;
    }
  }

  // Start countdown timer
  void _startCountdown() {
    _timer = Timer.periodic(Duration(seconds: 1), (timer) {
      if (_countdown > 0) {
        setState(() {
          _countdown--;
        });
      } else {
        timer.cancel();
      }
    });
  }

  // Pick profile image from gallery or camera
  Future<void> _pickProfileImage() async {
    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: Icon(Icons.photo_library, color: Color(0xFF1E40AF)),
                title: Text('Choose from Gallery'),
                onTap: () async {
                  Navigator.pop(context);
                  try {
                    final XFile? image = await _imagePicker.pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 800,
                      maxHeight: 800,
                      imageQuality: 85,
                    );
                    if (image != null && mounted) {
                      setState(() {
                        _profileImage = File(image.path);
                      });
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Unable to access photo library. Please check permissions.'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                },
              ),
              ListTile(
                leading: Icon(Icons.camera_alt, color: Color(0xFF1E40AF)),
                title: Text('Take a Photo'),
                onTap: () async {
                  Navigator.pop(context);
                  try {
                    final XFile? image = await _imagePicker.pickImage(
                      source: ImageSource.camera,
                      maxWidth: 800,
                      maxHeight: 800,
                      imageQuality: 85,
                    );
                    if (image != null && mounted) {
                      setState(() {
                        _profileImage = File(image.path);
                      });
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Unable to access camera. Please check permissions.'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                },
              ),
              if (_profileImage != null)
                ListTile(
                  leading: Icon(Icons.delete, color: Colors.red),
                  title: Text('Remove Photo'),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() {
                      _profileImage = null;
                    });
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _smsCodeController.dispose();
    super.dispose();
  }
}
