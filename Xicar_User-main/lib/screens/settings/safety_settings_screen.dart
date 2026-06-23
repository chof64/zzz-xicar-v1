import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../services/theme_service.dart';

class SafetySettingsScreen extends StatefulWidget {
  const SafetySettingsScreen({super.key});

  @override
  State<SafetySettingsScreen> createState() => _SafetySettingsScreenState();
}

class _SafetySettingsScreenState extends State<SafetySettingsScreen> {
  bool _audioProtectionEnabled = false;
  List<Map<String, String>> _emergencyContacts = [];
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
      // Load audio protection setting from Users doc
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      // Load emergency contacts from EmergencyContacts collection (same as Safety Hub)
      final contactsDoc = await FirebaseFirestore.instance
          .collection('EmergencyContacts')
          .doc(user.uid)
          .get();

      if (mounted) {
        final userData = userDoc.exists ? userDoc.data()! : {};
        final contacts = contactsDoc.exists
            ? (contactsDoc.data()?['contacts'] as List<dynamic>? ?? [])
            : [];

        setState(() {
          _audioProtectionEnabled = userData['audioProtectionEnabled'] ?? false;
          final parsed = contacts
              .map((c) => Map<String, String>.from({
                    'name': (c['name'] ?? '').toString(),
                    'phone': (c['phone'] ?? '').toString(),
                    'relationship': (c['relationship'] ?? '').toString(),
                  }))
              .toList();
          // Dedupe by normalized phone (keep first occurrence)
          final seen = <String>{};
          _emergencyContacts = parsed.where((c) {
            final digits = (c['phone'] ?? '').replaceAll(RegExp(r'[^0-9]'), '');
            if (digits.isEmpty) return true;
            if (seen.contains(digits)) return false;
            seen.add(digits);
            return true;
          }).toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveContactsToFirestore() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      // Save to EmergencyContacts collection (same as Safety Hub uses)
      await FirebaseFirestore.instance
          .collection('EmergencyContacts')
          .doc(user.uid)
          .set({
        'userId': user.uid,
        'contacts': _emergencyContacts.map((c) => {
          'name': c['name'],
          'phone': c['phone'],
          'relationship': c['relationship'],
        }).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save. Please try again.'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _saveAudioSetting() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update({
        'audioProtectionEnabled': _audioProtectionEnabled,
      });
    } catch (e) {
    }
  }

  Future<void> _toggleAudioProtection(bool value) async {
    if (value) {
      // Show consent modal first
      final accepted = await _showAudioConsentModal();
      if (accepted != true) return;

      // Request microphone permission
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
                  child: Text('Open Settings', style: TextStyle(color: ThemeService.primary)),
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
            // Drag handle
            Container(
              width: 40, height: 4,
              margin: EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Shield icon
            Container(
              width: 64, height: 64,
              decoration: BoxDecoration(
                color: Color(0xFF1E88E5).withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.mic_rounded, size: 32, color: Color(0xFF1E88E5)),
            ),
            SizedBox(height: 16),
            Text(
              'Audio Protection',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Colors.black87),
            ),
            SizedBox(height: 8),
            Text(
              'Your safety is our priority',
              style: TextStyle(fontSize: 14, color: Colors.grey[600]),
            ),
            SizedBox(height: 20),
            // Info items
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
              'Audio will automatically record during your ride and stop when the trip ends.',
            ),
            _buildConsentItem(
              Icons.delete_outline_rounded,
              'Auto Deleted',
              'Recordings with no incidents are automatically deleted after 30 days.',
            ),
            SizedBox(height: 24),
            // Enable button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFF1E88E5),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text('I Understand, Enable', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
            SizedBox(height: 12),
            // Cancel
            GestureDetector(
              onTap: () => Navigator.pop(context, false),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Cancel', style: TextStyle(fontSize: 15, color: Colors.grey[600], fontWeight: FontWeight.w500)),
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
              color: Color(0xFF1E88E5).withOpacity(0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: Color(0xFF1E88E5)),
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

  void _showAddContactSheet({int? editIndex}) {
    final nameController = TextEditingController(
      text: editIndex != null ? _emergencyContacts[editIndex]['name'] : '',
    );
    final phoneController = TextEditingController(
      text: editIndex != null ? _emergencyContacts[editIndex]['phone'] : '',
    );
    String selectedRelationship = editIndex != null
        ? _emergencyContacts[editIndex]['relationship'] ?? 'Family'
        : 'Family';
    String? errorText;

    final relationships = ['Family', 'Friend', 'Partner', 'Parent', 'Sibling', 'Other'];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                padding: EdgeInsets.fromLTRB(24, 12, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Handle bar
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
                    SizedBox(height: 20),
                    Text(
                      editIndex != null ? 'Edit Contact' : 'Add Emergency Contact',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1D26),
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'This person will be notified in case of an emergency during your ride.',
                      style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                    ),
                    SizedBox(height: 24),

                    // Name field
                    Text('Full Name', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey[700])),
                    SizedBox(height: 8),
                    TextField(
                      controller: nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        hintText: 'e.g. Juan Dela Cruz',
                        hintStyle: TextStyle(color: Colors.grey[400]),
                        filled: true,
                        fillColor: Color(0xFFF7F8FA),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey[200]!),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey[200]!),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: ThemeService.primary, width: 1.5),
                        ),
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                    ),
                    SizedBox(height: 16),

                    // Phone field
                    Text('Phone Number', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey[700])),
                    SizedBox(height: 8),
                    TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        hintText: 'e.g. 09171234567',
                        hintStyle: TextStyle(color: Colors.grey[400]),
                        filled: true,
                        fillColor: Color(0xFFF7F8FA),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey[200]!),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey[200]!),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: ThemeService.primary, width: 1.5),
                        ),
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                    ),
                    SizedBox(height: 16),

                    // Relationship
                    Text('Relationship', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey[700])),
                    SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: relationships.map((r) {
                        final isSelected = selectedRelationship == r;
                        return GestureDetector(
                          onTap: () => setSheetState(() => selectedRelationship = r),
                          child: Container(
                            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(
                              color: isSelected ? ThemeService.primary : Color(0xFFF7F8FA),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isSelected ? ThemeService.primary : Colors.grey[300]!,
                              ),
                            ),
                            child: Text(
                              r,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: isSelected ? Colors.white : Colors.grey[700],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    SizedBox(height: 28),

                    // Inline error banner (shown above Save button)
                    if (errorText != null) ...[
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Color(0xFFFECACA)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline_rounded,
                                size: 18, color: Color(0xFFDC2626)),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                errorText!,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF991B1B),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 14),
                    ],

                    // Save button
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: () {
                          final name = nameController.text.trim();
                          final phone = phoneController.text.trim();
                          if (name.isEmpty || phone.isEmpty) {
                            setSheetState(() => errorText =
                                'Please fill in name and phone number.');
                            return;
                          }

                          String normalizePhone(String p) =>
                              p.replaceAll(RegExp(r'[^0-9]'), '');
                          String normalizeName(String n) =>
                              n.trim().toLowerCase().replaceAll(
                                  RegExp(r'\s+'), ' ');

                          final newPhoneDigits = normalizePhone(phone);
                          final newNameNorm = normalizeName(name);

                          // Duplicate phone
                          final phoneDupIndex = _emergencyContacts.indexWhere(
                            (c) =>
                                normalizePhone(c['phone'] ?? '') ==
                                newPhoneDigits,
                          );
                          if (phoneDupIndex != -1 &&
                              phoneDupIndex != editIndex) {
                            setSheetState(() => errorText =
                                'This phone number is already in your contacts.');
                            return;
                          }

                          // Duplicate name
                          final nameDupIndex = _emergencyContacts.indexWhere(
                            (c) =>
                                normalizeName(c['name'] ?? '') == newNameNorm,
                          );
                          if (nameDupIndex != -1 &&
                              nameDupIndex != editIndex) {
                            setSheetState(() => errorText =
                                'A contact with this name already exists.');
                            return;
                          }

                          final contact = {
                            'name': name,
                            'phone': phone,
                            'relationship': selectedRelationship,
                          };

                          setState(() {
                            if (editIndex != null) {
                              _emergencyContacts[editIndex] = contact;
                            } else {
                              _emergencyContacts.add(contact);
                            }
                          });
                          _saveContactsToFirestore();
                          Navigator.pop(context);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ThemeService.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          editIndex != null ? 'Save Changes' : 'Add Contact',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _deleteContact(int index) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Remove Contact'),
        content: Text('Remove ${_emergencyContacts[index]['name']} from your emergency contacts?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: Colors.grey[600])),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() => _emergencyContacts.removeAt(index));
              _saveContactsToFirestore();
            },
            child: Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Safety'),
        backgroundColor: ThemeService.primary,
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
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
                                    'Manage your safety preferences and emergency contacts',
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
                      ],
                    ),
                  ),

                  SizedBox(height: 28),

                  // Emergency Contacts Section
                  Row(
                    children: [
                      Icon(Icons.contacts_rounded, size: 18, color: Colors.grey[600]),
                      SizedBox(width: 8),
                      Text(
                        'Emergency Contacts',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey[700],
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 6),
                  Text(
                    'These contacts will be notified when you trigger an Emergency SOS during a ride.',
                    style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                  ),
                  SizedBox(height: 12),

                  // Contacts list
                  if (_emergencyContacts.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(vertical: 32),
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
                          Icon(Icons.person_add_alt_1_rounded, size: 40, color: Colors.grey[300]),
                          SizedBox(height: 10),
                          Text(
                            'No emergency contacts yet',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: Colors.grey[500],
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Add someone who can be reached in an emergency',
                            style: TextStyle(fontSize: 12, color: Colors.grey[400]),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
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
                          for (int i = 0; i < _emergencyContacts.length; i++) ...[
                            _buildContactTile(i),
                            if (i < _emergencyContacts.length - 1)
                              Divider(height: 1, color: Colors.grey[100], indent: 68, endIndent: 16),
                          ],
                        ],
                      ),
                    ),

                  SizedBox(height: 12),

                  // Add contact button
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () => _showAddContactSheet(),
                      icon: Icon(Icons.add_rounded, size: 20),
                      label: Text(
                        'Add Emergency Contact',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ThemeService.primary,
                        side: BorderSide(color: ThemeService.primary.withOpacity(0.4), width: 1.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),

                  SizedBox(height: 32),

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
                                    ? ThemeService.primary.withOpacity(0.1)
                                    : Colors.grey[100],
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                Icons.graphic_eq_rounded,
                                color: _audioProtectionEnabled ? ThemeService.primary : Colors.grey[400],
                                size: 22,
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Record Audio During Rides',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF1A1D26),
                                    ),
                                  ),
                                  SizedBox(height: 3),
                                  Text(
                                    'When enabled, audio will be recorded during your rides for safety purposes.',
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
                              activeTrackColor: ThemeService.primary,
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

  Widget _buildContactTile(int index) {
    final contact = _emergencyContacts[index];
    final relationshipColors = {
      'Family': Colors.blue,
      'Friend': Colors.green,
      'Partner': Colors.pink,
      'Parent': Colors.purple,
      'Sibling': Colors.orange,
      'Other': Colors.grey,
    };
    final color = relationshipColors[contact['relationship']] ?? Colors.grey;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _showAddContactSheet(editIndex: index),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(
                    (contact['name'] ?? 'U')[0].toUpperCase(),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact['name'] ?? '',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1A1D26),
                      ),
                    ),
                    SizedBox(height: 2),
                    Row(
                      children: [
                        Text(
                          contact['phone'] ?? '',
                          style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                        ),
                        SizedBox(width: 8),
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            contact['relationship'] ?? '',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => _deleteContact(index),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.red[50],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.delete_outline_rounded, size: 16, color: Colors.red[400]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
