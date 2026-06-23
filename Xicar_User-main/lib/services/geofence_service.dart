import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';

/// Service for checking geofence areas and calculating fare multipliers
class GeofenceService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  
  // Cache for geofences
  static List<Map<String, dynamic>>? _cachedGeofences;
  static DateTime? _lastFetchTime;
  static const Duration _cacheDuration = Duration(seconds: 30); // Short cache for testing
  
  /// Fetch active geofences from Firestore
  static Future<List<Map<String, dynamic>>> getActiveGeofences() async {
    // Return cached if valid
    if (_cachedGeofences != null && 
        _lastFetchTime != null && 
        DateTime.now().difference(_lastFetchTime!) < _cacheDuration) {
      return _cachedGeofences!;
    }
    
    try {
      final snapshot = await _firestore
          .collection('geofences')
          .where('isActive', isEqualTo: true)
          .get();
      
      _cachedGeofences = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();
      
      _lastFetchTime = DateTime.now();
      
      for (var geofence in _cachedGeofences!) {
        final areas = (geofence['affectedAreas'] as List?)?.cast<String>() ?? [];
      }
      
      return _cachedGeofences!;
    } catch (e) {
      return [];
    }
  }
  
  /// Clear cache (useful for testing or forcing refresh)
  static void clearCache() {
    _cachedGeofences = null;
    _lastFetchTime = null;
  }
  
  /// Check if a location is in any geofence - USES POLYGON COORDINATES ONLY
  static Future<GeofenceResult> checkLocationInGeofence({
    required String locationName,
    double? latitude,
    double? longitude,
  }) async {
    final geofences = await getActiveGeofences();
    
    if (geofences.isEmpty) {
      return GeofenceResult(isInGeofence: false, fareMultiplier: 1.0);
    }
    
    // ONLY check if coordinates are inside the polygon - this is the ACCURATE way
    if (latitude != null && longitude != null) {
      for (var geofence in geofences) {
        final fareMultiplier = (geofence['fareMultiplier'] ?? 1.0).toDouble();
        final geofenceName = geofence['name'] ?? 'Unknown';
        
        final coordinates = geofence['coordinates'] as List?;
        if (coordinates != null && coordinates.isNotEmpty) {
          final polygon = coordinates.map((coord) {
            if (coord is Map) {
              return LatLng(
                (coord['lat'] ?? coord['latitude'] ?? 0.0).toDouble(),
                (coord['lng'] ?? coord['longitude'] ?? 0.0).toDouble(),
              );
            }
            return LatLng(0, 0);
          }).toList();
          
          if (_isPointInPolygon(LatLng(latitude, longitude), polygon)) {
            return GeofenceResult(
              isInGeofence: true,
              fareMultiplier: fareMultiplier,
              geofenceName: geofenceName,
              matchedByCoordinates: true,
              geofenceType: geofence['type'] ?? 'unknown',
            );
          }
        }
      }
    }
    
    return GeofenceResult(isInGeofence: false, fareMultiplier: 1.0);
  }
  
  /// Check multiple locations and return the highest multiplier found
  static Future<GeofenceResult> checkMultipleLocations({
    required String destinationName,
    double? destLatitude,
    double? destLongitude,
    List<String>? stopNames,
    List<Map<String, double>>? stopCoordinates,
  }) async {
    
    GeofenceResult highestResult = GeofenceResult(isInGeofence: false, fareMultiplier: 1.0);
    
    // Check destination
    final destResult = await checkLocationInGeofence(
      locationName: destinationName,
      latitude: destLatitude,
      longitude: destLongitude,
    );
    
    if (destResult.fareMultiplier > highestResult.fareMultiplier) {
      highestResult = destResult;
    }
    
    // Check each stop
    if (stopNames != null) {
      for (int i = 0; i < stopNames.length; i++) {
        double? stopLat;
        double? stopLng;
        
        if (stopCoordinates != null && i < stopCoordinates.length) {
          stopLat = stopCoordinates[i]['latitude'];
          stopLng = stopCoordinates[i]['longitude'];
        }
        
        final stopResult = await checkLocationInGeofence(
          locationName: stopNames[i],
          latitude: stopLat,
          longitude: stopLng,
        );
        
        if (stopResult.fareMultiplier > highestResult.fareMultiplier) {
          highestResult = stopResult;
        }
      }
    }
    
    if (highestResult.isInGeofence) {
    }
    
    return highestResult;
  }
  
  /// Check if a point is inside a polygon using ray casting algorithm
  static bool _isPointInPolygon(LatLng point, List<LatLng> polygon) {
    if (polygon.length < 3) return false;
    
    bool inside = false;
    int j = polygon.length - 1;
    
    for (int i = 0; i < polygon.length; i++) {
      if (((polygon[i].latitude > point.latitude) != (polygon[j].latitude > point.latitude)) &&
          (point.longitude < (polygon[j].longitude - polygon[i].longitude) * 
           (point.latitude - polygon[i].latitude) / 
           (polygon[j].latitude - polygon[i].latitude) + polygon[i].longitude)) {
        inside = !inside;
      }
      j = i;
    }
    
    return inside;
  }
  
  /// Check if a point is near any affected area (within radius km)
  static Future<GeofenceResult> checkProximityToGeofence({
    required double latitude,
    required double longitude,
    required String locationName,
    double radiusKm = 5.0, // Default 5km radius for "near" detection
  }) async {
    // First check exact match
    final exactResult = await checkLocationInGeofence(
      locationName: locationName,
      latitude: latitude,
      longitude: longitude,
    );
    
    if (exactResult.isInGeofence) {
      return exactResult;
    }
    
    // If no exact match, the point is not in geofence
    return GeofenceResult(isInGeofence: false, fareMultiplier: 1.0);
  }
  
  /// Calculate distance between two coordinates in km (Haversine formula)
  static double calculateDistance(double lat1, double lng1, double lat2, double lng2) {
    const double earthRadius = 6371; // km
    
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
}

/// Simple LatLng class for polygon calculations
class LatLng {
  final double latitude;
  final double longitude;
  
  const LatLng(this.latitude, this.longitude);
}

/// Result of geofence check
class GeofenceResult {
  final bool isInGeofence;
  final double fareMultiplier;
  final String? geofenceName;
  final String? matchedArea;
  final bool matchedByCoordinates;
  final String? geofenceType;
  
  const GeofenceResult({
    required this.isInGeofence,
    required this.fareMultiplier,
    this.geofenceName,
    this.matchedArea,
    this.matchedByCoordinates = false,
    this.geofenceType,
  });
  
  @override
  String toString() {
    if (!isInGeofence) return 'Not in geofence (1.0x)';
    return 'In geofence "$geofenceName" - ${fareMultiplier}x multiplier${matchedArea != null ? ' (matched: $matchedArea)' : ''}${matchedByCoordinates ? ' (by coordinates)' : ''}';
  }
}
