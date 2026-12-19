import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'main.dart' show appTheme;
import 'chat_wallpaper_pattern.dart';
import 'wallpaper_storage.dart';
import 'gapresan_studio.dart';

class _WallpaperPreset {
  final String id, title, category, subtitle, url;
  final int accent;
  final bool localMotion;
  const _WallpaperPreset(this.id, this.title, this.category, this.subtitle, this.url, this.accent,
      {this.localMotion = false});
}

class ChatBackgroundPage extends StatefulWidget {
  const ChatBackgroundPage({super.key});
  @override
  State<ChatBackgroundPage> createState() => _ChatBackgroundPageState();
}

class _ChatBackgroundPageState extends State<ChatBackgroundPage> {
  static const int _maxBytes = 1536 * 1024;
  static const categories = ['همه', 'کهکشان', 'موسیقی', 'انیمه', 'گربه‌ها', 'کاراکتر', 'طبیعت', 'شهر و هنر'];
  static const presets = <_WallpaperPreset>[
    _WallpaperPreset('galaxy', 'کهکشان زنده', 'کهکشان', 'ستاره‌ها و مدارهای متحرک • بدون دانلود', '', 0xFF8F8BFF, localMotion: true),
    _WallpaperPreset('aurora', 'شفق قطبی زنده', 'طبیعت', 'نورهای نرم و روان • بدون دانلود', '', 0xFF65E3C0, localMotion: true),
    _WallpaperPreset('ocean', 'اقیانوس زنده', 'طبیعت', 'موج‌های آرام و متحرک • بدون دانلود', '', 0xFF59C7E8, localMotion: true),
    _WallpaperPreset('music', 'موج موسیقی', 'موسیقی', 'موج صوتی متحرک • بدون دانلود', '', 0xFFFF9B75, localMotion: true),
    _WallpaperPreset('neon', 'شهر نئونی', 'شهر و هنر', 'نورهای نئونی متحرک • بدون دانلود', '', 0xFFB36BFF, localMotion: true),
    _WallpaperPreset('anime', 'شب انیمه‌ای', 'انیمه', 'ماه، ستاره و شکوفه‌های شناور • متحرک و آفلاین', '', 0xFFFF9BCB, localMotion: true),
    _WallpaperPreset('cat', 'گربه‌های شناور', 'گربه‌ها', 'طرح گربه و حرکت نرم دم • متحرک و آفلاین', '', 0xFFFFB8D2, localMotion: true),
    _WallpaperPreset('emerald', 'شب زمردی', 'طبیعت', 'موج نور سبز و ذرات آرام • متحرک و آفلاین', '', 0xFF62E6B5, localMotion: true),
    _WallpaperPreset('underwater', 'دنیای زیر آب', 'طبیعت', 'حباب‌ها و موج‌های آرام • متحرک و آفلاین', '', 0xFF75DFF0, localMotion: true),
    _WallpaperPreset('nebula', 'سحابی آبی', 'کهکشان', 'فضای عمیق و ستاره‌ها', 'https://images.unsplash.com/photo-1462331940025-496dfbfc7564?fit=crop&w=960&q=72&fm=jpg', 0xFF69B8FF),
    _WallpaperPreset('milky-way', 'راه شیری', 'کهکشان', 'آسمان پرستاره واقعی', 'https://images.unsplash.com/photo-1534796636912-3b95b3ab5986?fit=crop&w=960&q=72&fm=jpg', 0xFF9D8BFF),
    _WallpaperPreset('planet', 'سیاره‌ها', 'کهکشان', 'سیاره و مدار فضایی', 'https://images.unsplash.com/photo-1614730321146-b6fa6a46bcb4?fit=crop&w=960&q=72&fm=jpg', 0xFF76D7E8),
    _WallpaperPreset('studio', 'استودیو موسیقی', 'موسیقی', 'سازها و نور صحنه', 'https://images.unsplash.com/photo-1511379938547-c1f69419868d?fit=crop&w=960&q=72&fm=jpg', 0xFFFF9B75),
    _WallpaperPreset('headphones', 'هدفون و صدا', 'موسیقی', 'فضای شنیدن موسیقی', 'https://images.unsplash.com/photo-1505774903704-9b6b7b6d2b7c?fit=crop&w=960&q=72&fm=jpg', 0xFF78BFFF),
    _WallpaperPreset('vinyl', 'صفحه موسیقی', 'موسیقی', 'حس نوستالژیک و گرم', 'https://images.unsplash.com/photo-1461360228754-6e81c478b882?fit=crop&w=960&q=72&fm=jpg', 0xFFFFC078),
    _WallpaperPreset('anime-art', 'انیمه هنری', 'انیمه', 'تصویرسازی ژاپنی با رنگ‌های زنده', 'https://images.wallpaperscraft.com/image/single/girl_smile_paint_1041638_2560x1440.jpg', 0xFFFF83B8),
    _WallpaperPreset('anime-night', 'انیمه شبانه', 'انیمه', 'فضای شب و نورهای سینمایی', 'https://images.unsplash.com/photo-1614583225154-5fcdda07019e?fit=crop&w=960&q=78&fm=jpg', 0xFF9D8BFF),
    _WallpaperPreset('anime-forest', 'انیمه جنگلی', 'انیمه', 'کاراکتر انیمه در فضای سبز و مه‌آلود', 'https://c4.wallpaperflare.com/wallpaper/407/840/955/anime-digital-art-illustration-artwork-fan-art-hd-wallpaper-preview.jpg', 0xFF8FCB91),
    _WallpaperPreset('anime-portrait', 'شخصیت انیمه‌ای', 'انیمه', 'تصویرسازی شخصیت با رنگ‌های زنده', 'https://images.unsplash.com/photo-1578632767115-351597cf2477?auto=format&fit=crop&w=960&q=78', 0xFFFF91C8),
    _WallpaperPreset('anime-dream', 'دنیای خیال', 'انیمه', 'فضای فانتزی و رویایی', 'https://images.unsplash.com/photo-1618336753974-aae8e04506aa?auto=format&fit=crop&w=960&q=78', 0xFF9B9BFF),
    _WallpaperPreset('anime-color', 'رنگ‌های انیمه', 'انیمه', 'هنر دیجیتال با رنگ‌های درخشان', 'https://images.unsplash.com/photo-1579972668140-f7da53ccc2a6?auto=format&fit=crop&w=960&q=78', 0xFFFFB36B),
    _WallpaperPreset('anime-fantasy', 'قهرمان فانتزی', 'انیمه', 'پس‌زمینه شخصیت‌محور و خیال‌انگیز', 'https://images.unsplash.com/photo-1578374173713-32f6ae6f3971?auto=format&fit=crop&w=960&q=78', 0xFFB29CFF),
    _WallpaperPreset('cat-white', 'گربه سفید', 'گربه‌ها', 'گربه بامزه با پس‌زمینه روشن', 'https://images.unsplash.com/photo-1746527735042-3dfc8ecf84c2?auto=format&fit=crop&fm=jpg&q=60&w=960', 0xFFFFC5D8),
    _WallpaperPreset('cat-kitten', 'بچه گربه', 'گربه‌ها', 'چهره نزدیک و دوست‌داشتنی', 'https://cdn.wallpapersafari.com/18/75/lq9G41.jpg', 0xFFFFB8A0),
    _WallpaperPreset('cat-sleepy', 'گربه خواب‌آلود', 'گربه‌ها', 'قالب آرام و نرم برای گفتگو', 'https://images.unsplash.com/photo-1518791841217-8f162f1e1131?fit=crop&w=960&q=78&fm=jpg', 0xFFB8C9FF),
    _WallpaperPreset('cat-playful', 'گربه بازیگوش', 'گربه‌ها', 'گربه پرانرژی و بانمک', 'https://images.unsplash.com/photo-1495360010541-f48722b34f7d?fit=crop&w=960&q=78&fm=jpg', 0xFFFFD18B),
    _WallpaperPreset('cat-orange', 'گربه نارنجی', 'گربه‌ها', 'چهره گرم و بانمک گربه', 'https://images.unsplash.com/photo-1573865526739-10659fec78a5?fit=crop&w=960&q=78&fm=jpg', 0xFFFFB46F),
    _WallpaperPreset('cat-curious', 'گربه کنجکاو', 'گربه‌ها', 'نگاه بامزه و بازیگوش', 'https://images.unsplash.com/photo-1514888286974-6c03e2ca1dba?fit=crop&w=960&q=78&fm=jpg', 0xFFB8C9FF),
    _WallpaperPreset('portrait', 'پرتره سینمایی', 'کاراکتر', 'حال‌وهوای فیلم و شخصیت', 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?fit=crop&w=960&q=72&fm=jpg', 0xFFDAA5FF),
    _WallpaperPreset('character-hero', 'قهرمان داستان', 'کاراکتر', 'پرتره سینمایی با حال‌وهوای داستانی', 'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?fit=crop&w=960&q=78&fm=jpg', 0xFF8DBBFF),
    _WallpaperPreset('character-dream', 'شخصیت رویایی', 'کاراکتر', 'پرتره هنری با نور نرم', 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?fit=crop&w=960&q=78&fm=jpg', 0xFFFFA6C8),
    _WallpaperPreset('character-urban', 'شخصیت شهری', 'کاراکتر', 'پرتره مدرن با رنگ‌های سرد', 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?fit=crop&w=960&q=78&fm=jpg', 0xFF8FC9C0),
    _WallpaperPreset('aurora-photo', 'شفق قطبی', 'طبیعت', 'نورهای رنگی در آسمان', 'https://images.unsplash.com/photo-1531366936337-7c912a4589a7?fit=crop&w=960&q=72&fm=jpg', 0xFF65E3C0),
    _WallpaperPreset('mountain', 'کوهستان', 'طبیعت', 'منظره واقعی و آرام', 'https://images.unsplash.com/photo-1500530855697-b586d89ba3ee?fit=crop&w=960&q=72&fm=jpg', 0xFF8DC9A8),
    _WallpaperPreset('ocean-photo', 'اقیانوس', 'طبیعت', 'آب عمیق و موج دریا', 'https://images.unsplash.com/photo-1500375592092-40eb2168fd21?fit=crop&w=960&q=72&fm=jpg', 0xFF59C7E8),
    _WallpaperPreset('forest', 'جنگل مه‌آلود', 'طبیعت', 'سبزی و آرامش طبیعت', 'https://images.unsplash.com/photo-1448375240586-882707db888b?fit=crop&w=960&q=72&fm=jpg', 0xFF86C99C),
    _WallpaperPreset('city', 'شهر در شب', 'شهر و هنر', 'نورهای شهری و خیابان', 'https://images.unsplash.com/photo-1519608487953-e999c86e7455?fit=crop&w=960&q=72&fm=jpg', 0xFFFFA06E),
    _WallpaperPreset('architecture', 'معماری مدرن', 'شهر و هنر', 'خطوط و فرم‌های هنری', 'https://images.unsplash.com/photo-1487958449943-2429e8be8625?fit=crop&w=960&q=72&fm=jpg', 0xFF9AB7FF),
    _WallpaperPreset('starry-mountain', 'شب پرستاره', 'کهکشان', 'کوهستان زیر آسمان ستاره‌ای', 'https://images.unsplash.com/photo-1519681393784-d120267933ba?fit=crop&w=960&q=78&fm=jpg', 0xFF8DAAFF),
    _WallpaperPreset('concert', 'کنسرت زنده', 'موسیقی', 'نور و انرژی اجرای زنده', 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?fit=crop&w=960&q=78&fm=jpg', 0xFFFF8B72),
    _WallpaperPreset('microphone', 'میکروفون', 'موسیقی', 'استیج و صدای حرفه‌ای', 'https://images.unsplash.com/photo-1516280440614-37939bbacd81?fit=crop&w=960&q=78&fm=jpg', 0xFFFFB36B),
    _WallpaperPreset('lake', 'دریاچه آرام', 'طبیعت', 'انعکاس کوه‌ها در آب', 'https://images.unsplash.com/photo-1501785888041-af3ef285b470?fit=crop&w=960&q=78&fm=jpg', 0xFF76C9D7),
    _WallpaperPreset('green-hills', 'تپه‌های سبز', 'طبیعت', 'منظره باز و سرسبز', 'https://images.unsplash.com/photo-1470770841072-f978cf4d019e?fit=crop&w=960&q=78&fm=jpg', 0xFF8FCB91),
    _WallpaperPreset('city-skyline', 'آسمان‌خراش‌ها', 'شهر و هنر', 'نمای مدرن شهر', 'https://images.unsplash.com/photo-1519501025264-65ba15a82390?fit=crop&w=960&q=78&fm=jpg', 0xFF8DBBFF),
    _WallpaperPreset('sunrise', 'طلوع خورشید', 'طبیعت', 'نور گرم صبحگاهی', 'https://images.unsplash.com/photo-1470252649378-9c29740c9fa8?fit=crop&w=960&q=78&fm=jpg', 0xFFFFB46F),
  ];

  String category = 'همه';
  String? loadingId;
  bool picking = false;
  int _visiblePresetCount = 12;

  bool get hasImage => appTheme.backgroundImageBytes != null && appTheme.backgroundImageBytes!.isNotEmpty;
  List<_WallpaperPreset> get _categoryPresets => category == 'همه'
      ? presets
      : presets.where((p) => p.category == category).toList();
  List<_WallpaperPreset> get visiblePresets =>
      _categoryPresets.take(_visiblePresetCount).toList();

  Future<Uint8List> _downloadPreset(_WallpaperPreset preset) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final data = await NetworkAssetBundle(Uri.parse(preset.url))
            .load(preset.url)
            .timeout(const Duration(seconds: 45));
        final bytes = data.buffer.asUint8List();
        if (bytes.isEmpty || img.decodeImage(bytes) == null) {
          throw StateError('فایل دریافت‌شده تصویر معتبر نیست.');
        }
        return bytes;
      } catch (error) {
        lastError = error;
        if (attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
        }
      }
    }
    throw StateError('دریافت تصویر ناموفق بود: $lastError');
  }

  Future<Uint8List> _compress(Uint8List source) async {
    final decoded = img.decodeImage(source);
    if (decoded == null) throw StateError('فرمت تصویر پشتیبانی نمی‌شود.');
    final resized = decoded.width > 1800 ? img.copyResize(decoded, width: 1800) : decoded;
    var quality = 88;
    var bytes = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
    while (bytes.length > _maxBytes && quality > 58) {
      quality -= 6;
      bytes = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
    }
    if (bytes.length > _maxBytes) {
      bytes = Uint8List.fromList(img.encodeJpg(img.copyResize(resized, width: 1200), quality: 62));
    }
    if (bytes.length > _maxBytes) throw StateError('حجم تصویر برای ذخیره آفلاین زیاد است.');
    return bytes;
  }

  Future<void> _applyPhoto(Uint8List source, {String style = 'photo_gallery', int? accent}) async {
    final bytes = await _compress(source);
    // Turn off decorative overlays before applying the real photo: the photo
    // must remain clear and must never depend on an optional visual filter.
    await appTheme.setBackgroundEffects(false);
    await appTheme.setBackgroundImageBytes(bytes);

    // Verify that the bytes were written to durable local storage, not merely
    // kept in the current screen's memory.
    final persisted = await loadWallpaperBytes(appTheme.backgroundImagePath);
    if (persisted == null || persisted.isEmpty || img.decodeImage(Uint8List.fromList(persisted)) == null) {
      throw StateError('تصویر روی حافظه گوشی ذخیره نشد؛ دوباره تلاش کن.');
    }

    await appTheme.setBackgroundSeed(0xFF101722);
    if (accent != null) await appTheme.setSeed(accent);
    await appTheme.setBackgroundStyle(style);
  }

  Future<void> _previewPreset(_WallpaperPreset preset) async {
    final apply = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: Text(preset.title),
            leading: IconButton(
              tooltip: 'بازگشت',
              onPressed: () => Navigator.pop(dialogContext, false),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
          body: Column(
            children: [
              Expanded(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: SizedBox.expand(
                    child: preset.localMotion
                        ? Container(
                            color: const Color(0xFF081326),
                            child: ChatWallpaperPattern(
                              style: preset.id,
                              accent: Color(preset.accent),
                            ),
                          )
                        : Image.network(
                            preset.url,
                            cacheWidth: 1800,
                            filterQuality: FilterQuality.high,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('تصویر بارگذاری نشد. اتصال اینترنت را بررسی و دوباره تلاش کن.', textAlign: TextAlign.center),
                              ),
                            ),
                            loadingBuilder: (context, child, progress) => progress == null
                                ? child
                                : const Center(child: CircularProgressIndicator()),
                          ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      icon: const Icon(Icons.wallpaper_rounded),
                      label: const Text('اعمال این پس‌زمینه'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (apply == true && mounted) await _select(preset);
  }

  Future<void> _select(_WallpaperPreset preset) async {
    if (loadingId != null) return;
    setState(() => loadingId = preset.id);
    try {
      if (preset.localMotion) {
        // Built-in animated styles are bundled in the app code: no image
        // request, download, storage quota, or network dependency.
        await appTheme.setBackgroundImage(null);
        await appTheme.setBackgroundEffects(true);
        await appTheme.setBackgroundSeed(0xFF081326);
        await appTheme.setSeed(preset.accent);
        await appTheme.setBackgroundStyle(preset.id);
      } else {
        final downloaded = await _downloadPreset(preset);
        await _applyPhoto(downloaded, style: 'photo_${preset.id}', accent: preset.accent);
      }
      if (!mounted) return;
      HapticFeedback.selectionClick();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(preset.localMotion
            ? 'پس‌زمینه متحرک «${preset.title}» فعال شد؛ کاملاً آفلاین است.'
            : 'پس‌زمینه «${preset.title}» ذخیره شد؛ آفلاین هم نمایش داده می‌شود.')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تصویر ذخیره نشد. اینترنت را بررسی کن و دوباره بزن.')),
      );
    } finally {
      if (mounted) setState(() => loadingId = null);
    }
  }

  Future<void> _pickGallery() async {
    if (picking || loadingId != null) return;
    setState(() => picking = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery, imageQuality: 76, maxWidth: 1400, maxHeight: 1800,
      );
      if (file == null) return;
      await _applyPhoto(await file.readAsBytes());
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('عکس ذخیره شد و بدون اینترنت هم در دسترس است.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('انتخاب تصویر انجام نشد: $e')),
      );
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> _removePhoto() async {
    await appTheme.setBackgroundImage(null);
    await appTheme.setBackgroundStyle('aurora');
    await appTheme.setBackgroundEffects(true);
    if (mounted) setState(() {});
  }

  Widget _bubble(String value, bool mine) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 245),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: mine ? const Color(0xFF147F75) : const Color(0xFF263442),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .16)),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 12)),
    ),
  );

  Widget _preview() {
    final provider = hasImage
        ? MemoryImage(appTheme.backgroundImageBytes!) : null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(23),
      child: Container(
        height: 236,
        decoration: BoxDecoration(
          color: const Color(0xFF101722),
          image: provider == null ? null : DecorationImage(image: provider, fit: BoxFit.cover),
          gradient: provider == null ? const LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFF101722), Color(0xFF263B59)],
          ) : null,
        ),
        child: Stack(children: [
          if (provider == null && appTheme.backgroundEffects)
            Positioned.fill(child: RepaintBoundary(
              child: ChatWallpaperPattern(
                style: appTheme.backgroundStyle,
                accent: Color(appTheme.seed),
              ),
            )),
          Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Colors.black.withValues(alpha: .10), Colors.black.withValues(alpha: .38)]),
          ))),
          Positioned(top: 12, left: 14, right: 14, child: Row(children: [
            const CircleAvatar(radius: 17, backgroundColor: Color(0xFFB6D7F5),
              child: Icon(Icons.person, color: Color(0xFF254A6B), size: 19)),
            const SizedBox(width: 9),
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('گپ‌رسان • پیش‌نمایش گفتگو', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              Text('آنلاین', style: TextStyle(color: Colors.white70, fontSize: 11)),
            ])),
            Icon(Icons.more_vert, color: Colors.white.withValues(alpha: .9)),
          ])),
          Positioned(left: 0, right: 0, bottom: 47, child: _bubble('سلام! این پس‌زمینه چطوره؟', false)),
          Positioned(left: 0, right: 0, bottom: 5, child: _bubble('خیلی زیبا و واضح است ✨', true)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('پس‌زمینه و قالب گفتگو'),
        actions: [if (hasImage) IconButton(
          tooltip: 'حذف تصویر', onPressed: _removePhoto, icon: const Icon(Icons.delete_outline_rounded),
        )],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.palette_rounded)),
            title: const Text('GAPRESAN STUDIO', style: TextStyle(fontWeight: FontWeight.w900)),
            subtitle: const Text('قالب‌های حرفه‌ای، حباب پیام، نوشته و افکت‌های ظاهری'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(
              builder: (_) => const GapresanStudioPage(),
            )),
          ),
        ),
        const SizedBox(height: 10),
        _preview(),
        const SizedBox(height: 18),
        const Text('پس‌زمینه‌های زنده و تصاویر', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        Text('پس‌زمینه‌های زنده داخلی بدون دانلود و اینترنت اجرا می‌شوند. تصاویر واقعی نیز پس از انتخاب روی گوشی ذخیره می‌شوند.',
          style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5)),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: categories.map((item) => ChoiceChip(
          label: Text(item), selected: category == item, onSelected: (_) => setState(() { category = item; _visiblePresetCount = 12; }),
        )).toList()),
        const SizedBox(height: 14),
        GridView.builder(
          shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          itemCount: visiblePresets.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2, mainAxisSpacing: 16, crossAxisSpacing: 16, childAspectRatio: 1.08,
          ),
          itemBuilder: (context, index) {
            final p = visiblePresets[index];
            final busy = loadingId == p.id;
            final selected = p.localMotion ? appTheme.backgroundStyle == p.id : appTheme.backgroundStyle == 'photo_${p.id}';
            return RepaintBoundary(
              child: Material(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(22),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                onTap: loadingId == null ? () => _previewPreset(p) : null,
                child: Stack(fit: StackFit.expand, children: [
                  // Thumbnails only need a small decoded bitmap. The full
                  // image is fetched only when the user opens a preview.
                  if (p.localMotion)
                    TickerMode(
                      enabled: false,
                      child: Container(
                        color: const Color(0xFF081326),
                        child: ChatWallpaperPattern(style: p.id, accent: Color(p.accent)),
                      ),
                    )
                  else
                    Image.network(p.url, cacheWidth: 480, cacheHeight: 420,
                      fit: BoxFit.cover, filterQuality: FilterQuality.medium, gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => Container(
                        color: scheme.surfaceContainerHighest,
                        child: const Center(child: Icon(Icons.broken_image_outlined, size: 30)),
                      ),
                      loadingBuilder: (context, child, progress) => progress == null ? child :
                        Container(color: scheme.surfaceContainerHighest,
                          child: const Center(child: CircularProgressIndicator(strokeWidth: 2))),
                    ),
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xD9000000)], stops: [0.35, 1],
                  ))),
                  Positioned(left: 14, right: 14, bottom: 14, child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
                      Text(p.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 10)),
                    ],
                  )),
                  Positioned(top: 8, right: 8, child: CircleAvatar(
                    radius: 15, backgroundColor: Colors.black.withValues(alpha: .55),
                    child: busy
                      ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Icon(selected ? Icons.check_rounded : Icons.download_rounded, size: 17, color: Colors.white),
                  )),
                ]),
              ),
              ),
            );
          },
        ),
        if (_categoryPresets.length > visiblePresets.length) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: loadingId == null
                ? () => setState(() => _visiblePresetCount += 12)
                : null,
            icon: const Icon(Icons.expand_more_rounded),
            label: Text('نمایش تصاویر بیشتر (${_categoryPresets.length - visiblePresets.length} تصویر باقی‌مانده)'),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: picking || loadingId != null ? null : _pickGallery,
          icon: picking ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.add_photo_alternate_outlined),
          label: Text(picking ? 'در حال ذخیره تصویر…' : 'انتخاب عکس دلخواه از گالری'),
        ),
        const SizedBox(height: 20),
        const Text('رنگ قالب پیام‌ها', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        Text('رنگ حباب پیام‌های ارسالی و ظاهر گفتگو با این انتخاب هماهنگ می‌شود.',
          style: TextStyle(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 10),
        Wrap(spacing: 12, runSpacing: 12, children: const [
          0xFF229ED9, 0xFF18A889, 0xFF8B5CF6, 0xFFE87979,
          0xFFFF9B55, 0xFF4779D8, 0xFFB36AD8, 0xFF64748B,
        ].map((value) => _AccentDot(value: value)).toList()),
        const SizedBox(height: 12),
        Card(child: SwitchListTile(
          value: appTheme.dark,
          onChanged: (value) async { await appTheme.setDark(value); if (mounted) setState(() {}); },
          secondary: Icon(appTheme.dark ? Icons.dark_mode_rounded : Icons.light_mode_rounded),
          title: const Text('حالت تاریک'), subtitle: const Text('ظاهر کلی برنامه و گفتگوها'),
        )),
        Card(child: SwitchListTile(
          value: appTheme.backgroundEffects,
          onChanged: (value) async { await appTheme.setBackgroundEffects(value); if (mounted) setState(() {}); },
          secondary: const Icon(Icons.auto_awesome_rounded),
          title: const Text('افکت نور ملایم'), subtitle: const Text('افکت‌های تزئینی پس‌زمینه'),
        )),
        if (hasImage) OutlinedButton.icon(
          onPressed: _removePhoto, icon: const Icon(Icons.image_not_supported_outlined),
          label: const Text('حذف عکس و بازگشت به پس‌زمینه ساده'),
        ),
        const SizedBox(height: 8),
        Text('تصویر با کیفیت مناسب و حجم کنترل‌شده برای همین حساب ذخیره می‌شود و در گفتگوها، حتی بدون اینترنت، نمایش داده خواهد شد.',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12, height: 1.5)),
      ]),
    );
  }
}

class _AccentDot extends StatefulWidget {
  final int value;
  const _AccentDot({required this.value});

  @override
  State<_AccentDot> createState() => _AccentDotState();
}

class _AccentDotState extends State<_AccentDot> {
  @override
  Widget build(BuildContext context) {
    final selected = appTheme.seed == widget.value;
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: () async {
        await appTheme.setSeed(widget.value);
        if (mounted) setState(() {});
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160), width: 42, height: 42,
        decoration: BoxDecoration(
          color: Color(widget.value), shape: BoxShape.circle,
          border: Border.all(color: selected ? Theme.of(context).colorScheme.onSurface : Colors.transparent, width: selected ? 3 : 1),
        ),
        child: selected ? const Icon(Icons.check, color: Colors.white, size: 19) : null,
      ),
    );
  }
}
