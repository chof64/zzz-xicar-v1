import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';

class MyDocumentsPage extends StatefulWidget {
  const MyDocumentsPage({super.key});

  @override
  _MyDocumentsPageState createState() => _MyDocumentsPageState();
}

class _MyDocumentsPageState extends State<MyDocumentsPage> {
  bool _isLoading = true;
  Map<String, dynamic>? _documentsData;
  String? _applicationStatus;

  @override
  void initState() {
    super.initState();
    _loadDocuments();
  }

  Future<void> _loadDocuments() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        final doc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .get();

        if (doc.exists) {
          setState(() {
            _documentsData = doc.data();
            _applicationStatus = _documentsData?['status'] ?? 'pending';
            _isLoading = false;
          });
        } else {
          setState(() { _isLoading = false; });
        }
      }
    } catch (e) {
      setState(() { _isLoading = false; });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading documents: $e'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  void _showImageViewer(String imageUrl, String title) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: Color(0xFF1E40AF),
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
                  GestureDetector(
                    onTap: () => Navigator.pop(ctx),
                    child: Container(
                      padding: EdgeInsets.all(4),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), shape: BoxShape.circle),
                      child: Icon(Icons.close_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.65),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
                child: InteractiveViewer(
                  panEnabled: true,
                  boundaryMargin: EdgeInsets.all(20),
                  minScale: 0.5,
                  maxScale: 4,
                  child: CachedNetworkImage(
                    imageUrl: imageUrl,
                    placeholder: (context, url) => Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF), strokeWidth: 3)),
                    ),
                    errorWidget: (context, url, error) => Padding(
                      padding: EdgeInsets.all(40),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.broken_image_rounded, size: 48, color: Colors.grey[400]),
                          SizedBox(height: 8),
                          Text('Failed to load image', style: TextStyle(color: Colors.grey[500])),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: Color(0xFFF8FAFC),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 48, height: 48, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF1E40AF))),
              SizedBox(height: 16),
              Text('Loading documents...', style: TextStyle(color: Colors.grey[500], fontSize: 15)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Color(0xFFF8FAFC),
      body: _documentsData == null ? _buildEmptyState() : _buildContent(),
    );
  }

  Widget _buildEmptyState() {
    return CustomScrollView(
      slivers: [
        _buildAppBar(),
        SliverFillRemaining(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: EdgeInsets.all(24),
                  decoration: BoxDecoration(color: Color(0xFFF0F4FF), shape: BoxShape.circle),
                  child: Icon(Icons.folder_open_rounded, size: 64, color: Color(0xFF1E40AF).withValues(alpha: 0.4)),
                ),
                SizedBox(height: 20),
                Text('No Documents Found', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                SizedBox(height: 8),
                Text('Submit your application to get started', style: TextStyle(fontSize: 15, color: Colors.grey[500])),
              ],
            ),
          ),
        ),
      ],
    );
  }

  SliverAppBar _buildAppBar() {
    return SliverAppBar(
      expandedHeight: 140,
      pinned: true,
      stretch: true,
      backgroundColor: Color(0xFF1E40AF),
      foregroundColor: Colors.white,
      leading: IconButton(
        icon: Container(
          padding: EdgeInsets.all(6),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(10)),
          child: Icon(Icons.arrow_back_ios_new_rounded, size: 18),
        ),
        onPressed: () => Navigator.pop(context),
      ),
      actions: [
        IconButton(
          icon: Container(
            padding: EdgeInsets.all(6),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.refresh_rounded, size: 22),
          ),
          onPressed: () { setState(() { _isLoading = true; }); _loadDocuments(); },
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: EdgeInsets.only(left: 56, bottom: 16, right: 56),
        title: Text('My Documents', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
        background: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
            ),
          ),
          child: Stack(
            children: [
              Positioned(right: -30, top: -30, child: Container(width: 120, height: 120, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.08)))),
              Positioned(left: -20, bottom: -20, child: Container(width: 80, height: 80, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.06)))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    return RefreshIndicator(
      onRefresh: _loadDocuments,
      color: Color(0xFF1E40AF),
      child: CustomScrollView(
        physics: AlwaysScrollableScrollPhysics(),
        slivers: [
          _buildAppBar(),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Status Card
                  _buildStatusCard(),
                  SizedBox(height: 24),

                  // Profile Section
                  if (_documentsData?['profileImageUrl'] != null) ...[
                    _buildProfileHeader(),
                    SizedBox(height: 24),
                  ],

                  // Personal Information
                  _buildSectionHeader('Personal Information', Icons.person_rounded),
                  SizedBox(height: 12),
                  _buildInfoCard([
                    _infoRow('Full Name', _documentsData?['fullName'], Icons.badge_rounded),
                    _infoRow('Address', _documentsData?['address'], Icons.home_rounded),
                    _infoRow('City', _documentsData?['city'], Icons.location_city_rounded),
                    _infoRow('Province', _documentsData?['province'], Icons.map_rounded),
                    _infoRow('Zip Code', _documentsData?['zipCode'], Icons.markunread_mailbox_rounded),
                  ]),
                  SizedBox(height: 24),

                  // License Information
                  _buildSectionHeader('License Information', Icons.credit_card_rounded),
                  SizedBox(height: 12),
                  _buildInfoCard([
                    _infoRow('License Number', _documentsData?['licenseNumber'], Icons.credit_card_rounded),
                    _infoRow('LTFRB Case Number', _documentsData?['ltfrbCaseNumber'], Icons.assignment_rounded),
                  ]),
                  SizedBox(height: 12),
                  _buildImageCard('Driver License', _documentsData?['licenseImageUrl'], Icons.badge_rounded),
                  SizedBox(height: 24),

                  // Vehicle Information
                  _buildSectionHeader('Vehicle Information', Icons.directions_car_rounded),
                  SizedBox(height: 12),
                  _buildInfoCard([
                    _infoRow('Vehicle Type', _documentsData?['vehicleType'], Icons.directions_car_rounded),
                    _infoRow('License Plate', _documentsData?['licensePlate'], Icons.confirmation_number_rounded),
                    _infoRow('Vehicle Color', _documentsData?['vehicleColor'], Icons.palette_rounded),
                    _infoRow('Body Number', _documentsData?['bodyNumber'], Icons.pin_rounded),
                    if (_documentsData?['vehicleRegistrationDate'] != null)
                      _infoRow('Registration Date', _formatDate(_documentsData!['vehicleRegistrationDate']), Icons.calendar_today_rounded),
                    if (_documentsData?['vehicleExpirationDate'] != null)
                      _buildExpiryRow(_documentsData!['vehicleExpirationDate']),
                  ]),
                  SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _buildImageCard('License Plate', _documentsData?['licensePlateImageUrl'], Icons.confirmation_number_rounded)),
                      SizedBox(width: 12),
                      Expanded(child: _buildImageCard('Vehicle', _documentsData?['vehicleImageUrl'], Icons.directions_car_rounded)),
                    ],
                  ),
                  SizedBox(height: 12),
                  _buildImageCard('LTFRB Franchise', _documentsData?['ltfrbFranchiseImageUrl'], Icons.assignment_rounded),
                  SizedBox(height: 12),
                  _buildImageCard('OR/CR', _documentsData?['orCrImageUrl'], Icons.description_rounded),
                  SizedBox(height: 24),

                  // Submission Info
                  if (_documentsData?['submittedAt'] != null)
                    _buildSubmissionTimestamp(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    Color bgColor, accentColor;
    IconData icon;
    String title, subtitle;

    switch (_applicationStatus) {
      case 'approved':
        bgColor = Color(0xFFECFDF5);
        accentColor = Color(0xFF10B981);
        icon = Icons.verified_rounded;
        title = 'Approved';
        subtitle = 'Your documents have been verified';
        break;
      case 'rejected':
        bgColor = Color(0xFFFEF2F2);
        accentColor = Color(0xFFEF4444);
        icon = Icons.cancel_rounded;
        title = 'Rejected';
        subtitle = _documentsData?['rejectionReason'] ?? 'Please update and resubmit';
        break;
      case 'pending_reapproval':
        bgColor = Color(0xFFFDF4FF);
        accentColor = Color(0xFFA855F7);
        icon = Icons.update_rounded;
        title = 'Pending Re-approval';
        subtitle = 'Your updated documents are under review';
        break;
      case 'suspended':
        bgColor = Color(0xFFFFF7ED);
        accentColor = Color(0xFFF97316);
        icon = Icons.block_rounded;
        title = 'Suspended';
        subtitle = 'Please contact support';
        break;
      default:
        bgColor = Color(0xFFFFFBEB);
        accentColor = Color(0xFFF59E0B);
        icon = Icons.hourglass_top_rounded;
        title = 'Pending Review';
        subtitle = 'Your application is being reviewed';
    }

    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accentColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: accentColor, size: 32),
          ),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Application Status', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: accentColor.withValues(alpha: 0.7), letterSpacing: 0.5)),
                SizedBox(height: 4),
                Text(title, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: accentColor)),
                SizedBox(height: 4),
                Text(subtitle, style: TextStyle(fontSize: 13, color: Colors.grey[600], height: 1.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileHeader() {
    final profileUrl = _documentsData?['profileImageUrl'];
    final name = _documentsData?['fullName'] ?? 'Driver';
    return Center(
      child: Column(
        children: [
          GestureDetector(
            onTap: profileUrl != null ? () => _showImageViewer(profileUrl, 'Profile Photo') : null,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Color(0xFF1E40AF), width: 3),
                boxShadow: [BoxShadow(color: Color(0xFF1E40AF).withValues(alpha: 0.2), blurRadius: 16, offset: Offset(0, 4))],
              ),
              child: CircleAvatar(
                radius: 48,
                backgroundColor: Color(0xFFF0F4FF),
                backgroundImage: profileUrl != null ? CachedNetworkImageProvider(profileUrl) : null,
                child: profileUrl == null ? Icon(Icons.person_rounded, size: 48, color: Color(0xFF1E40AF)) : null,
              ),
            ),
          ),
          SizedBox(height: 12),
          Text(name, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF111827))),
          if (_documentsData?['email'] != null) ...[
            SizedBox(height: 4),
            Text(_documentsData!['email'], style: TextStyle(fontSize: 14, color: Colors.grey[500])),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(8),
          decoration: BoxDecoration(color: Color(0xFF1E40AF).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, color: Color(0xFF1E40AF), size: 20),
        ),
        SizedBox(width: 10),
        Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF111827))),
      ],
    );
  }

  Widget _buildInfoCard(List<Widget> rows) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(
        children: List.generate(rows.length, (i) {
          return Column(
            children: [
              rows[i],
              if (i < rows.length - 1) Divider(height: 1, indent: 56, color: Color(0xFFF3F4F6)),
            ],
          );
        }),
      ),
    );
  }

  Widget _infoRow(String label, String? value, IconData icon) {
    final hasValue = value != null && value.isNotEmpty;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: hasValue ? Color(0xFF6B7280) : Colors.grey[400], size: 20),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey[400], letterSpacing: 0.3)),
                SizedBox(height: 3),
                Text(
                  hasValue ? value : 'Not provided',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: hasValue ? FontWeight.w600 : FontWeight.w400,
                    color: hasValue ? Color(0xFF111827) : Colors.grey[400],
                  ),
                ),
              ],
            ),
          ),
          if (hasValue) Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 18),
        ],
      ),
    );
  }

  Widget _buildExpiryRow(dynamic expiryTimestamp) {
    final DateTime expiryDate;
    if (expiryTimestamp is Timestamp) {
      expiryDate = expiryTimestamp.toDate();
    } else {
      return _infoRow('Registration Expiry', 'Unknown', Icons.event_rounded);
    }
    final isExpired = expiryDate.isBefore(DateTime.now());
    final formatted = '${expiryDate.month.toString().padLeft(2, '0')}/${expiryDate.day.toString().padLeft(2, '0')}/${expiryDate.year}';
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(Icons.event_rounded, color: isExpired ? Color(0xFFDC2626) : Color(0xFF6B7280), size: 20),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Registration Expiry', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey[400], letterSpacing: 0.3)),
                SizedBox(height: 3),
                Text(
                  formatted,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: isExpired ? Color(0xFFDC2626) : Color(0xFF111827),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isExpired ? Color(0xFFFEE2E2) : Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              isExpired ? 'EXPIRED' : 'VALID',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isExpired ? Color(0xFFDC2626) : Color(0xFF16A34A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageCard(String label, String? imageUrl, IconData icon) {
    final hasImage = imageUrl != null && imageUrl.isNotEmpty;
    return GestureDetector(
      onTap: hasImage ? () => _showImageViewer(imageUrl, label) : null,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: Offset(0, 2))],
          border: hasImage ? Border.all(color: Color(0xFF10B981).withValues(alpha: 0.3)) : null,
        ),
        child: hasImage
            ? Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: SizedBox(
                      height: 160,
                      width: double.infinity,
                      child: CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                          color: Color(0xFFF0F4FF),
                          child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF1E40AF))),
                        ),
                        errorWidget: (_, __, ___) => Container(
                          color: Color(0xFFFEF2F2),
                          child: Center(child: Icon(Icons.broken_image_rounded, color: Colors.grey[400], size: 40)),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8, right: 8,
                    child: Container(
                      padding: EdgeInsets.all(6),
                      decoration: BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)]),
                      child: Icon(Icons.check_rounded, color: Colors.white, size: 14),
                    ),
                  ),
                  Positioned(
                    bottom: 0, left: 0, right: 0,
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.vertical(bottom: Radius.circular(15)),
                        gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black54, Colors.transparent]),
                      ),
                      child: Row(
                        children: [
                          Icon(icon, color: Colors.white, size: 16),
                          SizedBox(width: 8),
                          Text(label, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                          Spacer(),
                          Icon(Icons.zoom_in_rounded, color: Colors.white70, size: 18),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                child: Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(12)),
                      child: Icon(icon, color: Colors.grey[400], size: 22),
                    ),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: Color(0xFF111827))),
                          SizedBox(height: 2),
                          Text('Not uploaded', style: TextStyle(color: Colors.grey[400], fontSize: 13)),
                        ],
                      ),
                    ),
                    Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 20),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildSubmissionTimestamp() {
    final timestamp = _documentsData!['submittedAt'] as Timestamp;
    final date = timestamp.toDate();
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color(0xFFF0F4FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Color(0xFF1E40AF).withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Icon(Icons.access_time_rounded, color: Color(0xFF1E40AF), size: 20),
          SizedBox(width: 12),
          Text(
            'Submitted on ${date.day}/${date.month}/${date.year} at ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}',
            style: TextStyle(fontSize: 13, color: Color(0xFF1E40AF), fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  String _formatDate(dynamic value) {
    if (value is Timestamp) {
      final d = value.toDate();
      return '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}/${d.year}';
    }
    return 'N/A';
  }
}
