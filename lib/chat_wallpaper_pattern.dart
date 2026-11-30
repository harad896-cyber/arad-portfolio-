import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Lightweight, decorative patterns for the conversation canvas.
class ChatWallpaperPattern extends StatelessWidget {
  const ChatWallpaperPattern({super.key, required this.style, required this.accent});
  final String style;
  final Color accent;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(painter: _ChatWallpaperPainter(style, accent), child: const SizedBox.expand()),
  );
}

class _ChatWallpaperPainter extends CustomPainter {
  const _ChatWallpaperPainter(this.style, this.accent);
  final String style;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final soft = Paint()..color = accent.withValues(alpha: .07)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28);
    canvas.drawCircle(Offset(size.width * .84, size.height * .16), (math.min(size.width, size.height) * .22).toDouble(), soft);
    soft.color = accent.withValues(alpha: .045);
    canvas.drawCircle(Offset(size.width * .12, size.height * .78), (math.min(size.width, size.height) * .28).toDouble(), soft);

    switch (style) {
      case 'galaxy':
      case 'orbit':
        final ring = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = accent.withValues(alpha: .13);
        canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .76, size.height * .28), width: size.width * .55, height: size.height * .14), ring);
        canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .76, size.height * .28), width: size.width * .40, height: size.height * .10), ring..color = Colors.white.withValues(alpha: .07));
        for (var i = 0; i < 54; i++) {
          final x = ((i * 73 + 19) % 997) / 997 * size.width;
          final y = ((i * 137 + 41) % 991) / 991 * size.height;
          canvas.drawCircle(Offset(x, y), .7 + (i % 3) * .45, Paint()..color = Colors.white.withValues(alpha: .16 + (i % 4) * .035));
        }
        break;
      case 'music':
        final wave = Paint()..strokeCap = StrokeCap.round..strokeWidth = 2.4;
        for (var i = 0; i < 44; i++) {
          final x = size.width * (i + 1) / 45;
          final envelope = math.sin(i / 43 * math.pi).abs();
          final h = 7 + (math.sin(i * 1.71).abs() * 28 + (i % 4) * 3) * envelope;
          wave.color = accent.withValues(alpha: .10 + envelope * .13);
          canvas.drawLine(Offset(x, size.height * .73 - h / 2), Offset(x, size.height * .73 + h / 2), wave);
        }
        break;
      case 'aurora':
        for (var i = 0; i < 4; i++) {
          final path = Path()
            ..moveTo(-size.width * .1, size.height * (.20 + i * .11))
            ..cubicTo(size.width * .25, size.height * (.02 + i * .12), size.width * .58, size.height * (.42 + i * .06), size.width * 1.1, size.height * (.12 + i * .14));
          canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 28 + i * 8..strokeCap = StrokeCap.round..color = accent.withValues(alpha: .035 + i * .01)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16));
        }
        break;
      case 'ocean':
        for (var i = 0; i < 5; i++) {
          final y = size.height * (.50 + i * .10);
          final path = Path()..moveTo(-8, y)..cubicTo(size.width * .25, y - 28, size.width * .58, y + 30, size.width + 8, y - 16);
          canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = accent.withValues(alpha: .09 + i * .012));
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
            ..color = (i.isEven ? accent : const Color(0xFF7C6BFF)).withValues(alpha: .045)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22));
        }
        for (var i = 0; i < 72; i++) {
          final x = ((i * 97 + 31) % 991) / 991 * size.width;
          final y = ((i * 173 + 17) % 983) / 983 * size.height;
          canvas.drawCircle(Offset(x, y), .7 + (i % 4) * .35,
              Paint()..color = Colors.white.withValues(alpha: .13 + (i % 3) * .035));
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
        final dots = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = accent.withValues(alpha: .07);
        for (var i = 0; i < 8; i++) {
          final rect = Rect.fromLTWH(size.width * (.08 + i * .12), size.height * (.12 + (i % 3) * .2), 30 + i * 4, 30 + i * 4);
          canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)), dots);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _ChatWallpaperPainter old) => old.style != style || old.accent != accent;
}
