import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import 'package:share_plus/share_plus.dart';
import '../../services/referral_service.dart';
import '../../services/theme_service.dart';

class InviteFriendsScreen extends StatefulWidget {
  const InviteFriendsScreen({super.key});

  @override
  State<InviteFriendsScreen> createState() => _InviteFriendsScreenState();
}

class _InviteFriendsScreenState extends State<InviteFriendsScreen> {
  String? _referralCode;
  bool _isLoading = true;
  bool _isGenerating = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final code = await ReferralService.getExistingReferralCode();
      if (mounted) setState(() { _referralCode = code; _isLoading = false; });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _generateCode() async {
    setState(() => _isGenerating = true);
    HapticFeedback.mediumImpact();
    try {
      final code = await ReferralService.getOrCreateReferralCode();
      if (mounted) setState(() { _referralCode = code; _isGenerating = false; });
    } catch (_) {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  void _copyCode() {
    if (_referralCode == null) return;
    Clipboard.setData(ClipboardData(text: ReferralService.getReferralLink(_referralCode!)));
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Link copied!', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: ThemeService.c600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  void _shareCode() {
    if (_referralCode == null) return;
    HapticFeedback.lightImpact();
    final box = context.findRenderObject() as RenderBox?;
    Share.share(
      ReferralService.getShareMessage(_referralCode!),
      sharePositionOrigin: box != null
          ? box.localToGlobal(Offset.zero) & box.size
          : const Rect.fromLTWH(0, 0, 100, 100),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Top gradient section with banner
                Expanded(
                  flex: 5,
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [ThemeService.c400, ThemeService.c300],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Column(
                        children: [
                          // Back button
                          Align(
                            alignment: Alignment.centerLeft,
                            child: IconButton(
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: Colors.white),
                            ),
                          ),
                          // Lottie animation
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 40),
                              child: Lottie.asset('assets/images/Share.json', fit: BoxFit.contain),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Bottom white section
                Expanded(
                  flex: 6,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 28, 28, 0),
                    child: Column(
                      children: [
                        // Title
                        Text(
                          'Earn Free Coin',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ThemeService.c600),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Share your invite link with friends\nand earn \u20b15.00 when they complete a ride',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: Colors.grey[500], height: 1.5),
                        ),
                        const SizedBox(height: 24),

                        // Code box or generate
                        if (_referralCode != null)
                          GestureDetector(
                            onTap: _copyCode,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF5F5F5),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: Text(
                                      ReferralService.getReferralLink(_referralCode!),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: ThemeService.c600,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Icon(Icons.copy_rounded, size: 16, color: Colors.grey[400]),
                                ],
                              ),
                            ),
                          )
                        else
                          GestureDetector(
                            onTap: _isGenerating ? null : _generateCode,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF5F5F5),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: _isGenerating
                                  ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: ThemeService.c600))
                                  : Text(
                                      'Tap to generate code',
                                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.grey[400]),
                                    ),
                            ),
                          ),

                        const Spacer(),

                        // Share button
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: _referralCode != null ? _shareCode : (_isGenerating ? null : _generateCode),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: ThemeService.c600,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            child: const Text('SHARE', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 1)),
                          ),
                        ),
                        SizedBox(height: MediaQuery.of(context).padding.bottom + 24),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
