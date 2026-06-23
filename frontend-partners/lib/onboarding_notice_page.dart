import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OnboardingNoticePage extends StatefulWidget {
  const OnboardingNoticePage({super.key});

  @override
  _OnboardingNoticePageState createState() => _OnboardingNoticePageState();
}

class _OnboardingNoticePageState extends State<OnboardingNoticePage> with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  
  bool _isTagalog = false;
  int _currentPage = 0;
  final PageController _pageController = PageController();

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 800),
    );
    
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
    
    _slideAnimation = Tween<Offset>(
      begin: Offset(0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic));
    
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _dismissNotice({bool neverShowAgain = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (neverShowAgain) {
      await prefs.setBool('show_onboarding_notice', false);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async => false,
      child: Scaffold(
        backgroundColor: Colors.black.withOpacity(0.7),
        body: FadeTransition(
          opacity: _fadeAnimation,
          child: SlideTransition(
            position: _slideAnimation,
            child: Center(
              child: Container(
                margin: EdgeInsets.symmetric(horizontal: 24, vertical: 40),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 20,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildHeader(),
                    Expanded(
                      child: PageView(
                        controller: _pageController,
                        onPageChanged: (index) {
                          setState(() => _currentPage = index);
                        },
                        children: [
                          _buildWelcomePage(),
                          _buildHowItWorksPage(),
                          _buildWalletRequirementPage(),
                        ],
                      ),
                    ),
                    _buildPageIndicator(),
                    _buildActionButtons(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
        ),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.local_taxi_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'XICAR',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                  Text(
                    _isTagalog ? 'Mag-drive. Kumita.' : 'Drive. Earn.',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.9),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          InkWell(
            onTap: () {
              setState(() => _isTagalog = !_isTagalog);
            },
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withOpacity(0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.language_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                  SizedBox(width: 6),
                  Text(
                    _isTagalog ? 'EN' : 'TL',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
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

  Widget _buildWelcomePage() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(24),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1E40AF).withOpacity(0.1), Color(0xFF3B82F6).withOpacity(0.05)],
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.local_taxi_rounded,
              size: 80,
              color: Color(0xFF1E40AF),
            ),
          ),
          SizedBox(height: 24),
          Text(
            _isTagalog ? 'Maligayang Pagdating sa XICAR!' : 'Welcome to XICAR!',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E40AF),
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 16),
          Text(
            _isTagalog
                ? 'Salamat sa pagsali sa aming koponan ng mga propesyonal na driver!'
                : 'Thank you for joining our team of professional drivers!',
            style: TextStyle(
              fontSize: 16,
              color: Colors.grey[700],
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 24),
          Container(
            padding: EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.blue[50],
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Color(0xFF1E40AF).withOpacity(0.2)),
            ),
            child: Column(
              children: [
                Icon(Icons.info_outline_rounded, color: Color(0xFF1E40AF), size: 32),
                SizedBox(height: 12),
                Text(
                  _isTagalog
                      ? 'Basahin ang mahalagang impormasyon tungkol sa kung paano gumagana ang XICAR at mga kinakailangan para magsimula.'
                      : 'Please read the important information about how XICAR works and requirements to get started.',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[800],
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHowItWorksPage() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isTagalog ? 'Paano Gumagana ang XICAR' : 'How XICAR Works',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E40AF),
            ),
          ),
          SizedBox(height: 20),
          _buildStep(
            number: '1',
            icon: Icons.notifications_active_rounded,
            title: _isTagalog ? 'Tumanggap ng Booking' : 'Receive Bookings',
            description: _isTagalog
                ? 'Makakatanggap ka ng notification kapag may bagong customer na nag-book ng ride sa inyong lugar.'
                : 'You\'ll receive notifications when customers book a ride in your area.',
            color: Color(0xFF3B82F6),
          ),
          SizedBox(height: 16),
          _buildStep(
            number: '2',
            icon: Icons.check_circle_rounded,
            title: _isTagalog ? 'Tanggapin ang Order' : 'Accept the Order',
            description: _isTagalog
                ? 'Piliin kung gusto mong tanggapin ang booking. Makikita mo ang detalye tulad ng pickup location, destination, at bayad.'
                : 'Choose to accept the booking. You\'ll see details like pickup location, destination, and fare.',
            color: Color(0xFF10B981),
          ),
          SizedBox(height: 16),
          _buildStep(
            number: '3',
            icon: Icons.navigation_rounded,
            title: _isTagalog ? 'Sunduin ang Pasahero' : 'Pick Up Passenger',
            description: _isTagalog
                ? 'Pumunta sa pickup location gamit ang navigation. I-update ang status ng booking.'
                : 'Navigate to the pickup location. Update the booking status accordingly.',
            color: Color(0xFFF59E0B),
          ),
          SizedBox(height: 16),
          _buildStep(
            number: '4',
            icon: Icons.payments_rounded,
            title: _isTagalog ? 'Kumita at Bayaran' : 'Earn and Get Paid',
            description: _isTagalog
                ? 'Kumpletuhin ang trip at kolektahin ang bayad. Ang iyong kita ay dadagdag sa iyong wallet.'
                : 'Complete the trip and collect payment. Your earnings will be added to your wallet.',
            color: Color(0xFF8B5CF6),
          ),
        ],
      ),
    );
  }

  Widget _buildWalletRequirementPage() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(24),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFFBBF24), Color(0xFFF59E0B)],
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.account_balance_wallet_rounded,
              size: 64,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 24),
          Text(
            _isTagalog ? 'Mahalagang Paalala!' : 'Important Notice!',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E40AF),
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 20),
          Container(
            padding: EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1E40AF).withOpacity(0.1), Color(0xFF3B82F6).withOpacity(0.05)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Color(0xFF1E40AF).withOpacity(0.2), width: 2),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Color(0xFF1E40AF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.info_rounded, color: Colors.white, size: 24),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _isTagalog ? 'Kinakailangan na Balanse' : 'Required Balance',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1E40AF),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 16),
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '₱',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF10B981),
                        ),
                      ),
                      Text(
                        '100.00',
                        style: TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 16),
                Text(
                  _isTagalog
                      ? 'Kailangan mong magkaroon ng hindi bababa sa ₱100 sa iyong wallet upang makatanggap ng mga booking.'
                      : 'You need to maintain at least ₱100 in your wallet to receive bookings.',
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.grey[800],
                    height: 1.6,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          SizedBox(height: 20),
          _buildInfoCard(
            icon: Icons.question_answer_rounded,
            title: _isTagalog ? 'Bakit kailangan ng ₱100?' : 'Why ₱100 required?',
            description: _isTagalog
                ? 'Ang booking fee ay binabawas sa bawat ride. Pinapanatili nito ang kalidad ng serbisyo at tumutulong sa pagpapanatili ng platform.'
                : 'Booking fees are deducted per ride. This maintains service quality and helps sustain the platform.',
            color: Color(0xFF3B82F6),
          ),
          SizedBox(height: 12),
          _buildInfoCard(
            icon: Icons.sync_rounded,
            title: _isTagalog ? 'Paano mag-reload?' : 'How to reload?',
            description: _isTagalog
                ? 'Pumunta sa Settings > Wallet para mag-add ng funds. Pwedeng magbayad online o sa partner stores.'
                : 'Go to Settings > Wallet to add funds. You can pay online or at partner stores.',
            color: Color(0xFF8B5CF6),
          ),
          SizedBox(height: 12),
          _buildInfoCard(
            icon: Icons.trending_up_rounded,
            title: _isTagalog ? 'Kumita ng Higit Pa' : 'Earn More',
            description: _isTagalog
                ? 'Mas maraming trips, mas malaki ang kita! Walang limit sa iyong earning potential.'
                : 'More trips mean more earnings! There\'s no limit to your earning potential.',
            color: Color(0xFF10B981),
          ),
        ],
      ),
    );
  }

  Widget _buildStep({
    required String number,
    required IconData icon,
    required String title,
    required String description,
    required Color color,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [color, color.withOpacity(0.7)],
            ),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.3),
                blurRadius: 8,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Center(
            child: Text(
              number,
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey[900],
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 6),
              Text(
                description,
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey[700],
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoCard({
    required IconData icon,
    required String title,
    required String description,
    required Color color,
  }) {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[700],
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPageIndicator() {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(3, (index) {
          return Container(
            margin: EdgeInsets.symmetric(horizontal: 4),
            width: _currentPage == index ? 24 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: _currentPage == index ? Color(0xFF1E40AF) : Colors.grey[300],
              borderRadius: BorderRadius.circular(4),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildActionButtons() {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      child: Column(
        children: [
          if (_currentPage < 2)
            ElevatedButton(
              onPressed: () {
                _pageController.nextPage(
                  duration: Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Color(0xFF1E40AF),
                padding: EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 2,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _isTagalog ? 'Susunod' : 'Next',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(Icons.arrow_forward_rounded, color: Colors.white),
                ],
              ),
            )
          else
            ElevatedButton(
              onPressed: () => _dismissNotice(),
              style: ElevatedButton.styleFrom(
                backgroundColor: Color(0xFF10B981),
                padding: EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 2,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle_rounded, color: Colors.white),
                  SizedBox(width: 8),
                  Text(
                    _isTagalog ? 'Naiintindihan Ko' : 'Got It',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          SizedBox(height: 10),
          TextButton(
            onPressed: () => _dismissNotice(neverShowAgain: true),
            style: TextButton.styleFrom(
              padding: EdgeInsets.symmetric(vertical: 8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.visibility_off_rounded, color: Colors.grey[600], size: 18),
                SizedBox(width: 6),
                Text(
                  _isTagalog ? 'Huwag nang ipakita muli' : 'Never show again',
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
