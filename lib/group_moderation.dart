import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'polish_widgets.dart';

class GroupModerationPage extends StatefulWidget {
  final String conversationId;
  final String title;
  const GroupModerationPage({super.key, required this.conversationId, required this.title});
  @override State<GroupModerationPage> createState() => _GroupModerationPageState();
}

class _GroupModerationPageState extends State<GroupModerationPage> {
  final db = Supabase.instance.client;
  bool loading = true, busy = false, isAdmin = false, isOwner = false, canDeleteMessages = false, canRemoveMembers = false;
  Map<String, dynamic>? group;
  String? loadError;
  List<Map<String, dynamic>> messages = [], members = [], banned = [];
  Map<String, Map<String, dynamic>> profiles = {};

  String nameOf(String id) {
    final p = profiles[id];
    return (p?['display_name'] ?? p?['username'] ?? 'کاربر').toString();
  }

  void toast(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> load() async {
    if (mounted && group == null) setState(() { loading = true; loadError = null; });
    try {
      final g = Map<String, dynamic>.from(await db.from('conversations').select('id,type,title,created_by').eq('id', widget.conversationId).single());
      final ms = List<Map<String, dynamic>>.from(await db.from('conversation_members').select('user_id,role,joined_at').eq('conversation_id', widget.conversationId).order('joined_at'));
      final rawMessages = await db.from('messages').select('id,conversation_id,sender_id,body,message_type,created_at,deleted_at').eq('conversation_id', widget.conversationId).order('created_at', ascending: false).limit(100);
      final bans = List<Map<String, dynamic>>.from(await db.from('group_banned_members').select('conversation_id,user_id,banned_by,reason,created_at').eq('conversation_id', widget.conversationId).order('created_at', ascending: false));
      final ids = <String>{...ms.map((m) => m['user_id'].toString()), ...bans.map((b) => b['user_id'].toString())};
      final people = ids.isEmpty ? <Map<String, dynamic>>[] : List<Map<String, dynamic>>.from(await db.from('profiles').select('id,display_name,username,avatar_url,is_verified').inFilter('id', ids.toList()));
      final uid = db.auth.currentUser?.id;
      final isOwnerNow = uid != null && g['created_by'].toString() == uid;
      final isAdminNow = uid != null && (isOwnerNow || ms.any((m) => m['user_id'].toString() == uid && ['admin', 'owner'].contains(m['role'])));
      Map<String,dynamic> permissions = {};
      if (isAdminNow && !isOwnerNow && uid != null) {
        try {
          final row = await db.from('group_admin_permissions').select('can_delete_messages,can_remove_members').eq('conversation_id', widget.conversationId).eq('user_id', uid).maybeSingle();
          if (row != null) permissions = Map<String,dynamic>.from(row);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        group = g; members = ms; messages = List<Map<String, dynamic>>.from(rawMessages); banned = bans; loadError = null;
        profiles = {for (final p in people) p['id'].toString(): p};
        isOwner = isOwnerNow; isAdmin = isAdminNow;
        canDeleteMessages = isOwnerNow || permissions['can_delete_messages'] == true;
        canRemoveMembers = isOwnerNow || permissions['can_remove_members'] == true;
        loading = false;
      });
    } catch (e) {
      if (mounted) { setState(() { loading = false; loadError = e.toString(); }); toast('بارگذاری مدیریت گروه ناموفق بود؛ می‌توانید دوباره تلاش کنید.'); }
    }
  }

  Future<void> deleteMessage(String id) async {
    if (!canDeleteMessages || busy) return;
    setState(() => busy = true);
    try { await db.rpc('delete_group_message_for_everyone', params: {'p_conversation_id': widget.conversationId, 'p_message_id': id}); toast('پیام برای همه حذف شد.'); await load(); }
    catch (e) { toast('حذف پیام ناموفق بود: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> banMember(String id) async {
    if (!canRemoveMembers || busy || id == group?['created_by'].toString()) return;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: Text('محروم‌کردن ${nameOf(id)}'), content: TextField(controller: reason, maxLines: 3, decoration: const InputDecoration(labelText: 'دلیل (اختیاری)')), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لغو')), FilledButton(style: FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error, foregroundColor: Theme.of(d).colorScheme.onError), onPressed: () => Navigator.pop(d, true), child: const Text('محروم و حذف شود'))])) ?? false;
    final text = reason.text.trim(); reason.dispose();
    if (!ok) return;
    setState(() => busy = true);
    try { await db.rpc('ban_group_member', params: {'p_conversation_id': widget.conversationId, 'p_user_id': id, 'p_reason': text.isEmpty ? null : text}); toast('عضو حذف و محروم شد.'); await load(); }
    catch (e) { toast('محروم‌کردن ناموفق بود: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> unbanMember(String id) async {
    if (!canRemoveMembers || busy) return;
    setState(() => busy = true);
    try { await db.rpc('unban_group_member', params: {'p_conversation_id': widget.conversationId, 'p_user_id': id}); toast('محرومیت برداشته شد.'); await load(); }
    catch (e) { toast('رفع محرومیت ناموفق بود: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override void initState() { super.initState(); load(); }

  @override Widget build(BuildContext context) {
    if (loading) return Scaffold(appBar: AppBar(title: const Text('مدیریت گروه')), body: const AppSkeletonList(count: 6));
    if (group == null) return Scaffold(
      appBar: AppBar(title: const Text('مدیریت گروه')),
      body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_rounded, size: 46),
        const SizedBox(height: 12),
        const Text('اطلاعات مدیریت گروه بارگذاری نشد. اتصال اینترنت یا دسترسی را بررسی کنید.', textAlign: TextAlign.center),
        if ((loadError ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(loadError!, maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant))),
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
      ]))),
    );
    if (!isAdmin) return Scaffold(appBar: AppBar(title: Text(widget.title)), body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.lock_outline_rounded, size: 46),
      const SizedBox(height: 12),
      const Text('دسترسی مدیریت گروه ندارید. فقط مدیران مجاز می‌توانند این بخش را ببینند.', textAlign: TextAlign.center),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: load, icon: const Icon(Icons.refresh_rounded), label: const Text('بررسی دوباره')),
    ]))));
    final active = messages.where((m) => m['deleted_at'] == null).toList();
    return Scaffold(
      appBar: AppBar(title: Text('مدیریت ${(group?['title'] ?? widget.title).toString()}'), actions: [IconButton(tooltip: 'تازه‌سازی', onPressed: busy ? null : load, icon: const Icon(Icons.refresh_rounded))]),
      body: RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.all(14), children: [
        Card(child: ListTile(leading: const Icon(Icons.info_outline_rounded), title: const Text('راهنمای مدیریت'), subtitle: const Text('حذف پیام برای همه، اخراج عضو و محرومیت از عضویت دوباره سه کار متفاوت هستند. فقط گزینه‌های مجاز برای نقش شما فعال‌اند.'))),
        Card(child: ListTile(leading: Icon(Icons.admin_panel_settings_rounded, color: Theme.of(context).colorScheme.primary), title: Text(isOwner ? 'کنترل کامل مالک' : 'مدیریت گروه'), subtitle: const Text('حذف پیام برای همه و مدیریت اعضا'))),
        const SizedBox(height: 12), Text('پیام‌های اخیر (${active.length})', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        ...active.map((m) => Card(child: ListTile(title: Text(nameOf(m['sender_id'].toString()), style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text((m['body'] ?? '').toString(), maxLines: 3, overflow: TextOverflow.ellipsis), trailing: canDeleteMessages ? IconButton(onPressed: busy ? null : () => deleteMessage(m['id'].toString()), icon: const Icon(Icons.delete_sweep_rounded)) : null))),
        const SizedBox(height: 14), Text('اعضا (${members.length})', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        ...members.map((m) { final id = m['user_id'].toString(); final owner = id == group?['created_by'].toString(); return Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.person)), title: Text(nameOf(id)), subtitle: Text(owner ? '👑 مالک' : (m['role'] ?? 'member').toString()), trailing: owner || id == db.auth.currentUser?.id || !canRemoveMembers ? null : IconButton(onPressed: busy ? null : () => banMember(id), icon: const Icon(Icons.person_remove_rounded)))); }),
        const SizedBox(height: 14), Text('محروم‌شده‌ها (${banned.length})', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        ...banned.map((b) { final id = b['user_id'].toString(); return Card(child: ListTile(title: Text(nameOf(id)), subtitle: Text((b['reason'] ?? 'بدون دلیل').toString()), trailing: canRemoveMembers ? IconButton(onPressed: busy ? null : () => unbanMember(id), icon: const Icon(Icons.lock_open_rounded)) : null)); }),
      ])),
    );
  }
}
