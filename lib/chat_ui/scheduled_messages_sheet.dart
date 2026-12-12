import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../chat_core/scheduled_message_service.dart';

class ScheduledMessagesSheet extends StatefulWidget {
  const ScheduledMessagesSheet({
    super.key,
    required this.conversationId,
  });

  final String conversationId;

  static Future<void> show(BuildContext context, String conversationId) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ScheduledMessagesSheet(conversationId: conversationId),
    );
  }

  static Future<bool> scheduleText({
    required BuildContext context,
    required String conversationId,
    required String senderId,
    required String body,
    String? replyTo,
  }) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'تاریخ ارسال پیام',
    );
    if (date == null || !context.mounted) return false;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
      helpText: 'ساعت ارسال پیام',
    );
    if (time == null || !context.mounted) return false;

    final localScheduled = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (!localScheduled.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('زمان انتخاب‌شده باید در آینده باشد.')),
      );
      return false;
    }

    try {
      await ScheduledMessageService(Supabase.instance.client).schedule(
        conversationId: conversationId,
        senderId: senderId,
        body: body,
        scheduledFor: localScheduled,
        replyTo: replyTo,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('پیام برای زمان انتخاب‌شده برنامه‌ریزی شد.')),
        );
      }
      return true;
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('زمان‌بندی پیام انجام نشد: $error')),
        );
      }
      return false;
    }
  }

  @override
  State<ScheduledMessagesSheet> createState() => _ScheduledMessagesSheetState();
}

class _ScheduledMessagesSheetState extends State<ScheduledMessagesSheet> {
  late Future<List<Map<String, dynamic>>> _future;

  ScheduledMessageService get _service =>
      ScheduledMessageService(Supabase.instance.client);

  @override
  void initState() {
    super.initState();
    _future = _service.listForConversation(widget.conversationId);
  }

  void _reload() {
    setState(() {
      _future = _service.listForConversation(widget.conversationId);
    });
  }

  String _dateLabel(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (parsed == null) return 'زمان نامشخص';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${parsed.year}/${two(parsed.month)}/${two(parsed.day)}  ${two(parsed.hour)}:${two(parsed.minute)}';
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'pending':
        return 'در انتظار ارسال';
      case 'processing':
        return 'در حال ارسال';
      case 'sent':
        return 'ارسال‌شده';
      case 'cancelled':
        return 'لغوشده';
      case 'failed':
        return 'ارسال ناموفق';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FractionallySizedBox(
      heightFactor: .78,
      child: Material(
        color: theme.colorScheme.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
              child: Row(
                children: [
                  const Icon(Icons.schedule_send_rounded),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('پیام‌های زمان‌بندی‌شده',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    tooltip: 'تازه‌سازی',
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                  IconButton(
                    tooltip: 'بستن',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('فهرست پیام‌ها بارگذاری نشد.'),
                          TextButton(onPressed: _reload, child: const Text('تلاش دوباره')),
                        ],
                      ),
                    );
                  }
                  final rows = snapshot.data ?? const <Map<String, dynamic>>[];
                  if (rows.isEmpty) {
                    return const Center(child: Text('پیام زمان‌بندی‌شده‌ای وجود ندارد.'));
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      final status = row['status']?.toString() ?? 'pending';
                      final pending = status == 'pending';
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .55),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              pending ? Icons.schedule_rounded : status == 'sent'
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.info_outline_rounded,
                              color: pending ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(row['body']?.toString() ?? '',
                                      maxLines: 3, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 4),
                                  Text(_dateLabel(row['scheduled_for']),
                                      style: theme.textTheme.bodySmall),
                                  Text(_statusLabel(status),
                                      style: theme.textTheme.labelSmall),
                                  if (row['error_message'] != null)
                                    Text(row['error_message'].toString(),
                                        style: TextStyle(color: theme.colorScheme.error),
                                        maxLines: 2, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                            if (pending)
                              IconButton(
                                tooltip: 'لغو زمان‌بندی',
                                onPressed: () async {
                                  try {
                                    await _service.cancel(row['id'].toString());
                                    _reload();
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('لغو پیام ناموفق بود: $error')),
                                      );
                                    }
                                  }
                                },
                                icon: const Icon(Icons.cancel_outlined),
                              ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
