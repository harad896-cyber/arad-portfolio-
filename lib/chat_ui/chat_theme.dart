import 'package:flutter/material.dart';

/// Shared visual tokens for GapResan conversations.
/// The active app palette is respected in both light and dark appearances.
class GapResanChatTheme {
  GapResanChatTheme._();

  static Color outgoingBubble(ColorScheme scheme, bool dark) =>
      Color.lerp(scheme.primary, scheme.tertiary, .08)!
          .withValues(alpha: dark ? .96 : .98);

  static Color incomingBubble(ColorScheme scheme, bool dark) =>
      (dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow)
          .withValues(alpha: dark ? .99 : 1);

  static Color headerSurface(ColorScheme scheme, bool dark) =>
      scheme.surface.withValues(alpha: dark ? .96 : .97);

  static Color composerSurface(ColorScheme scheme, bool dark) =>
      Color.lerp(
        scheme.surface,
        scheme.primaryContainer,
        dark ? .18 : .10,
      )!.withValues(alpha: dark ? .94 : .97);

  static Color composerBorder(ColorScheme scheme, bool dark) =>
      scheme.primary.withValues(alpha: dark ? .30 : .20);

  /// Cat wallpapers are complete chat skins: each wallpaper selects matching
  /// outgoing/incoming bubbles instead of applying one generic pink palette.
  static int _catTone(String style) {
    if (style.contains('cat-orange')) return 0xFFE58D43;
    if (style.contains('cat-kitten')) return 0xFFE99C7C;
    if (style.contains('cat-sleepy')) return 0xFF9BA7E8;
    if (style.contains('cat-playful')) return 0xFFE8B65F;
    if (style.contains('cat-curious')) return 0xFF78B8D7;
    return 0xFFD98EAF;
  }

  static Color catOutgoingBubble(String style, bool dark) {
    final tone = Color(_catTone(style));
    return dark ? Color.lerp(tone, const Color(0xFF241622), .28)! : tone;
  }

  static Color catIncomingBubble(String style, bool dark) {
    final tone = Color(_catTone(style));
    return dark
        ? Color.lerp(tone, const Color(0xFF17131B), .78)!
        : Color.lerp(tone, Colors.white, .88)!;
  }

  static String catPaw(String style) =>
      style.contains('cat-orange') ? '🐾' :
      style.contains('cat-sleepy') ? '🐈' :
      style.contains('cat-playful') ? '🐾' : '🐱';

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
              .withValues(alpha: dark ? .20 : .065),
          blurRadius: mine ? 11 : 8,
          spreadRadius: -5,
          offset: const Offset(0, 3),
        ),
        if (!mine)
          BoxShadow(
            color: Colors.white.withValues(alpha: dark ? .025 : .48),
            blurRadius: 1,
            offset: const Offset(0, -1),
          ),
      ];
}

/// A tiny animated companion shown when one of the cat chat skins is active.
class ChatCatCompanion extends StatefulWidget {
  final String style;
  const ChatCatCompanion({super.key, this.style = 'photo_cat-white'});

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
          color: Color.lerp(
            Color(GapResanChatTheme._catTone(widget.style)),
            Colors.white,
            .68,
          ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: Color(GapResanChatTheme._catTone(widget.style)).withValues(alpha: .65),
          ),
          boxShadow: [
            BoxShadow(
              color: Color(GapResanChatTheme._catTone(widget.style)).withValues(alpha: .18),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          widget.style.contains('cat-orange') ? '🐈' :
          widget.style.contains('cat-sleepy') ? '😺' :
          widget.style.contains('cat-playful') ? '🐈‍⬛' :
          widget.style.contains('cat-curious') ? '🐱' : '🐾',
          style: const TextStyle(fontSize: 17),
        ),
      ),
    );
  }
}
