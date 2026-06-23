// Periodic phone-OTP re-verification gate.
//
// Drivers must reverify their phone number every N days before going
// online. The interval is read from FareSettings/Fare_Settings.
// `driverOtpReverifyDays` (set 0 to disable). The verified number can
// be a new number — on success it overwrites the rider's `phone` field
// so it becomes their registered number.

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

class OtpReverifyService {
  /// Returns true if the driver passed the verification gate (or it is
  /// disabled / still within the window). Returns false if the user
  /// cancelled or the dialog failed.
  static Future<bool> ensureVerified(BuildContext context) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;

    int days = 3;
    bool always = false;
    try {
      final fareSnap = await FirebaseFirestore.instance
          .collection('FareSettings')
          .doc('Fare_Settings')
          .get();
      final v = fareSnap.data()?['driverOtpReverifyDays'];
      if (v is num) days = v.toInt();
      always = fareSnap.data()?['driverOtpReverifyAlways'] == true;
    } catch (_) {/* keep default */}

    // "Always-verify" overrides the day-based window: the driver must
    // OTP-verify every single time they try to go online.
    if (!always && days <= 0) return true;

    final riderRef =
        FirebaseFirestore.instance.collection('riders').doc(user.uid);
    final riderSnap = await riderRef.get();
    final data = riderSnap.data() ?? const <String, dynamic>{};
    DateTime? lastVerified;
    final raw = data['lastOtpVerifiedAt'];
    if (raw is Timestamp) lastVerified = raw.toDate();

    if (!always &&
        lastVerified != null &&
        DateTime.now().difference(lastVerified) < Duration(days: days)) {
      return true;
    }

    if (!context.mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _OtpReverifyDialog(
        currentPhone: (data['phone'] ?? '').toString(),
        riderRef: riderRef,
        intervalDays: days,
        alwaysMode: always,
      ),
    );
    return ok == true;
  }
}

class _OtpReverifyDialog extends StatefulWidget {
  final String currentPhone;
  final DocumentReference<Map<String, dynamic>> riderRef;
  final int intervalDays;
  final bool alwaysMode;
  const _OtpReverifyDialog({
    required this.currentPhone,
    required this.riderRef,
    required this.intervalDays,
    this.alwaysMode = false,
  });

  @override
  State<_OtpReverifyDialog> createState() => _OtpReverifyDialogState();
}

class _OtpReverifyDialogState extends State<_OtpReverifyDialog> {
  static const Color _brand = Color(0xFF1E40AF);
  static const int _resendCooldownSeconds = 120; // 2 minutes

  late final TextEditingController _phoneController =
      TextEditingController(text: widget.currentPhone);
  final TextEditingController _codeController = TextEditingController();
  final FocusNode _codeFocus = FocusNode();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;
  String _formattedPhone = '';

  // Resend countdown
  Timer? _resendTimer;
  int _resendSecondsLeft = 0;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _phoneController.dispose();
    _codeController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  String _normalize(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.startsWith('+')) return digits;
    if (digits.startsWith('63')) return '+$digits';
    if (digits.startsWith('0')) return '+63${digits.substring(1)}';
    return '+63$digits';
  }

  String _maskPhone(String phone) {
    if (phone.length < 4) return phone;
    final last = phone.substring(phone.length - 3);
    final stars = '•' * (phone.length - 5).clamp(2, 8);
    return '${phone.substring(0, 4)}$stars$last';
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSecondsLeft = _resendCooldownSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        _resendSecondsLeft--;
        if (_resendSecondsLeft <= 0) {
          _resendSecondsLeft = 0;
          t.cancel();
        }
      });
    });
  }

  String _formatCountdown(int s) {
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$m:$ss';
  }

  Future<void> _sendCode({bool isResend = false}) async {
    final formatted = _normalize(_phoneController.text.trim());
    if (formatted.length < 12) {
      setState(() => _error = 'Enter a valid Philippine mobile number');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _formattedPhone = formatted;
    });
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/otp/send'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': ApiConfig.getOtpApiKey(),
        },
        body: jsonEncode({
          'phoneNumber': formatted,
          'from': 'XICAR',
          'message':
              'Your XICAR re-verification code. Valid for 5 minutes.',
        }),
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        setState(() {
          _codeSent = true;
          _codeController.clear();
        });
        _startResendCountdown();
        // Focus the code field after first send
        if (!isResend) {
          Future.delayed(const Duration(milliseconds: 200), () {
            if (mounted) _codeFocus.requestFocus();
          });
        }
      } else {
        setState(() => _error =
            'Failed to send code (${res.statusCode}). Please try again.');
      }
    } catch (e) {
      setState(() => _error = 'Network error. Check your connection.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (code.length < 4) {
      setState(() => _error = 'Enter the code we sent');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/otp/verify'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': ApiConfig.getOtpApiKey(),
        },
        body: jsonEncode({
          'phoneNumber': _formattedPhone,
          'code': code,
        }),
      );
      if (res.statusCode != 200) {
        setState(() => _error = 'Invalid or expired code');
        return;
      }
      final body = jsonDecode(res.body);
      final ok = body['verified'] == true || body['success'] == true;
      if (!ok) {
        setState(() => _error = 'Invalid code. Please try again.');
        return;
      }

      final updates = <String, dynamic>{
        'lastOtpVerifiedAt': FieldValue.serverTimestamp(),
      };
      final phoneChanged = _formattedPhone != widget.currentPhone;
      if (phoneChanged) {
        updates['phone'] = _formattedPhone;
        updates['phoneUpdatedAt'] = FieldValue.serverTimestamp();
      }
      await widget.riderRef.set(updates, SetOptions(merge: true));

      // If the driver verified a new number, propagate it to any
      // currently-active bookings so the passenger / receipts / chat
      // see the up-to-date number instead of the snapshot taken at
      // accept-time.
      if (phoneChanged) {
        try {
          final activeSnap = await FirebaseFirestore.instance
              .collection('bookings')
              .where('riderId', isEqualTo: widget.riderRef.id)
              .where('status', whereIn: const [
            'accepted',
            'scheduled_accepted',
            'queued',
            'arrived',
            'started',
            'picked_up',
            'in_progress',
          ])
              .get();
          final batch = FirebaseFirestore.instance.batch();
          for (final d in activeSnap.docs) {
            batch.update(d.reference, {
              'riderPhone': _formattedPhone,
              'riderPhoneUpdatedAt': FieldValue.serverTimestamp(),
            });
          }
          if (activeSnap.docs.isNotEmpty) {
            await batch.commit();
          }
        } catch (_) {/* best-effort */}
      }

      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = 'Verification failed. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changeNumber() {
    if (_busy) return;
    _resendTimer?.cancel();
    setState(() {
      _codeSent = false;
      _codeController.clear();
      _resendSecondsLeft = 0;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1E40AF), Color(0xFF1E3A8A)],
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.verified_user_rounded,
                        color: Colors.white,
                        size: 36,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Verify Your Phone',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _codeSent
                          ? 'Enter the 6-digit code we sent to\n${_maskPhone(_formattedPhone)}'
                          : (widget.alwaysMode
                              ? 'Quick check every time you go online to keep your account safe'
                              : 'Quick check every ${widget.intervalDays} day${widget.intervalDays == 1 ? '' : 's'} to keep your account safe'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),

              // Body
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_codeSent) ...[
                      const Text(
                        'Phone number',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        enabled: !_busy,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: '+639XX XXX XXXX',
                          prefixIcon: const Icon(Icons.phone_iphone_rounded),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 16),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                const BorderSide(color: _brand, width: 2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: const [
                          Icon(Icons.info_outline_rounded,
                              size: 14, color: Color(0xFF94A3B8)),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'You can verify a new number — it will become your registered number.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      const Text(
                        'Verification code',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _codeController,
                        focusNode: _codeFocus,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        maxLength: 6,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 10,
                          color: Color(0xFF0F172A),
                        ),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: '••••••',
                          hintStyle: const TextStyle(
                            fontSize: 26,
                            letterSpacing: 10,
                            color: Color(0xFFCBD5E1),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 16),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                const BorderSide(color: _brand, width: 2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_resendSecondsLeft > 0) ...[
                            const Icon(Icons.timer_outlined,
                                size: 14, color: Color(0xFF94A3B8)),
                            const SizedBox(width: 6),
                            Text(
                              'Resend code in ${_formatCountdown(_resendSecondsLeft)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ] else
                            TextButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _sendCode(isResend: true),
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text(
                                'Resend code',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: _brand,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                              ),
                            ),
                        ],
                      ),
                      Center(
                        child: TextButton(
                          onPressed: _busy ? null : _changeNumber,
                          child: const Text(
                            'Use a different number',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],

                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline_rounded,
                                size: 16, color: Color(0xFFDC2626)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _error!,
                                style: const TextStyle(
                                  color: Color(0xFFB91C1C),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 18),

                    // Primary action
                    SizedBox(
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _busy
                            ? null
                            : (_codeSent ? _verify : () => _sendCode()),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brand,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              _brand.withValues(alpha: 0.55),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: _busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                _codeSent
                                    ? 'Verify & Continue'
                                    : 'Send Code',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                      ),
                    ),

                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).pop(false),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          color: Color(0xFF94A3B8),
                          fontWeight: FontWeight.w600,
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
    );
  }
}


