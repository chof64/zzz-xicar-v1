import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferencesPage extends StatefulWidget {
  const AppPreferencesPage({super.key});

  @override
  _AppPreferencesPageState createState() => _AppPreferencesPageState();
}

class _AppPreferencesPageState extends State<AppPreferencesPage> {
  String _selectedLanguage = 'English';
  String _selectedTheme = 'Blue';
  String _selectedCurrency = 'USD';
  String _selectedDistanceUnit = 'Miles';
  String _selectedMapStyle = 'Standard';
  bool _autoAcceptBookings = false;
  bool _showEarningsInRealtime = true;
  bool _enableHapticFeedback = true;
  bool _enableSounds = true;
  bool _enableAnimations = true;
  bool _saveDataUsage = false;
  bool _isLoading = true;

  final List<String> _languages = [
    'English',
    'Spanish',
    'French',
    'German',
    'Italian',
    'Portuguese',
    'Chinese',
    'Japanese',
    'Korean',
    'Arabic',
  ];

  final List<String> _themes = [
    'Blue',
    'Dark Blue',
    'Green',
    'Purple',
    'Orange',
    'Red',
  ];

  final List<String> _currencies = [
    'USD',
    'EUR',
    'GBP',
    'CAD',
    'AUD',
    'JPY',
    'CNY',
    'INR',
  ];

  final List<String> _distanceUnits = ['Miles', 'Kilometers'];
  final List<String> _mapStyles = ['Standard', 'Satellite', 'Hybrid', 'Terrain'];

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final user = FirebaseAuth.instance.currentUser;
      
      if (user != null) {
        final doc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .get();
        
        if (doc.exists) {
          final data = doc.data()!;
          final preferences = data['appPreferences'] as Map<String, dynamic>?;
          
          if (preferences != null) {
            setState(() {
              _selectedLanguage = preferences['language'] ?? 'English';
              _selectedTheme = preferences['theme'] ?? 'Blue';
              _selectedCurrency = preferences['currency'] ?? 'USD';
              _selectedDistanceUnit = preferences['distanceUnit'] ?? 'Miles';
              _selectedMapStyle = preferences['mapStyle'] ?? 'Standard';
              _autoAcceptBookings = preferences['autoAcceptBookings'] ?? false;
              _showEarningsInRealtime = preferences['showEarningsInRealtime'] ?? true;
              _enableHapticFeedback = preferences['enableHapticFeedback'] ?? true;
              _enableSounds = preferences['enableSounds'] ?? true;
              _enableAnimations = preferences['enableAnimations'] ?? true;
              _saveDataUsage = preferences['saveDataUsage'] ?? false;
            });
          }
        }
      }
      
      // Load local preferences as backup
      setState(() {
        _selectedLanguage = prefs.getString('language') ?? _selectedLanguage;
        _selectedTheme = prefs.getString('theme') ?? _selectedTheme;
        _enableSounds = prefs.getBool('enableSounds') ?? _enableSounds;
        _enableHapticFeedback = prefs.getBool('enableHapticFeedback') ?? _enableHapticFeedback;
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _savePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final user = FirebaseAuth.instance.currentUser;
      
      // Save to SharedPreferences for local use
      await prefs.setString('language', _selectedLanguage);
      await prefs.setString('theme', _selectedTheme);
      await prefs.setBool('enableSounds', _enableSounds);
      await prefs.setBool('enableHapticFeedback', _enableHapticFeedback);
      
      // Save to Firestore for cross-device sync
      if (user != null) {
        final appPreferences = {
          'language': _selectedLanguage,
          'theme': _selectedTheme,
          'currency': _selectedCurrency,
          'distanceUnit': _selectedDistanceUnit,
          'mapStyle': _selectedMapStyle,
          'autoAcceptBookings': _autoAcceptBookings,
          'showEarningsInRealtime': _showEarningsInRealtime,
          'enableHapticFeedback': _enableHapticFeedback,
          'enableSounds': _enableSounds,
          'enableAnimations': _enableAnimations,
          'saveDataUsage': _saveDataUsage,
        };
        
        await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .update({
          'appPreferences': appPreferences,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Preferences saved successfully'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error saving preferences: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _resetToDefault() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('Reset Preferences'),
          content: Text('Are you sure you want to reset all preferences to default values?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _selectedLanguage = 'English';
                  _selectedTheme = 'Blue';
                  _selectedCurrency = 'USD';
                  _selectedDistanceUnit = 'Miles';
                  _selectedMapStyle = 'Standard';
                  _autoAcceptBookings = false;
                  _showEarningsInRealtime = true;
                  _enableHapticFeedback = true;
                  _enableSounds = true;
                  _enableAnimations = true;
                  _saveDataUsage = false;
                });
                Navigator.pop(context);
                _savePreferences();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Color(0xFF1E40AF),
                foregroundColor: Colors.white,
              ),
              child: Text('Reset'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDropdownTile({
    required String title,
    String? subtitle,
    required String value,
    required List<String> options,
    required Function(String?) onChanged,
    IconData? icon,
  }) {
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: icon != null ? Icon(icon, color: Color(0xFF1E40AF)) : null,
        title: Text(
          title,
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: subtitle != null
            ? Text(subtitle, style: TextStyle(color: Colors.grey[600]))
            : null,
        trailing: DropdownButton<String>(
          value: value,
          onChanged: onChanged,
          items: options.map((String option) {
            return DropdownMenuItem<String>(
              value: option,
              child: Text(option),
            );
          }).toList(),
        ),
      ),
    );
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
          title: Text('App Preferences'),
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
        title: Text('App Preferences'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: _resetToDefault,
            icon: Icon(Icons.refresh),
            tooltip: 'Reset to Default',
          ),
          TextButton(
            onPressed: _savePreferences,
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
            _buildSectionHeader('Language & Region'),
            
            _buildDropdownTile(
              title: 'Language',
              subtitle: 'App display language',
              value: _selectedLanguage,
              options: _languages,
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedLanguage = value;
                  });
                }
              },
              icon: Icons.language,
            ),
            
            _buildDropdownTile(
              title: 'Currency',
              subtitle: 'Display currency for pricing',
              value: _selectedCurrency,
              options: _currencies,
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedCurrency = value;
                  });
                }
              },
              icon: Icons.attach_money,
            ),
            
            _buildDropdownTile(
              title: 'Distance Unit',
              subtitle: 'Miles or kilometers',
              value: _selectedDistanceUnit,
              options: _distanceUnits,
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedDistanceUnit = value;
                  });
                }
              },
              icon: Icons.straighten,
            ),

            _buildSectionHeader('Appearance'),
            
            _buildDropdownTile(
              title: 'Theme Color',
              subtitle: 'App color scheme',
              value: _selectedTheme,
              options: _themes,
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedTheme = value;
                  });
                }
              },
              icon: Icons.palette,
            ),
            
            _buildDropdownTile(
              title: 'Map Style',
              subtitle: 'Map display style',
              value: _selectedMapStyle,
              options: _mapStyles,
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedMapStyle = value;
                  });
                }
              },
              icon: Icons.map,
            ),
            
            _buildSwitchTile(
              title: 'Enable Animations',
              subtitle: 'Smooth transitions and effects',
              value: _enableAnimations,
              onChanged: (value) {
                setState(() {
                  _enableAnimations = value;
                });
              },
              icon: Icons.animation,
            ),

            _buildSectionHeader('Behavior'),
            
            _buildSwitchTile(
              title: 'Auto Accept Bookings',
              subtitle: 'Automatically accept ride requests',
              value: _autoAcceptBookings,
              onChanged: (value) {
                setState(() {
                  _autoAcceptBookings = value;
                });
              },
              icon: Icons.auto_awesome,
            ),
            
            _buildSwitchTile(
              title: 'Show Real-time Earnings',
              subtitle: 'Display earnings updates immediately',
              value: _showEarningsInRealtime,
              onChanged: (value) {
                setState(() {
                  _showEarningsInRealtime = value;
                });
              },
              icon: Icons.trending_up,
            ),

            _buildSectionHeader('Interaction'),
            
            _buildSwitchTile(
              title: 'Haptic Feedback',
              subtitle: 'Vibration for button presses',
              value: _enableHapticFeedback,
              onChanged: (value) {
                setState(() {
                  _enableHapticFeedback = value;
                });
              },
              icon: Icons.vibration,
            ),
            
            _buildSwitchTile(
              title: 'Sound Effects',
              subtitle: 'Audio feedback for actions',
              value: _enableSounds,
              onChanged: (value) {
                setState(() {
                  _enableSounds = value;
                });
              },
              icon: Icons.volume_up,
            ),

            _buildSectionHeader('Data & Performance'),
            
            _buildSwitchTile(
              title: 'Save Data Usage',
              subtitle: 'Reduce data consumption',
              value: _saveDataUsage,
              onChanged: (value) {
                setState(() {
                  _saveDataUsage = value;
                });
              },
              icon: Icons.data_usage,
            ),

            SizedBox(height: 32),
            
            // App Info Card
            Card(
              margin: EdgeInsets.all(16),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  children: [
                    Icon(
                      Icons.info,
                      size: 48,
                      color: Color(0xFF1E40AF),
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Xicar Rider',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Version 1.0.0',
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Your preferences are automatically synced across all your devices.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 14,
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