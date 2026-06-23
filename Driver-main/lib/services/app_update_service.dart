import 'dart:io' show Platform;
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_update/in_app_update.dart' as play;
import 'package:package_info_plus/package_info_plus.dart';

class AppUpdateInfo {
  final bool updateAvailable;
  final bool forceUpdate;
  final String latestVersion;
  final String currentVersion;
  final String storeUrl;

  const AppUpdateInfo({
    required this.updateAvailable,
    required this.forceUpdate,
    required this.latestVersion,
    required this.currentVersion,
    required this.storeUrl,
  });

  static const none = AppUpdateInfo(
    updateAvailable: false,
    forceUpdate: false,
    latestVersion: '',
    currentVersion: '',
    storeUrl: '',
  );
}

class AppUpdateService {
  AppUpdateService._();

  /// Check if an update is available by comparing the current app version
  /// against the `config/app_version` Firestore doc.
  ///
  /// Set [isDriver] to true when calling from Xicar Driver.
  static Future<AppUpdateInfo> checkForUpdate({bool isDriver = false}) async {
    try {
      final doc = await FirebaseFirestore.instance
          .doc('config/app_version')
          .get();

      if (!doc.exists) return AppUpdateInfo.none;

      final data = doc.data()!;
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version; // e.g. "1.0.18"

      final String latestVersion;
      final String minVersion;
      final String storeUrl;

      if (isDriver) {
        latestVersion = data['driverLatestVersion'] ?? '0.0.0';
        minVersion = data['driverMinVersion'] ?? '0.0.0';
        storeUrl = Platform.isIOS
            ? (data['driverUpdateUrl_ios'] ?? '')
            : (data['driverUpdateUrl_android'] ?? '');
      } else {
        latestVersion = data['latestVersion'] ?? '0.0.0';
        minVersion = data['minVersion'] ?? '0.0.0';
        storeUrl = Platform.isIOS
            ? (data['updateUrl_ios'] ?? '')
            : (data['updateUrl_android'] ?? '');
      }

      final bool updateAvailable = _isVersionGreater(latestVersion, currentVersion);
      final bool forceByVersion = _isVersionGreater(minVersion, currentVersion);
      final bool forceByToggle = isDriver
          ? (data['driverForceUpdate'] ?? false)
          : (data['forceUpdate'] ?? false);
      final bool forceUpdate = updateAvailable && (forceByVersion || forceByToggle);

      return AppUpdateInfo(
        updateAvailable: updateAvailable,
        forceUpdate: forceUpdate,
        latestVersion: latestVersion,
        currentVersion: currentVersion,
        storeUrl: storeUrl,
      );
    } catch (e) {
      debugPrint('[UPDATE] Check failed: $e');
      return AppUpdateInfo.none;
    }
  }

  /// elliecode — Auto-detect a newer version directly from the store and force
  /// an update (no Firestore config needed).
  ///   • Android → Google Play in-app IMMEDIATE update (Google's own blocking
  ///     full-screen flow). Returns [AppUpdateInfo.none] (handled in place).
  ///   • iOS → reads the App Store version via Apple's iTunes Lookup and, if
  ///     newer, returns a forced [AppUpdateInfo] so the caller shows the modal.
  static Future<AppUpdateInfo> checkStoreForUpdate() async {
    try {
      if (Platform.isAndroid) {
        final upd = await play.InAppUpdate.checkForUpdate();
        if (upd.updateAvailability == play.UpdateAvailability.updateAvailable) {
          await play.InAppUpdate.performImmediateUpdate();
        }
        return AppUpdateInfo.none;
      }

      if (Platform.isIOS) {
        final pkg = await PackageInfo.fromPlatform();
        final bundleId = pkg.packageName;
        final current = pkg.version;
        final resp = await http.get(Uri.parse(
            'https://itunes.apple.com/lookup?bundleId=$bundleId&country=PH'));
        if (resp.statusCode != 200) return AppUpdateInfo.none;

        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        if (((body['resultCount'] ?? 0) as num).toInt() < 1) {
          return AppUpdateInfo.none;
        }
        final result = (body['results'] as List).first as Map<String, dynamic>;
        final storeVersion = (result['version'] ?? '0.0.0').toString();
        final storeUrl = (result['trackViewUrl'] ?? '').toString();

        if (_isVersionGreater(storeVersion, current)) {
          return AppUpdateInfo(
            updateAvailable: true,
            forceUpdate: true,
            latestVersion: storeVersion,
            currentVersion: current,
            storeUrl: storeUrl,
          );
        }
      }
    } catch (e) {
      debugPrint('[UPDATE] checkStoreForUpdate failed: $e');
    }
    return AppUpdateInfo.none;
  }

  /// Returns true if [a] is strictly greater than [b] using semantic versioning.
  static bool _isVersionGreater(String a, String b) {
    final aParts = a.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final bParts = b.split('.').map((s) => int.tryParse(s) ?? 0).toList();

    // Pad to equal length
    while (aParts.length < 3) {
      aParts.add(0);
    }
    while (bParts.length < 3) {
      bParts.add(0);
    }

    for (int i = 0; i < 3; i++) {
      if (aParts[i] > bParts[i]) return true;
      if (aParts[i] < bParts[i]) return false;
    }
    return false; // equal
  }
}
