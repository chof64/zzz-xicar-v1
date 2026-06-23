import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:io';

class HelpSupportPage extends StatefulWidget {
  const HelpSupportPage({super.key});

  @override
  _HelpSupportPageState createState() => _HelpSupportPageState();
}

class _HelpSupportPageState extends State<HelpSupportPage> {
  final List<Map<String, dynamic>> _faqItems = [
    {
      'question': 'How do I go online to accept bookings?',
      'answer': 'Toggle the Online switch at the top of your home screen. Make sure you have location services enabled and sufficient wallet balance.',
    },
    {
      'question': 'Can I cancel a booking after accepting it?',
      'answer': 'Yes, but frequent cancellations may affect your rating and acceptance rate. Only cancel if absolutely necessary.',
    },
    {
      'question': 'How do I update my vehicle information?',
      'answer': 'Go to Settings > My Documents to update your vehicle details, license plate, and other required information.',
    },
    {
      'question': 'What if a passenger leaves something in my vehicle?',
      'answer': 'Report the found item through the Lost Items section. We\'ll help you return it to the passenger.',
    },
    {
      'question': 'How do I rate a passenger?',
      'answer': 'After completing a trip, you\'ll be prompted to rate the passenger and provide feedback about your experience.',
    },
    {
      'question': 'What should I do if I feel unsafe during a ride?',
      'answer': 'Use the emergency button in the app or call 911 directly. Your safety is our top priority.',
    },
    {
      'question': 'How do I withdraw my earnings?',
      'answer': 'Go to Earnings > Wallet tab, then tap "Request Payout". Minimum withdrawal is ₱100.',
    },
    {
      'question': 'How are fares calculated?',
      'answer': 'Fares include base fare, distance charges, time charges, and any applicable fees. For cash rides, booking fees are deducted from your wallet.',
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Help & Support'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Contact Options
            Container(
              width: double.infinity,
              margin: EdgeInsets.all(16),
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.support_agent,
                        size: 48,
                        color: Color(0xFF1E40AF),
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Need Help?',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'We\'re here to help you 24/7',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.grey[600],
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Quick Actions
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Quick Actions',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E40AF),
                    ),
                  ),
                  SizedBox(height: 12),
                  _buildActionTile(
                    icon: Icons.report_problem,
                    title: 'Report an Issue',
                    subtitle: 'Report problems with passengers or app',
                    onTap: _reportIssue,
                  ),
                  _buildActionTile(
                    icon: Icons.luggage,
                    title: 'Found Items',
                    subtitle: 'Report items left by passengers',
                    onTap: _reportLostItem,
                  ),
                  _buildActionTile(
                    icon: Icons.receipt,
                    title: 'Trip Issues',
                    subtitle: 'Fare disputes and trip problems',
                    onTap: _reportTripIssue,
                  ),
                  _buildActionTile(
                    icon: Icons.confirmation_number,
                    title: 'My Tickets',
                    subtitle: 'View all your submitted tickets',
                    onTap: _viewTickets,
                  ),
                ],
              ),
            ),

            SizedBox(height: 24),

            // FAQ Section
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Frequently Asked Questions',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E40AF),
                    ),
                  ),
                  SizedBox(height: 12),
                  ListView.builder(
                    shrinkWrap: true,
                    physics: NeverScrollableScrollPhysics(),
                    itemCount: _faqItems.length,
                    itemBuilder: (context, index) {
                      return _buildFAQItem(_faqItems[index]);
                    },
                  ),
                ],
              ),
            ),

            SizedBox(height: 32),

            // Emergency Contact
            Container(
              width: double.infinity,
              margin: EdgeInsets.all(16),
              child: Card(
                color: Colors.red[50],
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.emergency,
                        size: 40,
                        color: Colors.red,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Emergency',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'In case of emergency during a ride, call 911 or use the emergency button in the app.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.red[700],
                        ),
                      ),
                      SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: _callEmergency,
                        icon: Icon(Icons.phone),
                        label: Text('Call 911'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(icon, color: Color(0xFF1E40AF)),
        title: Text(
          title,
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(subtitle),
        trailing: Icon(Icons.arrow_forward_ios, size: 16),
        onTap: onTap,
      ),
    );
  }

  Widget _buildFAQItem(Map<String, dynamic> item) {
    return Card(
      margin: EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        leading: Icon(Icons.help_outline, color: Color(0xFF1E40AF)),
        title: Text(
          item['question'],
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        children: [
          Padding(
            padding: EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                item['answer'],
                style: TextStyle(
                  color: Colors.grey[700],
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _callEmergency() async {
    final Uri emergencyUri = Uri(scheme: 'tel', path: '911');
    if (await canLaunchUrl(emergencyUri)) {
      await launchUrl(emergencyUri);
    }
  }

  void _reportIssue() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => ReportIssuePage()),
    );
  }

  void _reportLostItem() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => FoundItemPage()),
    );
  }

  void _reportTripIssue() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => TripIssuePage()),
    );
  }

  void _viewTickets() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => MyTicketsPage()),
    );
  }
}

class ReportIssuePage extends StatefulWidget {
  const ReportIssuePage({super.key});

  @override
  _ReportIssuePageState createState() => _ReportIssuePageState();
}

class _ReportIssuePageState extends State<ReportIssuePage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _descriptionController = TextEditingController();
  String _selectedCategory = 'Passenger Issue';
  bool _isSubmitting = false;
  Map<String, dynamic>? _selectedRide;
  final List<File> _attachedPhotos = [];
  final ImagePicker _picker = ImagePicker();

  final Map<String, IconData> _categoryIcons = {
    'Passenger Issue': Icons.person_off,
    'App Problem': Icons.bug_report,
    'Payment/Earnings Issue': Icons.account_balance_wallet,
    'Safety Concern': Icons.shield,
    'Vehicle Issue': Icons.directions_car,
    'Route/Navigation Problem': Icons.wrong_location,
    'Account Issue': Icons.manage_accounts,
    'Other': Icons.more_horiz,
  };

  final List<String> _categories = [
    'Passenger Issue',
    'App Problem',
    'Payment/Earnings Issue',
    'Safety Concern',
    'Vehicle Issue',
    'Route/Navigation Problem',
    'Account Issue',
    'Other',
  ];

  Future<List<String>> _uploadPhotos(String userId, String reportId) async {
    List<String> urls = [];
    for (int i = 0; i < _attachedPhotos.length; i++) {
      final ref = FirebaseStorage.instance
          .ref()
          .child('driver_tickets')
          .child(userId)
          .child(reportId)
          .child('photo_$i.jpg');
      await ref.putFile(_attachedPhotos[i]);
      urls.add(await ref.getDownloadURL());
    }
    return urls;
  }

  Future<void> _pickPhoto() async {
    if (_attachedPhotos.length >= 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Maximum 3 photos allowed'), backgroundColor: Colors.orange),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Color(0xFF1E40AF).withOpacity(0.1), shape: BoxShape.circle),
                  child: Icon(Icons.camera_alt, color: Color(0xFF1E40AF)),
                ),
                title: Text('Take a Photo'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final XFile? photo = await _picker.pickImage(source: ImageSource.camera, imageQuality: 70);
                  if (photo != null) setState(() => _attachedPhotos.add(File(photo.path)));
                },
              ),
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Color(0xFF1E40AF).withOpacity(0.1), shape: BoxShape.circle),
                  child: Icon(Icons.photo_library, color: Color(0xFF1E40AF)),
                ),
                title: Text('Choose from Gallery'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final XFile? photo = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
                  if (photo != null) setState(() => _attachedPhotos.add(File(photo.path)));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showRidePicker() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          expand: false,
          builder: (context, scrollController) {
            return Column(
              children: [
                // Handle bar
                Container(
                  margin: EdgeInsets.only(top: 12, bottom: 8),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.history, color: Color(0xFF1E40AF)),
                      SizedBox(width: 10),
                      Text('Select the Ride', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                Divider(),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('bookings')
                        .where('riderId', isEqualTo: user.uid)
                        .where('status', whereIn: ['completed', 'cancelled'])
                        .orderBy('completedAt', descending: true)
                        .limit(20)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)));
                      }
                      if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.directions_car_outlined, size: 48, color: Colors.grey[400]),
                              SizedBox(height: 12),
                              Text('No recent rides found', style: TextStyle(color: Colors.grey[500])),
                            ],
                          ),
                        );
                      }

                      return ListView.builder(
                        controller: scrollController,
                        itemCount: snapshot.data!.docs.length,
                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        itemBuilder: (context, index) {
                          final doc = snapshot.data!.docs[index];
                          final data = doc.data() as Map<String, dynamic>;
                          data['bookingId'] = doc.id;

                          final completedAt = (data['completedAt'] as Timestamp?)?.toDate();
                          final dateStr = completedAt != null
                              ? '${completedAt.day}/${completedAt.month}/${completedAt.year} ${completedAt.hour.toString().padLeft(2, '0')}:${completedAt.minute.toString().padLeft(2, '0')}'
                              : 'Unknown date';
                          final status = data['status'] ?? 'unknown';
                          final isSelected = _selectedRide?['bookingId'] == doc.id;

                          return GestureDetector(
                            onTap: () {
                              setState(() => _selectedRide = data);
                              Navigator.pop(ctx);
                            },
                            child: Container(
                              margin: EdgeInsets.symmetric(vertical: 4),
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isSelected ? Color(0xFF1E40AF).withOpacity(0.05) : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected ? Color(0xFF1E40AF) : Colors.grey[200]!,
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Date & Status row
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.calendar_today, size: 14, color: Colors.grey[500]),
                                          SizedBox(width: 6),
                                          Text(dateStr, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                                        ],
                                      ),
                                      Container(
                                        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: status == 'completed' ? Colors.green[50] : Colors.red[50],
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          status.toString().toUpperCase(),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: status == 'completed' ? Colors.green[700] : Colors.red[700],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 10),
                                  // Passenger
                                  Row(
                                    children: [
                                      Icon(Icons.person, size: 16, color: Color(0xFF1E40AF)),
                                      SizedBox(width: 6),
                                      Text(
                                        data['userName'] ?? 'Unknown Passenger',
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                      ),
                                      Spacer(),
                                      Text(
                                        '₱${(data['fare'] ?? 0.0).toStringAsFixed(2)}',
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 8),
                                  // Pickup
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.circle, size: 10, color: Colors.green),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          data['pickupLocation'] ?? 'Unknown pickup',
                                          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 4),
                                  // Destination
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.circle, size: 10, color: Colors.red),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          data['destination'] ?? 'Unknown destination',
                                          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _submitReport() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedCategory == 'Passenger Issue' && _selectedRide == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please select the ride related to this issue'), backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        // Fetch driver profile from Firestore
        final driverDoc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .get();
        final driverData = driverDoc.data() ?? {};

        // Ensure the driver's DriverTickets document exists with their profile
        final driverTicketRef = FirebaseFirestore.instance
            .collection('DriverTickets')
            .doc(user.uid);

        await driverTicketRef.set({
          'driverId': user.uid,
          'driverName': '${driverData['firstName'] ?? ''} ${driverData['lastName'] ?? ''}'.trim(),
          'driverEmail': driverData['email'] ?? user.email ?? '',
          'driverPhone': driverData['phone'] ?? '',
          'driverProfileImage': driverData['profileImage'] ?? '',
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        // Create the report as a sub-document
        final reportData = {
          'category': _selectedCategory,
          'description': _descriptionController.text.trim(),
          'status': 'open',
          'createdAt': FieldValue.serverTimestamp(),
        };

        // Add ride details if Passenger Issue
        if (_selectedRide != null) {
          reportData['relatedBooking'] = {
            'bookingId': _selectedRide!['bookingId'],
            'passengerName': _selectedRide!['userName'] ?? 'Unknown',
            'pickupLocation': _selectedRide!['pickupLocation'] ?? '',
            'destination': _selectedRide!['destination'] ?? '',
            'fare': _selectedRide!['fare'] ?? 0.0,
            'rideStatus': _selectedRide!['status'] ?? '',
            'completedAt': _selectedRide!['completedAt'],
          };
        }

        final reportRef = await driverTicketRef.collection('reports').add(reportData);

        // Upload photos if any
        if (_attachedPhotos.isNotEmpty) {
          final photoUrls = await _uploadPhotos(user.uid, reportRef.id);
          await reportRef.update({'photos': photoUrls});
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Issue reported successfully. We\'ll get back to you soon!'),
            backgroundColor: Colors.green,
          ),
        );

        Navigator.pop(context);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error submitting report: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() {
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: Text('Report an Issue', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
                decoration: BoxDecoration(
                  color: Color(0xFF1E40AF),
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    Icon(Icons.report_problem_rounded, size: 48, color: Colors.white70),
                    SizedBox(height: 8),
                    Text(
                      'Let us know what went wrong',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 20),

              // Category Selection
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Select Issue Category',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                ),
              ),
              SizedBox(height: 12),
              SizedBox(
                height: 100,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _categories.length,
                  itemBuilder: (context, index) {
                    final cat = _categories[index];
                    final isSelected = _selectedCategory == cat;
                    return GestureDetector(
                      onTap: () => setState(() {
                        _selectedCategory = cat;
                        if (cat != 'Passenger Issue') _selectedRide = null;
                      }),
                      child: Container(
                        width: 90,
                        margin: EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: isSelected ? Color(0xFF1E40AF) : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected ? Color(0xFF1E40AF) : Colors.grey[300]!,
                            width: isSelected ? 2 : 1,
                          ),
                          boxShadow: isSelected
                              ? [BoxShadow(color: Color(0xFF1E40AF).withOpacity(0.3), blurRadius: 8, offset: Offset(0, 2))]
                              : [],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _categoryIcons[cat] ?? Icons.help_outline,
                              size: 28,
                              color: isSelected ? Colors.white : Colors.grey[600],
                            ),
                            SizedBox(height: 6),
                            Text(
                              cat,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                color: isSelected ? Colors.white : Colors.grey[700],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Ride Picker (only for Passenger Issue)
              if (_selectedCategory == 'Passenger Issue') ...[
                SizedBox(height: 20),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Which ride is this about?',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                  ),
                ),
                SizedBox(height: 8),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: GestureDetector(
                    onTap: _showRidePicker,
                    child: Container(
                      padding: EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _selectedRide != null ? Color(0xFF1E40AF) : Colors.grey[300]!),
                      ),
                      child: _selectedRide != null
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.person, size: 16, color: Color(0xFF1E40AF)),
                                    SizedBox(width: 6),
                                    Text(
                                      _selectedRide!['userName'] ?? 'Unknown',
                                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                    ),
                                    Spacer(),
                                    Text(
                                      '₱${(_selectedRide!['fare'] ?? 0.0).toStringAsFixed(2)}',
                                      style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                                    ),
                                    SizedBox(width: 8),
                                    Icon(Icons.edit, size: 16, color: Colors.grey[400]),
                                  ],
                                ),
                                SizedBox(height: 8),
                                Row(
                                  children: [
                                    Icon(Icons.circle, size: 8, color: Colors.green),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _selectedRide!['pickupLocation'] ?? '',
                                        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 4),
                                Row(
                                  children: [
                                    Icon(Icons.circle, size: 8, color: Colors.red),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _selectedRide!['destination'] ?? '',
                                        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                Icon(Icons.touch_app, color: Color(0xFF1E40AF), size: 22),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Tap to select a ride from your history',
                                    style: TextStyle(color: Colors.grey[500], fontSize: 14),
                                  ),
                                ),
                                Icon(Icons.chevron_right, color: Colors.grey[400]),
                              ],
                            ),
                    ),
                  ),
                ),
              ],

              SizedBox(height: 20),

              // Description
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Describe the Issue',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                    ),
                    SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey[300]!),
                      ),
                      child: TextFormField(
                        controller: _descriptionController,
                        maxLines: 5,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.all(16),
                          hintText: 'Tell us what happened — include time, location, and any details that can help us investigate...',
                          hintStyle: TextStyle(color: Colors.grey[400], fontSize: 13),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please describe the issue';
                          }
                          if (value.trim().length < 10) {
                            return 'Please provide more details (at least 10 characters)';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 16),

              // Photo Upload
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Attach Photos (Optional)',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Up to 3 photos as evidence',
                      style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                    ),
                    SizedBox(height: 10),
                    Row(
                      children: [
                        // Existing photos
                        ..._attachedPhotos.asMap().entries.map((entry) {
                          return Container(
                            width: 80,
                            height: 80,
                            margin: EdgeInsets.only(right: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              image: DecorationImage(
                                image: FileImage(entry.value),
                                fit: BoxFit.cover,
                              ),
                            ),
                            child: Stack(
                              children: [
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: GestureDetector(
                                    onTap: () => setState(() => _attachedPhotos.removeAt(entry.key)),
                                    child: Container(
                                      padding: EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        color: Colors.red,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(Icons.close, size: 14, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        // Add button
                        if (_attachedPhotos.length < 3)
                          GestureDetector(
                            onTap: _pickPhoto,
                            child: Container(
                              width: 80,
                              height: 80,
                              decoration: BoxDecoration(
                                color: Colors.grey[100],
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.grey[300]!, style: BorderStyle.solid),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_a_photo, color: Color(0xFF1E40AF), size: 24),
                                  SizedBox(height: 4),
                                  Text('Add', style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              SizedBox(height: 16),

              // Tip
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber[50],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber[200]!),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lightbulb_outline, color: Colors.amber[700], size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Attaching photos helps us resolve your issue faster.',
                          style: TextStyle(fontSize: 12, color: Colors.amber[900]),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SizedBox(height: 24),

              // Submit Button
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _submitReport,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Color(0xFF1E40AF),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 2,
                    ),
                    child: _isSubmitting
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              ),
                              SizedBox(width: 12),
                              Text('Submitting...', style: TextStyle(fontSize: 16)),
                            ],
                          )
                        : Text('Submit Report', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ),
              ),

              SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }
}

class FoundItemPage extends StatefulWidget {
  const FoundItemPage({super.key});

  @override
  _FoundItemPageState createState() => _FoundItemPageState();
}

class _FoundItemPageState extends State<FoundItemPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _itemController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  bool _isSubmitting = false;
  Map<String, dynamic>? _selectedRide;
  final List<File> _attachedPhotos = [];
  final ImagePicker _picker = ImagePicker();

  Future<List<String>> _uploadPhotos(String userId, String reportId) async {
    List<String> urls = [];
    for (int i = 0; i < _attachedPhotos.length; i++) {
      final ref = FirebaseStorage.instance
          .ref()
          .child('found_items')
          .child(userId)
          .child(reportId)
          .child('photo_$i.jpg');
      await ref.putFile(_attachedPhotos[i]);
      urls.add(await ref.getDownloadURL());
    }
    return urls;
  }

  Future<void> _pickPhoto() async {
    if (_attachedPhotos.length >= 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Maximum 3 photos allowed'), backgroundColor: Colors.orange),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Color(0xFF1E40AF).withOpacity(0.1), shape: BoxShape.circle),
                  child: Icon(Icons.camera_alt, color: Color(0xFF1E40AF)),
                ),
                title: Text('Take a Photo'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final XFile? photo = await _picker.pickImage(source: ImageSource.camera, imageQuality: 70);
                  if (photo != null) setState(() => _attachedPhotos.add(File(photo.path)));
                },
              ),
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Color(0xFF1E40AF).withOpacity(0.1), shape: BoxShape.circle),
                  child: Icon(Icons.photo_library, color: Color(0xFF1E40AF)),
                ),
                title: Text('Choose from Gallery'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final XFile? photo = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
                  if (photo != null) setState(() => _attachedPhotos.add(File(photo.path)));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showRidePicker() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          expand: false,
          builder: (context, scrollController) {
            return Column(
              children: [
                Container(
                  margin: EdgeInsets.only(top: 12, bottom: 8),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.history, color: Color(0xFF1E40AF)),
                      SizedBox(width: 10),
                      Text('Which ride was this from?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                Divider(),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('bookings')
                        .where('riderId', isEqualTo: user.uid)
                        .where('status', isEqualTo: 'completed')
                        .orderBy('completedAt', descending: true)
                        .limit(20)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)));
                      }
                      if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.directions_car_outlined, size: 48, color: Colors.grey[400]),
                              SizedBox(height: 12),
                              Text('No completed rides found', style: TextStyle(color: Colors.grey[500])),
                            ],
                          ),
                        );
                      }

                      return ListView.builder(
                        controller: scrollController,
                        itemCount: snapshot.data!.docs.length,
                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        itemBuilder: (context, index) {
                          final doc = snapshot.data!.docs[index];
                          final data = doc.data() as Map<String, dynamic>;
                          data['bookingId'] = doc.id;

                          final completedAt = (data['completedAt'] as Timestamp?)?.toDate();
                          final dateStr = completedAt != null
                              ? '${completedAt.day}/${completedAt.month}/${completedAt.year} ${completedAt.hour.toString().padLeft(2, '0')}:${completedAt.minute.toString().padLeft(2, '0')}'
                              : 'Unknown date';
                          final isSelected = _selectedRide?['bookingId'] == doc.id;

                          return GestureDetector(
                            onTap: () {
                              setState(() => _selectedRide = data);
                              Navigator.pop(ctx);
                            },
                            child: Container(
                              margin: EdgeInsets.symmetric(vertical: 4),
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isSelected ? Color(0xFF1E40AF).withOpacity(0.05) : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected ? Color(0xFF1E40AF) : Colors.grey[200]!,
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.calendar_today, size: 14, color: Colors.grey[500]),
                                          SizedBox(width: 6),
                                          Text(dateStr, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                                        ],
                                      ),
                                      Container(
                                        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.green[50],
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'COMPLETED',
                                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.green[700]),
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Icon(Icons.person, size: 16, color: Color(0xFF1E40AF)),
                                      SizedBox(width: 6),
                                      Text(
                                        data['userName'] ?? 'Unknown Passenger',
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                      ),
                                      Spacer(),
                                      Text(
                                        '₱${(data['fare'] ?? 0.0).toStringAsFixed(2)}',
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.circle, size: 10, color: Colors.green),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          data['pickupLocation'] ?? 'Unknown pickup',
                                          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 4),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.circle, size: 10, color: Colors.red),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          data['destination'] ?? 'Unknown destination',
                                          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _submitFoundItem() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedRide == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please select the ride this item was from'), backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() { _isSubmitting = true; });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        // Get driver profile
        final driverDoc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .get();
        final driverData = driverDoc.data() ?? {};

        final docRef = await FirebaseFirestore.instance.collection('FoundItems').add({
          'driverId': user.uid,
          'driverName': '${driverData['firstName'] ?? ''} ${driverData['lastName'] ?? ''}'.trim(),
          'driverEmail': driverData['email'] ?? user.email ?? '',
          'driverPhone': driverData['phone'] ?? '',
          'driverProfileImage': driverData['profileImage'] ?? '',
          'itemName': _itemController.text.trim(),
          'description': _descriptionController.text.trim(),
          'status': 'reported',
          'createdAt': FieldValue.serverTimestamp(),
          'relatedRide': {
            'bookingId': _selectedRide!['bookingId'],
            'passengerName': _selectedRide!['userName'] ?? 'Unknown',
            'passengerPhone': _selectedRide!['userPhone'] ?? '',
            'pickupLocation': _selectedRide!['pickupLocation'] ?? '',
            'destination': _selectedRide!['destination'] ?? '',
            'fare': _selectedRide!['fare'] ?? 0.0,
            'completedAt': _selectedRide!['completedAt'],
          },
        });

        // Upload photos
        if (_attachedPhotos.isNotEmpty) {
          final photoUrls = await _uploadPhotos(user.uid, docRef.id);
          await docRef.update({'photos': photoUrls});
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Found item reported! We\'ll help return it to the passenger.'),
            backgroundColor: Colors.green,
          ),
        );

        Navigator.pop(context);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error reporting found item: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() { _isSubmitting = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: Text('Found Item', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
                decoration: BoxDecoration(
                  color: Color(0xFF1E40AF),
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    Icon(Icons.luggage, size: 48, color: Colors.white70),
                    SizedBox(height: 8),
                    Text(
                      'A passenger left something behind?',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 20),

              // Select Ride
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Which ride was this from?',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                ),
              ),
              SizedBox(height: 8),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: GestureDetector(
                  onTap: _showRidePicker,
                  child: Container(
                    padding: EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _selectedRide != null ? Color(0xFF1E40AF) : Colors.grey[300]!),
                    ),
                    child: _selectedRide != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.person, size: 16, color: Color(0xFF1E40AF)),
                                  SizedBox(width: 6),
                                  Text(
                                    _selectedRide!['userName'] ?? 'Unknown',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                  ),
                                  Spacer(),
                                  Text(
                                    '₱${(_selectedRide!['fare'] ?? 0.0).toStringAsFixed(2)}',
                                    style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                                  ),
                                  SizedBox(width: 8),
                                  Icon(Icons.edit, size: 16, color: Colors.grey[400]),
                                ],
                              ),
                              SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(Icons.circle, size: 8, color: Colors.green),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _selectedRide!['pickupLocation'] ?? '',
                                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(Icons.circle, size: 8, color: Colors.red),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _selectedRide!['destination'] ?? '',
                                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Icon(Icons.touch_app, color: Color(0xFF1E40AF), size: 22),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Tap to select the ride',
                                  style: TextStyle(color: Colors.grey[500], fontSize: 14),
                                ),
                              ),
                              Icon(Icons.chevron_right, color: Colors.grey[400]),
                            ],
                          ),
                  ),
                ),
              ),

              SizedBox(height: 20),

              // Item Name
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'What did the passenger leave?',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                    ),
                    SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey[300]!),
                      ),
                      child: TextFormField(
                        controller: _itemController,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          hintText: 'e.g., iPhone, wallet, umbrella, keys...',
                          hintStyle: TextStyle(color: Colors.grey[400], fontSize: 13),
                          prefixIcon: Icon(Icons.inventory_2, color: Color(0xFF1E40AF), size: 20),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter the item name';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 16),

              // Description
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Description',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                    ),
                    SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey[300]!),
                      ),
                      child: TextFormField(
                        controller: _descriptionController,
                        maxLines: 4,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.all(16),
                          hintText: 'Describe the item and where you found it in your vehicle...',
                          hintStyle: TextStyle(color: Colors.grey[400], fontSize: 13),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please provide a description';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 16),

              // Photo Upload
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Photos of the Item',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Up to 3 photos to help identify the item',
                      style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                    ),
                    SizedBox(height: 10),
                    Row(
                      children: [
                        ..._attachedPhotos.asMap().entries.map((entry) {
                          return Container(
                            width: 80,
                            height: 80,
                            margin: EdgeInsets.only(right: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              image: DecorationImage(
                                image: FileImage(entry.value),
                                fit: BoxFit.cover,
                              ),
                            ),
                            child: Stack(
                              children: [
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: GestureDetector(
                                    onTap: () => setState(() => _attachedPhotos.removeAt(entry.key)),
                                    child: Container(
                                      padding: EdgeInsets.all(2),
                                      decoration: BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                                      child: Icon(Icons.close, size: 14, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        if (_attachedPhotos.length < 3)
                          GestureDetector(
                            onTap: _pickPhoto,
                            child: Container(
                              width: 80,
                              height: 80,
                              decoration: BoxDecoration(
                                color: Colors.grey[100],
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.grey[300]!),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_a_photo, color: Color(0xFF1E40AF), size: 24),
                                  SizedBox(height: 4),
                                  Text('Add', style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              SizedBox(height: 16),

              // Tip
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.green[50],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.green[200]!),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.volunteer_activism, color: Colors.green[700], size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Thank you for being honest! We\'ll notify the passenger to arrange a pickup.',
                          style: TextStyle(fontSize: 12, color: Colors.green[900]),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SizedBox(height: 24),

              // Submit
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _submitFoundItem,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Color(0xFF1E40AF),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 2,
                    ),
                    child: _isSubmitting
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              ),
                              SizedBox(width: 12),
                              Text('Submitting...', style: TextStyle(fontSize: 16)),
                            ],
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.check_circle, size: 20),
                              SizedBox(width: 8),
                              Text('Report Found Item', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            ],
                          ),
                  ),
                ),
              ),

              SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _itemController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }
}

class TripIssuePage extends StatefulWidget {
  const TripIssuePage({super.key});

  @override
  _TripIssuePageState createState() => _TripIssuePageState();
}

class _TripIssuePageState extends State<TripIssuePage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _descriptionController = TextEditingController();
  bool _isSubmitting = false;
  Map<String, dynamic>? _selectedRide;
  final List<File> _attachedPhotos = [];
  final ImagePicker _picker = ImagePicker();
  String _selectedCategory = 'Fare Dispute';

  final List<Map<String, dynamic>> _categories = [
    {'label': 'Fare Dispute', 'icon': Icons.money_off},
    {'label': 'Wrong Route', 'icon': Icons.wrong_location},
    {'label': 'Cancelled Trip', 'icon': Icons.cancel},
    {'label': 'Payment Issue', 'icon': Icons.payment},
    {'label': 'Overcharge', 'icon': Icons.price_check},
    {'label': 'Other', 'icon': Icons.more_horiz},
  ];

  Future<List<String>> _uploadPhotos(String userId, String reportId) async {
    List<String> urls = [];
    for (int i = 0; i < _attachedPhotos.length; i++) {
      final ref = FirebaseStorage.instance
          .ref()
          .child('trip_issues')
          .child(userId)
          .child(reportId)
          .child('photo_$i.jpg');
      await ref.putFile(_attachedPhotos[i]);
      urls.add(await ref.getDownloadURL());
    }
    return urls;
  }

  Future<void> _pickPhoto() async {
    if (_attachedPhotos.length >= 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Maximum 3 photos allowed'), backgroundColor: Colors.orange),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Color(0xFF1E40AF).withOpacity(0.1), shape: BoxShape.circle),
                  child: Icon(Icons.camera_alt, color: Color(0xFF1E40AF)),
                ),
                title: Text('Take a Photo'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final XFile? photo = await _picker.pickImage(source: ImageSource.camera, imageQuality: 70);
                  if (photo != null) setState(() => _attachedPhotos.add(File(photo.path)));
                },
              ),
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Color(0xFF1E40AF).withOpacity(0.1), shape: BoxShape.circle),
                  child: Icon(Icons.photo_library, color: Color(0xFF1E40AF)),
                ),
                title: Text('Choose from Gallery'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final XFile? photo = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
                  if (photo != null) setState(() => _attachedPhotos.add(File(photo.path)));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showRidePicker() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          expand: false,
          builder: (context, scrollController) {
            return Column(
              children: [
                Container(
                  margin: EdgeInsets.only(top: 12, bottom: 8),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.history, color: Color(0xFF1E40AF)),
                      SizedBox(width: 10),
                      Text('Select the trip', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                Divider(),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('bookings')
                        .where('riderId', isEqualTo: user.uid)
                        .where('status', isEqualTo: 'completed')
                        .orderBy('completedAt', descending: true)
                        .limit(20)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)));
                      }
                      if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.directions_car_outlined, size: 48, color: Colors.grey[400]),
                              SizedBox(height: 12),
                              Text('No completed rides found', style: TextStyle(color: Colors.grey[500])),
                            ],
                          ),
                        );
                      }

                      return ListView.builder(
                        controller: scrollController,
                        itemCount: snapshot.data!.docs.length,
                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        itemBuilder: (context, index) {
                          final doc = snapshot.data!.docs[index];
                          final data = doc.data() as Map<String, dynamic>;
                          data['bookingId'] = doc.id;

                          final completedAt = (data['completedAt'] as Timestamp?)?.toDate();
                          final dateStr = completedAt != null
                              ? '${completedAt.day}/${completedAt.month}/${completedAt.year} ${completedAt.hour.toString().padLeft(2, '0')}:${completedAt.minute.toString().padLeft(2, '0')}'
                              : 'Unknown date';
                          final isSelected = _selectedRide?['bookingId'] == doc.id;

                          return GestureDetector(
                            onTap: () {
                              setState(() => _selectedRide = data);
                              Navigator.pop(ctx);
                            },
                            child: Container(
                              margin: EdgeInsets.symmetric(vertical: 4),
                              padding: EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isSelected ? Color(0xFF1E40AF).withOpacity(0.05) : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected ? Color(0xFF1E40AF) : Colors.grey[200]!,
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.calendar_today, size: 14, color: Colors.grey[500]),
                                          SizedBox(width: 6),
                                          Text(dateStr, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                                        ],
                                      ),
                                      Container(
                                        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.green[50],
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'COMPLETED',
                                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.green[700]),
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Icon(Icons.person, size: 16, color: Color(0xFF1E40AF)),
                                      SizedBox(width: 6),
                                      Text(
                                        data['userName'] ?? 'Unknown Passenger',
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                      ),
                                      Spacer(),
                                      Text(
                                        '\u20b1${(data['fare'] ?? 0.0).toStringAsFixed(2)}',
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.circle, size: 10, color: Colors.green),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          data['pickupLocation'] ?? 'Unknown pickup',
                                          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 4),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.circle, size: 10, color: Colors.red),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          data['destination'] ?? 'Unknown destination',
                                          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _submitTripIssue() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedRide == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please select the trip with the issue'), backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() { _isSubmitting = true; });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        final driverDoc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .get();
        final driverData = driverDoc.data() ?? {};

        final docRef = await FirebaseFirestore.instance
            .collection('TripIssues')
            .add({
          'driverId': user.uid,
          'driverName': '${driverData['firstName'] ?? ''} ${driverData['lastName'] ?? ''}'.trim(),
          'driverEmail': driverData['email'] ?? user.email ?? '',
          'driverPhone': driverData['phone'] ?? '',
          'driverProfileImage': driverData['profileImage'] ?? '',
          'category': _selectedCategory,
          'description': _descriptionController.text.trim(),
          'status': 'open',
          'createdAt': FieldValue.serverTimestamp(),
          'relatedTrip': {
            'bookingId': _selectedRide!['bookingId'],
            'passengerName': _selectedRide!['userName'] ?? 'Unknown',
            'passengerPhone': _selectedRide!['userPhone'] ?? '',
            'pickupLocation': _selectedRide!['pickupLocation'] ?? '',
            'destination': _selectedRide!['destination'] ?? '',
            'fare': _selectedRide!['fare'] ?? 0.0,
            'completedAt': _selectedRide!['completedAt'],
          },
        });

        if (_attachedPhotos.isNotEmpty) {
          final photoUrls = await _uploadPhotos(user.uid, docRef.id);
          await docRef.update({'photos': photoUrls});
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Trip issue reported! We\'ll review it shortly.'),
            backgroundColor: Colors.green,
          ),
        );

        Navigator.pop(context);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error reporting trip issue: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() { _isSubmitting = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: Text('Trip Issue', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
                decoration: BoxDecoration(
                  color: Color(0xFF1E40AF),
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    Icon(Icons.receipt_long, size: 48, color: Colors.white70),
                    SizedBox(height: 8),
                    Text(
                      'Having an issue with a trip?',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 20),

              // Category chips
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Issue Category',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                ),
              ),
              SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _categories.length,
                  itemBuilder: (context, index) {
                    final cat = _categories[index];
                    final isActive = _selectedCategory == cat['label'];
                    return Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        avatar: Icon(cat['icon'] as IconData, size: 18, color: isActive ? Colors.white : Color(0xFF1E40AF)),
                        label: Text(cat['label']),
                        selected: isActive,
                        selectedColor: Color(0xFF1E40AF),
                        backgroundColor: Colors.white,
                        labelStyle: TextStyle(
                          color: isActive ? Colors.white : Colors.grey[700],
                          fontWeight: FontWeight.w500,
                          fontSize: 13,
                        ),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        side: BorderSide(color: isActive ? Color(0xFF1E40AF) : Colors.grey[300]!),
                        onSelected: (_) => setState(() => _selectedCategory = cat['label']),
                      ),
                    );
                  },
                ),
              ),

              SizedBox(height: 20),

              // Select Trip
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Which trip had the issue?',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                ),
              ),
              SizedBox(height: 8),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: GestureDetector(
                  onTap: _showRidePicker,
                  child: Container(
                    padding: EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _selectedRide != null ? Color(0xFF1E40AF) : Colors.grey[300]!),
                    ),
                    child: _selectedRide != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.person, size: 16, color: Color(0xFF1E40AF)),
                                  SizedBox(width: 6),
                                  Text(
                                    _selectedRide!['userName'] ?? 'Unknown',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                  ),
                                  Spacer(),
                                  Text(
                                    '\u20b1${(_selectedRide!['fare'] ?? 0.0).toStringAsFixed(2)}',
                                    style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                                  ),
                                  SizedBox(width: 8),
                                  Icon(Icons.edit, size: 16, color: Colors.grey[400]),
                                ],
                              ),
                              SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(Icons.circle, size: 8, color: Colors.green),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _selectedRide!['pickupLocation'] ?? '',
                                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(Icons.circle, size: 8, color: Colors.red),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _selectedRide!['destination'] ?? '',
                                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Icon(Icons.touch_app, color: Color(0xFF1E40AF), size: 22),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Tap to select the trip',
                                  style: TextStyle(color: Colors.grey[500], fontSize: 14),
                                ),
                              ),
                              Icon(Icons.chevron_right, color: Colors.grey[400]),
                            ],
                          ),
                  ),
                ),
              ),

              SizedBox(height: 20),

              // Description
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Describe the Issue',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                    ),
                    SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey[300]!),
                      ),
                      child: TextFormField(
                        controller: _descriptionController,
                        maxLines: 4,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.all(16),
                          hintText: 'Tell us what went wrong with this trip...',
                          hintStyle: TextStyle(color: Colors.grey[400], fontSize: 13),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please describe the issue';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 16),

              // Photo Upload
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Evidence Photos (Optional)',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800]),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Up to 3 photos as evidence',
                      style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                    ),
                    SizedBox(height: 10),
                    Row(
                      children: [
                        ..._attachedPhotos.asMap().entries.map((entry) {
                          return Container(
                            width: 80,
                            height: 80,
                            margin: EdgeInsets.only(right: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              image: DecorationImage(
                                image: FileImage(entry.value),
                                fit: BoxFit.cover,
                              ),
                            ),
                            child: Stack(
                              children: [
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: GestureDetector(
                                    onTap: () => setState(() => _attachedPhotos.removeAt(entry.key)),
                                    child: Container(
                                      padding: EdgeInsets.all(2),
                                      decoration: BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                                      child: Icon(Icons.close, size: 14, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        if (_attachedPhotos.length < 3)
                          GestureDetector(
                            onTap: _pickPhoto,
                            child: Container(
                              width: 80,
                              height: 80,
                              decoration: BoxDecoration(
                                color: Colors.grey[100],
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.grey[300]!),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_a_photo, color: Color(0xFF1E40AF), size: 24),
                                  SizedBox(height: 4),
                                  Text('Add', style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              SizedBox(height: 24),

              // Submit
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _submitTripIssue,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Color(0xFF1E40AF),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 2,
                    ),
                    child: _isSubmitting
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              ),
                              SizedBox(width: 12),
                              Text('Submitting...', style: TextStyle(fontSize: 16)),
                            ],
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.check_circle, size: 20),
                              SizedBox(width: 8),
                              Text('Submit Trip Issue', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            ],
                          ),
                  ),
                ),
              ),

              SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }
}

class MyTicketsPage extends StatefulWidget {
  const MyTicketsPage({super.key});

  @override
  _MyTicketsPageState createState() => _MyTicketsPageState();
}

class _MyTicketsPageState extends State<MyTicketsPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _filterStatus = 'all';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'resolved':
        return Colors.green;
      case 'in_progress':
      case 'in progress':
        return Colors.orange;
      case 'open':
      case 'reported':
        return Color(0xFF1E40AF);
      case 'closed':
        return Colors.grey;
      default:
        return Colors.grey;
    }
  }

  String _statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'resolved':
        return 'Resolved';
      case 'in_progress':
      case 'in progress':
        return 'In Progress';
      case 'open':
        return 'Open';
      case 'reported':
        return 'Reported';
      case 'closed':
        return 'Closed';
      default:
        return status;
    }
  }

  IconData _statusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'resolved':
        return Icons.check_circle;
      case 'in_progress':
      case 'in progress':
        return Icons.autorenew;
      case 'open':
      case 'reported':
        return Icons.schedule;
      case 'closed':
        return Icons.cancel;
      default:
        return Icons.help_outline;
    }
  }

  bool _matchesFilter(String status) {
    if (_filterStatus == 'all') return true;
    if (_filterStatus == 'active') {
      return status == 'open' || status == 'reported' || status == 'in_progress' || status == 'in progress';
    }
    if (_filterStatus == 'resolved') {
      return status == 'resolved' || status == 'closed';
    }
    return true;
  }

  Widget _buildTicketCard({
    required String type,
    required IconData typeIcon,
    required Color typeColor,
    required String title,
    required String description,
    required String status,
    required DateTime? createdAt,
    required String collectionPath,
    required String docId,
    String? category,
    List<dynamic>? photos,
  }) {
    final dateStr = createdAt != null
        ? '${createdAt.day}/${createdAt.month}/${createdAt.year} ${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}'
        : 'Unknown date';

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => TicketDetailPage(
              collectionPath: collectionPath,
              docId: docId,
              type: type,
              typeIcon: typeIcon,
              typeColor: typeColor,
            ),
          ),
        );
      },
      child: Container(
      margin: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row: type badge + status badge
            Row(
              children: [
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: typeColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(typeIcon, size: 14, color: typeColor),
                      SizedBox(width: 4),
                      Text(
                        type,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: typeColor),
                      ),
                    ],
                  ),
                ),
                if (category != null) ...[
                  SizedBox(width: 8),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.grey[100],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      category,
                      style: TextStyle(fontSize: 10, color: Colors.grey[600]),
                    ),
                  ),
                ],
                Spacer(),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _statusColor(status).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_statusIcon(status), size: 13, color: _statusColor(status)),
                      SizedBox(width: 4),
                      Text(
                        _statusLabel(status),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: _statusColor(status),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            SizedBox(height: 12),

            // Title
            Text(
              title,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[900]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),

            SizedBox(height: 6),

            // Description
            Text(
              description,
              style: TextStyle(fontSize: 13, color: Colors.grey[600]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),

            SizedBox(height: 10),

            // Footer: date + photo count
            Row(
              children: [
                Icon(Icons.access_time, size: 13, color: Colors.grey[400]),
                SizedBox(width: 4),
                Text(dateStr, style: TextStyle(fontSize: 11, color: Colors.grey[400])),
                if (photos != null && photos.isNotEmpty) ...[
                  SizedBox(width: 12),
                  Icon(Icons.photo, size: 13, color: Colors.grey[400]),
                  SizedBox(width: 4),
                  Text('${photos.length} photo${photos.length > 1 ? 's' : ''}',
                      style: TextStyle(fontSize: 11, color: Colors.grey[400])),
                ],
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildEmptyState(String type) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.inbox_outlined, size: 56, color: Colors.grey[300]),
          SizedBox(height: 16),
          Text('No $type tickets yet', style: TextStyle(fontSize: 16, color: Colors.grey[500])),
          SizedBox(height: 6),
          Text('Tickets you submit will appear here', style: TextStyle(fontSize: 13, color: Colors.grey[400])),
        ],
      ),
    );
  }

  Widget _buildReportIssueTab() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return _buildEmptyState('report');

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('DriverTickets')
          .doc(user.uid)
          .collection('reports')
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return _buildEmptyState('report');
        }

        final filtered = snapshot.data!.docs.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          return _matchesFilter(data['status'] ?? 'open');
        }).toList();

        if (filtered.isEmpty) {
          return _buildEmptyState('matching');
        }

        return ListView.builder(
          padding: EdgeInsets.symmetric(vertical: 12),
          itemCount: filtered.length,
          itemBuilder: (context, index) {
            final data = filtered[index].data() as Map<String, dynamic>;
            final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
            final relatedBooking = data['relatedBooking'] as Map<String, dynamic>?;

            String title = data['category'] ?? 'Issue Report';
            if (relatedBooking != null) {
              title += ' - ${relatedBooking['passengerName'] ?? ''}';
            }

            return _buildTicketCard(
              type: 'Report',
              typeIcon: Icons.report_problem,
              typeColor: Colors.orange,
              title: title,
              description: data['description'] ?? '',
              status: data['status'] ?? 'open',
              createdAt: createdAt,
              collectionPath: 'DriverTickets/${user.uid}/reports',
              docId: filtered[index].id,
              category: data['category'],
              photos: data['photos'] as List<dynamic>?,
            );
          },
        );
      },
    );
  }

  Widget _buildFoundItemsTab() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return _buildEmptyState('found item');

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('FoundItems')
          .where('driverId', isEqualTo: user.uid)
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return _buildEmptyState('found item');
        }

        final filtered = snapshot.data!.docs.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          return _matchesFilter(data['status'] ?? 'reported');
        }).toList();

        if (filtered.isEmpty) {
          return _buildEmptyState('matching');
        }

        return ListView.builder(
          padding: EdgeInsets.symmetric(vertical: 12),
          itemCount: filtered.length,
          itemBuilder: (context, index) {
            final data = filtered[index].data() as Map<String, dynamic>;
            final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
            final relatedRide = data['relatedRide'] as Map<String, dynamic>?;

            String title = data['itemName'] ?? 'Found Item';
            if (relatedRide != null) {
              title += ' (${relatedRide['passengerName'] ?? 'Unknown'})';
            }

            return _buildTicketCard(
              type: 'Found Item',
              typeIcon: Icons.luggage,
              typeColor: Color(0xFF1E40AF),
              title: title,
              description: data['description'] ?? '',
              status: data['status'] ?? 'reported',
              createdAt: createdAt,
              collectionPath: 'FoundItems',
              docId: filtered[index].id,
              photos: data['photos'] as List<dynamic>?,
            );
          },
        );
      },
    );
  }

  Widget _buildTripIssuesTab() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return _buildEmptyState('trip issue');

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('TripIssues')
          .where('driverId', isEqualTo: user.uid)
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return _buildEmptyState('trip issue');
        }

        final filtered = snapshot.data!.docs.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          return _matchesFilter(data['status'] ?? 'open');
        }).toList();

        if (filtered.isEmpty) {
          return _buildEmptyState('matching');
        }

        return ListView.builder(
          padding: EdgeInsets.symmetric(vertical: 12),
          itemCount: filtered.length,
          itemBuilder: (context, index) {
            final data = filtered[index].data() as Map<String, dynamic>;
            final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
            final relatedTrip = data['relatedTrip'] as Map<String, dynamic>?;

            String title = data['category'] ?? 'Trip Issue';
            if (relatedTrip != null) {
              title += ' - ${relatedTrip['passengerName'] ?? ''}';
            }

            return _buildTicketCard(
              type: 'Trip Issue',
              typeIcon: Icons.receipt_long,
              typeColor: Colors.red[700]!,
              title: title,
              description: data['description'] ?? '',
              status: data['status'] ?? 'open',
              createdAt: createdAt,
              collectionPath: 'TripIssues',
              docId: filtered[index].id,
              category: data['category'],
              photos: data['photos'] as List<dynamic>?,
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: Text('My Tickets', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          tabs: [
            Tab(text: 'Reports'),
            Tab(text: 'Found Items'),
            Tab(text: 'Trip Issues'),
          ],
        ),
      ),
      body: Column(
        children: [
          // Filter chips
          Container(
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                _buildFilterChip('All', 'all'),
                SizedBox(width: 8),
                _buildFilterChip('Active', 'active'),
                SizedBox(width: 8),
                _buildFilterChip('Resolved', 'resolved'),
              ],
            ),
          ),
          Divider(height: 1),
          // Tab content
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildReportIssueTab(),
                _buildFoundItemsTab(),
                _buildTripIssuesTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String value) {
    final isActive = _filterStatus == value;
    return GestureDetector(
      onTap: () => setState(() => _filterStatus = value),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? Color(0xFF1E40AF) : Colors.grey[100],
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: isActive ? Color(0xFF1E40AF) : Colors.grey[300]!),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isActive ? Colors.white : Colors.grey[600],
          ),
        ),
      ),
    );
  }
}

class TicketDetailPage extends StatefulWidget {
  final String collectionPath;
  final String docId;
  final String type;
  final IconData typeIcon;
  final Color typeColor;

  const TicketDetailPage({
    super.key,
    required this.collectionPath,
    required this.docId,
    required this.type,
    required this.typeIcon,
    required this.typeColor,
  });

  @override
  _TicketDetailPageState createState() => _TicketDetailPageState();
}

class _TicketDetailPageState extends State<TicketDetailPage> {
  final TextEditingController _messageController = TextEditingController();
  bool _isSending = false;

  DocumentReference get _ticketRef =>
      FirebaseFirestore.instance.doc('${widget.collectionPath}/${widget.docId}');

  CollectionReference get _messagesRef =>
      _ticketRef.collection('messages');

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'resolved': return Colors.green;
      case 'in_progress': case 'in progress': return Colors.orange;
      case 'open': case 'reported': return Color(0xFF1E40AF);
      case 'closed': return Colors.grey;
      default: return Colors.grey;
    }
  }

  String _statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'resolved': return 'Resolved';
      case 'in_progress': case 'in progress': return 'In Progress';
      case 'open': return 'Open';
      case 'reported': return 'Reported';
      case 'closed': return 'Closed';
      default: return status;
    }
  }

  IconData _statusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'resolved': return Icons.check_circle;
      case 'in_progress': case 'in progress': return Icons.autorenew;
      case 'open': case 'reported': return Icons.schedule;
      case 'closed': return Icons.cancel;
      default: return Icons.help_outline;
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    setState(() { _isSending = true; });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final driverDoc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .get();
      final driverData = driverDoc.data() ?? {};
      final driverName = '${driverData['firstName'] ?? ''} ${driverData['lastName'] ?? ''}'.trim();

      await _messagesRef.add({
        'senderId': user.uid,
        'senderName': driverName.isNotEmpty ? driverName : 'Driver',
        'senderRole': 'driver',
        'message': text,
        'createdAt': FieldValue.serverTimestamp(),
      });

      _messageController.clear();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to send message: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() { _isSending = false; });
    }
  }

  Widget _buildTicketHeader(Map<String, dynamic> data) {
    final status = data['status'] ?? 'open';
    final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
    final dateStr = createdAt != null
        ? '${createdAt.day}/${createdAt.month}/${createdAt.year} ${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}'
        : 'Unknown date';

    // Determine title based on type
    String title;
    if (widget.type == 'Found Item') {
      title = data['itemName'] ?? 'Found Item';
    } else {
      title = data['category'] ?? widget.type;
    }

    return Container(
      margin: EdgeInsets.all(16),
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Type + Status
          Row(
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: widget.typeColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.typeIcon, size: 14, color: widget.typeColor),
                    SizedBox(width: 4),
                    Text(widget.type, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: widget.typeColor)),
                  ],
                ),
              ),
              Spacer(),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _statusColor(status).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_statusIcon(status), size: 13, color: _statusColor(status)),
                    SizedBox(width: 4),
                    Text(_statusLabel(status), style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _statusColor(status))),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 14),
          Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.grey[900])),
          SizedBox(height: 8),
          Text(data['description'] ?? '', style: TextStyle(fontSize: 14, color: Colors.grey[700], height: 1.4)),
          SizedBox(height: 12),

          // Photos if any
          if (data['photos'] != null && (data['photos'] as List).isNotEmpty) ...[
            SizedBox(
              height: 80,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: (data['photos'] as List).length,
                itemBuilder: (context, index) {
                  return Container(
                    width: 80,
                    height: 80,
                    margin: EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      image: DecorationImage(
                        image: NetworkImage((data['photos'] as List)[index]),
                        fit: BoxFit.cover,
                      ),
                    ),
                  );
                },
              ),
            ),
            SizedBox(height: 12),
          ],

          // Related ride/trip info
          if (data['relatedBooking'] != null || data['relatedRide'] != null || data['relatedTrip'] != null) ...[
            Container(
              padding: EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(10),
              ),
              child: Builder(builder: (context) {
                final ride = (data['relatedBooking'] ?? data['relatedRide'] ?? data['relatedTrip']) as Map<String, dynamic>;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.person, size: 14, color: Color(0xFF1E40AF)),
                        SizedBox(width: 6),
                        Text(ride['passengerName'] ?? 'Unknown', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        Spacer(),
                        Text('\u20b1${(ride['fare'] ?? 0.0).toStringAsFixed(2)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF))),
                      ],
                    ),
                    SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(Icons.circle, size: 8, color: Colors.green),
                        SizedBox(width: 6),
                        Expanded(child: Text(ride['pickupLocation'] ?? '', style: TextStyle(fontSize: 11, color: Colors.grey[600]), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ],
                    ),
                    SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(Icons.circle, size: 8, color: Colors.red),
                        SizedBox(width: 6),
                        Expanded(child: Text(ride['destination'] ?? '', style: TextStyle(fontSize: 11, color: Colors.grey[600]), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ],
                    ),
                  ],
                );
              }),
            ),
            SizedBox(height: 12),
          ],

          // Date
          Row(
            children: [
              Icon(Icons.access_time, size: 13, color: Colors.grey[400]),
              SizedBox(width: 4),
              Text('Submitted $dateStr', style: TextStyle(fontSize: 11, color: Colors.grey[400])),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(Map<String, dynamic> data) {
    final isDriver = data['senderRole'] == 'driver';
    final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
    final timeStr = createdAt != null
        ? '${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}'
        : '';
    final dateStr = createdAt != null
        ? '${createdAt.day}/${createdAt.month}/${createdAt.year}'
        : '';

    return Align(
      alignment: isDriver ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isDriver ? Color(0xFF1E40AF) : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: isDriver ? Radius.circular(16) : Radius.circular(4),
            bottomRight: isDriver ? Radius.circular(4) : Radius.circular(16),
          ),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 4, offset: Offset(0, 1)),
          ],
        ),
        child: Column(
          crossAxisAlignment: isDriver ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (!isDriver)
              Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.support_agent, size: 13, color: Color(0xFF1E40AF)),
                    SizedBox(width: 4),
                    Text(
                      data['senderName'] ?? 'Admin',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF1E40AF)),
                    ),
                  ],
                ),
              ),
            Text(
              data['message'] ?? '',
              style: TextStyle(
                fontSize: 14,
                color: isDriver ? Colors.white : Colors.grey[800],
                height: 1.3,
              ),
            ),
            SizedBox(height: 4),
            Text(
              '$dateStr $timeStr',
              style: TextStyle(
                fontSize: 10,
                color: isDriver ? Colors.white60 : Colors.grey[400],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: Text('Ticket Details', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Column(
        children: [
          // Ticket info + conversation
          Expanded(
            child: StreamBuilder<DocumentSnapshot>(
              stream: _ticketRef.snapshots(),
              builder: (context, ticketSnapshot) {
                if (ticketSnapshot.connectionState == ConnectionState.waiting) {
                  return Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)));
                }
                if (!ticketSnapshot.hasData || !ticketSnapshot.data!.exists) {
                  return Center(child: Text('Ticket not found'));
                }

                final ticketData = ticketSnapshot.data!.data() as Map<String, dynamic>;

                return CustomScrollView(
                  slivers: [
                    // Ticket header
                    SliverToBoxAdapter(child: _buildTicketHeader(ticketData)),

                    // Conversation header
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Row(
                          children: [
                            Icon(Icons.forum, size: 18, color: Color(0xFF1E40AF)),
                            SizedBox(width: 8),
                            Text('Conversation', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[800])),
                          ],
                        ),
                      ),
                    ),

                    // Messages stream
                    StreamBuilder<QuerySnapshot>(
                      stream: _messagesRef.orderBy('createdAt', descending: false).snapshots(),
                      builder: (context, msgSnapshot) {
                        if (msgSnapshot.connectionState == ConnectionState.waiting) {
                          return SliverToBoxAdapter(
                            child: Center(child: Padding(
                              padding: EdgeInsets.all(20),
                              child: CircularProgressIndicator(color: Color(0xFF1E40AF)),
                            )),
                          );
                        }

                        if (!msgSnapshot.hasData || msgSnapshot.data!.docs.isEmpty) {
                          return SliverToBoxAdapter(
                            child: Container(
                              margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              padding: EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                children: [
                                  Icon(Icons.chat_bubble_outline, size: 36, color: Colors.grey[300]),
                                  SizedBox(height: 10),
                                  Text('No messages yet', style: TextStyle(color: Colors.grey[500], fontSize: 14)),
                                  SizedBox(height: 4),
                                  Text('Send a message to add more details or ask a question.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: Colors.grey[400], fontSize: 12)),
                                ],
                              ),
                            ),
                          );
                        }

                        return SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final msgData = msgSnapshot.data!.docs[index].data() as Map<String, dynamic>;
                              return _buildMessageBubble(msgData);
                            },
                            childCount: msgSnapshot.data!.docs.length,
                          ),
                        );
                      },
                    ),

                    SliverToBoxAdapter(child: SizedBox(height: 16)),
                  ],
                );
              },
            ),
          ),

          // Message input
          Container(
            padding: EdgeInsets.fromLTRB(16, 10, 8, 10),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: Offset(0, -2)),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: TextField(
                        controller: _messageController,
                        maxLines: null,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: 'Add more details...',
                          hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  GestureDetector(
                    onTap: _isSending ? null : _sendMessage,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Color(0xFF1E40AF),
                        shape: BoxShape.circle,
                      ),
                      child: _isSending
                          ? Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : Icon(Icons.send, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }
}

class FeedbackPage extends StatefulWidget {
  const FeedbackPage({super.key});

  @override
  _FeedbackPageState createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _feedbackController = TextEditingController();
  double _rating = 5.0;
  String _feedbackType = 'General';
  bool _isSubmitting = false;

  final List<String> _feedbackTypes = [
    'General',
    'App Performance',
    'User Interface',
    'Driver Experience',
    'Feature Request',
    'Bug Report',
  ];

  Future<void> _submitFeedback() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSubmitting = true;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance.collection('feedback').add({
          'userId': user.uid,
          'type': _feedbackType,
          'rating': _rating,
          'feedback': _feedbackController.text.trim(),
          'submittedAt': FieldValue.serverTimestamp(),
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Thank you for your feedback!'),
            backgroundColor: Colors.green,
          ),
        );

        Navigator.pop(context);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error submitting feedback: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() {
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Send Feedback'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rate your overall experience',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 12),
              Row(
                children: [
                  Text('Rating: '),
                  Expanded(
                    child: Slider(
                      value: _rating,
                      min: 1.0,
                      max: 5.0,
                      divisions: 4,
                      label: '${_rating.toInt()} star${_rating > 1 ? 's' : ''}',
                      onChanged: (value) {
                        setState(() {
                          _rating = value;
                        });
                      },
                      activeColor: Color(0xFF1E40AF),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _feedbackType,
                decoration: InputDecoration(
                  labelText: 'Feedback Category',
                  border: OutlineInputBorder(),
                ),
                items: _feedbackTypes.map((type) {
                  return DropdownMenuItem(value: type, child: Text(type));
                }).toList(),
                onChanged: (value) {
                  setState(() {
                    _feedbackType = value!;
                  });
                },
              ),
              SizedBox(height: 16),
              TextFormField(
                controller: _feedbackController,
                maxLines: 8,
                decoration: InputDecoration(
                  labelText: 'Your feedback',
                  border: OutlineInputBorder(),
                  hintText: 'Tell us what you think...',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please provide your feedback';
                  }
                  return null;
                },
              ),
              Spacer(),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _submitFeedback,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Color(0xFF1E40AF),
                    foregroundColor: Colors.white,
                  ),
                  child: _isSubmitting
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            ),
                            SizedBox(width: 12),
                            Text('Sending...'),
                          ],
                        )
                      : Text('Send Feedback'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }
}