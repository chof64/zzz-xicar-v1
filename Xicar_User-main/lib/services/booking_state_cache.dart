import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the latest known booking state to local storage so re-opening
/// the booking screen does not flash back to "looking for a driver" while
/// Firestore reconnects. Stored snapshots are overwritten on every status
/// transition and cleared once the booking ends (completed / cancelled).
class BookingStateCache {
  static const _prefix = 'booking_state_v1_';

  /// Save the current booking snapshot for [bookingId].
  /// Pass `null` for any fields you don't want to overwrite (we always
  /// rewrite the whole document, so callers should pass a complete map).
  static Future<void> save(String bookingId, Map<String, dynamic> state) async {
    if (bookingId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = {
        ...state,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
      };
      await prefs.setString('$_prefix$bookingId', jsonEncode(payload));
    } catch (_) {
      // Best-effort cache; never throw.
    }
  }

  /// Load the cached snapshot for [bookingId], or `null` if none / expired.
  /// Snapshots older than 6 hours are ignored.
  static Future<Map<String, dynamic>?> load(String bookingId) async {
    if (bookingId.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefix$bookingId');
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final savedAt = map['savedAt'];
      if (savedAt is int) {
        final age = DateTime.now().millisecondsSinceEpoch - savedAt;
        if (age > const Duration(hours: 6).inMilliseconds) {
          await prefs.remove('$_prefix$bookingId');
          return null;
        }
      }
      return map;
    } catch (_) {
      return null;
    }
  }

  /// Remove the cached snapshot (call on completed / cancelled).
  static Future<void> clear(String bookingId) async {
    if (bookingId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_prefix$bookingId');
    } catch (_) {}
  }

  /// Remove every cached booking snapshot (e.g. on logout).
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where((k) => k.startsWith(_prefix)).toList();
      for (final k in keys) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }
}
