import 'dart:async';
import 'package:flutter/foundation.dart';

/// Utility to suppress all print() output in release builds.
/// 
/// In debug/profile mode: print() works normally.
/// In release mode: print() is silently suppressed — invisible to ADB logcat.
///
/// Usage: Wrap your runApp() call with AppLogger.runGuarded():
///   AppLogger.runGuarded(() => runApp(const MyApp()));
class AppLogger {
  /// Runs [body] inside a Zone that suppresses print() in release mode.
  /// All existing print() calls throughout the app are automatically silenced.
  static void runGuarded(void Function() body) {
    if (kReleaseMode) {
      // In release mode, override the print zone spec to suppress all output.
      // This prevents any print() call from appearing in adb logcat.
      runZoned(
        body,
        zoneSpecification: ZoneSpecification(
          print: (Zone self, ZoneDelegate parent, Zone zone, String line) {
            // Intentionally empty — suppress all print output in release
          },
        ),
      );
    } else {
      // In debug/profile mode, print normally
      body();
    }
  }

  /// Debug-only log. No-op in release builds.
  /// Use this for new logging instead of print() if preferred.
  static void log(String message) {
    if (!kReleaseMode) {
      // ignore: avoid_print
    }
  }
}
