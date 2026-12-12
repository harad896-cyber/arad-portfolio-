import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

/// Persistence boundary for the per-conversation offline text outbox.
/// Network delivery and optimistic UI remain owned by ChatPage.
class OfflineMessageQueue {
  OfflineMessageQueue._();

  static String createClientMessageId() {
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static Future<void> persist(String key, List<Map<String, dynamic>> messages) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(messages));
    } catch (_) {
      // Keep the in-memory outbox usable if local storage is temporarily busy.
    }
  }

  static Future<List<Map<String, dynamic>>?> restore(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded.whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row)).toList(growable: true);
    } catch (_) {
      return null;
    }
  }
}
