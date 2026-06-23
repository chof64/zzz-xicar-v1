import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

class FareSettingsService {
  FareSettingsService._();

  static const double defaultDriverCommissionRate = 0.15;
  static double? _cachedDriverCommissionRate;
  static DateTime? _cacheTime;
  static const Duration _cacheDuration = Duration(minutes: 10);

  static Future<double> getDriverCommissionRate({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _cachedDriverCommissionRate != null &&
        _cacheTime != null) {
      if (DateTime.now().difference(_cacheTime!) < _cacheDuration) {
        debugPrint(
          '[FARE_SETTINGS] Driver commission from cache: '
          '${commissionLabel(_cachedDriverCommissionRate!)} '
          '(${_cachedDriverCommissionRate!})',
        );
        return _cachedDriverCommissionRate!;
      }
    }

    try {
      final snap = await FirebaseFirestore.instance
          .collection('FareSettings')
          .doc('Fare_Settings')
          .get();

      final data = snap.data();
      final rawValue =
          data?['driverCommissionRate'] ??
          data?['commissionRate'] ??
          data?['driverCommission'] ??
          data?['platformCommissionRate'];
      final parsed = normalizeCommissionRate(rawValue);

      _cachedDriverCommissionRate = parsed;
      _cacheTime = DateTime.now();
      debugPrint(
        '[FARE_SETTINGS] Driver commission fetched from Firestore '
        'FareSettings/Fare_Settings: raw=$rawValue, '
        'normalized=${commissionLabel(parsed)} ($parsed)',
      );
      return parsed;
    } catch (_) {
      final fallback =
          _cachedDriverCommissionRate ?? defaultDriverCommissionRate;
      debugPrint(
        '[FARE_SETTINGS] Failed to fetch driver commission. '
        'Using fallback: ${commissionLabel(fallback)} ($fallback)',
      );
      return fallback;
    }
  }

  static double normalizeCommissionRate(dynamic value) {
    final number = value is num
        ? value.toDouble()
        : double.tryParse(value?.toString() ?? '');
    if (number == null || number < 0) return defaultDriverCommissionRate;

    // Admin pages sometimes save percentages as 15 instead of 0.15.
    if (number > 1 && number <= 100) return number / 100;
    if (number <= 1) return number;
    return defaultDriverCommissionRate;
  }

  static String commissionLabel(double rate) {
    final percent = rate * 100;
    return percent == percent.roundToDouble()
        ? '${percent.toStringAsFixed(0)}%'
        : '${percent.toStringAsFixed(2)}%';
  }
}
