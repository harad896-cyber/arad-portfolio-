import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

Future<String> saveWallpaperBytes(List<int> bytes, String scope) async {
  if (bytes.isEmpty) throw StateError('تصویر خالی است.');
  final prefs = await SharedPreferences.getInstance();
  final key = 'gapresan_wallpaper_fallback_${scope.hashCode}';
  await prefs.setString(key, base64Encode(bytes));
  return 'fallback-wallpaper:$key';
}

Future<List<int>?> loadWallpaperBytes(String? token) async {
  if (token == null || !token.startsWith('fallback-wallpaper:')) return null;
  final prefs = await SharedPreferences.getInstance();
  final encoded = prefs.getString(token.substring('fallback-wallpaper:'.length));
  if (encoded == null || encoded.isEmpty) return null;
  try { return base64Decode(encoded); } catch (_) { return null; }
}

Future<void> deleteWallpaperBytes(String? token) async {
  if (token == null || !token.startsWith('fallback-wallpaper:')) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(token.substring('fallback-wallpaper:'.length));
}
