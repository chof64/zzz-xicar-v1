import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:permission_handler/permission_handler.dart';

class DriverSafetySettingsScreen extends StatefulWidget {
  const DriverSafetySettingsScreen({super.key});

  @override
  State<DriverSafetySettingsScreen> createState() => _DriverSafetySettingsScreenState();
}

class _DriverSafetySettingsScreenState extends State<DriverSafetySettingsScreen> {
  bool _audioProtectionEnabled = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSafetySettings();
  }

  Future<void> _loadSafetySettings() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final riderDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .get();

      if (mounted) {
        final data = riderDoc.exists ? riderDoc.data()! : {};
        setState(() {
          _audioProtectionEnabled = data['audioProtectionEnabled'] ?? false;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveAudioSetting() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .update({
        'audioProtectionEnabled': _audioProtectionEnabled,
      });
    } catch (e) {
    }
  }

  Future<void> _toggleAudioProtection(bool value) async {
    if (value) {
      final accepted = await _showAudioConsentModal();
      if (accepted != true) return;

      final status = await Permission.microphone.request();
      if (status.isGranted) {
        setState(() => _audioProtectionEnabled = true);
        await _saveAudioSetting();
      } else if (status.isPermanentlyDenied) {
        if (mounted) {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text('Microphone Permission Required'),
              content: Text(
                'Audio Protection needs microphone access.\n\nWhen Settings opens, look for "Microphone" and turn it ON.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Cancel', style: TextStyle(color: Colors.grey[600])),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    openAppSettings();
                  },
                  child: Text('Open Settings', style: TextStyle(color: Color(0xFF1E40AF))),
                ),
              ],
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Microphone permission is required for Audio Protection'),
              backgroundColor: Colors.orange[700],
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } else {
      setState(() => _audioProtectionEnabled = false);
      await _saveAudioSetting();
    }
  }

  Future<bool?> _showAudioConsentModal() {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: EdgeInsets.fromLTRB(24, 8, 24, MediaQuery.of(context).padding.bottom + 24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 4,
              margin: EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // 🔥 TOP ACTION BAR — X (cancel) on left, ✓ (enable) on right.
            // Placed at the top so drivers can always reach it even when
            // their phone's bottom system navigation bar is open.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _ConsentTopButton(
                  icon: Icons.close_rounded,
                  color: Colors.grey[700]!,
                  bg: Colors.grey[100]!,
                  tooltip: 'Cancel',
                  onTap: () => Navigator.pop(context, false),
                ),
                Text(
                  'Audio Protection',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                ),
                _ConsentTopButton(
                  icon: Icons.check_rounded,
                  color: Colors.white,
                  bg: Color(0xFF1E40AF),
                  tooltip: 'I Understand, Enable',
                  onTap: () => Navigator.pop(context, true),
                ),
              ],
            ),
            SizedBox(height: 16),
            Container(
              width: 64, height: 64,
              decoration: BoxDecoration(
                color: Color(0xFF1E40AF).withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.mic_rounded, size: 32, color: Color(0xFF1E40AF)),
            ),
            SizedBox(height: 12),
            Text(
              'Your safety is our priority',
              style: TextStyle(fontSize: 14, color: Colors.grey[600]),
            ),
            SizedBox(height: 20),
            _buildConsentItem(
              Icons.lock_rounded,
              'Stored Securely',
              'Audio recordings are encrypted and stored securely on our servers.',
            ),
            _buildConsentItem(
              Icons.support_agent_rounded,
              'Staff Review',
              'Our safety team may review recordings to investigate reported incidents.',
            ),
            _buildConsentItem(
              Icons.receipt_long_rounded,
              'Linked to Your Trip',
              'Each recording is saved with the booking ID, passenger details, and driver details for reference.',
            ),
            _buildConsentItem(
              Icons.timer_rounded,
              'Auto Recording',
              'Audio will automatically record during your trips and stop when the trip ends.',
            ),
            _buildConsentItem(
              Icons.delete_outline_rounded,
              'Auto Deleted',
              'Recordings with no incidents are automatically deleted after 30 days.',
            ),
            SizedBox(height: 8),
            Text(
              'Tap the ✓ above to enable, or ✕ to cancel.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[500],
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConsentItem(IconData icon, String title, String description) {
    return Padding(
      padding: EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              color: Color(0xFF1E40AF).withOpacity(0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: Color(0xFF1E40AF)),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.black87)),
                SizedBox(height: 2),
                Text(description, style: TextStyle(fontSize: 12.5, color: Colors.grey[600], height: 1.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Safety Settings'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      backgroundColor: Color(0xFFF7F8FA),
      body: _isLoading
          ? Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Safety header card
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF0D47A1), Color(0xFF1565C0)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0xFF0D47A1).withOpacity(0.3),
                          blurRadius: 16,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.shield_rounded, color: Colors.white, size: 24),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Your Safety Matters',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Manage your safety preferences for a safer driving experience',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.white.withOpacity(0.8),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 28),

                  // Audio Protection Section
                  Row(
                    children: [
                      Icon(Icons.mic_rounded, size: 18, color: Colors.grey[600]),
                      SizedBox(width: 8),
                      Text(
                        'Audio Protection',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey[700],
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),

                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 10,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: _audioProtectionEnabled
                                    ? Color(0xFF1E40AF).withOpacity(0.1)
                                    : Colors.grey[100],
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                Icons.graphic_eq_rounded,
                                color: _audioProtectionEnabled ? Color(0xFF1E40AF) : Colors.grey[400],
                                size: 22,
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Record Audio During Trips',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF1A1D26),
                                    ),
                                  ),
                                  SizedBox(height: 3),
                                  Text(
                                    'When enabled, audio will be recorded during your trips for safety purposes.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[500],
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: 8),
                            CupertinoSwitch(
                              value: _audioProtectionEnabled,
                              activeTrackColor: Color(0xFF1E40AF),
                              onChanged: (value) => _toggleAudioProtection(value),
                            ),
                          ],
                        ),
                        if (_audioProtectionEnabled) ...[
                          SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Color(0xFFF0F9FF),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Color(0xFFBAE6FD)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFF0284C7)),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Audio recordings are encrypted and stored securely. They can only be accessed by XICAR support when a safety report is filed.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF0369A1),
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  SizedBox(height: 32),
                ],
              ),
            ),
    );
  }
}

/// Circular icon button used for the top-bar Cancel (✕) and Enable (✓) actions
/// in the Audio Protection consent modal. Placed at the top so drivers can
/// always reach them, even when the phone's bottom system navigation bar is
/// open and would otherwise cover a bottom-anchored button.
class _ConsentTopButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color bg;
  final String tooltip;
  final VoidCallback onTap;

  const _ConsentTopButton({
    required this.icon,
    required this.color,
    required this.bg,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, color: color, size: 24),
          ),
        ),
      ),
    );
  }
}
