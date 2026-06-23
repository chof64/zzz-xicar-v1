import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

/// Service for tracking device logins and sending security alerts.
///
/// On login/signup, records device info (name, model, OS) to Firestore.
/// If a new device is detected, sends an email alert to the user.
class DeviceSecurityService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();

  static final DeviceSecurityService _instance = DeviceSecurityService._internal();
  factory DeviceSecurityService() => _instance;
  DeviceSecurityService._internal();

  /// Get current device details as a map.
  Future<Map<String, String>> getDeviceDetails() async {
    if (Platform.isIOS) {
      final info = await _deviceInfo.iosInfo;
      return {
        'deviceName': info.name,
        'deviceModel': info.model,
        'osVersion': 'iOS ${info.systemVersion}',
        'platform': 'iOS',
        'identifier': info.identifierForVendor ?? 'unknown',
      };
    } else if (Platform.isAndroid) {
      final info = await _deviceInfo.androidInfo;
      return {
        'deviceName': '${info.brand} ${info.model}',
        'deviceModel': info.model,
        'osVersion': 'Android ${info.version.release}',
        'platform': 'Android',
        'identifier': info.id,
      };
    }
    return {
      'deviceName': 'Unknown Device',
      'deviceModel': 'Unknown',
      'osVersion': 'Unknown',
      'platform': 'Unknown',
      'identifier': 'unknown',
    };
  }

  /// Check device and send alert if it's a new one.
  /// Call this after a successful login or signup.
  Future<void> checkAndRecordDevice({
    required String userId,
    required String userEmail,
    required String userName,
    bool isSignup = false,
  }) async {
    try {
      final device = await getDeviceDetails();
      final deviceId = device['identifier'] ?? 'unknown';
      final now = FieldValue.serverTimestamp();


      final userDoc = _firestore.collection('users').doc(userId);

      // Get current stored device
      final snapshot = await userDoc.get();
      final data = snapshot.data();

      final lastDeviceId = data?['lastDeviceId'] as String?;
      final lastDeviceName = data?['lastDeviceName'] as String?;

      // Always update the device info in the user doc
      await userDoc.update({
        'lastDeviceId': deviceId,
        'lastDeviceName': device['deviceName'],
        'lastDeviceModel': device['deviceModel'],
        'lastDeviceOS': device['osVersion'],
        'lastDevicePlatform': device['platform'],
        'lastDeviceLoginAt': now,
      });

      // Determine if alert is needed
      if (isSignup) {
      } else if (lastDeviceId == null) {
      } else if (lastDeviceId == deviceId) {
      } else {
        await _sendLoginAlertEmail(
          email: userEmail,
          userName: userName,
          deviceName: device['deviceName'] ?? 'Unknown Device',
          deviceModel: device['deviceModel'] ?? 'Unknown',
          osVersion: device['osVersion'] ?? 'Unknown',
          platform: device['platform'] ?? 'Unknown',
        );
      }
    } catch (e) {
      // Don't block login if device tracking fails
    }
  }

  /// Send a login alert email via the XICAR Email Backend.
  Future<void> _sendLoginAlertEmail({
    required String email,
    required String userName,
    required String deviceName,
    required String deviceModel,
    required String osVersion,
    required String platform,
  }) async {
    try {
      final baseUrl = ApiConfig.EMAIL_BACKEND_URL;
      final apiKey = ApiConfig.getEmailApiKey();

      await http.post(
        Uri.parse('$baseUrl/api/send-login-alert.php'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'to': email,
          'userName': userName,
          'deviceName': deviceName,
          'deviceModel': deviceModel,
          'osVersion': osVersion,
          'platform': platform,
        }),
      );
    } catch (e) {
    }
  }
}
