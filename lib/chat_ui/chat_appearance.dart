import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../wallpaper_storage.dart';

/// Dark, high-contrast outgoing colors keep white message text readable in
/// both app themes. The selected key is stored in the user's settings row.
const Map<String, Color> gapResanOutgoingBubblePalette = <String, Color>{
  'teal': Color(0xFF176B65),
  'blue': Color(0xFF245DA8),
  'purple': Color(0xFF6843A5),
  'orange': Color(0xFFAD571B),
  'rose': Color(0xFF9B3F66),
  'indigo': Color(0xFF414F9D),
  'graphite': Color(0xFF485663),
};

const Map<String, String> gapResanOutgoingBubbleLabels = <String, String>{
  'teal': 'سبز',
  'blue': 'آبی',
  'purple': 'بنفش',
  'orange': 'نارنجی',
  'rose': 'یاقوتی',
  'indigo': 'نیلی',
  'graphite': 'گرافیتی',
};

Color gapResanOutgoingBubbleColor(String key) =>
    gapResanOutgoingBubblePalette[key] ?? gapResanOutgoingBubblePalette['teal']!;

Future<String?> showOutgoingBubbleColorPicker(
  BuildContext context, {
  required String selected,
}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('رنگ حباب پیام‌های من',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: gapResanOutgoingBubblePalette.entries.map((entry) {
                final active = selected == entry.key;
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.pop(sheetContext, entry.key),
                  child: Container(
                    width: 112,
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                    decoration: BoxDecoration(
                      color: Theme.of(sheetContext).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active ? Theme.of(sheetContext).colorScheme.primary : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 48,
                          height: 34,
                          decoration: BoxDecoration(
                            color: entry.value,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: active
                              ? const Icon(Icons.check_rounded, color: Colors.white)
                              : null,
                        ),
                        const SizedBox(height: 7),
                        Text(gapResanOutgoingBubbleLabels[entry.key]!),
                      ],
                    ),
                  ),
                );
              }).toList(growable: false),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Stores each conversation wallpaper separately on this device. The opaque
/// local path is scoped by authenticated user + conversation, never shared
/// between accounts. Message and chat data remain untouched.
class ConversationWallpaperStore {
  ConversationWallpaperStore._();

  static String _scope(String conversationId) {
    final uid = Supabase.instance.client.auth.currentUser?.id ?? 'guest';
    return '${uid}_conversation_${conversationId}';
  }

  static String _preferenceKey(String conversationId) =>
      'conversation_wallpaper_path_${_scope(conversationId)}';

  static Future<Uint8List?> load(String conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_preferenceKey(conversationId));
    if (path == null || path.isEmpty) return null;
    final bytes = await loadWallpaperBytes(path);
    if (bytes == null || bytes.isEmpty) {
      await prefs.remove(_preferenceKey(conversationId));
      return null;
    }
    return Uint8List.fromList(bytes);
  }

  static Future<Uint8List?> pickAndSave(String conversationId) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 72,
    );
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) throw StateError('تصویر انتخاب‌شده خالی است.');
    final scope = _scope(conversationId);
    final path = await saveWallpaperBytes(bytes, scope);
    final prefs = await SharedPreferences.getInstance();
    final key = _preferenceKey(conversationId);
    final oldPath = prefs.getString(key);
    await prefs.setString(key, path);
    if (oldPath != null && oldPath != path) {
      await deleteWallpaperBytes(oldPath);
    }
    final persisted = await loadWallpaperBytes(path);
    if (persisted == null || persisted.isEmpty) {
      throw StateError('تصویر پس‌زمینه روی گوشی ذخیره نشد.');
    }
    return Uint8List.fromList(persisted);
  }

  static Future<void> clear(String conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _preferenceKey(conversationId);
    final path = prefs.getString(key);
    await prefs.remove(key);
    if (path != null && path.isNotEmpty) {
      await deleteWallpaperBytes(path);
    }
  }
}
