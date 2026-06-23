import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../../services/voucher_service.dart';

class VouchersScreen extends StatefulWidget {
  final List<VoucherResult> currentlySelected;
  
  const VouchersScreen({
    super.key,
    this.currentlySelected = const [],
  });

  @override
  State<VouchersScreen> createState() => _VouchersScreenState();
}

class _VouchersScreenState extends State<VouchersScreen> with SingleTickerProviderStateMixin {
  final VoucherService _voucherService = VoucherService();
  final TextEditingController _promoCodeController = TextEditingController();
  
  List<Map<String, dynamic>> _availableVouchers = [];
  List<VoucherResult> _selectedVouchers = [];
  Set<String> _appliedVoucherIds = {}; // Track which selected vouchers are "applied"
  Set<String> _expiredVoucherIds = {}; // Track which selected vouchers are expired/invalid
  bool _isLoading = true;
  bool _isApplyingCode = false;
  String? _promoError;
  String? _promoSuccess;
  
  late AnimationController _animController;
  
  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _selectedVouchers = List.from(widget.currentlySelected);
    // By default, all selected vouchers are applied
    _appliedVoucherIds = _selectedVouchers
        .where((v) => v.voucherId != null)
        .map((v) => v.voucherId!)
        .toSet();
    _loadSavedAppliedState();
    _loadVouchers();
  }
  
  @override
  void dispose() {
    _promoCodeController.dispose();
    _animController.dispose();
    super.dispose();
  }
  
  Future<void> _loadVouchers() async {
    setState(() => _isLoading = true);
    try {
      final vouchers = await _voucherService.getActiveVouchers();
      
      // Also load first-ride discount as an available voucher
      final firstRideDiscount = await _voucherService.getFirstRideDiscount(99999);
      if (firstRideDiscount != null && firstRideDiscount.isValid && firstRideDiscount.voucher != null) {
        vouchers.add(firstRideDiscount.voucher!);
      }

      // Re-validate all selected vouchers to detect expired/invalid ones
      final expiredIds = <String>{};
      for (final v in _selectedVouchers) {
        final code = v.voucher?['code'] as String?;
        if (code != null && code.isNotEmpty) {
          final result = await _voucherService.validateVoucher(code, 99999);
          if (!result.isValid && v.voucherId != null) {
            expiredIds.add(v.voucherId!);
          }
        }
      }
      
      setState(() {
        _availableVouchers = vouchers;
        _expiredVoucherIds = expiredIds;
        // Auto-unapply expired vouchers
        _appliedVoucherIds.removeAll(expiredIds);
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }
  
  bool _isVoucherSelected(Map<String, dynamic> voucher) {
    return _selectedVouchers.any((v) => 
      v.voucherId == voucher['id'] || 
      (v.voucher?['code'] != null && v.voucher!['code'] == voucher['code'])
    );
  }
  
  void _toggleVoucher(Map<String, dynamic> voucher) {
    setState(() {
      if (_isVoucherSelected(voucher)) {
        _selectedVouchers.removeWhere((v) => 
          v.voucherId == voucher['id'] || 
          (v.voucher?['code'] != null && v.voucher!['code'] == voucher['code'])
        );
        // Also remove from applied set
        final id = voucher['id'] as String?;
        if (id != null) _appliedVoucherIds.remove(id);
      } else {
        // Create a VoucherResult from the voucher data
        final discountType = voucher['discountType'] as String? ?? 'percentage';
        final discountValue = (voucher['discountValue'] as num?)?.toDouble() ?? 0;
        final maximumDiscount = (voucher['maximumDiscount'] as num?)?.toDouble();
        final minimumAmount = (voucher['minimumAmount'] as num?)?.toDouble();
        final voucherId = voucher['id'] as String;
        
        _selectedVouchers.add(VoucherResult.valid(
          voucherId: voucherId,
          title: voucher['title'] as String? ?? 'Discount',
          discountType: discountType,
          discountValue: discountValue,
          discountAmount: 0, // Will be calculated when fare is known
          message: 'Selected',
          voucher: voucher,
          maximumDiscount: maximumDiscount,
          minimumAmount: minimumAmount,
        ));
        // Auto-apply when selecting
        _appliedVoucherIds.add(voucherId);
      }
    });
    _saveSelectedVouchers();
  }

  /// Toggle a selected voucher between applied/unapplied
  void _toggleAppliedState(VoucherResult voucher) {
    if (voucher.voucherId == null) return;
    // Don't allow toggling expired vouchers
    if (_expiredVoucherIds.contains(voucher.voucherId)) return;
    setState(() {
      if (_appliedVoucherIds.contains(voucher.voucherId)) {
        _appliedVoucherIds.remove(voucher.voucherId);
      } else {
        _appliedVoucherIds.add(voucher.voucherId!);
      }
    });
    _saveSelectedVouchers();
  }

  /// Load saved applied/unapplied state from SharedPreferences
  Future<void> _loadSavedAppliedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedApplied = prefs.getStringList('applied_voucher_ids');
      if (savedApplied != null) {
        setState(() {
          // Only keep IDs that are actually in _selectedVouchers
          _appliedVoucherIds = savedApplied
              .where((id) => _selectedVouchers.any((v) => v.voucherId == id))
              .toSet();
        });
      }
    } catch (e) {
    }
  }

  /// Sanitize a map for JSON serialization (convert Timestamps to strings)
  Map<String, dynamic> _sanitizeForJson(Map<String, dynamic> data) {
    final result = <String, dynamic>{};
    for (final entry in data.entries) {
      final value = entry.value;
      if (value is Timestamp) {
        result[entry.key] = value.toDate().toIso8601String();
      } else if (value is DateTime) {
        result[entry.key] = value.toIso8601String();
      } else if (value is Map) {
        result[entry.key] = _sanitizeForJson(Map<String, dynamic>.from(value));
      } else if (value is List) {
        result[entry.key] = value.map((item) {
          if (item is Map) return _sanitizeForJson(Map<String, dynamic>.from(item));
          if (item is Timestamp) return item.toDate().toIso8601String();
          return item;
        }).toList();
      } else {
        result[entry.key] = value;
      }
    }
    return result;
  }
  
  Future<void> _saveSelectedVouchers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final voucherData = _selectedVouchers.map((v) {
        final voucherMap = v.voucher != null ? _sanitizeForJson(Map<String, dynamic>.from(v.voucher!)) : null;
        return {
          'voucherId': v.voucherId,
          'title': v.title,
          'discountType': v.discountType,
          'discountValue': v.discountValue,
          'maximumDiscount': v.maximumDiscount,
          'minimumAmount': v.minimumAmount,
          'voucher': voucherMap,
        };
      }).toList();
      await prefs.setString('selected_vouchers', jsonEncode(voucherData));
      // Also save applied state separately
      await prefs.setStringList('applied_voucher_ids', _appliedVoucherIds.toList());
    } catch (e) {
    }
  }

  Future<void> _applyPromoCode() async {
    final code = _promoCodeController.text.trim();
    if (code.isEmpty) {
      setState(() {
        _promoError = 'Please enter a promo code';
        _promoSuccess = null;
      });
      return;
    }
    
    // Check if already selected
    if (_selectedVouchers.any((v) => v.voucher?['code']?.toString().toUpperCase() == code.toUpperCase())) {
      setState(() {
        _promoError = 'This promo code is already selected';
        _promoSuccess = null;
      });
      return;
    }
    
    setState(() {
      _isApplyingCode = true;
      _promoError = null;
      _promoSuccess = null;
    });
    
    // Use a dummy fare of 0 for validation (discount will be recalculated with actual fare)
    final result = await _voucherService.validateVoucher(code, 99999);
    
    setState(() {
      _isApplyingCode = false;
      if (result.isValid) {
        _selectedVouchers.add(result);
        // Auto-apply the promo code when added  
        if (result.voucherId != null) {
          _appliedVoucherIds.add(result.voucherId!);
        }
        _promoCodeController.clear();
        _promoSuccess = '${result.title} added!';
        _promoError = null;
        _saveSelectedVouchers();
        // Also reload vouchers list to reflect any changes
        _loadVouchers();
      } else {
        _promoError = result.message;
        _promoSuccess = null;
      }
    });
  }

  void _removeSelectedVoucher(VoucherResult voucher) {
    setState(() {
      _selectedVouchers.removeWhere((v) => 
        v.voucherId == voucher.voucherId
      );
      if (voucher.voucherId != null) {
        _appliedVoucherIds.remove(voucher.voucherId);
      }
    });
    _saveSelectedVouchers();
  }

  String _formatDiscount(Map<String, dynamic> voucher) {
    final discountType = voucher['discountType'] as String? ?? 'percentage';
    final discountValue = (voucher['discountValue'] as num?)?.toDouble() ?? 0;
    final maximumDiscount = (voucher['maximumDiscount'] as num?)?.toDouble();
    
    if (discountType == 'percentage') {
      final maxStr = maximumDiscount != null && maximumDiscount > 0 
          ? ' (max ₱${maximumDiscount.toStringAsFixed(0)})' 
          : '';
      return '${discountValue.toStringAsFixed(0)}% OFF$maxStr';
    } else {
      return '₱${discountValue.toStringAsFixed(0)} OFF';
    }
  }
  
  String _formatExpiry(Map<String, dynamic> voucher) {
    final endDate = voucher['endDate'] as Timestamp?;
    if (endDate == null) return 'No expiry';
    final date = endDate.toDate();
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return 'Valid until ${months[date.month - 1]} ${date.day}, ${date.year}';
  }
  
  String _formatMinimum(Map<String, dynamic> voucher) {
    final min = (voucher['minimumAmount'] as num?)?.toDouble() ?? 0;
    if (min <= 0) return 'No minimum fare';
    return 'Min. fare ₱${min.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        // Only return applied vouchers (exclude expired)
        final appliedVouchers = _selectedVouchers
            .where((v) => _appliedVoucherIds.contains(v.voucherId) && !_expiredVoucherIds.contains(v.voucherId))
            .toList();
        Navigator.pop(context, appliedVouchers);
        return false;
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back_ios, color: Colors.black87, size: 20),
            onPressed: () {
              final appliedVouchers = _selectedVouchers
                  .where((v) => _appliedVoucherIds.contains(v.voucherId) && !_expiredVoucherIds.contains(v.voucherId))
                  .toList();
              Navigator.pop(context, appliedVouchers);
            },
          ),
          title: Text(
            'Vouchers & Promos',
            style: TextStyle(
              color: Colors.black87,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          centerTitle: true,
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Container(
              color: Colors.grey[200],
              height: 1,
            ),
          ),
        ),
        body: _isLoading
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(
                      color: Colors.orange,
                      strokeWidth: 3,
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Loading vouchers...',
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: _loadVouchers,
                color: Colors.orange,
                child: SingleChildScrollView(
                  physics: AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Promo Code Input Section
                      _buildPromoCodeSection(),
                      
                      SizedBox(height: 20),
                      
                      // Selected Vouchers Summary
                      if (_selectedVouchers.isNotEmpty) ...[
                        _buildSelectedSummary(),
                        SizedBox(height: 20),
                      ],
                      
                      // Available Vouchers
                      _buildAvailableVouchers(),
                      
                      SizedBox(height: 100), // Bottom padding
                    ],
                  ),
                ),
              ),
        // Floating confirm button
        bottomNavigationBar: _selectedVouchers.isNotEmpty
            ? Container(
                padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.08),
                      blurRadius: 10,
                      offset: Offset(0, -4),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  child: ElevatedButton(
                    onPressed: () {
                      final appliedVouchers = _selectedVouchers
                          .where((v) => _appliedVoucherIds.contains(v.voucherId) && !_expiredVoucherIds.contains(v.voucherId))
                          .toList();
                      Navigator.pop(context, appliedVouchers);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.check_circle, size: 20),
                        SizedBox(width: 8),
                        Text(
                          '${_appliedVoucherIds.length} Voucher${_appliedVoucherIds.length != 1 ? 's' : ''} Applied',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildPromoCodeSection() {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange[50],
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.confirmation_number, color: Colors.orange[700], size: 20),
              ),
              SizedBox(width: 12),
              Text(
                'Enter Promo Code',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
          SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _promoCodeController,
                  textCapitalization: TextCapitalization.characters,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.5,
                  ),
                  decoration: InputDecoration(
                    hintText: 'e.g. XICAR50',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[400],
                      fontWeight: FontWeight.w400,
                      letterSpacing: 1,
                    ),
                    filled: true,
                    fillColor: Color(0xFFF5F7FA),
                    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.orange, width: 1.5),
                    ),
                    prefixIcon: Icon(Icons.local_offer, color: Colors.grey[400], size: 20),
                  ),
                  onChanged: (_) {
                    if (_promoError != null || _promoSuccess != null) {
                      setState(() {
                        _promoError = null;
                        _promoSuccess = null;
                      });
                    }
                  },
                  onSubmitted: (_) => _applyPromoCode(),
                ),
              ),
              SizedBox(width: 10),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _isApplyingCode ? null : _applyPromoCode,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                    padding: EdgeInsets.symmetric(horizontal: 20),
                  ),
                  child: _isApplyingCode
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Apply',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
          ),
          if (_promoError != null) ...[
            SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.error_outline, color: Colors.red[400], size: 14),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _promoError!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.red[400],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (_promoSuccess != null) ...[
            SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green[600], size: 14),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _promoSuccess!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.green[600],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSelectedSummary() {
    final appliedCount = _selectedVouchers.where((v) => _appliedVoucherIds.contains(v.voucherId)).length;
    
    return Container(
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.green[50]!, Colors.green[100]!.withOpacity(0.5)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.green[200]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green[600], size: 20),
              SizedBox(width: 8),
              Text(
                'My Vouchers',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.green[800],
                ),
              ),
              Spacer(),
              Text(
                '$appliedCount applied',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.green[600],
                ),
              ),
            ],
          ),
          SizedBox(height: 6),
          Text(
            'Tap to apply or unapply • Swipe left to remove',
            style: TextStyle(
              fontSize: 11,
              color: Colors.green[400],
              fontStyle: FontStyle.italic,
            ),
          ),
          SizedBox(height: 10),
          ..._selectedVouchers.map((v) {
            final isApplied = _appliedVoucherIds.contains(v.voucherId);
            final isExpired = _expiredVoucherIds.contains(v.voucherId);
            return Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Dismissible(
                key: Key(v.voucherId ?? v.title ?? ''),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: EdgeInsets.only(right: 16),
                  decoration: BoxDecoration(
                    color: Colors.red[400],
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.delete, color: Colors.white, size: 20),
                ),
                onDismissed: (_) => _removeSelectedVoucher(v),
                child: GestureDetector(
                  onTap: isExpired ? null : () => _toggleAppliedState(v),
                  child: AnimatedContainer(
                    duration: Duration(milliseconds: 200),
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isExpired ? Colors.red[50] : (isApplied ? Colors.white : Colors.grey[50]),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isExpired ? Colors.red[300]! : (isApplied ? Colors.green[300]! : Colors.grey[300]!),
                        width: isExpired ? 1.5 : (isApplied ? 1.5 : 1),
                      ),
                    ),
                    child: Row(
                      children: [
                        // Applied/unapplied/expired indicator
                        if (isExpired)
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: Colors.red[100],
                              border: Border.all(color: Colors.red[400]!, width: 2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Icon(Icons.close, color: Colors.red[600], size: 16),
                          )
                        else
                          AnimatedContainer(
                            duration: Duration(milliseconds: 200),
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: isApplied ? Colors.green[500] : Colors.transparent,
                              border: Border.all(
                                color: isApplied ? Colors.green[500]! : Colors.grey[400]!,
                                width: 2,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: isApplied
                                ? Icon(Icons.check, color: Colors.white, size: 16)
                                : null,
                          ),
                        SizedBox(width: 10),
                        Icon(
                          v.voucher?['isFirstRideDiscount'] == true
                              ? Icons.celebration
                              : v.voucher?['autoApply'] == true
                                  ? Icons.auto_awesome
                                  : Icons.local_offer,
                          color: isExpired ? Colors.red[400] : (isApplied ? Colors.green[600] : Colors.grey[400]),
                          size: 16,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.title ?? 'Voucher',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isExpired ? Colors.red[700] : (isApplied ? Colors.green[800] : Colors.grey[500]),
                                  decoration: isExpired || !isApplied ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              Text(
                                isExpired
                                    ? 'This voucher is no longer valid'
                                    : v.discountType == 'percentage'
                                        ? '${v.discountValue?.toStringAsFixed(0)}% off${v.maximumDiscount != null && v.maximumDiscount! > 0 ? ' (max ₱${v.maximumDiscount!.toStringAsFixed(0)})' : ''}'
                                        : '₱${v.discountValue?.toStringAsFixed(0)} off',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: isExpired ? Colors.red[400] : (isApplied ? Colors.green[600] : Colors.grey[400]),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Status label + trash icon for expired
                        if (isExpired) ...[
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.red[100],
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Expired',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: Colors.red[700],
                              ),
                            ),
                          ),
                          SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => _removeSelectedVoucher(v),
                            child: Container(
                              padding: EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.red[50],
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(Icons.delete_outline, color: Colors.red[600], size: 18),
                            ),
                          ),
                        ] else
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: isApplied ? Colors.green[50] : Colors.grey[100],
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isApplied ? 'Applied' : 'Not Applied',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: isApplied ? Colors.green[700] : Colors.grey[500],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAvailableVouchers() {
    // Filter out vouchers that require a code (those are for promo code entry only)
    final displayVouchers = _availableVouchers.where((v) {
      final code = v['code'] as String?;
      // Show vouchers that are auto-apply or don't have a code requirement
      return code == null || code.isEmpty || (v['autoApply'] == true);
    }).toList();
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Available Vouchers',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.black87,
              ),
            ),
            SizedBox(width: 8),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.orange[50],
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${displayVouchers.length}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.orange[700],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 12),
        if (displayVouchers.isEmpty)
          _buildEmptyState()
        else
          ...displayVouchers.map((voucher) => Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: _buildVoucherCard(voucher),
          )),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey[100],
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.local_offer_outlined, color: Colors.grey[400], size: 36),
          ),
          SizedBox(height: 16),
          Text(
            'No Available Vouchers',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.grey[700],
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Enter a promo code above to add discounts to your rides',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Colors.grey[500],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoucherCard(Map<String, dynamic> voucher) {
    final isSelected = _isVoucherSelected(voucher);
    final discountType = voucher['discountType'] as String? ?? 'percentage';
    final discountValue = (voucher['discountValue'] as num?)?.toDouble() ?? 0;
    final title = voucher['title'] as String? ?? 'Discount';
    final description = voucher['description'] as String?;
    
    return GestureDetector(
      onTap: () => _toggleVoucher(voucher),
      child: AnimatedContainer(
        duration: Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? Colors.green[400]! : Colors.grey[200]!,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected 
                  ? Colors.green.withOpacity(0.1) 
                  : Colors.black.withOpacity(0.04),
              blurRadius: isSelected ? 12 : 8,
              offset: Offset(0, isSelected ? 4 : 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Discount badge
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isSelected
                            ? [Colors.green[400]!, Colors.green[600]!]
                            : [Colors.orange[400]!, Colors.orange[600]!],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (discountType == 'percentage') ...[
                          Text(
                            '${discountValue.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              height: 1,
                            ),
                          ),
                          Text(
                            'OFF',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white.withOpacity(0.9),
                              height: 1.2,
                            ),
                          ),
                        ] else ...[
                          Text(
                            '₱${discountValue.toStringAsFixed(0)}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              height: 1,
                            ),
                          ),
                          Text(
                            'OFF',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white.withOpacity(0.9),
                              height: 1.2,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: 12),
                  // Voucher info
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.black87,
                          ),
                        ),
                        SizedBox(height: 4),
                        if (description != null && description.isNotEmpty) ...[
                          Text(
                            description,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: 6),
                        ],
                        Row(
                          children: [
                            _buildInfoChip(Icons.timer_outlined, _formatExpiry(voucher)),
                          ],
                        ),
                        SizedBox(height: 4),
                        Row(
                          children: [
                            _buildInfoChip(Icons.payments_outlined, _formatMinimum(voucher)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Selection indicator
                  AnimatedContainer(
                    duration: Duration(milliseconds: 200),
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.green[500] : Colors.transparent,
                      border: Border.all(
                        color: isSelected ? Colors.green[500]! : Colors.grey[300]!,
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: isSelected
                        ? Icon(Icons.check, color: Colors.white, size: 18)
                        : null,
                  ),
                ],
              ),
            ),
            // Bottom accent bar
            Container(
              height: 4,
              decoration: BoxDecoration(
                color: isSelected ? Colors.green[400] : Colors.orange[200],
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoChip(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: Colors.grey[500]),
        SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11,
              color: Colors.grey[500],
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
