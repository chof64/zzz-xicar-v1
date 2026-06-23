import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';

class RatingsReviewPage extends StatefulWidget {
  const RatingsReviewPage({super.key});

  @override
  _RatingsReviewPageState createState() => _RatingsReviewPageState();
}

class _RatingsReviewPageState extends State<RatingsReviewPage> with SingleTickerProviderStateMixin {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  
  bool _loading = true;
  double _averageRating = 0.0;
  int _totalRatings = 0;
  double _averageCleanliness = 0.0;
  int _totalCleanlinessRatings = 0;
  
  List<Map<String, dynamic>> _ratings = [];
  List<Map<String, dynamic>> _cleanlinessRatings = [];
  List<Map<String, dynamic>> _allRatings = [];
  List<Map<String, dynamic>> _allCleanlinessRatings = [];
  
  String _selectedFilter = 'All Time';
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadRatings();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadRatings() async {
    setState(() => _loading = true);
    
    try {
      final userId = _auth.currentUser?.uid;
      if (userId == null) return;

      // Load DriversRating
      final ratingsDoc = await _firestore
          .collection('DriversRating')
          .doc(userId)
          .get();

      if (ratingsDoc.exists) {
        final data = ratingsDoc.data();
        final ratingsArray = data?['ratings'] as List<dynamic>? ?? [];
        
        _allRatings = ratingsArray.map((r) => {
          'bookingId': r['bookingId'],
          'rating': (r['rating'] ?? 0).toDouble(),
          'review': r['review'],
          'userName': r['userName'],
          'userProfileImage': r['userProfileImage'],
          'createdAt': r['createdAt'],
        }).toList();

        // Sort by date (newest first)
        _allRatings.sort((a, b) {
          final aDate = (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
          final bDate = (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
          return bDate.compareTo(aDate);
        });
      }

      // Load DriverCleanliness
      final cleanlinessDoc = await _firestore
          .collection('DriverCleanliness')
          .doc(userId)
          .get();

      if (cleanlinessDoc.exists) {
        final data = cleanlinessDoc.data();
        final ratingsMap = data?['ratings'] as Map<String, dynamic>? ?? {};
        
        _allCleanlinessRatings = ratingsMap.entries.map((entry) {
          final ratingData = entry.value as Map<String, dynamic>;
          return {
            'bookingId': ratingData['bookingId'],
            'cleanlinessRating': (ratingData['cleanlinessRating'] ?? 0).toDouble(),
            'userName': ratingData['user']?['name'],
            'userUid': ratingData['user']?['uid'],
            'createdAt': ratingData['createdAt'],
          };
        }).toList();

        // Sort by date (newest first)
        _allCleanlinessRatings.sort((a, b) {
          final aDate = (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
          final bDate = (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
          return bDate.compareTo(aDate);
        });
      }

      _applyDateFilter();
      setState(() => _loading = false);
    } catch (e) {
      setState(() => _loading = false);
    }
  }

  void _applyDateFilter() {
    final now = DateTime.now();
    DateTime cutoffDate;

    switch (_selectedFilter) {
      case 'Last 7 Days':
        cutoffDate = now.subtract(Duration(days: 7));
        break;
      case 'Last 30 Days':
        cutoffDate = now.subtract(Duration(days: 30));
        break;
      case 'Last 3 Months':
        cutoffDate = now.subtract(Duration(days: 90));
        break;
      case 'Last 6 Months':
        cutoffDate = now.subtract(Duration(days: 180));
        break;
      default:
        // All Time
        _ratings = _allRatings;
        _cleanlinessRatings = _allCleanlinessRatings;
        _calculateAverages();
        return;
    }

    // Filter ratings by date
    _ratings = _allRatings.where((r) {
      final createdAt = (r['createdAt'] as Timestamp?)?.toDate();
      return createdAt != null && createdAt.isAfter(cutoffDate);
    }).toList();

    _cleanlinessRatings = _allCleanlinessRatings.where((r) {
      final createdAt = (r['createdAt'] as Timestamp?)?.toDate();
      return createdAt != null && createdAt.isAfter(cutoffDate);
    }).toList();

    _calculateAverages();
  }

  void _calculateAverages() {
    // Calculate service rating average
    if (_ratings.isNotEmpty) {
      double sum = _ratings.fold(0.0, (sum, r) => sum + r['rating']);
      _averageRating = sum / _ratings.length;
      _totalRatings = _ratings.length;
    } else {
      _averageRating = 0.0;
      _totalRatings = 0;
    }

    // Calculate cleanliness average
    if (_cleanlinessRatings.isNotEmpty) {
      double sum = _cleanlinessRatings.fold(0.0, (sum, r) => sum + r['cleanlinessRating']);
      _averageCleanliness = sum / _cleanlinessRatings.length;
      _totalCleanlinessRatings = _cleanlinessRatings.length;
    } else {
      _averageCleanliness = 0.0;
      _totalCleanlinessRatings = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          'Ratings & Reviews',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        backgroundColor: Color(0xFF1E40AF),
        elevation: 0,
        iconTheme: IconThemeData(color: Colors.white),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          tabs: [
            Tab(text: 'Service'),
            Tab(text: 'Cleanliness'),
          ],
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)))
          : Column(
              children: [
                _buildFilterBar(),
                _buildStatisticsHeader(),
                Expanded(
                  child: RefreshIndicator(
                    color: Color(0xFF1E40AF),
                    onRefresh: _loadRatings,
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildServiceRatingsTab(),
                        _buildCleanlinessRatingsTab(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(Icons.filter_list, color: Color(0xFF1E40AF), size: 20),
          SizedBox(width: 8),
          Text(
            'Filter:',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: Color(0xFF1E40AF),
              fontSize: 14,
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('All Time'),
                  _buildFilterChip('Last 7 Days'),
                  _buildFilterChip('Last 30 Days'),
                  _buildFilterChip('Last 3 Months'),
                  _buildFilterChip('Last 6 Months'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label) {
    final isSelected = _selectedFilter == label;
    return Padding(
      padding: EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        selected: isSelected,
        onSelected: (selected) {
          setState(() {
            _selectedFilter = label;
            _applyDateFilter();
          });
        },
        selectedColor: Color(0xFF1E40AF),
        checkmarkColor: Colors.white,
        labelStyle: TextStyle(
          color: isSelected ? Colors.white : Color(0xFF1E40AF),
        ),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isSelected ? Color(0xFF1E40AF) : Colors.grey[300]!,
          ),
        ),
      ),
    );
  }

  Widget _buildStatisticsHeader() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
        ),
      ),
      padding: EdgeInsets.all(20),
      child: Row(
        children: [
          Expanded(
            child: _buildStatCard(
              icon: Icons.star_rounded,
              value: _totalRatings > 0 ? _averageRating.toStringAsFixed(1) : '-',
              label: 'Service',
              count: _totalRatings,
            ),
          ),
          SizedBox(width: 16),
          Expanded(
            child: _buildStatCard(
              icon: Icons.cleaning_services_rounded,
              value: _totalCleanlinessRatings > 0 ? _averageCleanliness.toStringAsFixed(1) : '-',
              label: 'Cleanliness',
              count: _totalCleanlinessRatings,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required IconData icon,
    required String value,
    required String label,
    required int count,
  }) {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Color(0xFF1E40AF).withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Color(0xFF1E40AF), size: 28),
          ),
          SizedBox(height: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E40AF),
              height: 1,
            ),
          ),
          SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.grey[700],
            ),
          ),
          SizedBox(height: 2),
          Text(
            '$count ${count == 1 ? 'review' : 'reviews'}',
            style: TextStyle(
              fontSize: 11,
              color: Colors.grey[500],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServiceRatingsTab() {
    if (_ratings.isEmpty) {
      return _buildEmptyState(
        icon: Icons.star_outline_rounded,
        message: 'No service ratings yet',
        subtitle: 'Complete trips to receive ratings from passengers',
      );
    }

    return ListView.builder(
      padding: EdgeInsets.all(16),
      itemCount: _ratings.length,
      itemBuilder: (context, index) => _buildServiceRatingCard(_ratings[index]),
    );
  }

  Widget _buildCleanlinessRatingsTab() {
    if (_cleanlinessRatings.isEmpty) {
      return _buildEmptyState(
        icon: Icons.cleaning_services_outlined,
        message: 'No cleanliness ratings yet',
        subtitle: 'Passengers will rate your vehicle cleanliness',
      );
    }

    return ListView.builder(
      padding: EdgeInsets.all(16),
      itemCount: _cleanlinessRatings.length,
      itemBuilder: (context, index) => _buildCleanlinessRatingCard(_cleanlinessRatings[index]),
    );
  }

  Widget _buildServiceRatingCard(Map<String, dynamic> rating) {
    final createdAt = rating['createdAt'] as Timestamp?;
    final dateStr = createdAt != null
        ? DateFormat('MMM d, yyyy • h:mm a').format(createdAt.toDate())
        : 'Unknown date';

    return Card(
      margin: EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey[200]!, width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Color(0xFF1E40AF).withOpacity(0.2), width: 2),
                  ),
                  child: CircleAvatar(
                    radius: 24,
                    backgroundImage: rating['userProfileImage'] != null && rating['userProfileImage'].toString().isNotEmpty
                        ? NetworkImage(rating['userProfileImage'])
                        : null,
                    backgroundColor: Color(0xFF1E40AF).withOpacity(0.1),
                    child: rating['userProfileImage'] == null || rating['userProfileImage'].toString().isEmpty
                        ? Icon(Icons.person_rounded, color: Color(0xFF1E40AF), size: 24)
                        : null,
                  ),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rating['userName'] ?? 'Anonymous',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.grey[900],
                        ),
                      ),
                      SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(Icons.access_time_rounded, size: 12, color: Colors.grey[500]),
                          SizedBox(width: 4),
                          Text(
                            dateStr,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Color(0xFFFBBF24),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star_rounded, color: Colors.white, size: 16),
                      SizedBox(width: 4),
                      Text(
                        rating['rating'].toStringAsFixed(1),
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            
            if (rating['review'] != null && rating['review'].toString().isNotEmpty) ...[
              SizedBox(height: 12),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey[50],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  rating['review'],
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[800],
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCleanlinessRatingCard(Map<String, dynamic> rating) {
    final createdAt = rating['createdAt'] as Timestamp?;
    final dateStr = createdAt != null
        ? DateFormat('MMM d, yyyy • h:mm a').format(createdAt.toDate())
        : 'Unknown date';

    return Card(
      margin: EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey[200]!, width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Color(0xFF0EA5E9).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.cleaning_services_rounded,
                color: Color(0xFF0EA5E9),
                size: 28,
              ),
            ),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rating['userName'] ?? 'Anonymous',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.grey[900],
                    ),
                  ),
                  SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(Icons.access_time_rounded, size: 12, color: Colors.grey[500]),
                      SizedBox(width: 4),
                      Text(
                        dateStr,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Color(0xFF0EA5E9),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.star_rounded, color: Colors.white, size: 16),
                  SizedBox(width: 4),
                  Text(
                    rating['cleanlinessRating'].toStringAsFixed(1),
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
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

  Widget _buildEmptyState({
    required IconData icon,
    required String message,
    required String subtitle,
  }) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(48),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: Color(0xFF1E40AF).withOpacity(0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 56,
                color: Color(0xFF1E40AF).withOpacity(0.4),
              ),
            ),
            SizedBox(height: 24),
            Text(
              message,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.grey[800],
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 8),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[600],
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
