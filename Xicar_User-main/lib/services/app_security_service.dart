import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:freerasp/freerasp.dart';

class AppSecurityService {
  static final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  static final Set<Threat> _detectedThreats = {};
  static bool get isAppSafe => _detectedThreats.isEmpty;
  static Set<Threat> get detectedThreats => Set.unmodifiable(_detectedThreats);

  /// Initialize freeRASP app integrity monitoring.
  /// Detects: root/jailbreak, hooks, tampering, emulator, unofficial store, debugger.
  static Future<void> initializeAppIntegrity() async {
    if (kDebugMode) return;

    final config = TalsecConfig(
      watcherMail: 'security@xicar.net',
      isProd: !kDebugMode,
      androidConfig: AndroidConfig(
        packageName: 'com.xicartaxi.xicar_user',
        signingCertHashes: [
          '3XZ0ezFJ+aUKdihNNlg4rg/lzMExwU4P5S4/EeWpEHo=', // Play Store app signing key (Base64)
          'QCNoqUQYx/V7v3vpHbFEAdGJwHZzlWxBvUlCBibvt/I=', // Upload key (Base64)
        ],
        supportedStores: ['com.android.vending'],
      ),
      iosConfig: IOSConfig(
        bundleIds: ['com.xicar.userapp'],
        teamId: '8TJ5R4WZPS',
      ),
    );

    final callback = ThreatCallback(
      onAppIntegrity: () => _onThreat(Threat.appIntegrity),
      onPrivilegedAccess: () => _onThreat(Threat.privilegedAccess),
      onHooks: () => _onThreat(Threat.hooks),
      onDebug: () => _onThreat(Threat.debug),
      onSimulator: () => _onThreat(Threat.simulator),
      onUnofficialStore: () => _onThreat(Threat.unofficialStore),
      onObfuscationIssues: () => _onThreat(Threat.obfuscationIssues),
      onDeviceBinding: () => _onThreat(Threat.deviceBinding),
    );

    Talsec.instance.attachListener(callback);
    await Talsec.instance.start(config);
  }

  static void _onThreat(Threat threat) {
    _detectedThreats.add(threat);
  }

  /// Returns true if a critical threat is detected (tampering, hooks, root).
  static bool get hasCriticalThreat {
    const criticalThreats = {
      Threat.appIntegrity,
      Threat.hooks,
      Threat.privilegedAccess,
    };
    return _detectedThreats.any(criticalThreats.contains);
  }

  static Future<void> secureWrite(String key, String value) async {
    await _secureStorage.write(key: key, value: value);
  }

  static Future<String?> secureRead(String key) async {
    return await _secureStorage.read(key: key);
  }

  static Future<void> secureDelete(String key) async {
    await _secureStorage.delete(key: key);
  }

  static Future<void> secureClearAll() async {
    await _secureStorage.deleteAll();
  }
}
