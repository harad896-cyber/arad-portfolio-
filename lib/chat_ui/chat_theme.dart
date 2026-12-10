import 'package:flutter/material.dart';

/// Shared frosted-glass visual tokens for GapResan conversations.
class GapResanChatTheme {
  GapResanChatTheme._();

  static Color outgoingBubble(ColorScheme scheme, bool dark) =>
      Color.lerp(scheme.primary, scheme.secondary, .08)!
          .withValues(alpha: dark ? .90 : .96);

  static Color incomingBubble(ColorScheme scheme, bool dark) =>
      (dark ? const Color(0xFF1A2A3E) : const Color(0xFFF0F4FA))
          .withValues(alpha: dark ? .94 : .98);

  static Color headerSurface(ColorScheme scheme, bool dark) =>
      (dark ? const Color(0xEE101D2D) : const Color(0xF5FFFFFF))
          .withValues(alpha: dark ? .96 : .98);

  static Color composerSurface(ColorScheme scheme, bool dark) =>
      Color.lerp(
        dark ? const Color(0xFF14243A) : const Color(0xFFFFFFFF),
        scheme.primaryContainer,
        dark ? .18 : .12,
      )!.withValues(alpha: dark ? .96 : .98);

  static Color composerBorder(ColorScheme scheme, bool dark) =>
      scheme.primary.withValues(alpha: dark ? .30 : .22);

  static Color bubbleBorder(ColorScheme scheme, bool mine, bool dark) =>
      mine
          ? Colors.white.withValues(alpha: dark ? .16 : .44)
          : scheme.primary.withValues(alpha: dark ? .20 : .16);

  static BorderRadius bubbleRadius(bool mine, {bool grouped = false}) =>
      BorderRadius.only(
        topLeft: Radius.circular(!mine && grouped ? 10 : 23),
        topRight: Radius.circular(mine && grouped ? 10 : 23),
        bottomLeft: Radius.circular(mine ? 23 : 8),
        bottomRight: Radius.circular(mine ? 8 : 23),
      );

  static List<BoxShadow> bubbleShadows({
    required bool mine,
    required bool dark,
    required Color bubble,
  }) =>
      [
        BoxShadow(
          color: (mine ? bubble : Colors.black)
              .withValues(alpha: dark ? .20 : .075),
          blurRadius: mine ? 14 : 10,
          spreadRadius: -5,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: dark ? .045 : .48),
          blurRadius: 3,
          offset: const Offset(0, -1),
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
          color: const Color(0xFFFFE2EE),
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
