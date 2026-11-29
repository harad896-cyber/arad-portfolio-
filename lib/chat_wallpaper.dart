import 'dart:math' as math;
import 'package:flutter/material.dart';

/// User-selectable conversation wallpapers. These affect the chat canvas only,
/// keeping message text and controls readable above the artwork.
class ChatWallpaperPreset {
  const ChatWallpaperPreset({
    required this.id,
    required this.name,
    required this.start,
    required this.end,
    required this.accent,
  });

  final String id;
  final String name;
  final int start;
  final int end;
  final int accent;

  bool get isDark => Color(start).computeLuminance() < .42;
}

class ChatWallpaperCatalog {
  ChatWallpaperCatalog._();

  static const all = <ChatWallpaperPreset>[
    ChatWallpaperPreset(id: 'space', name: 'فضای ستاره‌ای', start: 0xFF080D22, end: 0xFF211746, accent: 0xFF9C8BFF),
    ChatWallpaperPreset(id: 'galaxy', name: 'کهکشان بنفش', start: 0xFF160D2D, end: 0xFF321A52, accent: 0xFFCF8BFF),
    ChatWallpaperPreset(id: 'aurora', name: 'شفق قطبی', start: 0xFF08272D, end: 0xFF102B42, accent: 0xFF62E6C5),
    ChatWallpaperPreset(id: 'ocean', name: 'اقیانوس آرام', start: 0xFF082C43, end: 0xFF0D4D63, accent: 0xFF62D6F5),
    ChatWallpaperPreset(id: 'deep_sea', name: 'اعماق دریا', start: 0xFF061B2C, end: 0xFF103B52, accent: 0xFF36B8FF),
    ChatWallpaperPreset(id: 'neon', name: 'نئون شب', start: 0xFF171329, end: 0xFF261B3F, accent: 0xFFFF72C6),
    ChatWallpaperPreset(id: 'violet', name: 'بنفش سینمایی', start: 0xFF241536, end: 0xFF49265E, accent: 0xFFB78BFA),
    ChatWallpaperPreset(id: 'sunset', name: 'غروب نارنجی', start: 0xFF3D2028, end: 0xFF75402F, accent: 0xFFFFB36B),
    ChatWallpaperPreset(id: 'forest', name: 'جنگل مه‌آلود', start: 0xFF102B25, end: 0xFF1D4739, accent: 0xFF86D6A5),
    ChatWallpaperPreset(id: 'rose', name: 'رز مخملی', start: 0xFF351C2C, end: 0xFF5B2B46, accent: 0xFFFF91B8),
    ChatWallpaperPreset(id: 'ice', name: 'یخ کریستالی', start: 0xFFEAF5FC, end: 0xFFD7EAF7, accent: 0xFF397FBA),
    ChatWallpaperPreset(id: 'desert', name: 'شن طلایی', start: 0xFF3D3024, end: 0xFF6D5135, accent: 0xFFE9BE78),
    ChatWallpaperPreset(id: 'graphite', name: 'گرافیت مینیمال', start: 0xFF202631, end: 0xFF303A48, accent: 0xFF9FB4CE),
    ChatWallpaperPreset(id: 'mint', name: 'نعنایی روشن', start: 0xFFE7F6EF, end: 0xFFD8F0E6, accent: 0xFF238B69),
    ChatWallpaperPreset(id: 'lavender', name: 'یاسی روشن', start: 0xFFF0EAFE, end: 0xFFE6DDFC, accent: 0xFF8B68D8),
    ChatWallpaperPreset(id: 'music', name: 'موج موسیقی', start: 0xFF101B32, end: 0xFF24365A, accent: 0xFF6CB8FF),
    ChatWallpaperPreset(id: 'orbit', name: 'مدار سیاره‌ها', start: 0xFF10172A, end: 0xFF1E3150, accent: 0xFF80C8FF),
    ChatWallpaperPreset(id: 'coral', name: 'مرجانی گرم', start: 0xFF49252A, end: 0xFF783C42, accent: 0xFFFFA08C),
    ChatWallpaperPreset(id: 'minimal', name: 'ساده و تمیز', start: 0xFFF3F4F7, end: 0xFFE7EBF2, accent: 0xFF52739B),
    ChatWallpaperPreset(id: 'midnight', name: 'نیمه‌شب آبی', start: 0xFF0B1934, end: 0xFF142B4C, accent: 0xFF70A9FF),
    ChatWallpaperPreset(id: 'emerald', name: 'زمرد لوکس', start: 0xFF0B2925, end: 0xFF17463C, accent: 0xFF51D6A5),
    ChatWallpaperPreset(id: 'plum', name: 'آلوئی تیره', start: 0xFF2B1C35, end: 0xFF48304F, accent: 0xFFC59BEA),
    ChatWallpaperPreset(id: 'sky', name: 'آسمان روشن', start: 0xFFE9F4FF, end: 0xFFD7E9FC, accent: 0xFF428ACB),
    ChatWallpaperPreset(id: 'sakura', name: 'شکوفه‌های بهاری', start: 0xFF3A2034, end: 0xFF65364F, accent: 0xFFFFA9C8),
    ChatWallpaperPreset(id: 'ember', name: 'اخگر آتش', start: 0xFF321C18, end: 0xFF653322, accent: 0xFFFFA45B),
    ChatWallpaperPreset(id: 'rain', name: 'باران نقره‌ای', start: 0xFF182735, end: 0xFF30495D, accent: 0xFF9BC9E8),
    ChatWallpaperPreset(id: 'linen', name: 'کتان روشن', start: 0xFFF4EFE5, end: 0xFFE8DDCB, accent: 0xFF9B7956),
    ChatWallpaperPreset(id: 'moon', name: 'ماه و ستاره', start: 0xFF10182E, end: 0xFF29385B, accent: 0xFFF2D58A),
    ChatWallpaperPreset(id: 'candy', name: 'آبنبات رنگی', start: 0xFF3B2444, end: 0xFF5B3765, accent: 0xFFFFA6D5),
    ChatWallpaperPreset(id: 'volcano', name: 'آتشفشان آرام', start: 0xFF2A1C20, end: 0xFF51302B, accent: 0xFFFF8068),
  ];
}

class ChatWallpaperOverlay extends StatelessWidget {
  const ChatWallpaperOverlay({
    super.key,
    required this.style,
    required this.accent,
  });

  final String style;
  final Color accent;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: ChatWallpaperPainter(style: style, accent: accent),
      child: const SizedBox.expand(),
    ),
  );
}

class ChatWallpaperPainter extends CustomPainter {
  const ChatWallpaperPainter({required this.style, required this.accent});

  final String style;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final glow = Paint()
      ..color = accent.withValues(alpha: .075)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 34);
    canvas.drawCircle(Offset(w * .84, h * .12), (math.min(w, h) * .26).toDouble(), glow);
    glow.color = accent.withValues(alpha: .045);
    canvas.drawCircle(Offset(w * .08, h * .78), (math.min(w, h) * .34).toDouble(), glow);

    switch (style) {
      case 'space':
      case 'moon':
      case 'galaxy':
      case 'orbit':
      case 'midnight':
        _paintStars(canvas, size, rings: style == 'orbit' || style == 'galaxy');
        break;
      case 'aurora':
      case 'volcano':
      case 'forest':
      case 'emerald':
        _paintAurora(canvas, size);
        break;
      case 'ocean':
      case 'rain':
      case 'deep_sea':
      case 'sky':
        _paintWaves(canvas, size);
        break;
      case 'music':
        _paintMusicWave(canvas, size);
        break;
      case 'neon':
      case 'violet':
      case 'plum':
        _paintNeonGrid(canvas, size);
        break;
      case 'sunset':
      case 'sakura':
      case 'ember':
      case 'candy':
      case 'rose':
      case 'coral':
        _paintSoftOrbs(canvas, size);
        break;
      case 'desert':
      case 'linen':
      case 'ice':
      case 'mint':
      case 'lavender':
      case 'minimal':
      case 'graphite':
        _paintSoftGeometry(canvas, size);
        break;
      default:
        _paintStars(canvas, size, rings: false);
    }
  }

  void _paintStars(Canvas canvas, Size size, {required bool rings}) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < 62; i++) {
      final x = ((i * 73 + 19) % 997) / 997 * size.width;
      final y = ((i * 137 + 41) % 991) / 991 * size.height;
      final radius = .7 + (i % 4) * .42;
      paint.color = Colors.white.withValues(alpha: .10 + (i % 5) * .035);
      canvas.drawCircle(Offset(x, y), radius, paint);
      if (i % 11 == 0) {
        final line = Paint()
          ..color = accent.withValues(alpha: .20)
          ..strokeWidth = .8;
        canvas.drawLine(Offset(x - 4, y), Offset(x + 4, y), line);
        canvas.drawLine(Offset(x, y - 4), Offset(x, y + 4), line);
      }
    }
    if (rings) {
      final ring = Paint()
        ..color = accent.withValues(alpha: .11)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .82, size.height * .24), width: size.width * .48, height: size.height * .12), ring);
      ring.color = Colors.white.withValues(alpha: .07);
      canvas.drawOval(Rect.fromCenter(center: Offset(size.width * .18, size.height * .72), width: size.width * .38, height: size.height * .10), ring);
    }
  }

  void _paintAurora(Canvas canvas, Size size) {
    for (var i = 0; i < 4; i++) {
      final path = Path()
        ..moveTo(-size.width * .1, size.height * (.18 + i * .12))
        ..cubicTo(size.width * .22, size.height * (.02 + i * .14), size.width * .55, size.height * (.42 + i * .08), size.width * 1.1, size.height * (.12 + i * .15));
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 34 + i * 10
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: .035 + i * .009)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
      canvas.drawPath(path, paint);
    }
  }

  void _paintWaves(Canvas canvas, Size size) {
    for (var i = 0; i < 5; i++) {
      final y = size.height * (.52 + i * .105);
      final path = Path()
        ..moveTo(-8, y)
        ..cubicTo(size.width * .25, y - 34 - i * 3, size.width * .55, y + 36, size.width + 8, y - 18);
      canvas.drawPath(path, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 + (i % 2)
        ..color = accent.withValues(alpha: .08 + i * .012));
    }
  }

  void _paintMusicWave(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    for (var i = 0; i < 42; i++) {
      final x = size.width * (i + 1) / 43;
      final envelope = math.sin((i / 41) * math.pi).abs();
      final height = 8 + (math.sin(i * 1.73).abs() * 30 + (i % 4) * 4) * envelope;
      paint.color = accent.withValues(alpha: .10 + envelope * .12);
      canvas.drawLine(Offset(x, size.height * .72 - height / 2), Offset(x, size.height * .72 + height / 2), paint);
    }
  }

  void _paintNeonGrid(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = accent.withValues(alpha: .075);
    for (var i = -4; i < 12; i++) {
      final x = i * size.width / 7;
      canvas.drawLine(Offset(x, 0), Offset(x + size.height * .32, size.height), paint);
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height * .32, 0), paint);
    }
  }

  void _paintSoftOrbs(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = accent.withValues(alpha: .07)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22);
    canvas.drawCircle(Offset(size.width * .18, size.height * .34), 72, paint);
    paint.color = accent.withValues(alpha: .045);
    canvas.drawCircle(Offset(size.width * .82, size.height * .68), 104, paint);
  }

  void _paintSoftGeometry(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = accent.withValues(alpha: .07);
    for (var i = 0; i < 7; i++) {
      final rect = Rect.fromLTWH(
        size.width * (.08 + i * .12),
        size.height * (.12 + (i % 3) * .2),
        34 + i * 5,
        34 + i * 5,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)), paint);
    }
  }

  @override
  bool shouldRepaint(covariant ChatWallpaperPainter oldDelegate) =>
      oldDelegate.style != style || oldDelegate.accent != accent;
}
