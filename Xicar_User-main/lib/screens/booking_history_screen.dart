import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';
import 'dart:ui';
import 'package:lottie/lottie.dart';
import '../services/booking_service.dart';
import '../booking_flow_screen.dart';
import 'package:intl/intl.dart';

class BookingHistoryScreen extends StatefulWidget {
  const BookingHistoryScreen({super.key});

  @override
  State<BookingHistoryScreen> createState() => _BookingHistoryScreenState();
}

class _BookingHistoryScreenState extends State<BookingHistoryScreen> {
  final BookingService _bookingService = BookingService();
  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _filteredBookings = [];
  bool _isLoading = true;
  String _selectedFilter = 'all'; // all, pending, on-progress, completed, cancelled, expired
  String _selectedDateFilter = 'all'; // all, today, week, month, custom
  DateTime? _customStartDate;
  DateTime? _customEndDate;
  StreamSubscription? _bookingsSubscription;

  @override
  void initState() {
    super.initState();
    _setupRealtimeBookings();
  }

  @override
  void dispose() {
    _bookingsSubscription?.cancel();
    super.dispose();
  }

  void _setupRealtimeBookings() {
    setState(() {
      _isLoading = true;
    });

    _bookingsSubscription = _bookingService.getUserBookingsStream().listen(
      (bookings) {
        if (!mounted) return;
        
        
        setState(() {
          _bookings = bookings;
          _applyFilter();
          _isLoading = false;
        });
      },
      onError: (error) {
        if (!mounted) return;
        
        setState(() {
          _isLoading = false;
        });
      },
    );
  }

  // Keep this for manual refresh (pull-to-refresh)
  Future<void> _loadBookings() async {
    // Real-time updates handle this automatically, but keep for compatibility
    return Future.value();
  }

  void _applyFilter() {
    List<Map<String, dynamic>> tempFiltered = _bookings;
    
    // Apply status filter
    if (_selectedFilter == 'all') {
      tempFiltered = _bookings;
    } else if (_selectedFilter == 'on-progress') {
      tempFiltered = _bookings.where((booking) {
        final status = booking['status']?.toString().toLowerCase() ?? '';
        return status == 'accepted' || 
               status == 'on-going' || 
               status == 'started' || 
               status == 'picked_up' ||
               status == 'in_progress' ||
               status == 'on_the_way' ||
               status == 'arrived';
      }).toList();
    } else {
      tempFiltered = _bookings.where((booking) {
        return booking['status']?.toString().toLowerCase() == _selectedFilter;
      }).toList();
    }
    
    // Apply date filter
    if (_selectedDateFilter != 'all') {
      tempFiltered = tempFiltered.where((booking) {
        final createdAt = booking['createdAt'] as Timestamp?;
        if (createdAt == null) return false;
        
        final bookingDate = createdAt.toDate();
        final now = DateTime.now();
        
        switch (_selectedDateFilter) {
          case 'today':
            return bookingDate.year == now.year &&
                   bookingDate.month == now.month &&
                   bookingDate.day == now.day;
                   
          case 'week':
            final weekAgo = now.subtract(Duration(days: 7));
            return bookingDate.isAfter(weekAgo);
            
          case 'month':
            return bookingDate.year == now.year &&
                   bookingDate.month == now.month;
                   
          case 'custom':
            if (_customStartDate != null && _customEndDate != null) {
              final start = DateTime(_customStartDate!.year, _customStartDate!.month, _customStartDate!.day);
              final end = DateTime(_customEndDate!.year, _customEndDate!.month, _customEndDate!.day, 23, 59, 59);
              return bookingDate.isAfter(start.subtract(Duration(seconds: 1))) &&
                     bookingDate.isBefore(end.add(Duration(seconds: 1)));
            }
            return true;
            
          default:
            return true;
        }
      }).toList();
    }
    
    _filteredBookings = tempFiltered;
  }

  Color _getStatusColor(String? status) {
    switch (status?.toLowerCase()) {
      case 'pending':
      case 'scheduled':
        return Colors.orange;
      case 'accepted':
      case 'scheduled_accepted':
      case 'on-going':
      case 'started':
      case 'picked_up':
      case 'in_progress':
      case 'on_the_way':
      case 'arrived':
        return Colors.blue;
      case 'completed':
        return Colors.green;
      case 'cancelled':
        return Colors.red;
      case 'expired':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  IconData _getStatusIcon(String? status) {
    switch (status?.toLowerCase()) {
      case 'pending':
      case 'scheduled':
        return Icons.schedule;
      case 'accepted':
      case 'on-going':
      case 'started':
      case 'picked_up':
      case 'in_progress':
      case 'on_the_way':
      case 'arrived':
        return Icons.directions_car;
      case 'scheduled_accepted':
        return Icons.schedule;
      case 'completed':
        return Icons.check_circle;
      case 'cancelled':
        return Icons.cancel;
      case 'expired':
        return Icons.timer_off;
      default:
        return Icons.help_outline;
    }
  }

  String _getStatusText(String? status) {
    switch (status?.toLowerCase()) {
      case 'pending':
        return 'Pending';
      case 'scheduled':
        return 'Scheduled';
      case 'scheduled_accepted':
        return 'Driver Assigned (Scheduled)';
      case 'accepted':
        return 'Driver Assigned';
      case 'arrived':
        return 'Driver Arrived';
      case 'picked_up':
        return 'Live - Picked Up';
      case 'on_the_way':
        return 'Live - On The Way';
      case 'on-going':
      case 'started':
      case 'in_progress':
        return 'In Progress';
      case 'completed':
        return 'Completed';
      case 'cancelled':
        return 'Cancelled';
      case 'expired':
        return 'Expired';
      default:
        return 'Unknown';
    }
  }

  String _formatDate(dynamic timestamp) {
    if (timestamp == null) return 'N/A';
    if (timestamp is Timestamp) {
      final date = timestamp.toDate();
      return DateFormat('MMM dd, yyyy • hh:mm a').format(date);
    } else if (timestamp is DateTime) {
      return DateFormat('MMM dd, yyyy • hh:mm a').format(timestamp);
    } else if (timestamp is String) {
      try {
        final date = DateTime.parse(timestamp);
        return DateFormat('MMM dd, yyyy • hh:mm a').format(date);
      } catch (_) {
        return timestamp;
      }
    }
    return 'N/A';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          'Booking History',
          style: TextStyle(
            color: Colors.black,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(60),
          child: Container(
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('all', 'All'),
                  SizedBox(width: 8),
                  _buildFilterChip('pending', 'Pending'),
                  SizedBox(width: 8),
                  _buildFilterChip('on-progress', 'On Progress'),
                  SizedBox(width: 8),
                  _buildFilterChip('completed', 'Completed'),
                  SizedBox(width: 8),
                  _buildFilterChip('cancelled', 'Cancelled'),
                  SizedBox(width: 8),
                  _buildFilterChip('expired', 'Expired'),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Date Filter Dropdown - Below Tabs
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: Colors.white,
            child: Row(
              children: [
                Icon(Icons.calendar_today, size: 18, color: Colors.grey[700]),
                SizedBox(width: 12),
                Text(
                  'Filter by Date:',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[800],
                  ),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.grey[50],
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedDateFilter,
                        isExpanded: true,
                        icon: Icon(Icons.arrow_drop_down, color: Colors.grey[700]),
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey[900],
                          fontWeight: FontWeight.w500,
                        ),
                        onChanged: (String? newValue) async {
                          if (newValue == 'custom') {
                            await _showCustomDatePicker();
                          } else {
                            setState(() {
                              _selectedDateFilter = newValue!;
                              _customStartDate = null;
                              _customEndDate = null;
                              _applyFilter();
                            });
                          }
                        },
                        items: [
                          DropdownMenuItem(value: 'all', child: Text('All Time')),
                          DropdownMenuItem(value: 'today', child: Text('Today')),
                          DropdownMenuItem(value: 'week', child: Text('Last 7 Days')),
                          DropdownMenuItem(value: 'month', child: Text('This Month')),
                          DropdownMenuItem(
                            value: 'custom',
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    _customStartDate != null && _customEndDate != null
                                        ? '${DateFormat('MMM dd').format(_customStartDate!)} - ${DateFormat('MMM dd').format(_customEndDate!)}'
                                        : 'Custom Range',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1),
          // Bookings List
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator())
                : _filteredBookings.isEmpty
                    ? _buildEmptyState()
                    : RefreshIndicator(
                        onRefresh: _loadBookings,
                        child: ListView.builder(
                          padding: EdgeInsets.all(16),
                          itemCount: _filteredBookings.length,
                          itemBuilder: (context, index) {
                            return _buildBookingCard(_filteredBookings[index]);
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String value, String label) {
    final isSelected = _selectedFilter == value;
    return FilterChip(
      selected: isSelected,
      label: Text(label),
      onSelected: (selected) {
        setState(() {
          _selectedFilter = value;
          _applyFilter();
        });
      },
      backgroundColor: Colors.grey[100],
      selectedColor: Colors.blue[100],
      checkmarkColor: Colors.blue[700],
      labelStyle: TextStyle(
        color: isSelected ? Colors.blue[700] : Colors.grey[700],
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
      ),
    );
  }

  Future<void> _showCustomDatePicker() async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _customStartDate != null && _customEndDate != null
          ? DateTimeRange(start: _customStartDate!, end: _customEndDate!)
          : null,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: Colors.green[700]!,
              onPrimary: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _selectedDateFilter = 'custom';
        _customStartDate = picked.start;
        _customEndDate = picked.end;
        _applyFilter();
      });
    }
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.history,
            size: 80,
            color: Colors.grey[400],
          ),
          SizedBox(height: 16),
          Text(
            _selectedFilter == 'all' 
                ? 'No bookings yet'
                : 'No $_selectedFilter bookings',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Colors.grey[600],
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Your booking history will appear here',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey[500],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookingCard(Map<String, dynamic> booking) {
    final status = booking['status']?.toString() ?? 'unknown';
    final statusColor = _getStatusColor(status);
    final statusIcon = _getStatusIcon(status);
    final statusText = _getStatusText(status);
    final isActive = ['pending', 'accepted', 'arrived', 'picked_up', 'in_progress', 'on_the_way', 'started', 'on-going'].contains(status.toLowerCase());

    return Container(
      margin: EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 20,
            offset: Offset(0, 4),
          ),
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 6,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            final lowerStatus = status.toLowerCase();
            if ((lowerStatus == 'pending' && booking['bookingType'] != 'later') || 
                lowerStatus == 'accepted' || 
                lowerStatus == 'arrived' ||
                lowerStatus == 'picked_up' || 
                lowerStatus == 'in_progress' ||
                lowerStatus == 'on_the_way' ||
                lowerStatus == 'started' ||
                lowerStatus == 'on-going') {
              _navigateToFindingRider(booking);
            } else {
              _showBookingDetails(booking);
            }
          },
          child: Column(
            children: [
              // Top accent bar for active rides
              if (isActive)
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(20),
                      topRight: Radius.circular(20),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header: Status badge + date + fare
                    Row(
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: statusColor.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(statusIcon, size: 13, color: statusColor),
                              SizedBox(width: 5),
                              Text(
                                statusText,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor,
                                  letterSpacing: 0.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (booking['bookingType'] == 'later') ...[
                          SizedBox(width: 8),
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.purple[50],
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.schedule_rounded, size: 12, color: Colors.purple[600]),
                                SizedBox(width: 4),
                                Text(
                                  'Scheduled',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.purple[600],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        Spacer(),
                        Text(
                          '₱${booking['fare']?.toStringAsFixed(2) ?? '0.00'}',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Colors.grey[900],
                            letterSpacing: -0.3,
                          ),
                        ),
                      ],
                    ),
                    
                    SizedBox(height: 16),

                    // Route section with connected dots
                    Container(
                      padding: EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.grey[50],
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Timeline dots
                          Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Column(
                              children: [
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: Color(0xFF22C55E),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Color(0xFF22C55E).withOpacity(0.3), width: 2.5),
                                  ),
                                ),
                                Container(
                                  width: 1.5,
                                  height: 28,
                                  margin: EdgeInsets.symmetric(vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.grey[300],
                                    borderRadius: BorderRadius.circular(1),
                                  ),
                                ),
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: Color(0xFFEF4444),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Color(0xFFEF4444).withOpacity(0.3), width: 2.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 12),
                          // Location texts
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  booking['pickupLocation'] ?? 'Unknown',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.grey[900],
                                    height: 1.2,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                SizedBox(height: 24),
                                Text(
                                  booking['destination'] ?? 'Unknown',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.grey[900],
                                    height: 1.2,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    SizedBox(height: 14),

                    // Date row
                    Row(
                      children: [
                        Icon(Icons.access_time_rounded, size: 14, color: Colors.grey[400]),
                        SizedBox(width: 5),
                        Text(
                          booking['bookingType'] == 'later' && booking['scheduledDateTime'] != null
                              ? 'Scheduled: ${_formatDate(booking['scheduledDateTime'])}'
                              : _formatDate(booking['createdAt']),
                          style: TextStyle(
                            fontSize: 12,
                            color: booking['bookingType'] == 'later' ? Colors.purple[700] : Colors.grey[500],
                            fontWeight: booking['bookingType'] == 'later' ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),

                    // Driver info row
                    if (booking['riderName'] != null) ...[
                      SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.blue[50],
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircleAvatar(
                                  radius: 10,
                                  backgroundColor: Colors.blue[200],
                                  backgroundImage: booking['riderProfileImage'] != null &&
                                          booking['riderProfileImage'].isNotEmpty
                                      ? NetworkImage(booking['riderProfileImage'])
                                      : null,
                                  onBackgroundImageError: (booking['riderProfileImage'] != null &&
                                          booking['riderProfileImage'].isNotEmpty)
                                      ? (_, __) {}
                                      : null,
                                  child: booking['riderProfileImage'] == null ||
                                          booking['riderProfileImage'].isEmpty
                                      ? Icon(Icons.person, size: 10, color: Colors.blue[700])
                                      : null,
                                ),
                                SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    booking['riderName'] ?? 'Driver',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.blue[700],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Spacer(),
                          if (booking['driverRating'] != null && booking['driverRating'] > 0)
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.amber[50],
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.star_rounded, size: 14, color: Colors.amber[600]),
                                  SizedBox(width: 3),
                                  Text(
                                    booking['driverRating'].toStringAsFixed(1),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.amber[800],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],

                    // Cancel button for pending/scheduled bookings
                    if (status.toLowerCase() == 'pending' || status.toLowerCase() == 'scheduled') ...[
                      SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: () => _showCancelConfirmation(booking),
                          icon: Icon(Icons.close_rounded, size: 16),
                          label: Text('Cancel Booking', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red[500],
                            side: BorderSide(color: Colors.red[200]!),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],

                    // Buttons for cancelled/completed bookings
                    if (status.toLowerCase() == 'cancelled' || status.toLowerCase() == 'completed') ...[
                      SizedBox(height: 14),
                      Row(
                        children: [
                          // Rate button for completed bookings
                          if (status.contains('completed') || status.contains('Completed'))
                            Expanded(
                              child: SizedBox(
                                height: 42,
                                child: ElevatedButton.icon(
                                  onPressed: () => _showRatingModal(booking),
                                  icon: Icon(
                                    (booking['userRating'] != null && booking['userRating'] > 0) ? Icons.edit_rounded : Icons.star_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    (booking['userRating'] != null && booking['userRating'] > 0) ? 'Edit Rating' : 'Rate Ride',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Color(0xFF3B82F6),
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (status.contains('completed') || status.contains('Completed'))
                            SizedBox(width: 10),
                          // Delete button
                          Expanded(
                            child: SizedBox(
                              height: 42,
                              child: OutlinedButton.icon(
                                onPressed: () => _showDeleteConfirmation(booking),
                                icon: Icon(Icons.delete_outline_rounded, size: 16),
                                label: Text('Delete', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.grey[500],
                                  side: BorderSide(color: Colors.grey[300]!),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showBookingDetails(Map<String, dynamic> booking) {
    final statusColor = _getStatusColor(booking['status']);
    final statusText = _getStatusText(booking['status']);
    final isWallet = booking['paymentMethod']?.toString().toLowerCase() == 'wallet';
    final totalFare = ((booking['fare'] ?? 0.0) + (booking['tipAmount'] ?? 0.0));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.75,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollController) {
          return Container(
            decoration: BoxDecoration(
              color: Color(0xFFF8F9FB),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(28),
                topRight: Radius.circular(28),
              ),
            ),
            child: Column(
              children: [
                // ── Drag handle ──
                Container(
                  margin: EdgeInsets.only(top: 10, bottom: 6),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),

                Expanded(
                  child: SingleChildScrollView(
                    controller: scrollController,
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [

                        // ═══════════════ HERO HEADER CARD ═══════════════
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF1565C0), Color(0xFF1E88E5)],
                            ),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Color(0xFF1565C0).withOpacity(0.3),
                                blurRadius: 16,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Trip Summary',
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Container(
                                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.2),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: Colors.white.withOpacity(0.3)),
                                    ),
                                    child: Text(
                                      statusText,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 16),
                              // Fare display
                              Text(
                                '₱${totalFare.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 36,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  height: 1.1,
                                ),
                              ),
                              SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(Icons.access_time_rounded, size: 14, color: Colors.white70),
                                  SizedBox(width: 6),
                                  Text(
                                    booking['bookingType'] == 'later' && booking['scheduledDateTime'] != null
                                        ? 'Scheduled: ${_formatDate(booking['scheduledDateTime'])}'
                                        : 'Created: ${_formatDate(booking['createdAt'])}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(Icons.tag, size: 14, color: Colors.white54),
                                  SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      booking['id'] ?? 'N/A',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.white54,
                                        fontWeight: FontWeight.w500,
                                        letterSpacing: 0.3,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        SizedBox(height: 20),

                        // ═══════════════ ROUTE CARD ═══════════════
                        _buildSectionLabel('Route', Icons.route_rounded),
                        SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.04),
                                blurRadius: 12,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Timeline dots
                              Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Column(
                                  children: [
                                    Container(
                                      width: 12,
                                      height: 12,
                                      decoration: BoxDecoration(
                                        color: Color(0xFF4CAF50),
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Color(0xFF4CAF50).withOpacity(0.3),
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                    ),
                                    ...List.generate(4, (_) => Padding(
                                      padding: EdgeInsets.symmetric(vertical: 2),
                                      child: Container(
                                        width: 2,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: Colors.grey[300],
                                          borderRadius: BorderRadius.circular(1),
                                        ),
                                      ),
                                    )),
                                    Container(
                                      width: 12,
                                      height: 12,
                                      decoration: BoxDecoration(
                                        color: Color(0xFFE53935),
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Color(0xFFE53935).withOpacity(0.3),
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(width: 14),
                              // Addresses
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'PICKUP',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF4CAF50),
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      booking['pickupLocation'] ?? 'Not specified',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.grey[900],
                                        height: 1.3,
                                      ),
                                    ),
                                    SizedBox(height: 20),
                                    Text(
                                      'DROP-OFF',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFFE53935),
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      booking['destination'] ?? 'Not specified',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.grey[900],
                                        height: 1.3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        SizedBox(height: 20),

                        // ═══════════════ DRIVER CARD ═══════════════
                        if (booking['riderId'] != null) ...[
                          _buildSectionLabel('Driver', Icons.person_rounded),
                          SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 12,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                // Driver profile row
                                Row(
                                  children: [
                                    Container(
                                      padding: EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(
                                          colors: [Color(0xFF1565C0), Color(0xFF42A5F5)],
                                        ),
                                      ),
                                      child: CircleAvatar(
                                        radius: 26,
                                        backgroundColor: Colors.white,
                                        child: CircleAvatar(
                                          radius: 24,
                                          backgroundColor: Colors.grey[100],
                                          backgroundImage: booking['riderProfileImage'] != null
                                              ? NetworkImage(booking['riderProfileImage'])
                                              : null,
                                          onBackgroundImageError: booking['riderProfileImage'] != null
                                              ? (_, __) {}
                                              : null,
                                          child: booking['riderProfileImage'] == null
                                              ? Icon(Icons.person, size: 28, color: Colors.grey[400])
                                              : null,
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            booking['riderName'] ?? 'Driver',
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.grey[900],
                                            ),
                                          ),
                                          SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Icon(Icons.star_rounded, size: 16, color: Colors.amber[600]),
                                              SizedBox(width: 3),
                                              Text(
                                                '${((booking['driverRating'] != null && booking['driverRating'] > 0) ? booking['driverRating'] : 5.0).toStringAsFixed(1)}',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.grey[800],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    // Plate badge
                                    Container(
                                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.grey[900],
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        booking['riderPlateNumber'] ?? 'N/A',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 14),
                                // Vehicle & contact row
                                Container(
                                  padding: EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Color(0xFFF5F7FA),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Icon(Icons.directions_car_filled_rounded, size: 16, color: Colors.grey[500]),
                                            SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                booking['riderCarModel'] ?? 'N/A',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.grey[800],
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        width: 1,
                                        height: 20,
                                        color: Colors.grey[300],
                                      ),
                                      SizedBox(width: 12),
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Icon(Icons.phone_rounded, size: 16, color: Colors.grey[500]),
                                            SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                booking['riderPhone'] ?? 'N/A',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF1565C0),
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: 20),
                        ],

                        // ═══════════════ PAYMENT CARD ═══════════════
                        _buildSectionLabel('Payment', Icons.receipt_long_rounded),
                        SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.04),
                                blurRadius: 12,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Builder(
                            builder: (context) {
                              final fare = (booking['fare'] ?? 0.0) is num
                                  ? (booking['fare'] as num).toDouble()
                                  : 0.0;
                              final originalFare = (booking['originalFare'] is num)
                                  ? (booking['originalFare'] as num).toDouble()
                                  : fare;
                              final voucherDiscount = (booking['voucherDiscount'] is num)
                                  ? (booking['voucherDiscount'] as num).toDouble()
                                  : 0.0;
                              final voucherCode = (booking['voucherCode'] ?? '').toString();
                              final pointsDiscount = (booking['pointsDiscount'] is num)
                                  ? (booking['pointsDiscount'] as num).toDouble()
                                  : 0.0;
                              final referralWalletDiscount =
                                  (booking['referralWalletDiscount'] is num)
                                      ? (booking['referralWalletDiscount'] as num).toDouble()
                                      : 0.0;
                              final tip = (booking['tipAmount'] is num)
                                  ? (booking['tipAmount'] as num).toDouble()
                                  : 0.0;
                              final totalDiscount =
                                  voucherDiscount + pointsDiscount + referralWalletDiscount;
                              final subtotalAfterDiscount =
                                  (originalFare - totalDiscount).clamp(0.0, originalFare);
                              final isPaidOnline =
                                  (booking['paymentMethod']?.toString().toLowerCase() ?? 'cash') !=
                                      'cash';

                              return Column(
                                children: [
                                  // Original fare (pre-discount)
                                  _buildPaymentRow(
                                    'Original Fare',
                                    '₱${originalFare.toStringAsFixed(2)}',
                                    false,
                                  ),
                                  if (voucherDiscount > 0) ...[
                                    SizedBox(height: 10),
                                    _buildDiscountRow(
                                      voucherCode.isNotEmpty
                                          ? 'Voucher ($voucherCode)'
                                          : 'Voucher discount',
                                      '- ₱${voucherDiscount.toStringAsFixed(2)}',
                                    ),
                                  ],
                                  if (pointsDiscount > 0) ...[
                                    SizedBox(height: 10),
                                    _buildDiscountRow(
                                      'Points discount',
                                      '- ₱${pointsDiscount.toStringAsFixed(2)}',
                                    ),
                                  ],
                                  if (referralWalletDiscount > 0) ...[
                                    SizedBox(height: 10),
                                    _buildDiscountRow(
                                      'Referral wallet credit',
                                      '- ₱${referralWalletDiscount.toStringAsFixed(2)}',
                                    ),
                                  ],
                                  if (totalDiscount > 0) ...[
                                    SizedBox(height: 10),
                                    Container(
                                      width: double.infinity,
                                      padding: EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: Color(0xFFECFDF5),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: Color(0xFFA7F3D0)),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(Icons.savings_rounded,
                                              size: 16, color: Color(0xFF047857)),
                                          SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'You saved ₱${totalDiscount.toStringAsFixed(2)} on this trip',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF047857),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(height: 10),
                                    _buildPaymentRow(
                                      'Fare you paid',
                                      '₱${subtotalAfterDiscount.toStringAsFixed(2)}',
                                      false,
                                    ),
                                  ],
                                  if (tip > 0) ...[
                                    SizedBox(height: 10),
                                    _buildPaymentRow(
                                      'Driver Tip',
                                      '₱${tip.toStringAsFixed(2)}',
                                      false,
                                    ),
                                  ],
                                  SizedBox(height: 14),
                                  // Dashed divider
                                  Row(
                                    children: List.generate(
                                      40,
                                      (i) => Expanded(
                                        child: Container(
                                          height: 1,
                                          color: i % 2 == 0
                                              ? Colors.grey[300]
                                              : Colors.transparent,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: 14),
                                  // Total
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Total ${isPaidOnline ? "(charged online)" : "(paid in cash)"}',
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.grey[900],
                                            ),
                                          ),
                                          if (totalDiscount > 0)
                                            Padding(
                                              padding: EdgeInsets.only(top: 2),
                                              child: Text(
                                                'After ₱${totalDiscount.toStringAsFixed(2)} discount',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF059669),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      Text(
                                        '₱${totalFare.toStringAsFixed(2)}',
                                        style: TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF2E7D32),
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 16),
                                  // Payment method chip
                                  Container(
                                    width: double.infinity,
                                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: isWallet ? Color(0xFFE3F2FD) : Color(0xFFE8F5E9),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          isWallet ? Icons.account_balance_wallet_rounded : Icons.payments_rounded,
                                          size: 18,
                                          color: isWallet ? Color(0xFF1565C0) : Color(0xFF2E7D32),
                                        ),
                                        SizedBox(width: 8),
                                        Text(
                                          'Paid via ${booking['paymentMethod']?.toString() ?? 'Cash'}',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: isWallet ? Color(0xFF1565C0) : Color(0xFF2E7D32),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),

                        // ═══════════════ REVIEW CARD ═══════════════
                        if (booking['userRating'] != null) ...[
                          SizedBox(height: 20),
                          _buildSectionLabel('Your Review', Icons.rate_review_rounded),
                          SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 12,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    ...List.generate(5, (index) {
                                      return Padding(
                                        padding: EdgeInsets.only(right: 2),
                                        child: Icon(
                                          index < (booking['userRating'] ?? 0)
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          color: index < (booking['userRating'] ?? 0)
                                              ? Colors.amber[600]
                                              : Colors.grey[300],
                                          size: 26,
                                        ),
                                      );
                                    }),
                                    Spacer(),
                                    Text(
                                      '${booking['userRating']}/5',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.grey[600],
                                      ),
                                    ),
                                  ],
                                ),
                                if (booking['userReview'] != null && booking['userReview'].toString().isNotEmpty) ...[
                                  SizedBox(height: 14),
                                  Container(
                                    width: double.infinity,
                                    padding: EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: Color(0xFFF5F7FA),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Icon(Icons.format_quote_rounded, size: 18, color: Colors.grey[400]),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            booking['userReview'].toString(),
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: Colors.grey[700],
                                              fontStyle: FontStyle.italic,
                                              height: 1.5,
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
                        ],

                        SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // Section label helper for Trip Summary
  Widget _buildSectionLabel(String label, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Color(0xFF1565C0)),
        SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Colors.grey[800],
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentRow(String label, String amount, bool isTotal) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: isTotal ? 17 : 14,
            fontWeight: isTotal ? FontWeight.w700 : FontWeight.w500,
            color: isTotal ? Colors.grey[900] : Colors.grey[600],
          ),
        ),
        Text(
          amount,
          style: TextStyle(
            fontSize: isTotal ? 22 : 15,
            fontWeight: FontWeight.w700,
            color: isTotal ? Colors.green[700] : Colors.grey[900],
          ),
        ),
      ],
    );
  }

  Widget _buildDiscountRow(String label, String amount) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Icon(Icons.local_offer_rounded, size: 14, color: Color(0xFF059669)),
            SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF047857),
              ),
            ),
          ],
        ),
        Text(
          amount,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF059669),
          ),
        ),
      ],
    );
  }

  void _showCancelConfirmation(Map<String, dynamic> booking) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black54,
      transitionDuration: Duration(milliseconds: 300),
      transitionBuilder: (context, a1, a2, child) {
        return ScaleTransition(
          scale: CurvedAnimation(parent: a1, curve: Curves.easeOutBack),
          child: FadeTransition(opacity: a1, child: child),
        );
      },
      pageBuilder: (context, a1, a2) {
        String selectedReason = '';
        final List<Map<String, dynamic>> cancelReasons = [
          {'text': 'Change of plans', 'icon': Icons.event_busy_rounded},
          {'text': 'Found alternative transport', 'icon': Icons.directions_car_rounded},
          {'text': 'Driver taking too long', 'icon': Icons.hourglass_top_rounded},
          {'text': 'Emergency situation', 'icon': Icons.emergency_rounded},
          {'text': 'Weather conditions', 'icon': Icons.cloud_rounded},
          {'text': 'Other reason', 'icon': Icons.more_horiz_rounded},
        ];
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.9,
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 30,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Red gradient header
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(vertical: 24, horizontal: 24),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFFFF5252), Color(0xFFFF1744)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(28),
                            topRight: Radius.circular(28),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.cancel_rounded,
                                color: Colors.white,
                                size: 26,
                              ),
                            ),
                            SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Cancel Booking',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Are you sure you want to cancel?',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.white.withValues(alpha: 0.85),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Content
                      Flexible(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(24, 20, 24, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Compact route card
                              Container(
                                width: double.infinity,
                                padding: EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Color(0xFFF5F7FA),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Route
                                    Row(
                                      children: [
                                        Column(
                                          children: [
                                            Container(
                                              width: 10,
                                              height: 10,
                                              decoration: BoxDecoration(
                                                color: Color(0xFF4CAF50),
                                                shape: BoxShape.circle,
                                                border: Border.all(color: Colors.white, width: 2),
                                                boxShadow: [
                                                  BoxShadow(color: Color(0xFF4CAF50).withValues(alpha: 0.3), blurRadius: 4),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              width: 1.5,
                                              height: 20,
                                              margin: EdgeInsets.symmetric(vertical: 3),
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  colors: [Color(0xFF4CAF50), Color(0xFFFF5252)],
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                ),
                                              ),
                                            ),
                                            Container(
                                              width: 10,
                                              height: 10,
                                              decoration: BoxDecoration(
                                                color: Color(0xFFFF5252),
                                                shape: BoxShape.circle,
                                                border: Border.all(color: Colors.white, width: 2),
                                                boxShadow: [
                                                  BoxShadow(color: Color(0xFFFF5252).withValues(alpha: 0.3), blurRadius: 4),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                booking['pickupLocation'] ?? 'Unknown pickup',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.grey[800],
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              SizedBox(height: 12),
                                              Text(
                                                booking['destination'] ?? 'Unknown destination',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.grey[800],
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),

                                    SizedBox(height: 14),
                                    Divider(height: 1, color: Colors.grey[200]),
                                    SizedBox(height: 14),

                                    // Fare and Status row
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              '₱${booking['fare']?.toStringAsFixed(2) ?? '0.00'}',
                                              style: TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.w800,
                                                color: Colors.grey[900],
                                              ),
                                            ),
                                          ],
                                        ),
                                        Container(
                                          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: _getStatusColor(booking['status']).withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                _getStatusIcon(booking['status']),
                                                size: 13,
                                                color: _getStatusColor(booking['status']),
                                              ),
                                              SizedBox(width: 4),
                                              Text(
                                                _getStatusText(booking['status']),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: _getStatusColor(booking['status']),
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

                              SizedBox(height: 20),

                              // Reason Selection
                              Text(
                                'Reason (optional)',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.grey[800],
                                ),
                              ),
                              SizedBox(height: 12),

                              // Reason chips
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: cancelReasons.map((reason) {
                                  final isSelected = selectedReason == reason['text'];
                                  return InkWell(
                                    onTap: () {
                                      setModalState(() {
                                        selectedReason = isSelected ? '' : reason['text'];
                                      });
                                    },
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: isSelected ? Color(0xFFFF1744).withValues(alpha: 0.08) : Color(0xFFF5F5F5),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isSelected ? Color(0xFFFF1744) : Colors.grey[200]!,
                                          width: isSelected ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            reason['icon'] as IconData,
                                            size: 16,
                                            color: isSelected ? Color(0xFFFF1744) : Colors.grey[500],
                                          ),
                                          SizedBox(width: 6),
                                          Text(
                                            reason['text'] as String,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                                              color: isSelected ? Color(0xFFFF1744) : Colors.grey[700],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),

                              SizedBox(height: 8),
                            ],
                          ),
                        ),
                      ),

                      // Bottom Actions
                      Container(
                        padding: EdgeInsets.fromLTRB(24, 16, 24, 24),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.of(context).pop(),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.grey[700],
                                  side: BorderSide(color: Colors.grey[300]!),
                                  padding: EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: Text(
                                  'Keep Booking',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  _cancelBooking(booking, selectedReason.isEmpty ? 'No reason provided' : selectedReason);
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Color(0xFFFF1744),
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  elevation: 0,
                                ),
                                child: Text(
                                  'Cancel Ride',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _cancelBooking(Map<String, dynamic> booking, String reason) async {
    try {
      // Show loading with Lottie animation
      showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withOpacity(0.5),
        builder: (context) => BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: MediaQuery.of(context).size.width * 0.55,
                  height: MediaQuery.of(context).size.width * 0.55,
                  child: Lottie.asset(
                    'assets/images/LoadingAnimation.json',
                    fit: BoxFit.contain,
                  ),
                ),
                SizedBox(height: 20),
                Text(
                  'Processing cancellation...',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Get the booking ID
      final String bookingId = booking['id'] ?? '';
      if (bookingId.isEmpty) {
        throw Exception('Booking ID not found');
      }

      // Check if booking was paid online for refund
      final isPaid = booking['isPaid'] ?? false;
      final fare = (booking['fare'] ?? 0.0).toDouble();
      final paymentMethod = booking['paymentMethod'] ?? 'cash';
      final userId = booking['userId'];
      final pickupLocation = booking['pickupLocation'] ?? 'pickup';
      final destination = booking['destination'] ?? 'destination';
      final hasDriver = booking['riderId'] != null && booking['riderId'].toString().isNotEmpty;

      // Use BookingService to cancel booking (handles refund automatically for e-wallet payments)
      final bookingService = BookingService();
      final result = await bookingService.cancelBooking(bookingId, reason);

      // Check if automatic refund was processed (for GCash/Maya/QRPH)
      final wasRefunded = result['refunded'] ?? false;
      final refundMessage = result['refundMessage'] as String?;

      // If booking was paid but NOT with e-wallet (or e-wallet refund failed), refund to wallet
      if (isPaid && !wasRefunded && userId != null && fare > 0 && !hasDriver) {
        // Only refund to wallet if payment method was 'online', 'wallet', 'qrph', or card
        // E-wallet payments (gcash, maya) should be refunded through Xendit
        if (paymentMethod == 'online' || paymentMethod == 'wallet' || paymentMethod == 'qrph' || paymentMethod.startsWith('card_')) {
          // 🔥 Restore the gift-credit "lock" so refunded gift money cannot
          // be withdrawn as cash. Persisted at payment time on the booking doc.
          final giftConsumed = ((booking['giftConsumed'] as num?)?.toDouble()) ?? 0.0;
          // Refund fare to wallet balance
          final refundUpdates = <String, dynamic>{
            'walletBalance': FieldValue.increment(fare),
          };
          if (giftConsumed > 0) {
            refundUpdates['giftBalance'] = FieldValue.increment(giftConsumed);
          }
          await FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .update(refundUpdates);
          
          // Record refund transaction
          await FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .collection('transactions')
              .add({
            'type': 'refund',
            'amount': fare,
            'description': 'Refund for cancelled ride from $pickupLocation to $destination',
            'paymentMethod': paymentMethod,
            'timestamp': FieldValue.serverTimestamp(),
            'bookingId': bookingId,
            'status': 'completed',
            'refundReason': 'Ride cancelled before driver found',
            if (giftConsumed > 0) 'giftRefunded': giftConsumed,
          });
          
        }
      }

      // Close loading dialog
      Navigator.of(context).pop();

      // Determine success message
      String successMessage;
      if (wasRefunded && refundMessage != null) {
        // E-wallet refund was successful
        successMessage = 'Booking cancelled. $refundMessage';
      } else if (isPaid && !hasDriver && fare > 0 && 
                 (paymentMethod == 'online' || paymentMethod == 'wallet' || paymentMethod == 'qrph' || paymentMethod.startsWith('card_'))) {
        // Wallet refund was done
        successMessage = 'Booking cancelled. ₱${fare.toStringAsFixed(2)} refunded to your XICAR wallet';
      } else if (isPaid && (paymentMethod == 'gcash' || paymentMethod == 'maya' || paymentMethod == 'paymaya') && !wasRefunded) {
        // E-wallet refund failed or couldn't be processed
        successMessage = 'Booking cancelled. Refund is being processed and will be returned to your e-wallet within 1-3 business days.';
      } else {
        successMessage = 'Booking cancelled successfully';
      }

      // Show success message
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(wasRefunded ? Icons.account_balance_wallet : Icons.check_circle, color: Colors.white),
              SizedBox(width: 8),
              Expanded(child: Text(successMessage)),
            ],
          ),
          backgroundColor: Colors.green[600],
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: wasRefunded ? 5 : 3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );

      // Refresh the bookings list
      _loadBookings();

    } catch (e) {
      // Close loading dialog if still open
      Navigator.of(context).pop();
      
      // Show error message
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.error, color: Colors.white),
              SizedBox(width: 8),
              Text('Failed to cancel booking: ${e.toString()}'),
            ],
          ),
          backgroundColor: Colors.red[600],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    }
  }

  void _showDeleteConfirmation(Map<String, dynamic> booking) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext context) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: Container(
            constraints: BoxConstraints(maxWidth: 320),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header with gradient
                Container(
                  padding: EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.grey[50]!, Colors.grey[100]!],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(24),
                      topRight: Radius.circular(24),
                    ),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.grey[600],
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.delete_outline,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                      SizedBox(height: 16),
                      Text(
                        'Delete Booking?',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey[800],
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'This action cannot be undone',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey[600],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),

                // Content
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    children: [
                      // Trip summary
                      Container(
                        padding: EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.grey[50],
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey[200]!),
                        ),
                        child: Column(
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
                                      fontWeight: FontWeight.w600,
                                      color: Colors.grey[800],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 8),
                            Container(
                              margin: EdgeInsets.only(left: 3),
                              width: 2,
                              height: 12,
                              color: Colors.grey[300],
                            ),
                            SizedBox(height: 8),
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
                                      fontWeight: FontWeight.w600,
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
                      ),

                      SizedBox(height: 24),

                      // Action buttons
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.grey[700],
                                side: BorderSide(color: Colors.grey[300]!),
                                padding: EdgeInsets.symmetric(vertical: 16),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                'Keep Booking',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () async {
                                Navigator.of(context).pop();
                                await _deleteBooking(booking);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.grey[600],
                                foregroundColor: Colors.white,
                                padding: EdgeInsets.symmetric(vertical: 16),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 0,
                              ),
                              child: Text(
                                'Delete',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _deleteBooking(Map<String, dynamic> booking) async {
    try {
      // Show loading
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => Center(
          child: Container(
            padding: EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Colors.grey[600]),
                SizedBox(height: 16),
                Text(
                  'Deleting booking...',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      );

      // Get the booking ID
      final String bookingId = booking['id'] ?? '';
      if (bookingId.isEmpty) {
        throw Exception('Booking ID not found');
      }

      // Delete the booking from Firestore
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .delete();

      // Close loading dialog
      Navigator.of(context).pop();

      // Show success message
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white),
              SizedBox(width: 8),
              Text('Booking deleted successfully'),
            ],
          ),
          backgroundColor: Colors.green[600],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );

      // Refresh the bookings list
      _loadBookings();

    } catch (e) {
      // Close loading dialog if still open
      Navigator.of(context).pop();
      
      // Show error message
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.error, color: Colors.white),
              SizedBox(width: 8),
              Text('Failed to delete booking: ${e.toString()}'),
            ],
          ),
          backgroundColor: Colors.red[600],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    }
  }

  void _navigateToFindingRider(Map<String, dynamic> booking) {
    // Extract location data from booking
    final pickupLocation = booking['pickupLocation'] ?? 'Unknown';
    final destination = booking['destination'] ?? 'Unknown';
    final bookingId = booking['id'] ?? '';
    
    // Get coordinates from booking data - try different field names
    double pickupLat = 0.0;
    double pickupLng = 0.0;
    double destLat = 0.0;
    double destLng = 0.0;
    
    // Try different possible field names for coordinates
    if (booking['pickupLat'] != null) {
      pickupLat = booking['pickupLat'].toDouble();
    } else if (booking['pickup_lat'] != null) {
      pickupLat = booking['pickup_lat'].toDouble();
    } else if (booking['pickupLatitude'] != null) {
      pickupLat = booking['pickupLatitude'].toDouble();
    }
    
    if (booking['pickupLng'] != null) {
      pickupLng = booking['pickupLng'].toDouble();
    } else if (booking['pickup_lng'] != null) {
      pickupLng = booking['pickup_lng'].toDouble();
    } else if (booking['pickupLongitude'] != null) {
      pickupLng = booking['pickupLongitude'].toDouble();
    }
    
    if (booking['destLat'] != null) {
      destLat = booking['destLat'].toDouble();
    } else if (booking['dest_lat'] != null) {
      destLat = booking['dest_lat'].toDouble();
    } else if (booking['destLatitude'] != null) {
      destLat = booking['destLatitude'].toDouble();
    } else if (booking['destinationLatitude'] != null) {
      destLat = booking['destinationLatitude'].toDouble();
    }
    
    if (booking['destLng'] != null) {
      destLng = booking['destLng'].toDouble();
    } else if (booking['dest_lng'] != null) {
      destLng = booking['dest_lng'].toDouble();
    } else if (booking['destLongitude'] != null) {
      destLng = booking['destLongitude'].toDouble();
    } else if (booking['destinationLongitude'] != null) {
      destLng = booking['destinationLongitude'].toDouble();
    }
    
    // If no coordinates found, use default Manila coordinates
    if (pickupLat == 0.0 && pickupLng == 0.0) {
      pickupLat = 14.5995; // Manila latitude
      pickupLng = 120.9842; // Manila longitude
    }
    
    if (destLat == 0.0 && destLng == 0.0) {
      destLat = 14.6042; // Manila destination latitude
      destLng = 120.9822; // Manila destination longitude
    }
    
    // Extract stop data (new multi-stop format)
    final List<Map<String, double>> stops = [];
    final List<String> stopAddresses = [];
    
    if (booking['stops'] != null && booking['stops'] is List) {
      // New format: array of stops
      for (var stop in booking['stops']) {
        if (stop is Map) {
          stops.add({
            'latitude': (stop['latitude'] ?? 0.0).toDouble(),
            'longitude': (stop['longitude'] ?? 0.0).toDouble(),
          });
        }
      }
    }
    
    if (booking['stopAddresses'] != null && booking['stopAddresses'] is List) {
      // New format: array of stop addresses
      for (var address in booking['stopAddresses']) {
        if (address is String) {
          stopAddresses.add(address);
        }
      }
    }
    
    // Fallback to old single-stop format for backward compatibility
    if (stops.isEmpty && booking['stopLatitude'] != null && booking['stopLongitude'] != null) {
      stops.add({
        'latitude': booking['stopLatitude'].toDouble(),
        'longitude': booking['stopLongitude'].toDouble(),
      });
      if (booking['stopDestination'] != null) {
        stopAddresses.add(booking['stopDestination']);
      }
    }
    
    // Get fare from booking or calculate it
    final fare = booking['fare']?.toDouble() ?? 0.0;
    
    // Calculate estimated time using BookingService
    final bookingService = BookingService();
    final estimatedTime = bookingService.calculateEstimatedTime(
      pickupLat,
      pickupLng,
      destLat,
      destLng,
    );
    
    // Navigate to finding rider screen
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BookingFlowScreen(
          bookingId: bookingId,
          pickupLocation: pickupLocation,
          destination: destination,
          pickupLat: pickupLat,
          pickupLng: pickupLng,
          destLat: destLat,
          destLng: destLng,
          stops: stops,
          stopAddresses: stopAddresses,
          fare: fare,
          estimatedTime: estimatedTime,
        ),
      ),
    );
  }

  void _showRatingModal(Map<String, dynamic> booking) async {
    // Debug: Print what data we have
    
    // If rider details are missing but we have riderId, fetch from riders collection
    String? riderName = booking['riderName']?.toString();
    // Check both old and new field names, and ensure the value is not null
    String? riderCarModel = (booking['riderCarModel'] != null && booking['riderCarModel'].toString().isNotEmpty) 
        ? booking['riderCarModel'].toString() 
        : (booking['vehicleModel'] != null && booking['vehicleModel'].toString().isNotEmpty)
            ? booking['vehicleModel'].toString()
            : null;
    String? riderPlateNumber = (booking['riderPlateNumber'] != null && booking['riderPlateNumber'].toString().isNotEmpty)
        ? booking['riderPlateNumber'].toString()
        : (booking['licensePlate'] != null && booking['licensePlate'].toString().isNotEmpty)
            ? booking['licensePlate'].toString()
            : null;
    String? riderProfileImage = booking['riderProfileImage']?.toString();
    
    
    // Fetch rider details if missing
    if ((riderName == null || riderCarModel == null || riderPlateNumber == null) && 
        booking['riderId'] != null) {
      try {
        final riderDoc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(booking['riderId'].toString())
            .get();
        
        if (riderDoc.exists) {
          final riderData = riderDoc.data()!;
          riderName = riderName ?? riderData['fullName']?.toString();
          riderCarModel = riderCarModel ?? 
                         riderData['vehicleModel']?.toString() ?? 
                         riderData['vehicleType']?.toString() ?? 
                         riderData['vehicleBrand']?.toString() ?? 
                         riderData['carModel']?.toString();
          riderPlateNumber = riderPlateNumber ?? 
                            riderData['plateNumber']?.toString() ?? 
                            riderData['licensePlate']?.toString() ?? 
                            riderData['vehiclePlate']?.toString();
          riderProfileImage = riderProfileImage ?? riderData['profileImageUrl']?.toString();
          
        }
      } catch (e) {
      }
    }
    
    
    int selectedRating = (booking['userRating'] != null && booking['userRating'] > 0) ? booking['userRating'] : 0;
    final TextEditingController reviewController = TextEditingController(text: booking['userReview'] ?? '');
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 20,
                offset: Offset(0, -5),
              ),
            ],
          ),
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Container(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Colors.grey[100]!, width: 1),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      (booking['userRating'] != null && booking['userRating'] > 0) ? 'Edit Your Rating' : 'Rate Your Ride',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close, color: Colors.grey[600], size: 24),
                      padding: EdgeInsets.zero,
                      constraints: BoxConstraints(),
                    ),
                  ],
                ),
              ),

              // Content
              Padding(
                padding: EdgeInsets.all(20),
                child: Column(
                  children: [
                    // Rider info
                    Container(
                      padding: EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.blue[50],
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: Colors.blue[100],
                            backgroundImage: (riderProfileImage != null && riderProfileImage.isNotEmpty)
                                ? NetworkImage(riderProfileImage)
                                : null,
                            onBackgroundImageError: (riderProfileImage != null && riderProfileImage.isNotEmpty)
                                ? (_, __) {}
                                : null,
                            child: (riderProfileImage == null || riderProfileImage.isEmpty)
                                ? Icon(Icons.person, size: 20, color: Colors.blue[700])
                                : null,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  riderName ?? 'Driver',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.black87,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  '${riderCarModel ?? 'Vehicle'} • ${riderPlateNumber ?? 'N/A'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey[600],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    SizedBox(height: 24),

                    // Rating stars
                    Text(
                      'How was your ride?',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    SizedBox(height: 16),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (index) {
                        return IconButton(
                          onPressed: () {
                            setState(() {
                              selectedRating = index + 1;
                            });
                          },
                          icon: Icon(
                            index < selectedRating ? Icons.star : Icons.star_border,
                            color: Colors.amber,
                            size: 32,
                          ),
                        );
                      }),
                    ),

                    SizedBox(height: 24),

                    // Review text field
                    TextField(
                      controller: reviewController,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: 'Share your experience (optional)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey[300]!),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.blue[400]!),
                        ),
                        contentPadding: EdgeInsets.all(16),
                      ),
                    ),

                    SizedBox(height: 24),

                    // Submit button
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: isSubmitting || selectedRating == 0
                            ? null
                            : () async {
                                setState(() {
                                  isSubmitting = true;
                                });

                                try {
                                  final riderId = booking['riderId'];
                                  final bookingId = booking['id'];
                                  
                                  
                                  if (riderId == null || riderId.toString().isEmpty) {
                                    if (mounted) {
                                      Navigator.of(context).pop(); // Close modal first
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Cannot rate this booking - rider information missing'),
                                          backgroundColor: Colors.red,
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    }
                                    return;
                                  }
                                  
                                  if (bookingId == null || bookingId.toString().isEmpty) {
                                    if (mounted) {
                                      Navigator.of(context).pop();
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Cannot rate this booking - booking ID missing'),
                                          backgroundColor: Colors.red,
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    }
                                    return;
                                  }

                                  
                                  await _bookingService.rateBooking(
                                    bookingId: bookingId.toString(),
                                    riderId: riderId.toString(),
                                    rating: selectedRating,
                                    review: reviewController.text.trim().isEmpty
                                        ? null
                                        : reviewController.text.trim(),
                                  );
                                  

                                  if (mounted) {
                                    Navigator.of(context).pop();
                                    // Refresh bookings to update the UI
                                    _loadBookings();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Thank you for your rating!'),
                                        backgroundColor: Colors.green[600],
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  setState(() {
                                    isSubmitting = false;
                                  });
                                  if (mounted) {
                                    Navigator.of(context).pop(); // Close modal even on error
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Failed to submit rating: ${e.toString()}'),
                                        backgroundColor: Colors.red,
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue[600],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: isSubmitting
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : Text(
                                (booking['userRating'] != null && booking['userRating'] > 0) ? 'Update Rating' : 'Submit Rating',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
