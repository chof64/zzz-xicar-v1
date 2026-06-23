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

  // Pass --dart-define=IS_PRODUCTION=true only for App Store submission builds.
  // TestFlight and debug builds default to false so freeRASP won't natively kill the process.
  static const bool _isProduction = bool.fromEnvironment('IS_PRODUCTION', defaultValue: false);

  /// Initialize freeRASP app integrity monitoring.
  /// Detects: root/jailbreak, hooks, tampering, emulator, unofficial store, debugger.
  static Future<void> initializeAppIntegrity() async {
    if (kDebugMode) return;

    final config = TalsecConfig(
      watcherMail: 'security@xicar.net',
      isProd: _isProduction, // false for TestFlight — prevents native process kill
      androidConfig: AndroidConfig(
        packageName: 'com.xicardriver',
        signingCertHashes: [
          '+UV+2JdMAhEevveF3WOhmUDstZNTjgvlCRZ7UseXjM0=', // Play Store app signing key (from Play Console SHA-256)
          'XL2BtJ+ubqh0GK4QBHqoSuYN+pitimymx3Agq4K/i+k=', // Upload key (from Play Console)
          'mvn1wgZ2us7Ciratdk40VUtFowxz3cQo9pHULiUy/jI=', // Runtime-detected hash (from internal test device)
        ],
        supportedStores: ['com.android.vending'],
      ),
      iosConfig: IOSConfig(
        bundleIds: ['com.xicardriver'],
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
    final criticalThreats = <Threat>{
      Threat.hooks,
      Threat.privilegedAccess,
      // appIntegrity always fires on TestFlight — only block in App Store production builds
      if (_isProduction) Threat.appIntegrity,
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
