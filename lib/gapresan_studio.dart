import 'package:flutter/material.dart';
import 'main.dart' show appAccessibility, appTheme;
import 'chat_ui/chat_theme.dart';
import 'chat_ui/chat_appearance.dart' show gapResanOutgoingBubbleColor, gapResanOutgoingBubbleLabels, showOutgoingBubbleColorPicker;

class GapresanStudioPage extends StatefulWidget {
  const GapresanStudioPage({super.key});

  @override
  State<GapresanStudioPage> createState() => _GapresanStudioPageState();
}

class _GapresanStudioPageState extends State<GapresanStudioPage> {
  static const _presets = <_StudioPreset>[
    _StudioPreset('آبی شیشه‌ای', 0xFF229ED9, true, Icons.blur_on_rounded),
    _StudioPreset('زمردی آرام', 0xFF18A889, true, Icons.eco_rounded),
    _StudioPreset('بنفش نئونی', 0xFF8B5CF6, true, Icons.auto_awesome_rounded),
    _StudioPreset('گرافیتی تیره', 0xFF64748B, true, Icons.nightlight_round),
    _StudioPreset('مرجانی روشن', 0xFFE87979, false, Icons.wb_sunny_outlined),
    _StudioPreset('طلایی گرم', 0xFFFF9B55, false, Icons.light_mode_outlined),
    _StudioPreset('مینیمال روشن', 0xFF607D8B, false, Icons.layers_outlined),
    _StudioPreset('نیمه‌شب', 0xFF3949AB, true, Icons.dark_mode_rounded),
  ];

  double _fontScale = 1;
  double _glass = .72;
  String _bubble = 'نرم';
  String _outgoingBubbleColor = 'teal';
  String _density = 'متعادل';
  bool _motion = true;
  bool _compactHeader = false;
  bool _showPreview = true;
  bool _saving = false;
  bool _applyingPreset = false;
  bool _highContrast = false;
  String _presetFilter = 'همه';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await appTheme.loadOutgoingBubbleColor();
    if (!mounted) return;
    setState(() {
      _fontScale = appAccessibility.textScale;
      _outgoingBubbleColor = appTheme.outgoingBubbleColor;
      _glass = appTheme.studioGlass;
      _bubble = appTheme.studioBubbleStyle;
      _density = appTheme.studioDensity;
      _motion = appTheme.studioMotion;
      _compactHeader = appTheme.studioCompactHeader;
      _showPreview = appTheme.studioPreview;
      _highContrast = appAccessibility.highContrast;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await appAccessibility.setTextScale(_fontScale);
      await appAccessibility.setHighContrast(_highContrast);
      await appTheme.setStudioOptions(
        bubbleStyle: _bubble,
        density: _density,
        glass: _glass,
        motion: _motion,
        compactHeader: _compactHeader,
        preview: _showPreview,
      );
      await appTheme.setOutgoingBubbleColor(_outgoingBubbleColor);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تنظیمات استودیو روی همین دستگاه ذخیره شد.')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ذخیره تنظیمات انجام نشد؛ دوباره تلاش کنید.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reset() async {
    setState(() {
      _fontScale = 1;
      _glass = .72;
      _bubble = 'نرم';
      _outgoingBubbleColor = 'teal';
      _density = 'متعادل';
      _motion = true;
      _compactHeader = false;
      _showPreview = true;
      _highContrast = false;
    });
    await appTheme.setSeed(0xFF168C87);
    await appTheme.setDark(true);
    await appTheme.setOutgoingBubbleColor('teal');
    await appTheme.setStudioOptions(
      bubbleStyle: 'نرم', density: 'متعادل', glass: .72,
      motion: true, compactHeader: false, preview: true,
    );
    await appAccessibility.setTextScale(1);
    await appAccessibility.setHighContrast(false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تنظیمات ظاهری به حالت پیش‌فرض برگشت.')),
      );
    }
  }

  Future<void> _pickOutgoingBubbleColor() async {
    final selected = await showOutgoingBubbleColorPicker(
      context,
      selected: _outgoingBubbleColor,
    );
    if (selected != null && mounted) {
      setState(() => _outgoingBubbleColor = selected);
    }
  }

  Future<void> _apply(_StudioPreset preset) async {
    if (_applyingPreset || _saving) return;
    setState(() => _applyingPreset = true);
    try {
      await appTheme.applyStudioPreset(
        accent: preset.accent,
        isDark: preset.dark,
      );
      if (!mounted) return;
      setState(() {
        _bubble = 'نرم';
        _density = 'متعادل';
        _glass = .78;
        _motion = true;
        _compactHeader = false;
        _showPreview = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('قالب «${preset.name}» اعمال شد.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اعمال قالب انجام نشد؛ دوباره تلاش کنید.')),
        );
      }
    } finally {
      if (mounted) setState(() => _applyingPreset = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('استودیوی گپ‌رسان'),
        actions: [
          IconButton(
            tooltip: 'ذخیره تنظیمات',
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 34),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: LinearGradient(
                colors: [scheme.primary.withValues(alpha: .24), scheme.surfaceContainerHighest],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: scheme.primary.withValues(alpha: .22)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('استودیوی شخصی‌سازی گپ‌رسان',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text('قالب بساز، ظاهر گفتگو را تنظیم کن و تغییراتت را ذخیره کن.',
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5)),
              const SizedBox(height: 14),
              if (_showPreview) _preview(scheme),
            ]),
          ),
          const SizedBox(height: 26),
          _section('قالب‌های آماده', 'با یک انتخاب، رنگ و حالت روشن یا تاریک برنامه تغییر می‌کند.'),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'همه', label: Text('همه')),
              ButtonSegment(value: 'روشن', label: Text('روشن')),
              ButtonSegment(value: 'تیره', label: Text('تیره')),
            ],
            selected: {_presetFilter},
            onSelectionChanged: (value) => setState(() => _presetFilter = value.first),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, constraints) {
            final visiblePresets = _presets.where((preset) =>
              _presetFilter == 'همه' ||
              (_presetFilter == 'تیره' && preset.dark) ||
              (_presetFilter == 'روشن' && !preset.dark)).toList();
            final columns = constraints.maxWidth < 360 ? 1 : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visiblePresets.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                childAspectRatio: columns == 1 ? 2.9 : .78,
              ),
              itemBuilder: (context, index) {
                final item = visiblePresets[index];
                final selected = appTheme.seed == item.accent && appTheme.dark == item.dark;
                final accent = Color(item.accent);
                return RepaintBoundary(
                  child: Material(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => _apply(item),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: selected ? accent : scheme.outlineVariant,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(children: [
                            Container(
                              width: 38, height: 38,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: .16),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Icon(item.icon, color: accent, size: 21),
                            ),
                            const Spacer(),
                            if (selected) Icon(Icons.check_circle_rounded, color: accent, size: 21),
                          ]),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
                            decoration: BoxDecoration(
                              color: item.dark ? const Color(0xFF171C24) : const Color(0xFFF1F4F7),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(color: accent.withValues(alpha: .20)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Container(
                                    width: 68, height: 10,
                                    decoration: BoxDecoration(
                                      color: accent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 7),
                                Container(
                                  width: 52, height: 8,
                                  decoration: BoxDecoration(
                                    color: item.dark ? Colors.white24 : Colors.black12,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                const SizedBox(height: 7),
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Container(
                                    width: 86, height: 10,
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: .72),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Row(children: [
                            Expanded(child: Text(item.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13))),
                            Text(item.dark ? 'تیره' : 'روشن',
                              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11)),
                          ]),
                          Row(children: [
                            for (final shade in [
                              accent,
                              Color.lerp(accent, scheme.surface, .35)!,
                              item.dark ? const Color(0xFF171C24) : const Color(0xFFF4F6F8),
                            ])
                              Container(
                                width: 22, height: 6,
                                margin: const EdgeInsetsDirectional.only(end: 5),
                                decoration: BoxDecoration(
                                  color: shade,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                          ]),
                        ],
                      ),
                    ),
                  ),
                  ),
                );
              },
            );
          }),
          const SizedBox(height: 22),
          _section('ویرایش نوشته و حباب پیام', 'تنظیمات دلخواه برای خوانایی و شکل گفتگو.'),
          _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _label('اندازه نوشته', '${(_fontScale * 100).round()}٪'),
            Slider(value: _fontScale, min: .85, max: 1.3, divisions: 9,
              onChanged: (v) => setState(() => _fontScale = v)),
            const SizedBox(height: 8),
            _label('شکل حباب پیام'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final style in const ['مدرن', 'مینیمال', 'تلگرامی', 'نرم', 'گرد', 'کپسولی', 'مستطیل'])
                  ChoiceChip(
                    label: Text(style),
                    selected: _bubble == style,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (selected) {
                      if (selected) setState(() => _bubble = style);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _label(
                    'رنگ پیام‌های من',
                    gapResanOutgoingBubbleLabels[_outgoingBubbleColor] ?? 'سبز',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _pickOutgoingBubbleColor,
                  icon: Icon(
                    Icons.palette_outlined,
                    color: gapResanOutgoingBubbleColor(_outgoingBubbleColor),
                  ),
                  label: const Text('انتخاب رنگ'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _label('فشردگی فهرست گفتگو'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'راحت', label: Text('راحت')),
                ButtonSegment(value: 'متعادل', label: Text('متعادل')),
                ButtonSegment(value: 'فشرده', label: Text('فشرده')),
              ],
              selected: {_density},
              onSelectionChanged: (v) => setState(() => _density = v.first),
            ),
          ])),
          const SizedBox(height: 24),
          _section('افکت‌ها و حرکت', 'برای حفظ سرعت، افکت‌ها قابل خاموش‌کردن هستند.'),
          _card(child: Column(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _motion,
              onChanged: (v) => setState(() => _motion = v),
              title: const Text('حرکت‌های نرم'),
              subtitle: const Text('انیمیشن‌های کوتاه و ظریف رابط کاربری'),
            ),
            Divider(color: scheme.outlineVariant),
            _label('شدت شفافیت شیشه‌ای', '${(_glass * 100).round()}٪'),
            Slider(value: _glass, min: .2, max: 1, divisions: 8,
              onChanged: (v) => setState(() => _glass = v)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _compactHeader,
              onChanged: (v) => setState(() => _compactHeader = v),
              title: const Text('سربرگ جمع‌وجور'),
              subtitle: const Text('فضای بیشتر برای دیدن پیام‌ها'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _showPreview,
              onChanged: (v) => setState(() => _showPreview = v),
              title: const Text('نمایش پیش‌نمایش زنده'),
            ),
          ])),
          const SizedBox(height: 24),
          _section('خوانایی و دسترس‌پذیری', 'برای متن واضح‌تر و استفاده راحت‌تر در صفحه‌های کوچک.'),
          _card(child: Column(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _highContrast,
              onChanged: (v) => setState(() => _highContrast = v),
              title: const Text('کنتراست بالا'),
              subtitle: const Text('مرزبندی و خوانایی بیشتر نوشته‌ها'),
            ),
          ])),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: OutlinedButton.icon(
              onPressed: _saving ? null : _reset,
              icon: const Icon(Icons.restart_alt_rounded),
              label: const Text('بازگشت به پیش‌فرض'),
            )),
            const SizedBox(width: 10),
            Expanded(child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_rounded),
              label: const Text('ذخیره تغییرات'),
            )),
          ]),
          const SizedBox(height: 18),
          _section('پس‌زمینه‌های بیشتر', 'برای انتخاب عکس، انیمه، کهکشان، گربه و طرح‌های متحرک.'),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.wallpaper_rounded),
            label: const Text('بازگشت به کتابخانه پس‌زمینه‌ها'),
          ),
          const SizedBox(height: 8),
          Text('تنظیمات ذخیره‌شده روی گفتگو اعمال می‌شوند: اندازه متن، شکل و تراکم حباب‌ها، شفافیت سربرگ و کادر ارسال، و حرکت رابط کاربری.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12, height: 1.5)),
        ],
      ),
    );
  }

  Widget _preview(ColorScheme scheme) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: scheme.surface.withValues(alpha: _glass.clamp(.2, 1)),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: scheme.outlineVariant),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Row(children: [
        CircleAvatar(radius: 15, child: Icon(Icons.person, size: 17)),
        SizedBox(width: 8),
        Text('گفتگوی نمونه', style: TextStyle(fontWeight: FontWeight.w800)),
        Spacer(),
        Icon(Icons.more_horiz_rounded),
      ]),
      const SizedBox(height: 12),
      Align(alignment: AlignmentDirectional.centerStart, child: _bubbleTile('سلام! این پیش‌نمایش قالب گپ‌رسان است.', false, scheme)),
      Align(alignment: AlignmentDirectional.centerEnd, child: _bubbleTile('زیبا، سریع و خوانا ✨', true, scheme)),
    ]),
  );

  Widget _bubbleTile(String text, bool mine, ColorScheme scheme) => Container(
    constraints: const BoxConstraints(maxWidth: 260),
    margin: const EdgeInsets.only(bottom: 7),
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
    decoration: BoxDecoration(
      color: mine
          ? gapResanOutgoingBubbleColor(_outgoingBubbleColor)
          : scheme.surfaceContainerHighest,
      borderRadius: GapResanChatTheme.bubbleRadius(mine, style: _bubble),
      border: Border.all(color: scheme.outlineVariant),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13 * _fontScale,
        color: mine ? Colors.white : scheme.onSurface,
      ),
    ),
  );

  Widget _section(String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
      const SizedBox(height: 3),
      Text(subtitle, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.4)),
    ]),
  );

  Widget _label(String title, [String? value]) => Row(children: [
    Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800))),
    if (value != null) Text(value, style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800)),
  ]);

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: child,
  );
}

class _StudioPreset {
  final String name;
  final int accent;
  final bool dark;
  final IconData icon;
  const _StudioPreset(this.name, this.accent, this.dark, this.icon);
}
