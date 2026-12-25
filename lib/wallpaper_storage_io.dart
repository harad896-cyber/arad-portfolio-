import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String> saveWallpaperBytes(List<int> bytes, String scope) async {
  if (bytes.isEmpty) throw StateError('تصویر خالی است.');
  final directory = await getApplicationSupportDirectory();
  final safeScope = scope.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  final file = File('${directory.path}/gapresan-wallpaper-$safeScope-${DateTime.now().microsecondsSinceEpoch}.jpg');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

Future<List<int>?> loadWallpaperBytes(String? key) async {
  if (key == null || key.isEmpty) return null;
  try {
    final file = File(key);
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<void> deleteWallpaperBytes(String? key) async {
  if (key == null || key.isEmpty) return;
  try {
    final file = File(key);
    if (await file.exists()) await file.delete();
  } catch (_) {}
}
