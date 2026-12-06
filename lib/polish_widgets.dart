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

/// Consistent section label used to make long settings screens scannable.
class AppSectionHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const AppSectionHeading({super.key, required this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 18, 4, 9),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 23,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// A tactile, accessible row for important actions. Pressing gives a short
/// scale/ink response and haptic feedback; disabled actions remain visibly muted.
class AppPressableTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? accent;
  final bool destructive;
  const AppPressableTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.trailing,
    this.accent,
    this.destructive = false,
  });

  @override
  State<AppPressableTile> createState() => _AppPressableTileState();
}

class _AppPressableTileState extends State<AppPressableTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = widget.onTap != null;
    final tint = widget.destructive ? scheme.error : (widget.accent ?? scheme.primary);
    return AnimatedScale(
      scale: _pressed && active ? .985 : 1,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: _pressed && active ? tint.withValues(alpha: .48) : scheme.outlineVariant.withValues(alpha: .42),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: active
                ? () {
                    Feedback.forTap(context);
                    widget.onTap!();
                  }
                : null,
            onHighlightChanged: (value) {
              if (mounted && _pressed != value) setState(() => _pressed = value);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: active ? .13 : .06),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(widget.icon, color: active ? tint : scheme.onSurfaceVariant, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title, style: TextStyle(fontWeight: FontWeight.w800, color: active ? scheme.onSurface : scheme.onSurfaceVariant)),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 3),
                          Text(widget.subtitle!, style: TextStyle(fontSize: 11, height: 1.35, color: scheme.onSurfaceVariant)),
                        ],
                      ],
                    ),
                  ),
                  widget.trailing ?? Icon(Icons.chevron_left_rounded, color: scheme.onSurfaceVariant, size: 21),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// One consistent, calm container for expandable settings and option groups.
class AppOptionSection extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final List<Widget> children;
  final bool initiallyExpanded;
  final Widget? trailing;

  const AppOptionSection({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
    this.initiallyExpanded = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .42)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          tilePadding: const EdgeInsetsDirectional.fromSTEB(14, 7, 14, 7),
          childrenPadding: const EdgeInsetsDirectional.fromSTEB(10, 0, 10, 12),
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: .72),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: scheme.primary, size: 21),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          subtitle: subtitle == null ? null : Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(subtitle!, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant, height: 1.35)),
          ),
          trailing: trailing,
          children: children,
        ),
      ),
    );
  }
}

/// Small status chip for selected, active, or completed states.
class AppStatePill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  const AppStatePill({
    super.key,
    required this.label,
    required this.icon,
    this.active = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = active ? scheme.primary : scheme.onSurfaceVariant;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: active ? .12 : .07),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: active ? .25 : .12)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }
}
