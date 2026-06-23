import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'dart:async';
import 'dart:convert';
import '../services/payment_service.dart';
import '../services/theme_service.dart';
import '../services/maya_card_service.dart';
import '../services/maya_link_service.dart';
import '../config/api_config.dart';

class TopUpScreen extends StatefulWidget {
  const TopUpScreen({super.key});

  @override
  State<TopUpScreen> createState() => _TopUpScreenState();
}

class _TopUpScreenState extends State<TopUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final PaymentService _paymentService = PaymentService();
  
  String? _selectedPaymentMethod;
  bool _isProcessing = false;

  // The user's linked Maya payment methods, usable for top-up.
  List<Map<String, dynamic>> _mayaCards = [];
  List<Map<String, dynamic>> _mayaLinks = [];

  // Server URL for payment processing (from .env)
  static const String _serverUrl = ApiConfig.XICAR_PAYMENT_URL;

  // Quick amount options
  final List<int> _quickAmounts = [100, 200, 500, 1000, 2000, 5000];

  // Payment methods (GCash, Maya, and Card)
  final List<Map<String, dynamic>> _paymentMethods = [
    {
      'id': 'gcash',
      'name': 'GCash',
      'image': 'assets/images/gcash.png',
      'color': Color(0xFF007DFE),
      'ewalletType': 'GCASH', // Backend expects this format
      'type': 'ewallet',
    },
    {
      'id': 'maya',
      'name': 'Maya',
      'image': 'assets/images/maya.png',
      'color': Color(0xFF00D68F),
      'ewalletType': 'PAYMAYA', // Backend expects this format
      'type': 'ewallet',
    },
    {
      'id': 'card',
      'name': 'Credit/Debit Card',
      'icon': Icons.credit_card,
      'color': Color(0xFF6B4EFF),
      'type': 'card',
    },
  ];

  @override
  void initState() {
    super.initState();
    // Paint cached linked methods instantly, then refresh from the backend.
    _mayaCards = MayaCardService.cachedCards();
    _mayaLinks = MayaLinkService.cachedLinks();
    _loadLinkedMethods();
  }

  Future<void> _loadLinkedMethods() async {
    try {
      final results = await Future.wait([
        MayaCardService.listCards(),
        MayaLinkService.getAllLinks(),
      ]);
      if (!mounted) return;
      setState(() {
        _mayaCards = results[0];
        _mayaLinks = results[1];
      });
    } catch (_) {
      // Non-fatal — the one-time GCash/Maya/Card options still work.
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _selectQuickAmount(int amount) {
    _amountController.text = amount.toString();
  }

  void _selectPaymentMethod(Map<String, dynamic> method) {
    setState(() {
      _selectedPaymentMethod = method['id'];
    });
  }

  // Show success modal
  void _showSuccessModal(double amount) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_circle, color: Colors.green, size: 50),
            ),
            const SizedBox(height: 20),
            const Text(
              'Top-up Successful!',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              '₱${amount.toStringAsFixed(2)} has been added to your wallet.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 14),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(context); // Close dialog
                  Navigator.pop(context, true); // Go back to wallet
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Done', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Show error modal
  void _showErrorModal(String error) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.error_outline, color: Colors.red, size: 50),
            ),
            const SizedBox(height: 20),
            const Text(
              'Top-up Failed',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 14),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Try Again', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Open payment webview
  //
  // Don't trust the webview redirect URL alone — Xendit's hosted page may bounce
  // through `/payment/success` even when the user backs out of the gateway
  // (e.g. Maya rejecting due to insufficient balance). Verify the actual
  // payment doc status in Firestore before crediting/showing success.
  Future<void> _openPaymentWebView(
    String url,
    double amount,
    String methodName, {
    required String paymentId,
    required String referenceId,
  }) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => _PaymentWebViewScreen(
          paymentUrl: url,
          amount: amount,
          methodName: methodName,
        ),
      ),
    );

    if (!mounted) return;

    // User explicitly cancelled with the X button → just close, no claim.
    if (result == null) {
      return;
    }

    // Webview reported a failure URL → don't bother verifying.
    if (result == false) {
      _showErrorModal('Payment was cancelled or failed');
      return;
    }

    // Webview reported a success URL. Verify against Firestore before
    // crediting / showing success — the redirect alone is not authoritative.
    final verified = await _verifyTopUpStatus(
      paymentId: paymentId,
      referenceId: referenceId,
    );

    if (!mounted) return;

    if (verified == _TopUpResult.success) {
      _showSuccessModal(amount);
    } else if (verified == _TopUpResult.failed) {
      _showErrorModal(
        'Maya/Xendit could not complete the payment. Your wallet was not charged. Please try again.',
      );
    } else {
      // Still pending after our timeout — webhook hasn't landed yet.
      // Show a neutral "verifying" message instead of falsely claiming success.
      _showPendingModal(amount);
    }
  }

  /// Listen on the `payments` doc we created before opening the webview and
  /// wait for the backend webhook to flip it to `completed`/`paid` (success)
  /// or `failed`/`expired` (failure). Times out and returns [pending] if no
  /// terminal state is observed within [timeout].
  Future<_TopUpResult> _verifyTopUpStatus({
    required String paymentId,
    required String referenceId,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final completer = Completer<_TopUpResult>();
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;

    // Show a lightweight verifying overlay while we wait.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _VerifyingOverlay(),
    );

    void finish(_TopUpResult result) {
      if (completer.isCompleted) return;
      completer.complete(result);
      sub?.cancel();
      // Pop the verifying overlay if still mounted.
      if (mounted && Navigator.canPop(context)) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    final query = FirebaseFirestore.instance
        .collection('payments')
        .where('paymentId', isEqualTo: paymentId)
        .limit(1);

    sub = query.snapshots().listen((snap) {
      if (snap.docs.isEmpty) return;
      final status = (snap.docs.first.data()['status'] ?? '').toString().toLowerCase();
      if (status == 'completed' || status == 'paid') {
        finish(_TopUpResult.success);
      } else if (status == 'failed' || status == 'expired' || status == 'cancelled') {
        finish(_TopUpResult.failed);
      }
    }, onError: (_) {
      // On a listener error, fall back to pending — user will see the neutral
      // "verifying" message and can refresh manually.
      finish(_TopUpResult.pending);
    });

    Future.delayed(timeout, () => finish(_TopUpResult.pending));

    return completer.future;
  }

  void _showPendingModal(double amount) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: Colors.orange.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.hourglass_top, color: Colors.orange, size: 50),
            ),
            const SizedBox(height: 20),
            const Text(
              'Verifying Payment',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              'We haven\u2019t received confirmation yet. If your payment of \u20b1${amount.toStringAsFixed(2)} succeeds, your wallet will be updated automatically.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 14),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.pop(context, false);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('OK', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Top-up reference the Maya webhook recognises (XCT- prefix → credits wallet).
  String _newTopUpRef(String uid) {
    final short = uid.length <= 8 ? uid : uid.substring(0, 8);
    return 'XCT-$short-${DateTime.now().millisecondsSinceEpoch}';
  }

  // Records the pending top-up so the Maya webhook can resolve the user and
  // credit the wallet on PAYMENT_SUCCESS (idempotent on the ref).
  Future<void> _createTopUpDoc(
    String ref,
    String uid,
    double amount,
    String method,
  ) async {
    await FirebaseFirestore.instance.collection('mayaTopups').doc(ref).set({
      'userId': uid,
      'userType': 'user',
      'amount': amount,
      'status': 'PENDING',
      'method': method,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // Waits (up to ~25s) for the webhook to flip mayaTopups/{ref}.status to
  // SUCCESS. Returns regardless — the wallet stream updates independently.
  Future<bool> _awaitTopUpCredit(String ref) async {
    final doc =
        FirebaseFirestore.instance.collection('mayaTopups').doc(ref);
    for (int i = 0; i < 25; i++) {
      try {
        final snap = await doc.get();
        final st = (snap.data()?['status'] ?? '').toString().toUpperCase();
        if (st == 'SUCCESS') return true;
        if (st == 'FAILED') return false;
      } catch (_) {}
      await Future.delayed(const Duration(seconds: 1));
    }
    return false;
  }

  Future<void> _topUpWithLinkedCard(
    double amount,
    Map<String, dynamic> card,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Please login to continue');
    final customerId = (card['customerId'] ?? '').toString();
    final cardTokenId = (card['cardTokenId'] ?? '').toString();
    if (customerId.isEmpty || cardTokenId.isEmpty) {
      throw Exception('This card is missing details. Please re-link it.');
    }

    final ref = _newTopUpRef(user.uid);
    await _createTopUpDoc(ref, user.uid, amount, 'maya_card');

    final resp = await MayaCardService.charge(
      userId: user.uid,
      customerId: customerId,
      cardTokenId: cardTokenId,
      amount: amount,
      bookingId: '', // top-up — not a ride
      requestReferenceNumber: ref,
    );

    final paymentId = (resp['paymentId'] ?? '').toString();
    var status = (resp['status'] ?? '').toString().toUpperCase();
    final data = (resp['data'] as Map?) ?? const {};
    final verificationUrl =
        (data['verificationUrl'] ?? data['redirectUrl'] ?? '').toString();

    const okStates = {'PAYMENT_SUCCESS', 'CAPTURED', 'AUTHORIZED'};

    // 3-D Secure challenge if the issuer requires it.
    if (!okStates.contains(status) && verificationUrl.isNotEmpty) {
      final outcome = await _run3DSForTopUp(
        verificationUrl: verificationUrl,
        paymentId: paymentId,
        amount: amount,
        last4: (card['last4'] ?? '').toString(),
      );
      if (outcome == 'success') {
        status = 'PAYMENT_SUCCESS';
      } else {
        // The issuer may still have approved — confirm with a poll.
        try {
          final poll = await MayaCardService.pollPayment(paymentId);
          status = (poll['status'] ?? '').toString().toUpperCase();
        } catch (_) {}
      }
    }

    if (!okStates.contains(status)) {
      throw Exception(
          'Card authentication failed. Your wallet was not charged.');
    }

    // Charge captured — the webhook credits the wallet. Wait for confirmation.
    await _awaitTopUpCredit(ref);
  }

  Future<void> _topUpWithLinkedWallet(
    double amount,
    Map<String, dynamic> link,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Please login to continue');
    final linkId = (link['linkId'] ?? link['id'] ?? '').toString();
    if (linkId.isEmpty) {
      throw Exception('This Maya wallet is missing details. Please re-link it.');
    }

    final ref = _newTopUpRef(user.uid);
    await _createTopUpDoc(ref, user.uid, amount, 'maya_linked');

    // PayBy charge is synchronous (no 3DS for an already-linked wallet).
    await MayaLinkService.charge(
      linkId: linkId,
      amount: amount,
      bookingId: '', // top-up — not a ride
      requestReferenceNumber: ref,
    );

    await _awaitTopUpCredit(ref);
  }

  /// 3-D Secure WebView for a linked-card top-up. The controller + page load
  /// happen ONCE outside the sheet builder so the OTP page never reloads when
  /// the keyboard opens. Returns 'success' / 'failure' / 'cancel'.
  Future<String> _run3DSForTopUp({
    required String verificationUrl,
    required String paymentId,
    required double amount,
    required String last4,
  }) async {
    const successHost = 'apixicar.xicar.net';
    bool matches(String url, String leaf) =>
        url.contains(successHost) && url.contains('/maya/card/$leaf');

    String? outcome;
    bool closed = false;
    final navigator = Navigator.of(context);
    void close(String r) {
      if (closed) return;
      closed = true;
      outcome = r;
      if (navigator.canPop()) navigator.pop();
    }

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          if (matches(req.url, 'success')) {
            close('success');
            return NavigationDecision.prevent;
          }
          if (matches(req.url, 'failure')) {
            close('failure');
            return NavigationDecision.prevent;
          }
          if (matches(req.url, 'cancel')) {
            close('cancel');
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onUrlChange: (c) {
          final u = c.url ?? '';
          if (matches(u, 'success')) {
            close('success');
          } else if (matches(u, 'failure')) {
            close('failure');
          } else if (matches(u, 'cancel')) {
            close('cancel');
          }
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
          builder: (_, __) => Container(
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
                        child: Icon(Icons.lock_rounded,
                            color: ThemeService.primary, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Verify Card',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700)),
                            Text(
                              last4.isNotEmpty
                                  ? 'Top up ₱${amount.toStringAsFixed(2)} • •••• $last4'
                                  : 'Top up ₱${amount.toStringAsFixed(2)}',
                              style: TextStyle(
                                  fontSize: 11.5, color: Colors.grey[600]),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () async {
                          try {
                            final poll =
                                await MayaCardService.pollPayment(paymentId);
                            final st = (poll['status'] ?? '')
                                .toString()
                                .toUpperCase();
                            if (poll['isPaid'] == true ||
                                st == 'PAYMENT_SUCCESS' ||
                                st == 'CAPTURED' ||
                                st == 'AUTHORIZED') {
                              close('success');
                              return;
                            }
                          } catch (_) {}
                          close('cancel');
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

  Future<void> _processTopUp() async {
    if (!_formKey.currentState!.validate()) return;
    
    if (_selectedPaymentMethod == null) {
      _showErrorModal('Please select a payment method');
      return;
    }

    setState(() => _isProcessing = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('Please login to continue');

      final amount = double.parse(_amountController.text);

      // Find the selected payment method details
      final method = _paymentMethods.firstWhere((m) => m['id'] == _selectedPaymentMethod);
      final paymentType = method['type'] as String; // 'ewallet' or 'card'
      final orderId = 'topup_${user.uid}_${DateTime.now().millisecondsSinceEpoch}';

      debugPrint('🟣 [TOPUP] _serverUrl="$_serverUrl"  method=${method['id']}  amount=$amount  uid=${user.uid}');

      String? checkoutUrl;
      String? paymentId;
      String? referenceId;

      if (paymentType == 'ewallet') {
        // GCash & Maya → Xendit one-time e-wallet payment
        // (Maya direct API has no card-link / save support either, and we
        //  want a single rail for refunds — Xendit handles both.)
        final ewalletType = method['ewalletType'] as String;

        final paymentApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('$_serverUrl/api/payments/create-ewallet-payment'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': paymentApiKey,
          },
          body: json.encode({
            'amount': amount,
            'orderId': orderId,
            'userId': user.uid,
            'ewalletType': ewalletType, // 'GCASH' or 'PAYMAYA'
            'description': 'XICAR Wallet Top-up',
            'app': 'user',
            'metadata': {
              'type': 'wallet_topup',
              'userId': user.uid,
            },
          }),
        );

        final responseData = json.decode(response.body);

        if (response.statusCode == 200 && responseData['success'] == true) {
          checkoutUrl = responseData['payment_url'];
          paymentId = responseData['payment_id'] ?? '';
          referenceId = responseData['reference_id'] ?? orderId;
        } else {
          throw Exception(responseData['error'] ?? responseData['message'] ?? 'Payment creation failed');
        }
      } else if (paymentType == 'card') {
        // Credit / Debit Card → Xendit one-time hosted card payment.
        // Xendit Invoice API with payment_methods=['CREDIT_CARD'] opens
        // their PCI-compliant card form. No tokenization / no save.
        final paymentApiKey = await ApiConfig.getPaymentApiKey();
        final response = await http.post(
          Uri.parse('$_serverUrl/api/payments/create-card-charge'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': paymentApiKey,
          },
          body: json.encode({
            'amount': amount,
            'orderId': orderId,
            'cardHolderName': user.displayName ?? 'XICAR Customer',
            'customerEmail': user.email ?? 'customer@xicar.com',
            'description': 'XICAR Wallet Top-up via Card',
            'app': 'user',
            'metadata': {
              'type': 'wallet_topup',
              'userId': user.uid,
              'payment_method': 'card',
            },
          }),
        );

        final responseData = json.decode(response.body);

        if (response.statusCode == 200 && responseData['success'] == true) {
          checkoutUrl = responseData['payment_url'] ?? responseData['authentication_url'];
          paymentId = responseData['payment_id'] ?? '';
          referenceId = responseData['external_id'] ?? orderId;
        } else {
          throw Exception(responseData['error'] ?? responseData['message'] ?? 'Card payment creation failed');
        }
      }

      if (checkoutUrl != null) {
        // Save pending payment record
        await _paymentService.createPaymentRecord(
          userId: user.uid,
          orderId: orderId,
          amount: amount,
          paymentMethod: paymentType == 'card' ? 'CARD' : method['ewalletType'],
          status: 'pending',
          paymentId: paymentId ?? '',
          externalId: referenceId ?? orderId,
          description: 'Wallet Top-up via ${method['name']}',
        );
        
        // Open payment in webview — pass IDs through so we can verify the
        // actual payment status against Firestore (don't trust webview URLs).
        if (mounted) {
          await _openPaymentWebView(
            checkoutUrl,
            amount,
            method['name'],
            paymentId: paymentId ?? '',
            referenceId: referenceId ?? orderId,
          );
        }
      } else {
        throw Exception('Payment URL not received');
      }
    } catch (e) {
      if (mounted) {
        _showErrorModal(e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Widget _buildQuickAmountButton(int amount) {
    final isSelected = _amountController.text == amount.toString();
    return GestureDetector(
      onTap: () => _selectQuickAmount(amount),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(
                  colors: [ThemeService.c600, ThemeService.c700],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          color: isSelected ? null : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? Colors.transparent : Colors.grey.shade200,
            width: 1.5,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: ThemeService.c600.withOpacity(0.25),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Text(
          '₱$amount',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : Colors.black87,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }

  /// Builds selectable tiles for the user's linked Maya cards and wallets,
  /// reusing the standard payment-method tile via synthetic method maps.
  List<Widget> _linkedMethodTiles() {
    final tiles = <Widget>[];

    for (final card in _mayaCards) {
      final tokenId = (card['cardTokenId'] ?? '').toString();
      if (tokenId.isEmpty) continue;
      final scheme = (card['scheme'] ?? 'Card')
          .toString()
          .toUpperCase()
          .replaceAll(RegExp(r'[^A-Z]'), '');
      final last4 = (card['last4'] ?? '').toString();
      tiles.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _buildPaymentMethodTile({
          'id': 'maya_card_$tokenId',
          'name': last4.isNotEmpty
              ? '$scheme •••• $last4'
              : (scheme.isNotEmpty ? scheme : 'Saved Card'),
          'subtitle': 'Linked card',
          'icon': Icons.credit_card_rounded,
          'color': const Color(0xFF6B4EFF),
        }),
      ));
    }

    for (final link in _mayaLinks) {
      final linkId = (link['linkId'] ?? link['id'] ?? '').toString();
      if (linkId.isEmpty) continue;
      final mask = (link['maskedNumber'] ?? link['mask'] ?? link['email'] ?? '')
          .toString();
      tiles.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _buildPaymentMethodTile({
          'id': 'maya_linked_$linkId',
          'name': 'Maya Wallet',
          'subtitle': mask.isNotEmpty ? mask : 'Linked wallet',
          'image': 'assets/images/maya.png',
          'color': const Color(0xFF00D68F),
        }),
      ));
    }

    return tiles;
  }

  Widget _buildPaymentMethodTile(Map<String, dynamic> method) {
    final isSelected = _selectedPaymentMethod == method['id'];
    final hasImage = method.containsKey('image');
    final accent = method['color'] as Color;

    return GestureDetector(
      onTap: () => _selectPaymentMethod(method),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? accent : Colors.grey.shade200,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected
                  ? accent.withOpacity(0.12)
                  : Colors.black.withOpacity(0.03),
              blurRadius: isSelected ? 14 : 6,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: hasImage ? Colors.white : accent.withOpacity(0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.grey.shade100,
                  width: 1,
                ),
              ),
              alignment: Alignment.center,
              child: hasImage
                  ? Image.asset(
                      method['image'] as String,
                      width: 32,
                      height: 32,
                      fit: BoxFit.contain,
                    )
                  : Icon(
                      method['icon'] as IconData,
                      size: 28,
                      color: accent,
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    method['name'] as String,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1F2937),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    method['subtitle'] as String? ??
                        (method['id'] == 'card'
                            ? 'Visa, Mastercard, JCB'
                            : 'One-time payment'),
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? accent : Colors.transparent,
                border: Border.all(
                  color: isSelected ? accent : Colors.grey.shade300,
                  width: 2,
                ),
              ),
              child: isSelected
                  ? const Icon(Icons.check, color: Colors.white, size: 14)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final amount = double.tryParse(_amountController.text) ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text(
          'Top Up Wallet',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: 0.2,
          ),
        ),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: Form(
        key: _formKey,
        child: Stack(
          children: [
            // ── Gradient hero banner ──
            Container(
              height: 220,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [ThemeService.c700, ThemeService.c600],
                ),
              ),
            ),

            ListView(
              padding: const EdgeInsets.fromLTRB(20, 100, 20, 32),
              children: [
                // ── Amount card (overlaps the gradient) ──
                Container(
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: ThemeService.c600.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.account_balance_wallet_rounded,
                              color: ThemeService.c700,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'Enter Amount',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1F2937),
                              letterSpacing: 0.2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Big centered amount input
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: Colors.grey.shade200,
                              width: 1.5,
                            ),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '₱',
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                color: ThemeService.c700,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextFormField(
                                controller: _amountController,
                                decoration: const InputDecoration(
                                  hintText: '0.00',
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                  isDense: true,
                                  hintStyle: TextStyle(
                                    color: Color(0xFFCBD5E1),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                  letterSpacing: 0.5,
                                ),
                                keyboardType: const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'^\d+\.?\d{0,2}'),
                                  ),
                                ],
                                onChanged: (_) => setState(() {}),
                                validator: (value) {
                                  if (value == null || value.isEmpty) {
                                    return 'Please enter an amount';
                                  }
                                  final v = double.tryParse(value);
                                  if (v == null || v <= 0) {
                                    return 'Please enter a valid amount';
                                  }
                                  if (v < 20) return 'Minimum top-up is ₱20';
                                  if (v > 50000) {
                                    return 'Maximum top-up is ₱50,000';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Min ₱20 · Max ₱50,000',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.grey.shade500,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (amount >= 20)
                            Text(
                              '+₱${amount.toStringAsFixed(2)} to wallet',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ThemeService.c700,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Quick amount chips
                      Text(
                        'Quick Select',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: _quickAmounts
                            .map(_buildQuickAmountButton)
                            .toList(),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // ── Payment method section ──
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      const Text(
                        'Payment Method',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1F2937),
                        ),
                      ),
                      const Spacer(),
                      Icon(Icons.lock_outline,
                          size: 13, color: Colors.grey.shade500),
                      const SizedBox(width: 4),
                      Text(
                        'Secured by Xendit',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade500,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ..._paymentMethods.map(
                  (method) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _buildPaymentMethodTile(method),
                  ),
                ),

                const SizedBox(height: 20),

                // ── Info note ──
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ThemeService.c600.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline,
                          color: ThemeService.c700, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'You will be redirected to complete the payment. Your wallet is credited automatically once the payment is confirmed.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ThemeService.c900,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // ── CTA button ──
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: _isProcessing ? null : _processTopUp,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ThemeService.c700,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor:
                          ThemeService.c700.withOpacity(0.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 0,
                      shadowColor: ThemeService.c700.withOpacity(0.4),
                    ),
                    child: _isProcessing
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.4,
                            ),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                amount >= 20
                                    ? 'Pay ₱${amount.toStringAsFixed(2)}'
                                    : 'Proceed to Payment',
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(Icons.arrow_forward_rounded, size: 20),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Payment WebView Screen - Opens GCash/Maya payment in-app
class _PaymentWebViewScreen extends StatefulWidget {
  final String paymentUrl;
  final double amount;
  final String methodName;

  const _PaymentWebViewScreen({
    required this.paymentUrl,
    required this.amount,
    required this.methodName,
  });

  @override
  State<_PaymentWebViewScreen> createState() => _PaymentWebViewScreenState();
}

class _PaymentWebViewScreenState extends State<_PaymentWebViewScreen> {
  late final WebViewController _controller;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (String url) {
            setState(() => _isLoading = true);
          },
          onPageFinished: (String url) {
            setState(() => _isLoading = false);
          },
          onNavigationRequest: (NavigationRequest request) {
            final lowerUrl = request.url.toLowerCase();
            
            // Handle deep links for GCash, Maya, and other payment apps
            if (request.url.startsWith('gcash://') || 
                request.url.startsWith('paymaya://') ||
                request.url.startsWith('maya://') ||
                request.url.startsWith('intent://') ||
                lowerUrl.contains('gcash://') ||
                lowerUrl.contains('paymaya://') ||
                lowerUrl.contains('maya://') ||
                request.url.contains('apps.apple.com') ||
                request.url.contains('play.google.com')) {
              
              // Extract actual deep link if embedded in a parameter
              String deepLinkUrl = request.url;
              if (lowerUrl.contains('gcash://') && !request.url.startsWith('gcash://')) {
                final match = RegExp(r'(gcash://[^&\s]+)').firstMatch(request.url);
                if (match != null) deepLinkUrl = Uri.decodeComponent(match.group(1)!);
              } else if ((lowerUrl.contains('paymaya://') || lowerUrl.contains('maya://')) && 
                         !request.url.startsWith('paymaya://') && !request.url.startsWith('maya://')) {
                final match = RegExp(r'((?:paymaya|maya)://[^&\s]+)').firstMatch(request.url);
                if (match != null) deepLinkUrl = Uri.decodeComponent(match.group(1)!);
              }
              
              launchUrl(Uri.parse(deepLinkUrl), mode: LaunchMode.externalApplication);
              return NavigationDecision.prevent;
            }
            
            final uri = Uri.tryParse(request.url);
            final host = uri?.host ?? '';
            final path = uri?.path.toLowerCase() ?? '';
            
            // Only trust payment result URLs from known Xendit domains or our own backend
            final trustedDomains = ['xendit.co', 'onrender.com', 'xicar.net'];
            final isTrusted = trustedDomains.any((d) => host.endsWith(d));
            
            if (isTrusted) {
              // Check for success/failure paths
              if (path.contains('/payment/success') || path.endsWith('/success')) {
                Navigator.pop(context, true); // Payment successful
                return NavigationDecision.prevent;
              }
              if (path.contains('/payment/failed') || path.contains('/payment/cancelled') ||
                  path.endsWith('/failed') || path.endsWith('/cancel')) {
                Navigator.pop(context, false); // Payment failed/cancelled
                return NavigationDecision.prevent;
              }
            }
            
            return NavigationDecision.navigate;
          },
          onWebResourceError: (WebResourceError error) {
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.paymentUrl));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: widget.methodName == 'GCash' 
            ? const Color(0xFF007DFE) 
            : const Color(0xFF00C853),
        foregroundColor: Colors.white,
        title: Text('Pay with ${widget.methodName}'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () {
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Cancel Payment?'),
                content: const Text('Are you sure you want to cancel this payment?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('No, Continue'),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context); // Close dialog
                      Navigator.pop(context, null); // Close webview without result
                    },
                    child: const Text('Yes, Cancel', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading)
            Container(
              color: Colors.white,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(
                      color: widget.methodName == 'GCash' 
                          ? const Color(0xFF007DFE) 
                          : const Color(0xFF00C853),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Loading ${widget.methodName}...',
                      style: const TextStyle(fontSize: 16, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Result of verifying a top-up payment with the backend webhook.
enum _TopUpResult { success, failed, pending }

/// Overlay shown while we wait for the backend webhook to confirm payment.
class _VerifyingOverlay extends StatelessWidget {
  const _VerifyingOverlay();

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async => false,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text(
                  'Verifying payment...',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 4),
                Text(
                  'Please wait, this may take a few seconds.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}