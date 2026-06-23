// Driver-facing fare-transparency receipt.
//
// Shows a clear, itemised breakdown of how a single trip's earnings/fee
// are computed: passenger fare → commission → voucher credit → tip →
// driver net. Used from both the Earnings page (per-trip receipt) and
// the Wallet page (per-transaction receipt) so drivers can verify every
// peso of every transaction.

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';

class TripReceiptSheet extends StatelessWidget {
  /// Booking / earning / wallet-transaction record. Any of these shapes
  /// is accepted; missing fields render as `—`.
  final Map<String, dynamic> data;

  /// Title shown at top: "Trip Receipt", "Wallet Transaction", etc.
  final String title;

  const TripReceiptSheet({
    super.key,
    required this.data,
    this.title = 'Trip Receipt',
  });

  static Future<void> show(
    BuildContext context, {
    required Map<String, dynamic> data,
    String title = 'Trip Receipt',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TripReceiptSheet(data: data, title: title),
    );
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  String _formatCurrency(double v) => '₱${v.toStringAsFixed(2)}';

  String _formatDate(DateTime d) {
    final months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final h = d.hour > 12 ? d.hour - 12 : (d.hour == 0 ? 12 : d.hour);
    final ampm = d.hour >= 12 ? 'PM' : 'AM';
    return '${months[d.month - 1]} ${d.day}, ${d.year} • '
        '$h:${d.minute.toString().padLeft(2, '0')} $ampm';
  }

  DateTime? _extractDate() {
    for (final key in const ['completedAt', 'timestamp', 'createdAt']) {
      final v = data[key];
      if (v is Timestamp) return v.toDate();
      if (v is DateTime) return v;
    }
    return null;
  }

  String _extractAddress(dynamic raw) {
    if (raw == null) return 'Unknown';
    if (raw is String) return raw;
    if (raw is Map) {
      final addr = raw['address'] ?? raw['name'] ?? raw['title'];
      if (addr is String && addr.isNotEmpty) return addr;
    }
    return 'Unknown';
  }

  @override
  Widget build(BuildContext context) {
    final fare = _toDouble(
      data['fare'] ?? data['totalFare'] ?? data['originalFare'],
    );
    final originalFare = _toDouble(
      data['originalFare'] ?? data['fare'] ?? data['totalFare'],
    );
    final commissionFee = _toDouble(data['commissionFee']);
    final commissionRate = (data['commissionRate'] ?? '15%').toString();
    final voucherDiscount = _toDouble(data['voucherDiscount']);
    final voucherCode = (data['voucherCode'] ?? '').toString();
    final pointsDiscount = _toDouble(data['pointsDiscount']);
    final referralWalletDiscount = _toDouble(data['referralWalletDiscount']);
    final tip = _toDouble(data['tip'] ?? data['tipAmount']);
    final totalDiscount = voucherDiscount + pointsDiscount + referralWalletDiscount;
    // What the passenger ACTUALLY paid out-of-pocket (after all platform-
    // covered discounts). Falls back to the explicit field, then computes.
    final explicitPassengerPaid = _toDouble(data['passengerPaid']);
    final passengerPaid = explicitPassengerPaid > 0
        ? explicitPassengerPaid
        : (originalFare - totalDiscount).clamp(0.0, originalFare).toDouble();
    final driverEarnings = _toDouble(
      data['driverEarnings'] ?? data['amount'] ?? data['deductedFare'],
    );
    final paymentMethod = (data['paymentMethod'] ?? 'cash').toString();
    final isCash = paymentMethod.toLowerCase() == 'cash';
    final type = (data['type'] ?? 'earning').toString();
    final isFee = type == 'platform_fee' ||
        type == 'commission_fee' ||
        type == 'fee' ||
        type == 'debit';
    final bookingId = (data['bookingId'] ?? data['id'] ?? '').toString();
    final passengerName = (data['passengerName'] ??
            data['userName'] ??
            data['customerName'] ??
            '')
        .toString()
        .trim();
    final passengerPhone = (data['passengerPhone'] ??
            data['userPhone'] ??
            data['customerPhone'] ??
            '')
        .toString()
        .trim();
    final pickup = _extractAddress(data['pickupLocation']);
    final destination = _extractAddress(data['destination']);
    final date = _extractDate();
    final previousBalance = data['previousBalance'];
    final newBalance = data['newBalance'];

    // For platform_fee transactions on cash bookings, the displayed
    // "amount" is the fee deducted, not the driver's earnings. Keep the
    // semantic clear by computing what the driver actually KEEPS:
    //   driverKept = fare - commissionFee + tip
    final computedKept = fare - commissionFee + tip;

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              // Drag handle
              Container(
                width: 44,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E40AF).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.receipt_long_rounded,
                        color: Color(0xFF1E40AF),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          if (date != null)
                            Text(
                              _formatDate(date),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey[600],
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // Body
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  children: [
                    // Big amount card
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isFee
                              ? [const Color(0xFFFEE2E2), const Color(0xFFFECACA)]
                              : [const Color(0xFFDCFCE7), const Color(0xFFBBF7D0)],
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFee ? 'Amount deducted' : 'You earned',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey[800],
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            (isFee ? '-' : '+') +
                                _formatCurrency((isFee
                                        ? commissionFee
                                        : (driverEarnings > 0
                                            ? driverEarnings
                                            : computedKept))
                                    .abs()),
                            style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.8,
                              color: isFee
                                  ? const Color(0xFFB91C1C)
                                  : const Color(0xFF166534),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.7),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isCash
                                          ? Icons.payments_rounded
                                          : Icons.credit_card_rounded,
                                      size: 14,
                                      color: Colors.grey[800],
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      isCash ? 'Cash' : 'Online',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.grey[800],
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
                    const SizedBox(height: 20),

                    // Passenger details
                    if (passengerName.isNotEmpty || passengerPhone.isNotEmpty)
                      _PassengerCard(
                        name: passengerName.isNotEmpty
                            ? passengerName
                            : 'Passenger',
                        phone: passengerPhone,
                      ),
                    if (passengerName.isNotEmpty || passengerPhone.isNotEmpty)
                      const SizedBox(height: 20),

                    // Trip route
                    if (pickup != 'Unknown' || destination != 'Unknown')
                      _RouteCard(pickup: pickup, destination: destination),
                    if (pickup != 'Unknown' || destination != 'Unknown')
                      const SizedBox(height: 20),

                    // Fare breakdown
                    Text(
                      'Fare breakdown',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey[700],
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.grey[50],
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey[200]!),
                      ),
                      child: Column(
                        children: [
                          _ReceiptRow(
                            label: 'Original fare',
                            value: _formatCurrency(originalFare),
                            help:
                                'Computed from base fare + per-km + per-min before any discounts.',
                          ),
                          if (voucherDiscount > 0)
                            _ReceiptRow(
                              label: voucherCode.isNotEmpty
                                  ? 'Voucher discount ($voucherCode)'
                                  : 'Voucher discount',
                              value: '-${_formatCurrency(voucherDiscount)}',
                              valueColor: const Color(0xFFB91C1C),
                              help:
                                  'Covered by the platform — does NOT reduce your earnings.',
                            ),
                          if (pointsDiscount > 0)
                            _ReceiptRow(
                              label: 'Points discount',
                              value: '-${_formatCurrency(pointsDiscount)}',
                              valueColor: const Color(0xFFB91C1C),
                              help:
                                  'Passenger redeemed XICAR points. Platform-covered.',
                            ),
                          if (referralWalletDiscount > 0)
                            _ReceiptRow(
                              label: 'Referral wallet credit',
                              value:
                                  '-${_formatCurrency(referralWalletDiscount)}',
                              valueColor: const Color(0xFFB91C1C),
                              help:
                                  'Passenger used referral credits. Platform-covered.',
                            ),
                          if (totalDiscount > 0) ...[
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            _ReceiptRow(
                              label: 'Passenger paid',
                              value: _formatCurrency(passengerPaid),
                              isBold: true,
                              valueColor: const Color(0xFF1E40AF),
                              help: isCash
                                  ? 'Collect ONLY this amount in cash from the passenger.'
                                  : 'This amount was charged via online payment.',
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                          ],
                          if (tip > 0)
                            _ReceiptRow(
                              label: 'Passenger tip',
                              value: '+${_formatCurrency(tip)}',
                              valueColor: const Color(0xFF166534),
                              help: '100% of the tip goes to you.',
                            ),
                          _ReceiptRow(
                            label: 'XICAR commission ($commissionRate)',
                            value: '-${_formatCurrency(commissionFee)}',
                            valueColor: const Color(0xFFB91C1C),
                            help:
                                'Platform commission on the original fare. Set in admin Fare Settings.',
                          ),
                          const Divider(height: 1, indent: 16, endIndent: 16),
                          _ReceiptRow(
                            label: isFee
                                ? 'Net deducted from wallet'
                                : 'Your net earnings',
                            value: (isFee
                                    ? '-'
                                    : '+') +
                                _formatCurrency(
                                  (isFee
                                          ? commissionFee
                                          : (driverEarnings > 0
                                              ? driverEarnings
                                              : computedKept))
                                      .abs(),
                                ),
                            isBold: true,
                            valueColor: isFee
                                ? const Color(0xFFB91C1C)
                                : const Color(0xFF166534),
                          ),
                        ],
                      ),
                    ),

                    // Big "passenger paid" callout — make it impossible to miss.
                    if (totalDiscount > 0) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: const Color(0xFFFCD34D), width: 1.5),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.local_offer_rounded,
                                size: 20, color: Color(0xFFB45309)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isCash
                                        ? 'Passenger paid you ${_formatCurrency(passengerPaid)} in cash'
                                        : 'Passenger paid ${_formatCurrency(passengerPaid)} online',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF92400E),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'They had a discount of ${_formatCurrency(totalDiscount)}. Your earnings are based on the FULL original fare — XICAR covers the discount.',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      height: 1.35,
                                      color: Color(0xFF78350F),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    if (previousBalance != null && newBalance != null) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Wallet impact',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey[700],
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.grey[50],
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey[200]!),
                        ),
                        child: Column(
                          children: [
                            _ReceiptRow(
                              label: 'Previous balance',
                              value: _formatCurrency(_toDouble(previousBalance)),
                            ),
                            _ReceiptRow(
                              label: 'New balance',
                              value: _formatCurrency(_toDouble(newBalance)),
                              isBold: true,
                            ),
                          ],
                        ),
                      ),
                    ],

                    if (bookingId.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.grey[100],
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.tag_rounded,
                                size: 16, color: Colors.grey[600]),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Booking ID: $bookingId',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.grey[700],
                                  fontFamily: 'monospace',
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: Color(0xFF1E40AF),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isCash
                                  ? 'For cash bookings, you collect the full passenger fare in cash. The XICAR commission is then deducted from your wallet balance so the platform receives its share.'
                                  : 'For online bookings, the passenger pays through the app. We deduct the XICAR commission and credit the remainder to your wallet.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[800],
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PassengerCard extends StatelessWidget {
  final String name;
  final String phone;

  const _PassengerCard({required this.name, required this.phone});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: Color(0xFFEFF6FF),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.person_rounded,
              size: 22,
              color: Color(0xFF2563EB),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Passenger',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
                if (phone.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    phone,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[700],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (phone.isNotEmpty)
            InkWell(
              onTap: () => launchUrl(Uri.parse('tel:$phone')),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Color(0xFF16A34A),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.phone_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  final String pickup;
  final String destination;

  const _RouteCard({required this.pickup, required this.destination});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Column(
        children: [
          _routeRow(
            color: const Color(0xFF16A34A),
            icon: Icons.trip_origin_rounded,
            label: 'Pickup',
            value: pickup,
          ),
          Container(
            margin: const EdgeInsets.only(left: 11, top: 4, bottom: 4),
            width: 2,
            height: 18,
            color: Colors.grey[300],
          ),
          _routeRow(
            color: const Color(0xFFDC2626),
            icon: Icons.place_rounded,
            label: 'Destination',
            value: destination,
          ),
        ],
      ),
    );
  }

  Widget _routeRow({
    required Color color,
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool isBold;
  final String? help;

  const _ReceiptRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.isBold = false,
    this.help,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: isBold ? Colors.black87 : Colors.grey[800],
                    fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (help != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    help!,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey[600],
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? Colors.black87,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }
}
