import 'package:flutter/foundation.dart';

/// Enhanced startup logger that works in both debug and release builds.
/// Uses debugPrint() which logs to console in all modes.
class StartupLogger {
  static const String _prefix = '🔥 XICAR_STARTUP';

  /// Log a critical startup event
  static void logCritical(String message) {
    final timestamp = DateTime.now().toIso8601String();
    final log = '[$timestamp] ⚠️  CRITICAL: $message';
    debugPrint('$_prefix: $log');
    if (kDebugMode) print(log);
  }

  /// Log a normal startup event
  static void log(String message) {
    final timestamp = DateTime.now().toIso8601String();
    final log = '[$timestamp] ℹ️  $message';
    debugPrint('$_prefix: $log');
    if (kDebugMode) print(log);
  }

  /// Log an error with full details
  static void logError(String message, [dynamic error, StackTrace? stackTrace]) {
    final timestamp = DateTime.now().toIso8601String();
    final errorMsg = error?.toString() ?? 'Unknown error';
    final log = '[$timestamp] ❌ ERROR: $message\n   Error: $errorMsg';
    debugPrint('$_prefix: $log');
    if (stackTrace != null) {
      debugPrint('$_prefix: Stack Trace:\n$stackTrace');
    }
    if (kDebugMode) {
      print(log);
      if (stackTrace != null) print(stackTrace);
    }
  }

  /// Log a success event
  static void logSuccess(String message) {
    final timestamp = DateTime.now().toIso8601String();
    final log = '[$timestamp] ✅ SUCCESS: $message';
    debugPrint('$_prefix: $log');
    if (kDebugMode) print(log);
  }

  /// Log Firebase-specific events
  static void logFirebase(String message) {
    final timestamp = DateTime.now().toIso8601String();
    final log = '[$timestamp] 🔥 FIREBASE: $message';
    debugPrint('$_prefix: $log');
    if (kDebugMode) print(log);
  }

  /// Log initialization steps
  static void logInit(String component, String status) {
    final timestamp = DateTime.now().toIso8601String();
    final icon = status.contains('started') ? '⏳' : '✓';
    final log = '[$timestamp] $icon [$component] $status';
    debugPrint('$_prefix: $log');
    if (kDebugMode) print(log);
  }

  /// Log widget build events
  static void logBuild(String widget) {
    final timestamp = DateTime.now().toIso8601String();
    final log = '[$timestamp] 🏗️  Building: $widget';
    debugPrint('$_prefix: $log');
    if (kDebugMode) print(log);
  }
}
