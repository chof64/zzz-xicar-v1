import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/delete_account_screen.dart';

class PrivacySecurityPage extends StatefulWidget {
  const PrivacySecurityPage({super.key});

  @override
  _PrivacySecurityPageState createState() => _PrivacySecurityPageState();
}

class _PrivacySecurityPageState extends State<PrivacySecurityPage> {
  bool _twoFactorAuth = false;
  bool _biometricAuth = false;
  bool _shareLocationData = true;
  bool _shareRideHistory = false;
  bool _allowDataCollection = true;
  bool _marketingCommunications = false;
  String _dataRetention = '1 year';
  bool _isLoading = true;

  final List<String> _dataRetentionOptions = [
    '6 months',
    '1 year',
    '2 years',
    '5 years',
  ];

  @override
  void initState() {
    super.initState();
    _loadSecuritySettings();
  }

  Future<void> _loadSecuritySettings() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final prefs = await SharedPreferences.getInstance();
      
      if (user != null) {
        final doc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .get();
        
        if (doc.exists) {
          final data = doc.data()!;
          final security = data['securitySettings'] as Map<String, dynamic>?;
          
          if (security != null) {
            setState(() {
              _twoFactorAuth = security['twoFactorAuth'] ?? false;
              _biometricAuth = security['biometricAuth'] ?? false;
              _shareLocationData = security['shareLocationData'] ?? true;
              _shareRideHistory = security['shareRideHistory'] ?? false;
              _allowDataCollection = security['allowDataCollection'] ?? true;
              _marketingCommunications = security['marketingCommunications'] ?? false;
              _dataRetention = security['dataRetention'] ?? '1 year';
            });
          }
        }
      }
      
      // Load local biometric setting
      setState(() {
        _biometricAuth = prefs.getBool('biometricAuth') ?? false;
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _saveSecuritySettings() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final prefs = await SharedPreferences.getInstance();
      
      // Save biometric setting locally
      await prefs.setBool('biometricAuth', _biometricAuth);
      
      if (user != null) {
        final securitySettings = {
          'twoFactorAuth': _twoFactorAuth,
          'biometricAuth': _biometricAuth,
          'shareLocationData': _shareLocationData,
          'shareRideHistory': _shareRideHistory,
          'allowDataCollection': _allowDataCollection,
          'marketingCommunications': _marketingCommunications,
          'dataRetention': _dataRetention,
        };
        
        await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .update({
          'securitySettings': securitySettings,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Security settings saved successfully'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error saving settings: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _changePassword() async {
    final TextEditingController currentPasswordController = TextEditingController();
    final TextEditingController newPasswordController = TextEditingController();
    final TextEditingController confirmPasswordController = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('Change Password'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: currentPasswordController,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Current Password',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock, color: Color(0xFF1E40AF)),
                  ),
                ),
                SizedBox(height: 16),
                TextField(
                  controller: newPasswordController,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'New Password',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline, color: Color(0xFF1E40AF)),
                  ),
                ),
                SizedBox(height: 16),
                TextField(
                  controller: confirmPasswordController,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Confirm New Password',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline, color: Color(0xFF1E40AF)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (newPasswordController.text != confirmPasswordController.text) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Passwords do not match'),
                      backgroundColor: Colors.red,
                    ),
                  );
                  return;
                }

                if (newPasswordController.text.length < 6) {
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
                  if (user != null) {
                    // Re-authenticate user
                    final credential = EmailAuthProvider.credential(
                      email: user.email!,
                      password: currentPasswordController.text,
                    );
                    await user.reauthenticateWithCredential(credential);
                    
                    // Update password
                    await user.updatePassword(newPasswordController.text);
                    
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Password updated successfully'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                } catch (e) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Error updating password: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Color(0xFF1E40AF),
                foregroundColor: Colors.white,
              ),
              child: Text('Update Password'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSwitchTile({
    required String title,
    String? subtitle,
    required bool value,
    required Function(bool) onChanged,
    IconData? icon,
    Color? iconColor,
  }) {
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: SwitchListTile(
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
        ),
        subtitle: subtitle != null
            ? Text(
                subtitle,
                style: TextStyle(
                  color: Colors.grey[600],
                  fontSize: 14,
                ),
              )
            : null,
        secondary: icon != null
            ? Icon(icon, color: iconColor ?? Color(0xFF1E40AF))
            : null,
        value: value,
        onChanged: onChanged,
        activeThumbColor: Color(0xFF1E40AF),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Color(0xFF1E40AF),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          title: Text('Privacy & Security'),
          backgroundColor: Color(0xFF1E40AF),
          foregroundColor: Colors.white,
        ),
        body: Center(
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF1E40AF)),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('Privacy & Security'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        actions: [
          TextButton(
            onPressed: _saveSecuritySettings,
            child: Text(
              'Save',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader('Authentication & Security'),
            
            _buildSwitchTile(
              title: 'Two-Factor Authentication',
              subtitle: 'Add extra security to your account',
              value: _twoFactorAuth,
              onChanged: (value) {
                setState(() {
                  _twoFactorAuth = value;
                });
              },
              icon: Icons.security,
            ),
            
            _buildSwitchTile(
              title: 'Biometric Authentication',
              subtitle: 'Use fingerprint or face recognition',
              value: _biometricAuth,
              onChanged: (value) {
                setState(() {
                  _biometricAuth = value;
                });
              },
              icon: Icons.fingerprint,
            ),
            
            Card(
              margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ListTile(
                leading: Icon(Icons.lock_reset, color: Color(0xFF1E40AF)),
                title: Text(
                  'Change Password',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('Update your account password'),
                trailing: Icon(Icons.arrow_forward_ios, size: 16),
                onTap: _changePassword,
              ),
            ),

            _buildSectionHeader('Privacy Settings'),
            
            _buildSwitchTile(
              title: 'Share Location Data',
              subtitle: 'Allow sharing location for better service',
              value: _shareLocationData,
              onChanged: (value) {
                setState(() {
                  _shareLocationData = value;
                });
              },
              icon: Icons.location_on,
            ),
            
            _buildSwitchTile(
              title: 'Share Ride History',
              subtitle: 'Share anonymized ride data for improvements',
              value: _shareRideHistory,
              onChanged: (value) {
                setState(() {
                  _shareRideHistory = value;
                });
              },
              icon: Icons.history,
            ),
            
            _buildSwitchTile(
              title: 'Data Collection',
              subtitle: 'Allow app usage analytics',
              value: _allowDataCollection,
              onChanged: (value) {
                setState(() {
                  _allowDataCollection = value;
                });
              },
              icon: Icons.analytics,
            ),
            
            _buildSwitchTile(
              title: 'Marketing Communications',
              subtitle: 'Receive promotional content',
              value: _marketingCommunications,
              onChanged: (value) {
                setState(() {
                  _marketingCommunications = value;
                });
              },
              icon: Icons.campaign,
            ),

            _buildSectionHeader('Data Management'),
            
            Card(
              margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ListTile(
                leading: Icon(Icons.schedule, color: Color(0xFF1E40AF)),
                title: Text(
                  'Data Retention Period',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('How long to keep your data'),
                trailing: DropdownButton<String>(
                  value: _dataRetention,
                  onChanged: (String? newValue) {
                    if (newValue != null) {
                      setState(() {
                        _dataRetention = newValue;
                      });
                    }
                  },
                  items: _dataRetentionOptions.map((String period) {
                    return DropdownMenuItem<String>(
                      value: period,
                      child: Text(period),
                    );
                  }).toList(),
                ),
              ),
            ),
            
            Card(
              margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ListTile(
                leading: Icon(Icons.download, color: Color(0xFF1E40AF)),
                title: Text(
                  'Download My Data',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('Export all your account data'),
                trailing: Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Data export request submitted'),
                      backgroundColor: Colors.green,
                    ),
                  );
                },
              ),
            ),
            
            Card(
              margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ListTile(
                leading: Icon(Icons.delete_forever, color: Colors.red),
                title: Text(
                  'Delete Account',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Colors.red,
                  ),
                ),
                subtitle: Text('Permanently delete your account'),
                trailing: Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const DeleteAccountScreen(),
                    ),
                  );
                },
              ),
            ),

            SizedBox(height: 32),
            
            // Security Tips Card
            Card(
              margin: EdgeInsets.all(16),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  children: [
                    Icon(
                      Icons.shield,
                      size: 48,
                      color: Color(0xFF1E40AF),
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Security Tips',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      '• Use a strong, unique password\n'
                      '• Enable two-factor authentication\n'
                      '• Keep your app updated\n'
                      '• Never share your login credentials\n'
                      '• Review privacy settings regularly',
                      style: TextStyle(
                        color: Colors.grey[600],
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            
            SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}