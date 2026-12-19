import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

/// Durable per-conversation media outbox. Payloads live separately from the
/// index so text-message queue data remains small and unchanged.
class ChatMediaUploadQueue {
  ChatMediaUploadQueue._();

  static const int maxOfflineItemBytes = 12 * 1024 * 1024;

  static Future<Map<String, dynamic>> enqueue({
    required String key,
    required String clientMessageId,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required String messageType,
    required String senderId,
    required String createdAt,
    String? replyTo,
    int? durationMs,
  }) async {
    if (bytes.isEmpty) throw StateError('فایل خالی است.');
    if (bytes.length > maxOfflineItemBytes) {
      throw StateError('برای صف آفلاین، حجم هر فایل باید کمتر از ۱۲ مگابایت باشد.');
    }

    final prefs = await SharedPreferences.getInstance();
    final blobKey = '$key:blob:$clientMessageId';
    final item = <String, dynamic>{
      'client_message_id': clientMessageId,
      'file_name': fileName,
      'mime_type': mimeType,
      'message_type': messageType,
      'sender_id': senderId,
      'created_at': createdAt,
      'reply_to': replyTo,
      'duration_ms': durationMs,
      'file_size': bytes.length,
      'blob_key': blobKey,
    };

    final raw = prefs.getString(key);
    final List<Map<String, dynamic>> items = [];
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        throw StateError('فهرست فایل‌های آفلاین معتبر نیست؛ برای جلوگیری از حذف فایل‌های قبلی، ذخیره انجام نشد.');
      }
      items.addAll(decoded.whereType<Map>().map(
        (row) => Map<String, dynamic>.from(row),
      ));
    }

    final existingIndex = items.indexWhere(
      (row) => row['client_message_id'] == clientMessageId,
    );
    if (existingIndex >= 0) {
      items[existingIndex] = item;
    } else {
      items.add(item);
    }

    // Write the payload first, then publish its index entry. If the index
    // write fails, restore the previous payload so an existing queued item
    // cannot be left pointing at partially updated bytes.
    final previousBlob = prefs.getString(blobKey);
    final blobSaved = await prefs.setString(blobKey, base64Encode(bytes));
    if (!blobSaved) throw StateError('ذخیره فایل آفلاین روی گوشی ناموفق بود.');
    try {
      final indexSaved = await prefs.setString(key, jsonEncode(items));
      if (!indexSaved) throw StateError('ثبت فایل در صف آفلاین ناموفق بود.');
    } catch (_) {
      if (previousBlob == null) {
        await prefs.remove(blobKey);
      } else {
        await prefs.setString(blobKey, previousBlob);
      }
      rethrow;
    }
    return <String, dynamic>{...item, 'local_bytes': bytes};
  }

  static Future<List<Map<String, dynamic>>> restore(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return <Map<String, dynamic>>[];

    final restored = <Map<String, dynamic>>[];
    for (final value in decoded.whereType<Map>()) {
      final item = Map<String, dynamic>.from(value);
      final blobKey = item['blob_key']?.toString() ?? '';
      if (blobKey.isEmpty) continue;
      final encoded = prefs.getString(blobKey);
      if (encoded == null || encoded.isEmpty) continue;
      try {
        restored.add(<String, dynamic>{
          ...item,
          'local_bytes': Uint8List.fromList(base64Decode(encoded)),
        });
      } catch (_) {
        // Skip corrupt payloads; keep other queued media intact.
      }
    }
    return restored;
  }

  static Future<void> remove(String key, String clientMessageId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return;
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw StateError('فهرست فایل‌های آفلاین معتبر نیست؛ فایل‌ها حذف نشدند.');
    }
    final remaining = <Map<String, dynamic>>[];
    final blobKeysToRemove = <String>[];
    for (final value in decoded.whereType<Map>()) {
      final item = Map<String, dynamic>.from(value);
      if (item['client_message_id'] == clientMessageId) {
        final blobKey = item['blob_key']?.toString();
        if (blobKey != null && blobKey.isNotEmpty) blobKeysToRemove.add(blobKey);
      } else {
        remaining.add(item);
      }
    }

    // Commit the index change before deleting bytes. A failed index write
    // must not leave a visible queue row whose payload has already vanished.
    if (remaining.isEmpty) {
      await prefs.remove(key);
    } else {
      final saved = await prefs.setString(key, jsonEncode(remaining));
      if (!saved) throw StateError('به‌روزرسانی صف فایل‌ها ناموفق بود.');
    }
    for (final blobKey in blobKeysToRemove) {
      await prefs.remove(blobKey);
    }
  }
}
