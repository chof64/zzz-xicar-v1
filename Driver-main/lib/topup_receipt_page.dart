import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class TopUpReceiptPage extends StatelessWidget {
  final double amount;
  final String orderId;
  final String method;
  final DateTime date;

  const TopUpReceiptPage({
    super.key,
    required this.amount,
    required this.orderId,
    required this.method,
    required this.date,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 40),
            // Success icon
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_circle_rounded, color: Colors.green.shade600, size: 60),
            ),
            const SizedBox(height: 16),
            const Text(
              'Top-up Successful',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF1A1A2E)),
            ),
            const SizedBox(height: 6),
            Text(
              'Your wallet has been credited',
              style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 30),

            // Amount
            Text(
              '₱${amount.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: Color(0xFF1A1A2E)),
            ),
            const SizedBox(height: 30),

            // Receipt card
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: const Offset(0, 2)),
                  ],
                ),
                child: Column(
                  children: [
                    _receiptRow('Transaction ID', _shortenOrderId(orderId)),
                    _divider(),
                    _receiptRow('Payment Method', _formatMethod(method)),
                    _divider(),
                    _receiptRow('Date', DateFormat('MMM dd, yyyy').format(date)),
                    _divider(),
                    _receiptRow('Time', DateFormat('hh:mm a').format(date)),
                    _divider(),
                    _receiptRow('Status', 'Completed', valueColor: Colors.green.shade600),
                  ],
                ),
              ),
            ),

            const Spacer(),

            // Done button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1A1A2E),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: const Text('Done', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _receiptRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 14, color: Colors.grey.shade600)),
          Flexible(
            child: Text(
              value,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: valueColor ?? const Color(0xFF1A1A2E)),
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider() {
    return Divider(height: 1, thickness: 0.5, color: Colors.grey.shade200, indent: 20, endIndent: 20);
  }

  String _shortenOrderId(String id) {
    // Show last segment after last underscore for readability
    final parts = id.split('_');
    if (parts.length >= 3) {
      return '...${parts.last.length > 10 ? parts.last.substring(parts.last.length - 10) : parts.last}';
    }
    return id.length > 15 ? '...${id.substring(id.length - 15)}' : id;
  }

  String _formatMethod(String method) {
    switch (method.toUpperCase()) {
      case 'GCASH':
        return 'GCash';
      case 'PAYMAYA':
      case 'MAYA':
        return 'Maya';
      case 'CARD':
        return 'Credit/Debit Card';
      default:
        return method.isNotEmpty ? method : 'E-Wallet';
    }
  }
}
