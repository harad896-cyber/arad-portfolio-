import 'package:flutter/material.dart';

/// Calm, distraction-free first-message state for an empty conversation.
class ChatEmptyState extends StatelessWidget {
  const ChatEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      scheme.primary.withValues(alpha: dark ? .28 : .13),
                      scheme.tertiary.withValues(alpha: dark ? .20 : .09),
                    ],
                  ),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: .16),
                  ),
                ),
                child: Icon(Icons.forum_rounded, size: 38, color: scheme.primary),
              ),
              const SizedBox(height: 20),
              Text(
                'گفتگو هنوز شروع نشده',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                'می‌توانید با یک پیام کوتاه گفتگو را آغاز کنید. پیام‌های شما و پاسخ‌ها در همین‌جا نمایش داده می‌شوند.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      height: 1.65,
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 18),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: .72),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: scheme.outlineVariant.withValues(alpha: .55)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_outline_rounded, size: 15, color: scheme.primary),
                      const SizedBox(width: 7),
                      Text(
                        'گفتگوی شما در گپ‌رسان',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
