import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart'; // ELLIECODE — debugPrint for fare logs

class FareCalculationService {
  // Cached fare settings to avoid frequent Firebase reads
  static Map<String, dynamic>? _cachedSettings;
  static DateTime? _lastFetchTime;
  static const Duration _cacheDuration = Duration(minutes: 1); // Cache for 1 minute
  
  // Default values (fallback if Firebase is unreachable)
  static const double _defaultBaseFare = 50.0;
  static const double _defaultPerKmRate = 13.5;
  static const double _defaultPerMinRate = 2.0;
  static const double _defaultBookingFeeAmount = 0.10; // 10% booking/commission fee
  static const String _defaultBookingFeeType = 'percentage'; // 'percentage' or 'fixed'
  static const double _defaultTimeDeductionPercent = 20.0;
  static const double _defaultDistanceDeductionPercent = 10.0;
  static const double _defaultDriverCommissionRate = 0.05; // 5% deducted from driver
  static const double _defaultMinimumFare = 50.0;
  
  /// Fetch fare settings from Firebase
  static Future<Map<String, dynamic>> _getFareSettings() async {
    // Return cached settings if still valid
    if (_cachedSettings != null && 
        _lastFetchTime != null && 
        DateTime.now().difference(_lastFetchTime!) < _cacheDuration) {
      return _cachedSettings!;
    }
    
    try {
      final doc = await FirebaseFirestore.instance
          .collection('FareSettings')
          .doc('Fare_Settings')
          .get();
      
      if (doc.exists && doc.data() != null) {
        _cachedSettings = doc.data()!;
        _lastFetchTime = DateTime.now();
        return _cachedSettings!;
      } else {
      }
    } catch (e) {
    }
    
    // Return default values if fetch fails
    return {
      'baseFare': _defaultBaseFare,
      'perKilometer': _defaultPerKmRate,
      'perMinute': _defaultPerMinRate,
      'bookingFee': _defaultBookingFeeAmount,
      'bookingFeeType': _defaultBookingFeeType,
      'timeDeductionPercent': _defaultTimeDeductionPercent,
      'distanceDeductionPercent': _defaultDistanceDeductionPercent,
      'driverCommissionRate': _defaultDriverCommissionRate,
      'commissionType': 'percentage',
      'minimumFare': _defaultMinimumFare,
    };
  }
  
  /// Clear cached settings (useful for testing or forcing refresh)
  static void clearCache() {
    _cachedSettings = null;
    _lastFetchTime = null;
  }
  
  /// Calculate comprehensive fare based on distance, estimated time, and all fees
  /// Returns the base fare (before commissions)
  static Future<FareBreakdown> calculateFare({
    required double pickupLat,
    required double pickupLng,
    required double destLat,
    required double destLng,
    String? tollLocation, // Optional toll location for variable toll fees
    double? actualDistanceKm, // Optional: Use actual road distance from Directions API instead of Haversine
    double geofenceMultiplier = 1.0, // Geofence fare multiplier (e.g., 2.0 for out-of-town)
    String? geofenceName, // Name of matched geofence for display
    String? geofenceType, // Type of geofence (out_of_town, etc.)
  }) async {
    // Fetch fare settings from Firebase (with caching)
    final fareSettings = await _getFareSettings();
    
    final double baseFare = (fareSettings['baseFare'] ?? _defaultBaseFare).toDouble();
    final double perKmRate = (fareSettings['perKilometer'] ?? _defaultPerKmRate).toDouble();
    final double perMinRate = (fareSettings['perMinute'] ?? _defaultPerMinRate).toDouble();
    final double bookingFeeAmount = (fareSettings['bookingFee'] ?? _defaultBookingFeeAmount).toDouble();
    final String bookingFeeType = (fareSettings['bookingFeeType'] ?? _defaultBookingFeeType).toString();
    final double timeDeductionPercent = (fareSettings['timeDeductionPercent'] ?? _defaultTimeDeductionPercent).toDouble();
    final double distanceDeductionPercent = (fareSettings['distanceDeductionPercent'] ?? _defaultDistanceDeductionPercent).toDouble();
    final double commissionRate = (fareSettings['driverCommissionRate'] ?? _defaultDriverCommissionRate).toDouble();
    final String commissionType = (fareSettings['commissionType'] ?? 'percentage').toString();
    final double minFare = (fareSettings['minimumFare'] ?? _defaultMinimumFare).toDouble();
    
    // Nighttime discount settings (dynamic from Firestore)
    final bool nighttimeDiscountEnabled = (fareSettings['nighttimeDiscountEnabled'] ?? true) == true;
    final double nighttimeDiscountPercent = (fareSettings['nighttimeDiscountPercent'] ?? 5).toDouble();
    final int nighttimeStartHour = (fareSettings['nighttimeStartHour'] ?? 21).toInt();
    final int nighttimeEndHour = (fareSettings['nighttimeEndHour'] ?? 6).toInt();

    // ELLIECODE — log the fare settings loaded from admin (FareSettings/Fare_Settings).
    debugPrint('[FARE_SETTINGS] base=$baseFare perKm=$perKmRate perMin=$perMinRate '
        '| timeDeduction=$timeDeductionPercent% distanceDeduction=$distanceDeductionPercent% '
        '| nighttimeEnabled=$nighttimeDiscountEnabled nighttime=$nighttimeDiscountPercent% '
        '(${nighttimeStartHour}h-${nighttimeEndHour}h) '
        '| commission=$commissionRate ($commissionType) minFare=$minFare');
    
    
    // Calculate distance - use actual road distance if provided, otherwise Haversine
    double distanceKm = actualDistanceKm ?? _calculateDistance(pickupLat, pickupLng, destLat, destLng);
    
    // Calculate estimated time (assuming average speed of 25 km/h in urban traffic)
    double estimatedTimeMinutes = (distanceKm / 25.0) * 60.0;
    
    // ── Driver-side deductions ────────────────────────────────────────────
    // distanceDeductionPercent / timeDeductionPercent / the nighttime discount
    // model the fact that the DRIVER is not paid for 100% of the metered
    // distance & time. They must NEVER reduce what the passenger pays — the
    // passenger always pays the straight metered rate
    // (baseFare + perKm·km + perMin·min). Applying them to the passenger fare
    // is what made fares come out "too low".
    double distanceMultiplier = 1.0 - (distanceDeductionPercent / 100.0);
    double timeMultiplier = 1.0 - (timeDeductionPercent / 100.0);

    final now = DateTime.now();
    final hour = now.hour;
    final bool isNighttime = nighttimeDiscountEnabled && (nighttimeStartHour > nighttimeEndHour
        ? (hour >= nighttimeStartHour || hour < nighttimeEndHour)   // e.g. 21-6 wraps midnight
        : (hour >= nighttimeStartHour && hour < nighttimeEndHour)); // e.g. 22-5 no wrap
    if (isNighttime) {
      final nighttimeFactor = 1.0 - (nighttimeDiscountPercent / 100.0);
      distanceMultiplier *= nighttimeFactor;
      timeMultiplier *= nighttimeFactor;
    }

    double discountedDistanceKm = distanceKm * distanceMultiplier;
    double discountedTimeMinutes = estimatedTimeMinutes * timeMultiplier;

    // Calculate toll fee based on location (variable)
    double tollFee = _calculateTollFee(distanceKm, tollLocation);

    final double baseFareAmount = baseFare;

    // ── PASSENGER fare ────────────────────────────────────────────────────
    //   elliecode — Dont touch this shit. Deductions + the nighttime discount
    //   apply ONLY to the DISTANCE & TIME charges, NEVER the base fare:
    //     • distanceDeductionPercent  → reduces the distance charge
    //     • timeDeductionPercent      → reduces the time charge
    //     • nighttimeDiscountPercent  → reduces BOTH during night hours
    //   (The old code multiplied the whole subtotal incl. base fare, which is
    //   why it looked like it "deducted the full fare", and nighttime never
    //   touched the passenger at all.)
    double userDistanceCharge = (distanceKm * perKmRate) *
        (1.0 - (distanceDeductionPercent / 100.0)).clamp(0.0, 1.0);
    double userTimeCharge = (estimatedTimeMinutes * perMinRate) *
        (1.0 - (timeDeductionPercent / 100.0)).clamp(0.0, 1.0);

    double nighttimeDiscountAmount = 0.0;
    if (isNighttime) {
      final double nf = (1.0 - (nighttimeDiscountPercent / 100.0)).clamp(0.0, 1.0);
      final double beforeNight = userDistanceCharge + userTimeCharge;
      userDistanceCharge *= nf;
      userTimeCharge *= nf;
      nighttimeDiscountAmount = beforeNight - (userDistanceCharge + userTimeCharge);
    }

    double userBaseTotal =
        baseFareAmount + userDistanceCharge + userTimeCharge + tollFee;
    if (userBaseTotal < minFare) userBaseTotal = minFare;
    final double userBaseBeforeMultiplier = userBaseTotal;
    if (geofenceMultiplier > 1.0) {
      userBaseTotal = userBaseTotal * geofenceMultiplier;
    }
    final double userFare = userBaseTotal;

    // ── DRIVER payout: deducted distance/time, then commission ────────────
    final double driverDistanceCharge = discountedDistanceKm * perKmRate;
    final double driverTimeCharge = discountedTimeMinutes * perMinRate;
    double driverBaseTotal =
        baseFareAmount + driverDistanceCharge + driverTimeCharge + tollFee;
    if (driverBaseTotal < minFare) driverBaseTotal = minFare;
    if (geofenceMultiplier > 1.0) {
      driverBaseTotal = driverBaseTotal * geofenceMultiplier;
    }

    double driverCommission;
    if (commissionType == 'fixed') {
      driverCommission = commissionRate; // fixed PHP amount (e.g. 10 = ₱10)
    } else {
      driverCommission = driverBaseTotal * commissionRate; // percentage (e.g. 0.05 = 5%)
    }
    final double driverFare = driverBaseTotal - driverCommission;

    // ELLIECODE — log the full fare math so we can verify the per-charge deductions.
    // userFare here is BEFORE the new-user/voucher discount (that's applied in the UI).
    final double grossDistanceCharge = distanceKm * perKmRate;
    final double grossTimeCharge = estimatedTimeMinutes * perMinRate;
    debugPrint('[FARE_CALC] distance=${distanceKm.toStringAsFixed(2)}km '
        'time=${estimatedTimeMinutes.toStringAsFixed(1)}min | base=$baseFareAmount '
        '| distanceCharge ${grossDistanceCharge.toStringAsFixed(2)} −$distanceDeductionPercent% '
        '=> ${userDistanceCharge.toStringAsFixed(2)} '
        '| timeCharge ${grossTimeCharge.toStringAsFixed(2)} −$timeDeductionPercent% '
        '=> ${userTimeCharge.toStringAsFixed(2)} '
        '| toll=$tollFee nighttime=$isNighttime '
        '| subtotal=${userBaseTotal.toStringAsFixed(2)} '
        '=> userFare(before promo)=${userFare.round()}');

    return FareBreakdown(
      baseFare: baseFareAmount,
      distanceKm: distanceKm, // full distance — passenger-facing
      distanceCharge: userDistanceCharge,
      estimatedTimeMinutes: estimatedTimeMinutes, // full time — passenger-facing
      timeCharge: userTimeCharge,
      tollFee: tollFee,
      baseTotalFare: userBaseTotal,
      driverFare: driverFare.round().toDouble(), // What driver receives
      userFare: userFare.round().toDouble(), // What passenger pays (full metered rate)
      driverCommission: driverCommission,
      userBookingFee: 0,
      driverCommissionRate: commissionRate,
      geofenceMultiplier: geofenceMultiplier,
      geofenceName: geofenceName,
      geofenceType: geofenceType,
      fareBeforeMultiplier: userBaseBeforeMultiplier,
      // elliecode — the nighttime discount now actually reduces the passenger's
      // distance & time charges, so surface it on the breakdown.
      isNighttime: isNighttime,
      nighttimeDiscount: nighttimeDiscountAmount,
    );
  }
  
  /// Calculate distance between two points using Haversine formula
  static double _calculateDistance(double lat1, double lng1, double lat2, double lng2) {
    const double earthRadius = 6371; // km
    
    double lat1Rad = lat1 * math.pi / 180;
    double lat2Rad = lat2 * math.pi / 180;
    double deltaLat = (lat2 - lat1) * math.pi / 180;
    double deltaLng = (lng2 - lng1) * math.pi / 180;
    
    double a = math.sin(deltaLat / 2) * math.sin(deltaLat / 2) +
        math.cos(lat1Rad) * math.cos(lat2Rad) *
        math.sin(deltaLng / 2) * math.sin(deltaLng / 2);
    
    double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    double distance = earthRadius * c;
    
    return double.parse(distance.toStringAsFixed(2));
  }
  
  /// Calculate toll fee based on route distance and location
  /// "Varies from location" as shown in the image
  static double _calculateTollFee(double distanceKm, String? tollLocation) {
    // Common toll rates in Philippines based on major routes
    if (tollLocation == null || distanceKm < 5) {
      return 0.0; // No toll for short distances
    }
    
    // Estimate toll based on distance and common Philippine toll rates
    if (distanceKm >= 5 && distanceKm < 15) {
      return 15.0; // Short toll road segments
    } else if (distanceKm >= 15 && distanceKm < 30) {
      return 35.0; // Medium distance with potential expressway use
    } else if (distanceKm >= 30) {
      return 65.0; // Long distance likely using major expressways
    }
    
    return 0.0;
  }
  
  /// Get fare breakdown for display in UI
  static String formatFareBreakdown(FareBreakdown breakdown) {
    StringBuffer buffer = StringBuffer();
    buffer.writeln('📍 Distance: ${breakdown.distanceKm} km');
    buffer.writeln('⏱️ Estimated Time: ${breakdown.estimatedTimeMinutes.toInt()} min');
    buffer.writeln('');
    buffer.writeln('💰 Fare Breakdown:');
    buffer.writeln('Base Fare: ₱${breakdown.baseFare.round()}');
    buffer.writeln('Per km: ₱${breakdown.distanceCharge.round()}');
    buffer.writeln('Per min: ₱${breakdown.timeCharge.round()}');
    if (breakdown.tollFee > 0) {
      buffer.writeln('Toll Fee: ₱${breakdown.tollFee.round()}');
    }
    buffer.writeln('');
    buffer.writeln('💵 User Pays: ₱${breakdown.userFare.round()}');
    buffer.writeln('🚗 Driver Receives: ₱${breakdown.driverFare.round()} (after commission)');
    
    return buffer.toString();
  }
}

/// Data class to hold comprehensive fare breakdown information
class FareBreakdown {
  final double baseFare;
  final double distanceKm;
  final double distanceCharge;
  final double estimatedTimeMinutes;
  final double timeCharge;
  final double tollFee;
  final double baseTotalFare; // Base fare before commissions (after geofence multiplier)
  final double driverFare; // What driver receives (base - driver commission)
  final double userFare; // What user pays (base + commission fee)
  final double driverCommission; // Commission deducted from driver
  final double userBookingFee; // Commission fee added to user (10% of base fare or fixed)
  final double driverCommissionRate; // 0.05 (5%)
  
  // Geofence multiplier fields
  final double geofenceMultiplier; // 1.0 = no multiplier, 2.0 = 2x, etc.
  final String? geofenceName; // Name of geofence area (e.g., "Out of Town")
  final String? geofenceType; // Type of geofence (e.g., "out_of_town")
  final double fareBeforeMultiplier; // Original fare before geofence multiplier

  // Nighttime discount fields (10PM-6AM, 5% off)
  final bool isNighttime;
  final double nighttimeDiscount;

  // Place discount fields (destination-based discount from admin)
  final double placeDiscountAmount; // Actual peso discount applied
  final String? placeDiscountName; // Name of the place discount
  final String? placeDiscountType; // 'percentage' or 'fixed'
  final double placeDiscountValue; // Original value (e.g., 10 for 10% or 20 for ₱20)
  
  const FareBreakdown({
    required this.baseFare,
    required this.distanceKm,
    required this.distanceCharge,
    required this.estimatedTimeMinutes,
    required this.timeCharge,
    required this.tollFee,
    required this.baseTotalFare,
    required this.driverFare,
    required this.userFare,
    required this.driverCommission,
    required this.userBookingFee,
    required this.driverCommissionRate,
    this.geofenceMultiplier = 1.0,
    this.geofenceName,
    this.geofenceType,
    this.fareBeforeMultiplier = 0.0,
    this.isNighttime = false,
    this.nighttimeDiscount = 0.0,
    this.placeDiscountAmount = 0.0,
    this.placeDiscountName,
    this.placeDiscountType,
    this.placeDiscountValue = 0.0,
  });
  
  // Check if geofence multiplier is applied
  bool get hasGeofenceMultiplier => geofenceMultiplier > 1.0;

  // Check if place discount is applied
  bool get hasPlaceDiscount => placeDiscountAmount > 0.0;
  
  // Legacy compatibility properties
  double get bookingFee => userBookingFee;
  double get finalTotal => userFare;
  double get userCommission => userBookingFee;
  double get userCommissionRate => 0.0;
  double get subtotal => baseTotalFare;
  double get discountAmount => 0.0;
  double get discountRate => 0.0;
  double get savings => 0.0;
  
  /// Convert to map for Firestore storage
  Map<String, dynamic> toMap() {
    return {
      'baseFare': baseFare,
      'distanceKm': distanceKm,
      'distanceCharge': distanceCharge,
      'estimatedTimeMinutes': estimatedTimeMinutes,
      'timeCharge': timeCharge,
      'tollFee': tollFee,
      'baseTotalFare': baseTotalFare,
      'driverFare': driverFare,
      'userFare': userFare,
      'driverCommission': driverCommission,
      'userBookingFee': userBookingFee,
      'bookingFee': userBookingFee, // Alias for compatibility
      'driverCommissionRate': driverCommissionRate,
      'geofenceMultiplier': geofenceMultiplier,
      'geofenceName': geofenceName,
      'geofenceType': geofenceType,
      'fareBeforeMultiplier': fareBeforeMultiplier,
      'isNighttime': isNighttime,
      'nighttimeDiscount': nighttimeDiscount,
      'placeDiscountAmount': placeDiscountAmount,
      'placeDiscountName': placeDiscountName,
      'placeDiscountType': placeDiscountType,
      'placeDiscountValue': placeDiscountValue,
    };
  }
}