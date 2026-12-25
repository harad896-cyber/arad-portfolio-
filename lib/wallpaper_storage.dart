import 'wallpaper_storage_stub.dart'
    if (dart.library.io) 'wallpaper_storage_io.dart'
    if (dart.library.html) 'wallpaper_storage_web.dart' as platform;

Future<String> saveWallpaperBytes(List<int> bytes, String scope) =>
    platform.saveWallpaperBytes(bytes, scope);

Future<List<int>?> loadWallpaperBytes(String? key) =>
    platform.loadWallpaperBytes(key);

Future<void> deleteWallpaperBytes(String? key) =>
    platform.deleteWallpaperBytes(key);
