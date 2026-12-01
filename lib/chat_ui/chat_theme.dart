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
