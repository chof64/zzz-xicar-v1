import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'navigation_page_complete.dart';

class BookingHistoryPage extends StatefulWidget {
  const BookingHistoryPage({super.key});

  @override
  _BookingHistoryPageState createState() => _BookingHistoryPageState();
}

class _BookingHistoryPageState extends State<BookingHistoryPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  DateTime? _selectedFromDate;
  DateTime? _selectedToDate;
  String? _riderId;
  Map<String, Map<String, dynamic>> _ratingsCache = {}; // Cache ratings by bookingId

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _initializeRiderId();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _initializeRiderId() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _riderId = prefs.getString('user_id');
    });
    
    // Load ratings cache
    if (_riderId != null) {
      await _loadRatingsCache();
    }
  }
  
  // Load all ratings for this driver into cache
  Future<void> _loadRatingsCache() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      
      final driverRatingDoc = await FirebaseFirestore.instance
          .collection('DriversRating')
          .doc(user.uid)
          .get();
      
      if (driverRatingDoc.exists && driverRatingDoc.data() != null) {
        final ratingsArray = driverRatingDoc.data()!['ratings'] as List<dynamic>? ?? [];
        
        Map<String, Map<String, dynamic>> cache = {};
        for (var ratingMap in ratingsArray) {
          if (ratingMap is Map<String, dynamic>) {
            final bookingId = ratingMap['bookingId'] as String?;
            if (bookingId != null) {
              cache[bookingId] = {
                'rating': (ratingMap['rating'] as num?)?.toDouble() ?? 0.0,
                'review': ratingMap['review'] as String?,
                'userName': ratingMap['userName'] as String?,
                'createdAt': ratingMap['createdAt'],
              };
            }
          }
        }
        
        setState(() {
          _ratingsCache = cache;
        });
        
      }
    } catch (e) {
    }
  }

  // 🔥 REAL-TIME: Build query stream for progress bookings
  Stream<QuerySnapshot> _getProgressBookingsStream() {
    if (_riderId == null) return Stream.empty();
    
    Query query = FirebaseFirestore.instance
        .collection('bookings')
        .where('riderId', isEqualTo: _riderId)
        .where('status', whereIn: ['accepted', 'scheduled_accepted', 'queued', 'in_progress', 'picked_up', 'arrived']);

    if (_selectedFromDate != null) {
      query = query.where('acceptedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(_selectedFromDate!));
    }

    if (_selectedToDate != null) {
      DateTime endDate = _selectedToDate!.add(Duration(days: 1));
      query = query.where('acceptedAt', isLessThan: Timestamp.fromDate(endDate));
    }

    return query.orderBy('acceptedAt', descending: true).snapshots();
  }

  // 🔥 REAL-TIME: Build query stream for completed bookings
  Stream<QuerySnapshot> _getCompletedBookingsStream() {
    if (_riderId == null) return Stream.empty();
    
    Query query = FirebaseFirestore.instance
        .collection('bookings')
        .where('riderId', isEqualTo: _riderId)
        .where('status', whereIn: ['completed', 'cancelled']);

    if (_selectedFromDate != null) {
      query = query.where('updatedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(_selectedFromDate!));
    }

    if (_selectedToDate != null) {
      DateTime endDate = _selectedToDate!.add(Duration(days: 1));
      query = query.where('updatedAt', isLessThan: Timestamp.fromDate(endDate));
    }

    return query.orderBy('updatedAt', descending: true).snapshots();
  }

  Future<void> _selectDateRange() async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _selectedFromDate != null && _selectedToDate != null
          ? DateTimeRange(start: _selectedFromDate!, end: _selectedToDate!)
          : null,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: Color(0xFF1E40AF),
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _selectedFromDate = picked.start;
        _selectedToDate = picked.end;
      });
    }
  }

  void _clearDateFilter() {
    setState(() {
      _selectedFromDate = null;
      _selectedToDate = null;
    });
  }

  String _getDateRangeText() {
    if (_selectedFromDate == null || _selectedToDate == null) {
      return 'Select Date Range';
    }
    final formatter = DateFormat('MMM d, y');
    return '${formatter.format(_selectedFromDate!)} - ${formatter.format(_selectedToDate!)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: Text(
          'Booking History',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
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
          labelStyle: TextStyle(fontWeight: FontWeight.bold),
          tabs: [
            Tab(text: 'In Progress'),
            Tab(text: 'Completed'),
          ],
        ),
      ),
      body: Column(
        children: [
          // Date Filter Section
          Container(
            padding: EdgeInsets.all(16),
            color: Colors.white,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: _selectDateRange,
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey[300]!),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.date_range, color: Color(0xFF1E40AF), size: 20),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _getDateRangeText(),
                              style: TextStyle(
                                color: _selectedFromDate != null ? Colors.black : Colors.grey[600],
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_selectedFromDate != null) ...[
                  SizedBox(width: 8),
                  IconButton(
                    onPressed: _clearDateFilter,
                    icon: Icon(Icons.clear, color: Colors.grey[600]),
                    tooltip: 'Clear Filter',
                  ),
                ],
              ],
            ),
          ),
          
          // Tab Content with REAL-TIME StreamBuilder 🔥
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // Progress Tab - REAL-TIME
                _buildStreamBookingList(_getProgressBookingsStream(), 'No bookings in progress'),
                // Completed Tab - REAL-TIME
                _buildStreamBookingList(_getCompletedBookingsStream(), 'No completed bookings'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 REAL-TIME: StreamBuilder for booking list
  Widget _buildStreamBookingList(Stream<QuerySnapshot> stream, String emptyMessage) {
    return StreamBuilder<QuerySnapshot>(
      stream: stream,
      builder: (context, snapshot) {
        // Loading state
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(
            child: CircularProgressIndicator(
              color: Color(0xFF1E40AF),
            ),
          );
        }

        // Error state
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, size: 64, color: Colors.red[300]),
                SizedBox(height: 16),
                Text(
                  'Error loading bookings',
                  style: TextStyle(fontSize: 18, color: Colors.grey[600]),
                ),
                SizedBox(height: 8),
                Text(
                  '${snapshot.error}',
                  style: TextStyle(fontSize: 14, color: Colors.grey[500]),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        }

        // Empty state
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.inbox_outlined, size: 64, color: Colors.grey[400]),
                SizedBox(height: 16),
                Text(
                  emptyMessage,
                  style: TextStyle(fontSize: 18, color: Colors.grey[600]),
                ),
              ],
            ),
          );
        }

        // Convert docs to booking list
        final bookings = snapshot.data!.docs.map((doc) {
          final data = doc.data() as Map<String, dynamic>;
          data['id'] = doc.id;
          return data;
        }).toList();

        // Show booking list
        return RefreshIndicator(
          color: Color(0xFF1E40AF),
          onRefresh: () async {
            // Stream auto-refreshes, just show feedback
            await Future.delayed(Duration(milliseconds: 300));
          },
          child: ListView.builder(
            padding: EdgeInsets.all(16),
            itemCount: bookings.length,
            itemBuilder: (context, index) {
              final booking = bookings[index];
              return BookingHistoryCard(
                booking: booking,
                onTap: () => _showBookingDetails(booking),
                onStartTrip: _startTrip,
                onCompleteTrip: _completeTrip,
                onCancelTrip: _cancelTrip,
                ratingsCache: _ratingsCache,
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildBookingList(List<Map<String, dynamic>> bookings, bool isLoading, String emptyMessage) {
    if (isLoading) {
      return Center(
        child: CircularProgressIndicator(
          color: Color(0xFF1E40AF),
        ),
      );
    }

    if (bookings.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.inbox_outlined,
              size: 80,
              color: Colors.grey[400],
            ),
            SizedBox(height: 16),
            Text(
              emptyMessage,
              style: TextStyle(
                fontSize: 18,
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.all(16),
      itemCount: bookings.length,
      itemBuilder: (context, index) {
        final booking = bookings[index];
        return BookingHistoryCard(
          booking: booking,
          onTap: () => _showBookingDetails(booking),
          onStartTrip: _startTrip,
          onCompleteTrip: _completeTrip,
          onCancelTrip: _cancelTrip,
          ratingsCache: _ratingsCache,
        );
      },
    );
  }

  void _showBookingDetails(Map<String, dynamic> booking) {
    final status = booking['status'];
    
    // If booking is in progress (accepted, in_progress, picked_up), redirect to navigation page
    if (status == 'accepted' || status == 'scheduled_accepted' || status == 'queued' ||
        status == 'in_progress' || status == 'picked_up' || status == 'arrived') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => NavigationPage(booking: booking),
        ),
      );
      return;
    }

    // Show booking details modal for completed and cancelled bookings
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => BookingDetailModal(booking: booking),
    );
  }

  Future<void> _startTrip(String bookingId) async {
    try {
      // First update the booking status
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .update({
        'status': 'in_progress',
        'startedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // Fetch the complete booking data
      final bookingDoc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .get();

      if (!bookingDoc.exists) {
        throw Exception('Booking not found');
      }

      final booking = bookingDoc.data()!;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Trip started successfully! Navigation started.'),
          backgroundColor: Colors.green,
        ),
      );

      // Navigate to navigation page
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => NavigationPage(booking: booking),
        ),
      );

      // Stream will auto-update the lists
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to start trip. Please try again.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _completeTrip(String bookingId) async {
    try {
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .update({
        'status': 'completed',
        'completedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Trip completed successfully!'),
          backgroundColor: Colors.green,
        ),
      );

      // Stream will auto-update the lists
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to complete trip. Please try again.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _cancelTrip(String bookingId) async {
    try {
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .update({
        'status': 'cancelled',
        'cancelledAt': FieldValue.serverTimestamp(),
        'cancelledBy': 'rider',
        'cancellationReason': 'Cancelled by Driver',
        'updatedAt': FieldValue.serverTimestamp(),
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Trip cancelled successfully!'),
          backgroundColor: Colors.orange,
        ),
      );

      // Stream will auto-update the lists
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to cancel trip. Please try again.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

class BookingHistoryCard extends StatelessWidget {
  final Map<String, dynamic> booking;
  final VoidCallback onTap;
  final Function(String)? onStartTrip;
  final Function(String)? onCompleteTrip;
  final Function(String)? onCancelTrip;
  final Map<String, Map<String, dynamic>> ratingsCache;

  const BookingHistoryCard({
    super.key,
    required this.booking,
    required this.onTap,
    this.onStartTrip,
    this.onCompleteTrip,
    this.onCancelTrip,
    required this.ratingsCache,
  });

  @override
  Widget build(BuildContext context) {
    final String status = booking['status'] ?? 'unknown';
    final DateTime? acceptedAt = booking['acceptedAt']?.toDate();
    final DateTime? completedAt = booking['completedAt']?.toDate();
    final DateTime? scheduledDateTime = booking['scheduledDateTime']?.toDate();
    
    // For scheduled bookings, show the scheduled date instead of accepted/completed date
    final DateTime displayDate = status == 'scheduled_accepted' && scheduledDateTime != null 
        ? scheduledDateTime 
        : (completedAt ?? acceptedAt ?? DateTime.now());
    
    Color statusColor;
    IconData statusIcon;
    String statusText;

    switch (status) {
      case 'accepted':
        statusColor = Colors.blue;
        statusIcon = Icons.check_circle;
        statusText = 'Accepted';
        break;
      case 'queued':  // 🔥 NEW STATUS
        statusColor = Colors.purple;
        statusIcon = Icons.queue;
        statusText = 'Queued (Next Order)';
        break;
      case 'scheduled_accepted':
        statusColor = Colors.purple;
        statusIcon = Icons.schedule;
        statusText = 'Scheduled';
        break;
      case 'in_progress':
        statusColor = Colors.orange;
        statusIcon = Icons.directions_car;
        statusText = 'In Progress';
        break;
      case 'picked_up':
        statusColor = Colors.teal;
        statusIcon = Icons.person_pin_circle;
        statusText = 'Picked Up - En Route';
        break;
      case 'arrived':
        statusColor = Colors.green;
        statusIcon = Icons.location_on;
        statusText = 'Arrived';
        break;
      case 'completed':
        statusColor = Colors.green;
        statusIcon = Icons.check_circle;
        statusText = 'Completed';
        break;
      case 'cancelled':
        statusColor = Colors.red;
        statusIcon = Icons.cancel;
        // Check who cancelled the booking
        if (booking['cancelledBy'] == 'user') {
          statusText = 'Cancelled by Customer';
        } else if (booking['cancelledBy'] == 'rider') {
          statusText = 'Cancelled by You';
        } else {
          statusText = 'Cancelled';
        }
        break;
      default:
        statusColor = Colors.grey;
        statusIcon = Icons.help;
        statusText = 'Unknown';
    }

    return Container(
      margin: EdgeInsets.only(bottom: 12),
      child: Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with status and fare
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(statusIcon, size: 14, color: statusColor),
                          SizedBox(width: 4),
                          Text(
                            statusText,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if ((booking['bookingType'] == 'later' || booking['bookingType'] == 'scheduled' || booking['status'] == 'scheduled_accepted') && !_isScheduledTimeArrived(booking)) ...[
                      SizedBox(width: 8),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.purple.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.purple.withOpacity(0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.schedule, size: 12, color: Colors.purple),
                            SizedBox(width: 4),
                            Text(
                              'Scheduled',
                              style: TextStyle(
                                color: Colors.purple,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    Spacer(),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            '₱${booking['fare']?.toStringAsFixed(2) ?? '0.00'}',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        // Show tip and total if exists
                        if (booking['tipAmount'] != null && booking['tipAmount'] > 0) ...[
                          SizedBox(height: 2),
                          Text(
                            '+₱${booking['tipAmount']?.toStringAsFixed(2)} tip',
                            style: TextStyle(
                              color: Colors.orange[700],
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Total: ₱${booking['totalAmount']?.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: Color(0xFF1E40AF),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                
                SizedBox(height: 12),
                
                // Customer info
                Row(
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundImage: booking['userProfileImage'] != null
                          ? NetworkImage(booking['userProfileImage'])
                          : null,
                      backgroundColor: Color(0xFF1E40AF),
                      child: booking['userProfileImage'] == null
                          ? Icon(Icons.person, color: Colors.white, size: 16)
                          : null,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            booking['userName'] ?? 'Unknown User',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            DateFormat('MMM d, y • h:mm a').format(displayDate),
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                
                SizedBox(height: 12),
                
                // Route
                Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: Colors.green,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            booking['pickupLocation'] ?? 'Unknown pickup',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey[800],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      children: [
                        SizedBox(width: 4),
                        Container(
                          width: 1,
                          height: 12,
                          color: Colors.grey[300],
                        ),
                        SizedBox(width: 11),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            booking['destination'] ?? 'Unknown destination',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey[800],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                
                SizedBox(height: 8),
                
                // Rating display for completed rides
                if (status == 'completed' && ratingsCache.containsKey(booking['id'])) ...[
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.amber.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.amber.withOpacity(0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.star, size: 16, color: Colors.amber[700]),
                        SizedBox(width: 4),
                        Text(
                          '${ratingsCache[booking['id']]!['rating'].toStringAsFixed(1)} Rating',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.amber[900],
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (ratingsCache[booking['id']]!['review'] != null && 
                            ratingsCache[booking['id']]!['review'].toString().isNotEmpty) ...[
                          SizedBox(width: 4),
                          Text(
                            '•',
                            style: TextStyle(color: Colors.grey[400], fontSize: 12),
                          ),
                          SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              '"${ratingsCache[booking['id']]!['review']}"',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey[700],
                                fontStyle: FontStyle.italic,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: 8),
                ],
                
                // Payment method and actions
                Row(
                  children: [
                    Icon(Icons.payment, size: 16, color: Colors.grey[600]),
                    SizedBox(width: 4),
                    Text(
                      booking['paymentMethod']?.toUpperCase() ?? 'CASH',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey[600],
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Spacer(),
                    // Removed action buttons for in_progress - user navigates to navigation page
                    Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey[400]),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionButton(String text, Color color, VoidCallback onPressed) {
    return SizedBox(
      height: 24,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 0),
          minimumSize: Size(0, 24),
          textStyle: TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(text),
      ),
    );
  }

  bool _isScheduledTimeArrived(Map<String, dynamic> booking) {
    final scheduledDateTime = booking['scheduledDateTime'];
    if (scheduledDateTime == null) return false;

    try {
      DateTime scheduledTime;
      if (scheduledDateTime is Timestamp) {
        scheduledTime = scheduledDateTime.toDate();
      } else if (scheduledDateTime is DateTime) {
        scheduledTime = scheduledDateTime;
      } else {
        return false;
      }

      final now = DateTime.now();
      // Consider it arrived if it's within 5 minutes of scheduled time or has passed
      return now.isAfter(scheduledTime.subtract(Duration(minutes: 5)));
    } catch (e) {
      return false;
    }
  }
}

class BookingDetailModal extends StatelessWidget {
  final Map<String, dynamic> booking;

  const BookingDetailModal({super.key, required this.booking});

  @override
  Widget build(BuildContext context) {
    final DateTime? createdAt = booking['createdAt']?.toDate();
    final DateTime? acceptedAt = booking['acceptedAt']?.toDate();
    final DateTime? startedAt = booking['startedAt']?.toDate();
    final DateTime? completedAt = booking['completedAt']?.toDate();

    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
        ),
      ),
      child: Column(
        children: [
          // Handle
          Container(
            margin: EdgeInsets.only(top: 10),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey[300],
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          
          // Header
          Padding(
            padding: EdgeInsets.all(20),
            child: Row(
              children: [
                Text(
                  'Booking Details',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E40AF),
                  ),
                ),
                Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, color: Colors.grey[600]),
                ),
              ],
            ),
          ),
          
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Customer Information
                  _buildSection(
                    'Customer Information',
                    [
                      _buildDetailRow('Name', booking['userName'] ?? 'Unknown'),
                      _buildDetailRow('Phone', booking['userPhone'] ?? 'Not provided'),
                      _buildDetailRow('Email', booking['userEmail'] ?? 'Not provided'),
                    ],
                  ),
                  
                  // Trip Information
                  _buildSection(
                    'Trip Information',
                    [
                      _buildDetailRow('Status', booking['status']?.toUpperCase() ?? 'UNKNOWN'),
                      _buildDetailRow('Booking Type', booking['bookingType']?.toUpperCase() ?? 'NOW'),
                      _buildDetailRow('Payment Method', booking['paymentMethod']?.toUpperCase() ?? 'CASH'),
                      _buildDetailRow('Payment Status', _formatPaymentStatus(booking)),
                      _buildDetailRow('Fare', '₱${booking['fare']?.toStringAsFixed(2) ?? '0.00'}'),
                      // ELLIECODE — XICAR commission is shown here in booking
                      // history (it's hidden in the live booking views).
                      ...(() {
                        final fare = (booking['fare'] as num?)?.toDouble() ?? 0.0;
                        final rate =
                            (booking['commissionRateValue'] as num?)?.toDouble() ?? 0.15;
                        final commission =
                            (booking['commissionFee'] as num?)?.toDouble() ?? (fare * rate);
                        final earnings = fare - commission;
                        return [
                          _buildDetailRow(
                            'XICAR Commission (${(rate * 100).toStringAsFixed(0)}%)',
                            '-₱${commission.toStringAsFixed(2)}',
                          ),
                          _buildDetailRow(
                            'Driver Earnings',
                            '₱${earnings.toStringAsFixed(2)}',
                          ),
                        ];
                      })(),
                      if (booking['scheduledDateTime'] != null) ...[
                        _buildDetailRow('Scheduled Date & Time', _formatScheduledDateTime(booking['scheduledDateTime'])),
                      ],
                    ],
                  ),
                  
                  // Locations
                  _buildSection(
                    'Locations',
                    [
                      _buildLocationRow('Pickup', booking['pickupLocation'] ?? 'Unknown', Colors.green),
                      _buildLocationRow('Destination', booking['destination'] ?? 'Unknown', Colors.red),
                    ],
                  ),
                  
                  // Notes
                  if (booking['notes']?.isNotEmpty == true)
                    _buildSection(
                      'Notes',
                      [
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.grey[100],
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            booking['notes'],
                            style: TextStyle(fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                  
                  // Timeline
                  _buildSection(
                    'Timeline',
                    [
                      if (createdAt != null)
                        _buildTimelineItem('Booking Created', createdAt, Icons.add_circle, Colors.blue),
                      if (acceptedAt != null && booking['status'] == 'scheduled_accepted')
                        _buildTimelineItem('Scheduled Booking Accepted', acceptedAt, Icons.schedule, Colors.purple),
                      if (acceptedAt != null && booking['status'] != 'scheduled_accepted')
                        _buildTimelineItem('Booking Accepted', acceptedAt, Icons.check_circle, Colors.green),
                      if (startedAt != null)
                        _buildTimelineItem('Trip Started', startedAt, Icons.directions_car, Colors.orange),
                      if (completedAt != null)
                        _buildTimelineItem('Trip Completed', completedAt, Icons.flag, Colors.green),
                    ],
                  ),
                  
                  SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1E40AF),
          ),
        ),
        SizedBox(height: 12),
        ...children,
        SizedBox(height: 24),
      ],
    );
  }

  /// Format paymentStatus for display. Completed rides — including cash —
  /// always show as PAID once the driver has collected the fare.
  String _formatPaymentStatus(Map<String, dynamic> booking) {
    final status = (booking['status'] ?? '').toString().toLowerCase();
    final raw = (booking['paymentStatus'] ?? '').toString().toLowerCase();
    if (status == 'completed' || raw == 'paid' || raw == 'cash_collected' || booking['isPaid'] == true) {
      return 'PAID';
    }
    if (raw.isEmpty) return 'UNPAID';
    return raw.toUpperCase();
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocationRow(String label, String location, Color color) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: EdgeInsets.only(top: 2),
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                  ),
                ),
                Text(
                  location,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimelineItem(String title, DateTime dateTime, IconData icon, Color color) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 14, color: Colors.white),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  DateFormat('MMM d, y • h:mm a').format(dateTime),
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatScheduledDateTime(dynamic scheduledDateTime) {
    if (scheduledDateTime == null) return 'Not scheduled';
    
    try {
      DateTime dateTime;
      if (scheduledDateTime is Timestamp) {
        dateTime = scheduledDateTime.toDate();
      } else if (scheduledDateTime is DateTime) {
        dateTime = scheduledDateTime;
      } else {
        return 'Invalid date';
      }
      
      return DateFormat('MMM d, y • h:mm a').format(dateTime);
    } catch (e) {
      return 'Invalid date format';
    }
  }
}