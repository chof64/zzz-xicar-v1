import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:async';
import '../../services/theme_service.dart';

class EmailVerificationScreen extends StatefulWidget {
  final String email;

  const EmailVerificationScreen({super.key, required this.email});

  @override
  State<EmailVerificationScreen> createState() => _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  bool _isEmailVerified = false;
  bool _canResendEmail = false;
  Timer? _resendTimer;
  int _resendCountdown = 60;
  bool _isCheckingVerification = false;
  bool _initialEmailSent = false;

  @override
  void initState() {
    super.initState();
    _isEmailVerified = FirebaseAuth.instance.currentUser?.emailVerified ?? false;
    if (!_isEmailVerified) {
      // Send the verification email ONCE on open. No background polling —
      // the user explicitly taps "I've verified my email" to confirm.
      _sendVerificationEmail(isInitial: true);
      _startResendTimer();
    }
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    super.dispose();
  }

  Future<void> _sendVerificationEmail({bool isInitial = false}) async {
    // Guard against duplicate sends (e.g. rapid rebuilds / repeat taps).
    if (isInitial && _initialEmailSent) return;
    try {
      await FirebaseAuth.instance.currentUser?.sendEmailVerification();
      _initialEmailSent = true;
      if (mounted && !isInitial) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Verification email sent to ${widget.email}'),
            backgroundColor: ThemeService.c600,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            margin: const EdgeInsets.all(16),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red, behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  void _startResendTimer() {
    if (!mounted) return;
    setState(() { _resendCountdown = 60; _canResendEmail = false; });
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) { timer.cancel(); return; }
      if (_resendCountdown > 0) {
        setState(() => _resendCountdown--);
      } else {
        setState(() => _canResendEmail = true);
        timer.cancel();
      }
    });
  }

  /// Manually triggered by the user tapping "I've verified my email".
  /// No background polling runs — this is the ONLY path that checks.
  Future<void> _checkEmailVerified() async {
    if (_isCheckingVerification || !mounted) return;
    setState(() => _isCheckingVerification = true);

    try {
      await FirebaseAuth.instance.currentUser?.reload();
    } catch (_) {
      // Fall through to the "not verified yet" branch on network errors.
    }

    if (!mounted) return;
    final verified = FirebaseAuth.instance.currentUser?.emailVerified ?? false;

    setState(() {
      _isCheckingVerification = false;
      _isEmailVerified = verified;
    });

    if (verified) {
      _resendTimer?.cancel();
      await Future.delayed(const Duration(milliseconds: 1400));
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.schedule_rounded, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  "We couldn't verify yet. Please tap the link in your email first.",
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.orange.shade700,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          margin: const EdgeInsets.all(16),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _resendEmail() async {
    if (!_canResendEmail) return;
    await _sendVerificationEmail();
    _startResendTimer();
  }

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
                  const Text('Email Verification', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                physics: const BouncingScrollPhysics(),
                child: Column(
                  children: [
                    const SizedBox(height: 20),

                    // Animated icon
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0.0, end: 1.0),
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.elasticOut,
                      builder: (context, value, child) => Transform.scale(
                        scale: value,
                        child: Container(
                          width: 100,
                          height: 100,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: _isEmailVerified
                                  ? [const Color(0xFF10B981), const Color(0xFF059669)]
                                  : [ThemeService.c400, ThemeService.c600],
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: (_isEmailVerified ? const Color(0xFF10B981) : ThemeService.c400).withValues(alpha: 0.3),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Icon(
                            _isEmailVerified ? Icons.check_rounded : Icons.mail_outline_rounded,
                            size: 44,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 28),

                    Text(
                      _isEmailVerified ? 'Email Verified!' : 'Check Your Inbox',
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Color(0xFF111827)),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isEmailVerified
                          ? 'Your email has been verified successfully'
                          : 'We sent a verification link to',
                      style: TextStyle(fontSize: 14, color: Colors.grey[500]),
                      textAlign: TextAlign.center,
                    ),
                    if (!_isEmailVerified) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: ThemeService.c50,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          widget.email,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ThemeService.c600),
                        ),
                      ),
                    ],

                    const SizedBox(height: 32),

                    if (!_isEmailVerified) ...[
                      // Steps card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 4)),
                          ],
                        ),
                        child: Column(
                          children: [
                            _step(Icons.inbox_rounded, 'Open your email app'),
                            Padding(
                              padding: const EdgeInsets.only(left: 18),
                              child: Container(width: 1.5, height: 16, color: ThemeService.c100),
                            ),
                            _step(Icons.touch_app_rounded, 'Tap the verification link'),
                            Padding(
                              padding: const EdgeInsets.only(left: 18),
                              child: Container(width: 1.5, height: 16, color: ThemeService.c100),
                            ),
                            _step(Icons.verified_rounded, 'Return here & tap "I\'ve verified"'),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // Spam hint
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF8E1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.lightbulb_outline_rounded, size: 18, color: Color(0xFFF59E0B)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                "Can't find it? Check your spam or junk folder",
                                style: TextStyle(fontSize: 13, color: Colors.amber[900], fontWeight: FontWeight.w500),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 28),

                      // Verify button
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _isCheckingVerification ? null : _checkEmailVerified,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ThemeService.c600,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: _isCheckingVerification
                              ? const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                                    SizedBox(width: 12),
                                    Text('Checking…', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                  ],
                                )
                              : const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.check_circle_outline_rounded, size: 20),
                                    SizedBox(width: 8),
                                    Text("I've verified my email", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Resend
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton(
                          onPressed: _canResendEmail ? _resendEmail : null,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ThemeService.c600,
                            side: BorderSide(color: _canResendEmail ? ThemeService.c200 : Colors.grey[200]!),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: Text(
                            _canResendEmail ? 'Resend Email' : 'Resend in ${_resendCountdown}s',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: _canResendEmail ? ThemeService.c600 : Colors.grey[400],
                            ),
                          ),
                        ),
                      ),
                    ] else ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 4)),
                          ],
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: const BoxDecoration(color: Color(0xFFECFDF5), shape: BoxShape.circle),
                              child: const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 28),
                            ),
                            const SizedBox(height: 12),
                            const Text('Redirecting to home...', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF065F46))),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _step(IconData icon, String text) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: ThemeService.c50,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: ThemeService.c600),
        ),
        const SizedBox(width: 14),
        Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF374151))),
      ],
    );
  }
}
