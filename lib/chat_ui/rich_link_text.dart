import 'package:flutter/material.dart';

/// Renders web URLs, Gapresan deep links and @usernames as blue tappable links.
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
    r'(?:https?://[^\s<>()\[\]{}]+|www\.[^\s<>()\[\]{}]+|arad://[^\s<>()\[\]{}]+|(?<![@A-Za-z0-9_])(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}(?:/[^\s<>()\[\]{}]*)?|(?<![A-Za-z0-9_])@[A-Za-z0-9_]{3,32})',
    caseSensitive: false,
  );

  static String _trimPunctuation(String value) {
    var token = value;
    while (token.isNotEmpty &&
        RegExp(r'[.,!?،؛:»،؟)\]}]+$').hasMatch(token)) {
      token = token.substring(0, token.length - 1);
    }
    return token;
  }

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _token.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final raw = match.group(0)!;
      final token = _trimPunctuation(raw);
      final trailing = raw.substring(token.length);
      if (token.isNotEmpty) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: InkWell(
            onTap: () => onOpen(token),
            borderRadius: BorderRadius.circular(4),
            child: Text(
              token,
              textDirection: TextDirection.ltr,
              style: (style ?? const TextStyle()).copyWith(
                color: linkColor,
                decoration: TextDecoration.underline,
                decorationColor: linkColor.withValues(alpha: .6),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ));
      } else {
        spans.add(TextSpan(text: raw));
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
