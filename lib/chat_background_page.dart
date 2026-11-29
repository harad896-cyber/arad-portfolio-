import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'chat_wallpaper.dart';
import 'main.dart';

class ChatBackgroundPage extends StatefulWidget {
  const ChatBackgroundPage({super.key});

  @override
  State<ChatBackgroundPage> createState() => _ChatBackgroundPageState();
}

class _ChatBackgroundPageState extends State<ChatBackgroundPage> {
  bool _choosingImage = false;

  static const colors = <int>[
    0xFF11131A, 0xFF17152B, 0xFF10202D, 0xFF20242B,
    0xFF302047, 0xFF173A45, 0xFF3B2437, 0xFF0B1220,
    0xFFF5F5F7, 0xFFEAF4FF, 0xFFEAFBF3, 0xFFFFF4E5,
    0xFFFFEEF5, 0xFFF1ECFF, 0xFF142B52, 0xFF102A27,
    0xFF30231D, 0xFF241F3D, 0xFFE8F2FA, 0xFFE4F7EF,
  ];

  static const colorLabels = <int, String>{
    0xFF11131A: 'ذغالی',
    0xFF17152B: 'بنفش شب',
    0xFF10202D: 'آبی نفتی',
    0xFF20242B: 'خاکستری تیره',
    0xFF302047: 'بنفش عمیق',
    0xFF173A45: 'سبز دریایی',
    0xFF3B2437: 'زرشکی تیره',
    0xFF0B1220: 'سرمه‌ای',
    0xFFF5F5F7: 'سفید روشن',
    0xFFEAF4FF: 'آبی روشن',
    0xFFEAFBF3: 'سبز روشن',
    0xFFFFF4E5: 'کرم',
    0xFFFFEEF5: 'صورتی روشن',
    0xFFF1ECFF: 'یاسی روشن',
    0xFF142B52: 'لاجوردی',
    0xFF102A27: 'زمردی',
    0xFF30231D: 'برنزی',
    0xFF241F3D: 'بنفش مهتابی',
    0xFFE8F2FA: 'یخی',
    0xFFE4F7EF: 'نعنایی',
  };

  ChatWallpaperPreset get _selectedPreset => ChatWallpaperCatalog.all.firstWhere(
    (preset) => preset.id == appTheme.backgroundStyle,
    orElse: () => ChatWallpaperCatalog.all.first,
  );

  Future<void> _chooseGalleryImage() async {
    if (_choosingImage) return;
    setState(() => _choosingImage = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 60,
        maxWidth: 1100,
        maxHeight: 1500,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) throw Exception('تصویر خالی است');
      if (bytes.length > 850 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تصویر خیلی بزرگ است؛ عکس کوچک‌تری انتخاب کن.')),
          );
        }
        return;
      }
      await appTheme.setBackgroundImage(base64Encode(bytes));
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('انتخاب تصویر انجام نشد. دوباره تلاش کن.')),
        );
      }
    } finally {
      if (mounted) setState(() => _choosingImage = false);
    }
  }

  Future<void> _removeGalleryImage() async {
    await appTheme.setBackgroundImage(null);
    if (mounted) setState(() {});
  }

  Future<void> _selectPreset(ChatWallpaperPreset preset) async {
    HapticFeedback.selectionClick();
    await appTheme.setBackgroundImage(null);
    await appTheme.setBackgroundStyle(preset.id);
    await appTheme.setBackgroundSeed(preset.start);
    await appTheme.setSeed(preset.accent);
    await appTheme.setBackgroundEffects(true);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _selectedPreset;
    final hasImage = appTheme.backgroundImageBase64?.isNotEmpty == true;
    final previewText = selected.isDark ? Colors.white : const Color(0xFF172033);

    return Scaffold(
      appBar: AppBar(
        title: const Text('پس‌زمینه و ظاهر گفتگو'),
        actions: [
          IconButton(
            tooltip: 'بازگشت به تنظیمات پیش‌فرض',
            onPressed: () => _selectPreset(ChatWallpaperCatalog.all.firstWhere((p) => p.id == 'aurora')),
            icon: const Icon(Icons.restart_alt_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
        children: [
          Container(
            height: 226,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Color(appTheme.backgroundSeed),
              gradient: hasImage ? null : LinearGradient(
                colors: [Color(selected.start), Color(selected.end)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              image: hasImage
                  ? DecorationImage(
                      image: MemoryImage(base64Decode(appTheme.backgroundImageBase64!)),
                      fit: BoxFit.cover,
                      colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: .18), BlendMode.darken),
                    )
                  : null,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: .8)),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .12), blurRadius: 20, offset: const Offset(0, 8))],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!hasImage)
                  ChatWallpaperOverlay(style: selected.id, accent: Color(selected.accent)),
                if (appTheme.backgroundEffects)
                  Positioned(
                    top: -45,
                    right: -24,
                    child: Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          Color(selected.accent).withValues(alpha: .28),
                          Colors.transparent,
                        ]),
                      ),
                    ),
                  ),
                Positioned(
                  top: 14,
                  right: 14,
                  left: 14,
                  child: Row(
                    children: [
                      const Icon(Icons.lock_rounded, color: Colors.white70, size: 13),
                      const SizedBox(width: 5),
                      const Text('پیش‌نمایش گفتگو', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Icon(Icons.wifi_rounded, color: Colors.white.withValues(alpha: .7), size: 14),
                    ],
                  ),
                ),
                Positioned(
                  right: 14,
                  top: 54,
                  child: _PreviewBubble(
                    text: 'سلام! حالت چطوره؟ 👋',
                    mine: false,
                    textColor: previewText,
                    fill: scheme.surface.withValues(alpha: .88),
                  ),
                ),
                Positioned(
                  left: 14,
                  bottom: 48,
                  child: _PreviewBubble(
                    text: 'عالیه، ممنون ❤️',
                    mine: true,
                    textColor: Colors.white,
                    fill: Color(selected.accent).withValues(alpha: .94),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Container(
                    height: 27,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .20),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white.withValues(alpha: .22)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.emoji_emotions_outlined, color: Colors.white70, size: 14),
                        const SizedBox(width: 8),
                        Text('پیام خود را بنویسید…', style: TextStyle(color: Colors.white.withValues(alpha: .76), fontSize: 10)),
                        const Spacer(),
                        const Icon(Icons.mic_rounded, color: Colors.white70, size: 14),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text('قالب‌های آماده گفتگو', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(20)),
                child: Text('${ChatWallpaperCatalog.all.length} طرح', style: TextStyle(color: scheme.onPrimaryContainer, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'از فضا و کهکشان تا اقیانوس، جنگل، نئون و طرح‌های روشن؛ انتخابت بلافاصله در همین صفحه گفتگو اعمال می‌شود.',
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.45, fontSize: 12.5),
          ),
          const SizedBox(height: 13),
          GridView.builder(
            itemCount: ChatWallpaperCatalog.all.length,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 11,
              crossAxisSpacing: 11,
              childAspectRatio: 1.48,
            ),
            itemBuilder: (context, index) {
              final preset = ChatWallpaperCatalog.all[index];
              final active = !hasImage && appTheme.backgroundStyle == preset.id;
              final foreground = preset.isDark ? Colors.white : const Color(0xFF172033);
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _selectPreset(preset),
                  child: Ink(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(preset.start), Color(preset.end)],
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: active ? scheme.primary : scheme.outlineVariant.withValues(alpha: .65),
                        width: active ? 2.5 : 1,
                      ),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 10, offset: const Offset(0, 4))],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(19),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ChatWallpaperOverlay(style: preset.id, accent: Color(preset.accent)),
                          Positioned(
                            top: 10,
                            right: 11,
                            child: Container(
                              width: 27,
                              height: 27,
                              decoration: BoxDecoration(
                                color: Color(preset.accent).withValues(alpha: .24),
                                shape: BoxShape.circle,
                                border: Border.all(color: foreground.withValues(alpha: .18)),
                              ),
                              child: Icon(
                                active ? Icons.check_rounded : Icons.auto_awesome_rounded,
                                size: 15,
                                color: foreground,
                              ),
                            ),
                          ),
                          Positioned(
                            left: 11,
                            bottom: 11,
                            right: 11,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    preset.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: foreground, fontWeight: FontWeight.w900, fontSize: 12.5),
                                  ),
                                ),
                                Container(
                                  width: 24,
                                  height: 7,
                                  decoration: BoxDecoration(color: Color(preset.accent), borderRadius: BorderRadius.circular(8)),
                                ),
                              ],
                            ),
                          ),
                          if (active)
                            Positioned(
                              left: 9,
                              top: 9,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(10)),
                                child: const Text('فعال', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _choosingImage ? null : _chooseGalleryImage,
            icon: _choosingImage
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.photo_library_outlined),
            label: Text(_choosingImage ? 'در حال انتخاب تصویر…' : 'انتخاب تصویر دلخواه از گالری'),
          ),
          if (hasImage)
            TextButton.icon(
              onPressed: _removeGalleryImage,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('حذف تصویر شخصی و بازگشت به قالب'),
            ),
          const SizedBox(height: 8),
          Card(
            child: SwitchListTile(
              value: appTheme.backgroundEffects,
              onChanged: (value) async {
                HapticFeedback.selectionClick();
                await appTheme.setBackgroundEffects(value);
                if (mounted) setState(() {});
              },
              secondary: Icon(Icons.blur_on_rounded, color: scheme.primary),
              title: const Text('نور و درخشش ملایم'),
              subtitle: const Text('هاله‌های رنگی و نور محیطی؛ در صورت نیاز خاموشش کن.'),
            ),
          ),
          const SizedBox(height: 18),
          Text('رنگ پایه دلخواه', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text('برای تنظیم دستی، یکی از رنگ‌های پایه را انتخاب کن.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: colors.map((value) {
              final active = value == appTheme.backgroundSeed && !hasImage;
              return Tooltip(
                message: active ? '${colorLabels[value]} — انتخاب‌شده' : 'انتخاب ${colorLabels[value]}',
                child: Semantics(
                  button: true,
                  selected: active,
                  label: 'انتخاب رنگ ${colorLabels[value]}',
                  child: GestureDetector(
                    onTap: () async {
                      HapticFeedback.selectionClick();
                      await appTheme.setBackgroundImage(null);
                      await appTheme.setBackgroundSeed(value);
                      if (mounted) setState(() {});
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 45,
                      height: 45,
                      decoration: BoxDecoration(
                        color: Color(value),
                        shape: BoxShape.circle,
                        border: Border.all(color: active ? scheme.primary : scheme.outlineVariant, width: active ? 3 : 1),
                        boxShadow: const [BoxShadow(blurRadius: 7, offset: Offset(0, 3), color: Color(0x22000000))],
                      ),
                      child: active
                          ? Icon(Icons.check_rounded, color: Color(value).computeLuminance() < .35 ? Colors.white : Colors.black87, size: 19)
                          : null,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),
          Text(
            'این ظاهر روی همین حساب و دستگاه ذخیره می‌شود و با بستن برنامه از بین نمی‌رود.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({
    required this.text,
    required this.mine,
    required this.textColor,
    required this.fill,
  });

  final String text;
  final bool mine;
  final Color textColor;
  final Color fill;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 210),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.only(
        topLeft: const Radius.circular(16),
        topRight: const Radius.circular(16),
        bottomLeft: Radius.circular(mine ? 16 : 5),
        bottomRight: Radius.circular(mine ? 5 : 16),
      ),
      border: Border.all(color: Colors.white.withValues(alpha: .16)),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .10), blurRadius: 9, offset: const Offset(0, 3))],
    ),
    child: Text(text, style: TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.w700)),
  );
}
