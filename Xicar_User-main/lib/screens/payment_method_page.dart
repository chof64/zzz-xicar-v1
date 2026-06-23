// ignore_for_file: unused_element, unused_local_variable
// Some legacy Maya helpers and locals are kept for fallback paths.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:lottie/lottie.dart';
import 'dart:convert';
import 'dart:ui';
import '../services/theme_service.dart';
import '../services/maya_link_service.dart';
import '../services/maya_card_service.dart';
import '../config/api_config.dart';

/// Modern full-screen payment method selector.
/// Returns the selected payment method string via Navigator.pop().
class PaymentMethodPage extends StatefulWidget {
  final String currentMethod;
  final double walletBalance;
  final double fare;
  final List<Map<String, dynamic>> savedCards;

  const PaymentMethodPage({
    super.key,
    required this.currentMethod,
    required this.walletBalance,
    required this.fare,
    this.savedCards = const [],
  });

  @override
  State<PaymentMethodPage> createState() => _PaymentMethodPageState();
}

class _PaymentMethodPageState extends State<PaymentMethodPage> {
  late String _selected;
  List<Map<String, dynamic>> _linkedEwallets = [];
  List<Map<String, dynamic>> _mayaLinks = [];
  List<Map<String, dynamic>> _mayaCards = [];
  bool _isLinking = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.currentMethod;
    // Paint any cached Maya links/cards instantly, then refresh in background.
    _mayaLinks = MayaLinkService.cachedLinks();
    _mayaCards = MayaCardService.cachedCards();
    _loadLinkedEwallets();
    _loadMayaLinkedWallet();
    _loadMayaCards();
  }

  Future<void> _loadMayaCards() async {
    try {
      final list = await MayaCardService.listCards();
      if (!mounted) return;
      setState(() => _mayaCards = list);
    } catch (_) {}
  }

  Future<void> _loadLinkedEwallets() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('linkedEwallets')
          .where('status', isEqualTo: 'ACTIVE')
          .get();

      if (mounted) {
        setState(() {
          _linkedEwallets = snap.docs.map((d) => {'id': d.id, ...d.data()}).toList();
        });
      }
    } catch (e) {
      if (mounted) setState(() {});
    }
  }

  /// Load all of the user's Maya-native linked wallets (separate from
  /// Xendit's linkedEwallets). Stored in `users/{uid}/mayaLinks`.
  Future<void> _loadMayaLinkedWallet() async {
    try {
      final links = await MayaLinkService.getAllLinks();
      if (!mounted) return;
      setState(() => _mayaLinks = links);
    } catch (_) {
      // Silent — section will show the "Link Maya Wallet" CTA instead.
    }
  }

  /// Start Maya-native wallet linking. Opens an in-app WebView on the
  /// returned redirectUrl; when the browser navigates to our deep-link
  /// scheme (xicaruser://maya-link-*) we close the sheet and poll the
  /// link status.
  Future<void> _startMayaNativeLinking() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() => _isLinking = true);
    String? linkId;
    String? redirectUrl;
    try {
      final created = await MayaLinkService.createLink();
      linkId = created['linkId'];
      redirectUrl = created['redirectUrl'];
    } catch (e) {
      if (mounted) {
        setState(() => _isLinking = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not start Maya linking: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
      return;
    }
    if (!mounted || linkId == null || redirectUrl == null) {
      setState(() => _isLinking = false);
      return;
    }

    // Open the Maya hosted link page in an in-app WebView and watch for
    // our deep-link redirects.
    bool handled = false;
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final url = request.url;
          if (url.startsWith('xicaruser://maya-link-')) {
            if (!handled) {
              handled = true;
              Navigator.of(context).pop(url);
            }
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..loadRequest(Uri.parse(redirectUrl));

    final resultUrl = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      enableDrag: false,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.95,
        minChildSize: 0.95,
        maxChildSize: 0.95,
        builder: (_, scroll) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    _roundPaymentIcon('assets/images/maya.png', size: 28),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Link Maya Wallet',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.black87),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.black54),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: const Color(0xFFF2F3F7)),
              Expanded(child: WebViewWidget(controller: controller)),
            ],
          ),
        ),
      ),
    );

    if (!mounted) return;
    setState(() => _isLinking = false);

    final isSuccess = resultUrl != null &&
        resultUrl.startsWith('xicaruser://maya-link-success');
    if (!isSuccess) {
      // Cancelled or failed — nothing to do.
      return;
    }

    // Show the same loading overlay used for online payments while we
    // confirm the link with Maya and persist to Firestore.
    _showLoadingOverlay(
      title: 'Linking Maya Wallet...',
      subtitle: 'Please wait a moment',
    );

    final result = await MayaLinkService.confirmAndPersist(linkId);
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (!mounted) return;
    final outcome = (result['status'] ?? '').toString();
    if (outcome == 'success') {
      await _loadMayaLinkedWallet();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Maya Wallet linked!'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    } else if (outcome == 'duplicate') {
      await _showDuplicateMayaDialog(
        (result['masked'] ?? '').toString(),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('We could not confirm the link. Please try again.'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  /// Soft pop-in modal shown when the user attempts to link a Maya
  /// wallet that's already connected to their XICAR account.
  Future<void> _showDuplicateMayaDialog(String masked) async {
    final label = masked.isNotEmpty ? masked : 'This Maya wallet';
    await showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Already linked',
      barrierColor: Colors.black.withOpacity(0.45),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, a1, a2) => const SizedBox.shrink(),
      transitionBuilder: (ctx, anim, _, __) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return Opacity(
          opacity: anim.value.clamp(0.0, 1.0),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.15),
                          blurRadius: 30,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3E0),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.link_rounded,
                            size: 32,
                            color: Color(0xFFFF9800),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Already linked',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$label is already connected to your XICAR account. You can select it from your linked e-wallets.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[700],
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF00C853),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: const Text(
                              'Got it',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Modern full-screen blurred loading overlay with Lottie animation.
  /// Matches the overlay used for online payment processing.
  void _showLoadingOverlay({required String title, String? subtitle}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.5),
      builder: (BuildContext loadingContext) {
        return BackdropFilter(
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
                const SizedBox(height: 20),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    decoration: TextDecoration.none,
                    letterSpacing: -0.3,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: Colors.white70,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _unlinkMayaNative({String? linkId}) async {
    final confirm = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 24),
            Container(
              width: 56, height: 56,
              decoration: BoxDecoration(color: Colors.red[50], shape: BoxShape.circle),
              child: Icon(Icons.link_off_rounded, color: Colors.red[400], size: 28),
            ),
            const SizedBox(height: 16),
            const Text(
              'Unlink Maya Wallet?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.black87),
            ),
            const SizedBox(height: 8),
            Text(
              'You can always link it again later.',
              style: TextStyle(fontSize: 13.5, color: Colors.grey[500]),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: Colors.grey[300]!),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text('Keep it', style: TextStyle(color: Colors.grey[600], fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red[500],
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Unlink', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: MediaQuery.of(ctx).viewPadding.bottom + 8),
          ],
        ),
      ),
    );
    if (confirm != true) return;

    _showLoadingOverlay(title: 'Unlinking wallet...', subtitle: 'Removing from your account');
    try {
      if (linkId != null && linkId.isNotEmpty) {
        await MayaLinkService.unlinkById(linkId);
      } else {
        await MayaLinkService.unlink();
      }
    } catch (e) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not unlink: $e'),
          backgroundColor: Colors.red[700],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
      return;
    }
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (!mounted) return;
    // If user had this method selected, reset to default.
    final selectedLinkId = _selectedMayaLinkId();
    if (_selected == 'maya_linked' ||
        (selectedLinkId != null &&
            (linkId == null || selectedLinkId == linkId))) {
      setState(() => _selected = 'cash');
    }
    await _loadMayaLinkedWallet();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Maya Wallet unlinked'),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _selectAndPop(String method) {
    setState(() => _selected = method);
    Navigator.pop(context, method);
  }

  String _maskPhone(String? phone) {
    if (phone == null || phone.isEmpty) return '';
    final clean = phone.replaceAll(RegExp(r'[\s\-]'), '');
    if (clean.length < 8) return clean;
    final prefix = clean.substring(0, 4);
    final suffix = clean.substring(clean.length - 4);
    final masked = '*' * (clean.length - 8);
    return '$prefix$masked$suffix';
  }

  /// Modern bottom sheet for phone input
  Future<void> _startLinking(String channelCode) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final isGcash = channelCode == 'PH_GCASH';
    final brandName = isGcash ? 'GCash' : 'Maya';
    final brandColor = isGcash ? const Color(0xFF007DFE) : const Color(0xFF00B0F0);

    final phoneController = TextEditingController();
    final phone = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
        child: Container(
          padding: EdgeInsets.only(
            left: 24, right: 24, top: 28,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 28,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40, height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Container(
                    width: 44, height: 44,
                    decoration: BoxDecoration(
                      color: brandColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Image.asset(
                        isGcash ? 'assets/images/gcash.png' : 'assets/images/maya.png',
                        width: 28, height: 28,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Link $brandName',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.black87),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Save for faster payments',
                        style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                'Mobile number',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey[700]),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                autofocus: true,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: 0.5),
                decoration: InputDecoration(
                  prefixIcon: Container(
                    width: 72,
                    alignment: Alignment.center,
                    child: Text(
                      '+63',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.grey[700]),
                    ),
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 72),
                  hintText: '9XX XXX XXXX',
                  hintStyle: TextStyle(color: Colors.grey[350], fontWeight: FontWeight.w400),
                  filled: true,
                  fillColor: const Color(0xFFF7F8FA),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.grey[200]!),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.grey[200]!),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: brandColor, width: 1.5),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Enter the number registered with your $brandName account',
                style: TextStyle(fontSize: 11.5, color: Colors.grey[400]),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: Colors.grey[300]!),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text('Cancel', style: TextStyle(color: Colors.grey[600], fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        onPressed: () {
                          final raw = phoneController.text.trim().replaceAll(RegExp(r'[\s\-]'), '');
                          if (raw.length >= 10) {
                            final formatted = raw.startsWith('0')
                                ? '+63${raw.substring(1)}'
                                : (raw.startsWith('63')
                                    ? '+$raw'
                                    : (raw.startsWith('+63') ? raw : '+63$raw'));
                            Navigator.pop(ctx, formatted);
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandColor,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text('Link $brandName', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (phone == null || phone.isEmpty) return;

    setState(() => _isLinking = true);

    try {
      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http.post(
        Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/ewallet-linking/link'),
        headers: {'Content-Type': 'application/json', 'x-api-key': apiKey},
        body: jsonEncode({
          'userId': user.uid,
          'channelCode': channelCode,
          'mobileNumber': phone,
        }),
      );

      final data = jsonDecode(response.body);


      if (response.statusCode == 200 && data['success'] == true) {
        final authorizeUrl = data['authorizeUrl'];

        if (authorizeUrl != null && authorizeUrl.toString().isNotEmpty) {
          try {
            final launched = await launchUrl(Uri.parse(authorizeUrl), mode: LaunchMode.externalApplication);
          } catch (launchError) {
          }
        } else {
        }

        if (!mounted) return;

        // Modern waiting dialog
        showDialog(
          context: context,
          barrierDismissible: false,
          barrierColor: Colors.black54,
          builder: (ctx) => Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 32),
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64, height: 64,
                    decoration: BoxDecoration(
                      color: brandColor.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: SizedBox(
                        width: 28, height: 28,
                        child: CircularProgressIndicator(
                          color: brandColor,
                          strokeWidth: 2.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Waiting for authorization',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.black87),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Complete the linking in your $brandName app, then tap the button below.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: Colors.grey[500], height: 1.4),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _loadLinkedEwallets();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: brandColor,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text("I've completed it", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _loadLinkedEwallets();
                    },
                    child: Text('Cancel', style: TextStyle(color: Colors.grey[500], fontWeight: FontWeight.w500)),
                  ),
                ],
              ),
            ),
          ),
        );
      } else if (response.statusCode == 409) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(data['message'] ?? 'Already linked'),
              backgroundColor: Colors.orange,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          );
        }
      } else {
        throw Exception(data['message'] ?? 'Linking failed');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to link: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLinking = false);
    }
  }

  /// Start card linking process — opens card form in an in-app WebView
  Future<void> _startCardLinking() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const _CardLinkingForm()),
    );

    // Reload linked payment methods after returning
    await _loadLinkedEwallets();

    if (result == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Card linked successfully!'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  /// Unlink e-wallet with modern bottom sheet confirmation
  Future<void> _unlinkEwallet(Map<String, dynamic> ewallet) async {
    final channelName = ewallet['channelName'] ?? 'e-wallet';
    final confirm = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 24),
            Container(
              width: 56, height: 56,
              decoration: BoxDecoration(
                color: Colors.red[50],
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.link_off_rounded, color: Colors.red[400], size: 28),
            ),
            const SizedBox(height: 16),
            Text(
              'Unlink $channelName?',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.black87),
            ),
            const SizedBox(height: 8),
            Text(
              'You can always link it again later.',
              style: TextStyle(fontSize: 13.5, color: Colors.grey[500]),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: Colors.grey[300]!),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text('Keep it', style: TextStyle(color: Colors.grey[600], fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red[500],
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Unlink', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: MediaQuery.of(ctx).viewPadding.bottom + 8),
          ],
        ),
      ),
    );

    if (confirm != true) return;

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final apiKey = await ApiConfig.getPaymentApiKey();
      await http.post(
        Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/ewallet-linking/unlink'),
        headers: {'Content-Type': 'application/json', 'x-api-key': apiKey},
        body: jsonEncode({
          'userId': user.uid,
          'paymentMethodId': ewallet['paymentMethodId'],
        }),
      );

      await _loadLinkedEwallets();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$channelName account unlinked'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to unlink: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    }
  }

  Map<String, dynamic>? _getLinkedEwallet(String channelCode) {
    try {
      return _linkedEwallets.firstWhere((e) => e['channelCode'] == channelCode);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).viewPadding.bottom;
    final linkedGcash = _getLinkedEwallet('PH_GCASH');
    final linkedMaya = _getLinkedEwallet('PH_PAYMAYA');

    return Scaffold(
      backgroundColor: const Color(0xFFF4F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFF2F3F7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.close_rounded, color: Colors.black87, size: 20),
          ),
          onPressed: () => Navigator.pop(context),
        ),
        centerTitle: true,
        title: const Text(
          'Payment',
          style: TextStyle(
            color: Colors.black87,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Colors.grey[100]),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFFFFF), Color(0xFFF4F5F9)],
            stops: [0.0, 0.22],
          ),
        ),
        child: _isLinking
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 40, height: 40,
                    child: CircularProgressIndicator(color: ThemeService.c600, strokeWidth: 3),
                  ),
                  const SizedBox(height: 16),
                  Text('Linking account...', style: TextStyle(color: Colors.grey[500], fontSize: 14)),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: EdgeInsets.only(bottom: bottomPadding + 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 20),

                  // ── XICAR Wallet ──
                  _buildWalletCard(),

                  const SizedBox(height: 28),

                  // ── E-Wallets Section (one-time via Xendit) ──
                  _buildSectionHeader('E-Wallets'),
                  const SizedBox(height: 8),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          _buildGroupedTile(
                            method: 'gcash',
                            icon: _roundPaymentIcon('assets/images/gcash.png'),
                            title: 'GCash',
                            subtitle: 'One-time payment',
                            isFirst: true,
                            isLast: false,
                          ),

                          Container(height: 1, color: const Color(0xFFF2F3F7), margin: const EdgeInsets.only(left: 62)),

                          _buildGroupedTile(
                            method: 'maya',
                            icon: _roundPaymentIcon('assets/images/maya.png'),
                            title: 'Maya',
                            subtitle: 'One-time payment',
                            isFirst: false,
                            isLast: false,
                          ),

                          Container(height: 1, color: const Color(0xFFF2F3F7), margin: const EdgeInsets.only(left: 62)),

                          _buildGroupedTile(
                            method: 'qrph',
                            icon: _roundPaymentIcon('assets/images/qrph.png'),
                            title: 'QRPH',
                            subtitle: 'Pay with any QRPh-capable bank app',
                            isFirst: false,
                            isLast: true,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 28),

                  // ── Card Section (one-time via Xendit) ──
                  _buildSectionHeader('Card'),
                  const SizedBox(height: 8),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          _buildGroupedTile(
                            method: 'card',
                            icon: _roundPaymentIcon('assets/images/card_icon.png'),
                            title: 'Credit / Debit Card',
                            subtitle: 'One-time payment',
                            isFirst: true,
                            isLast: true,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 28),

                  // ── Cash Section ──
                  _buildSectionHeader('Other'),
                  const SizedBox(height: 8),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: _buildGroupedTile(
                        method: 'cash',
                        icon: Container(
                          width: 36, height: 36,
                          decoration: BoxDecoration(
                            color: Colors.green[50],
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Center(
                            child: Image.asset('assets/images/cash-removebg-preview.png', width: 22, height: 22, fit: BoxFit.contain),
                          ),
                        ),
                        title: 'Cash',
                        subtitle: 'Pay in cash to your driver',
                        isFirst: true,
                        isLast: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }

  // ── Wallet card with gradient accent ──
  Widget _buildWalletCard() {
    final isSelected = _selected == 'wallet';
    final hasEnough = widget.walletBalance >= widget.fare;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GestureDetector(
        onTap: () => _selectAndPop('wallet'),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xFF0F172A),
                ThemeService.c700,
                ThemeService.c500,
              ],
              stops: const [0.0, 0.6, 1.0],
            ),
            border: isSelected
                ? Border.all(color: Colors.white.withOpacity(0.6), width: 2)
                : null,
            boxShadow: [
              BoxShadow(
                color: ThemeService.c600.withOpacity(isSelected ? 0.45 : 0.28),
                blurRadius: isSelected ? 26 : 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Stack(
            children: [
              // Subtle radial "shine" in the top-right corner.
              Positioned(
                right: -40, top: -40,
                child: Container(
                  width: 160, height: 160,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Colors.white.withOpacity(0.18),
                        Colors.white.withOpacity(0.0),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: -30, bottom: -30,
                child: Container(
                  width: 120, height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Colors.white.withOpacity(0.08),
                        Colors.white.withOpacity(0.0),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42, height: 42,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: Colors.white.withOpacity(0.25), width: 1),
                          ),
                          child: const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'XICAR Wallet',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white70,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                        if (isSelected)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.check_circle_rounded, size: 13, color: ThemeService.c700),
                                const SizedBox(width: 4),
                                Text(
                                  'Selected',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: ThemeService.c700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '₱${widget.walletBalance.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.5,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            'PHP',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withOpacity(0.6),
                              letterSpacing: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          hasEnough ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                          size: 13,
                          color: hasEnough ? Colors.greenAccent[200] : Colors.redAccent[100],
                        ),
                        const SizedBox(width: 5),
                        Text(
                          hasEnough
                              ? 'Enough to cover this ride'
                              : 'Insufficient for this ride',
                          style: TextStyle(
                            fontSize: 12,
                            color: hasEnough ? Colors.greenAccent[100] : Colors.redAccent[100],
                            fontWeight: FontWeight.w500,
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
      ),
    );
  }

  // ── E-wallet tile with link text on the right ──
  Widget _buildEwalletTileWithLink({
    required String method,
    required String channelCode,
    required String assetPath,
    required String title,
    required String linkLabel,
    required bool isFirst,
    required bool isLast,
  }) {
    final isSelected = _selected == method;

    return InkWell(
      onTap: () => _selectAndPop(method),
      borderRadius: BorderRadius.vertical(
        top: isFirst ? const Radius.circular(16) : Radius.zero,
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected ? ThemeService.c50.withOpacity(0.5) : Colors.transparent,
          borderRadius: BorderRadius.vertical(
            top: isFirst ? const Radius.circular(16) : Radius.zero,
            bottom: isLast ? const Radius.circular(16) : Radius.zero,
          ),
        ),
        child: Row(
          children: [
            Image.asset(assetPath, width: 34, height: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.black87)),
                  const SizedBox(height: 2),
                  Text('One-time payment', style: TextStyle(fontSize: 12, color: Colors.grey[450])),
                ],
              ),
            ),
            GestureDetector(
              onTap: () => _startLinking(channelCode),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: ThemeService.c50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_link_rounded, size: 14, color: ThemeService.c600),
                    const SizedBox(width: 4),
                    Text(
                      linkLabel,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ThemeService.c600),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            _buildCheckmark(isSelected),
          ],
        ),
      ),
    );
  }

  // ── Maya-native linked wallet section ──
  //
  // Payment-method string format for a selected linked Maya wallet:
  //   `maya_linked_<linkId>` (no collision with Xendit `linked_<id>`).

  /// Returns the linkId of the currently-selected linked Maya wallet,
  /// or null if the selection is something else.
  String? _selectedMayaLinkId() {
    if (_selected.startsWith('maya_linked_')) {
      return _selected.substring('maya_linked_'.length);
    }
    return null;
  }

  /// Build the full "Linked E-Wallets" list: one tile per linked Maya
  /// wallet, plus a trailing "Link another Maya wallet" CTA.
  List<Widget> _buildMayaLinkedTiles() {
    final tiles = <Widget>[];
    final hasLinks = _mayaLinks.isNotEmpty;

    for (int i = 0; i < _mayaLinks.length; i++) {
      if (i > 0) {
        tiles.add(Container(
          height: 1,
          color: const Color(0xFFF2F3F7),
          margin: const EdgeInsets.only(left: 62),
        ));
      }
      tiles.add(_buildSingleMayaLinkTile(
        _mayaLinks[i],
        isFirst: i == 0,
        isLast: false,
      ));
    }

    // "Link another" CTA row.
    if (hasLinks) {
      tiles.add(Container(
        height: 1,
        color: const Color(0xFFF2F3F7),
        margin: const EdgeInsets.only(left: 62),
      ));
    }
    tiles.add(_buildLinkMayaCta(
      isFirst: !hasLinks,
      isLast: true,
      label: hasLinks ? 'Link another Maya Wallet' : 'Link Maya Wallet',
    ));

    return tiles;
  }

  /// Build the "Card" section powered by Maya Vault. Lists each vaulted
  /// card as a selectable tile and adds an "Add Card" row at the end.
  List<Widget> _buildMayaCardTiles() {
    final tiles = <Widget>[];
    final has = _mayaCards.isNotEmpty;

    for (int i = 0; i < _mayaCards.length; i++) {
      if (i > 0) {
        tiles.add(Container(
          height: 1,
          color: const Color(0xFFF2F3F7),
          margin: const EdgeInsets.only(left: 62),
        ));
      }
      tiles.add(_buildSingleMayaCardTile(
        _mayaCards[i],
        isFirst: i == 0,
        isLast: false,
      ));
    }

    if (has) {
      tiles.add(Container(
        height: 1,
        color: const Color(0xFFF2F3F7),
        margin: const EdgeInsets.only(left: 62),
      ));
    }
    tiles.add(_buildAddCardCta(
      isFirst: !has,
      isLast: true,
      label: has ? 'Add another Card' : 'Add a Card',
    ));

    return tiles;
  }

  Widget _buildSingleMayaCardTile(
    Map<String, dynamic> card, {
    required bool isFirst,
    required bool isLast,
  }) {
    final cardTokenId = (card['cardTokenId'] ?? '').toString();
    if (cardTokenId.isEmpty) return const SizedBox.shrink();
    final method = 'maya_card_$cardTokenId';
    final isSelected = _selected == method;
    final rawScheme = (card['scheme'] ?? 'CARD').toString();
    final scheme = rawScheme.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    String last4 = (card['last4'] ?? '').toString();
    final maskedPan = (card['maskedPan'] ?? '').toString();
    // Fallback: extract last 4 from a masked PAN if scheme didn't persist it.
    if (last4.isEmpty && maskedPan.isNotEmpty) {
      final digits = maskedPan.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length >= 4) last4 = digits.substring(digits.length - 4);
    }

    // Brand colour + short label for the left-side badge.
    late Color brandBg;
    late String brandLabel;
    late Color brandFg;
    switch (scheme) {
      case 'VISA':
        brandBg = const Color(0xFF1A1F71);
        brandFg = Colors.white;
        brandLabel = 'VISA';
        break;
      case 'MASTERCARD':
      case 'MC':
        brandBg = const Color(0xFF111111);
        brandFg = Colors.white;
        brandLabel = 'MC';
        break;
      case 'AMEX':
      case 'AMERICANEXPRESS':
        brandBg = const Color(0xFF006FCF);
        brandFg = Colors.white;
        brandLabel = 'AMEX';
        break;
      case 'JCB':
        brandBg = const Color(0xFF0E4C96);
        brandFg = Colors.white;
        brandLabel = 'JCB';
        break;
      case 'DISCOVER':
        brandBg = const Color(0xFFFF6000);
        brandFg = Colors.white;
        brandLabel = 'DISC';
        break;
      case 'UNIONPAY':
        brandBg = const Color(0xFFE21836);
        brandFg = Colors.white;
        brandLabel = 'UP';
        break;
      default:
        brandBg = Colors.grey[800]!;
        brandFg = Colors.white;
        brandLabel = 'CARD';
    }

    final primaryLine = last4.isNotEmpty ? '•••• $last4' : 'Saved Card';
    // Pretty-print the scheme for the subtitle (e.g. "Mastercard").
    final schemeDisplay = rawScheme.toLowerCase() == 'master-card'
        ? 'Mastercard'
        : (rawScheme.isEmpty
            ? 'Card'
            : rawScheme[0].toUpperCase() + rawScheme.substring(1).toLowerCase());

    return InkWell(
      onTap: () => _selectAndPop(method),
      onLongPress: () => _unlinkMayaCard(card),
      borderRadius: BorderRadius.vertical(
        top: isFirst ? const Radius.circular(16) : Radius.zero,
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? ThemeService.c50.withOpacity(0.5) : Colors.transparent,
          borderRadius: BorderRadius.vertical(
            top: isFirst ? const Radius.circular(16) : Radius.zero,
            bottom: isLast ? const Radius.circular(16) : Radius.zero,
          ),
        ),
        child: Row(
          children: [
            // Mini card-art badge with brand label + chip accent.
            Container(
              width: 52,
              height: 36,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [brandBg, brandBg.withOpacity(0.78)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: brandBg.withOpacity(0.25),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  // Chip
                  Positioned(
                    left: 5,
                    top: 5,
                    child: Container(
                      width: 10,
                      height: 7,
                      decoration: BoxDecoration(
                        color: Colors.amber[300],
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                  ),
                  // Brand label
                  Positioned(
                    right: 5,
                    bottom: 3,
                    child: Text(
                      brandLabel,
                      style: TextStyle(
                        color: brandFg,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        primaryLine,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.black87,
                          letterSpacing: 1.2,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.green[50],
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.shield_rounded, size: 9, color: Colors.green[700]),
                            const SizedBox(width: 3),
                            Text('Vaulted',
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.green[700])),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$schemeDisplay · Secured by Maya',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey[500]),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove card',
              icon: Icon(Icons.delete_outline_rounded, color: Colors.grey[500], size: 20),
              onPressed: () => _unlinkMayaCard(card),
              splashRadius: 20,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            ),
            const SizedBox(width: 4),
            _buildCheckmark(isSelected),
          ],
        ),
      ),
    );
  }

  Widget _buildAddCardCta({
    required bool isFirst,
    required bool isLast,
    required String label,
  }) {
    return InkWell(
      onTap: _isLinking ? null : _startMayaCardLinking,
      borderRadius: BorderRadius.vertical(
        top: isFirst ? const Radius.circular(16) : Radius.zero,
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: ThemeService.c50,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.add_rounded, size: 22, color: ThemeService.c600),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: ThemeService.c700,
                ),
              ),
            ),
            if (_isLinking)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(ThemeService.c600),
                ),
              )
            else
              Icon(Icons.chevron_right_rounded, color: Colors.grey[400]),
          ],
        ),
      ),
    );
  }

  /// Run a ₱1 verification charge through 3DS so the card is actually
  /// authenticated by the issuer. On success the charge is voided
  /// (auto-refunded). On failure the just-linked card is removed and
  /// the user is asked to try again with a different card.
  Future<void> _autoVerifyMayaCard({
    required String userId,
    required String customerId,
    required String cardTokenId,
    required String last4,
  }) async {
    const verifyAmount = 1.0;
    Map<String, dynamic>? chargeResp;
    try {
      chargeResp = await MayaCardService.verifyCharge(
        userId: userId,
        customerId: customerId,
        cardTokenId: cardTokenId,
        amount: verifyAmount,
      );
    } catch (e) {
      print('🧾 [verify] verifyCharge threw: $e');
      await _handleVerifyFailure(
        userId: userId,
        customerId: customerId,
        cardTokenId: cardTokenId,
        reason: 'Could not start card verification. $e',
      );
      return;
    }

    final paymentId = (chargeResp['paymentId'] ?? '').toString();
    final initialStatus = (chargeResp['status'] ?? '').toString().toUpperCase();
    final data = (chargeResp['data'] as Map?) ?? const {};
    final verificationUrl = (data['verificationUrl'] ??
            data['redirectUrl'] ??
            data['nextActionUrl'] ??
            '')
        .toString();
    print('🧾 [verify] paymentId=$paymentId status=$initialStatus verificationUrl=${verificationUrl.isNotEmpty ? "present" : "none"}');

    const successStates = {'PAYMENT_SUCCESS', 'CAPTURED', 'AUTHORIZED', 'SUCCEEDED'};
    const threeDsStates = {'FOR_AUTHENTICATION', 'PENDING_TOKEN_PAYMENT', 'AUTHENTICATING', 'PENDING'};

    bool verified = successStates.contains(initialStatus);
    String? failureReason;
    String? failureCode;

    if (!verified && threeDsStates.contains(initialStatus) && verificationUrl.isNotEmpty) {
      final outcome = await _runVerify3DS(
        verificationUrl: verificationUrl,
        paymentId: paymentId,
        last4: last4,
      );
      if (outcome == 'success') {
        verified = true;
      } else {
        // Poll Maya to get the real failure reason (AUTH_FAILED /
        // PAYMENT_FAILED / cancelled) — the redirect URL alone doesn't
        // tell us why.
        try {
          final poll = await MayaCardService.pollPayment(paymentId);
          final pollStatus = (poll['status'] ?? '').toString().toUpperCase();
          final pd = (poll['data'] as Map?) ?? const {};
          failureCode = (pd['errorCode'] ?? '').toString();
          final errMsg = (pd['errorMessage'] ?? '').toString();
          print('🧾 [verify] post-3DS poll status=$pollStatus errorCode=$failureCode errorMessage=$errMsg');
          if (pollStatus == 'AUTH_FAILED' || failureCode == 'PY0100') {
            failureReason =
                "We couldn't verify this card. The OTP was incorrect or your bank rejected the 3-D Secure check.";
          } else if (pollStatus == 'PAYMENT_FAILED' ||
              pollStatus == 'PAYMENT_EXPIRED' ||
              pollStatus == 'PAYMENT_CANCELLED') {
            failureReason = errMsg.isNotEmpty
                ? errMsg
                : 'Your bank declined the verification charge.';
          } else if (outcome == 'cancel') {
            failureReason = 'You cancelled the verification.';
          } else {
            failureReason = errMsg.isNotEmpty
                ? errMsg
                : 'Card verification failed.';
          }
        } catch (_) {
          failureReason = outcome == 'cancel'
              ? 'You cancelled the verification.'
              : 'Card verification failed.';
        }
      }
    } else if (!verified) {
      failureReason = 'Unexpected verification status: $initialStatus';
    }

    if (verified && paymentId.isNotEmpty) {
      // Fire-and-forget void. The /void endpoint sanitizes the reason
      // to ASCII (Maya chokes on em-dashes with PY0044).
      // ignore: unawaited_futures
      MayaCardService.voidPayment(paymentId: paymentId).then((v) {
        print('🧾 [verify] void ok: ${v['status']} method=${v['method']}');
      }).catchError((e) {
        print('⚠️ [verify] void failed: $e');
      });
    }

    if (!mounted) return;
    if (verified) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: const [
              Icon(Icons.verified_rounded, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text('Card verified! The ₱1 charge has been refunded.'),
              ),
            ],
          ),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    } else {
      await _handleVerifyFailure(
        userId: userId,
        customerId: customerId,
        cardTokenId: cardTokenId,
        reason: failureReason ?? 'Card verification failed.',
        errorCode: failureCode,
      );
    }
  }

  Future<void> _handleVerifyFailure({
    required String userId,
    required String customerId,
    required String cardTokenId,
    required String reason,
    String? errorCode,
  }) async {
    // Remove the just-linked but un-verified card so the user is not
    // left with a card that might fail at checkout. Tolerates Maya
    // returning 404 (token auto-invalidated after AUTH_FAILED).
    try {
      await MayaCardService.unlinkCard(
        userId: userId,
        customerId: customerId,
        cardTokenId: cardTokenId,
      );
    } catch (_) {}
    if (!mounted) return;
    await _loadMayaCards();

    // Show a clear dialog explaining what happened and offering to
    // retry. A snackbar is too easy to miss and made users think the
    // feature was broken.
    final tryAgain = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
        contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        title: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.red[50],
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.error_outline_rounded, color: Colors.red[600], size: 24),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Card not verified',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              reason,
              style: const TextStyle(fontSize: 14, height: 1.45, color: Colors.black87),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: Colors.grey[600]),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      errorCode == 'PY0100'
                          ? 'Double-check the OTP from your bank, or try a different card.'
                          : 'No charge has been made. Please try again or use a different card.',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey[700], height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Close', style: TextStyle(color: Colors.grey[600], fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: ThemeService.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Try again', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (tryAgain == true && mounted) {
      // ignore: unawaited_futures
      _startMayaCardLinking();
    }
  }

  /// Show the 3DS WebView for the verification charge. Returns
  /// `'success'`, `'failure'`, or `'cancel'`.
  Future<String> _runVerify3DS({
    required String verificationUrl,
    required String paymentId,
    required String last4,
  }) async {
    const successHost = 'apixicar.xicar.net';
    bool matches(String url, String leaf) =>
        url.contains(successHost) && url.contains('/maya/card/$leaf');

    String? outcome;
    bool sheetClosed = false;

    // Capture the navigator up-front so the navigation delegate can close the
    // sheet without depending on the (rebuilt) builder context.
    final navigator = Navigator.of(context);
    void closeSheet(String result) {
      if (sheetClosed) return;
      sheetClosed = true;
      outcome = result;
      if (navigator.canPop()) navigator.pop();
    }

    // 🔑 Build the controller, attach the delegate, and load the 3DS page
    // EXACTLY ONCE — outside the sheet's builder. Previously these lived inside
    // the builder, so every rebuild (e.g. when the OTP keyboard opened) called
    // loadRequest() again and reloaded the page, wiping the OTP field. That was
    // the "keeps refreshing" bug.
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          if (matches(req.url, 'success')) {
            closeSheet('success');
            return NavigationDecision.prevent;
          }
          if (matches(req.url, 'failure')) {
            closeSheet('failure');
            return NavigationDecision.prevent;
          }
          if (matches(req.url, 'cancel')) {
            closeSheet('cancel');
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onUrlChange: (c) {
          final u = c.url ?? '';
          if (matches(u, 'success')) closeSheet('success');
          else if (matches(u, 'failure')) closeSheet('failure');
          else if (matches(u, 'cancel')) closeSheet('cancel');
        },
        onPageFinished: (u) {
          if (matches(u, 'success')) closeSheet('success');
          else if (matches(u, 'failure')) closeSheet('failure');
          else if (matches(u, 'cancel')) closeSheet('cancel');
        },
      ))
      ..loadRequest(Uri.parse(verificationUrl));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.95,
          minChildSize: 0.6,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, scrollCtl) => Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: ThemeService.c50,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.lock_rounded, color: ThemeService.primary, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Verify Card',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                            Text(
                              last4.isNotEmpty
                                  ? '₱1 charge on •••• $last4 — auto-refunded'
                                  : '₱1 verification — auto-refunded',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () async {
                          // Poll first — the issuer may have redirected
                          // back with PAYMENT_SUCCESS before the
                          // NavigationDelegate caught it.
                          try {
                            final poll = await MayaCardService.pollPayment(paymentId);
                            final st = (poll['status'] ?? '').toString().toUpperCase();
                            if (poll['isPaid'] == true ||
                                st == 'PAYMENT_SUCCESS' ||
                                st == 'CAPTURED' ||
                                st == 'AUTHORIZED') {
                              closeSheet('success');
                              return;
                            }
                          } catch (_) {}
                          closeSheet('cancel');
                        },
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(child: WebViewWidget(controller: controller)),
              ],
            ),
          ),
        );
      },
    );

    // If the WebView closed before we caught a redirect (e.g. user
    // pulled the sheet down on Android), poll once more for safety.
    if (outcome == null) {
      try {
        final poll = await MayaCardService.pollPayment(paymentId);
        final st = (poll['status'] ?? '').toString().toUpperCase();
        if (poll['isPaid'] == true ||
            st == 'PAYMENT_SUCCESS' ||
            st == 'CAPTURED' ||
            st == 'AUTHORIZED') {
          return 'success';
        }
      } catch (_) {}
    }
    return outcome ?? 'cancel';
  }

  Future<void> _unlinkMayaCard(Map<String, dynamic> card) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final cardTokenId = (card['cardTokenId'] ?? '').toString();
    final customerId = (card['customerId'] ?? '').toString();
    if (cardTokenId.isEmpty || customerId.isEmpty) return;

    final scheme = (card['scheme'] ?? 'Card').toString();
    final last4 = (card['last4'] ?? '').toString();
    final label = last4.isNotEmpty ? '$scheme •••• $last4' : scheme;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Remove Card?'),
        content: Text('Remove $label from your account?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    _showLoadingOverlay(title: 'Removing card...', subtitle: 'Unlinking from Maya Vault');
    try {
      await MayaCardService.unlinkCard(
        userId: user.uid,
        customerId: customerId,
        cardTokenId: cardTokenId,
      );
    } catch (e) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not remove card: $e'),
          backgroundColor: Colors.red[700],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
      return;
    }
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (!mounted) return;
    final method = 'maya_card_$cardTokenId';
    if (_selected == method) setState(() => _selected = 'cash');
    await _loadMayaCards();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Card removed'),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _startMayaCardLinking() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final entry = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _MayaCardEntrySheet(),
    );
    if (entry == null) return;

    setState(() => _isLinking = true);
    _showLoadingOverlay(title: 'Linking card...', subtitle: 'Please wait a moment');

    try {
      // Ensure we have a Maya customer.
      String? customerId;
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      customerId = (userDoc.data()?['mayaCustomerId'] as String?);
      if (customerId == null || customerId.isEmpty) {
        final data = userDoc.data() ?? {};
        final email = (data['email'] ??
                data['emailAddress'] ??
                data['userEmail'] ??
                user.email ??
                '')
            .toString()
            .trim();
        customerId = await MayaCardService.ensureCustomer(
          userId: user.uid,
          firstName: (data['firstName'] ?? data['fullName'] ?? data['name'])?.toString(),
          lastName: data['lastName']?.toString(),
          email: email.isNotEmpty ? email : null,
          phone: (data['phoneNumber'] ?? data['phone'] ?? user.phoneNumber)?.toString(),
        );
      }
      if (customerId == null || customerId.isEmpty) {
        throw Exception('Could not create Maya customer profile.');
      }

      final result = await MayaCardService.linkCard(
        userId: user.uid,
        customerId: customerId,
        cardNumber: entry['number']!,
        expMonth: entry['expMonth']!,
        expYear: entry['expYear']!,
        cvc: entry['cvc']!,
      );

      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (!mounted) return;

      final status = (result['status'] ?? '').toString();
      if (status == 'success') {
        await _loadMayaCards();
        // Immediately run a ₱1 verification charge through 3DS so the
        // card is actually authenticated. This catches cards that
        // tokenize fine but later fail at checkout, and it lines up
        // with how Grab / Angkas / GCash verify new cards.
        final cardTokenId = (result['cardTokenId'] ?? '').toString();
        if (cardTokenId.isNotEmpty) {
          await _autoVerifyMayaCard(
            userId: user.uid,
            customerId: customerId,
            cardTokenId: cardTokenId,
            last4: (result['last4'] ?? '').toString(),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Card linked!'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          );
        }
      } else if (status == 'duplicate') {
        await _showDuplicateMayaDialog(
          (result['masked'] ?? 'This card').toString(),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result['message']?.toString() ?? 'Could not link card.'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } catch (e) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLinking = false);
    }
  }

  /// Tile for a single linked Maya wallet.
  Widget _buildSingleMayaLinkTile(
    Map<String, dynamic> link, {
    required bool isFirst,
    required bool isLast,
  }) {
    final linkId = (link['linkId'] ?? '').toString();
    if (linkId.isEmpty) return const SizedBox.shrink();
    final method = 'maya_linked_$linkId';
    final isSelected = _selected == method;
    final masked = (link['maskedAccount'] ?? '').toString();

    return InkWell(
      onTap: () => _selectAndPop(method),
      onLongPress: () => _unlinkMayaNative(linkId: linkId),
      borderRadius: BorderRadius.vertical(
        top: isFirst ? const Radius.circular(16) : Radius.zero,
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected ? ThemeService.c50.withOpacity(0.5) : Colors.transparent,
          borderRadius: BorderRadius.vertical(
            top: isFirst ? const Radius.circular(16) : Radius.zero,
            bottom: isLast ? const Radius.circular(16) : Radius.zero,
          ),
        ),
        child: Row(
          children: [
            _roundPaymentIcon('assets/images/maya.png'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('Maya Wallet', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.black87)),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.green[50],
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bolt_rounded, size: 10, color: Colors.green[700]),
                            const SizedBox(width: 3),
                            Text('One-tap', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.green[700])),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      masked.isNotEmpty ? masked : 'Linked · tap to pay',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey[450], letterSpacing: 0.3),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Unlink wallet',
              icon: Icon(Icons.delete_outline_rounded, color: Colors.grey[500], size: 20),
              onPressed: () => _unlinkMayaNative(linkId: linkId),
              splashRadius: 20,
            ),
            _buildCheckmark(isSelected),
          ],
        ),
      ),
    );
  }

  /// "Link another Maya wallet" CTA row at the bottom of the section.
  Widget _buildLinkMayaCta({
    required bool isFirst,
    required bool isLast,
    required String label,
  }) {
    return InkWell(
      onTap: _isLinking ? null : _startMayaNativeLinking,
      borderRadius: BorderRadius.vertical(
        top: isFirst ? const Radius.circular(16) : Radius.zero,
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _roundPaymentIcon('assets/images/maya.png'),
                Positioned(
                  right: -4, bottom: -4,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Container(
                      width: 14, height: 14,
                      decoration: const BoxDecoration(
                        color: Color(0xFF00B0F0),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 10),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.black87),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'One-tap payments for future rides',
                      style: TextStyle(fontSize: 12, color: Colors.grey[450]),
                    ),
                  ),
                ],
              ),
            ),
            _isLinking
                ? SizedBox(
                    width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.grey[400]),
                  )
                : Icon(Icons.chevron_right_rounded, color: Colors.grey[400]),
          ],
        ),
      ),
    );
  }

  // ── Linked e-wallet tile ──
  Widget _buildLinkedEwalletTile(Map<String, dynamic> ewallet, {required bool isFirst, required bool isLast}) {
    final channelCode = ewallet['channelCode'] ?? '';
    final method = 'linked_${ewallet['paymentMethodId']}';
    final isSelected = _selected == method;
    final channelName = ewallet['channelName'] ?? 'E-Wallet';
    final maskedPhone = _maskPhone(ewallet['mobileNumber']);
    final isGcash = channelCode == 'PH_GCASH';

    return InkWell(
      onTap: () => _selectAndPop(method),
      onLongPress: () => _unlinkEwallet(ewallet),
      borderRadius: BorderRadius.vertical(
        top: isFirst ? const Radius.circular(16) : Radius.zero,
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected ? ThemeService.c50.withOpacity(0.5) : Colors.transparent,
          borderRadius: BorderRadius.vertical(
            top: isFirst ? const Radius.circular(16) : Radius.zero,
            bottom: isLast ? const Radius.circular(16) : Radius.zero,
          ),
        ),
        child: Row(
          children: [
            Image.asset(
              isGcash ? 'assets/images/gcash.png' : 'assets/images/maya.png',
              width: 34, height: 34,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(channelName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.black87)),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.green[50],
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle, size: 10, color: Colors.green[600]),
                            const SizedBox(width: 3),
                            Text('Linked', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.green[700])),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (maskedPhone.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(maskedPhone, style: TextStyle(fontSize: 12.5, color: Colors.grey[450], letterSpacing: 0.3)),
                    ),
                ],
              ),
            ),
            _buildCheckmark(isSelected),
          ],
        ),
      ),
    );
  }

  // ── Round payment-brand icon (white circle background + clipped logo) ──
  Widget _roundPaymentIcon(String assetPath, {double size = 34}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipOval(
        child: Padding(
          padding: EdgeInsets.all(size * 0.12),
          child: Image.asset(assetPath, fit: BoxFit.contain),
        ),
      ),
    );
  }

  // ── Grouped tile (for card/cash sections) ──
  Widget _buildGroupedTile({
    required String method,
    required Widget icon,
    required String title,
    String? subtitle,
    required bool isFirst,
    required bool isLast,
    bool enabled = true,
    String? disabledBadge,
  }) {
    final isSelected = enabled && _selected == method;

    return InkWell(
      onTap: enabled ? () => _selectAndPop(method) : null,
      borderRadius: BorderRadius.vertical(
        top: isFirst ? const Radius.circular(16) : Radius.zero,
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected ? ThemeService.c50.withOpacity(0.5) : Colors.transparent,
          borderRadius: BorderRadius.vertical(
            top: isFirst ? const Radius.circular(16) : Radius.zero,
            bottom: isLast ? const Radius.circular(16) : Radius.zero,
          ),
        ),
        child: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: Row(
            children: [
              icon,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.black87)),
                        if (disabledBadge != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.grey[200],
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              disabledBadge,
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.grey[700]),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle, style: TextStyle(fontSize: 12, color: Colors.grey[450])),
                      ),
                  ],
                ),
              ),
              if (enabled) _buildCheckmark(isSelected),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String label) {
    IconData? icon;
    switch (label) {
      case 'Linked E-Wallets':
        icon = Icons.bolt_rounded;
        break;
      case 'E-Wallets':
        icon = Icons.account_balance_wallet_outlined;
        break;
      case 'Card':
        icon = Icons.credit_card_rounded;
        break;
      case 'Other':
        icon = Icons.payments_outlined;
        break;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 16, 0),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: Colors.grey[500]),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Colors.grey[700],
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  // ── Modern checkmark instead of radio ──
  Widget _buildCheckmark(bool selected) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 24, height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? ThemeService.c600 : Colors.transparent,
        border: Border.all(
          color: selected ? ThemeService.c600 : Colors.grey[300]!,
          width: 2,
        ),
      ),
      child: selected
          ? const Center(child: Icon(Icons.check_rounded, size: 16, color: Colors.white))
          : null,
    );
  }

  Color _getCardTypeColor(String cardType) {
    switch (cardType.toLowerCase()) {
      case 'visa': return ThemeService.primary;
      case 'mastercard': return Colors.red;
      case 'amex': return Colors.green;
      case 'jcb': return Colors.purple;
      default: return Colors.grey;
    }
  }
}

/// Card number formatter: adds spaces every 4 digits
class _CardNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 16) return oldValue;
    final buffer = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(digits[i]);
    }
    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Expiry date formatter: auto-inserts /
class _ExpiryDateFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 4) return oldValue;
    final buffer = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i == 2) buffer.write('/');
      buffer.write(digits[i]);
    }
    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Native card linking form — calls Xendit tokenization API directly
class _CardLinkingForm extends StatefulWidget {
  const _CardLinkingForm();

  @override
  State<_CardLinkingForm> createState() => _CardLinkingFormState();
}

class _CardLinkingFormState extends State<_CardLinkingForm> {
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _cardNumberController = TextEditingController();
  final _expiryController = TextEditingController();
  final _cvvController = TextEditingController();
  final _firstNameFocus = FocusNode();
  final _lastNameFocus = FocusNode();
  final _cardFocus = FocusNode();
  final _expiryFocus = FocusNode();
  final _cvvFocus = FocusNode();

  bool _isLoading = false;
  String? _errorMsg;
  String _detectedBrand = '';

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _cardNumberController.dispose();
    _expiryController.dispose();
    _cvvController.dispose();
    _firstNameFocus.dispose();
    _lastNameFocus.dispose();
    _cardFocus.dispose();
    _expiryFocus.dispose();
    _cvvFocus.dispose();
    super.dispose();
  }

  String _detectBrand(String number) {
    final n = number.replaceAll(' ', '');
    if (n.startsWith('4')) return 'VISA';
    if (RegExp(r'^5[1-5]').hasMatch(n) || RegExp(r'^2[2-7]').hasMatch(n)) return 'Mastercard';
    if (RegExp(r'^3[47]').hasMatch(n)) return 'AMEX';
    if (n.startsWith('35')) return 'JCB';
    return '';
  }

  Color _brandColor(String brand) {
    switch (brand) {
      case 'VISA': return const Color(0xFF1A1F71);
      case 'Mastercard': return const Color(0xFFEB001B);
      case 'AMEX': return const Color(0xFF006FCF);
      case 'JCB': return const Color(0xFF0E4C96);
      default: return Colors.grey;
    }
  }

  Future<void> _submit() async {
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final cardNum = _cardNumberController.text.replaceAll(' ', '');
    final expiry = _expiryController.text.split('/');
    final cvv = _cvvController.text;

    if (firstName.isEmpty) {
      setState(() => _errorMsg = 'Please enter cardholder first name');
      return;
    }
    if (lastName.isEmpty) {
      setState(() => _errorMsg = 'Please enter cardholder last name');
      return;
    }
    if (cardNum.length < 13) {
      setState(() => _errorMsg = 'Please enter a valid card number');
      return;
    }
    if (expiry.length != 2 || expiry[0].isEmpty || expiry[1].isEmpty) {
      setState(() => _errorMsg = 'Please enter expiry date (MM/YY)');
      return;
    }
    if (cvv.length < 3) {
      setState(() => _errorMsg = 'Please enter CVV');
      return;
    }

    setState(() { _isLoading = true; _errorMsg = null; });

    try {
      final month = expiry[0];
      final year = '20${expiry[1]}';

      debugPrint('🔐 Tokenizing card... ${cardNum.substring(0, 6)}*** exp:$month/$year');

      // Call our backend to tokenize and save card via Xendit v3 API
      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http.post(
        Uri.parse('${ApiConfig.XICAR_PAYMENT_URL}/api/ewallet-linking/tokenize-and-save-card'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'userId': FirebaseAuth.instance.currentUser!.uid,
          'cardNumber': cardNum,
          'expMonth': month,
          'expYear': year,
          'cvn': cvv,
          'firstName': firstName,
          'lastName': lastName,
        }),
      );

      final data = jsonDecode(response.body);
      debugPrint('🎫 Response [${response.statusCode}]: ${response.body}');

      if (response.statusCode != 200) {
        throw Exception(data['message'] ?? 'Card linking failed');
      }

      if (data['success'] == true) {
        // Handle 3DS if required
        if (data['authorizeUrl'] != null) {
          debugPrint('🔒 3DS required: ${data['authorizeUrl']}');
          await launchUrl(Uri.parse(data['authorizeUrl']), mode: LaunchMode.inAppBrowserView);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('Complete 3DS verification in your browser, then return here'),
                backgroundColor: Colors.orange,
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            );
          }
          setState(() => _isLoading = false);
          return;
        }
        if (mounted) Navigator.pop(context, true);
      } else {
        throw Exception(data['message'] ?? 'Failed to save card');
      }
    } catch (e) {
      debugPrint('❌ Card linking error: $e');
      if (mounted) setState(() { _errorMsg = '$e'; _isLoading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cardNum = _cardNumberController.text;
    final digits = cardNum.replaceAll(' ', '');
    _detectedBrand = _detectBrand(digits);
    final expiryText = _expiryController.text;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFF2F3F7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.close_rounded, color: Colors.black87, size: 20),
          ),
          onPressed: () => Navigator.pop(context, false),
        ),
        centerTitle: true,
        title: const Text('Link Your Card', style: TextStyle(color: Colors.black87, fontSize: 17, fontWeight: FontWeight.w700)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Colors.grey[100]),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            // ── Card Preview ──
            Container(
              width: double.infinity,
              height: 190,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1A1A2E), Color(0xFF16213E), Color(0xFF0F3460)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0F3460).withOpacity(0.35),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Chip
                  Container(
                    width: 42, height: 30,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFFD4AF37), Color(0xFFF2D06B)]),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Card number
                  Text(
                    digits.isNotEmpty
                        ? cardNum
                        : '•••• •••• •••• ••••',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 2.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('EXPIRY', style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 9, letterSpacing: 1.5)),
                          const SizedBox(height: 4),
                          Text(
                            expiryText.isNotEmpty ? expiryText : 'MM/YY',
                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 1),
                          ),
                        ],
                      ),
                      if (_detectedBrand.isNotEmpty)
                        Text(
                          _detectedBrand,
                          style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // ── Form ──
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 12, offset: const Offset(0, 2))],
              ),
              child: Column(
                children: [
                  // Cardholder Name
                  Row(
                    children: [
                      Expanded(
                        child: _buildField(
                          label: 'FIRST NAME',
                          controller: _firstNameController,
                          focusNode: _firstNameFocus,
                          placeholder: 'John',
                          keyboardType: TextInputType.name,
                          formatters: [],
                          icon: Icons.person_rounded,
                          onChanged: (_) {},
                          onFieldSubmitted: () => _lastNameFocus.requestFocus(),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: _buildField(
                          label: 'LAST NAME',
                          controller: _lastNameController,
                          focusNode: _lastNameFocus,
                          placeholder: 'Doe',
                          keyboardType: TextInputType.name,
                          formatters: [],
                          icon: Icons.person_outline_rounded,
                          onChanged: (_) {},
                          onFieldSubmitted: () => _cardFocus.requestFocus(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // Card Number
                  _buildField(
                    label: 'CARD NUMBER',
                    controller: _cardNumberController,
                    focusNode: _cardFocus,
                    placeholder: '0000 0000 0000 0000',
                    keyboardType: TextInputType.number,
                    formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')), _CardNumberFormatter()],
                    icon: Icons.credit_card_rounded,
                    onChanged: (_) => setState(() {}),
                    trailing: _detectedBrand.isNotEmpty
                        ? Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: _brandColor(_detectedBrand),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(_detectedBrand, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                          )
                        : null,
                    onFieldSubmitted: () => _expiryFocus.requestFocus(),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      // Expiry
                      Expanded(
                        child: _buildField(
                          label: 'EXPIRY DATE',
                          controller: _expiryController,
                          focusNode: _expiryFocus,
                          placeholder: 'MM/YY',
                          keyboardType: TextInputType.number,
                          formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9/]')), _ExpiryDateFormatter()],
                          icon: Icons.calendar_today_rounded,
                          onChanged: (_) => setState(() {}),
                          onFieldSubmitted: () => _cvvFocus.requestFocus(),
                        ),
                      ),
                      const SizedBox(width: 14),
                      // CVV
                      Expanded(
                        child: _buildField(
                          label: 'CVV',
                          controller: _cvvController,
                          focusNode: _cvvFocus,
                          placeholder: '•••',
                          keyboardType: TextInputType.number,
                          formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                          icon: Icons.lock_rounded,
                          obscure: true,
                          onChanged: (_) {},
                          onFieldSubmitted: () => _submit(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Error
                  if (_errorMsg != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF2F2),
                        border: Border.all(color: const Color(0xFFFFCDD2)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _errorMsg!,
                        style: const TextStyle(color: Color(0xFFC62828), fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Submit button
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF007AFF),
                        disabledBackgroundColor: const Color(0xFFB0D4FF),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _isLoading
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                          : const Text('Link Card', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Secure badge
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.shield_rounded, size: 14, color: Colors.green[600]),
                const SizedBox(width: 6),
                Text(
                  'Secured by Xendit — your card details are encrypted',
                  style: TextStyle(fontSize: 11, color: Colors.grey[400]),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildField({
    required String label,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String placeholder,
    required TextInputType keyboardType,
    required List<TextInputFormatter> formatters,
    required IconData icon,
    required ValueChanged<String> onChanged,
    bool obscure = false,
    Widget? trailing,
    VoidCallback? onFieldSubmitted,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey[500], letterSpacing: 0.8)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: const Color(0xFFFAFAFA),
            border: Border.all(color: const Color(0xFFE5E5EA), width: 1.5),
          ),
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            keyboardType: keyboardType,
            inputFormatters: formatters,
            obscureText: obscure,
            onChanged: onChanged,
            onSubmitted: (_) => onFieldSubmitted?.call(),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: Color(0xFF1C1C1E)),
            decoration: InputDecoration(
              hintText: placeholder,
              hintStyle: const TextStyle(color: Color(0xFFC7C7CC), fontWeight: FontWeight.w400),
              prefixIcon: Icon(icon, size: 20, color: const Color(0xFFC7C7CC)),
              suffixIcon: trailing != null
                  ? Padding(padding: const EdgeInsets.only(right: 12), child: trailing)
                  : null,
              suffixIconConstraints: const BoxConstraints(minHeight: 0, minWidth: 0),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
          ),
        ),
      ],
    );
  }
}

/// Bottom-sheet form for Maya Vault card entry. Returns a
/// `{number, expMonth, expYear, cvc}` map when the user submits.
class _MayaCardEntrySheet extends StatefulWidget {
  const _MayaCardEntrySheet();

  @override
  State<_MayaCardEntrySheet> createState() => _MayaCardEntrySheetState();
}

class _MayaCardEntrySheetState extends State<_MayaCardEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  final _numberCtrl = TextEditingController();
  final _expCtrl = TextEditingController();
  final _cvcCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _cvcFocus = FocusNode();
  bool _cvcFocused = false;

  @override
  void initState() {
    super.initState();
    _numberCtrl.addListener(() => setState(() {}));
    _expCtrl.addListener(() => setState(() {}));
    _nameCtrl.addListener(() => setState(() {}));
    _cvcFocus.addListener(() {
      setState(() => _cvcFocused = _cvcFocus.hasFocus);
    });
  }

  @override
  void dispose() {
    _numberCtrl.dispose();
    _expCtrl.dispose();
    _cvcCtrl.dispose();
    _nameCtrl.dispose();
    _cvcFocus.dispose();
    super.dispose();
  }

  String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  // Detect brand from BIN to decide grouping and logo.
  // Returns one of: visa, mastercard, amex, jcb, discover, unionpay, unknown.
  String _brand(String digits) {
    if (digits.isEmpty) return 'unknown';
    if (digits.startsWith('4')) return 'visa';
    final n2 = int.tryParse(digits.length >= 2 ? digits.substring(0, 2) : '0') ?? 0;
    final n4 = int.tryParse(digits.length >= 4 ? digits.substring(0, 4) : '0') ?? 0;
    if (n2 == 34 || n2 == 37) return 'amex';
    if ((n2 >= 51 && n2 <= 55) || (n4 >= 2221 && n4 <= 2720)) return 'mastercard';
    if (digits.startsWith('35')) return 'jcb';
    if (digits.startsWith('6011') || digits.startsWith('65')) return 'discover';
    if (digits.startsWith('62')) return 'unionpay';
    return 'unknown';
  }

  List<int> _groupsFor(String brand) {
    // Amex: 4-6-5, others: 4-4-4-4 (up to 19 digits handled by last group).
    if (brand == 'amex') return [4, 6, 5];
    return [4, 4, 4, 4, 3];
  }

  String _formatNumber(String digits, String brand) {
    final groups = _groupsFor(brand);
    final buf = StringBuffer();
    int i = 0;
    for (final g in groups) {
      if (i >= digits.length) break;
      final end = (i + g).clamp(0, digits.length);
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(digits.substring(i, end));
      i = end;
    }
    return buf.toString();
  }

  int _maxDigitsFor(String brand) => brand == 'amex' ? 15 : 19;

  String? _validateNumber(String? v) {
    final d = _digits(v ?? '');
    final brand = _brand(d);
    final min = brand == 'amex' ? 15 : 13;
    final max = _maxDigitsFor(brand);
    if (d.length < min || d.length > max) return 'Enter a valid card number';
    // Luhn check.
    int sum = 0;
    bool alt = false;
    for (int i = d.length - 1; i >= 0; i--) {
      int n = int.parse(d[i]);
      if (alt) {
        n *= 2;
        if (n > 9) n -= 9;
      }
      sum += n;
      alt = !alt;
    }
    if (sum % 10 != 0) return 'Invalid card number';
    return null;
  }

  String? _validateExp(String? v) {
    final d = _digits(v ?? '');
    if (d.length != 4) return 'MM/YY';
    final mm = int.tryParse(d.substring(0, 2)) ?? 0;
    if (mm < 1 || mm > 12) return 'Invalid month';
    return null;
  }

  String? _validateCvc(String? v) {
    final d = _digits(v ?? '');
    if (d.length < 3 || d.length > 4) return 'CVC';
    return null;
  }

  String? _validateName(String? v) {
    if ((v ?? '').trim().length < 2) return 'Enter name on card';
    return null;
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final num = _digits(_numberCtrl.text);
    final exp = _digits(_expCtrl.text);
    final mm = exp.substring(0, 2);
    final yy = exp.substring(2, 4);
    final expYear = '20$yy';
    Navigator.pop(context, {
      'number': num,
      'expMonth': mm,
      'expYear': expYear,
      'cvc': _digits(_cvcCtrl.text),
    });
  }

  // ── Brand visuals ──────────────────────────────────────────────
  LinearGradient _brandGradient(String brand) {
    switch (brand) {
      case 'visa':
        return const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A237E), Color(0xFF3949AB)],
        );
      case 'mastercard':
        return const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2B2B), Color(0xFF5C5C5C)],
        );
      case 'amex':
        return const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0077A6), Color(0xFF00B8D4)],
        );
      case 'jcb':
        return const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFB71C1C), Color(0xFFE53935)],
        );
      case 'discover':
        return const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFEF6C00), Color(0xFFFF9800)],
        );
      case 'unionpay':
        return const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0D47A1), Color(0xFFD32F2F)],
        );
      default:
        return LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ThemeService.c700, ThemeService.c500],
        );
    }
  }

  String _brandLabel(String brand) {
    switch (brand) {
      case 'visa':
        return 'VISA';
      case 'mastercard':
        return 'Mastercard';
      case 'amex':
        return 'Amex';
      case 'jcb':
        return 'JCB';
      case 'discover':
        return 'Discover';
      case 'unionpay':
        return 'UnionPay';
      default:
        return '';
    }
  }

  Widget _brandMark(String brand) {
    final label = _brandLabel(brand);
    if (label.isEmpty) {
      return Icon(Icons.credit_card_rounded, color: Colors.white.withOpacity(0.9), size: 28);
    }
    // Stylised text mark; avoids bundling brand assets.
    return Text(
      label,
      style: TextStyle(
        color: Colors.white.withOpacity(0.95),
        fontSize: 18,
        fontWeight: FontWeight.w800,
        letterSpacing: brand == 'visa' ? 2.5 : 0.5,
        fontStyle: brand == 'visa' ? FontStyle.italic : FontStyle.normal,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final digits = _digits(_numberCtrl.text);
    final brand = _brand(digits);
    final formatted = _formatNumber(digits, brand);
    final expDigits = _digits(_expCtrl.text);
    final expDisplay = expDigits.length >= 3
        ? '${expDigits.substring(0, 2)}/${expDigits.substring(2)}'
        : (expDigits.length == 2 ? '${expDigits.substring(0, 2)}/' : expDigits);
    final name = _nameCtrl.text.trim().isEmpty
        ? 'CARDHOLDER NAME'
        : _nameCtrl.text.trim().toUpperCase();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFF7F8FB),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),

                // Header
                const Text(
                  'Add a Card',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.black87, letterSpacing: -0.3),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.verified_user_rounded, size: 14, color: Colors.green[600]),
                    const SizedBox(width: 4),
                    Text(
                      'Secured by Maya Vault',
                      style: TextStyle(fontSize: 13, color: Colors.grey[700], fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // ── Animated card preview ──
                _CardPreview(
                  flipped: _cvcFocused,
                  gradient: _brandGradient(brand),
                  number: formatted.isEmpty ? '•••• •••• •••• ••••' : formatted,
                  name: name,
                  expiry: expDisplay.isEmpty ? 'MM/YY' : expDisplay,
                  cvc: _cvcCtrl.text,
                  brandMark: _brandMark(brand),
                ),
                const SizedBox(height: 22),

                // Card number
                _FieldLabel('Card Number'),
                _FieldShell(
                  child: TextFormField(
                    controller: _numberCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      _MayaCardNumberFormatter(groups: _groupsFor(brand), max: _maxDigitsFor(brand)),
                    ],
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0.8),
                    decoration: _decoration(
                      hint: '1234 5678 9012 3456',
                      prefix: Container(
                        margin: const EdgeInsets.only(left: 14, right: 10),
                        child: Icon(Icons.credit_card_rounded, size: 20, color: Colors.grey[500]),
                      ),
                      suffix: _brandChip(brand),
                    ),
                    validator: _validateNumber,
                  ),
                ),
                const SizedBox(height: 14),

                // Cardholder name
                _FieldLabel('Cardholder Name'),
                _FieldShell(
                  child: TextFormField(
                    controller: _nameCtrl,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(40),
                      FilteringTextInputFormatter.allow(RegExp(r"[a-zA-Z\-' ]")),
                    ],
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0.4),
                    decoration: _decoration(
                      hint: 'JUAN DELA CRUZ',
                      prefix: Container(
                        margin: const EdgeInsets.only(left: 14, right: 10),
                        child: Icon(Icons.person_outline_rounded, size: 20, color: Colors.grey[500]),
                      ),
                    ),
                    validator: _validateName,
                  ),
                ),
                const SizedBox(height: 14),

                // Expiry + CVC row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _FieldLabel('Expiry'),
                          _FieldShell(
                            child: TextFormField(
                              controller: _expCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                _ExpiryFormatter(),
                              ],
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0.8),
                              decoration: _decoration(
                                hint: 'MM/YY',
                                prefix: Container(
                                  margin: const EdgeInsets.only(left: 14, right: 10),
                                  child: Icon(Icons.calendar_month_rounded, size: 20, color: Colors.grey[500]),
                                ),
                              ),
                              validator: _validateExp,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _FieldLabel('CVC'),
                          _FieldShell(
                            child: TextFormField(
                              controller: _cvcCtrl,
                              focusNode: _cvcFocus,
                              keyboardType: TextInputType.number,
                              obscureText: true,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(brand == 'amex' ? 4 : 3),
                              ],
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0.8),
                              decoration: _decoration(
                                hint: brand == 'amex' ? '4 digits' : '3 digits',
                                prefix: Container(
                                  margin: const EdgeInsets.only(left: 14, right: 10),
                                  child: Icon(Icons.lock_outline_rounded, size: 20, color: Colors.grey[500]),
                                ),
                              ),
                              validator: _validateCvc,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Submit
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ThemeService.c600,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _submit,
                    child: const Text(
                      'Save Card',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0.2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.green[50],
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.shield_rounded, size: 15, color: Colors.green[700]),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Card details are tokenized by Maya and never stored on our servers.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.green[800],
                            height: 1.3,
                            fontWeight: FontWeight.w500,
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
      ),
    );
  }

  Widget _brandChip(String brand) {
    if (brand == 'unknown') return const SizedBox(width: 14);
    return Container(
      margin: const EdgeInsets.only(right: 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.06),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        _brandLabel(brand),
        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.3),
      ),
    );
  }

  InputDecoration _decoration({
    required String hint,
    required Widget prefix,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.grey[400], fontWeight: FontWeight.w500, letterSpacing: 0.4),
      prefixIcon: prefix,
      prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      suffixIcon: suffix,
      suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      border: InputBorder.none,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
      errorStyle: const TextStyle(fontSize: 11, height: 1.1),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6, left: 2),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Colors.grey[700],
            letterSpacing: 0.1,
          ),
        ),
      );
}

class _FieldShell extends StatelessWidget {
  const _FieldShell({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE5E7EB)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 6,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: child,
      );
}

/// Animated flipping card preview.
class _CardPreview extends StatelessWidget {
  const _CardPreview({
    required this.flipped,
    required this.gradient,
    required this.number,
    required this.name,
    required this.expiry,
    required this.cvc,
    required this.brandMark,
  });
  final bool flipped;
  final LinearGradient gradient;
  final String number;
  final String name;
  final String expiry;
  final String cvc;
  final Widget brandMark;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) {
        final rot = Tween<double>(begin: 3.1416, end: 0).animate(anim);
        return AnimatedBuilder(
          animation: rot,
          child: child,
          builder: (context, c) {
            final showFront = anim.value > 0.5;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.001)
                ..rotateY(rot.value),
              child: Opacity(opacity: showFront ? 1 : 0, child: c),
            );
          },
        );
      },
      child: flipped
          ? _CardBack(
              key: const ValueKey('back'),
              gradient: gradient,
              cvc: cvc,
            )
          : _CardFront(
              key: const ValueKey('front'),
              gradient: gradient,
              number: number,
              name: name,
              expiry: expiry,
              brandMark: brandMark,
            ),
    );
  }
}

class _CardFront extends StatelessWidget {
  const _CardFront({
    super.key,
    required this.gradient,
    required this.number,
    required this.name,
    required this.expiry,
    required this.brandMark,
  });
  final LinearGradient gradient;
  final String number;
  final String name;
  final String expiry;
  final Widget brandMark;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1.586,
      child: Container(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: gradient.colors.last.withOpacity(0.35),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Stack(
          children: [
            // Decorative circles
            Positioned(
              right: -30,
              top: -30,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.08),
                ),
              ),
            ),
            Positioned(
              right: 20,
              top: 20,
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.10),
                ),
              ),
            ),

            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Chip
                    Container(
                      width: 38,
                      height: 28,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            const Color(0xFFEADFA5),
                            const Color(0xFFB99A42),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Icon(Icons.wifi_rounded, color: Colors.white.withOpacity(0.85), size: 18),
                    const Spacer(),
                    brandMark,
                  ],
                ),
                const Spacer(),
                Text(
                  number,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.8,
                    shadows: [
                      Shadow(color: Colors.black.withOpacity(0.25), blurRadius: 2, offset: const Offset(0, 1)),
                    ],
                  ),
                ),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'CARDHOLDER',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.65),
                              fontSize: 8.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'EXPIRES',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.65),
                            fontSize: 8.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          expiry,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({super.key, required this.gradient, required this.cvc});
  final LinearGradient gradient;
  final String cvc;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1.586,
      child: Container(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: gradient.colors.last.withOpacity(0.35),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 22),
            Container(height: 42, color: Colors.black.withOpacity(0.75)),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.9),
                  borderRadius: BorderRadius.circular(4),
                ),
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  cvc.isEmpty ? '•••' : cvc,
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(right: 20, bottom: 14),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'CVC',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.75),
                    fontSize: 10,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Formats a card number as grouped digits while keeping the cursor
/// position sensible. Groups depend on the detected brand.
class _MayaCardNumberFormatter extends TextInputFormatter {
  _MayaCardNumberFormatter({required this.groups, required this.max});
  final List<int> groups;
  final int max;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > max) digits = digits.substring(0, max);
    final buf = StringBuffer();
    int i = 0;
    for (final g in groups) {
      if (i >= digits.length) break;
      final end = (i + g).clamp(0, digits.length);
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(digits.substring(i, end));
      i = end;
    }
    final text = buf.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Formats expiry as MM/YY. Also clamps month to 01–12.
class _ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 4) digits = digits.substring(0, 4);

    // Clamp month to 01..12 as the user types the second digit.
    if (digits.length >= 2) {
      final mm = int.tryParse(digits.substring(0, 2)) ?? 0;
      if (mm > 12) {
        digits = '12${digits.substring(2)}';
      } else if (mm == 0) {
        digits = '01${digits.substring(2)}';
      }
    } else if (digits.length == 1) {
      final d = int.tryParse(digits) ?? 0;
      // Auto-prefix: "3" → "03/"
      if (d >= 2 && d <= 9) {
        digits = '0$d';
      }
    }

    String text;
    if (digits.length <= 2) {
      text = digits;
    } else {
      text = '${digits.substring(0, 2)}/${digits.substring(2)}';
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
