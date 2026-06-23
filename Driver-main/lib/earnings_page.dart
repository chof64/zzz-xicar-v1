import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'earnings_service.dart';
import 'widgets/trip_receipt_sheet.dart';

class EarningsPage extends StatefulWidget {
  const EarningsPage({super.key});

  @override
  _EarningsPageState createState() => _EarningsPageState();
}

class _EarningsPageState extends State<EarningsPage> with SingleTickerProviderStateMixin {
  bool _isLoading = true;
  late TabController _tabController;
  
  // Time period earnings data
  double _todayEarnings = 0.0;
  double _todayCash = 0.0;
  double _todayOnline = 0.0;
  int _todayTrips = 0;
  
  double _weeklyEarnings = 0.0;
  double _weeklyCash = 0.0;
  double _weeklyOnline = 0.0;
  int _weeklyTrips = 0;
  
  double _monthlyEarnings = 0.0;
  double _monthlyCash = 0.0;
  double _monthlyOnline = 0.0;
  int _monthlyTrips = 0;
  
  double _totalEarnings = 0.0;
  double _totalCash = 0.0;
  double _totalOnline = 0.0;
  int _totalTrips = 0;
  
  List<Map<String, dynamic>> _recentTransactions = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadEarningsData();
  }
  
  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadEarningsData() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        print('[EarningsPage] No signed-in user — cannot load earnings');
        return;
      }

      print('[EarningsPage] Loading earnings for uid=${user.uid}');
      final summary = await EarningsService.getEarningsSummary(user.uid);
      print(
        '[EarningsPage] UI totals: today=${summary['todayEarnings']} '
        'allTime=${summary['totalEarnings']} trips=${summary['totalTrips']} '
        'recent=${(summary['recentEarnings'] as List?)?.length ?? 0}',
      );

      setState(() {
        // Today
        _todayEarnings = (summary['todayEarnings'] ?? 0.0).toDouble();
        _todayCash = (summary['todayCash'] ?? 0.0).toDouble();
        _todayOnline = (summary['todayOnline'] ?? 0.0).toDouble();
        _todayTrips = summary['todayTrips'] ?? 0;
        
        // Weekly
        _weeklyEarnings = (summary['weeklyEarnings'] ?? 0.0).toDouble();
        _weeklyCash = (summary['weeklyCash'] ?? 0.0).toDouble();
        _weeklyOnline = (summary['weeklyOnline'] ?? 0.0).toDouble();
        _weeklyTrips = summary['weeklyTrips'] ?? 0;
        
        // Monthly
        _monthlyEarnings = (summary['monthlyEarnings'] ?? 0.0).toDouble();
        _monthlyCash = (summary['monthlyCash'] ?? 0.0).toDouble();
        _monthlyOnline = (summary['monthlyOnline'] ?? 0.0).toDouble();
        _monthlyTrips = summary['monthlyTrips'] ?? 0;
        
        // All Time
        _totalEarnings = (summary['totalEarnings'] ?? 0.0).toDouble();
        _totalCash = (summary['totalCash'] ?? 0.0).toDouble();
        _totalOnline = (summary['totalOnline'] ?? 0.0).toDouble();
        _totalTrips = summary['totalTrips'] ?? 0;
        
        // Recent transactions
        _recentTransactions = List<Map<String, dynamic>>.from(summary['recentEarnings'] ?? []);
        _isLoading = false;
      });
    } catch (e, st) {
      debugPrint('[EarningsPage] _loadEarningsData failed: $e\n$st');
      setState(() => _isLoading = false);
    }
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(Duration(days: 1));
    
    if (date.isAfter(today)) {
      return 'Today ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } else if (date.isAfter(yesterday)) {
      return 'Yesterday ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } else {
      return '${date.month}/${date.day}/${date.year}';
    }
  }

  // Build period summary card
  Widget _buildPeriodSummaryCard({
    required String title,
    required String period,
    required double totalEarnings,
    required double cashEarnings,
    required double onlineEarnings,
    required int trips,
    required List<Color> gradientColors,
    required IconData icon,
  }) {
    final avgPerTrip = trips > 0 ? totalEarnings / trips : 0.0;
    
    return Card(
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradientColors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        padding: EdgeInsets.all(24),
        child: Column(
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: Colors.white, size: 28),
                      SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    period,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 20),
            
            // Total Earnings Amount
            Text(
              '₱${totalEarnings.toStringAsFixed(2)}',
              style: TextStyle(
                color: Colors.white,
                fontSize: 44,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Total Earnings',
              style: TextStyle(
                color: Colors.white.withOpacity(0.9),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            
            SizedBox(height: 20),
            Divider(color: Colors.white.withOpacity(0.3), thickness: 1),
            SizedBox(height: 16),
            
            // Stats Row
            Row(
              children: [
                // Cash
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        padding: EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.money, color: Colors.white, size: 24),
                      ),
                      SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '₱${cashEarnings.toStringAsFixed(0)}',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        'Cash',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.8),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                // Divider
                Container(
                  width: 1,
                  height: 60,
                  color: Colors.white.withOpacity(0.3),
                ),
                // Online
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        padding: EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.credit_card, color: Colors.white, size: 24),
                      ),
                      SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '₱${onlineEarnings.toStringAsFixed(0)}',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        'Online',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.8),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                // Divider
                Container(
                  width: 1,
                  height: 60,
                  color: Colors.white.withOpacity(0.3),
                ),
                // Trips
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        padding: EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.local_taxi, color: Colors.white, size: 24),
                      ),
                      SizedBox(height: 8),
                      Text(
                        '$trips',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Trips',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.8),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                // Divider
                Container(
                  width: 1,
                  height: 60,
                  color: Colors.white.withOpacity(0.3),
                ),
                // Avg
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        padding: EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.trending_up, color: Colors.white, size: 24),
                      ),
                      SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '₱${avgPerTrip.toStringAsFixed(0)}',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        'Avg/Trip',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.8),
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
    );
  }

  // Build transaction item
  Widget _buildTransactionItem(Map<String, dynamic> transaction) {
    final earnings = (transaction['earnings'] ?? 0.0).toDouble();
    final paymentType = transaction['paymentType'] ?? 'cash';
    final isCash = paymentType == 'cash';
    final completedAt = transaction['completedAt'] as DateTime? ?? DateTime.now();
    final pickup = transaction['pickupLocation']?['address'] ?? 'Unknown';
    final destination = transaction['destination']?['address'] ?? 'Unknown';
    
    return Card(
      margin: EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => TripReceiptSheet.show(
          context,
          data: transaction,
          title: 'Trip Receipt',
        ),
        child: ListTile(
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: CircleAvatar(
            backgroundColor: isCash ? Color(0xFFDCFCE7) : Color(0xFFDBEAFE),
            child: Icon(
              isCash ? Icons.money : Icons.credit_card,
              color: isCash ? Color(0xFF16A34A) : Color(0xFF2563EB),
            ),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  '₱${earnings.toStringAsFixed(2)}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Color(0xFF1E40AF),
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isCash ? Color(0xFF16A34A) : Color(0xFF2563EB),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isCash ? '💵 Cash' : '💳 Online',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: 4),
              Text(
                '📍 $pickup → $destination',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              SizedBox(height: 2),
              Text(
                _formatDate(completedAt),
                style: TextStyle(fontSize: 11, color: Colors.grey[500]),
              ),
            ],
          ),
          trailing: Icon(Icons.chevron_right_rounded,
              color: Colors.grey[400], size: 22),
        ),
      ),
    );
  }

  // Build tab content
  Widget _buildTabContent({
    required String title,
    required String period,
    required double totalEarnings,
    required double cashEarnings,
    required double onlineEarnings,
    required int trips,
    required List<Color> gradientColors,
    required IconData icon,
    bool showTransactions = false,
  }) {
    return RefreshIndicator(
      onRefresh: _loadEarningsData,
      child: SingleChildScrollView(
        physics: AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPeriodSummaryCard(
              title: title,
              period: period,
              totalEarnings: totalEarnings,
              cashEarnings: cashEarnings,
              onlineEarnings: onlineEarnings,
              trips: trips,
              gradientColors: gradientColors,
              icon: icon,
            ),
            
            if (showTransactions) ...[
              SizedBox(height: 24),
              Text(
                'Recent Transactions',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E40AF),
                ),
              ),
              SizedBox(height: 12),
              if (_recentTransactions.isEmpty)
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      children: [
                        Icon(Icons.receipt_long, size: 48, color: Colors.grey[400]),
                        SizedBox(height: 12),
                        Text(
                          'No transactions yet',
                          style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                        ),
                        Text(
                          'Complete rides to start earning!',
                          style: TextStyle(color: Colors.grey[500]),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...(_recentTransactions.take(10).map((tx) => _buildTransactionItem(tx)).toList()),
            ],
            
            SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          title: Text('Earnings'),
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
        title: Text('Earnings'),
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            onPressed: _loadEarningsData,
            icon: Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          unselectedLabelStyle: TextStyle(fontWeight: FontWeight.normal, fontSize: 12),
          tabs: [
            Tab(text: 'Today'),
            Tab(text: 'Weekly'),
            Tab(text: 'Monthly'),
            Tab(text: 'All Time'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Today Tab
          _buildTabContent(
            title: "Today's Earnings",
            period: 'Today',
            totalEarnings: _todayEarnings,
            cashEarnings: _todayCash,
            onlineEarnings: _todayOnline,
            trips: _todayTrips,
            gradientColors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
            icon: Icons.today,
            showTransactions: true,
          ),
          
          // Weekly Tab
          _buildTabContent(
            title: 'Weekly Earnings',
            period: 'This Week',
            totalEarnings: _weeklyEarnings,
            cashEarnings: _weeklyCash,
            onlineEarnings: _weeklyOnline,
            trips: _weeklyTrips,
            gradientColors: [Color(0xFF8B5CF6), Color(0xFF6D28D9)],
            icon: Icons.date_range,
          ),
          
          // Monthly Tab
          _buildTabContent(
            title: 'Monthly Earnings',
            period: 'This Month',
            totalEarnings: _monthlyEarnings,
            cashEarnings: _monthlyCash,
            onlineEarnings: _monthlyOnline,
            trips: _monthlyTrips,
            gradientColors: [Color(0xFFF59E0B), Color(0xFFD97706)],
            icon: Icons.calendar_month,
          ),
          
          // All Time Tab
          _buildTabContent(
            title: 'All Time Earnings',
            period: 'Lifetime',
            totalEarnings: _totalEarnings,
            cashEarnings: _totalCash,
            onlineEarnings: _totalOnline,
            trips: _totalTrips,
            gradientColors: [Color(0xFF10B981), Color(0xFF059669)],
            icon: Icons.account_balance_wallet,
            showTransactions: true,
          ),
        ],
      ),
    );
  }
}
// Payment WebView Widget
class PaymentWebView extends StatefulWidget {
  final String paymentUrl;
  final double amount;
  final String paymentMethod;

  const PaymentWebView({
    super.key,
    required this.paymentUrl,
    required this.amount,
    required this.paymentMethod,
  });

  @override
  _PaymentWebViewState createState() => _PaymentWebViewState();
}

class _PaymentWebViewState extends State<PaymentWebView> {
  late WebViewController _controller;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            setState(() { _isLoading = true; });
          },
          onPageFinished: (url) {
            setState(() { _isLoading = false; });
            if (url.contains('payment/success')) {
              _handlePaymentSuccess();
            } else if (url.contains('payment/failed') || url.contains('payment/cancelled')) {
              _handlePaymentFailure();
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.paymentUrl));
  }

  void _handlePaymentSuccess() {
    Navigator.pop(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(color: Colors.green.withOpacity(0.1), shape: BoxShape.circle),
                child: Icon(Icons.check_circle, color: Colors.green, size: 50),
              ),
              SizedBox(height: 24),
              Text('Payment Successful!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.green)),
              SizedBox(height: 12),
              Text('₱${widget.amount.toStringAsFixed(2)}', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF))),
              SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF1E40AF), padding: EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: Text('Done', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handlePaymentFailure() {
    Navigator.pop(context);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Payment Failed'),
        content: Text('Your payment could not be completed. Please try again.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String methodName = widget.paymentMethod == 'GCASH' ? 'GCash' : 'PayMaya';
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        title: Text('Pay with $methodName'),
        leading: IconButton(
          icon: Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading) Container(color: Colors.white, child: Center(child: CircularProgressIndicator())),
        ],
      ),
    );
  }
}
