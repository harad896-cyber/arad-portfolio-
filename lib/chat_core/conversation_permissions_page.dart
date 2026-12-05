import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ConversationPermissionsPage extends StatefulWidget {
  final String conversationId;
  final String title;
  final String type;

  const ConversationPermissionsPage({
    super.key,
    required this.conversationId,
    required this.title,
    required this.type,
  });

  @override
  State<ConversationPermissionsPage> createState() => _ConversationPermissionsPageState();
}

class _ConversationPermissionsPageState extends State<ConversationPermissionsPage> {
  final db = Supabase.instance.client;
  bool loading = true;
  bool saving = false;
  bool canManage = false;
  bool allowReactions = true;
  bool commentsEnabled = false;
  String addMembers = 'admins_only';
  String createInvite = 'admins_only';
  String sendMessages = 'all_members';
  String pinMessages = 'admins_only';
  String editInfo = 'admins_only';
  String reactWho = 'all_members';
  String commentWho = 'all_members';
  String? error;

  bool get channel => widget.type == 'channel';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final uid = db.auth.currentUser?.id;
      if (uid == null) throw StateError('ابتدا وارد حساب شوید.');
      final results = await Future.wait<dynamic>([
        db.from('conversations').select('created_by,type').eq('id', widget.conversationId).single(),
        db.from('conversation_members').select('role').eq('conversation_id', widget.conversationId).eq('user_id', uid).maybeSingle(),
        db.from('conversation_admins').select('role').eq('conversation_id', widget.conversationId).eq('user_id', uid).maybeSingle(),
        db.from('conversation_settings').select('who_can_add_members,who_can_create_invite_link,who_can_send_messages,who_can_pin,who_can_edit_info,allow_reactions,who_can_react,comments_enabled,who_can_comment').eq('conversation_id', widget.conversationId).maybeSingle(),
      ]);
      final conversation = Map<String, dynamic>.from(results[0] as Map);
      final member = results[1] as Map?;
      final admin = results[2] as Map?;
      final settings = Map<String, dynamic>.from((results[3] as Map?) ?? const {});
      final isOwner = conversation['created_by']?.toString() == uid;
      final isAdmin = member?['role'] == 'admin' || member?['role'] == 'owner' || admin?['role'] == 'admin' || admin?['role'] == 'owner';
      if (conversation['type'] != widget.type) throw StateError('نوع گفتگو با صفحه تنظیمات مطابقت ندارد.');
      if (!mounted) return;
      setState(() {
        canManage = isOwner || isAdmin;
        addMembers = (settings['who_can_add_members'] ?? (channel ? 'admins_only' : 'all_members')).toString();
        createInvite = (settings['who_can_create_invite_link'] ?? 'admins_only').toString();
        sendMessages = (settings['who_can_send_messages'] ?? (channel ? 'admins_only' : 'all_members')).toString();
        pinMessages = (settings['who_can_pin'] ?? 'admins_only').toString();
        editInfo = (settings['who_can_edit_info'] ?? 'admins_only').toString();
        allowReactions = settings['allow_reactions'] != false;
        reactWho = (settings['who_can_react'] ?? 'all_members').toString();
        commentsEnabled = settings['comments_enabled'] == true;
        commentWho = (settings['who_can_comment'] ?? 'all_members').toString();
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { loading = false; error = e.toString(); });
    }
  }

  String _scopeLabel(String value) => switch (value) {
    'all_members' => 'همه اعضا',
    'owner_only' => 'فقط مالک',
    _ => 'مالک و مدیران',
  };

  Widget _scopeField(String title, String value, ValueChanged<String?> onChanged, {bool allowAll = true}) {
    final values = allowAll ? const ['all_members', 'admins_only', 'owner_only'] : const ['admins_only', 'owner_only'];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      trailing: DropdownButton<String>(
        value: values.contains(value) ? value : 'admins_only',
        items: values.map((v) => DropdownMenuItem(value: v, child: Text(_scopeLabel(v)))).toList(),
        onChanged: saving ? null : onChanged,
      ),
    );
  }

  Future<void> _save() async {
    if (!canManage || saving) return;
    setState(() => saving = true);
    try {
      await db.rpc('update_conversation_security_settings', params: {
        'p_conversation_id': widget.conversationId,
        'p_who_can_add_members': channel ? 'admins_only' : addMembers,
        'p_who_can_create_invite_link': channel ? 'admins_only' : createInvite,
        'p_who_can_send_messages': channel ? 'admins_only' : sendMessages,
        'p_who_can_pin': channel ? 'admins_only' : pinMessages,
        'p_who_can_edit_info': channel ? 'admins_only' : editInfo,
        'p_allow_reactions': allowReactions,
        'p_who_can_react': reactWho,
        'p_comments_enabled': channel && commentsEnabled,
        'p_who_can_comment': commentWho,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مجوزها در سرور ذخیره شد.')));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ذخیره مجوزها انجام نشد: $e')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(channel ? 'مجوزهای کانال' : 'مجوزهای گروه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('بارگذاری مجوزها ناموفق بود.\n$error', textAlign: TextAlign.center)))
              : !canManage
                  ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('فقط مالک یا مدیر می‌تواند مجوزهای این گفتگو را تغییر دهد.', textAlign: TextAlign.center)))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [Icon(channel ? Icons.campaign_rounded : Icons.groups_rounded, color: scheme.primary), const SizedBox(width: 8), Expanded(child: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)))]),
                              const SizedBox(height: 8),
                              Text(channel
                                  ? 'اعضای کانال فقط خواننده‌اند؛ انتشار پست در سرور فقط برای مالک و مدیران مجاز است.'
                                  : 'برای هر قابلیت مشخص کنید همه اعضا اجازه دارند یا فقط مدیران. کنترل نهایی همیشه در سرور انجام می‌شود.',
                                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5)),
                            ]),
                          ),
                        ),
                        if (!channel) ...[
                          Card(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Column(children: [
                            _scopeField('چه کسانی عضو اضافه کنند؟', addMembers, (v) => setState(() => addMembers = v!)),
                            const Divider(height: 1),
                            _scopeField('چه کسانی لینک دعوت بسازند؟', createInvite, (v) => setState(() => createInvite = v!)),
                            const Divider(height: 1),
                            _scopeField('چه کسانی پیام و رسانه بفرستند؟', sendMessages, (v) => setState(() => sendMessages = v!)),
                            const Divider(height: 1),
                            _scopeField('چه کسانی پیام را سنجاق کنند؟', pinMessages, (v) => setState(() => pinMessages = v!)),
                            const Divider(height: 1),
                            _scopeField('چه کسانی نام و توضیحات را ویرایش کنند؟', editInfo, (v) => setState(() => editInfo = v!)),
                          ]))),
                        ] else ...[
                          Card(child: Column(children: [
                            SwitchListTile(
                              title: const Text('واکنش به پست‌ها'),
                              subtitle: const Text('اعضا می‌توانند به پست‌های کانال واکنش بدهند.'),
                              value: allowReactions,
                              onChanged: saving ? null : (v) => setState(() => allowReactions = v),
                            ),
                            if (allowReactions) Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: _scopeField('چه کسانی واکنش بدهند؟', reactWho, (v) => setState(() => reactWho = v!)),
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              title: const Text('فعال‌کردن دیدگاه پست‌ها'),
                              subtitle: const Text('در صورت فعال‌بودن، دیدگاه‌ها از واکنش‌ها جدا ثبت می‌شوند.'),
                              value: commentsEnabled,
                              onChanged: saving ? null : (v) => setState(() => commentsEnabled = v),
                            ),
                            if (commentsEnabled) Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: _scopeField('چه کسانی دیدگاه بگذارند؟', commentWho, (v) => setState(() => commentWho = v!)),
                            ),
                          ])),
                        ],
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: saving ? null : _save,
                          icon: saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.security_rounded),
                          label: const Text('ذخیره مجوزهای سرور'),
                        ),
                      ],
                    ),
    );
  }
}
