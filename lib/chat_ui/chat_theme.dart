import 'package:flutter/material.dart';

/// Shared visual tokens for GapResan conversations.
/// The active app palette is respected in both light and dark appearances.
class GapResanChatTheme {
  GapResanChatTheme._();

  static Color outgoingBubble(ColorScheme scheme, bool dark) =>
      Color.lerp(scheme.primary, scheme.tertiary, .08)!
          .withValues(alpha: dark ? .74 : .82);

  static Color incomingBubble(ColorScheme scheme, bool dark) =>
      (dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow)
          .withValues(alpha: dark ? .48 : .62);

  static Color headerSurface(ColorScheme scheme, bool dark) =>
      scheme.surface.withValues(alpha: dark ? .66 : .74);

  static Color composerSurface(ColorScheme scheme, bool dark) =>
      Color.lerp(
        scheme.surface,
        scheme.primaryContainer,
        dark ? .18 : .10,
      )!.withValues(alpha: dark ? .54 : .66);

  static Color composerBorder(ColorScheme scheme, bool dark) =>
      scheme.primary.withValues(alpha: dark ? .34 : .22);

  static BorderRadius bubbleRadius(bool mine, {bool grouped = false}) =>
      BorderRadius.only(
        topLeft: Radius.circular(!mine && grouped ? 9 : 21),
        topRight: Radius.circular(mine && grouped ? 9 : 21),
        bottomLeft: Radius.circular(mine ? 21 : 7),
        bottomRight: Radius.circular(mine ? 7 : 21),
      );

  static List<BoxShadow> bubbleShadows({
    required bool mine,
    required bool dark,
    required Color bubble,
  }) =>
      [
        BoxShadow(
          color: (mine ? bubble : Colors.black)
              .withValues(alpha: dark ? .17 : .055),
          blurRadius: mine ? 14 : 10,
          spreadRadius: -5,
          offset: const Offset(0, 3),
        ),
        if (!mine)
          BoxShadow(
            color: Colors.white.withValues(alpha: dark ? .025 : .48),
            blurRadius: 2,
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
