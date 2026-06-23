import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:lottie/lottie.dart';
import '../services/auth_service.dart';
import '../services/movider_service.dart';
import '../services/email_otp_service.dart';
import '../services/theme_service.dart';

// ELLIECODE — compare phone numbers by their last 10 digits so different stored
// formats (+639xxxxxxxxx vs 09xxxxxxxxx vs 9xxxxxxxxx) don't wrongly fail the
// match and sign a legitimate user out at login.
bool _phoneNumbersMatchEC(String? a, String? b) {
  String norm(String? s) {
    final d = (s ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }
  final na = norm(a);
  final nb = norm(b);
  return na.isNotEmpty && na == nb;
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final AuthService _authService = AuthService();
  
  // Form controllers
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _fullNameController = TextEditingController();
  final _phoneController = TextEditingController();
  
  // Form keys
  final _loginFormKey = GlobalKey<FormState>();
  final _signupFormKey = GlobalKey<FormState>();
  
  // State variables
  bool _isLoading = false;
  bool _showSignupAnimation = false;
  int _signupMessageIndex = 0;
  Timer? _signupMessageTimer;
  
  static const _signupMessages = [
    'Verifying your code...',
    'Creating your account...',
    'Getting vouchers ready...',
    'Setting up your profile...',
    'Almost there!',
  ];
  
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _codeSent = false; // Whether verification code has been sent
  int _cooldownSeconds = 0; // Cooldown timer for Get Code button
  Timer? _cooldownTimer; // Timer for cooldown countdown
  final List<TextEditingController> _codeControllers = List.generate(6, (_) => TextEditingController()); // 6 controllers for 6-digit code
  final List<FocusNode> _codeFocusNodes = List.generate(6, (_) => FocusNode()); // Focus nodes for code inputs
  String _otpMethod = 'sms'; // 'sms' or 'email' — which OTP method was chosen
  bool _isDemoMode = false; // Flag to indicate demo mode for Google Play review

  // Demo credentials for Google Play Console review
  // DO NOT include actual password here - it's stored securely in Firebase
  static const String _demoEmail = 'demo123@gmail.com';
  static const String _demoPhone = '9423320683'; // Without country code
  static const String _demoOtpCode = '123456'; // Fixed OTP code for demo

  // Check if current credentials match demo account
  bool _isDemoCredentials() {
    final email = _emailController.text.trim().toLowerCase();
    final phone = _phoneController.text.trim();
    return email == _demoEmail.toLowerCase() || phone == _demoPhone;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _fullNameController.dispose();
    _phoneController.dispose();
    _cooldownTimer?.cancel();
    _signupMessageTimer?.cancel();
    for (var controller in _codeControllers) {
      controller.dispose();
    }
    for (var node in _codeFocusNodes) {
      node.dispose();
    }
    super.dispose();
  }



  void _showErrorSnackBar(String message) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) => Container(),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: Curves.elasticOut),
          ),
          child: FadeTransition(
            opacity: animation,
            child: AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              backgroundColor: Colors.white,
              elevation: 8,
              shadowColor: Colors.black26,
              title: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: Colors.red[600],
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Error',
                    style: TextStyle(
                      color: Colors.red[600],
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                ],
              ),
              content: Text(
                message,
                style: const TextStyle(
                  fontSize: 16,
                  color: Colors.black87,
                  height: 1.4,
                ),
              ),
              actions: [
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red[600],
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                    ),
                    child: const Text(
                      'OK',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              actionsPadding: EdgeInsets.zero,
            ),
          ),
        );
      },
    );
  }

  void _showSuccessSnackBar(String message) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) => Container(),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: Curves.elasticOut),
          ),
          child: FadeTransition(
            opacity: animation,
            child: AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              backgroundColor: Colors.white,
              elevation: 8,
              shadowColor: Colors.black26,
              title: Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    color: Colors.green[600],
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Success',
                    style: TextStyle(
                      color: Colors.green[600],
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                ],
              ),
              content: Text(
                message,
                style: const TextStyle(
                  fontSize: 16,
                  color: Colors.black87,
                  height: 1.4,
                ),
              ),
              actions: [
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green[600],
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                    ),
                    child: const Text(
                      'OK',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              actionsPadding: EdgeInsets.zero,
            ),
          ),
        );
      },
    );
  }

  // Show login success dialog and wait for user to press OK
  Future<void> _showLoginSuccessDialog() async {
    await showGeneralDialog(
      context: context,
      barrierDismissible: false, // User must press OK
      barrierLabel: '',
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) => Container(),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: Curves.elasticOut),
          ),
          child: FadeTransition(
            opacity: animation,
            child: AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              backgroundColor: Colors.white,
              elevation: 8,
              shadowColor: Colors.black26,
              title: Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    color: Colors.green[600],
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Success',
                    style: TextStyle(
                      color: Colors.green[600],
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                ],
              ),
              content: const Text(
                'Login successful!',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.black87,
                  height: 1.4,
                ),
              ),
              actions: [
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green[600],
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                    ),
                    child: const Text(
                      'OK',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              actionsPadding: EdgeInsets.zero,
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleLogin() async {
    if (!_loginFormKey.currentState!.validate()) return;

    // Check if verification code has been sent
    if (!_codeSent) {
      _showErrorSnackBar('Please get verification code first');
      return;
    }

    // Get the 6-digit code from the input box
    String smsCode = _codeControllers[0].text.trim();

    if (smsCode.length != 6) {
      _showErrorSnackBar('Please enter the complete 6-digit verification code');
      return;
    }

    setState(() {
      _isLoading = true;
    });

    final phoneNumber = '+63${_phoneController.text.trim()}';

    // Verify code with the chosen OTP method
    bool isVerified = false;
    
    // Demo mode - verify with fixed OTP code (for Google Play review)
    if (_isDemoMode && _isDemoCredentials()) {
      isVerified = (smsCode == _demoOtpCode);
      if (!isVerified) {
        setState(() {
          _isLoading = false;
        });
        _showErrorSnackBar('Invalid verification code');
        return;
      }
    } else if (_otpMethod == 'email') {
      final emailOtpService = EmailOtpService();
      isVerified = await emailOtpService.verifyCode(_emailController.text.trim(), smsCode);
    } else {
      final moviderService = MoviderService();
      isVerified = await moviderService.verifyCode(phoneNumber, smsCode);
    }

    if (isVerified) {
      final email = _emailController.text.trim();
      
      // Sign in with email/password FIRST (need auth to read Firestore)
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('just_logged_in', true);
      
      final result = await _authService.signInWithEmailPassword(
        email: email,
        password: _passwordController.text,
      );

      if (result != null) {
        // Login failed
        await prefs.setBool('just_logged_in', false);
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
        _showErrorSnackBar(result);
        return;
      }
      
      // Now authenticated — verify phone number matches the account
      try {
        final userQuery = await FirebaseFirestore.instance
            .collection('users')
            .where('email', isEqualTo: email)
            .limit(1)
            .get();
        
        if (userQuery.docs.isNotEmpty) {
          final userData = userQuery.docs.first.data();
          final accountPhoneNumber = userData['phoneNumber'] as String?;
          
          // SECURITY CHECK: Verify the phone number matches the account
          // ELLIECODE — match by normalized digits, not exact string, so a
          // different stored format doesn't sign out a legitimate user.
          if (accountPhoneNumber != null &&
              !_phoneNumbersMatchEC(accountPhoneNumber, phoneNumber)) {
            // Phone mismatch — sign out and block
            await FirebaseAuth.instance.signOut();
            await prefs.setBool('just_logged_in', false);
            if (mounted) {
              setState(() {
                _isLoading = false;
              });
            }
            _showErrorSnackBar('Phone number does not match this account');
            return;
          }
        }
      } catch (e) {
        // If Firestore lookup fails, still allow login (phone check is secondary)
      }
      
      // Success - login complete - navigate to home screen
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
      }
    } else {
      setState(() {
        _isLoading = false;
      });
      _showErrorSnackBar('Invalid verification code. Please try again.');
    }
  }

  // Forgot Password functionality
  Future<void> _showForgotPasswordDialog() async {
    final emailController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool isLoading = false;

    return showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Icon(Icons.lock_reset, color: Colors.blue[600], size: 28),
              SizedBox(width: 12),
              Text(
                'Reset Password',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            ],
          ),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Enter your email address and we\'ll send you a link to reset your password.',
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontSize: 14,
                  ),
                ),
                SizedBox(height: 20),
                TextFormField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  enabled: !isLoading,
                  decoration: InputDecoration(
                    labelText: 'Email Address',
                    hintText: 'example@email.com',
                    prefixIcon: Icon(Icons.email_outlined, color: Colors.blue[600]),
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
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter your email';
                    }
                    if (!value.contains('@') || !value.contains('.')) {
                      return 'Please enter a valid email';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isLoading ? null : () => Navigator.pop(context),
              child: Text(
                'Cancel',
                style: TextStyle(color: Colors.grey[600]),
              ),
            ),
            ElevatedButton(
              onPressed: isLoading ? null : () async {
                if (formKey.currentState!.validate()) {
                  setState(() => isLoading = true);
                  
                  try {
                    await _authService.sendPasswordResetEmail(emailController.text.trim());
                    
                    if (!mounted) return;
                    Navigator.pop(context);
                    
                    // Show simple success message
                    _showSuccessSnackBar(
                      'Password reset link sent! Please check your email and spam folder.'
                    );
                  } catch (e) {
                    setState(() => isLoading = false);
                    
                    String errorMessage = 'Failed to send reset email';
                    
                    if (e.toString().contains('user-not-found')) {
                      errorMessage = 'No account found with this email';
                    } else if (e.toString().contains('invalid-email')) {
                      errorMessage = 'Invalid email address';
                    } else if (e.toString().contains('too-many-requests')) {
                      errorMessage = 'Too many requests. Please try again later';
                    }
                    
                    _showErrorSnackBar(errorMessage);
                  }
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue[600],
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              child: isLoading
                  ? SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : Text(
                      'Send Reset Link',
                      style: TextStyle(color: Colors.white),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // Show Terms of Service Modal
  void _showTermsOfService() {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
            maxWidth: 600,
          ),
          child: Column(
            children: [
              // Header
              Container(
                padding: EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.blue[600],
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(20),
                    topRight: Radius.circular(20),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.description, color: Colors.white, size: 28),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Terms of Service',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              
              // Content
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Effective Date: ${DateTime.now().year}',
                        style: TextStyle(
                          color: Colors.grey[600],
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      SizedBox(height: 20),
                      
                      _buildSection(
                        '1. Agreement to Terms',
                        'By accessing and using Xicar ("the Service"), you agree to be bound by these Terms of Service. If you do not agree to these terms, please do not use our services.',
                      ),
                      
                      _buildSection(
                        '2. Service Description',
                        'Xicar is a ride-hailing platform that connects passengers with independent drivers. We provide the technology platform to facilitate these connections but do not provide transportation services directly.',
                      ),
                      
                      _buildSection(
                        '3. Account Registration',
                        'You agree to:\n• Provide accurate and complete registration information\n• Maintain the security of your account credentials\n• Notify us immediately of any unauthorized access\n• Accept responsibility for all activities under your account',
                      ),
                      
                      _buildSection(
                        '4. Payment Terms',
                        'All fares are calculated based on distance, time, and demand. Payment must be made through the app using approved payment methods. You are responsible for all charges incurred through your account, including applicable taxes and fees.',
                      ),
                      
                      _buildSection(
                        '5. Cancellation Policy',
                        'Cancellations made after driver acceptance may be subject to cancellation fees. The current cancellation fee is ₱40, which helps compensate drivers for their time and fuel.',
                      ),
                      
                      _buildSection(
                        '6. User Conduct',
                        'You agree to:\n• Treat drivers with respect and courtesy\n• Not engage in illegal or harmful activities\n• Not misuse or damage driver property\n• Comply with all local laws and regulations\n• Not discriminate against drivers based on any protected characteristics',
                      ),
                      
                      _buildSection(
                        '7. Safety',
                        'Your safety is our priority. We conduct background checks on drivers and provide real-time tracking. However, you acknowledge that using our service involves inherent risks, and you use it at your own discretion.',
                      ),
                      
                      _buildSection(
                        '8. Limitation of Liability',
                        'Xicar is a technology platform and is not liable for:\n• Actions or omissions of drivers\n• Property damage or personal injury during rides\n• Service interruptions or technical issues\n• Loss of data or personal information due to circumstances beyond our control',
                      ),
                      
                      _buildSection(
                        '9. Intellectual Property',
                        'All content, features, and functionality of the Xicar app are owned by Xicar and are protected by international copyright, trademark, and other intellectual property laws.',
                      ),
                      
                      _buildSection(
                        '10. Privacy',
                        'Your use of Xicar is also governed by our Privacy Policy. We collect, use, and protect your data as described in that policy.',
                      ),
                      
                      _buildSection(
                        '11. Modifications',
                        'We reserve the right to modify these terms at any time. Continued use of the service after changes constitutes acceptance of the modified terms. We will notify users of significant changes.',
                      ),
                      
                      _buildSection(
                        '12. Termination',
                        'We may terminate or suspend your account immediately, without prior notice, for conduct that violates these terms or is harmful to other users, us, or third parties.',
                      ),
                      
                      _buildSection(
                        '13. Dispute Resolution',
                        'Any disputes arising from these terms or use of our service shall be resolved through arbitration in accordance with the laws of the Philippines.',
                      ),
                      
                      _buildSection(
                        '14. Contact Information',
                        'If you have questions about these Terms of Service, please contact us at:\n\nEmail: support@xicar.com\nPhone: +63 XXX XXX XXXX',
                      ),
                      
                      SizedBox(height: 20),
                      Text(
                        'By using Xicar, you acknowledge that you have read, understood, and agree to be bound by these Terms of Service.',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.blue[800],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              
              // Footer
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Colors.grey[300]!),
                  ),
                ),
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue[600],
                    minimumSize: Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'I Understand',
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
  }

  // Show Privacy Policy Modal
  void _showPrivacyPolicy() {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
            maxWidth: 600,
          ),
          child: Column(
            children: [
              // Header
              Container(
                padding: EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.blue[600],
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(20),
                    topRight: Radius.circular(20),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.privacy_tip, color: Colors.white, size: 28),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Privacy Policy',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              
              // Content
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last Updated: ${DateTime.now().year}',
                        style: TextStyle(
                          color: Colors.grey[600],
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      SizedBox(height: 20),
                      
                      Text(
                        'At Xicar, we take your privacy seriously. This Privacy Policy explains how we collect, use, disclose, and safeguard your information when you use our mobile application.',
                        style: TextStyle(fontSize: 15),
                      ),
                      SizedBox(height: 20),
                      
                      _buildSection(
                        '1. Information We Collect',
                        'Personal Information:\n• Name, email address, and phone number\n• Profile photo (optional)\n• Payment information (processed securely through third-party providers)\n• Government-issued ID for verification purposes\n\nLocation Data:\n• Real-time location during active rides\n• Pickup and destination addresses\n• Route information\n\nUsage Data:\n• App usage patterns and preferences\n• Device information (model, OS version)\n• Ride history and transaction records\n• Communication with drivers',
                      ),
                      
                      _buildSection(
                        '2. How We Use Your Information',
                        'We use your information to:\n• Connect you with drivers and facilitate rides\n• Process payments and send receipts\n• Provide customer support\n• Send important service updates and notifications\n• Improve our services and user experience\n• Ensure safety and prevent fraud\n• Comply with legal obligations\n• Enable features like ride sharing and tracking',
                      ),
                      
                      _buildSection(
                        '3. Information Sharing',
                        'We share your information only in the following circumstances:\n\nWith Drivers: Your name, pickup location, and destination are shared with drivers to facilitate your ride. Your phone number is shared to enable communication.\n\nWith Payment Processors: Payment information is shared with our payment partners (Xendit, GCash, PayMaya) to process transactions securely.\n\nFor Legal Compliance: We may disclose information when required by law or to protect our rights and safety.\n\nWith Your Consent: We may share information in other circumstances with your explicit consent.',
                      ),
                      
                      _buildSection(
                        '4. Location Data',
                        'We collect location data to:\n• Show your current location on the map\n• Calculate accurate fares\n• Provide turn-by-turn navigation to drivers\n• Enable real-time ride tracking for safety\n• Improve route recommendations\n\nYou can disable location services in your device settings, but this will prevent you from using our services.',
                      ),
                      
                      _buildSection(
                        '5. Data Security',
                        'We implement industry-standard security measures to protect your information:\n• Encrypted data transmission (SSL/TLS)\n• Secure cloud storage with Firebase\n• Regular security audits\n• Limited employee access to personal data\n• Two-factor authentication options\n\nHowever, no method of transmission over the internet is 100% secure, and we cannot guarantee absolute security.',
                      ),
                      
                      _buildSection(
                        '6. Data Retention',
                        'We retain your personal information for as long as necessary to:\n• Provide our services\n• Comply with legal obligations\n• Resolve disputes\n• Enforce our agreements\n\nRide history is retained for 3 years for accounting and safety purposes. You may request deletion of your account data at any time.',
                      ),
                      
                      _buildSection(
                        '7. Your Rights',
                        'You have the right to:\n• Access your personal information\n• Correct inaccurate data\n• Request deletion of your data\n• Opt-out of marketing communications\n• Export your data in a portable format\n• Withdraw consent for data processing\n\nTo exercise these rights, contact us at privacy@xicar.com',
                      ),
                      
                      _buildSection(
                        '8. Children\'s Privacy',
                        'Our service is not intended for children under 18. We do not knowingly collect personal information from children. If we discover that a child has provided us with personal information, we will delete it immediately.',
                      ),
                      
                      _buildSection(
                        '9. Third-Party Services',
                        'Our app uses third-party services that may collect information:\n• Google Maps for mapping and navigation\n• Firebase for authentication and data storage\n• Payment processors (Xendit, GCash, PayMaya)\n• Analytics providers\n\nThese services have their own privacy policies, and we encourage you to review them.',
                      ),
                      
                      _buildSection(
                        '10. Cookies and Tracking',
                        'We use cookies and similar technologies to:\n• Remember your preferences\n• Analyze app usage patterns\n• Improve performance\n• Personalize your experience\n\nYou can control cookie preferences in your device settings.',
                      ),
                      
                      _buildSection(
                        '11. International Data Transfers',
                        'Your information may be transferred to and stored on servers located outside your country of residence. We ensure appropriate safeguards are in place to protect your data in compliance with applicable laws.',
                      ),
                      
                      _buildSection(
                        '12. Changes to This Policy',
                        'We may update this Privacy Policy from time to time. We will notify you of any material changes by:\n• Email notification\n• In-app notification\n• Posting the updated policy in the app\n\nContinued use of our services after changes indicates acceptance of the updated policy.',
                      ),
                      
                      _buildSection(
                        '13. Contact Us',
                        'If you have questions or concerns about this Privacy Policy or our data practices, please contact us:\n\nEmail: privacy@xicar.com\nSupport: support@xicar.com\nPhone: +63 XXX XXX XXXX\n\nData Protection Officer: dpo@xicar.com',
                      ),
                      
                      SizedBox(height: 20),
                      Container(
                        padding: EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.blue[50],
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.shield, color: Colors.blue[600]),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Your privacy and security are our top priorities. We are committed to protecting your personal information and being transparent about our data practices.',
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
              ),
              
              // Footer
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Colors.grey[300]!),
                  ),
                ),
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue[600],
                    minimumSize: Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'I Understand',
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
  }

  // Helper to build section in modals
  Widget _buildSection(String title, String content) {
    return Padding(
      padding: EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.blue[900],
            ),
          ),
          SizedBox(height: 8),
          Text(
            content,
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey[800],
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  /// Show OTP method chooser bottom sheet
  void _showOtpMethodChooser() {
    // Check if cooldown is active
    if (_cooldownSeconds > 0) {
      _showErrorSnackBar('Please wait $_cooldownSeconds seconds before requesting another code');
      return;
    }

    final hasPhone = _phoneController.text.trim().isNotEmpty;
    final hasEmail = _emailController.text.trim().isNotEmpty;

    if (!hasPhone && !hasEmail) {
      _showErrorSnackBar('Please enter your phone number or email first');
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40, height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Choose Verification Method',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black87),
                ),
                const SizedBox(height: 8),
                Text(
                  'How would you like to receive your verification code?',
                  style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                ),
                const SizedBox(height: 24),

                // SMS option
                _buildOtpMethodTile(
                  icon: Icons.sms_outlined,
                  iconColor: Colors.green[600]!,
                  title: 'SMS',
                  subtitle: hasPhone
                      ? 'Send code to +63${_phoneController.text.trim()}'
                      : 'No phone number entered',
                  enabled: hasPhone,
                  onTap: () {
                    Navigator.pop(ctx);
                    _sendVerificationCode('sms');
                  },
                ),
                const SizedBox(height: 12),

                // Email option
                _buildOtpMethodTile(
                  icon: Icons.email_outlined,
                  iconColor: Colors.blue[600]!,
                  title: 'Email',
                  subtitle: hasEmail
                      ? 'Send code to ${_emailController.text.trim()}'
                      : 'No email entered',
                  enabled: hasEmail,
                  onTap: () {
                    Navigator.pop(ctx);
                    _sendVerificationCode('email');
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

  Widget _buildOtpMethodTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Material(
      color: enabled ? Colors.white : Colors.grey[50],
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: enabled ? onTap : () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(title == 'SMS'
                  ? 'Please enter your phone number first.'
                  : 'Please enter your email first.'),
              backgroundColor: Colors.orange[700],
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: enabled ? Colors.grey[300]! : Colors.grey[200]!),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 48, height: 48,
                decoration: BoxDecoration(
                  color: enabled ? iconColor.withOpacity(0.1) : Colors.grey[100],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: enabled ? iconColor : Colors.grey[400], size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: enabled ? Colors.black87 : Colors.grey[400])),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 13, color: enabled ? Colors.grey[600] : Colors.grey[400])),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: enabled ? Colors.grey[400] : Colors.grey[200]),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendVerificationCode(String method) async {
    setState(() {
      _isLoading = true;
      _otpMethod = method;
    });

    // Check for demo credentials - bypass OTP for Google Play review
    if (_isDemoCredentials()) {
      setState(() {
        _isDemoMode = true;
        _isLoading = false;
        _codeSent = true;
        _cooldownSeconds = 120;
        // Auto-fill the demo OTP code
        _codeControllers[0].text = _demoOtpCode;
      });
      
      _cooldownTimer?.cancel();
      _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_cooldownSeconds > 0) {
          setState(() => _cooldownSeconds--);
        } else {
          timer.cancel();
        }
      });
      
      _showSuccessSnackBar('Demo mode: Verification code auto-filled');
      _codeFocusNodes[0].requestFocus();
      return;
    }

    // Show loading modal
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Text(method == 'sms'
                  ? 'Sending SMS code...'
                  : 'Sending email code...'),
            ],
          ),
        );
      },
    );

    Map<String, dynamic> result;

    if (method == 'sms') {
      final phoneNumber = '+63${_phoneController.text.trim()}';
      final moviderService = MoviderService();
      result = await moviderService.sendVerificationCode(phoneNumber);
    } else {
      final email = _emailController.text.trim();
      final emailOtpService = EmailOtpService();
      result = await emailOtpService.sendVerificationCode(
        email,
        userName: _fullNameController.text.trim().isNotEmpty
            ? _fullNameController.text.trim()
            : null,
      );
    }

    // Dismiss loading modal
    Navigator.of(context).pop();

    setState(() {
      _isLoading = false;
    });

    if (result['success'] == true) {
      setState(() {
        _codeSent = true;
        _cooldownSeconds = 120;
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

      final destination = method == 'sms'
          ? '+63${_phoneController.text.trim()}'
          : _emailController.text.trim();
      _showSuccessSnackBar('Verification code sent to $destination');
      _codeFocusNodes[0].requestFocus();
    } else {
      final errorData = result['error'];
      String errorMessage = 'Failed to send verification code. Please try again.';
      
      if (errorData != null) {
        if (errorData is Map && errorData['code'] == 60410) {
          errorMessage = 'Your phone number is blocked due to spam. Please try again later.';
        } else if (errorData is String) {
          errorMessage = errorData;
        }
      }
      
      _showErrorSnackBar(errorMessage);
    }
  }

  Future<void> _handleSignup() async {
    if (!_signupFormKey.currentState!.validate()) return;

    if (_passwordController.text != _confirmPasswordController.text) {
      _showErrorSnackBar('Passwords do not match');
      return;
    }

    // Check if verification code has been sent
    if (!_codeSent) {
      _showErrorSnackBar('Please get verification code first');
      return;
    }

    // Get the 6-digit code from the input box
    String smsCode = _codeControllers[0].text.trim();

    if (smsCode.length != 6) {
      _showErrorSnackBar('Please enter the complete 6-digit verification code');
      return;
    }

    // Dismiss keyboard before showing animation
    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      _isLoading = true;
      _showSignupAnimation = true;
      _signupMessageIndex = 0;
    });
    
    // Start rotating messages
    _signupMessageTimer?.cancel();
    _signupMessageTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (mounted && _showSignupAnimation) {
        setState(() {
          _signupMessageIndex = (_signupMessageIndex + 1) % _signupMessages.length;
        });
      } else {
        timer.cancel();
      }
    });

    final phoneNumber = '+63${_phoneController.text.trim()}';

    // Verify code with the chosen OTP method
    bool isVerified = false;
    
    // Demo mode - verify with fixed OTP code (for Google Play review)
    if (_isDemoMode && _isDemoCredentials()) {
      isVerified = (smsCode == _demoOtpCode);
      if (!isVerified) {
        _stopSignupAnimation();
        _showErrorSnackBar('Invalid verification code');
        return;
      }
    } else if (_otpMethod == 'email') {
      final emailOtpService = EmailOtpService();
      isVerified = await emailOtpService.verifyCode(_emailController.text.trim(), smsCode);
    } else {
      final moviderService = MoviderService();
      isVerified = await moviderService.verifyCode(phoneNumber, smsCode);
    }

    if (isVerified) {
      await _createAccount();
    } else {
      _stopSignupAnimation();
      _showErrorSnackBar('Invalid verification code. Please try again.');
    }
  }

  Future<void> _createAccount() async {
    try {
      // Use AuthService signup method which includes phone number validation
      final result = await _authService.signUpWithEmailPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        fullName: _fullNameController.text.trim(),
        phoneNumber: '+63${_phoneController.text.trim()}',
      );

      if (result != null) {
        // Signup failed with error message
        _stopSignupAnimation();
        _showErrorSnackBar(result);
        return;
      }

      // Mark as just logged in so MainScreen can show welcome dialog
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('just_logged_in', true);

      _stopSignupAnimation();
      
      // Navigate to home screen explicitly (same as login flow)
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
      }
    } catch (e) {
      _stopSignupAnimation();
      _showErrorSnackBar('Signup failed: $e');
    }
  }
  
  void _stopSignupAnimation() {
    _signupMessageTimer?.cancel();
    if (mounted) {
      setState(() {
        _isLoading = false;
        _showSignupAnimation = false;
      });
    }
  }

  InputDecoration _modernInputDecoration({
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: Colors.grey[500], fontSize: 14),
      hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
      prefixIcon: Icon(icon, color: Colors.grey[400], size: 20),
      filled: true,
      fillColor: const Color(0xFFF6F8FA),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: ThemeService.c200, width: 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: ThemeService.c200, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: ThemeService.c400, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.red, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.red, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          backgroundColor: const Color(0xFFF8F9FB),
          body: SafeArea(
        child: Column(
          children: [
            // Header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.only(
                  bottomLeft: Radius.circular(28),
                  bottomRight: Radius.circular(28),
                ),
                boxShadow: [
                  BoxShadow(
                    color: ThemeService.c600.withOpacity(0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Text(
                    'Welcome to',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w400,
                      color: Colors.grey[500],
                      letterSpacing: 0.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 2),
                  ShaderMask(
                    shaderCallback: (bounds) => LinearGradient(
                      colors: ThemeService.gradientColors,
                    ).createShader(bounds),
                    child: const Text(
                      'XICAR',
                      style: TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: 3,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Tab Bar
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F2F5),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.all(3),
                    child: TabBar(
                      controller: _tabController,
                      indicator: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(11),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.06),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      indicatorSize: TabBarIndicatorSize.tab,
                      labelColor: ThemeService.c700,
                      unselectedLabelColor: Colors.grey[500],
                      dividerColor: Colors.transparent,
                      overlayColor: WidgetStateProperty.all(Colors.transparent),
                      splashFactory: NoSplash.splashFactory,
                      labelStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                      unselectedLabelStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      tabs: const [
                        Tab(height: 42, child: Text('Login')),
                        Tab(height: 42, child: Text('Sign Up')),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            
            // Tab Bar View
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildLoginTab(),
                  _buildSignupTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    // Full-screen signup loading overlay matching online payment style
    if (_showSignupAnimation)
      AnimatedOpacity(
        opacity: _showSignupAnimation ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 300),
        child: Container(
          color: Colors.black.withOpacity(0.5),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: MediaQuery.of(context).size.width * 0.55,
                    height: MediaQuery.of(context).size.width * 0.55,
                    child: Lottie.asset(
                      'assets/images/LoadingAnimation.json',
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 20),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: child,
                    ),
                    child: Text(
                      _signupMessages[_signupMessageIndex],
                      key: ValueKey<int>(_signupMessageIndex),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        decoration: TextDecoration.none,
                        letterSpacing: -0.3,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Please wait a moment',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: Colors.white70,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
    );
  }

  Widget _buildLoginTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      child: Form(
        key: _loginFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),

            // Email field
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: _modernInputDecoration(
                label: 'Email',
                hint: 'Enter your email address',
                icon: Icons.email_outlined,
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your email';
                }
                if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(value)) {
                  return 'Please enter a valid email address';
                }
                return null;
              },
            ),

            const SizedBox(height: 14),

            // Password field
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              decoration: _modernInputDecoration(
                label: 'Password',
                hint: 'Enter your password',
                icon: Icons.lock_outline,
              ).copyWith(
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    color: Colors.grey[500],
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your password';
                }
                return null;
              },
            ),

            const SizedBox(height: 20),

            // Phone verification section
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: ThemeService.c100, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: ThemeService.c100.withOpacity(0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: ThemeService.c50,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(Icons.phone_android, color: ThemeService.c600, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Phone Verification',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: ThemeService.c800,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 6),

                  Text(
                    'Verify your phone number to complete login',
                    style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                  ),

                  const SizedBox(height: 14),

                  // Phone input
                  TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Phone Number',
                      hintText: 'Enter your phone number',
                      labelStyle: TextStyle(color: Colors.grey[500], fontSize: 14),
                      hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
                      prefixText: '+63 ',
                      prefixStyle: TextStyle(
                        color: ThemeService.c700,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                      suffixIcon: Container(
                        width: 96,
                        margin: const EdgeInsets.all(4),
                        child: ElevatedButton(
                          onPressed: (_isLoading || _cooldownSeconds > 0) ? null : _showOtpMethodChooser,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: (_isLoading || _cooldownSeconds > 0)
                                ? Colors.grey[300]
                                : ThemeService.c600,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            elevation: 0,
                            minimumSize: const Size(80, 34),
                          ),
                          child: Text(
                            _cooldownSeconds > 0 ? '${_cooldownSeconds}s' : 'Get Code',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF6F8FA),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: ThemeService.c200, width: 1),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: ThemeService.c400, width: 1.5),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: ThemeService.c200, width: 1),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Please enter your phone number';
                      }
                      if (value.length < 10) {
                        return 'Please enter a valid phone number';
                      }
                      return null;
                    },
                  ),

                  const SizedBox(height: 14),

                  if (_codeSent) ...[
                    TextFormField(
                      controller: _codeControllers[0],
                      focusNode: _codeFocusNodes[0],
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      style: TextStyle(
                        color: ThemeService.c700,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 4,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Verification Code',
                        labelStyle: TextStyle(color: Colors.grey[500], fontSize: 14),
                        hintText: '000000',
                        hintStyle: TextStyle(color: Colors.grey[300], letterSpacing: 4),
                        prefixIcon: Icon(Icons.verified_user_outlined, color: ThemeService.c500, size: 20),
                        filled: true,
                        fillColor: const Color(0xFFF6F8FA),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: ThemeService.c200, width: 1),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: ThemeService.c200, width: 1),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: ThemeService.c400, width: 1.5),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please enter verification code';
                        }
                        if (value.length != 6) {
                          return 'Code must be 6 digits';
                        }
                        return null;
                      },
                    ),

                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Login button
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(colors: ThemeService.buttonGradient),
                boxShadow: [
                  BoxShadow(
                    color: ThemeService.c400.withOpacity(0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ElevatedButton(
                onPressed: _isLoading ? null : _handleLogin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  minimumSize: const Size(double.infinity, 52),
                ),
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Text(
                        'Login',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
              ),
            ),

            const SizedBox(height: 12),

            // Forgot password
            TextButton(
              onPressed: _showForgotPasswordDialog,
              child: Text(
                'Forgot Password?',
                style: TextStyle(
                  color: ThemeService.c600,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignupTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      child: Form(
        key: _signupFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            
            // Full name field
            TextFormField(
              controller: _fullNameController,
              decoration: _modernInputDecoration(
                label: 'Full Name',
                hint: 'Enter your full name',
                icon: Icons.person_outline,
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your full name';
                }
                return null;
              },
            ),
            
            const SizedBox(height: 14),
            
            // Phone number field with Get Code button
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: 'Phone Number',
                    hintText: 'Enter your phone number',
                    labelStyle: TextStyle(color: Colors.grey[500], fontSize: 14),
                    hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
                    prefixText: '+63 ',
                    prefixStyle: TextStyle(
                      color: ThemeService.c700,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                    suffixIcon: Container(
                      width: 96,
                      margin: const EdgeInsets.all(4),
                      child: ElevatedButton(
                        onPressed: (_isLoading || _cooldownSeconds > 0) ? null : _showOtpMethodChooser,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: (_isLoading || _cooldownSeconds > 0)
                              ? Colors.grey[300]
                              : ThemeService.c600,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                          minimumSize: const Size(80, 34),
                        ),
                        child: Text(
                          _cooldownSeconds > 0 ? '${_cooldownSeconds}s' : 'Get Code',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    prefixIcon: Icon(Icons.phone_outlined, color: Colors.grey[400], size: 20),
                    filled: true,
                    fillColor: const Color(0xFFF6F8FA),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: ThemeService.c200, width: 1),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: ThemeService.c400, width: 1.5),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: ThemeService.c200, width: 1),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter your phone number';
                    }
                    return null;
                  },
                ),
                
                if (_codeSent) ...[
                  const SizedBox(height: 14),
                  
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Enter 6-digit verification code',
                        style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                      ),
                      const SizedBox(height: 8),
                      
                      TextFormField(
                        controller: _codeControllers[0],
                        focusNode: _codeFocusNodes[0],
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        style: TextStyle(
                          color: ThemeService.c700,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 4,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Verification Code',
                          labelStyle: TextStyle(color: Colors.grey[500], fontSize: 14),
                          hintText: '000000',
                          hintStyle: TextStyle(color: Colors.grey[300], letterSpacing: 4),
                          prefixIcon: Icon(Icons.verified_user_outlined, color: ThemeService.c500, size: 20),
                          filled: true,
                          fillColor: const Color(0xFFF6F8FA),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: ThemeService.c200, width: 1),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: ThemeService.c200, width: 1),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: ThemeService.c400, width: 1.5),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Please enter verification code';
                          }
                          if (value.length != 6) {
                            return 'Code must be 6 digits';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
            
            const SizedBox(height: 14),
            
            // Email field
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: _modernInputDecoration(
                label: 'Email',
                hint: 'Enter your email',
                icon: Icons.email_outlined,
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your email';
                }
                if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(value)) {
                  return 'Please enter a valid email';
                }
                return null;
              },
            ),
            
            const SizedBox(height: 14),
            
            // Password field
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              decoration: _modernInputDecoration(
                label: 'Password',
                hint: 'Enter 8 characters or more',
                icon: Icons.lock_outline,
              ).copyWith(
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    color: Colors.grey[500],
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter a password';
                }
                if (value.length < 8) {
                  return 'Password must be at least 8 characters';
                }
                return null;
              },
            ),
            
            const SizedBox(height: 14),
            
            // Confirm password field
            TextFormField(
              controller: _confirmPasswordController,
              obscureText: _obscureConfirmPassword,
              decoration: _modernInputDecoration(
                label: 'Confirm Password',
                hint: 'Enter 8 characters or more',
                icon: Icons.lock_outline,
              ).copyWith(
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureConfirmPassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    color: Colors.grey[500],
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscureConfirmPassword = !_obscureConfirmPassword;
                    });
                  },
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please confirm your password';
                }
                if (value != _passwordController.text) {
                  return 'Passwords do not match';
                }
                return null;
              },
            ),
            
            const SizedBox(height: 20),
            
            // Terms and conditions
            Row(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: Checkbox(
                    value: true,
                    onChanged: (value) {},
                    activeColor: ThemeService.c600,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      text: 'By continuing, you agree to our ',
                      style: TextStyle(color: Colors.grey[500], fontSize: 12),
                      children: [
                        WidgetSpan(
                          child: GestureDetector(
                            onTap: _showTermsOfService,
                            child: Text(
                              'Terms of Service',
                              style: TextStyle(
                                color: ThemeService.c600,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const TextSpan(text: ' and '),
                        WidgetSpan(
                          child: GestureDetector(
                            onTap: _showPrivacyPolicy,
                            child: Text(
                              'Privacy Policy',
                              style: TextStyle(
                                color: ThemeService.c600,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            
            const SizedBox(height: 20),
            
            // Sign up button
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(colors: ThemeService.buttonGradient),
                boxShadow: [
                  BoxShadow(
                    color: ThemeService.c400.withOpacity(0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ElevatedButton(
                onPressed: _isLoading ? null : _handleSignup,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Text(
                        'Sign up',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
              ),
            ),
            
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}