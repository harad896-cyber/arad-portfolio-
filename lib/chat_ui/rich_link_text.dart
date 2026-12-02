import 'package:flutter/material.dart';

/// Renders URLs and @usernames as blue, tappable inline links.
/// Navigation is delegated to the owning screen so internal links can use
/// Gapresan's authenticated deep-link router while ordinary URLs open outside.
class GapresanLinkText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextDirection textDirection;
  final ValueChanged<String> onOpen;
  final Color linkColor;

  const GapresanLinkText({
    super.key,
    required this.text,
    required this.onOpen,
    this.style,
    this.textDirection = TextDirection.rtl,
    this.linkColor = const Color(0xFF1687E8),
  });

  static final RegExp _token = RegExp(
    r'(?:https?://[^\s<>()]+|arad://[^\s<>()]+|www\.[^\s<>()]+|(?<![@A-Za-z0-9_])(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}(?:/[^\s<>()]*)?|(?<![A-Za-z0-9_])@[A-Za-z0-9_]{3,32})',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _token.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      var token = match.group(0)!;
      var trailing = '';
      while (token.isNotEmpty && RegExp(r'[.,!?،؛:»]$').hasMatch(token)) {
        trailing = token.substring(token.length - 1) + trailing;
        token = token.substring(0, token.length - 1);
      }
      if (token.isNotEmpty) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: InkWell(
            onTap: () => onOpen(token),
            borderRadius: BorderRadius.circular(4),
            child: Text(
              token,
              style: (style ?? const TextStyle()).copyWith(
                color: linkColor,
                decoration: TextDecoration.underline,
                decorationColor: linkColor.withValues(alpha: .55),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ));
      }
      if (trailing.isNotEmpty) spans.add(TextSpan(text: trailing));
      cursor = match.end;
    }
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(
      TextSpan(children: spans),
      textDirection: textDirection,
      style: style,
    );
  }
}
