import 'package:flutter/material.dart';

/// Shared, lightweight glass tokens for GapResan conversations.
/// Fixed surfaces use opaque colors for legibility; blur is reserved for
/// stationary chrome so scrolling message bubbles stay inexpensive.
class GapResanChatTheme {
  GapResanChatTheme._();

  // Shared message-layout tokens keep every chat style consistent.
  static const double messageMaxWidthFactor = .70;
  /// Keeps bubbles slim on phones and prevents oversized bubbles on tablets.
  static double messageMaxWidth(double screenWidth) =>
      (screenWidth * messageMaxWidthFactor).clamp(0.0, 560.0).roundToDouble();
  static const Duration bubbleTransitionDuration = Duration(milliseconds: 140);
  static const double messageFontSize = 15.5;
  static const double messageLineHeight = 1.46;

  static TextStyle messageTextStyle(Color color) => TextStyle(
        fontSize: messageFontSize,
        height: messageLineHeight,
        color: color,
      );

  static const Color _teal = Color(0xFF168C87);
  static const Color _darkOutgoing = Color(0xFF176B65);
  static const Color _lightOutgoing = Color(0xFFD9F3EC);

  static Color outgoingBubble(ColorScheme scheme, bool dark) =>
      (dark ? _darkOutgoing : _lightOutgoing)
          .withValues(alpha: dark ? .96 : .99);

  static Color incomingBubble(ColorScheme scheme, bool dark) =>
      (dark ? const Color(0xFF1A3035) : const Color(0xFFFBFDFC))
          .withValues(alpha: dark ? .97 : .99);

  static Color headerSurface(ColorScheme scheme, bool dark, {double glass = .72}) =>
      (dark ? const Color(0xFF10252A) : const Color(0xFFF8FCFA))
          .withValues(alpha: glass.clamp(.35, 1).toDouble());

  static Color composerSurface(ColorScheme scheme, bool dark, {double glass = .72}) =>
      (dark ? const Color(0xFF1A3035) : const Color(0xFFFFFFFF))
          .withValues(alpha: glass.clamp(.35, 1).toDouble());

  static Color composerBorder(ColorScheme scheme, bool dark) =>
      _teal.withValues(alpha: dark ? .34 : .24);

  static Color bubbleBorder(ColorScheme scheme, bool mine, bool dark) =>
      mine
          ? (dark ? const Color(0xFF8BE0D5) : const Color(0xFF58B8A7))
              .withValues(alpha: dark ? .25 : .38)
          : (dark ? const Color(0xFF9AB8B2) : const Color(0xFFB8D0CA))
              .withValues(alpha: dark ? .20 : .55);

  static BorderRadius bubbleRadius(
    bool mine, {
    bool grouped = false,
    String style = 'نرم',
  }) {
    final base = switch (style) {
      'مستطیل' => 10.0,
      'گرد' => 30.0,
      'تلگرامی' => 20.0,
      'مدرن' => 18.0,
      'مینیمال' => 15.0,
      'کپسولی' => 28.0,
      'کلاسیک' => 19.0,
      'شیشه‌ای' => 22.0,
      'نئونی' => 22.0,
      'کاغذی' => 18.0,
      'تخت' => 12.0,
      _ => 23.0,
    };
    final joined = switch (style) {
      'مستطیل' => 6.0,
      'تلگرامی' => 5.0,
      'مدرن' => 4.0,
      'مینیمال' => 4.0,
      'کپسولی' => 14.0,
      'کلاسیک' => 5.0,
      'شیشه‌ای' => 7.0,
      'نئونی' => 7.0,
      'کاغذی' => 5.0,
      'تخت' => 3.0,
      _ => 8.0,
    };
    return BorderRadius.only(
      topLeft: Radius.circular(!mine && grouped ? joined : base),
      topRight: Radius.circular(mine && grouped ? joined : base),
      bottomLeft: Radius.circular(mine ? base : joined),
      bottomRight: Radius.circular(mine ? joined : base),
    );
  }

  /// One small, low-blur shadow keeps bubbles distinct without stacking
  /// multiple blurred layers across a long, scrolling message timeline.
  static List<BoxShadow> bubbleShadows({
    required bool mine,
    required bool dark,
    required Color bubble,
  }) => [
        BoxShadow(
          color: (mine ? bubble : Colors.black)
              .withValues(alpha: dark ? .07 : .025),
          blurRadius: 0,
          spreadRadius: 0,
          offset: const Offset(0, 1),
        ),
      ];
}

/// A tiny animated companion shown when one of the cat chat skins is active.
class ChatCatCompanion extends StatefulWidget {
  const ChatCatCompanion({super.key});

  @override
  State<ChatCatCompanion> createState() => _ChatCatCompanionState();
}

class _ChatCatCompanionState extends State<ChatCatCompanion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat(reverse: true);

  late final Animation<double> _float = Tween<double>(begin: 1, end: -3)
      .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _float,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, _float.value),
        child: child,
      ),
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFFFEAF1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE9A9C3).withValues(alpha: .8)),
          boxShadow: const [
            BoxShadow(color: Color(0x22C85E91), blurRadius: 8, offset: Offset(0, 2)),
          ],
        ),
        child: const Text('🐱', style: TextStyle(fontSize: 17)),
      ),
    );
  }
}
