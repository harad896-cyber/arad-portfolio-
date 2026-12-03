import 'dart:math' as math;
import 'package:flutter/material.dart';

const double kPolishRadius = 16;
const double kSpace4 = 4;
const double kSpace8 = 8;
const double kSpace12 = 12;
const double kSpace16 = 16;
const double kSpace24 = 24;

class AppSkeletonList extends StatelessWidget {
  final int count;
  const AppSkeletonList({super.key, this.count = 6});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(kSpace16),
      itemCount: count,
      separatorBuilder: (_, __) => const SizedBox(height: kSpace8),
      itemBuilder: (_, index) => Card(
        child: Padding(
          padding: const EdgeInsets.all(kSpace12),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: s.onSurface.withValues(alpha: .08),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: kSpace12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 12,
                      width: index.isEven ? 150 : 110,
                      decoration: BoxDecoration(
                        color: s.onSurface.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: kSpace8),
                    Container(
                      height: 10,
                      width: index.isEven ? 210 : 165,
                      decoration: BoxDecoration(
                        color: s.onSurface.withValues(alpha: .055),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  const AppEmptyState({super.key, required this.icon, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(kSpace24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: s.primaryContainer, shape: BoxShape.circle),
              child: Icon(icon, size: 34, color: s.primary),
            ),
            const SizedBox(height: kSpace16),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            if (subtitle != null) ...[
              const SizedBox(height: kSpace8),
              Text(subtitle!, textAlign: TextAlign.center, style: TextStyle(color: s.onSurfaceVariant, height: 1.45)),
            ],
          ],
        ),
      ),
    );
  }
}


class AnimatedVerifiedBadge extends StatefulWidget {
  final double size;
  const AnimatedVerifiedBadge({super.key, this.size = 18});
  @override
  State<AnimatedVerifiedBadge> createState() => _AnimatedVerifiedBadgeState();
}

class _AnimatedVerifiedBadgeState extends State<AnimatedVerifiedBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dimension = widget.size;
    return Semantics(
      label: 'حساب تأییدشده',
      child: Tooltip(
        message: 'حساب تأییدشده گپ‌رسان',
        child: SizedBox(
          width: dimension * 1.16,
          height: dimension * 1.16,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final pulse = (1 - (_controller.value * 2 - 1).abs());
              return Transform.scale(
                scale: 1 + pulse * .035,
                child: CustomPaint(
                  painter: _VerifiedSealPainter(progress: _controller.value),
                  child: Center(
                    child: Icon(
                      Icons.check_rounded,
                      size: dimension * .67,
                      color: Colors.white,
                      shadows: const [
                        Shadow(color: Color(0x55304D91), blurRadius: 2),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _VerifiedSealPainter extends CustomPainter {
  final double progress;
  const _VerifiedSealPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide * .47;
    final path = Path();
    const points = 24;
    for (var i = 0; i < points; i++) {
      final angle = -math.pi / 2 + (math.pi * 2 * i / points);
      final r = radius * (i.isEven ? 1.0 : .88);
      final point = Offset(center.dx + math.cos(angle) * r,
          center.dy + math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();

    final fill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF65D8FF), Color(0xFF168BFF), Color(0xFF3159E8)],
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, fill);

    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .075
      ..color = Colors.white.withValues(alpha: .96);
    canvas.drawPath(path, edge);

    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .10
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF55CFFF).withValues(alpha: .22 + .22 * (1 - (progress * 2 - 1).abs()))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
    canvas.drawCircle(center, radius * .88, glow);

    final sweep = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .055
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [Colors.transparent, Color(0xCCFFFFFF), Colors.transparent],
      ).createShader(Offset.zero & size);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(progress * math.pi * 2);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * .79),
      -.75,
      .82,
      false,
      sweep,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _VerifiedSealPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _AnimatedVerifiedBadgeState extends State<AnimatedVerifiedBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();
  @override void dispose() { _controller.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => Transform.scale(
        scale: 1 + ((_controller.value < .5 ? _controller.value : 1 - _controller.value) * .10),
        child: Container(
          width: widget.size, height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF239BFF),
            boxShadow: [BoxShadow(color: const Color(0xFF239BFF).withValues(alpha: .18 + ((_controller.value < .5 ? _controller.value : 1 - _controller.value) * .34)), blurRadius: 7, spreadRadius: 1)],
          ),
          child: Icon(Icons.check_rounded, size: widget.size * .66, color: Colors.white),
        ),
      ),
    );
  }
}
