import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

class AppMaintenanceInfo {
  final bool enabled;
  final String maintenanceMessage;
  final String estimatedDuration;
  final bool isScheduled;
  final String scheduledStartTime;
  final String scheduledEndTime;
  final String lastUpdated;

  const AppMaintenanceInfo({
    required this.enabled,
    required this.maintenanceMessage,
    required this.estimatedDuration,
    required this.isScheduled,
    required this.scheduledStartTime,
    required this.scheduledEndTime,
    required this.lastUpdated,
  });

  static const none = AppMaintenanceInfo(
    enabled: false,
    maintenanceMessage: '',
    estimatedDuration: '',
    isScheduled: false,
    scheduledStartTime: '',
    scheduledEndTime: '',
    lastUpdated: '',
  );

  factory AppMaintenanceInfo.fromMap(Map<String, dynamic> data) {
    return AppMaintenanceInfo(
      enabled: data['enabled'] == true,
      maintenanceMessage: (data['maintenanceMessage'] ?? '').toString(),
      estimatedDuration: (data['estimatedDuration'] ?? '').toString(),
      isScheduled: data['isScheduled'] == true,
      scheduledStartTime: (data['scheduledStartTime'] ?? '').toString(),
      scheduledEndTime: (data['scheduledEndTime'] ?? '').toString(),
      lastUpdated: (data['lastUpdated'] ?? '').toString(),
    );
  }
}

class AppMaintenanceService {
  AppMaintenanceService._();

  static Future<AppMaintenanceInfo> checkForMaintenance({
    required bool isDriver,
  }) async {
    try {
      final platform = Platform.isIOS ? 'ios' : 'android';
      final app = isDriver ? 'driver' : 'user';
      final docId = 'app_maintenance_${app}_$platform';

      final doc = await FirebaseFirestore.instance
          .collection('config')
          .doc(docId)
          .get();

      if (!doc.exists || doc.data() == null) return AppMaintenanceInfo.none;
      return AppMaintenanceInfo.fromMap(doc.data()!);
    } catch (e) {
      debugPrint('[MAINTENANCE] Check failed: $e');
      return AppMaintenanceInfo.none;
    }
  }
}
