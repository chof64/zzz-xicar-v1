import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';

class PlaceDiscountResult {
  final bool hasDiscount;
  final double discountAmount; // Actual peso amount to deduct
  final String? placeName;
  final String? discountType; // 'percentage' or 'fixed'
  final double discountValue; // Original value (e.g., 10 for 10%, or 20 for ₱20)

  const PlaceDiscountResult({
    this.hasDiscount = false,
    this.discountAmount = 0.0,
    this.placeName,
    this.discountType,
    this.discountValue = 0.0,
  });
}

class PlaceDiscountService {
  static List<Map<String, dynamic>>? _cachedDiscounts;
  static DateTime? _lastFetchTime;
  static const Duration _cacheDuration = Duration(minutes: 5);

  /// Clear cached discounts
  static void clearCache() {
    _cachedDiscounts = null;
    _lastFetchTime = null;
  }

  /// Fetch active place discounts from Firestore
  static Future<List<Map<String, dynamic>>> _getActiveDiscounts() async {
    if (_cachedDiscounts != null &&
        _lastFetchTime != null &&
        DateTime.now().difference(_lastFetchTime!) < _cacheDuration) {
      return _cachedDiscounts!;
    }

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('PlaceDiscounts')
          .where('isActive', isEqualTo: true)
          .get();

      final items = snapshot.docs.map((doc) {
        return {'id': doc.id, ...doc.data()};
      }).toList();
      // Only cache non-empty results so we re-fetch if discounts are added later
      if (items.isNotEmpty) {
        _cachedDiscounts = items;
        _lastFetchTime = DateTime.now();
      } else {
        _cachedDiscounts = null;
        _lastFetchTime = null;
      }
      return items;
    } catch (e) {
      return [];
    }
  }

  /// Calculate distance between two coordinates in meters
  static double _distanceInMeters(double lat1, double lng1, double lat2, double lng2) {
    const double earthRadius = 6371000; // meters
    double lat1Rad = lat1 * math.pi / 180;
    double lat2Rad = lat2 * math.pi / 180;
    double deltaLat = (lat2 - lat1) * math.pi / 180;
    double deltaLng = (lng2 - lng1) * math.pi / 180;

    double a = math.sin(deltaLat / 2) * math.sin(deltaLat / 2) +
        math.cos(lat1Rad) * math.cos(lat2Rad) *
        math.sin(deltaLng / 2) * math.sin(deltaLng / 2);

    double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadius * c;
  }

  /// Check if a destination qualifies for any place discount
  /// Returns the best (highest) discount if multiple match
  static Future<PlaceDiscountResult> checkDestination({
    required double destLat,
    required double destLng,
    required double fareAmount, // The fare to calculate percentage discount against
  }) async {
    final discounts = await _getActiveDiscounts();
    if (discounts.isEmpty) return const PlaceDiscountResult();

    PlaceDiscountResult? bestDiscount;
    double bestAmount = 0;

    for (final d in discounts) {
      final double lat = (d['latitude'] ?? 0).toDouble();
      final double lng = (d['longitude'] ?? 0).toDouble();
      final double radius = (d['radiusMeters'] ?? 500).toDouble();
      final String type = d['discountType'] ?? 'percentage';
      final double value = (d['discountValue'] ?? 0).toDouble();
      final String name = d['name'] ?? 'Place Discount';

      final distance = _distanceInMeters(destLat, destLng, lat, lng);

      if (distance <= radius) {
        double amount;
        if (type == 'percentage') {
          amount = fareAmount * (value / 100.0);
        } else {
          amount = value;
        }

        // Ensure discount doesn't exceed fare
        if (amount > fareAmount) amount = fareAmount;

        if (amount > bestAmount) {
          bestAmount = amount;
          bestDiscount = PlaceDiscountResult(
            hasDiscount: true,
            discountAmount: amount,
            placeName: name,
            discountType: type,
            discountValue: value,
          );
        }
      }
    }

    return bestDiscount ?? const PlaceDiscountResult();
  }
}
