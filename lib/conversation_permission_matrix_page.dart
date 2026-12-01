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

  static const permissions = <String,String>{
    'send_messages':'ارسال پیام',
    'send_media':'ارسال رسانه',
    'add_members':'افزودن عضو',
    'ban_members':'محروم‌سازی عضو',
    'create_invite_link':'ساخت لینک دعوت',
    'revoke_invite_link':'ابطال لینک دعوت',
    'pin_messages':'سنجاق پیام',
    'delete_messages':'حذف پیام',
    'edit_group_info':'ویرایش اطلاعات',
    'mention_all':'منشن همه',
    'mute_members':'بی‌صداکردن عضو',
    'react':'واکنش به پست‌ها',
    'comment':'دیدگاه‌گذاری',
    'view_members':'مشاهده اعضا',
    'approve_join':'تأیید درخواست عضویت',
  };

  String roleLabel(String role) => switch(role) {
    'admin' => 'مدیر',
    'moderator' => 'ناظر',
    'member' => 'عضو',
    'subscriber' => 'مشترک',
    _ => role,
  };

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final service = ConversationSecurityService(db);
      final a = await service.loadAccess(widget.conversationId);
      if (!a.isManager) {
        if (!mounted) return;
        setState(() { access = a; rows = []; requests = []; loading = false; });
        return;
      }
      final raw = await db.rpc('get_conversation_permission_matrix', params: {'p_conversation_id': widget.conversationId});
      final list = List<Map<String,dynamic>>.from(raw as List);
      final pending = a.can('approve_join')
          ? List<Map<String,dynamic>>.from(await db.rpc('list_conversation_join_requests', params: {'p_conversation_id': widget.conversationId}) as List)
          : <Map<String,dynamic>>[];
      if (!mounted) return;
      setState(() { access = a; rows = list; requests = pending; loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
    }
  }

  bool valueOf(String role, String key) => rows.any((r) => r['role'] == role && r['permission_key'] == key && r['enabled'] == true);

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
    final roles = isChannel ? const ['admin','moderator','subscriber'] : const ['admin','moderator','member'];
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
            Text(isChannel ? 'در کانال فقط مالک و مدیر اجازه انتشار دارند. این محدودیت در دیتابیس هم اعمال می‌شود.' : 'مجوزهای اعضای گروه مستقل از مجوزهای کانال ذخیره می‌شوند.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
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
                  for (final entry in permissions.entries)
                    SwitchListTile(
                      dense: true,
                      title: Text(entry.value),
                      value: valueOf(role, entry.key),
                      onChanged: saving ||
                        (role == 'admin' && access?.role != 'owner') ||
                        (entry.key == 'delete_messages' && role != 'admin') ||
                        (entry.key == 'approve_join' && role != 'admin') ||
                        (isChannel && role != 'admin' && const {
                          'send_messages','send_media','add_members','remove_members',
                          'create_invite_link','revoke_invite_link','pin_messages',
                          'delete_messages','edit_group_info','mute_members','ban_members',
                          'approve_join','mention_all',
                        }.contains(entry.key))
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
