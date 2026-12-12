import 'package:flutter/material.dart';

/// Compact, tappable quote shared by message bubbles and the reply composer.
class ReplyQuote extends StatelessWidget {
  final String senderName;
  final String body;
  final VoidCallback? onTap;
  final Color accent;
  final bool compact;

  const ReplyQuote({
    super.key,
    required this.senderName,
    required this.body,
    required this.accent,
    this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: onTap != null,
      label: onTap == null
          ? '$senderName: $body'
          : 'رفتن به پیام $senderName: $body',
      child: Material(
        color: scheme.onSurface.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(compact ? 9 : 11),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 3, color: accent),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 9 : 10,
                    vertical: compact ? 4 : 6,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        senderName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: accent,
                          fontSize: compact ? 11 : 11.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        body,
                        maxLines: compact ? 2 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: compact ? 11.5 : 11,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (onTap != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 7),
                  child: Icon(Icons.north_west_rounded, size: 13, color: accent.withValues(alpha: .75)),
                ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}
