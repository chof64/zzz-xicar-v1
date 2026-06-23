import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../services/gift_card_service.dart';

/// Show a loading modal that runs gift redemption and displays the result
/// with the same Lottie animations used by the referral flow.
Future<void> showGiftCardRedeemModal(
  BuildContext context, {
  required Future<GiftCardRedeemResult> Function() action,
}) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'gift_card_result',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 350),
    pageBuilder: (_, __, ___) => const SizedBox.shrink(),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
      return ScaleTransition(
        scale: Tween<double>(begin: 0.7, end: 1.0).animate(curved),
        child: FadeTransition(
          opacity: animation,
          child: _GiftCardModalContent(action: action),
        ),
      );
    },
  );
}

// ── Modal that shows loading → then result ──────────────────────────────

class _GiftCardModalContent extends StatefulWidget {
  final Future<GiftCardRedeemResult> Function() action;
  const _GiftCardModalContent({required this.action});

  @override
  State<_GiftCardModalContent> createState() => _GiftCardModalContentState();
}

class _GiftCardModalContentState extends State<_GiftCardModalContent> {
  GiftCardRedeemResult? _result;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      final r = await widget.action();
      if (mounted) setState(() => _result = r);
    } catch (_) {
      if (mounted) {
        setState(() => _result = const GiftCardRedeemResult(
              success: false,
              title: 'Something went wrong',
              message: 'Please try again later.',
            ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_result == null) {
      // Loading state — same Lottie as referral flow
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 32),
          constraints: const BoxConstraints(maxWidth: 360),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 120,
                    height: 120,
                    child: Lottie.asset(
                      'assets/images/newloading.json',
                      fit: BoxFit.contain,
                      repeat: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Redeeming gift card…',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.black54,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return _GiftResultView(
      success: _result!.success,
      title: _result!.title,
      message: _result!.message,
    );
  }
}

// ── Result view with Lottie + text ──────────────────────────────────────

class _GiftResultView extends StatefulWidget {
  final bool success;
  final String title;
  final String message;

  const _GiftResultView({
    required this.success,
    required this.title,
    required this.message,
  });

  @override
  State<_GiftResultView> createState() => _GiftResultViewState();
}

class _GiftResultViewState extends State<_GiftResultView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _lottieController;
  bool _showContent = false;
  bool _lottieReady = false;

  @override
  void initState() {
    super.initState();
    _lottieController = AnimationController(vsync: this);
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _showContent = true);
    });
  }

  @override
  void dispose() {
    _lottieController.dispose();
    super.dispose();
  }

  void _onLottieLoaded(LottieComposition composition) {
    _lottieController.duration = composition.duration;
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) {
        setState(() => _lottieReady = true);
        _lottieController.repeat();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final accentColor =
        widget.success ? const Color(0xFF10B981) : Colors.red[500]!;

    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        constraints: const BoxConstraints(maxWidth: 360),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: accentColor.withValues(alpha: 0.25),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Same success/failed Lottie as the referral modal
                SizedBox(
                  width: 150,
                  height: 150,
                  child: AnimatedOpacity(
                    opacity: _lottieReady ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Lottie.asset(
                      widget.success
                          ? 'assets/images/successreferral.json'
                          : 'assets/images/failedreferral.json',
                      controller: _lottieController,
                      onLoaded: _onLottieLoaded,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                AnimatedOpacity(
                  opacity: _showContent ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 400),
                  child: AnimatedSlide(
                    offset: _showContent ? Offset.zero : const Offset(0, 0.3),
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOutCubic,
                    child: Text(
                      widget.title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: accentColor,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                AnimatedOpacity(
                  opacity: _showContent ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 500),
                  child: AnimatedSlide(
                    offset: _showContent ? Offset.zero : const Offset(0, 0.3),
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeOutCubic,
                    child: Text(
                      widget.message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Colors.black87,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                AnimatedOpacity(
                  opacity: _showContent ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 600),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 2,
                      ),
                      child: Text(
                        widget.success ? 'Awesome!' : 'Got it',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
