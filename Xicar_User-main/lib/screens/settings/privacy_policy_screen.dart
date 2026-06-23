import 'package:flutter/material.dart';
import '../../services/theme_service.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _sections = <Map<String, dynamic>>[
    {'icon': Icons.folder_outlined, 'title': 'Information We Collect', 'points': ['Personal information (name, email, phone)', 'Location data for ride services', 'Payment info for transactions', 'Trip history and preferences', 'Device info and usage data']},
    {'icon': Icons.settings_outlined, 'title': 'How We Use Your Information', 'points': ['Provide and improve our services', 'Process payments and transactions', 'Communicate about your rides', 'Ensure safety and security', 'Comply with legal obligations']},
    {'icon': Icons.share_outlined, 'title': 'Information Sharing', 'points': ['With drivers to facilitate rides', 'With payment processors', 'With assisting service providers', 'When required by law', 'We never sell your data']},
    {'icon': Icons.lock_outline_rounded, 'title': 'Data Security', 'points': ['Industry-standard encryption', 'Regular security audits', 'Secure storage and transmission', 'Access controls and auth']},
    {'icon': Icons.verified_user_outlined, 'title': 'Your Rights', 'points': ['Access your personal info', 'Request correction or deletion', 'Opt-out of marketing', 'Withdraw consent anytime', 'Data portability']},
    {'icon': Icons.cookie_outlined, 'title': 'Cookies & Tracking', 'points': ['Cookies to enhance experience', 'Analytics to improve services', 'Manage your preferences']},
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FB),
      body: SafeArea(
        child: Column(
          children: [
            // App bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                  ),
                  const Text('Privacy Policy', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                ],
              ),
            ),

            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                physics: const BouncingScrollPhysics(),
                itemCount: _sections.length + 2,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                      child: Text('Last updated September 30, 2025', style: TextStyle(fontSize: 12, color: Colors.grey[400])),
                    );
                  }
                  if (index == _sections.length + 1) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                      child: Text('Questions? privacy@xicarapp.com', style: TextStyle(fontSize: 13, color: Colors.grey[400])),
                    );
                  }
                  final s = _sections[index - 1];
                  return _buildCard(s['icon'] as IconData, s['title'] as String, (s['points'] as List).cast<String>());
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(IconData icon, String title, List<String> points) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: ThemeService.c50, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 18, color: ThemeService.c600),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                const SizedBox(height: 8),
                ...points.map((p) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 7),
                            child: Container(width: 4, height: 4, decoration: BoxDecoration(color: ThemeService.c300, shape: BoxShape.circle)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(p, style: TextStyle(fontSize: 13, color: Colors.grey[500], height: 1.5))),
                        ],
                      ),
                    )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
