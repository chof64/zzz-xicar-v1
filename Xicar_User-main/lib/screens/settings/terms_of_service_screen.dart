import 'package:flutter/material.dart';
import '../../services/theme_service.dart';

class TermsOfServiceScreen extends StatelessWidget {
  const TermsOfServiceScreen({super.key});

  static const _sections = <Map<String, dynamic>>[
    {'icon': Icons.check_circle_outline_rounded, 'title': 'Acceptance of Terms', 'body': 'By accessing and using Xicar services, you accept and agree to be bound by these Terms of Service. If you do not agree to these terms, please do not use our services.'},
    {'icon': Icons.person_outline_rounded, 'title': 'User Eligibility', 'body': 'You must be at least 18 years old to use our services. By using Xicar, you represent and warrant that you meet this age requirement and have the legal capacity to enter into this agreement.'},
    {'icon': Icons.lock_outline_rounded, 'title': 'Account Responsibilities', 'body': 'You are responsible for maintaining the confidentiality of your account credentials. You agree to notify us immediately of any unauthorized use of your account.'},
    {'icon': Icons.directions_car_outlined, 'title': 'Service Usage', 'body': 'Our platform connects riders with drivers. We do not provide transportation services directly. Drivers are independent contractors. You agree to use our services lawfully.'},
    {'icon': Icons.payment_outlined, 'title': 'Payment Terms', 'body': 'You agree to pay all fees for services used. Prices are subject to change. Payment processing is handled securely through our payment partners. Cancellation fees may apply.'},
    {'icon': Icons.event_busy_outlined, 'title': 'Cancellation & Refunds', 'body': 'Cancellations made within the free cancellation window will not incur fees. Late cancellations may be subject to charges. Refunds are processed on a case-by-case basis.'},
    {'icon': Icons.handshake_outlined, 'title': 'User Conduct', 'body': 'Users must treat drivers with respect. Harassment, discrimination, or violence will result in account termination. Report any safety concerns immediately.'},
    {'icon': Icons.copyright_outlined, 'title': 'Intellectual Property', 'body': 'All content, trademarks, and intellectual property rights belong to Xicar. You may not copy, modify, or distribute our content without permission.'},
    {'icon': Icons.shield_outlined, 'title': 'Limitation of Liability', 'body': 'Xicar is not liable for indirect, incidental, or consequential damages. Our liability is limited to the amount paid for the service.'},
    {'icon': Icons.balance_outlined, 'title': 'Dispute Resolution', 'body': 'Disputes will be resolved through binding arbitration in accordance with the laws of the Philippines.'},
    {'icon': Icons.privacy_tip_outlined, 'title': 'Privacy & Data', 'body': 'Your use of our services is also governed by our Privacy Policy. We collect and use data as described in the Privacy Policy.'},
    {'icon': Icons.update_outlined, 'title': 'Modifications', 'body': 'We reserve the right to modify or discontinue services at any time. Continued use after changes constitutes acceptance of new terms.'},
    {'icon': Icons.block_outlined, 'title': 'Termination', 'body': 'We may suspend or terminate your account for violations of these terms. You may close your account at any time.'},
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
                  const Text('Terms of Service', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                ],
              ),
            ),

            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                physics: const BouncingScrollPhysics(),
                itemCount: _sections.length + 2, // +1 header, +1 footer
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                      child: Text('Effective September 30, 2025', style: TextStyle(fontSize: 12, color: Colors.grey[400])),
                    );
                  }
                  if (index == _sections.length + 1) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                      child: Text('Questions? support@xicarapp.com', style: TextStyle(fontSize: 13, color: Colors.grey[400])),
                    );
                  }
                  final s = _sections[index - 1];
                  return _buildCard(s['icon'] as IconData, s['title'] as String, s['body'] as String);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(IconData icon, String title, String body) {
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
                const SizedBox(height: 4),
                Text(body, style: TextStyle(fontSize: 13, color: Colors.grey[500], height: 1.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
