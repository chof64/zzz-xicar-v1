import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../verification/phone_verification_screen.dart';

class VerifyPhoneSettingsScreen extends StatefulWidget {
  final Map<String, dynamic> userData;

  const VerifyPhoneSettingsScreen({super.key, required this.userData});

  @override
  State<VerifyPhoneSettingsScreen> createState() => _VerifyPhoneSettingsScreenState();
}

class _VerifyPhoneSettingsScreenState extends State<VerifyPhoneSettingsScreen> {
  bool get isPhoneVerified => widget.userData['phoneVerified'] ?? false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Phone Verification'),
        backgroundColor: Colors.blue[600],
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      backgroundColor: const Color(0xFFF5F5F5),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isPhoneVerified 
                      ? [Colors.green[600]!, Colors.green[400]!]
                      : [Colors.blue[600]!, Colors.blue[400]!],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: (isPhoneVerified ? Colors.green : Colors.blue)
                        .withOpacity(0.3),
                    blurRadius: 15,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Icon(
                    isPhoneVerified ? Icons.verified_user : Icons.phone_android,
                    size: 64,
                    color: Colors.white,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isPhoneVerified ? 'Phone Verified!' : 'Phone Verification',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.userData['phoneNumber'] ?? 'No phone number',
                    style: TextStyle(
                      fontSize: 18,
                      color: Colors.white.withOpacity(0.9),
                    ),
                  ),
                  if (isPhoneVerified && widget.userData['phoneVerifiedAt'] != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Verified: ${_formatDate(widget.userData['phoneVerifiedAt'])}',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.white.withOpacity(0.8),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 32),

            if (!isPhoneVerified) ...[
              // Benefits Section
              Text(
                'Why Verify Your Phone?',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 16),

              _buildBenefitCard(
                Icons.security,
                'Enhanced Security',
                'Two-factor authentication protects your account',
                Colors.blue,
              ),

              const SizedBox(height: 12),

              _buildBenefitCard(
                Icons.account_balance_wallet,
                'Payment Protection',
                'Secure your wallet and payment methods',
                Colors.green,
              ),

              const SizedBox(height: 12),

              _buildBenefitCard(
                Icons.notifications_active,
                'SMS Notifications',
                'Receive ride updates and alerts via SMS',
                Colors.purple,
              ),

              const SizedBox(height: 12),

              _buildBenefitCard(
                Icons.verified,
                'Trusted Account',
                'Build trust with drivers and the community',
                Colors.orange,
              ),

              const SizedBox(height: 32),

              // Verify Phone Button
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _startPhoneVerification,
                  icon: Icon(Icons.phone_android, size: 24),
                  label: Text(
                    'Verify Phone Number',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue[600],
                    foregroundColor: Colors.white,
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ] else ...[
              // Already Verified Section
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.green[50],
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.green[200]!),
                ),
                child: Column(
                  children: [
                    Icon(Icons.check_circle, color: Colors.green, size: 64),
                    const SizedBox(height: 16),
                    Text(
                      'Your phone is verified!',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.green[900],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your account is now more secure and you can receive SMS notifications.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.green[700],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBenefitCard(IconData icon, String title, String description, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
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
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(dynamic timestamp) {
    if (timestamp == null) return '';
    try {
      final date = (timestamp as Timestamp).toDate();
      return '${date.day}/${date.month}/${date.year}';
    } catch (e) {
      return '';
    }
  }

  void _startPhoneVerification() async {
    final userData = widget.userData;
    final phoneNumber = userData['phoneNumber'] as String?;
    final userId = userData['uid'] as String?;

    if (phoneNumber == null || userId == null) {
      _showSnackBar('Phone number not found. Please update your profile.', isError: true);
      return;
    }

    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PhoneVerificationScreen(
          phoneNumber: phoneNumber,
          userId: userId,
        ),
      ),
    );

    if (result == true && mounted) {
      // Refresh the user data
      setState(() {
        // The parent widget should handle refreshing user data
      });
      _showSnackBar('Phone number verified successfully!');
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : Colors.green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
