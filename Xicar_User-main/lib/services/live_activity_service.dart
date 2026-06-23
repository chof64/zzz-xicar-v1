import 'package:flutter/services.dart';

/// Service to manage iOS Live Activities for ride tracking.
/// Shows ride status on the Lock Screen and Dynamic Island.
///
/// Requires iOS 16.1+ and Widget Extension target setup in Xcode.
class LiveActivityService {
  static const _channel = MethodChannel('com.ajmcorp.xicar/live_activity');

  static String? _currentActivityId;

  /// Check if Live Activities are supported on this device
  static Future<bool> isSupported() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'isLiveActivitySupported',
      );
      return result ?? false;
    } catch (e) {
      return false;
    }
  }

  /// Start a Live Activity when driver accepts the booking
  static Future<void> startRideActivity({
    required String bookingId,
    required String pickupAddress,
    required String destinationAddress,
    required String driverName,
    required String vehicleInfo,
    String status = 'heading_to_pickup',
    String statusText = 'Driver is on the way',
    String eta = 'Calculating...',
    double progress = 0.05,
  }) async {
    try {
      final supported = await isSupported();
      if (!supported) {
        return;
      }

      final activityId = await _channel
          .invokeMethod<String>('startLiveActivity', {
            'bookingId': bookingId,
            'pickupAddress': pickupAddress,
            'destinationAddress': destinationAddress,
            'driverName': driverName,
            'vehicleInfo': vehicleInfo,
            'status': status,
            'statusText': statusText,
            'eta': eta,
            'progress': progress,
          });

      _currentActivityId = activityId;
    } catch (e) {}
  }

  /// Update the Live Activity with new status/ETA/progress
  static Future<void> updateRideActivity({
    required String status,
    required String statusText,
    required String driverName,
    required String vehicleInfo,
    String eta = 'Calculating...',
    double progress = 0.0,
  }) async {
    try {
      await _channel.invokeMethod('updateLiveActivity', {
        'status': status,
        'statusText': statusText,
        'eta': eta,
        'driverName': driverName,
        'vehicleInfo': vehicleInfo,
        'progress': progress,
      });
    } catch (e) {}
  }

  /// End the Live Activity (ride completed or cancelled)
  static Future<void> endRideActivity() async {
    try {
      await _channel.invokeMethod('endLiveActivity');
      _currentActivityId = null;
    } catch (e) {}
  }

  /// Whether a Live Activity is currently active
  static bool get isActive => _currentActivityId != null;

  /// Booking statuses that should immediately dismiss any Live Activity.
  static bool isTerminalBookingStatus(String? bookingStatus) {
    final status = bookingStatus?.trim().toLowerCase();
    if (status == null || status.isEmpty) return false;

    return {
      'completed',
      'complete',
      'ride_completed',
      'trip_completed',
      'cancelled',
      'canceled',
      'cancelled_by_user',
      'canceled_by_user',
      'cancelled_by_driver',
      'canceled_by_driver',
      'driver_cancelled',
      'driver_canceled',
      'rider_cancelled',
      'rider_canceled',
      'ended',
      'finished',
      'expired',
      'rejected',
      'declined',
    }.contains(status);
  }

  /// Get status text from booking status
  static String getStatusText(String bookingStatus) {
    switch (bookingStatus.trim().toLowerCase()) {
      case 'accepted':
      case 'scheduled_accepted':
      case 'started':
        return 'Driver is heading to pickup';
      case 'arrived':
        return 'Driver has arrived at pickup';
      case 'picked_up':
      case 'in_progress':
        return 'On the way to destination';
      default:
        return 'Ride in progress';
    }
  }

  /// Get Live Activity status key from booking status
  static String getLiveActivityStatus(String bookingStatus) {
    switch (bookingStatus.trim().toLowerCase()) {
      case 'accepted':
      case 'scheduled_accepted':
      case 'started':
        return 'heading_to_pickup';
      case 'arrived':
        return 'arrived_at_pickup';
      case 'picked_up':
      case 'in_progress':
        return 'in_transit';
      default:
        return 'heading_to_pickup';
    }
  }
}
