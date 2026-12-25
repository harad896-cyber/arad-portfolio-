import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Lightweight, offline animated aurora used on high-level navigation surfaces.
class LiveMotionBackdrop extends StatefulWidget {
  final Widget child;
  final double? height;
  final BorderRadius borderRadius;
  final bool enabled;
  const LiveMotionBackdrop({
    super.key,
    required this.child,
    this.height,
    this.borderRadius = BorderRadius.zero,
    this.enabled = true,
  });

  @override
  State<LiveMotionBackdrop> createState() => _LiveMotionBackdropState();
}

class _LiveMotionBackdropState extends State<LiveMotionBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 28));
    if (widget.enabled) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant LiveMotionBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_controller.isAnimating) _controller.repeat();
    if (!widget.enabled && _controller.isAnimating) _controller.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.enabled) _controller.repeat();
    if (state != AppLifecycleState.resumed) _controller.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: SizedBox(
        height: widget.height,
        child: Stack(
          fit: widget.height == null ? StackFit.loose : StackFit.expand,
          children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => CustomPaint(
                  painter: _AuroraPainter(progress: reduceMotion ? 0.18 : _controller.value),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  final double progress;
  const _AuroraPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final phase = progress * math.pi * 2;
    final base = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF071A36), Color(0xFF17245A), Color(0xFF351C58)],
      ).createShader(rect);
    canvas.drawRect(rect, base);

    final colors = [const Color(0xFF20C7B7), const Color(0xFF7867E8), const Color(0xFFEA6FAE)];
    for (var i = 0; i < 3; i++) {
      final center = Offset(
        size.width * (.5 + .43 * math.sin(phase * .55 + i * 2.1)),
        size.height * (.5 + .48 * math.cos(phase * .7 + i * 1.7)),
      );
      final radius = math.max(size.width, size.height) * .55;
      final paint = Paint()
        ..shader = RadialGradient(colors: [
          colors[i].withValues(alpha: .28),
          colors[i].withValues(alpha: .08),
          colors[i].withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    final starPaint = Paint();
    for (var i = 0; i < 22; i++) {
      final x = ((i * 73.17) % 997) / 997 * size.width;
      final y = ((i * 41.73) % 389) / 389 * size.height;
      final alpha = .16 + .34 * ((math.sin(phase + i * 1.9) + 1) / 2);
      starPaint.color = Colors.white.withValues(alpha: alpha);
      canvas.drawCircle(Offset(x, y), i % 5 == 0 ? 1.15 : .65, starPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter oldDelegate) => oldDelegate.progress != progress;
}
