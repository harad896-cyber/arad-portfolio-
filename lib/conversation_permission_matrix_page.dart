import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'conversation_security_service.dart';

class ConversationPermissionMatrixPage extends StatefulWidget {
  final String conversationId;
  final String title;
  const ConversationPermissionMatrixPage({super.key, required this.conversationId, required this.title});
  @override State<ConversationPermissionMatrixPage> createState() => _ConversationPermissionMatrixPageState();
}

class _ConversationPermissionMatrixPageState extends State<ConversationPermissionMatrixPage> {
  final db = Supabase.instance.client;
  ConversationAccess? access;
  List<Map<String,dynamic>> rows = [];
  List<Map<String,dynamic>> requests = [];
  bool loading = true;
  String? error;
  bool saving = false;
  bool allowReactions = true;
  bool commentsEnabled = false;
  String channelMode = 'one_way';
  String whoCanReact = 'all_members';
  String whoCanComment = 'all_members';
  Map<String,bool> chatSettings = {};

  static const groupPermissions = <String,String>{
    'send_messages':'ارسال پیام',
    'send_media':'ارسال رسانه',
    'send_stickers':'ارسال استیکر',
    'add_members':'افزودن عضو',
    'create_invite_link':'ساخت لینک دعوت',
    'revoke_invite_link':'ابطال لینک دعوت',
    'pin_messages':'سنجاق پیام',
    'delete_others_messages':'حذف پیام دیگران',
    'edit_group_info':'ویرایش اطلاعات گروه',
    'mention_all':'منشن همه',
    'mute_member':'بی‌صداکردن عضو',
    'remove_member':'حذف عضو',
    'change_role':'تغییر نقش',
    'approve_join':'تأیید درخواست عضویت',
    'lock_group':'قفل گروه',
    'delete_group':'حذف گروه',
    'leave_group':'ترک گروه',
    'react':'واکنش به پیام‌ها',
  };
  static const channelPermissions = <String,String>{
    'send_messages':'انتشار پیام',
    'send_media':'انتشار رسانه',
    'edit_own_message':'ویرایش پیام خود',
    'delete_others_messages':'حذف پیام دیگران',
    'add_admin':'افزودن مدیر',
    'remove_admin':'حذف مدیر',
    'edit_channel_info':'ویرایش اطلاعات کانال',
    'create_invite_link':'ساخت لینک دعوت',
    'revoke_invite_link':'ابطال لینک دعوت',
    'pin_messages':'سنجاق پست',
    'mute_channel':'بی‌صداکردن کانال',
    'react':'واکنش به پست‌ها',
    'comment':'دیدگاه‌گذاری',
    'toggle_comments':'فعال/غیرفعال‌کردن دیدگاه',
    'cross_post':'نگاشت و انتشار هم‌زمان',
    'delete_channel':'حذف کانال',
    'leave_channel':'ترک کانال',
  };

  String roleLabel(String role) => switch(role) {
    'admin' => 'مدیر',
    'publisher' => 'ناشر',
    'moderator' => 'ناظر قدیمی',
    'member' => 'عضو',
    'subscriber' => 'دنبال‌کننده',
    _ => role,
  };

  @override
  void didUpdateWidget(covariant ConversationPermissionMatrixPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId) {
      // Permission values are conversation-scoped; clear the previous group's
      // matrix before loading the newly selected group or channel.
      access = null;
      rows = [];
      requests = [];
      chatSettings = {};
      allowReactions = true;
      commentsEnabled = false;
      channelMode = 'one_way';
      whoCanReact = 'all_members';
      whoCanComment = 'all_members';
      loading = true;
      error = null;
      saving = false;
      load();
    }
  }

  Future<void> load() async {
    final conversationId = widget.conversationId;
    if (mounted) setState(() { loading = true; error = null; });
    try {
      final service = ConversationSecurityService(db);
      final a = await service.loadAccess(conversationId);
      if (!mounted || widget.conversationId != conversationId) return;
      if (!a.isManager) {
        if (!mounted) return;
        setState(() { access = a; rows = []; requests = []; loading = false; });
        return;
      }
      final results = await Future.wait<dynamic>([
        db.rpc('get_conversation_permission_matrix', params: {'p_conversation_id': conversationId}),
        db.from('conversation_settings')
            .select('allow_reactions,who_can_react,comments_enabled,who_can_comment')
            .eq('conversation_id', conversationId).maybeSingle(),
        db.from('conversations').select('channel_mode').eq('id', conversationId).maybeSingle(),
        db.from(a.type == 'channel' ? 'channel_settings' : 'group_settings')
            .select('permission_code,enabled').eq('chat_id', conversationId),
      ]);
      final list = List<Map<String,dynamic>>.from(results[0] as List);
      final settings = results[1] as Map?;
      final conversation = results[2] as Map?;
      final loadedChatSettings = <String,bool>{
        for (final item in List<Map<String,dynamic>>.from(results[3] as List))
          item['permission_code'].toString(): item['enabled'] == true,
      };
      final pending = a.can('approve_join')
          ? List<Map<String,dynamic>>.from(await db.rpc('list_conversation_join_requests', params: {'p_conversation_id': conversationId}) as List)
          : <Map<String,dynamic>>[];
      if (!mounted || widget.conversationId != conversationId) return;
      setState(() {
        access = a;
        rows = list;
        requests = pending;
        allowReactions = settings?['allow_reactions'] != false;
        whoCanReact = (settings?['who_can_react'] ?? 'all_members').toString();
        commentsEnabled = settings?['comments_enabled'] == true;
        channelMode = (conversation?['channel_mode'] ?? 'one_way').toString();
        whoCanComment = (settings?['who_can_comment'] ?? 'all_members').toString();
        chatSettings = loadedChatSettings;
        loading = false;
      });
    } catch (e) {
      if (mounted && widget.conversationId == conversationId) {
        setState(() { error = e.toString(); loading = false; });
      }
    }
  }

  bool valueOf(String role, String key) => rows.any((r) => r['role'] == role && r['permission_key'] == key && r['enabled'] == true);

  bool _channelRoleLocked(String role, String key, bool isChannel) {
    if (!isChannel) {
      if (role == 'member' && const {
        'create_invite_link','revoke_invite_link','pin_messages','delete_others_messages',
        'edit_group_info','mention_all','mute_member','remove_member','change_role',
        'approve_join','lock_group','delete_group',
      }.contains(key)) return true;
      return false;
    }
    if (role == 'subscriber' && !const {
      'react','comment','mute_channel','leave_channel',
    }.contains(key)) return true;
    if (role == 'publisher' && !const {
      'send_messages','send_media','edit_own_message','react','comment','mute_channel','leave_channel',
    }.contains(key)) return true;
    if (role == 'admin' && const {
      'add_admin','remove_admin','cross_post','delete_channel',
    }.contains(key)) return true;
    return false;
  }

  bool _effectiveValueOf(String role, String key, bool isChannel) {
    return _channelRoleLocked(role, key, isChannel) ? false : valueOf(role, key);
  }

  Future<void> update(String role, String key, bool value) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await ConversationSecurityService(db).setRolePermission(widget.conversationId, role, key, value);
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مجوز در سرور ذخیره شد.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ذخیره مجوز ناموفق بود: $e')));
    } finally { if (mounted) setState(() => saving = false); }
  }

  Future<void> saveSharedSettings() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await ConversationSecurityService(db).updateSharedSettings(
        widget.conversationId,
        allowReactions: allowReactions,
        whoCanReact: whoCanReact,
        commentsEnabled: access?.type == 'channel' && commentsEnabled,
        whoCanComment: whoCanComment,
      );
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تنظیمات مشترک در سرور ذخیره شد.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ذخیره تنظیمات مشترک ناموفق بود: $e')),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }


  Future<void> setChatSetting(String key, bool enabled) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await ConversationSecurityService(db).setChatPermissionSetting(
        widget.conversationId, key, enabled,
      );
      if (!mounted) return;
      setState(() => chatSettings[key] = enabled);
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('محدودیت گفتگو در سرور ذخیره شد.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ذخیره محدودیت ناموفق بود: $e')),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> reviewRequest(String id, bool approve) async {
    try {
      await db.rpc('review_conversation_join_request', params: {'p_request_id': id, 'p_approve': approve});
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(approve ? 'عضویت تأیید شد.' : 'درخواست رد شد.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('بررسی درخواست ناموفق بود: $e')));
    }
  }

  @override void initState() { super.initState(); load(); }

  @override Widget build(BuildContext context) {
    final isChannel = access?.type == 'channel';
    final roles = isChannel ? const ['admin','publisher','subscriber'] : const ['admin','member'];
    final permissionEntries = isChannel ? channelPermissions.entries : groupPermissions.entries;
    final settingLabels = isChannel
      ? const <String,String>{
          'send_messages':'فعال‌بودن انتشار پیام',
          'send_media':'فعال‌بودن انتشار رسانه',
          'edit_channel_info':'اجازه ویرایش اطلاعات کانال',
          'create_invite_link':'فعال‌بودن لینک دعوت',
          'pin_messages':'فعال‌بودن سنجاق پست',
          'react':'فعال‌بودن واکنش‌ها',
          'comment':'فعال‌بودن دیدگاه‌ها',
          'toggle_comments':'امکان مدیریت دیدگاه‌ها',
          'cross_post':'فعال‌بودن نگاشت',
        }
      : const <String,String>{
          'send_messages':'فعال‌بودن ارسال پیام',
          'send_media':'فعال‌بودن ارسال رسانه',
          'send_stickers':'فعال‌بودن استیکر',
          'add_members':'امکان افزودن عضو',
          'create_invite_link':'فعال‌بودن لینک دعوت',
          'pin_messages':'فعال‌بودن سنجاق پیام',
          'mention_all':'فعال‌بودن منشن همه',
          'lock_group':'امکان قفل گروه',
        };
    final settingEntries = settingLabels.entries.where(
      (entry) => entry.key != 'cross_post' || access?.role == 'owner',
    );
    return Scaffold(
      appBar: AppBar(title: Text('مجوزهای ${isChannel ? 'کانال' : 'گروه'}')),
      body: loading ? const Center(child: CircularProgressIndicator()) : error != null
        ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('بارگذاری مجوزها ناموفق بود.'), const SizedBox(height: 8), Text(error!, textAlign: TextAlign.center), TextButton(onPressed: load, child: const Text('تلاش دوباره'))])))
        : access?.isManager != true
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('فقط مالک یا مدیر مجاز به مشاهده و تغییر ماتریس مجوزها است.', textAlign: TextAlign.center)))
        : ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 6),
            Text(isChannel ? (channelMode == 'two_way' ? 'در کانال دوطرفه هم انتشار پست فقط برای مالک، مدیر و ناشر است؛ دنبال‌کنندگان فقط در صورت فعال‌بودن دیدگاه‌ها نظر می‌گذارند.' : 'در کانال یک‌طرفه فقط مالک، مدیر و ناشر اجازه انتشار دارند. این محدودیت در دیتابیس هم اعمال می‌شود.') : 'مجوزهای اعضای گروه مستقل از مجوزهای کانال ذخیره می‌شوند.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    access?.type == 'channel' ? 'تنظیمات عمومی همین کانال' : 'تنظیمات عمومی همین گروه',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text('این گزینه‌ها فقط روی همین گفتگو اثر دارند و با گروه یا کانال دیگری مشترک نیستند.',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('فعال‌بودن واکنش‌ها'),
                    value: allowReactions,
                    onChanged: saving ? null : (v) => setState(() => allowReactions = v),
                  ),
                  DropdownButtonFormField<String>(
                    value: whoCanReact,
                    decoration: const InputDecoration(labelText: 'چه کسانی واکنش بدهند؟'),
                    items: const [
                      DropdownMenuItem(value: 'all_members', child: Text('همه اعضا')),
                      DropdownMenuItem(value: 'admins_only', child: Text('فقط مدیران')),
                      DropdownMenuItem(value: 'owner_only', child: Text('فقط مالک')),
                    ],
                    onChanged: saving ? null : (v) { if (v != null) setState(() => whoCanReact = v); },
                  ),
                  if (isChannel) ...[
                    const Divider(height: 24),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('فعال‌کردن گفتگوی مرتبط و دیدگاه‌ها'),
                      subtitle: const Text('مشترکان فقط در صورت فعال‌بودن این گزینه می‌توانند زیر پست‌ها نظر بدهند.'),
                      value: commentsEnabled,
                      onChanged: saving ? null : (v) => setState(() => commentsEnabled = v),
                    ),
                    DropdownButtonFormField<String>(
                      value: whoCanComment,
                      decoration: const InputDecoration(labelText: 'چه کسانی دیدگاه بگذارند؟'),
                      items: const [
                        DropdownMenuItem(value: 'all_members', child: Text('همه مشترکان و مدیران')),
                        DropdownMenuItem(value: 'admins_only', child: Text('فقط مدیران')),
                        DropdownMenuItem(value: 'owner_only', child: Text('فقط مالک')),
                      ],
                      onChanged: saving ? null : (v) { if (v != null) setState(() => whoCanComment = v); },
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(width: double.infinity, child: FilledButton.icon(
                    onPressed: saving ? null : saveSharedSettings,
                    icon: const Icon(Icons.save_rounded),
                    label: const Text('ذخیره تنظیمات مشترک'),
                  )),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('کلیدهای اصلی گفتگو', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text('خاموش‌کردن هر گزینه دسترسی مربوطه را در سرور می‌بندد؛ مالک همچنان دسترسی مالکیتی خود را حفظ می‌کند.',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  for (final entry in settingEntries)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(entry.value),
                      value: chatSettings[entry.key] ?? true,
                      onChanged: saving ? null : (value) => setChatSetting(entry.key, value),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            if (access?.can('approve_join') == true) ...[
              Card(child: ExpansionTile(
                title: Text('درخواست‌های عضویت (${requests.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
                children: requests.isEmpty
                  ? [const ListTile(title: Text('درخواست معلقی وجود ندارد.'))]
                  : [for (final request in requests) ListTile(
                      title: Text('کاربر ${request['user_id']}'),
                      subtitle: Text('ثبت‌شده: ${request['created_at']}'),
                      trailing: Wrap(spacing: 4, children: [
                        IconButton(tooltip: 'رد', onPressed: () => reviewRequest(request['id'].toString(), false), icon: const Icon(Icons.close_rounded)),
                        IconButton(tooltip: 'تأیید', onPressed: () => reviewRequest(request['id'].toString(), true), icon: const Icon(Icons.check_rounded)),
                      ]),
                    )],
              )),
              const SizedBox(height: 8),
            ],
            for (final role in roles) Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                initiallyExpanded: role == 'member' || role == 'subscriber',
                title: Text(roleLabel(role), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(role == 'admin' && access?.role != 'owner' ? 'تغییر مجوز مدیر فقط در اختیار مالک است.' : 'تنظیم دسترسی‌های این نقش'),
                children: [
                  for (final entry in permissionEntries)
                    SwitchListTile(
                      dense: true,
                      title: Text(entry.value),
                      subtitle: _channelRoleLocked(role, entry.key, isChannel)
                          ? const Text('در کانال این دسترسی فقط برای نقش‌های مجاز فعال است.')
                          : null,
                      value: _effectiveValueOf(role, entry.key, isChannel),
                      onChanged: saving ||
                        (role == 'admin' && access?.role != 'owner') ||
                        (entry.key == 'approve_join' && role != 'admin') ||
                        _channelRoleLocked(role, entry.key, isChannel)
                        ? null : (v) => update(role, entry.key, v),
                    ),
                ],
              ),
            ),
          ],
        ),
    );
  }
}
