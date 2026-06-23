import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/movider_service.dart';
import 'my_documents_page.dart';
import 'document_submission_page.dart';
import 'profile_edit_page.dart';
import 'help_support_page.dart';
import 'about_us_page.dart';
import 'safety_settings_screen.dart';
import 'ratings_review_page.dart';
import 'screens/delete_account_screen.dart';
import 'main.dart'; // For LandingPage

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  _SettingsPageState createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Map<String, dynamic>? _userProfile;
  bool _loading = true;
  String? _userId;
  bool _showOnboardingNotice = true;

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
    _loadOnboardingPreference();
  }

  Future<void> _loadOnboardingPreference() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _showOnboardingNotice = prefs.getBool('show_onboarding_notice') ?? true;
    });
  }

  Future<void> _loadUserProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _userId = prefs.getString('user_id');
      
      if (_userId != null) {
        final userDoc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(_userId)
            .get();
            
        if (userDoc.exists) {
          setState(() {
            _userProfile = userDoc.data();
            _loading = false;
          });
        }
      }
    } catch (e) {
      setState(() {
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: Text(
          'Settings',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: Color(0xFF1E40AF),
        elevation: 0,
        iconTheme: IconThemeData(color: Colors.white),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)))
          : SingleChildScrollView(
              child: Column(
                children: [
                  // Profile Header
                  _buildProfileHeader(),
                  
                  SizedBox(height: 20),
                  
                  // Settings Cards
                  _buildSettingsCards(),
                  
                  SizedBox(height: 30),
                  
                  // Logout Button
                  _buildLogoutButton(),
                  
                  SizedBox(height: 20),
                ],
              ),
            ),
    );
  }

  Widget _buildProfileHeader() {
    return Container(
      color: Color(0xFF1E40AF),
      padding: EdgeInsets.only(bottom: 30),
      child: Center(
        child: Column(
          children: [
            Stack(
              children: [
                CircleAvatar(
                  radius: 50,
                  backgroundImage: _userProfile?['profileImageUrl'] != null &&
                                   _userProfile!['profileImageUrl'].toString().isNotEmpty
                      ? NetworkImage(_userProfile!['profileImageUrl'])
                      : null,
                  backgroundColor: Colors.white.withOpacity(0.2),
                  child: _userProfile?['profileImageUrl'] == null ||
                         _userProfile!['profileImageUrl'].toString().isEmpty
                      ? Icon(Icons.person, size: 50, color: Colors.white)
                      : null,
                ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    padding: EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.camera_alt,
                      size: 20,
                      color: Color(0xFF1E40AF),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 16),
            Text(
              '${_userProfile?['firstName'] ?? ''} ${_userProfile?['lastName'] ?? ''}',
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 4),
            Text(
              _userProfile?['email'] ?? '',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 16,
              ),
            ),
            SizedBox(height: 8),
            _buildStatusChip(),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusChip() {
    final String status = _userProfile?['status'] ?? 'pending';
    Color statusColor;
    String statusText;

    switch (status) {
      case 'approved':
        statusColor = Colors.green;
        statusText = 'APPROVED';
        break;
      case 'rejected':
        statusColor = Colors.red;
        statusText = 'REJECTED';
        break;
      default:
        statusColor = Colors.orange;
        statusText = 'PENDING';
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: statusColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        statusText,
        style: TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildSettingsCards() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          // Profile Section
          _buildSectionHeader('Profile'),
          _buildSettingCard(
            icon: Icons.person_outline,
            title: 'Edit Profile',
            subtitle: 'Update your personal information',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ProfileEditPage(),
                ),
              ).then((_) => _loadUserProfile());
            },
          ),
          _buildSettingCard(
            icon: Icons.phone_outlined,
            title: 'Phone Number',
            subtitle: _userProfile?['phone'] ?? 'Not set',
            onTap: () => _showUpdatePhoneDialog(),
          ),
          _buildSettingCard(
            icon: Icons.email_outlined,
            title: 'Email Address',
            subtitle: _userProfile?['email'] ?? 'Not set',
            onTap: () => _showUpdateEmailDialog(),
          ),

          SizedBox(height: 20),

          // Security Section
          _buildSectionHeader('Security'),
          _buildSettingCard(
            icon: Icons.lock_outline,
            title: 'Change Password',
            subtitle: 'Update your account password',
            onTap: () => _showChangePasswordDialog(),
          ),
          _buildSettingCard(
            icon: Icons.shield_outlined,
            title: 'Safety Settings',
            subtitle: 'Audio protection and safety preferences',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const DriverSafetySettingsScreen(),
                ),
              );
            },
          ),

          SizedBox(height: 20),

          // Documents Section
          _buildSectionHeader('Application & Documents'),
          _buildSettingCard(
            icon: Icons.description_outlined,
            title: 'Submit Application',
            subtitle: 'Upload required documents for approval',
            onTap: () => _navigateToDocuments(),
            showBadge: _userProfile?['status'] == 'pending',
          ),
          _buildSettingCard(
            icon: Icons.folder_outlined,
            title: 'My Documents',
            subtitle: 'View uploaded documents',
            onTap: () => _viewDocuments(),
          ),

          SizedBox(height: 20),

          // App Settings Section
          _buildSectionHeader('App Settings'),
          _buildSettingToggleCard(
            icon: Icons.school_outlined,
            title: 'Show Tutorial on Startup',
            subtitle: 'Display onboarding tutorial when app starts',
            value: _showOnboardingNotice,
            onChanged: (value) async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('show_onboarding_notice', value);
              setState(() {
                _showOnboardingNotice = value;
              });
              
              // Show confirmation message
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    value 
                      ? 'Tutorial will show on next app startup' 
                      : 'Tutorial disabled on startup',
                  ),
                  backgroundColor: value ? Colors.green : Colors.orange,
                  duration: Duration(seconds: 2),
                ),
              );
            },
          ),
          _buildSettingCard(
            icon: Icons.star_outline,
            title: 'Ratings & Reviews',
            subtitle: 'View your service and cleanliness ratings',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => RatingsReviewPage(),
                ),
              );
            },
          ),
          _buildSettingCard(
            icon: Icons.help_outline,
            title: 'Help & Support',
            subtitle: 'Get help, report issues, and contact support',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => HelpSupportPage(),
                ),
              );
            },
          ),
          _buildSettingCard(
            icon: Icons.info_outline,
            title: 'About',
            subtitle: 'App version and information',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => AboutUsPage(),
                ),
              );
            },
          ),

          SizedBox(height: 20),

          // Account Section
          _buildSectionHeader('Account'),
          _buildSettingCard(
            icon: Icons.delete_forever,
            title: 'Delete Account',
            subtitle: 'Permanently delete your account and data',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const DeleteAccountScreen(),
                ),
              );
            },
            iconColor: Colors.red,
            titleColor: Colors.red,
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.only(bottom: 10, top: 5),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1E40AF),
          ),
        ),
      ),
    );
  }

  Widget _buildSettingCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool showBadge = false,
    Color? iconColor,
    Color? titleColor,
  }) {
    final effectiveIconColor = iconColor ?? Color(0xFF1E40AF);
    return Card(
      margin: EdgeInsets.only(bottom: 10),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        leading: Container(
          padding: EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: effectiveIconColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            color: effectiveIconColor,
            size: 24,
          ),
        ),
        title: Row(
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 16,
                color: titleColor,
              ),
            ),
            if (showBadge) ...[
              SizedBox(width: 8),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: Colors.grey[600],
            fontSize: 14,
          ),
        ),
        trailing: Icon(
          Icons.arrow_forward_ios,
          size: 16,
          color: Colors.grey[400],
        ),
        onTap: onTap,
      ),
    );
  }

  Widget _buildSettingToggleCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Card(
      margin: EdgeInsets.only(bottom: 10),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        leading: Container(
          padding: EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Color(0xFF1E40AF).withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            color: Color(0xFF1E40AF),
            size: 24,
          ),
        ),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: Colors.grey[600],
            fontSize: 14,
          ),
        ),
        trailing: Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: Color(0xFF1E40AF),
        ),
      ),
    );
  }

  Widget _buildLogoutButton() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: _logout,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 2,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.logout, size: 20),
              SizedBox(width: 8),
              Text(
                'Logout',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showUpdatePhoneDialog() {
    final phoneController = TextEditingController();
    final otpController = TextEditingController();
    bool otpSent = false;
    bool isLoading = false;
    String? errorText;
    int cooldown = 0;
    Timer? cooldownTimer;
    final moviderService = MoviderService();
    String formattedPhone = '';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(otpSent ? 'Enter Verification Code' : 'Change Phone Number'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!otpSent) ...[
                    Text(
                      'Enter your new phone number. An OTP will be sent for verification.',
                      style: TextStyle(color: Colors.grey[600], fontSize: 13),
                    ),
                    SizedBox(height: 16),
                    TextField(
                      controller: phoneController,
                      decoration: InputDecoration(
                        labelText: 'New Phone Number',
                        hintText: '9XX XXX XXXX',
                        prefixText: '+63 ',
                        border: OutlineInputBorder(),
                        errorText: errorText,
                      ),
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                    ),
                  ] else ...[
                    Text(
                      'A 6-digit code was sent to +63${phoneController.text.trim()}',
                      style: TextStyle(color: Colors.grey[600], fontSize: 13),
                    ),
                    SizedBox(height: 16),
                    TextField(
                      controller: otpController,
                      decoration: InputDecoration(
                        labelText: 'Verification Code',
                        hintText: '000000',
                        border: OutlineInputBorder(),
                        errorText: errorText,
                      ),
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 20, letterSpacing: 8),
                    ),
                    if (cooldown > 0)
                      Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Resend code in ${cooldown}s',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      )
                    else
                      TextButton(
                        onPressed: isLoading ? null : () async {
                          setDialogState(() { isLoading = true; errorText = null; });
                          final result = await moviderService.sendVerificationCode(formattedPhone);
                          if (result['success'] == true) {
                            cooldown = 120;
                            cooldownTimer?.cancel();
                            cooldownTimer = Timer.periodic(Duration(seconds: 1), (t) {
                              if (cooldown > 0) {
                                setDialogState(() => cooldown--);
                              } else {
                                t.cancel();
                              }
                            });
                          } else {
                            setDialogState(() => errorText = result['error'] ?? 'Failed to resend');
                          }
                          setDialogState(() => isLoading = false);
                        },
                        child: Text('Resend Code'),
                      ),
                  ],
                  if (isLoading)
                    Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: CircularProgressIndicator(color: Color(0xFF1E40AF)),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isLoading ? null : () {
                    cooldownTimer?.cancel();
                    Navigator.pop(dialogContext);
                  },
                  child: Text('Cancel'),
                ),
                if (!otpSent)
                  ElevatedButton(
                    onPressed: isLoading ? null : () async {
                      final raw = phoneController.text.trim();
                      if (raw.length != 10 || !raw.startsWith('9')) {
                        setDialogState(() => errorText = 'Enter a valid 10-digit mobile number starting with 9');
                        return;
                      }
                      formattedPhone = '+63$raw';

                      // Check it's not the same as current
                      if (formattedPhone == _userProfile?['phone']) {
                        setDialogState(() => errorText = 'This is already your current phone number');
                        return;
                      }

                      setDialogState(() { isLoading = true; errorText = null; });

                      // Check uniqueness in riders collection
                      try {
                        final ridersQuery = await FirebaseFirestore.instance
                            .collection('riders')
                            .where('phone', isEqualTo: formattedPhone)
                            .get();
                        if (ridersQuery.docs.isNotEmpty) {
                          setDialogState(() {
                            isLoading = false;
                            errorText = 'This phone number is already registered';
                          });
                          return;
                        }

                        // Also check users collection
                        final usersQuery = await FirebaseFirestore.instance
                            .collection('users')
                            .where('phone', isEqualTo: formattedPhone)
                            .get();
                        if (usersQuery.docs.isNotEmpty) {
                          setDialogState(() {
                            isLoading = false;
                            errorText = 'This phone number is already registered';
                          });
                          return;
                        }
                      } catch (e) {
                      }

                      // Send OTP
                      final result = await moviderService.sendVerificationCode(formattedPhone);
                      if (result['success'] == true) {
                        otpSent = true;
                        cooldown = 120;
                        cooldownTimer?.cancel();
                        cooldownTimer = Timer.periodic(Duration(seconds: 1), (t) {
                          if (cooldown > 0) {
                            setDialogState(() => cooldown--);
                          } else {
                            t.cancel();
                          }
                        });
                        setDialogState(() { isLoading = false; errorText = null; });
                      } else {
                        setDialogState(() {
                          isLoading = false;
                          errorText = result['error'] ?? 'Failed to send verification code';
                        });
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Color(0xFF1E40AF),
                    ),
                    child: Text('Send OTP', style: TextStyle(color: Colors.white)),
                  )
                else
                  ElevatedButton(
                    onPressed: isLoading ? null : () async {
                      final code = otpController.text.trim();
                      if (code.length != 6) {
                        setDialogState(() => errorText = 'Enter the 6-digit code');
                        return;
                      }

                      setDialogState(() { isLoading = true; errorText = null; });

                      final verified = await moviderService.verifyCode(formattedPhone, code);
                      if (verified) {
                        // Update phone in Firestore
                        try {
                          final user = FirebaseAuth.instance.currentUser;
                          if (user != null) {
                            await FirebaseFirestore.instance
                                .collection('riders')
                                .doc(user.uid)
                                .update({
                              'phone': formattedPhone,
                              'phoneUpdatedAt': FieldValue.serverTimestamp(),
                            });

                            // Propagate the new number to any active
                            // bookings so the passenger / receipts see
                            // the up-to-date phone number.
                            try {
                              final active = await FirebaseFirestore.instance
                                  .collection('bookings')
                                  .where('riderId', isEqualTo: user.uid)
                                  .where('status', whereIn: const [
                                'accepted',
                                'scheduled_accepted',
                                'queued',
                                'arrived',
                                'started',
                                'picked_up',
                                'in_progress',
                              ]).get();
                              final batch =
                                  FirebaseFirestore.instance.batch();
                              for (final d in active.docs) {
                                batch.update(d.reference, {
                                  'riderPhone': formattedPhone,
                                  'riderPhoneUpdatedAt':
                                      FieldValue.serverTimestamp(),
                                });
                              }
                              if (active.docs.isNotEmpty) {
                                await batch.commit();
                              }
                            } catch (_) {/* best-effort */}

                            cooldownTimer?.cancel();
                            Navigator.pop(dialogContext);

                            // Refresh profile
                            _loadUserProfile();

                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Phone number updated successfully!'),
                                backgroundColor: Colors.green,
                              ),
                            );
                          }
                        } catch (e) {
                          setDialogState(() {
                            isLoading = false;
                            errorText = 'Failed to update phone number. Try again.';
                          });
                        }
                      } else {
                        setDialogState(() {
                          isLoading = false;
                          errorText = 'Invalid or expired code. Please try again.';
                        });
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Color(0xFF1E40AF),
                    ),
                    child: Text('Verify & Update', style: TextStyle(color: Colors.white)),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  void _showUpdateEmailDialog() {
    final TextEditingController emailController = 
        TextEditingController(text: _userProfile?['email'] ?? '');

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Update Email'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: emailController,
              decoration: InputDecoration(
                labelText: 'New Email Address',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
            SizedBox(height: 8),
            Text(
              'You will need to verify your new email address',
              style: TextStyle(
                color: Colors.grey[600],
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => _updateEmail(emailController.text),
            style: ElevatedButton.styleFrom(
              backgroundColor: Color(0xFF1E40AF),
            ),
            child: Text('Update', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showChangePasswordDialog() {
    final TextEditingController currentPasswordController = TextEditingController();
    final TextEditingController newPasswordController = TextEditingController();
    final TextEditingController confirmPasswordController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Change Password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: currentPasswordController,
              decoration: InputDecoration(
                labelText: 'Current Password',
                border: OutlineInputBorder(),
              ),
              obscureText: true,
            ),
            SizedBox(height: 16),
            TextField(
              controller: newPasswordController,
              decoration: InputDecoration(
                labelText: 'New Password',
                border: OutlineInputBorder(),
              ),
              obscureText: true,
            ),
            SizedBox(height: 16),
            TextField(
              controller: confirmPasswordController,
              decoration: InputDecoration(
                labelText: 'Confirm New Password',
                border: OutlineInputBorder(),
              ),
              obscureText: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => _changePassword(
              currentPasswordController.text,
              newPasswordController.text,
              confirmPasswordController.text,
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Color(0xFF1E40AF),
            ),
            child: Text('Change', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _navigateToDocuments() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => DocumentSubmissionPage(),
      ),
    ).then((_) => _loadUserProfile()); // Refresh profile after returning
  }

  void _viewDocuments() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MyDocumentsPage(),
      ),
    );
  }

  void _showAboutDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('About Xicar Rider'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Version: 1.0.0'),
            SizedBox(height: 8),
            Text('Built with Flutter'),
            SizedBox(height: 8),
            Text('© 2025 Xicar Technologies'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _updateEmail(String newEmail) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await user.updateEmail(newEmail);
        await FirebaseFirestore.instance
            .collection('riders')
            .doc(_userId)
            .update({
          'email': newEmail,
          'updatedAt': FieldValue.serverTimestamp(),
        });

        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Email updated successfully!'),
            backgroundColor: Colors.green,
          ),
        );
        _loadUserProfile();
      }
    } catch (e) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update email. Please try again.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _changePassword(String current, String newPassword, String confirm) async {
    if (newPassword != confirm) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('New passwords do not match'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (newPassword.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Password must be at least 6 characters'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null && user.email != null) {
        // Re-authenticate user
        final credential = EmailAuthProvider.credential(
          email: user.email!,
          password: current,
        );
        await user.reauthenticateWithCredential(credential);
        
        // Update password
        await user.updatePassword(newPassword);

        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Password changed successfully!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to change password. Check your current password.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _logout() async {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Confirm Logout'),
        content: Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              
              try {
                // Clear SharedPreferences
                final prefs = await SharedPreferences.getInstance();
                await prefs.clear();
                
                // Sign out from Firebase
                await FirebaseAuth.instance.signOut();
                
                // Navigate to landing page and remove all previous routes
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (context) => LandingPage()),
                  (Route<dynamic> route) => false,
                );
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Error logging out. Please try again.'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: Text('Logout', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
