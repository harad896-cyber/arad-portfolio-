import 'dart:ui';

import 'package:flutter/material.dart';

/// Lightweight Telegram-inspired reply quote for message bubbles and composer.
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: onTap != null,
      label: onTap == null
          ? '$senderName: $body'
          : 'رفتن به پیام $senderName: $body',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Material(
            color: scheme.surface.withValues(alpha: dark ? .34 : .48),
            child: InkWell(
              onTap: onTap,
              child: IntrinsicHeight(
                child: Row(
                  textDirection: Directionality.of(context),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: compact ? 3 : 3.2,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(4),
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: .24),
                            blurRadius: 7,
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          compact ? 10 : 12,
                          compact ? 5 : 8,
                          compact ? 8 : 10,
                          compact ? 5 : 8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              senderName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: accent,
                                fontSize: compact ? 11.5 : 12,
                                fontWeight: FontWeight.w900,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: scheme.onSurface.withValues(alpha: .72),
                                fontSize: compact ? 11.5 : 12,
                                fontWeight: FontWeight.w500,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (onTap != null)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: Icon(
                          Icons.north_west_rounded,
                          size: 14,
                          color: accent.withValues(alpha: .7),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
