import 'package:flutter/material.dart';

/// Central visual tokens for GapResan conversation UI.
/// Colors follow the active Material color scheme in light and dark modes.
class GapResanChatTheme {
  GapResanChatTheme._();

  static Color outgoingBubble(ColorScheme scheme, bool dark) =>
      scheme.primary.withValues(alpha: dark ? .94 : .96);

  static Color incomingBubble(ColorScheme scheme, bool dark) =>
      (dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow)
          .withValues(alpha: dark ? .98 : 1);

  static Color headerSurface(ColorScheme scheme, bool dark) =>
      scheme.surface.withValues(alpha: dark ? .94 : .92);

  static BorderRadius bubbleRadius(bool mine) => BorderRadius.only(
        topLeft: const Radius.circular(21),
        topRight: const Radius.circular(21),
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
              .withValues(alpha: dark ? .22 : .075),
          blurRadius: mine ? 12 : 9,
          spreadRadius: -5,
          offset: const Offset(0, 3),
        ),
        if (!mine)
          BoxShadow(
            color: Colors.white.withValues(alpha: dark ? .025 : .55),
            blurRadius: 1,
            offset: const Offset(0, -1),
          ),
      ];
}
