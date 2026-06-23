import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  _NotificationSettingsPageState createState() => _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  bool _pushNotifications = true;
  bool _emailNotifications = true;
  bool _smsNotifications = false;
  bool _bookingAlerts = true;
  bool _promotionalNotifications = false;
  bool _systemUpdates = true;
  bool _driverLocationUpdates = true;
  bool _paymentNotifications = true;
  bool _tripReminders = true;
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;
  String _selectedNotificationTime = '30 minutes';
  bool _isLoading = true;

  final List<String> _notificationTimes = [
    '5 minutes',
    '15 minutes',
    '30 minutes',
    '1 hour',
    '2 hours',
  ];

  @override
  void initState() {
    super.initState();
    _loadNotificationSettings();
  }

  Future<void> _loadNotificationSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final user = FirebaseAuth.instance.currentUser;
      
      if (user != null) {
        // Load from Firestore
        final doc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .get();
        
        if (doc.exists) {
          final data = doc.data()!;
          final notifications = data['notificationSettings'] as Map<String, dynamic>?;
          
          if (notifications != null) {
            setState(() {
              _pushNotifications = notifications['pushNotifications'] ?? true;
              _emailNotifications = notifications['emailNotifications'] ?? true;
              _smsNotifications = notifications['smsNotifications'] ?? false;
              _bookingAlerts = notifications['bookingAlerts'] ?? true;
              _promotionalNotifications = notifications['promotionalNotifications'] ?? false;
              _systemUpdates = notifications['systemUpdates'] ?? true;
              _driverLocationUpdates = notifications['driverLocationUpdates'] ?? true;
              _paymentNotifications = notifications['paymentNotifications'] ?? true;
              _tripReminders = notifications['tripReminders'] ?? true;
              _soundEnabled = notifications['soundEnabled'] ?? true;
              _vibrationEnabled = notifications['vibrationEnabled'] ?? true;
              _selectedNotificationTime = notifications['notificationTime'] ?? '30 minutes';
            });
          }
        }
      }
      
      // Also load local preferences
      setState(() {
        _pushNotifications = prefs.getBool('pushNotifications') ?? _pushNotifications;
        _soundEnabled = prefs.getBool('soundEnabled') ?? _soundEnabled;
        _vibrationEnabled = prefs.getBool('vibrationEnabled') ?? _vibrationEnabled;
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _saveNotificationSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final user = FirebaseAuth.instance.currentUser;
      
      // Save to SharedPreferences for local use
      await prefs.setBool('pushNotifications', _pushNotifications);
      await prefs.setBool('soundEnabled', _soundEnabled);
      await prefs.setBool('vibrationEnabled', _vibrationEnabled);
      
      // Save to Firestore for cross-device sync
      if (user != null) {
        final notificationSettings = {
          'pushNotifications': _pushNotifications,
          'emailNotifications': _emailNotifications,
          'smsNotifications': _smsNotifications,
          'bookingAlerts': _bookingAlerts,
          'promotionalNotifications': _promotionalNotifications,
          'systemUpdates': _systemUpdates,
          'driverLocationUpdates': _driverLocationUpdates,
          'paymentNotifications': _paymentNotifications,
          'tripReminders': _tripReminders,
          'soundEnabled': _soundEnabled,
          'vibrationEnabled': _vibrationEnabled,
          'notificationTime': _selectedNotificationTime,
        };
        
        await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .update({
          'notificationSettings': notificationSettings,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Notification settings saved successfully'),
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

  Widget _buildSwitchTile({
    required String title,
    String? subtitle,
    required bool value,
    required Function(bool) onChanged,
    IconData? icon,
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
            ? Icon(icon, color: Color(0xFF1E40AF))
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
          title: Text('Notification Settings'),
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
        title: Text('Notification Settings'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        actions: [
          TextButton(
            onPressed: _saveNotificationSettings,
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
            _buildSectionHeader('General Notifications'),
            
            _buildSwitchTile(
              title: 'Push Notifications',
              subtitle: 'Receive notifications on this device',
              value: _pushNotifications,
              onChanged: (value) {
                setState(() {
                  _pushNotifications = value;
                });
              },
              icon: Icons.notifications,
            ),
            
            _buildSwitchTile(
              title: 'Email Notifications',
              subtitle: 'Receive notifications via email',
              value: _emailNotifications,
              onChanged: (value) {
                setState(() {
                  _emailNotifications = value;
                });
              },
              icon: Icons.email,
            ),
            
            _buildSwitchTile(
              title: 'SMS Notifications',
              subtitle: 'Receive important updates via SMS',
              value: _smsNotifications,
              onChanged: (value) {
                setState(() {
                  _smsNotifications = value;
                });
              },
              icon: Icons.sms,
            ),

            _buildSectionHeader('Trip Notifications'),
            
            _buildSwitchTile(
              title: 'Booking Alerts',
              subtitle: 'Notifications about booking confirmations',
              value: _bookingAlerts,
              onChanged: (value) {
                setState(() {
                  _bookingAlerts = value;
                });
              },
              icon: Icons.book_online,
            ),
            
            _buildSwitchTile(
              title: 'Driver Location Updates',
              subtitle: 'Real-time driver location notifications',
              value: _driverLocationUpdates,
              onChanged: (value) {
                setState(() {
                  _driverLocationUpdates = value;
                });
              },
              icon: Icons.location_on,
            ),
            
            _buildSwitchTile(
              title: 'Trip Reminders',
              subtitle: 'Reminders before scheduled trips',
              value: _tripReminders,
              onChanged: (value) {
                setState(() {
                  _tripReminders = value;
                });
              },
              icon: Icons.access_time,
            ),
            
            Card(
              margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ListTile(
                leading: Icon(Icons.schedule, color: Color(0xFF1E40AF)),
                title: Text(
                  'Trip Reminder Time',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('How early to remind you about trips'),
                trailing: DropdownButton<String>(
                  value: _selectedNotificationTime,
                  onChanged: _tripReminders
                      ? (String? newValue) {
                          if (newValue != null) {
                            setState(() {
                              _selectedNotificationTime = newValue;
                            });
                          }
                        }
                      : null,
                  items: _notificationTimes.map((String time) {
                    return DropdownMenuItem<String>(
                      value: time,
                      child: Text(time),
                    );
                  }).toList(),
                ),
              ),
            ),

            _buildSectionHeader('Financial Notifications'),
            
            _buildSwitchTile(
              title: 'Payment Notifications',
              subtitle: 'Notifications about payments and receipts',
              value: _paymentNotifications,
              onChanged: (value) {
                setState(() {
                  _paymentNotifications = value;
                });
              },
              icon: Icons.payment,
            ),
            
            _buildSwitchTile(
              title: 'Promotional Notifications',
              subtitle: 'Special offers and discounts',
              value: _promotionalNotifications,
              onChanged: (value) {
                setState(() {
                  _promotionalNotifications = value;
                });
              },
              icon: Icons.local_offer,
            ),

            _buildSectionHeader('System Notifications'),
            
            _buildSwitchTile(
              title: 'System Updates',
              subtitle: 'App updates and maintenance notices',
              value: _systemUpdates,
              onChanged: (value) {
                setState(() {
                  _systemUpdates = value;
                });
              },
              icon: Icons.system_update,
            ),

            _buildSectionHeader('Sound & Vibration'),
            
            _buildSwitchTile(
              title: 'Sound',
              subtitle: 'Play sound for notifications',
              value: _soundEnabled,
              onChanged: (value) {
                setState(() {
                  _soundEnabled = value;
                });
              },
              icon: Icons.volume_up,
            ),
            
            _buildSwitchTile(
              title: 'Vibration',
              subtitle: 'Vibrate for notifications',
              value: _vibrationEnabled,
              onChanged: (value) {
                setState(() {
                  _vibrationEnabled = value;
                });
              },
              icon: Icons.vibration,
            ),

            SizedBox(height: 32),
            
            // Test Notification Button
            Card(
              margin: EdgeInsets.all(16),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  children: [
                    Icon(
                      Icons.notifications_active,
                      size: 48,
                      color: Color(0xFF1E40AF),
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Test Notifications',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Send a test notification to verify your settings',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.grey[600],
                      ),
                    ),
                    SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _pushNotifications
                          ? () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Test notification sent!'),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF1E40AF),
                        foregroundColor: Colors.white,
                      ),
                      child: Text('Send Test Notification'),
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