import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'conversation_security_service.dart';

class ConversationJoinRequestsPage extends StatefulWidget {
  final String conversationId;
  final String title;
  final String type;

  const ConversationJoinRequestsPage({
    super.key,
    required this.conversationId,
    required this.title,
    required this.type,
  });

  @override
  State<ConversationJoinRequestsPage> createState() => _ConversationJoinRequestsPageState();
}

class _ConversationJoinRequestsPageState extends State<ConversationJoinRequestsPage> {
  final db = Supabase.instance.client;
  bool loading = true;
  bool busy = false;
  String? error;
  List<Map<String, dynamic>> requests = [];
  Map<String, Map<String, dynamic>> profiles = {};

  String nameOf(String id) =>
      (profiles[id]?['display_name'] ?? profiles[id]?['username'] ?? 'کاربر').toString();

  String avatarOf(String id) => (profiles[id]?['avatar_url'] ?? '').toString();

  String dateOf(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return 'زمان نامشخص';
    final local = date.toLocal();
    return '${local.year}/${local.month.toString().padLeft(2, '0')}/${local.day.toString().padLeft(2, '0')} · ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  void toast(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = null; });
    try {
      final access = await ConversationSecurityService(db).loadAccess(widget.conversationId);
      if (access.type != widget.type || !access.can('approve_join')) {
        throw StateError('مجوز بررسی درخواست‌های عضویت را ندارید.');
      }

      final unified = List<Map<String, dynamic>>.from(
        await db.rpc('list_conversation_join_requests', params: {
          'p_conversation_id': widget.conversationId,
        }) as List,
      ).map((row) => {...row, 'request_source': 'unified'}).toList();

      var legacy = <Map<String, dynamic>>[];
      if (widget.type == 'group' && access.isManager) {
        try {
          legacy = List<Map<String, dynamic>>.from(
            await db.from('group_join_requests')
                .select('id,user_id,created_at,status,invite_id')
                .eq('conversation_id', widget.conversationId)
                .eq('status', 'pending')
                .order('created_at', ascending: false),
          ).map((row) => {...row, 'request_source': 'legacy'}).toList();
        } catch (_) {
          legacy = [];
        }
      }

      final combined = <Map<String, dynamic>>[...unified, ...legacy]
        ..sort((a, b) => (DateTime.tryParse('${b['created_at'] ?? ''}') ?? DateTime(1970))
            .compareTo(DateTime.tryParse('${a['created_at'] ?? ''}') ?? DateTime(1970)));

      final ids = combined.map((row) => row['user_id'].toString()).toSet().toList();
      final people = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(await db.from('profiles')
              .select('id,display_name,username,avatar_url')
              .inFilter('id', ids));

      if (!mounted) return;
      setState(() {
        requests = combined;
        profiles = {for (final person in people) person['id'].toString(): person};
        loading = false;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() { loading = false; error = e.toString(); });
    }
  }

  Future<void> review(Map<String, dynamic> request, bool approve) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final legacy = request['request_source'] == 'legacy';
      await db.rpc(
        legacy ? 'review_group_join_request' : 'review_conversation_join_request',
        params: {
          'p_request_id': request['id'].toString(),
          'p_approve': approve,
        },
      );
      toast(approve ? 'درخواست عضویت تأیید شد.' : 'درخواست عضویت رد شد.');
      await load();
    } catch (e) {
      toast('بررسی درخواست ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('درخواست‌های عضویت'),
        actions: [IconButton(onPressed: loading || busy ? null : load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock_outline_rounded, size: 42),
                    const SizedBox(height: 10),
                    Text(error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
                  ]),
                ))
              : requests.isEmpty
                  ? const Center(child: Text('درخواست عضویت در انتظار بررسی وجود ندارد.'))
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: requests.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final request = requests[index];
                        final userId = request['user_id'].toString();
                        final avatar = avatarOf(userId);
                        final source = request['request_source'] == 'legacy'
                            ? 'درخواست قدیمی گروه'
                            : (request['invite_link_id'] != null ? 'از طریق لینک دعوت' : 'درخواست عضویت');
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                CircleAvatar(
                                  backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                                  child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded) : null,
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(nameOf(userId), style: const TextStyle(fontWeight: FontWeight.w800)),
                                  Text('$source · ${dateOf(request['created_at'])}',
                                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                ])),
                              ]),
                              const SizedBox(height: 12),
                              Row(children: [
                                Expanded(child: OutlinedButton.icon(
                                  onPressed: busy ? null : () => review(request, false),
                                  icon: const Icon(Icons.close_rounded),
                                  label: const Text('رد درخواست'),
                                )),
                                const SizedBox(width: 8),
                                Expanded(child: FilledButton.icon(
                                  onPressed: busy ? null : () => review(request, true),
                                  icon: const Icon(Icons.check_rounded),
                                  label: const Text('تأیید عضویت'),
                                )),
                              ]),
                            ]),
                          ),
                        );
                      },
                    ),
    );
  }
}
