import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'polish_widgets.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  bool loading = true;
  String? loadError;
  List<Map<String, dynamic>> rows = [];

  Future<void> load() async {
    if (mounted) {
      setState(() {
        loadError = null;
        if (rows.isEmpty) loading = true;
      });
    }
    try {
      final db = Supabase.instance.client;
      final raw = await db
          .rpc('get_unread_counts')
          .timeout(const Duration(seconds: 12));
      final items = List<Map<String, dynamic>>.from(raw as List);
      final ids = items
          .map((e) => '${e['conversation_id']}')
          .where((id) => id.isNotEmpty && id != 'null')
          .toSet()
          .toList();
      final result = <Map<String, dynamic>>[];
      if (ids.isNotEmpty) {
        final conversations = await db
            .from('conversations')
            .select('id,type,title')
            .inFilter('id', ids)
            .timeout(const Duration(seconds: 12));
        final byId = {
          for (final c in conversations)
            '${c['id']}': Map<String, dynamic>.from(c)
        };
        for (final item in items) {
          final c = byId['${item['conversation_id']}'];
          final count = (item['unread_count'] as num?)?.toInt() ?? 0;
          if (c != null && count > 0) {
            result.add({...c, 'unread_count': count});
          }
        }
      }
      result.sort((a, b) =>
          ((b['unread_count'] as num?)?.toInt() ?? 0).compareTo(
            (a['unread_count'] as num?)?.toInt() ?? 0,
          ));
      if (mounted) {
        setState(() {
          rows = result;
          loading = false;
          loadError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          loadError = e.toString();
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Widget _errorNotice() => Padding(
        padding: const EdgeInsets.all(12),
        child: Material(
          color: Theme.of(context).colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(14),
          child: ListTile(
            leading: Icon(Icons.cloud_off_rounded,
                color: Theme.of(context).colorScheme.onErrorContainer),
            title: Text('به‌روزرسانی اعلان‌ها انجام نشد',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w700)),
            subtitle: Text('برای تلاش دوباره صفحه را به پایین بکشید.',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer)),
            trailing: IconButton(
              tooltip: 'تلاش دوباره',
              onPressed: load,
              icon: Icon(Icons.refresh_rounded,
                  color: Theme.of(context).colorScheme.onErrorContainer),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اعلان‌ها')),
      body: loading
          ? const AppSkeletonList(count: 5)
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                children: [
                  if (loadError != null) _errorNotice(),
                  if (rows.isEmpty && loadError == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 150),
                      child: Column(
                        children: [
                          Icon(Icons.notifications_none_rounded, size: 64),
                          SizedBox(height: 14),
                          Text('اعلان خوانده‌نشده‌ای ندارید'),
                        ],
                      ),
                    ),
                  for (final r in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Icon(r['type'] == 'group'
                                ? Icons.group
                                : r['type'] == 'channel'
                                    ? Icons.campaign
                                    : Icons.person),
                          ),
                          title: Text(
                            '${r['title'] ?? (r['type'] == 'group' ? 'گروه' : r['type'] == 'channel' ? 'کانال' : 'گفتگو')}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle:
                              Text('${r['unread_count']} پیام خوانده‌نشده'),
                          trailing: Text(
                            '${r['unread_count']}',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class ConversationStatsPage extends StatefulWidget {
  final String conversationId;
  final String title;
  const ConversationStatsPage(
      {super.key, required this.conversationId, required this.title});
  @override
  State<ConversationStatsPage> createState() => _ConversationStatsPageState();
}

class _ConversationStatsPageState extends State<ConversationStatsPage> {
  bool loading = true;
  String? loadError;
  List<Map<String, dynamic>> stats = [];

  Future<void> load() async {
    if (mounted) {
      setState(() {
        loadError = null;
        if (stats.isEmpty) loading = true;
      });
    }
    try {
      final db = Supabase.instance.client;
      final raw = await db
          .rpc('get_conversation_sender_stats',
              params: {'p_conversation_id': widget.conversationId})
          .timeout(const Duration(seconds: 12));
      final base = List<Map<String, dynamic>>.from(raw as List);
      final ids = base
          .map((e) => '${e['sender_id']}')
          .where((id) => id.isNotEmpty && id != 'null')
          .toSet()
          .toList();
      final result = <Map<String, dynamic>>[];
      if (ids.isNotEmpty) {
        final people = await db
            .from('profiles')
            .select('id,display_name,username,avatar_url')
            .inFilter('id', ids)
            .timeout(const Duration(seconds: 12));
        final byId = {
          for (final p in people)
            '${p['id']}': Map<String, dynamic>.from(p)
        };
        result.addAll(base.map(
            (e) => {...e, 'profile': byId['${e['sender_id']}']}));
      }
      result.sort((a, b) =>
          ((b['message_count'] as num?)?.toInt() ?? 0).compareTo(
            (a['message_count'] as num?)?.toInt() ?? 0,
          ));
      if (mounted) {
        setState(() {
          stats = result;
          loading = false;
          loadError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          loadError = e.toString();
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('آمار پیام‌ها — ${widget.title}')),
        body: loading
            ? const AppSkeletonList(count: 5)
            : RefreshIndicator(
                onRefresh: load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(12),
                  children: [
                    if (loadError != null)
                      ListTile(
                        leading: const Icon(Icons.cloud_off_rounded),
                        title: const Text('بارگذاری آمار ناموفق بود'),
                        subtitle: const Text(
                            'برای تلاش دوباره صفحه را به پایین بکشید.'),
                        trailing: IconButton(
                          tooltip: 'تلاش دوباره',
                          onPressed: load,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ),
                    if (stats.isEmpty && loadError == null)
                      const Padding(
                        padding: EdgeInsets.only(top: 150),
                        child: Center(
                            child: Text('هنوز پیامی ارسال نشده است.')),
                      ),
                    for (final s in stats)
                      Builder(builder: (context) {
                        final p = s['profile'] is Map
                            ? Map<String, dynamic>.from(s['profile'])
                            : <String, dynamic>{};
                        final avatar = '${p['avatar_url'] ?? ''}';
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage:
                                avatar.isNotEmpty ? NetworkImage(avatar) : null,
                            child: avatar.isEmpty
                                ? const Icon(Icons.person)
                                : null,
                          ),
                          title: Text(
                            '${p['display_name'] ?? p['username'] ?? 'کاربر'}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text('@${p['username'] ?? ''}'),
                          trailing: Text('${s['message_count']} پیام'),
                        );
                      }),
                  ],
                ),
              ),
      );
}
