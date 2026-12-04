import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Lightweight, decorative patterns for the conversation canvas.
class ChatWallpaperPattern extends StatefulWidget {
  const ChatWallpaperPattern({super.key, required this.style, required this.accent, this.animate = true});
  final String style;
  final Color accent;
  final bool animate;

  @override
  State<ChatWallpaperPattern> createState() => _ChatWallpaperPatternState();
}

class _ChatWallpaperPatternState extends State<ChatWallpaperPattern>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _motion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _motion = AnimationController(vsync: this, duration: const Duration(seconds: 28));
    if (widget.animate) _motion.repeat();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (widget.animate && !_motion.isAnimating) _motion.repeat();
    } else {
      _motion.stop(canceled: false);
    }
  }

  @override
  void didUpdateWidget(covariant ChatWallpaperPattern oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      if (widget.animate && !_motion.isAnimating) _motion.repeat();
      if (!widget.animate && _motion.isAnimating) _motion.stop(canceled: false);
    }
    if (oldWidget.style != widget.style || oldWidget.accent != widget.accent) {
      // Keep the same smooth motion phase when a user changes the wallpaper.
      if (widget.animate && !_motion.isAnimating) _motion.repeat();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _motion,
        builder: (context, _) {
          final t = _motion.value * math.pi * 2;
          return Transform.translate(
            offset: Offset(math.sin(t) * 7, math.cos(t * .7) * 5),
            child: Transform.scale(
              scale: 1.025 + math.sin(t) * .012,
              child: CustomPaint(
                painter: _ChatWallpaperPainter(widget.style, widget.accent, progress: _motion.value),
                child: const SizedBox.expand(),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _ChatWallpaperPainter extends CustomPainter {
  const _ChatWallpaperPainter(this.style, this.accent, {required this.progress});
  final String style;
  final Color accent;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final soft = Paint()..color = accent.withValues(alpha: .18)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30);
    canvas.drawCircle(Offset(size.width * .84, size.height * .16), (math.min(size.width, size.height) * .22).toDouble(), soft);
    soft.color = accent.withValues(alpha: .12);
    canvas.drawCircle(Offset(size.width * .12, size.height * .78), (math.min(size.width, size.height) * .28).toDouble(), soft);

    switch (style) {
      case 'galaxy':
      case 'orbit':
        final ring = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = accent.withValues(alpha: .28);
        canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .76, size.height * .28), width: size.width * .55, height: size.height * .14), ring);
        canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .76, size.height * .28), width: size.width * .40, height: size.height * .10), ring..color = Colors.white.withValues(alpha: .07));
        for (var i = 0; i < 54; i++) {
          final phase = progress * math.pi * 2 + i * .73;
          final x = ((i * 73 + 19) % 997) / 997 * size.width + math.sin(phase) * (2 + i % 4);
          final y = ((i * 137 + 41) % 991) / 991 * size.height + math.cos(phase * .65) * 3;
          final twinkle = .24 + .42 * ((math.sin(phase * 1.4) + 1) / 2);
          canvas.drawCircle(Offset(x, y), .7 + (i % 3) * .45, Paint()..color = Colors.white.withValues(alpha: twinkle));
        }
        break;
      case 'neon':
      case 'city':
        for (var i = 0; i < 6; i++) {
          final phase = progress * math.pi * 2 + i * .85;
          final path = Path()
            ..moveTo(-size.width * .1, size.height * (.18 + i * .12))
            ..cubicTo(size.width * .22, size.height * (.04 + i * .12) + math.sin(phase) * 22,
                size.width * .62, size.height * (.42 + i * .05) - math.cos(phase) * 18,
                size.width * 1.1, size.height * (.16 + i * .12));
          canvas.drawPath(path, Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 18 + i * 5
            ..color = (i.isEven ? accent : const Color(0xFFFF4FD8)).withValues(alpha: .13)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
        }
        break;
      case 'music':
        final wave = Paint()..strokeCap = StrokeCap.round..strokeWidth = 2.4;
        for (var i = 0; i < 44; i++) {
          final x = size.width * (i + 1) / 45;
          final envelope = math.sin(i / 43 * math.pi).abs();
          final pulse = .65 + .35 * math.sin(progress * math.pi * 2 + i * .42).abs();
          final h = 7 + (math.sin(i * 1.71 + progress * math.pi * 2).abs() * 28 + (i % 4) * 3) * envelope * pulse;
          wave.color = accent.withValues(alpha: .10 + envelope * .13);
          canvas.drawLine(Offset(x, size.height * .73 - h / 2), Offset(x, size.height * .73 + h / 2), wave);
        }
        break;
      case 'aurora':
        for (var i = 0; i < 4; i++) {
          final path = Path()
            ..moveTo(-size.width * .1, size.height * (.20 + i * .11))
            ..cubicTo(size.width * .25, size.height * (.02 + i * .12) + math.sin(progress * math.pi * 2 + i) * 13, size.width * .58, size.height * (.42 + i * .06) - math.sin(progress * math.pi * 2 + i) * 9, size.width * 1.1, size.height * (.12 + i * .14));
          canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 28 + i * 8..strokeCap = StrokeCap.round..color = accent.withValues(alpha: .10 + i * .025)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16));
        }
        break;
      case 'ocean':
        for (var i = 0; i < 5; i++) {
          final y = size.height * (.50 + i * .10);
          final drift = math.sin(progress * math.pi * 2 + i * .8) * 11;
          final path = Path()..moveTo(-8, y + drift)..cubicTo(size.width * .25, y - 28 - drift, size.width * .58, y + 30 + drift, size.width + 8, y - 16 + drift);
          canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = accent.withValues(alpha: .18 + i * .025));
        }
        break;
      case 'anime':
      case 'anime-night':
        // Quiet moonlit anime-inspired sky: drifting petals and twinkling stars.
        final moon = Offset(size.width * .78, size.height * .20);
        canvas.drawCircle(moon, (math.min(size.width, size.height) * .095).toDouble(),
            Paint()..color = const Color(0xFFFFE9C9).withValues(alpha: .13));
        for (var i = 0; i < 34; i++) {
          final x = ((i * 83 + 17) % 991) / 991 * size.width;
          final y = ((i * 149 + 41) % 983) / 983 * size.height;
          final twinkle = .24 + .42 * ((math.sin(progress * math.pi * 2 + i) + 1) / 2);
          canvas.drawCircle(Offset(x, y), i % 6 == 0 ? 1.8 : .9,
              Paint()..color = Colors.white.withValues(alpha: twinkle));
        }
        for (var i = 0; i < 9; i++) {
          final phase = progress * math.pi * 2 + i * 1.7;
          final x = ((i * 127 + 70) % 997) / 997 * size.width + math.sin(phase) * 13;
          final y = ((i * 191 + 100) % 983) / 983 * size.height + math.cos(phase * .7) * 17;
          canvas.save();
          canvas.translate(x, y);
          canvas.rotate(phase * .18);
          final petal = Paint()..color = const Color(0xFFFFB6D1).withValues(alpha: .22);
          canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 5, height: 11), petal);
          canvas.restore();
        }
        break;
      case 'cat':
      case 'cat-dream':
        // Minimal floating cat silhouettes keep the central reading area calm.
        for (var i = 0; i < 4; i++) {
          final phase = progress * math.pi * 2 + i * math.pi / 2;
          final center = Offset(size.width * (.18 + i * .21) + math.sin(phase) * 8,
              size.height * (.20 + (i % 2) * .48) + math.cos(phase) * 7);
          final r = 19.0 + (i % 2) * 4;
          final paint = Paint()..color = accent.withValues(alpha: .13);
          canvas.drawCircle(center, r, paint);
          final ears = Path()
            ..moveTo(center.dx - r * .72, center.dy - r * .35)
            ..lineTo(center.dx - r * .62, center.dy - r * 1.18)
            ..lineTo(center.dx - r * .05, center.dy - r * .68)
            ..moveTo(center.dx + r * .05, center.dy - r * .68)
            ..lineTo(center.dx + r * .62, center.dy - r * 1.18)
            ..lineTo(center.dx + r * .72, center.dy - r * .35);
          canvas.drawPath(ears, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..strokeCap = StrokeCap.round..color = accent.withValues(alpha: .18));
          final tail = Path()
            ..moveTo(center.dx + r * .7, center.dy + r * .3)
            ..cubicTo(center.dx + r * 1.8, center.dy + r * .1, center.dx + r * 1.3, center.dy - r * .8, center.dx + r * 1.9, center.dy - r * .65);
          canvas.drawPath(tail, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..strokeCap = StrokeCap.round..color = accent.withValues(alpha: .16));
        }
        break;
      case 'emerald':
        for (var i = 0; i < 6; i++) {
          final phase = progress * math.pi * 2 + i * .9;
          final rect = Rect.fromCenter(
            center: Offset(size.width * (.2 + i * .13) + math.sin(phase) * 10,
                size.height * (.22 + (i % 3) * .25)),
            width: size.width * (.22 + (i % 2) * .05), height: size.height * .13);
          canvas.drawOval(rect, Paint()..style = PaintingStyle.stroke..strokeWidth = 2
            ..color = const Color(0xFF62E6B5).withValues(alpha: .08));
        }
        break;
      case 'underwater':
        for (var i = 0; i < 22; i++) {
          final phase = (progress + i / 22) % 1.0;
          final x = ((i * 71 + 23) % 997) / 997 * size.width + math.sin(phase * math.pi * 2 + i) * 8;
          final y = size.height * (1 - phase);
          final radius = 2.0 + (i % 4) * 1.7;
          canvas.drawCircle(Offset(x, y), radius, Paint()..style = PaintingStyle.stroke
            ..strokeWidth = 1.1..color = const Color(0xFF8DEBFF).withValues(alpha: .10 + (i % 3) * .035));
        }
        for (var i = 0; i < 4; i++) {
          final path = Path()..moveTo(0, size.height * (.58 + i * .09));
          for (var x = 0.0; x <= size.width; x += 12) {
            final y = size.height * (.58 + i * .09) + math.sin(x / size.width * math.pi * 2 + progress * math.pi * 2 + i) * 9;
            path.lineTo(x, y);
          }
          canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6
            ..color = const Color(0xFF75DFF0).withValues(alpha: .10));
        }
        break;
      case 'neon':
        final grid = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = accent.withValues(alpha: .075);
        for (var i = -4; i < 12; i++) {
          final x = i * size.width / 7;
          canvas.drawLine(Offset(x, 0), Offset(x + size.height * .32, size.height), grid);
          canvas.drawLine(Offset(x, size.height), Offset(x + size.height * .32, 0), grid);
        }
        break;
      case 'nebula':
        for (var i = 0; i < 5; i++) {
          final path = Path()
            ..moveTo(-size.width * .12, size.height * (.18 + i * .12))
            ..cubicTo(size.width * .22, size.height * (.02 + i * .08),
                size.width * .62, size.height * (.44 + i * .05),
                size.width * 1.12, size.height * (.16 + i * .11));
          canvas.drawPath(path, Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 34 + i * 7
            ..color = (i.isEven ? accent : const Color(0xFF7C6BFF)).withValues(alpha: .11)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22));
        }
        for (var i = 0; i < 72; i++) {
          final x = ((i * 97 + 31) % 991) / 991 * size.width;
          final y = ((i * 173 + 17) % 983) / 983 * size.height;
          final shimmer = .10 + .18 * ((math.sin(progress * math.pi * 2 + i * .5) + 1) / 2);
          canvas.drawCircle(Offset(x + math.sin(progress * math.pi * 2 + i) * 2, y), .7 + (i % 4) * .35,
              Paint()..color = Colors.white.withValues(alpha: shimmer));
        }
        break;
      case 'silk':
        for (var i = 0; i < 7; i++) {
          final path = Path()
            ..moveTo(-size.width * .1, size.height * (.18 + i * .105))
            ..cubicTo(size.width * .28, size.height * (.02 + i * .105),
                size.width * .58, size.height * (.40 + i * .07),
                size.width * 1.1, size.height * (.20 + i * .09));
          canvas.drawPath(path, Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = i.isEven ? 2.2 : 1.0
            ..color = accent.withValues(alpha: i.isEven ? .105 : .055));
        }
        break;
      case 'constellation':
        final stars = <Offset>[];
        for (var i = 0; i < 24; i++) {
          final x = ((i * 173 + 47) % 997) / 997 * size.width;
          final y = ((i * 251 + 89) % 991) / 991 * size.height;
          stars.add(Offset(x, y));
        }
        final lines = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8
          ..color = accent.withValues(alpha: .13);
        for (var i = 0; i < stars.length - 1; i += 3) {
          canvas.drawLine(stars[i], stars[i + 1], lines);
          if (i + 2 < stars.length) canvas.drawLine(stars[i + 1], stars[i + 2], lines);
        }
        for (var i = 0; i < stars.length; i++) {
          canvas.drawCircle(stars[i], i % 5 == 0 ? 2.0 : 1.1,
              Paint()..color = Colors.white.withValues(alpha: i % 5 == 0 ? .45 : .22));
        }
        break;
      default:
        final dots = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = accent.withValues(alpha: .15);
        for (var i = 0; i < 8; i++) {
          final rect = Rect.fromLTWH(size.width * (.08 + i * .12), size.height * (.12 + (i % 3) * .2), 30 + i * 4, 30 + i * 4);
          canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)), dots);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _ChatWallpaperPainter old) =>
      old.style != style || old.accent != accent || old.progress != progress;
}


/// Shared wallpaper color treatment used by both the settings preview and live chats.
Color chatWallpaperBaseColor(int seed, bool dark) => dark
    ? Color.alphaBlend(Color(seed).withValues(alpha: .48), const Color(0xFF090A0F))
    : Color(seed);

Gradient? chatWallpaperGradient({
  required int seed,
  required bool dark,
  required Color primary,
  required bool enabled,
}) {
  if (!enabled) return null;
  final base = chatWallpaperBaseColor(seed, dark);
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      base,
      Color.alphaBlend(primary.withValues(alpha: .045), base),
      base,
    ],
  );
}

ColorFilter chatWallpaperImageFilter(bool dark) => ColorFilter.mode(
  (dark ? Colors.black : Colors.white).withValues(alpha: dark ? .08 : .025),
  BlendMode.darken,
);

/// Slow, isolated ambient glow shared by preview and live conversation backgrounds.
class ChatWallpaperGlow extends StatefulWidget {
  final bool enabled;
  final Color primary;
  const ChatWallpaperGlow({super.key, required this.enabled, required this.primary});

  @override
  State<ChatWallpaperGlow> createState() => _ChatWallpaperGlowState();
}

class _ChatWallpaperGlowState extends State<ChatWallpaperGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 22),
    );
    if (widget.enabled) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant ChatWallpaperGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.enabled && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = Curves.easeInOutSine.transform(_controller.value);
              return Stack(
                children: [
                  Positioned(
                    top: -92 + (t * 16),
                    right: -76 + (t * 12),
                    width: 285,
                    height: 285,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          widget.primary.withValues(alpha: .17),
                          widget.primary.withValues(alpha: .055),
                          Colors.transparent,
                        ]),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 54 + (t * 14),
                    left: -96 + (t * 10),
                    width: 300,
                    height: 300,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          Color(0x1A36B8FF),
                          Color(0x0636B8FF),
                          Colors.transparent,
                        ]),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
