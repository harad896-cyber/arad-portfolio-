import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

String _storageKey(String token) => 'gapresan_wallpaper_web_${token.substring('web-wallpaper:'.length)}';

Future<String> saveWallpaperBytes(List<int> bytes, String scope) async {
  if (bytes.isEmpty) throw StateError('تصویر خالی است.');
  final prefs = await SharedPreferences.getInstance();
  final token = 'web-wallpaper:${scope.hashCode}-${DateTime.now().microsecondsSinceEpoch}';
  await prefs.setString(_storageKey(token), base64Encode(bytes));
  return token;
}

Future<List<int>?> loadWallpaperBytes(String? key) async {
  if (key == null || !key.startsWith('web-wallpaper:')) return null;
  final prefs = await SharedPreferences.getInstance();
  final encoded = prefs.getString(_storageKey(key));
  if (encoded == null || encoded.isEmpty) return null;
  try { return base64Decode(encoded); } catch (_) { return null; }
}

Future<void> deleteWallpaperBytes(String? key) async {
  if (key == null || !key.startsWith('web-wallpaper:')) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_storageKey(key));
}
