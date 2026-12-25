import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ProfileLiveBackground extends StatefulWidget {
  final String profileId;
  final bool editable;

  const ProfileLiveBackground({
    super.key,
    required this.profileId,
    this.editable = true,
  });

  @override
  State<ProfileLiveBackground> createState() => _ProfileLiveBackgroundState();
}

class _ProfileLiveBackgroundState extends State<ProfileLiveBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _styles = <String, (String, Color, Color, Color)>{
    'aurora': ('شفق قطبی', Color(0xFF071D35), Color(0xFF087E83), Color(0xFF8A65C7)),
    'galaxy': ('کهکشان', Color(0xFF090B2B), Color(0xFF34246F), Color(0xFFB34E91)),
    'ocean': ('اقیانوس زنده', Color(0xFF052B45), Color(0xFF087C9B), Color(0xFF48C6B5)),
    'neon': ('شهر نئونی', Color(0xFF180C32), Color(0xFF8B236D), Color(0xFF167F9C)),
    'sunset': ('غروب رویایی', Color(0xFF35152F), Color(0xFFB64D5D), Color(0xFFE7A45A)),
    'mint': ('شب زمردی', Color(0xFF062C2A), Color(0xFF087A67), Color(0xFF8EBE75)),
  };

  late final AnimationController _controller;
  String _style = 'aurora';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 30),
    )..repeat();
    _load();
  }

  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (_tickerEnabled == enabled) return;
    _tickerEnabled = enabled;
    if (enabled && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _controller.repeat();
    } else {
      _controller.stop(canceled: false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _tickerEnabled) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop(canceled: false);
    }
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('gapresan_profile_live_bg_${widget.profileId}');
      if (mounted && saved != null && _styles.containsKey(saved)) {
        setState(() => _style = saved);
      }
    } catch (_) {
      // Keep the default animated background available offline.
    } finally {
      if (mounted) setState(() => _ready = true);
    }
  }

  Future<void> _choose(String value) async {
    setState(() => _style = value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('gapresan_profile_live_bg_${widget.profileId}', value);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('پس‌زمینه زنده پروفایل ذخیره شد.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ذخیره تنظیم انجام نشد؛ دوباره تلاش کن.')),
        );
      }
    }
  }

  Future<void> _openPicker() async {
    if (!widget.editable) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('پس‌زمینه متحرک پروفایل',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 5),
              const Text('حرکت نرم و زنده؛ بدون دانلود تصویر و قابل استفاده آفلاین.',
                  style: TextStyle(fontSize: 12)),
              const SizedBox(height: 14),
              ..._styles.entries.map((entry) {
                final colors = entry.value;
                final active = _style == entry.key;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                      side: BorderSide(
                        color: active ? Theme.of(sheetContext).colorScheme.primary : Theme.of(sheetContext).dividerColor,
                        width: active ? 2 : 1,
                      ),
                    ),
                    leading: Container(
                      width: 52,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [colors.$2, colors.$3, colors.$4],
                        ),
                      ),
                      child: const Icon(Icons.auto_awesome_rounded, color: Colors.white),
                    ),
                    title: Text(colors.$1, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(active ? 'انتخاب‌شده' : 'پیش‌نمایش متحرک'),
                    trailing: active ? const Icon(Icons.check_circle_rounded, color: Colors.green) : null,
                    onTap: () => Navigator.pop(sheetContext, entry.key),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
    if (selected != null) await _choose(selected);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _styles[_style]!;
    return Semantics(
      label: 'پس‌زمینه متحرک پروفایل: ${colors.$1}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          height: 142,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) => CustomPaint(
                    painter: _ProfileLivePainter(
                      progress: _controller.value,
                      colors: [colors.$2, colors.$3, colors.$4],
                    ),
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black.withValues(alpha: .02), Colors.black.withValues(alpha: .38)],
                  ),
                ),
              ),
              Positioned(
                right: 15,
                bottom: 13,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.motion_photos_on_rounded, color: Colors.white, size: 17),
                    const SizedBox(width: 7),
                    Text(colors.$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    if (widget.editable) ...[
                      const SizedBox(width: 12),
                      Material(
                        color: Colors.white.withValues(alpha: .18),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _openPicker,
                          child: const Padding(
                            padding: EdgeInsets.all(9),
                            child: Icon(Icons.tune_rounded, color: Colors.white, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!_ready)
                const Positioned(left: 12, top: 10,
                  child: SizedBox(width: 13, height: 13,
                    child: CircularProgressIndicator(strokeWidth: 1.5, color: Colors.white))),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileLivePainter extends CustomPainter {
  final double progress;
  final List<Color> colors;

  const _ProfileLivePainter({required this.progress, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final base = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1 + 2 * math.sin(progress * math.pi * 2), -1),
        end: Alignment(1, 1),
        colors: colors,
      ).createShader(rect);
    canvas.drawRect(rect, base);

    final glowPaint = Paint();
    for (var i = 0; i < 4; i++) {
      final phase = progress * math.pi * 2 + i * math.pi / 2;
      final center = Offset(
        size.width * (.5 + .38 * math.sin(phase * .7 + i)),
        size.height * (.48 + .42 * math.cos(phase + i * .8)),
      );
      final glowColor = colors[(i + 1) % colors.length];
      final glowRadius = 34 + 12 * math.sin(phase).abs();
      glowPaint.shader = RadialGradient(
        colors: [glowColor.withValues(alpha: .52), glowColor.withValues(alpha: .16), glowColor.withValues(alpha: 0)],
        stops: const [0, .52, 1],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
      canvas.drawCircle(center, glowRadius, glowPaint);
    }

    final stars = Paint()..color = Colors.white.withValues(alpha: .58);
    for (var i = 0; i < 16; i++) {
      final x = ((i * 73.17) % 997) / 997 * size.width;
      final y = ((i * 41.73) % 389) / 389 * size.height;
      final twinkle = .25 + .75 * ((math.sin(progress * math.pi * 2 + i * 1.7) + 1) / 2);
      stars.color = Colors.white.withValues(alpha: twinkle * .72);
      canvas.drawCircle(Offset(x, y), i % 5 == 0 ? 1.5 : .8, stars);
    }

    final wave = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withValues(alpha: .19);
    for (var layer = 0; layer < 2; layer++) {
      final path = Path();
      final yBase = size.height * (.56 + layer * .13);
      for (var x = 0.0; x <= size.width; x += 8) {
        final y = yBase + math.sin((x / size.width * math.pi * 2) + progress * math.pi * 2 + layer) * (8 + layer * 3);
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, wave);
    }
  }

  @override
  bool shouldRepaint(covariant _ProfileLivePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.colors != colors;
}
