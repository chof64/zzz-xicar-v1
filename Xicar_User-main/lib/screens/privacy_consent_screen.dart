import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PrivacyConsentScreen extends StatefulWidget {
  final VoidCallback onAccept;

  const PrivacyConsentScreen({super.key, required this.onAccept});

  @override
  State<PrivacyConsentScreen> createState() => _PrivacyConsentScreenState();
}

class _PrivacyConsentScreenState extends State<PrivacyConsentScreen> {
  bool _isLoading = false;

  Future<void> _acceptPrivacy() async {
    setState(() => _isLoading = true);
    
    // Save consent to SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('privacy_consent_accepted', true);
    await prefs.setString('privacy_consent_date', DateTime.now().toIso8601String());
    
    widget.onAccept();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(
                    Icons.privacy_tip_rounded,
                    size: 64,
                    color: Colors.blue[600],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Your Privacy Matters',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue[800],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Before you get started, here\'s how we handle your data',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),

            // Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    _buildDataSection(
                      icon: Icons.location_on,
                      iconColor: Colors.red[400]!,
                      title: 'Location Data',
                      description: 'We collect your location to show nearby drivers, calculate routes, and provide accurate pickup services. Location is only accessed when you\'re using the app.',
                      usage: 'Used for: Ride booking, driver matching, fare calculation',
                    ),
                    _buildDataSection(
                      icon: Icons.person,
                      iconColor: Colors.blue[400]!,
                      title: 'Account Information',
                      description: 'Your name, email, phone number, and profile photo are used to create and manage your account, and to enable drivers to identify you.',
                      usage: 'Used for: Account management, driver communication',
                    ),
                    _buildDataSection(
                      icon: Icons.history,
                      iconColor: Colors.purple[400]!,
                      title: 'Ride History',
                      description: 'We store your booking history to provide receipts, enable re-booking of favorite routes, and improve our service.',
                      usage: 'Used for: Trip receipts, saved rides, service improvement',
                    ),
                    _buildDataSection(
                      icon: Icons.payment,
                      iconColor: Colors.green[400]!,
                      title: 'Payment Information',
                      description: 'Payment details are securely processed through our payment partners. We do not store your full card details.',
                      usage: 'Used for: Processing payments, refunds, receipts',
                    ),
                    _buildDataSection(
                      icon: Icons.notifications,
                      iconColor: Colors.orange[400]!,
                      title: 'Push Notifications',
                      description: 'We send notifications about your ride status, driver arrival, and important updates about your bookings.',
                      usage: 'Used for: Ride updates, driver notifications, service alerts',
                    ),

                    const SizedBox(height: 16),

                    // Important Notice Box
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.green[50],
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.green[200]!),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.verified_user, color: Colors.green[600], size: 24),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'We Do NOT Track You',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green[800],
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Xicar does not share your data with advertisers or data brokers. Your information is used solely to provide our ride-hailing service.',
                                  style: TextStyle(
                                    color: Colors.green[700],
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Links to full policies
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => _showPrivacyPolicy(context),
                          child: Text(
                            'Privacy Policy',
                            style: TextStyle(
                              color: Colors.blue[600],
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        Text(' • ', style: TextStyle(color: Colors.grey[400])),
                        TextButton(
                          onPressed: () => _showTermsOfService(context),
                          child: Text(
                            'Terms of Service',
                            style: TextStyle(
                              color: Colors.blue[600],
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),

            // Bottom Button
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, -5),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Text(
                    'By continuing, you agree to our Privacy Policy and Terms of Service',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey[600],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _acceptPrivacy,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue[600],
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 2,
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
                              'I Understand & Accept',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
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
    );
  }

  Widget _buildDataSection({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String description,
    required String usage,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    color: Colors.grey[700],
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  usage,
                  style: TextStyle(
                    color: Colors.blue[600],
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showPrivacyPolicy(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blue[600],
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(16),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.privacy_tip, color: Colors.white),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Privacy Policy',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '''PRIVACY POLICY

Last Updated: January 2026

1. INFORMATION WE COLLECT

Personal Information:
• Name, email, phone number for account creation
• Profile photo (optional)
• Payment information processed securely

Location Data:
• Real-time location during active rides
• Pickup and destination addresses

Usage Data:
• Ride history and preferences
• App usage patterns

2. HOW WE USE YOUR DATA

• To connect you with drivers
• To process payments
• To improve our services
• To send ride-related notifications

3. DATA SHARING

We do NOT:
• Sell your data to third parties
• Share data with advertisers
• Use data brokers

We only share data:
• With drivers (name, pickup location)
• With payment processors (for transactions)
• When required by law

4. DATA SECURITY

• Encrypted data transmission
• Secure cloud storage
• Regular security audits

5. YOUR RIGHTS

• Access your data
• Request data deletion
• Opt-out of notifications

Contact: support@xicar.com''',
                    style: TextStyle(fontSize: 14, color: Colors.grey[800], height: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTermsOfService(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blue[600],
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(16),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.description, color: Colors.white),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Terms of Service',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '''TERMS OF SERVICE

Last Updated: January 2026

1. ACCEPTANCE OF TERMS

By using Xicar, you agree to these terms.

2. SERVICE DESCRIPTION

Xicar connects passengers with drivers for ride-hailing services.

3. USER RESPONSIBILITIES

• Provide accurate information
• Treat drivers with respect
• Pay for completed rides
• Follow local laws

4. PAYMENT TERMS

• Fares calculated based on distance and time
• Payment processed through the app
• Cancellation fees may apply

5. LIMITATION OF LIABILITY

Xicar is a technology platform connecting passengers with independent drivers.

6. PRIVACY

Your use is governed by our Privacy Policy.

7. TERMINATION

We may terminate accounts that violate these terms.

8. CONTACT

support@xicar.com''',
                    style: TextStyle(fontSize: 14, color: Colors.grey[800], height: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
