import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'withdrawal_service.dart';
import 'withdrawal_request_page.dart';
import 'withdrawal_history_page.dart';
import 'wallet_topup_page.dart';
import 'widgets/trip_receipt_sheet.dart';

class WalletPage extends StatefulWidget {
  const WalletPage({super.key});

  @override
  _WalletPageState createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> with TickerProviderStateMixin {
  late TabController _walletTabController; // Sub-tab for wallet transactions
  bool _isLoading = true;
  
  // Time period filter: 'daily', 'weekly', 'monthly'
  String _selectedTimePeriod = 'daily';
  
  // Wallet data
  double _availableBalance = 0.0;
  double _pendingWithdrawal = 0.0;
  double _totalWithdrawn = 0.0;
  double _nonWithdrawableCredits = 0.0;
  int _pendingWithdrawalsCount = 0;
  
  List<Map<String, dynamic>> _walletTransactions = [];
  StreamSubscription? _transactionsSubscription;

  @override
  void initState() {
    super.initState();
    _walletTabController = TabController(length: 3, vsync: this); // Credits, Commission & Cancel Fees tabs
    _loadWalletData();
    _setupRealtimeTransactions();
  }
  
  @override
  void dispose() {
    _walletTabController.dispose();
    _transactionsSubscription?.cancel();
    super.dispose();
  }

  void _setupRealtimeTransactions() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    _transactionsSubscription = FirebaseFirestore.instance
        .collection('DriversWalletTransactions')
        .where('driverId', isEqualTo: user.uid)
        .orderBy('timestamp', descending: true)
        .limit(200)
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      setState(() {
        _walletTransactions = snapshot.docs.map((doc) {
          final data = doc.data();
          return {'id': doc.id, ...data};
        }).toList();
      });
    }, onError: (e) {
      debugPrint('[WalletPage] DriversWalletTransactions query error: $e');
    });
  }

  Future<void> _loadWalletData() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Get wallet balance
      final walletBalance = await WithdrawalService.getWalletBalance(user.uid);
      final pendingWithdrawalsCount = await WithdrawalService.getPendingWithdrawalsCount(user.uid);

      setState(() {
        _availableBalance = walletBalance['availableBalance'];
        _pendingWithdrawal = walletBalance['pendingWithdrawal'];
        _totalWithdrawn = walletBalance['totalWithdrawn'];
        _nonWithdrawableCredits =
            (walletBalance['nonWithdrawableCredits'] ?? 0.0).toDouble();
        _pendingWithdrawalsCount = pendingWithdrawalsCount;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _navigateToTopUp() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => WalletTopUpPage(),
      ),
    );

    if (result == true) {
      _loadWalletData();
    }
  }

  Future<void> _navigateToWithdrawRequest() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => WithdrawalRequestPage(
          availableBalance: (_availableBalance - _nonWithdrawableCredits).clamp(0.0, _availableBalance),
        ),
      ),
    );

    if (result == true) {
      _loadWalletData();
    }
  }

  Future<void> _navigateToWithdrawalHistory() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => WithdrawalHistoryPage(),
      ),
    );
    
    _loadWalletData();
  }

  /// Returns the start date for the selected time period filter
  DateTime _getTimePeriodStartDate() {
    final now = DateTime.now();
    switch (_selectedTimePeriod) {
      case 'daily':
        return DateTime(now.year, now.month, now.day);
      case 'weekly':
        // Start of current week (Monday)
        final weekday = now.weekday; // 1=Mon, 7=Sun
        return DateTime(now.year, now.month, now.day - (weekday - 1));
      case 'monthly':
        return DateTime(now.year, now.month, 1);
      default:
        return DateTime(now.year, now.month, now.day);
    }
  }

  /// Filters transactions by the selected time period
  List<Map<String, dynamic>> _getTimePeriodFilteredTransactions() {
    final startDate = _getTimePeriodStartDate();
    return _walletTransactions.where((tx) {
      final rawTimestamp = tx['timestamp'];
      DateTime timestamp;
      if (rawTimestamp is Timestamp) {
        timestamp = rawTimestamp.toDate();
      } else if (rawTimestamp is String) {
        timestamp = DateTime.tryParse(rawTimestamp) ?? DateTime.now();
      } else {
        timestamp = DateTime.now();
      }
      return timestamp.isAfter(startDate) || timestamp.isAtSameMomentAs(startDate);
    }).toList();
  }

  /// Gets the total earnings/credits for the selected time period
  double _getTimePeriodTotal(String type) {
    final filtered = _getTimePeriodFilteredTransactions();
    double total = 0.0;
    for (var tx in filtered) {
      final txType = tx['type'] ?? '';
      final amount = (tx['amount'] ?? 0.0).toDouble();
      if (type == 'credits' && (txType == 'topup' || txType == 'earning' || txType == 'ride_earning' || txType == 'credit')) {
        total += amount;
      } else if (type == 'fees' && (txType == 'platform_fee' || txType == 'commission_fee' || txType == 'debit' || txType == 'fee')) {
        total += amount.abs(); // Use abs() since old commission_fee records have negative amounts
      } else if (type == 'c_credits' && txType == 'cancellation_fee') {
        total += amount;
      }
    }
    return total;
  }

  String _getTimePeriodLabel() {
    switch (_selectedTimePeriod) {
      case 'daily':
        return 'Today';
      case 'weekly':
        return 'This Week';
      case 'monthly':
        return 'This Month';
      default:
        return 'Today';
    }
  }

  int filteredTransactionCount(String filterType) {
    final timePeriodFiltered = _getTimePeriodFilteredTransactions();
    if (filterType == 'all') {
      return timePeriodFiltered.length;
    } else if (filterType == 'credits') {
      return timePeriodFiltered.where((tx) => 
        tx['type'] == 'topup' || tx['type'] == 'earning' || tx['type'] == 'ride_earning' || tx['type'] == 'credit'
      ).length;
    } else if (filterType == 'c_credits') {
      return timePeriodFiltered.where((tx) => tx['type'] == 'cancellation_fee').length;
    } else {
      return timePeriodFiltered.where((tx) => 
        tx['type'] == 'platform_fee' || tx['type'] == 'commission_fee' || tx['type'] == 'debit' || tx['type'] == 'fee'
      ).length;
    }
  }

  Widget _buildWalletTransactionsList(String filterType) {
    // First filter by time period, then by type
    final timePeriodFiltered = _getTimePeriodFilteredTransactions();
    List<Map<String, dynamic>> filteredTransactions;

    if (filterType == 'all') {
      filteredTransactions = timePeriodFiltered;
    } else if (filterType == 'credits') {
      filteredTransactions = timePeriodFiltered.where((tx) => 
        tx['type'] == 'topup' || tx['type'] == 'earning' || tx['type'] == 'ride_earning' || tx['type'] == 'credit'
      ).toList();
    } else if (filterType == 'c_credits') {
      filteredTransactions = timePeriodFiltered.where((tx) => 
        tx['type'] == 'cancellation_fee'
      ).toList();
    } else {
      filteredTransactions = timePeriodFiltered.where((tx) => 
        tx['type'] == 'platform_fee' || tx['type'] == 'commission_fee' || tx['type'] == 'debit' || tx['type'] == 'fee'
      ).toList();
    }

    if (filteredTransactions.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.inbox, size: 64, color: Colors.grey[400]),
              SizedBox(height: 16),
              Text(
                'No transactions yet',
                style: TextStyle(
                  fontSize: 18,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: filteredTransactions.length,
      itemBuilder: (context, index) {
        final tx = filteredTransactions[index];
        final type = tx['type'] ?? 'unknown';
        final amount = (tx['amount'] ?? 0.0).toDouble();
        final description = tx['description'] ?? 'Transaction';
        
        // Handle timestamp - can be Timestamp or String
        DateTime timestamp;
        final rawTimestamp = tx['timestamp'];
        if (rawTimestamp is Timestamp) {
          timestamp = rawTimestamp.toDate();
        } else if (rawTimestamp is String) {
          timestamp = DateTime.tryParse(rawTimestamp) ?? DateTime.now();
        } else {
          timestamp = DateTime.now();
        }

        IconData icon;
        Color color;
        String prefix;

        switch (type) {
          case 'topup':
          case 'credit':
          case 'earning':
          case 'ride_earning':
            icon = Icons.add_circle;
            color = Colors.green;
            prefix = '+';
            break;
          case 'cancellation_fee':
            icon = Icons.cancel;
            color = Colors.green;
            prefix = '+';
            break;
          case 'platform_fee':
          case 'commission_fee':
          case 'debit':
          case 'fee':
            icon = Icons.remove_circle;
            color = Colors.red;
            prefix = '-';
            break;
          case 'withdrawal':
            icon = Icons.account_balance;
            color = Colors.orange;
            prefix = '-';
            break;
          default:
            icon = Icons.swap_horiz;
            color = Colors.grey;
            prefix = '';
        }

        return Card(
          margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              final isRideTx = (tx['bookingId'] ?? '').toString().isNotEmpty;
              if (!isRideTx) return;
              TripReceiptSheet.show(
                context,
                data: tx,
                title: type == 'commission_fee' || type == 'platform_fee'
                    ? 'Commission Receipt'
                    : type == 'cancellation_fee'
                        ? 'Cancellation Fee'
                        : 'Trip Receipt',
              );
            },
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: color.withOpacity(0.1),
                child: Icon(icon, color: color),
              ),
              title: Text(
                type == 'cancellation_fee' 
                  ? 'Cancellation Fee'
                  : type == 'commission_fee' || type == 'platform_fee'
                      ? 'Commission Fee (${tx['commissionRate'] ?? '15%'})'
                      : description.split('(')[0].trim(),
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${timestamp.day}/${timestamp.month}/${timestamp.year} ${timestamp.hour}:${timestamp.minute.toString().padLeft(2, '0')}',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$prefix₱${amount.abs().toStringAsFixed(2)}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: color,
                    ),
                  ),
                  if ((tx['bookingId'] ?? '').toString().isNotEmpty)
                    Text(
                      'View receipt',
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.grey[500],
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTimePeriodChip(String value, String label) {
    final isSelected = _selectedTimePeriod == value;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedTimePeriod = value;
          });
        },
        child: AnimatedContainer(
          duration: Duration(milliseconds: 200),
          padding: EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? Color(0xFF1E40AF) : Colors.grey[100],
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? Color(0xFF1E40AF) : Colors.grey[300]!,
              width: 1.5,
            ),
            boxShadow: isSelected
                ? [BoxShadow(color: Color(0xFF1E40AF).withOpacity(0.3), blurRadius: 8, offset: Offset(0, 2))]
                : [],
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.grey[700],
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          title: Text('Wallet'),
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
        title: Text('Wallet'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: _loadWalletData,
            icon: Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Wallet Balance Card
            Card(
              margin: EdgeInsets.all(16),
              elevation: 6,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: EdgeInsets.all(24),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.account_balance_wallet, color: Colors.white, size: 28),
                            SizedBox(width: 12),
                            Text(
                              'My Wallet',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          onPressed: _navigateToWithdrawalHistory,
                          icon: Icon(Icons.history, color: Colors.white, size: 26),
                          tooltip: 'Payout History',
                        ),
                      ],
                    ),
                    SizedBox(height: 20),
                    
                    // Available Balance
                    Text(
                      '₱${_availableBalance.toStringAsFixed(2)}',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 48,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Available Balance',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.9),
                        fontSize: 16,
                      ),
                    ),
                    if (_nonWithdrawableCredits > 0) ...[
                      SizedBox(height: 14),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white.withOpacity(0.35)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.card_giftcard, color: Colors.amberAccent, size: 18),
                            SizedBox(width: 8),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'XICAR Compensation: ₱${_nonWithdrawableCredits.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Withdrawable: ₱${(_availableBalance - _nonWithdrawableCredits).clamp(0.0, _availableBalance).toStringAsFixed(2)} · cannot be cashed out',
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.85),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    SizedBox(height: 24),
                    
                    // Wallet Stats Row
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              Icon(Icons.pending_actions, color: Colors.white, size: 24),
                              SizedBox(height: 8),
                              Text(
                                '₱${_pendingWithdrawal.toStringAsFixed(2)}',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Pending',
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.9),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 60,
                          color: Colors.white.withOpacity(0.3),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Icon(Icons.check_circle, color: Colors.white, size: 24),
                              SizedBox(height: 8),
                              Text(
                                '₱${_totalWithdrawn.toStringAsFixed(2)}',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Withdrawn',
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.9),
                                  fontSize: 12,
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
            ),

            // Action Buttons
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _navigateToTopUp,
                      icon: Icon(Icons.add_circle, size: 20),
                      label: Text('Top Up'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _availableBalance >= 100 ? _navigateToWithdrawRequest : null,
                      icon: Icon(Icons.account_balance, size: 20),
                      label: Text('Payout'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF1E40AF),
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (_pendingWithdrawalsCount > 0)
              Container(
                margin: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange[50],
                  border: Border.all(color: Colors.orange, width: 1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.orange[700], size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'You have $_pendingWithdrawalsCount pending payout request(s)',
                        style: TextStyle(
                          color: Colors.orange[900],
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            SizedBox(height: 16),

            // Time Period Filter (Daily / Weekly / Monthly)
            Container(
              margin: EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Transaction History',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey[800],
                    ),
                  ),
                  SizedBox(height: 12),
                  Row(
                    children: [
                      _buildTimePeriodChip('daily', 'Daily'),
                      SizedBox(width: 8),
                      _buildTimePeriodChip('weekly', 'Weekly'),
                      SizedBox(width: 8),
                      _buildTimePeriodChip('monthly', 'Monthly'),
                    ],
                  ),
                  SizedBox(height: 12),
                  // Summary row for selected period
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Color(0xFFF0F7FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Color(0xFF1E40AF).withOpacity(0.2)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                '₱${_getTimePeriodTotal('credits').toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green[700],
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Earnings',
                                style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                              ),
                            ],
                          ),
                        ),
                        // Commission summary commented out
                        // Container(width: 1, height: 36, color: Colors.grey[300]),
                        // Expanded(
                        //   child: Column(
                        //     children: [
                        //       Text(
                        //         '-₱${_getTimePeriodTotal('fees').toStringAsFixed(2)}',
                        //         style: TextStyle(
                        //           fontSize: 16,
                        //           fontWeight: FontWeight.bold,
                        //           color: Colors.red[600],
                        //         ),
                        //       ),
                        //       SizedBox(height: 4),
                        //       Text(
                        //         'Commission',
                        //         style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                        //       ),
                        //     ],
                        //   ),
                        // ),
                        Container(width: 1, height: 36, color: Colors.grey[300]),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                '₱${_getTimePeriodTotal('c_credits').toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green[700],
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Cancel Fees',
                                style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 4),
                  Center(
                    child: Text(
                      _getTimePeriodLabel(),
                      style: TextStyle(fontSize: 12, color: Colors.grey[500], fontStyle: FontStyle.italic),
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 12),

            // Wallet Transactions with Sub-Tabs
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                children: [
                  Container(
                    margin: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: TabBar(
                      controller: _walletTabController,
                      indicatorSize: TabBarIndicatorSize.label,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      indicator: UnderlineTabIndicator(
                        borderSide: BorderSide(
                          color: Color(0xFF1E40AF),
                          width: 3,
                        ),
                      ),
                      labelColor: Color(0xFF1E40AF),
                      unselectedLabelColor: Colors.grey[600],
                      labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      unselectedLabelStyle: TextStyle(fontWeight: FontWeight.normal, fontSize: 12),
                      // ELLIECODE — text-only tabs so all 3 (Credits, Commission,
                      // Cancel Fees) fit evenly without overflowing or being cut off.
                      tabs: const [
                        Tab(text: 'Earnings'),
                        Tab(text: 'Commission'),
                        Tab(text: 'Cancel Fees'),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 400,
                    child: TabBarView(
                      controller: _walletTabController,
                      children: [
                        _buildWalletTransactionsList('credits'),
                        _buildWalletTransactionsList('fees'),
                        _buildWalletTransactionsList('c_credits'),
                      ],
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
}
