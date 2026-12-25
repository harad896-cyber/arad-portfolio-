import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'profile/public_user_profile_page.dart';
import 'group_moderation.dart';
import 'group_advanced_admin.dart';
import 'group_admin_permissions_page.dart';
import 'channel_management.dart';
import 'polish_widgets.dart';
import 'conversation_permission_matrix_page.dart';
import 'conversation_security_service.dart';
import 'conversation_join_requests_page.dart';
import 'voice_message_player.dart';

Widget _groupMediaCount(IconData icon, String label, int count) {
  return Builder(builder: (context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(color: scheme.primaryContainer.withValues(alpha: .4),
        borderRadius: BorderRadius.circular(18)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: scheme.primary),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        const SizedBox(width: 4),
        Text('$count', style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
      ]),
    );
  });
}

class GroupProfilePage extends StatefulWidget {
  final String conversationId;
  final String title;
  const GroupProfilePage({super.key, required this.conversationId, required this.title});
  @override State<GroupProfilePage> createState() => _GroupProfilePageState();
}

class _GroupProfilePageState extends State<GroupProfilePage> {
  final TextEditingController _memberSearchController = TextEditingController();
  final db = Supabase.instance.client;
  Map<String, dynamic>? group;
  List<Map<String, dynamic>> members = [];
  List<Map<String, dynamic>> sharedItems = [];
  Map<String, Map<String, dynamic>> sharedAttachments = {};
  List<Map<String, dynamic>> auditEvents = [];
  Map<String, Map<String, dynamic>> profiles = {};
  int onlineCount = 0;
  int memberCount = 0;
  bool loading = true, admin = false, owner = false, busy = false, canAddMembers = false, canRemoveMembers = false, canEditGroup = false, canMuteMembers = false, canApproveJoin = false, canCreateInvite = false, canRevokeInvite = false;
  Map<String, Map<String, dynamic>> memberRestrictions = {};
  bool get canManageInvite => canCreateInvite || canRevokeInvite;
  String? loadError;
  Map<String, dynamic> customSettings = <String, dynamic>{};
  RealtimeChannel? _groupSettingsChannel;

  void _watchGroupSettings() {
    final id = widget.conversationId;
    if (_groupSettingsChannel != null) db.removeChannel(_groupSettingsChannel!);
    _groupSettingsChannel = db.channel('group-settings-$id')
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'conversations',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: id),
        callback: (payload) {
          if (!mounted || widget.conversationId != id || payload.newRecord.isEmpty) return;
          setState(() => group = {...?group, ...payload.newRecord});
        })
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'group_custom_settings',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'conversation_id', value: id),
        callback: (payload) {
          final rowId = payload.newRecord['conversation_id']?.toString();
          if (!mounted || widget.conversationId != id || rowId != id) return;
          setState(() => customSettings = Map<String, dynamic>.from(payload.newRecord));
        })
      ..subscribe();
  }

  String nameOf(String id) => (profiles[id]?['display_name'] ?? profiles[id]?['username'] ?? 'کاربر').toString();
  String avatarOf(String id) => (profiles[id]?['avatar_url'] ?? '').toString();
  void toast(String s) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s))); }

  String auditActionLabel(String action) {
    const labels = <String, String>{
      'member_added': 'عضو توسط مدیر اضافه شد',
      'joined_by_link': 'عضویت با لینک دعوت',
      'join_requested_by_link': 'درخواست عضویت با لینک',
      'joined_by_public_username': 'عضویت از طریق نام گروه',
      'join_requested_by_public_username': 'درخواست عضویت از نام گروه',
      'joined_after_approval': 'درخواست عضویت تأیید شد',
      'member_removed': 'عضو از گروه حذف شد',
      'member_banned': 'عضو محروم شد',
      'member_restricted': 'محدودیت ارسال عضو فعال شد',
      'member_unmuted': 'محدودیت ارسال عضو برداشته شد',
      'member_unbanned': 'محرومیت عضو برداشته شد',
      'admin_promoted': 'عضو مدیر شد',
      'admin_demoted': 'دسترسی مدیریت برداشته شد',
      'group_updated': 'تنظیمات گروه تغییر کرد',
      'settings_updated': 'تنظیمات گروه یا کانال تغییر کرد',
      'message_pinned': 'پیام سنجاق شد',
      'message_unpinned': 'سنجاق پیام برداشته شد',
      'join_request_rejected': 'درخواست عضویت رد شد',
    };
    return labels[action] ?? action.replaceAll('_', ' ');
  }

  Future<void> load() async {
    if (db.auth.currentSession == null || db.auth.currentUser == null) {
      if (mounted) setState(() { loading = false; loadError = 'نشست ورود در دسترس نیست؛ دوباره وارد شوید.'; });
      debugPrint('Group management blocked: no authenticated Supabase session.');
      return;
    }
    if (mounted && group == null) {
      setState(() { loading = true; loadError = null; });
    }
    try {
      // The server is the authority for role resolution and permissions.
      // Never infer add/edit rights from legacy UI flags or a partial member row.
      // Load only the data required to render the group profile immediately.
      // Audit, restrictions and shared media are secondary and load afterwards.
      final conversationId = widget.conversationId;
      final initialReads = await Future.wait<dynamic>([
        db.from('conversations')
            .select('id,type,title,avatar_url,description,created_by,username,is_public,join_approval,only_admins_can_post,group_allow_member_text,group_allow_member_media,group_allow_member_stickers_gifs,only_admins_can_add,allow_reactions,auto_delete_seconds,group_protect_content,group_hide_members')
            .eq('id', conversationId)
            .single()
            .timeout(const Duration(seconds: 8)),
        ConversationSecurityService(db).loadAccess(conversationId),
        db.from('group_custom_settings').select('conversation_id,visibility,slow_mode_seconds,welcome_message,rules,anonymous_admins_enabled,group_tag,theme_key,updated_at,updated_by').eq('conversation_id', conversationId).maybeSingle().timeout(const Duration(seconds: 6)),
      ]);

      if (!mounted || widget.conversationId != conversationId) return;
      final g = Map<String, dynamic>.from(initialReads[0] as Map);
      if (g['type']?.toString() != 'group' || g['id']?.toString() != conversationId) {
        throw Exception('این شناسه مربوط به گروه نیست؛ برای کانال از مدیریت کانال استفاده کنید.');
      }
      final access = initialReads[1] as ConversationAccess;
      final customRow = initialReads[2] as Map?;
      final custom = customRow == null
          ? <String, dynamic>{'conversation_id': conversationId}
          : Map<String, dynamic>.from(customRow);
      if (custom['conversation_id']?.toString() != conversationId) {
        throw StateError('تنظیمات دریافت‌شده متعلق به این گروه نیست.');
      }

      setState(() {
        group = g;
        customSettings = custom;
        members = [];
        sharedItems = [];
        sharedAttachments = {};
        auditEvents = [];
        loadError = null;
        onlineCount = 0;
        memberCount = 0;
        profiles = {};
        owner = (g['created_by']?.toString() == db.auth.currentUser?.id) || access.role == 'owner';
        admin = owner || access.isManager;
        canAddMembers = owner || access.can('add_members');
        canRemoveMembers = owner || access.can('remove_members');
        canEditGroup = admin;
        canMuteMembers = owner || access.can('mute_members');
        canApproveJoin = owner || access.can('approve_join');
        canCreateInvite = owner || access.can('create_invite_link');
        canRevokeInvite = owner || access.can('revoke_invite_link');
        memberRestrictions = {};
        loading = false;
      });
      // Render the group header and controls as soon as the group + role are
      // known. Member profiles, audit history and shared media hydrate later.
      _watchGroupSettings();
      unawaited(_loadGroupMembersAndProfiles(conversationId));
      unawaited(_loadSecondaryGroupData());
    } catch (e) {
      debugPrint('Group management load failed for ${widget.conversationId}: $e');
      if (mounted) {
        setState(() { loading = false; loadError = e.toString(); });
        toast('پروفایل گروه بارگذاری نشد؛ اتصال یا دسترسی گروه را بررسی کنید.');
      }
    }
  }

  Future<void> _loadGroupMembersAndProfiles(String conversationId) async {
    try {
      final rows = await db.from('conversation_members')
          .select('user_id,role,joined_at,added_by')
          .eq('conversation_id', conversationId)
          .order('joined_at')
          .timeout(const Duration(seconds: 8));
      var serverMemberCount = 0;
      var serverOnlineCount = 0;
      try {
        final stats = Map<String, dynamic>.from(await db.rpc(
          'get_group_member_stats',
          params: {'p_conversation_id': conversationId},
        ).timeout(const Duration(seconds: 6)));
        serverMemberCount = (stats['member_count'] as num? ?? 0).toInt();
        serverOnlineCount = (stats['online_count'] as num? ?? 0).toInt();
      } catch (statsError) {
        debugPrint('Group member aggregate unavailable for $conversationId: $statsError');
      }
      final ownerId = (group?['created_by'] ?? '').toString();
      final loadedMembers = List<Map<String, dynamic>>.from(rows).map((member) {
        final copy = Map<String, dynamic>.from(member);
        if (copy['user_id']?.toString() == ownerId) copy['role'] = 'owner';
        return copy;
      }).toList();
      final ids = loadedMembers.map((m) => m['user_id'].toString()).toSet().toList();
      List<Map<String, dynamic>> loadedProfiles = [];
      if (ids.isNotEmpty) {
        try {
          loadedProfiles = List<Map<String, dynamic>>.from(await db.from('profiles')
              .select('id,display_name,username,avatar_url,is_verified,is_online,last_seen')
              .inFilter('id', ids).timeout(const Duration(seconds: 6)));
        } catch (profileError) {
          debugPrint('Group member profile enrichment failed (full fields): $profileError');
          try {
            loadedProfiles = List<Map<String, dynamic>>.from(await db.from('profiles')
                .select('id,display_name,username,avatar_url')
                .inFilter('id', ids)
                .timeout(const Duration(seconds: 5)));
          } catch (fallbackError) {
            debugPrint('Group member profile enrichment fallback failed: $fallbackError');
          }
        }
      }
      if (!mounted || widget.conversationId != conversationId ||
          group?['id']?.toString() != conversationId) return;
      final memberIds = loadedMembers.map((m) => m['user_id'].toString()).toSet();
      setState(() {
        members = loadedMembers;
        profiles = {for (final p in loadedProfiles) p['id'].toString(): p};
        memberCount = serverMemberCount > 0 ? serverMemberCount : loadedMembers.length;
        onlineCount = serverOnlineCount > 0 ? serverOnlineCount : loadedProfiles.where((p) =>
            memberIds.contains(p['id'].toString()) && p['is_online'] == true).length;
      });
    } catch (error) {
      debugPrint('Group profile members query failed for $conversationId: $error');
    }
  }

  Future<void> _loadSecondaryGroupData() async {
    final conversationId = widget.conversationId;
    final results = await Future.wait<dynamic>([
      () async {
        try {
          return await db.from('group_audit_logs')
              .select('id,actor_id,action,target_user_id,details,created_at')
              .eq('conversation_id', conversationId)
              .order('created_at', ascending: false)
              .limit(100);
        } catch (error) {
          debugPrint('Group audit history unavailable: $error');
          return <Map<String, dynamic>>[];
        }
      }(),
      () async {
        try {
          return await db.rpc('list_conversation_member_restrictions',
              params: {'p_conversation_id': conversationId});
        } catch (error) {
          debugPrint('Group restrictions unavailable: $error');
          return <Map<String, dynamic>>[];
        }
      }(),
      () async {
        try {
          return await db.from('messages')
              .select('id,body,message_type,created_at')
              .eq('conversation_id', conversationId)
              .isFilter('deleted_at', null)
              .order('created_at', ascending: false)
              .limit(160);
        } catch (error) {
          debugPrint('Group shared media unavailable: $error');
          return <Map<String, dynamic>>[];
        }
      }(),
    ]);
    if (!mounted || widget.conversationId != conversationId ||
        group?['id']?.toString() != conversationId) return;
    final events = List<Map<String, dynamic>>.from(results[0] as List);
    final restrictions = List<Map<String, dynamic>>.from(results[1] as List);
    final mediaRows = List<Map<String, dynamic>>.from(results[2] as List);
    final ids = mediaRows.map((m) => m['id'].toString()).toList();
    var attachments = <Map<String, dynamic>>[];
    if (ids.isNotEmpty) {
      try {
        attachments = List<Map<String, dynamic>>.from(await db
            .from('message_attachments')
            .select('message_id,storage_path,file_name,mime_type,file_size,duration_ms')
            .inFilter('message_id', ids));
      } catch (error) {
        debugPrint('Group attachment metadata unavailable: $error');
      }
    }
    if (!mounted || widget.conversationId != conversationId ||
        group?['id']?.toString() != conversationId) return;
    setState(() {
      auditEvents = events;
      memberRestrictions = {for (final r in restrictions) r['user_id'].toString(): r};
      sharedItems = mediaRows;
      sharedAttachments = {for (final a in attachments) a['message_id'].toString(): a};
    });
  }

  @override
  void didUpdateWidget(covariant GroupProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId) {
      if (_groupSettingsChannel != null) db.removeChannel(_groupSettingsChannel!);
      _groupSettingsChannel = null;
      customSettings = {};
      group = null;
      members = [];
      sharedItems = [];
      sharedAttachments = {};
      auditEvents = [];
      profiles = {};
      memberRestrictions = {};
      onlineCount = 0;
      loading = true;
      loadError = null;
      load();
    }
  }

  Future<void> showMembers() async {
    final search = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(builder: (sheet, setSheet) {
        final q = search.text.trim().toLowerCase();
        final visible = members.where((m) {
          final id = (m['user_id'] ?? '').toString();
          final profile = profiles[id] ?? {};
          final name = (profile['display_name'] ?? '').toString().toLowerCase();
          final username = (profile['username'] ?? '').toString().toLowerCase();
          return q.isEmpty || name.contains(q) || username.contains(q) || id.toLowerCase().contains(q);
        }).toList();
        return SafeArea(child: SizedBox(
          height: MediaQuery.sizeOf(sheet).height * .8,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('اعضای گروه • ${memberCount} نفر • ${onlineCount} فعال',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                TextField(
                  controller: search,
                  autofocus: true,
                  onChanged: (_) => setSheet(() {}),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'جستجوی نام، آیدی یا نام کاربری',
                    border: OutlineInputBorder(),
                  ),
                ),
              ]),
            ),
            Expanded(child: visible.isEmpty
              ? Center(child: Text(members.isEmpty && memberCount > 0 ? 'فهرست اعضا طبق تنظیمات گروه مخفی است.' : 'عضوی با این مشخصات پیدا نشد.'))
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final m = visible[index];
                    final id = (m['user_id'] ?? '').toString();
                    final profile = profiles[id] ?? {};
                    final avatar = (profile['avatar_url'] ?? '').toString();
                    final isOwner = group?['created_by']?.toString() == id;
                    final role = isOwner ? 'مالک' : (m['role'] == 'admin' ? 'مدیر' : (m['role'] == 'moderator' ? 'ناظر' : 'عضو'));
                    final joined = DateTime.tryParse('${m['joined_at'] ?? ''}')?.toLocal();
                    final joinedText = joined == null ? '' : 'عضویت: ${joined.year}/${joined.month.toString().padLeft(2, '0')}/${joined.day.toString().padLeft(2, '0')}';
                    final online = profile['is_online'] == true;
                    return ListTile(
                      leading: Stack(children: [
                        CircleAvatar(
                          backgroundImage: avatar.isNotEmpty ? NetworkImage(avatar) : null,
                          child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded) : null,
                        ),
                        if (online) Positioned(
                          right: 0, bottom: 0,
                          child: Container(width: 11, height: 11,
                            decoration: BoxDecoration(
                              color: Colors.green,
                              shape: BoxShape.circle,
                              border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2),
                            ),
                          ),
                        ),
                      ]),
                      title: Text(nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('$role${(profile['username'] ?? '').toString().trim().isEmpty ? '' : ' • @${profile['username']}'}${joinedText.isEmpty ? '' : ' • $joinedText'}'),
                      trailing: profile['is_verified'] == true
                        ? Icon(Icons.verified_rounded, color: Theme.of(context).colorScheme.primary, size: 20)
                        : null,
                    );
                  },
                )),
          ]),
        ));
      }),
    );
    search.dispose();
  }

  Future<void> updateGroupDisplaySettings({bool? protectContent, bool? hideMembers}) async {
    if (!admin || busy || group == null) return;
    final current = group!;
    final nextProtect = protectContent ?? current['group_protect_content'] == true;
    if (protectContent == true && current['is_public'] == true) {
      toast('محافظت از محتوا فقط برای گروه خصوصی فعال می‌شود.');
      return;
    }
    final nextHide = hideMembers ?? current['group_hide_members'] == true;
    setState(() => busy = true);
    try {
      await db.rpc('update_group_display_settings', params: {
        'p_conversation_id': widget.conversationId,
        'p_protect_content': nextProtect,
        'p_hide_members': nextHide,
      });
      final saved = Map<String, dynamic>.from(await db
          .from('conversations')
          .select('group_protect_content,group_hide_members')
          .eq('id', widget.conversationId)
          .single());
      if (saved['group_protect_content'] != nextProtect ||
          saved['group_hide_members'] != nextHide) {
        throw StateError('تنظیمات جدید از سرور تأیید نشد.');
      }
      if (mounted) setState(() => group = {...current, ...saved});
      toast('تنظیمات گروه ذخیره شد.');
    } catch (e) {
      toast('ذخیره تنظیمات گروه ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> deleteGroup() async {
    if (!owner || busy) return;
    final c = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: const Text('حذف کامل گروه'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [const Text('این گزینه خود گروه و محتوای آن را برای همه حذف می‌کند.'), const SizedBox(height: 10), TextField(controller: c, decoration: const InputDecoration(labelText: 'برای تأیید: حذف گروه'))]),
      actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('انصراف')), FilledButton(style: FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error, foregroundColor: Theme.of(d).colorScheme.onError), onPressed: () => Navigator.pop(d, c.text.trim() == 'حذف گروه'), child: const Text('حذف دائمی'))],
    )) ?? false;
    c.dispose();
    if (!ok) return;
    setState(() => busy = true);
    try { await db.rpc('delete_group', params: {'p_conversation_id': widget.conversationId}); if (mounted) Navigator.pop(context, true); }
    catch (e) { toast('حذف گروه ناموفق بود: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> changeGroupAvatar() async {
    if (!canEditGroup || busy) return;
    final source = await showModalBottomSheet<ImageSource>(context: context, builder: (s) => SafeArea(child: Wrap(children: [
      ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('انتخاب از گالری'), onTap: () => Navigator.pop(s, ImageSource.gallery)),
      ListTile(leading: const Icon(Icons.camera_alt_rounded), title: const Text('دوربین'), onTap: () => Navigator.pop(s, ImageSource.camera)),
    ])));
    if (source == null) return;
    final file = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 1200);
    if (file == null) return;
    setState(() => busy = true);
    try {
      final bytes = await file.readAsBytes();
      final path = 'groups/${widget.conversationId}/avatar-${DateTime.now().millisecondsSinceEpoch}.jpg';
      await db.storage.from('avatars').uploadBinary(path, bytes, fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'));
      final url = db.storage.from('avatars').getPublicUrl(path);
      await db.rpc('update_group_settings', params: {
        'p_conversation_id': widget.conversationId,
        'p_title': group?['title'],
        'p_description': group?['description'],
        'p_avatar_url': url,
        'p_is_public': group?['is_public'] ?? false,
        'p_username': group?['username'],
        'p_join_approval': group?['join_approval'] ?? false,
        'p_only_admins_can_post': group?['only_admins_can_post'] ?? false,
        'p_only_admins_can_add': group?['only_admins_can_add'] ?? false,
        'p_auto_delete_seconds': group?['auto_delete_seconds'] ?? 0,
        'p_allow_reactions': group?['allow_reactions'] ?? true,
      });
      final persistedAvatar = await db.from('conversations')
          .select('avatar_url')
          .eq('id', widget.conversationId)
          .single();
      if (persistedAvatar['avatar_url']?.toString() != url) {
        throw StateError('عکس گروه از سرور تأیید نشد.');
      }
      if (mounted) setState(() => group = {...group!, ...persistedAvatar});
      await load();
    } catch (e) { toast('تغییر عکس گروه ناموفق بود: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> removeGroupAvatar() async {
    if (!canEditGroup || busy || group == null) return;
    final oldUrl = (group!['avatar_url'] ?? '').toString().trim();
    if (oldUrl.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('حذف عکس گروه'),
        content: const Text('عکس فعلی گروه حذف شود؟ تصویر پیش‌فرض گروه نمایش داده خواهد شد.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('انصراف')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialog).colorScheme.error),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('حذف عکس'),
          ),
        ],
      ),
    ) ?? false;
    if (!confirmed || !mounted) return;
    setState(() => busy = true);
    try {
      await db.rpc('clear_conversation_avatar', params: {
        'p_conversation_id': widget.conversationId,
      });
      final persistedAvatar = await db.from('conversations')
          .select('avatar_url')
          .eq('id', widget.conversationId)
          .single();
      if (persistedAvatar['avatar_url'] != null) {
        throw StateError('حذف عکس گروه از سرور تأیید نشد.');
      }
      if (mounted) setState(() => group = {...group!, ...persistedAvatar});
      final segments = Uri.tryParse(oldUrl)?.pathSegments ?? const <String>[];
      final bucketIndex = segments.indexOf('avatars');
      if (bucketIndex >= 0 && bucketIndex + 1 < segments.length) {
        final objectPath = segments.skip(bucketIndex + 1).join('/');
        try { await db.storage.from('avatars').remove([objectPath]); } catch (_) {}
      }
      await load();
      toast('عکس گروه حذف شد.');
    } catch (e) {
      toast('حذف عکس گروه ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addMembersFromContacts() async {
    if (!canAddMembers || busy) return;
    final uid = db.auth.currentUser?.id;
    if (uid == null) { toast('ابتدا وارد حساب شوید.'); return; }
    setState(() => busy = true);
    final search = TextEditingController();
    final selected = <String>{};
    var searchRequest = 0;
    try {
      final contactRows = await db.from('contacts').select('contact_id').eq('user_id', uid);
      final contactIds = (contactRows as List)
          .map((row) => row['contact_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty && id != uid)
          .toSet().toList();
      final currentIds = members.map((m) => m['user_id'].toString()).toSet();
      final eligibleIds = contactIds.where((id) => !currentIds.contains(id)).toList();
      final contacts = eligibleIds.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await db.from('profiles')
          .select('id,display_name,username,avatar_url')
          .inFilter('id', eligibleIds));
      contacts.sort((a,b) => (a['display_name'] ?? a['username'] ?? '').toString().toLowerCase()
        .compareTo((b['display_name'] ?? b['username'] ?? '').toString().toLowerCase()));
      final picked = await showModalBottomSheet<List<String>>(
        context: context, isScrollControlled: true, showDragHandle: true,
        builder: (sheet) {
          var visible = List<Map<String,dynamic>>.from(contacts);
          return StatefulBuilder(builder: (sheet, setSheet) => SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.viewInsetsOf(sheet).bottom + 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('افزودن از مخاطبین', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                const Text('مخاطبین نمایش داده می‌شوند؛ با جستجو می‌توانید کاربران ثبت‌نام‌شده را هم پیدا کنید.', textAlign: TextAlign.center),
                const SizedBox(height: 10),
                TextField(controller: search, autofocus: true, onChanged: (q) async {
                  final requestId = ++searchRequest;
                  final term = q.trim();
                  if (term.isEmpty) {
                    setSheet(() => visible = List<Map<String, dynamic>>.from(contacts));
                    return;
                  }
                  try {
                    final raw = await db.rpc('search_profiles', params: {'search_text': term});
                    final currentIds = members.map((m) => m['user_id'].toString()).toSet();
                    final uid = db.auth.currentUser?.id;
                    final matches = List<Map<String, dynamic>>.from(raw as List)
                      .where((p) => p['id'] != null &&
                        p['id'].toString() != uid &&
                        !currentIds.contains(p['id'].toString()))
                      .toList();
                    if (sheet.mounted && requestId == searchRequest) setSheet(() => visible = matches);
                  } catch (_) {
                    final lower = term.toLowerCase();
                    if (sheet.mounted && requestId == searchRequest) setSheet(() => visible = contacts.where((p) =>
                      (p['display_name'] ?? '').toString().toLowerCase().contains(lower) ||
                      (p['username'] ?? '').toString().toLowerCase().contains(lower)).toList());
                  }
                }, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'جستجوی مخاطب یا نام کاربری')),
                if (contacts.isEmpty && search.text.trim().isEmpty) const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('مخاطب جدیدی برای افزودن نیست. با جستجو می‌توانید کاربران را پیدا کنید.', textAlign: TextAlign.center)),
                if (visible.isEmpty && search.text.trim().isNotEmpty) const Padding(
                  padding: EdgeInsets.all(16), child: Text('کاربری با این نام یا آیدی پیدا نشد.')),
                ConstrainedBox(constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView(shrinkWrap: true, children: visible.map((p) {
                    final id = p['id'].toString(); final checked = selected.contains(id);
                    final url = (p['avatar_url'] ?? '').toString();
                    return CheckboxListTile(value: checked,
                      onChanged: (_) => setSheet(() => checked ? selected.remove(id) : selected.add(id)),
                      secondary: CircleAvatar(backgroundImage: url.isNotEmpty ? NetworkImage(url) : null,
                        child: url.isEmpty ? const Icon(Icons.person) : null),
                      title: Text((p['display_name'] ?? p['username'] ?? 'کاربر').toString()),
                      subtitle: (p['username'] ?? '').toString().isEmpty ? null : Text('@${p['username']}'));
                  }).toList())),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: selected.isEmpty ? null : () => Navigator.pop(sheet, selected.toList()),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(selected.isEmpty ? 'انتخاب مخاطب' : 'افزودن ${selected.length} نفر'))),
              ]),
            )));
        });
      if (picked == null || picked.isEmpty) return;
      final rawCount = await db.rpc('add_group_members', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_ids': picked,
      });
      final count = rawCount is num ? rawCount.toInt() : 0;
      // load() deliberately hydrates the member list asynchronously after the
      // profile header is ready. Use the server's atomic RPC result here rather
      // than counting the stale in-memory list immediately after load().
      await load();
      toast(count > 0
          ? '$count عضو به گروه اضافه شد.'
          : 'کاربرها از قبل عضو بودند یا سرور عضویت تازه‌ای ثبت نکرد.');
    } catch (e) {
      toast('افزودن عضو ناموفق بود: $e');
    } finally {
      search.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openManagement() async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => GroupManagementPage(conversationId: widget.conversationId, title: widget.title)));
    if (changed == true) await load();
  }

  @override void initState() { super.initState(); load(); }

  List<Map<String, dynamic>> get _media => sharedItems.where((m) =>
      ['image','video','gif','short_video'].contains('${m['message_type']}')).toList();
  List<Map<String, dynamic>> get _audio => sharedItems.where((m) =>
      ['audio','voice'].contains('${m['message_type']}')).toList();
  List<Map<String, dynamic>> get _linkMessages => sharedItems.where((m) =>
      RegExp(r'https?://|t\.me/|@[A-Za-z0-9_]{5,}').hasMatch('${m['body'] ?? ''}')).toList();

  Future<String?> _attachmentUrl(Map<String, dynamic> item) async {
    final path = (sharedAttachments['${item['id']}']?['storage_path'] ?? '').toString();
    if (path.isEmpty) return null;
    try { return await db.storage.from('chat-media').createSignedUrl(path, 3600); }
    catch (_) { return null; }
  }

  String _itemTitle(Map<String, dynamic> item) {
    final file = (sharedAttachments['${item['id']}']?['file_name'] ?? '').toString().trim();
    final body = (item['body'] ?? '').toString().trim();
    if (file.isNotEmpty) return file;
    if (body.isNotEmpty) return body;
    return item['message_type'] == 'voice' ? 'پیام صوتی'
      : item['message_type'] == 'audio' ? 'موسیقی'
      : item['message_type'] == 'image' ? 'تصویر' : 'ویدیو';
  }

  Widget _emptyTab(String message, IconData icon) => Center(
    child: Padding(padding: const EdgeInsets.all(28), child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 38, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(height: 9), Text(message, textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    )),
  );

  Widget _mediaTab() {
    if (_media.isEmpty) return _emptyTab('عکس‌ها و ویدیوهای ارسال‌شده در گروه اینجا جمع می‌شوند.', Icons.photo_library_outlined);
    return GridView.builder(
      padding: const EdgeInsets.all(10),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: .92),
      itemCount: _media.length,
      itemBuilder: (context, index) {
        final item = _media[index]; final type = '${item['message_type']}';
        return FutureBuilder<String?>(
          future: _attachmentUrl(item),
          builder: (context, snap) {
            final url = snap.data;
            return Card(clipBehavior: Clip.antiAlias, child: InkWell(
              onTap: () async {
                final resolved = url ?? await _attachmentUrl(item);
                if (!mounted) return;
                if (resolved == null) { toast('فایل این رسانه در دسترس نیست.'); return; }
                showDialog<void>(context: context, builder: (d) => AlertDialog(
                  title: Text(_itemTitle(item), maxLines: 2, overflow: TextOverflow.ellipsis),
                  content: SelectableText(resolved),
                  actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('بستن'))],
                ));
              },
              child: Stack(fit: StackFit.expand, children: [
                if (type == 'image' && url != null)
                  Image.network(url, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined)))
                else Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Center(child: Icon(
                    type == 'video' || type == 'short_video' ? Icons.play_circle_outline_rounded
                    : type == 'gif' ? Icons.gif_box_rounded : Icons.image_outlined, size: 38)),
                ),
                Positioned(left: 5, right: 5, bottom: 5, child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                  child: Text(type == 'video' || type == 'short_video' ? 'ویدیو' : type == 'gif' ? 'GIF' : 'عکس',
                    style: const TextStyle(color: Colors.white, fontSize: 10)),
                )),
              ]),
            ));
          },
        );
      },
    );
  }

  String _memberSearchQuery = '';

  @override
  void dispose() {
    if (_groupSettingsChannel != null) db.removeChannel(_groupSettingsChannel!);
    _memberSearchController.dispose();
    super.dispose();
  }


  Widget _membersTab() {
    if (group?['group_hide_members'] == true && !admin) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.visibility_off_rounded, size: 42),
              SizedBox(height: 12),
              Text('فهرست اعضای این گروه توسط مالک پنهان شده است.',
                textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }
    final query = _memberSearchQuery.trim().toLowerCase();
    final visibleMembers = members.where((member) {
      final id = member['user_id'].toString();
      final profile = profiles[id] ?? {};
      final name = nameOf(id).toLowerCase();
      final username = (profile['username'] ?? '').toString().toLowerCase();
      final role = group?['created_by']?.toString() == id ? 'مالک'
          : member['role'] == 'admin' ? 'مدیر'
          : member['role'] == 'moderator' ? 'ناظر' : 'عضو';
      return query.isEmpty || name.contains(query) ||
          username.contains(query) || role.contains(query);
    }).toList();

    return Column(children: [
      if (canAddMembers)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: SizedBox(width: double.infinity, child: OutlinedButton.icon(
            onPressed: busy ? null : addMembersFromContacts,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('افزودن عضو'),
          )),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: TextField(
          controller: _memberSearchController,
          onChanged: (value) => setState(() => _memberSearchQuery = value),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'جستجوی نام، نام کاربری یا نقش',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _memberSearchQuery.isEmpty ? null : IconButton(
              tooltip: 'پاک‌کردن جستجو',
              onPressed: () {
                _memberSearchController.clear();
                setState(() => _memberSearchQuery = '');
              },
              icon: const Icon(Icons.close_rounded),
            ),
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(children: [
          Text('${visibleMembers.length} از ${members.length} عضو',
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const Spacer(),
          if (onlineCount > 0)
            Text('$onlineCount آنلاین',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
        ]),
      ),
      Expanded(child: visibleMembers.isEmpty
        ? _emptyTab(query.isEmpty ? 'هنوز عضوی در گروه ثبت نشده است.' : 'عضوی با این مشخصات پیدا نشد.',
            query.isEmpty ? Icons.people_outline_rounded : Icons.search_off_rounded)
        : ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 6),
          itemCount: visibleMembers.length,
          separatorBuilder: (_, __) => const Divider(height: 1, indent: 68),
          itemBuilder: (context, index) {
            final member = visibleMembers[index];
            final id = member['user_id'].toString();
            final profile = profiles[id] ?? {};
            final avatar = avatarOf(id);
            final role = group?['created_by']?.toString() == id ? 'مالک'
              : member['role'] == 'admin' ? 'مدیر'
              : member['role'] == 'moderator' ? 'ناظر' : 'عضو';
            return ListTile(
              leading: CircleAvatar(
                backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded) : null,
              ),
              title: Text(nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${(profile['username'] ?? '').toString().isEmpty ? '' : '@${profile['username']} • '}$role'),
              trailing: profile['is_verified'] == true
                ? Icon(Icons.verified_rounded, color: Theme.of(context).colorScheme.primary, size: 19)
                : null,
            );
          },
        )),
    ]);
  }

  Widget _buildGroupDescriptionLinks(String value, Color color) {
    final pattern = RegExp(
      r'(?<![@A-Za-z0-9_])(?:https?://|www\.)[^\s<>]+'
      r'|(?<![@A-Za-z0-9_])(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}(?:/[^\s<>]*)?'
      r'|@[A-Za-z0-9_]{2,32}',
      caseSensitive: false,
    );
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(value)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: value.substring(cursor, match.start)));
      }
      final raw = match.group(0) ?? '';
      var target = raw;
      while (target.isNotEmpty && '.,!?،؛)]}>»"\''.contains(target[target.length - 1])) {
        target = target.substring(0, target.length - 1);
      }
      if (target.isEmpty) {
        spans.add(TextSpan(text: raw));
      } else {
        final isHandle = target.startsWith('@');
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () async {
              if (isHandle) {
                final handle = target.substring(1).toLowerCase();
                try {
                  final profile = await db.from('profiles')
                      .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified,created_at,joined_at')
                      .eq('username', handle).maybeSingle();
                  if (profile != null && mounted) {
                    await Navigator.push(context, MaterialPageRoute(
                      builder: (_) => PublicUserProfilePage(
                        profile: Map<String, dynamic>.from(profile),
                      ),
                    ));
                  } else if (mounted) {
                    toast('این نام کاربری پیدا نشد.');
                  }
                } catch (error) {
                  if (mounted) toast('بازکردن نمایه ناموفق بود: $error');
                }
                return;
              }
              final normalized = target.startsWith('www.')
                  ? 'https://$target'
                  : (target.startsWith('http') ? target : 'https://$target');
              final uri = Uri.tryParse(normalized);
              if (uri == null || !uri.hasAuthority) return;
              try {
                final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (!opened && mounted) toast('بازکردن پیوند ناموفق بود.');
              } catch (error) {
                if (mounted) toast('بازکردن پیوند ناموفق بود: $error');
              }
            },
            child: Text(
              target,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                decoration: TextDecoration.underline,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ));
        if (raw.length > target.length) {
          spans.add(TextSpan(text: raw.substring(target.length)));
        }
      }
      cursor = match.end;
    }
    if (cursor < value.length) spans.add(TextSpan(text: value.substring(cursor)));
    return Text.rich(
      TextSpan(children: spans),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 14, height: 1.5, color: color),
    );
  }

  Widget _linksTab() {
    final entries = <({String value, Map<String, dynamic> message})>[];
    final pattern = RegExp(r'https?://[^\s]+|t\.me/[^\s]+|@[A-Za-z0-9_]{5,}');
    for (final message in _linkMessages) {
      for (final match in pattern.allMatches('${message['body'] ?? ''}')) {
        final value = (match.group(0) ?? '').replaceAll(RegExp(r'[),.!؟]+$'), '');
        if (value.isNotEmpty) entries.add((value: value, message: message));
      }
    }
    if (entries.isEmpty) return _emptyTab('هر لینکی که در پیام‌های گروه فرستاده شود، خودکار در این قسمت جمع می‌شود.', Icons.link_outlined);
    return ListView.separated(
      padding: const EdgeInsets.all(10), itemCount: entries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final date = DateTime.tryParse('${entry.message['created_at'] ?? ''}')?.toLocal();
        return Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.link_rounded)),
          title: SelectableText(entry.value, style: TextStyle(
            color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
          subtitle: Text(date == null ? 'پیوند ارسال‌شده در گروه'
            : '${date.year}/${date.month.toString().padLeft(2,'0')}/${date.day.toString().padLeft(2,'0')}'),
        ));
      },
    );
  }

  Widget _audioTab() {
    if (_audio.isEmpty) return _emptyTab('پیام‌های صوتی و موسیقی‌ها به ترتیب تازه‌ترین ارسال اینجا نمایش داده می‌شوند.', Icons.graphic_eq_rounded);
    return ListView.separated(
      padding: const EdgeInsets.all(10), itemCount: _audio.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final item = _audio[index]; final a = sharedAttachments['${item['id']}'];
        final duration = (a?['duration_ms'] as num?)?.toInt();
        final storagePath = (a?['storage_path'] ?? '').toString();
        final mimeType = (a?['mime_type'] ?? 'audio/mpeg').toString();
        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(child: Icon(item['message_type'] == 'voice'
                  ? Icons.mic_rounded : Icons.music_note_rounded)),
                const SizedBox(width: 10),
                Expanded(child: Text(_itemTitle(item), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800))),
                if (item['message_type'] == 'voice')
                  const Text('ویس', style: TextStyle(fontSize: 11)),
              ]),
              if (storagePath.isNotEmpty) ...[
                const SizedBox(height: 6),
                VoiceMessagePlayer(
                  loadAudio: () => db.storage.from('chat-media').download(storagePath),
                  initialDurationMs: duration ?? 0,
                  mimeType: mimeType,
                ),
              ] else
                const Padding(padding: EdgeInsets.only(top: 8),
                  child: Text('فایل صوتی پیوست ندارد.', style: TextStyle(fontSize: 12))),
            ]),
          ),
        );
      },
    );
  }

  @override Widget build(BuildContext context) {
    if (loading) return Scaffold(appBar: AppBar(title: const Text('پروفایل گروه')), body: const AppSkeletonList(count: 6));
    if (group == null) return Scaffold(
      appBar: AppBar(title: const Text('پروفایل گروه')),
      body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, size: 48), const SizedBox(height: 12),
          const Text('اطلاعات گروه بارگذاری نشد. اتصال اینترنت و دسترسی عضویت را بررسی کنید.', textAlign: TextAlign.center),
          if ((loadError ?? '').isNotEmpty) Text(loadError!, maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
          const SizedBox(height: 16), FilledButton.icon(onPressed: load,
            icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
        ],
      ))),
    );
    final g = group!; final title = (g['title'] ?? widget.title).toString();
    final desc = (g['description'] ?? '').toString().trim(); final image = (g['avatar_url'] ?? '').toString();
    final scheme = Theme.of(context).colorScheme;
    return DefaultTabController(length: 4, child: Scaffold(
      appBar: AppBar(
        title: const Text('پروفایل گروه'),
        actions: [
          if (owner)
            PopupMenuButton<String>(
              tooltip: 'گزینه‌های گروه',
              onSelected: (value) {
                if (value == 'delete') deleteGroup();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'delete', child: ListTile(
                  dense: true, contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_forever_rounded), title: Text('حذف گروه'),
                )),
              ],
            ),
        ],
      ),
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [scheme.primaryContainer.withValues(alpha: .72), scheme.surfaceContainerHighest.withValues(alpha: .72)],
              ),
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: .55)),
            ),
            child: Column(children: [
              GestureDetector(
                onTap: canEditGroup ? changeGroupAvatar : null,
                child: Stack(alignment: Alignment.bottomRight, children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: scheme.primary.withValues(alpha: .55), width: 2)),
                    child: CircleAvatar(
                      radius: 66,
                      backgroundColor: scheme.secondaryContainer,
                      backgroundImage: image.isNotEmpty ? NetworkImage(image) : null,
                      child: image.isEmpty ? Icon(Icons.groups_rounded, size: 58, color: scheme.onSecondaryContainer) : null,
                    ),
                  ),
                  if (canEditGroup) Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle, border: Border.all(color: scheme.surface, width: 3)),
                    child: Icon(Icons.camera_alt_rounded, color: scheme.onPrimary, size: 19),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 25, height: 1.2, fontWeight: FontWeight.w900)),
              if ((g['username'] ?? '').toString().trim().isNotEmpty) ...[
                const SizedBox(height: 5),
                Text('@${g['username']}', style: TextStyle(fontSize: 14, color: scheme.primary, fontWeight: FontWeight.w800)),
              ],
              if (desc.isNotEmpty) ...[
                const SizedBox(height: 9),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: _buildGroupDescriptionLinks(desc, scheme.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
                _groupMediaCount(Icons.people_alt_rounded, 'عضو', memberCount),
                _groupMediaCount(Icons.circle, 'آنلاین', onlineCount),
              ]),
            ]),
          ),
        )),
        SliverPersistentHeader(
          pinned: true,
          delegate: _GroupProfileTabsDelegate(
            TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            tabs: [
              Tab(icon: const Icon(Icons.photo_library_outlined, size: 20), text: 'رسانه (${_media.length})'),
              Tab(icon: const Icon(Icons.people_alt_outlined, size: 20), text: 'اعضا (${memberCount})'),
              Tab(icon: const Icon(Icons.link_rounded, size: 20), text: 'پیوندها (${_linkMessages.length})'),
              Tab(icon: const Icon(Icons.graphic_eq_rounded, size: 20), text: 'صداها (${_audio.length})'),
            ],
            ),
          ),
        ),
        ],
        body: TabBarView(children: [_mediaTab(), _membersTab(), _linksTab(), _audioTab()]),
      ),
      bottomNavigationBar: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
        child: Wrap(alignment: WrapAlignment.spaceEvenly, spacing: 4, runSpacing: 0, children: [
          if (canManageInvite) TextButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) =>
              ConversationInvitePage(conversationId: widget.conversationId, title: title, type: 'group'))).then((_) => load()),
            icon: const Icon(Icons.link_rounded, size: 18), label: const Text('لینک دعوت')),
          if (admin) TextButton.icon(onPressed: openManagement,
            icon: const Icon(Icons.tune_rounded, size: 18), label: const Text('تنظیمات گروه')),
        ]),
      )),
    ));
  }
}

class _GroupProfileTabsDelegate extends SliverPersistentHeaderDelegate {
  final TabBar tabBar;
  const _GroupProfileTabsDelegate(this.tabBar);

  @override
  double get minExtent => 68;

  @override
  double get maxExtent => 68;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: overlapsContent ? 2 : 0,
      child: SizedBox(height: 68, child: tabBar),
    );
  }

  @override
  bool shouldRebuild(covariant _GroupProfileTabsDelegate oldDelegate) =>
      oldDelegate.tabBar != tabBar;
}

class GroupManagementPage extends StatefulWidget {
  final String conversationId;
  final String title;
  const GroupManagementPage({super.key, required this.conversationId, required this.title});
  @override State<GroupManagementPage> createState() => _GroupManagementPageState();
}

class _GroupManagementPageState extends State<GroupManagementPage> {
  final db = Supabase.instance.client;
  Map<String, dynamic>? group;
  List<Map<String, dynamic>> members = [];
  Map<String, Map<String, dynamic>> profiles = {};
  bool loading = true, busy = false, admin = false, owner = false, canEditGroup = false, canChangeGroupRules = false, canRemoveMembers = false, canAddMembers = false, canDeleteMessages = false, canMuteMembers = false, canApproveJoin = false, canCreateInvite = false, canRevokeInvite = false;
  bool get canManageInvite => canCreateInvite || canRevokeInvite;
  Map<String, Map<String, dynamic>> memberRestrictions = {};
  String memberQuery = '';
  int _managementTab = 0;
  String? loadError;
  Map<String, dynamic> customSettings = <String, dynamic>{};
  RealtimeChannel? _groupSettingsChannel;

  void _watchGroupSettings() {
    final id = widget.conversationId;
    if (_groupSettingsChannel != null) db.removeChannel(_groupSettingsChannel!);
    _groupSettingsChannel = db.channel('group-settings-management-$id')
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'conversations',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: id),
        callback: (payload) {
          if (!mounted || widget.conversationId != id || payload.newRecord.isEmpty) return;
          setState(() => group = {...?group, ...payload.newRecord});
        })
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'group_custom_settings',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'conversation_id', value: id),
        callback: (payload) {
          final rowId = payload.newRecord['conversation_id']?.toString();
          if (!mounted || widget.conversationId != id || rowId != id) return;
          setState(() => customSettings = Map<String, dynamic>.from(payload.newRecord));
        })
      ..subscribe();
  }

  Future<void> updateCustomSettings({int? slowMode, String? welcome, String? rules, bool? anonymous, String? tag, String? themeKey}) async {
    if (!canChangeGroupRules || busy) return;
    // Pin every async operation to the group that opened this page. A late
    // response from a previous route must never overwrite the next group's UI.
    final conversationId = widget.conversationId;
    setState(() => busy = true);
    try {
      await db.rpc('update_group_custom_settings', params: {
        'p_conversation_id': conversationId,
        'p_slow_mode_seconds': slowMode,
        'p_welcome_message': welcome,
        'p_rules': rules,
        'p_anonymous_admins_enabled': anonymous,
        'p_group_tag': tag,
        'p_theme_key': themeKey,
      });
      if (!mounted || widget.conversationId != conversationId) return;
      final saved = Map<String, dynamic>.from(await db.from('group_custom_settings')
        .select('conversation_id,visibility,slow_mode_seconds,welcome_message,rules,anonymous_admins_enabled,group_tag,theme_key,updated_at,updated_by')
        .eq('conversation_id', conversationId).single());
      if (!mounted || widget.conversationId != conversationId ||
          saved['conversation_id']?.toString() != conversationId) return;
      setState(() => customSettings = saved);
      toast('تنظیمات گروه ذخیره شد.');
    } catch (e) {
      if (mounted && widget.conversationId == conversationId) {
        toast('ذخیره تنظیمات گروه ناموفق بود: $e');
      }
    } finally {
      if (mounted && widget.conversationId == conversationId) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> editGroupTextSetting({required String title, required String field}) async {
    final controller = TextEditingController(text: (customSettings[field] ?? '').toString());
    final value = await showDialog<String>(context: context, builder: (dialog) => AlertDialog(
      title: Text(title), content: TextField(controller: controller, autofocus: true, maxLines: field == 'rules' ? 8 : 4,
        maxLength: field == 'rules' ? 4000 : 500),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('لغو')),
        FilledButton(onPressed: () => Navigator.pop(dialog, controller.text), child: const Text('ذخیره'))],
    ));
    controller.dispose();
    if (value == null) return;
    if (field == 'rules') await updateCustomSettings(rules: value);
    if (field == 'welcome_message') await updateCustomSettings(welcome: value);
  }


  String nameOf(String id) => (profiles[id]?['display_name'] ?? profiles[id]?['username'] ?? 'کاربر').toString();
  String avatarOf(String id) => (profiles[id]?['avatar_url'] ?? '').toString();
  void toast(String s) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s))); }

  Future<void> updateGroupDisplaySettings({bool? protectContent, bool? hideMembers}) async {
    if (!admin || busy || group == null) return;
    final current = group!;
    final nextProtect = protectContent ?? current['group_protect_content'] == true;
    if (protectContent == true && current['is_public'] == true) {
      toast('محافظت از محتوا فقط برای گروه خصوصی فعال می‌شود.');
      return;
    }
    final nextHide = hideMembers ?? current['group_hide_members'] == true;
    setState(() => busy = true);
    try {
      await db.rpc('update_group_display_settings', params: {
        'p_conversation_id': widget.conversationId,
        'p_protect_content': nextProtect,
        'p_hide_members': nextHide,
      });
      final saved = Map<String, dynamic>.from(await db
          .from('conversations')
          .select('group_protect_content,group_hide_members')
          .eq('id', widget.conversationId)
          .single());
      if (saved['group_protect_content'] != nextProtect ||
          saved['group_hide_members'] != nextHide) {
        throw StateError('تنظیمات جدید از سرور تأیید نشد.');
      }
      if (mounted) setState(() => group = {...current, ...saved});
      toast('تنظیمات گروه ذخیره شد.');
    } catch (e) {
      toast('ذخیره تنظیمات گروه ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void didUpdateWidget(covariant GroupManagementPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId) {
      // Never let one group's settings or members remain visible in another group.
      if (_groupSettingsChannel != null) db.removeChannel(_groupSettingsChannel!);
      _groupSettingsChannel = null;
      customSettings = {};
      group = null;
      members = [];
      profiles = {};
      memberRestrictions = {};
      owner = false;
      admin = false;
      canEditGroup = false;
      canChangeGroupRules = false;
      canRemoveMembers = false;
      canAddMembers = false;
      canDeleteMessages = false;
      canMuteMembers = false;
      canApproveJoin = false;
      canCreateInvite = false;
      canRevokeInvite = false;
      memberQuery = '';
      busy = false;
      loading = true;
      loadError = null;
      load();
    }
  }

  Future<void> load() async {
    final conversationId = widget.conversationId;
    if (mounted) setState(() { loading = true; loadError = null; });
    try {
      final results = await Future.wait<dynamic>([
        db.from('conversations')
            .select('id,type,title,avatar_url,description,created_by,username,is_public,join_approval,only_admins_can_post,group_allow_member_text,group_allow_member_media,group_allow_member_stickers_gifs,only_admins_can_add,allow_reactions,auto_delete_seconds,group_protect_content,group_hide_members')
            .eq('id', conversationId).single(),
        ConversationSecurityService(db).loadAccess(conversationId),
        db.from('group_custom_settings').select('conversation_id,visibility,slow_mode_seconds,welcome_message,rules,anonymous_admins_enabled,group_tag,theme_key,updated_at,updated_by').eq('conversation_id', conversationId).maybeSingle(),
      ]);
      if (!mounted || widget.conversationId != conversationId) return;
      final g = Map<String, dynamic>.from(results[0] as Map);
      if (g['type']?.toString() != 'group' || g['id']?.toString() != conversationId) {
        throw Exception('این شناسه مربوط به گروه نیست؛ مدیریت کانال مسیر جداگانه دارد.');
      }
      final access = results[1] as ConversationAccess;
      final customRow = results[2] as Map?;
      final custom = customRow == null
          ? <String, dynamic>{'conversation_id': conversationId}
          : Map<String, dynamic>.from(customRow);
      if (custom['conversation_id']?.toString() != conversationId) {
        throw StateError('تنظیمات دریافت‌شده متعلق به این گروه نیست.');
      }
      if (!mounted || widget.conversationId != conversationId) return;
      setState(() {
        group = g;
        customSettings = custom;
        members = [];
        profiles = {};
        loadError = null;
        owner = (g['created_by']?.toString() == db.auth.currentUser?.id) || access.role == 'owner';
        // The conversation creator is the authoritative owner fallback when an older access RPC omits the owner role.
        admin = owner || access.role == 'admin';
        canAddMembers = owner || access.can('add_members');
        canRemoveMembers = owner || access.can('remove_members');
        canDeleteMessages = owner || access.can('delete_messages');
        canEditGroup = admin;
        canChangeGroupRules = admin;
        canMuteMembers = owner || access.can('mute_members');
        canApproveJoin = owner || access.can('approve_join');
        canCreateInvite = owner || access.can('create_invite_link');
        canRevokeInvite = owner || access.can('revoke_invite_link');
        memberRestrictions = {};
        loading = false;
      });
      _watchGroupSettings();
      // Member lists and profile hydration are secondary to opening settings.
      // Fetch them after the page is visible and only for authorized managers.
      if (admin) _loadMembersAndProfiles();
    } catch (e) {
      if (mounted) {
        setState(() { loading = false; loadError = e.toString(); });
        toast('مدیریت گروه بارگذاری نشد؛ اتصال یا دسترسی گروه را بررسی کنید.');
      }
    }
  }

  Future<void> _loadMembersAndProfiles() async {
    final conversationId = widget.conversationId;
    try {
      final rows = await db.from('conversation_members')
          .select('user_id,role,joined_at,added_by')
          .eq('conversation_id', conversationId)
          .order('joined_at');
      final ownerId = (group?['created_by'] ?? '').toString();
      final ms = List<Map<String, dynamic>>.from(rows).map((member) {
        final copy = Map<String, dynamic>.from(member);
        if (copy['user_id']?.toString() == ownerId) copy['role'] = 'owner';
        return copy;
      }).toList();
      final ids = ms.map((m) => m['user_id'].toString()).toList();
      List<Map<String, dynamic>> ps = [];
      if (ids.isNotEmpty) {
        try {
          ps = List<Map<String, dynamic>>.from(await db.from('profiles')
              .select('id,display_name,username,avatar_url,is_verified')
              .inFilter('id', ids));
        } catch (_) {
          ps = List<Map<String, dynamic>>.from(await db.from('profiles')
              .select('id,display_name,username,avatar_url')
              .inFilter('id', ids));
        }
      }
      if (!mounted || widget.conversationId != conversationId ||
          group?['id']?.toString() != conversationId) return;
      setState(() {
        members = ms;
        profiles = {for (final p in ps) p['id'].toString(): p};
      });
      _loadMemberRestrictions();
    } catch (error) {
      debugPrint('Group member list unavailable: $error');
    }
  }

  Future<void> _loadMemberRestrictions() async {
    try {
      final rows = await db.rpc('list_conversation_member_restrictions', params: {
        'p_conversation_id': widget.conversationId,
      });
      if (!mounted || group?['id']?.toString() != widget.conversationId) return;
      final restrictions = List<Map<String, dynamic>>.from(rows as List);
      setState(() {
        memberRestrictions = {
          for (final restriction in restrictions)
            restriction['user_id'].toString(): restriction,
        };
      });
    } catch (error) {
      // The core group controls remain usable if this optional list is offline.
      debugPrint('Group member restrictions unavailable: $error');
    }
  }

  Future<void> addMembers() async {
    if (!canAddMembers || busy) return;
    if (members.length >= 500) { toast('ظرفیت گروه تکمیل است؛ حداکثر ۵۰۰ عضو.'); return; }
    final search = TextEditingController();
    final selected = <String>{};
    var requestId = 0;
    try {
      final added = await showModalBottomSheet<List<String>>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheet) {
          List<Map<String, dynamic>> results = [];
          bool searching = false;
          String? error;
          return StatefulBuilder(builder: (sheet, setSheet) {
            Future<void> searchUsers(String value) async {
              final term = value.trim();
              final request = ++requestId;
              if (term.length < 2) {
                setSheet(() { results = []; searching = false; error = null; });
                return;
              }
              setSheet(() { searching = true; error = null; });
              try {
                final found = await ConversationSecurityService(db)
                    .searchAddableUsers(widget.conversationId, term);
                if (!sheet.mounted || request != requestId) return;
                setSheet(() { results = found; searching = false; });
              } catch (e) {
                if (!sheet.mounted || request != requestId) return;
                setSheet(() { results = []; searching = false; error = 'جستجو ناموفق بود: $e'; });
              }
            }

            return SafeArea(child: Padding(
              padding: EdgeInsets.only(left: 16, right: 16, bottom: MediaQuery.viewInsetsOf(sheet).bottom + 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('افزودن عضو به گروه', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text('جستجو با نام، نام کاربری یا شماره تلفن؛ نتایج فقط از سرور و با بررسی مجوز افزودن عضو دریافت می‌شوند.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Theme.of(sheet).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                TextField(
                  controller: search,
                  autofocus: true,
                  onChanged: searchUsers,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'نام، @نام‌کاربری یا شماره تلفن',
                  ),
                ),
                const SizedBox(height: 8),
                if (searching) const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator()),
                if (error != null) Padding(padding: const EdgeInsets.all(10), child: Text(error!, textAlign: TextAlign.center)),
                if (!searching && error == null && search.text.trim().length < 2)
                  const Padding(padding: EdgeInsets.all(16), child: Text('برای جستجو حداقل دو نویسه وارد کنید.')),
                if (!searching && error == null && search.text.trim().length >= 2 && results.isEmpty)
                  const Padding(padding: EdgeInsets.all(16), child: Text('کاربر واجد شرایطی پیدا نشد.')),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView(shrinkWrap: true, children: results.map((user) {
                    final id = user['id'].toString();
                    final checked = selected.contains(id);
                    final avatar = (user['avatar_url'] ?? '').toString();
                    final username = (user['username'] ?? '').toString();
                    return CheckboxListTile(
                      value: checked,
                      onChanged: (_) => setSheet(() => checked ? selected.remove(id) : selected.add(id)),
                      secondary: CircleAvatar(
                        backgroundImage: avatar.isNotEmpty ? NetworkImage(avatar) : null,
                        child: avatar.isEmpty ? const Icon(Icons.person) : null,
                      ),
                      title: Text(((user['display_name'] ?? '').toString().trim().isNotEmpty ? user['display_name'].toString() : (username.isEmpty ? 'کاربر' : username))),
                      subtitle: username.isEmpty ? null : Text('@$username'),
                    );
                  }).toList()),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: selected.isEmpty ? null : () => Navigator.pop(sheet, selected.toList()),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(selected.isEmpty ? 'انتخاب کاربر' : 'افزودن ${selected.length} نفر'),
                ),
              ]),
            ));
          });
        },
      );
      if (added == null || added.isEmpty) return;
      setState(() => busy = true);
      final rawCount = await db.rpc('add_group_members', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_ids': added,
      });
      final count = (rawCount as num).toInt();
      await load();
      toast(count == 0 ? 'کاربرها از قبل عضو بودند.' : '${count} عضو به گروه اضافه شد.');
    } catch (e) {
      toast('افزودن عضو ناموفق بود: $e');
    } finally {
      search.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> setMemberMute(String id, bool muted) async {
    if (!canMuteMembers || busy) return;
    try {
      await db.rpc('set_conversation_member_mute', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': id,
        'p_muted': muted,
        'p_expires_at': muted ? DateTime.now().add(const Duration(hours: 1)).toUtc().toIso8601String() : null,
      });
      await load();
      toast(muted ? 'عضو برای یک ساعت بی‌صدا شد.' : 'محدودیت ارسال عضو برداشته شد.');
    } catch (e) {
      toast('تغییر وضعیت بی‌صدایی ناموفق بود: $e');
    }
  }

  Future<void> removeMember(String id) async {
    if (!canRemoveMembers || busy || id == group?['created_by']?.toString()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('حذف عضو از گروه'),
        content: Text('آیا ${nameOf(id)} را از این گروه حذف کنید؟ این کار به‌تنهایی او را برای همیشه محروم نمی‌کند.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('انصراف')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialog).colorScheme.error, foregroundColor: Theme.of(dialog).colorScheme.onError),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('حذف عضو'),
          ),
        ],
      ),
    ) ?? false;
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      final removed = await db.rpc('remove_group_member', params: {'p_conversation_id': widget.conversationId, 'p_user_id': id});
      if (removed != true) {
        toast('این کاربر دیگر عضو گروه نیست یا حذف نشد.');
        await load();
        return;
      }
      await load();
      toast('عضو از گروه حذف شد.');
    } catch (e) {
      toast('حذف عضو ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> banMember(String id) async {
    if (!canRemoveMembers || busy || id == group?['created_by']?.toString()) return;
    final c = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: Text('محروم کردن ${nameOf(id)}'), content: TextField(controller: c, maxLines: 3, decoration: const InputDecoration(labelText: 'دلیل (اختیاری)')), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لغو')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('محروم و حذف شود'))])) ?? false;
    final reason = c.text.trim(); c.dispose();
    if (!ok) return;
    setState(() => busy = true);
    try { await db.rpc('ban_group_member', params: {'p_conversation_id': widget.conversationId, 'p_user_id': id, 'p_reason': reason.isEmpty ? null : reason}); toast('عضو محروم و از گروه حذف شد.'); await load(); }
    catch (e) { toast('محروم کردن ناموفق بود: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  /// Owner-only bulk admin picker. Existing moderators are preserved unless
  /// they are explicitly promoted; only deselected admins are demoted.
  Future<void> manageAdmins() async {
    if (!owner || busy || group == null) return;
    final ownerId = group?['created_by']?.toString();
    final candidates = members.where((m) => m['user_id']?.toString() != ownerId).toList();
    final selected = <String>{
      for (final m in candidates)
        if (m['role']?.toString() == 'admin') m['user_id'].toString(),
    };
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheet).height * .78,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('انتخاب مدیران گروه', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text('افراد موردنظر را تیک بزنید. مالک گروه قابل تغییر نیست. مدیران انتخاب‌نشده به عضو عادی برمی‌گردند.',
                        style: TextStyle(color: Theme.of(sheet).colorScheme.onSurfaceVariant, fontSize: 12)),
                      const SizedBox(height: 8),
                      Text('مدیر انتخاب‌شده: ${selected.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: candidates.isEmpty
                    ? const Center(child: Text('هنوز عضوی برای تعیین مدیریت وجود ندارد.'))
                    : ListView.builder(
                        itemCount: candidates.length,
                        itemBuilder: (context, index) {
                          final member = candidates[index];
                          final id = member['user_id'].toString();
                          final profile = profiles[id] ?? {};
                          final avatar = (profile['avatar_url'] ?? '').toString();
                          final role = (member['role'] ?? 'member').toString();
                          return CheckboxListTile(
                            value: selected.contains(id),
                            onChanged: (value) => setSheet(() {
                              if (value == true) {
                                selected.add(id);
                              } else {
                                selected.remove(id);
                              }
                            }),
                            secondary: CircleAvatar(
                              backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                              child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded) : null,
                            ),
                            title: Text(nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(role == 'admin' ? 'مدیر فعلی' : role == 'moderator' ? 'ناظر' : 'عضو'),
                            controlAffinity: ListTileControlAffinity.trailing,
                          );
                        },
                      ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pop(sheet, Set<String>.from(selected)),
                      icon: const Icon(Icons.check_rounded),
                      label: Text('ثبت مدیران (${selected.length})'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    final currentAdmins = <String>{
      for (final m in candidates)
        if (m['role']?.toString() == 'admin') m['user_id'].toString(),
    };
    final promote = result.difference(currentAdmins);
    final demote = currentAdmins.difference(result);
    if (promote.isEmpty && demote.isEmpty) {
      toast('تغییری در مدیران ایجاد نشد.');
      return;
    }
    setState(() => busy = true);
    var succeeded = 0;
    final failures = <String>[];
    try {
      for (final id in promote) {
        try {
          await db.rpc('set_group_member_role', params: {
            'p_conversation_id': widget.conversationId,
            'p_user_id': id,
            'p_role': 'admin',
          });
          succeeded++;
        } catch (e) {
          failures.add(nameOf(id));
          debugPrint('Promote group admin failed for $id: $e');
        }
      }
      for (final id in demote) {
        try {
          await db.rpc('set_group_member_role', params: {
            'p_conversation_id': widget.conversationId,
            'p_user_id': id,
            'p_role': 'member',
          });
          succeeded++;
        } catch (e) {
          failures.add(nameOf(id));
          debugPrint('Demote group admin failed for $id: $e');
        }
      }
      await load();
      if (failures.isEmpty) {
        toast('$succeeded تغییر نقش با موفقیت ثبت شد.');
      } else {
        toast('$succeeded تغییر ثبت شد؛ برای ${failures.length} نفر خطا رخ داد. دوباره بررسی کنید.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> showMemberActions(String id, String role, bool isMuted, bool isOwner) async {
    final member = members.firstWhere(
      (m) => m['user_id']?.toString() == id,
      orElse: () => <String, dynamic>{},
    );
    final canChangeRole = owner && !isOwner;
    final canRemoveThisMember = !isOwner && canRemoveMembers;
    final canOpenAdminPermissions = owner && role == 'admin' && !isOwner;
    if (!canChangeRole && !canRemoveThisMember &&
        !canMuteMembers && !canOpenAdminPermissions) return;

    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline_rounded)),
            title: Text(nameOf(id), style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(role == 'admin' ? 'مدیر' : role == 'moderator' ? 'ناظر' : 'عضو عادی'),
          ),
          if (canChangeRole && role != 'admin')
            ListTile(leading: const Icon(Icons.admin_panel_settings_rounded),
              title: const Text('مدیر کردن'), onTap: () => Navigator.pop(sheet, 'admin')),
          if (canChangeRole && role != 'member')
            ListTile(leading: const Icon(Icons.person_outline_rounded),
              title: const Text('عضو عادی کردن'), onTap: () => Navigator.pop(sheet, 'member')),
          if (canOpenAdminPermissions)
            ListTile(leading: const Icon(Icons.tune_rounded),
              title: const Text('اختیارات این مدیر'), onTap: () => Navigator.pop(sheet, 'permissions')),
          if (canMuteMembers && !isOwner)
            ListTile(leading: Icon(isMuted ? Icons.volume_up_rounded : Icons.volume_off_rounded),
              title: Text(isMuted ? 'رفع محدودیت ارسال' : 'محدودکردن ارسال'),
              onTap: () => Navigator.pop(sheet, isMuted ? 'unmute' : 'mute')),
          if (canRemoveThisMember) ...[
            ListTile(leading: Icon(Icons.person_remove_alt_1_rounded, color: Theme.of(sheet).colorScheme.error),
              title: Text('حذف از گروه', style: TextStyle(color: Theme.of(sheet).colorScheme.error)),
              onTap: () => Navigator.pop(sheet, 'remove')),
            ListTile(leading: Icon(Icons.block_rounded, color: Theme.of(sheet).colorScheme.error),
              title: Text('محروم‌کردن از گروه', style: TextStyle(color: Theme.of(sheet).colorScheme.error)),
              onTap: () => Navigator.pop(sheet, 'ban')),
          ],
        ],
      )),
    );
    if (!mounted || action == null) return;
    if (action == 'admin' || action == 'member') await setRole(id, action);
    if (action == 'permissions') {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => GroupAdminPermissionsPage(
        conversationId: widget.conversationId,
        adminUserId: id,
        adminName: nameOf(id),
      )));
    }
    if (action == 'mute') await setMemberMute(id, true);
    if (action == 'unmute') await setMemberMute(id, false);
    if (action == 'remove') await removeMember(id);
    if (action == 'ban') await banMember(id);
  }

  Future<void> setRole(String id, String role) async {
    if (!owner || busy || id == group?['created_by']?.toString()) return;
    final label = role == 'admin' ? 'مدیر' : role == 'moderator' ? 'ناظر' : 'عضو';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('تغییر نقش عضو'),
        content: Text('نقش ${nameOf(id)} به «$label» تغییر کند؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text('ثبت نقش $label')),
        ],
      ),
    ) ?? false;
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      await db.rpc('set_group_member_role', params: {'p_conversation_id': widget.conversationId, 'p_user_id': id, 'p_role': role});
      await load();
      toast('نقش $label برای کاربر ثبت شد.');
    } catch (e) {
      toast('تغییر نقش ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> changeGroupAvatar() async {
    if (!canEditGroup || group == null || busy) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(child: Wrap(children: [
        ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('انتخاب از گالری'), onTap: () => Navigator.pop(sheet, ImageSource.gallery)),
        ListTile(leading: const Icon(Icons.camera_alt_rounded), title: const Text('گرفتن عکس با دوربین'), onTap: () => Navigator.pop(sheet, ImageSource.camera)),
      ])),
    );
    if (source == null || !mounted) return;
    final file = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 1200);
    if (file == null || !mounted) return;
    setState(() => busy = true);
    try {
      final bytes = await file.readAsBytes();
      final path = 'groups/${widget.conversationId}/avatar-${DateTime.now().millisecondsSinceEpoch}.jpg';
      await db.storage.from('avatars').uploadBinary(
        path, bytes,
        fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
      );
      final url = db.storage.from('avatars').getPublicUrl(path);
      final g = group!;
      await db.rpc('update_group_settings', params: {
        'p_conversation_id': widget.conversationId,
        'p_title': g['title'],
        'p_description': g['description'],
        'p_avatar_url': url,
        'p_is_public': g['is_public'] ?? false,
        'p_username': g['username'],
        'p_join_approval': g['join_approval'] ?? false,
        'p_only_admins_can_post': g['only_admins_can_post'] ?? false,
        'p_only_admins_can_add': g['only_admins_can_add'] ?? false,
        'p_auto_delete_seconds': g['auto_delete_seconds'] ?? 0,
        'p_allow_reactions': g['allow_reactions'] ?? true,
      });
      await load();
      toast('عکس گروه تغییر کرد.');
    } catch (e) {
      toast('تغییر عکس گروه ناموفق بود. دسترسی ذخیره‌سازی یا مجوز ویرایش گروه را بررسی کنید: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editInfo() async {
    if (!canEditGroup || group == null) return;
    final t = TextEditingController(text: (group!['title'] ?? widget.title).toString());
    final d = TextEditingController(text: (group!['description'] ?? '').toString());
    await showDialog<void>(context: context, builder: (dialog) => AlertDialog(
      title: const Text('ویرایش مشخصات گروه'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: t, decoration: const InputDecoration(labelText: 'نام گروه')),
        if (admin) ...[
          const SizedBox(height: 10),
          TextField(controller: d, maxLines: 3, decoration: const InputDecoration(labelText: 'توضیحات گروه')),
        ],
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('لغو')),
        FilledButton(onPressed: () {
          Navigator.pop(dialog);
          updateSettings(title: t.text.trim(), description: d.text.trim());
        }, child: const Text('ذخیره')),
      ],
    ));
    t.dispose(); d.dispose();
  }

  Future<void> changePublicVisibility(bool value) async {
    if (!value) { await updateSettings(publicGroup: false); return; }
    final current = (group?['username'] ?? '').toString().trim();
    if (current.isNotEmpty) { await updateSettings(publicGroup: true); return; }
    final controller = TextEditingController();
    final username = await showDialog<String>(context: context, builder: (dialog) => AlertDialog(
      title: const Text('نام کاربری گروه عمومی'),
      content: TextField(controller: controller, autofocus: true, autocorrect: false, decoration: const InputDecoration(prefixText: '@', hintText: 'arad_group', helperText: 'نام کوتاه و یکتا انتخاب کنید.')),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('لغو')), FilledButton(onPressed: () => Navigator.pop(dialog, controller.text.trim().replaceFirst('@', '')), child: const Text('عمومی کردن'))],
    ));
    controller.dispose();
    if (username == null || username.trim().isEmpty) return;
    if (!RegExp(r'^[a-zA-Z0-9_]{3,32}$').hasMatch(username)) { toast('نام کاربری باید ۳ تا ۳۲ نویسه و شامل حروف انگلیسی، عدد یا زیرخط باشد.'); return; }
    await updateSettings(publicGroup: true, username: username.toLowerCase());
  }

  String autoDeleteLabel(int seconds) {
    if (seconds <= 0) return 'خاموش';
    if (seconds < 604800) return 'پس از ${seconds ~/ 86400} روز';
    if (seconds < 2592000) return 'پس از ${seconds ~/ 604800} هفته';
    return 'پس از ${seconds ~/ 2592000} ماه';
  }

  Future<void> chooseAutoDelete() async {
    if (!canChangeGroupRules || busy || group == null) return;
    final current = (group!['auto_delete_seconds'] as num?)?.toInt() ?? 0;
    const options = <int>[0, 86400, 604800, 2592000];
    final chosen = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('حذف خودکار پیام‌ها'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('زمان نگهداری پیام‌های گروه را انتخاب کنید. خاموش یعنی پیام‌ها طبق این تنظیم حذف خودکار نمی‌شوند.'),
              const SizedBox(height: 8),
              ...options.map((seconds) => RadioListTile<int>(
                value: seconds,
                groupValue: current,
                title: Text(autoDeleteLabel(seconds)),
                onChanged: (value) => Navigator.pop(dialog, value),
                contentPadding: EdgeInsets.zero,
              )),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('انصراف'))],
      ),
    );
    if (chosen != null && chosen != current) {
      await updateSettings(autoDeleteSeconds: chosen);
    }
  }

  Future<void> updatePostingRules({bool? text, bool? media, bool? stickersGifs}) async {
    if (!canChangeGroupRules || group == null || busy) return;
    final current = group!;
    final allowText = text ?? current['group_allow_member_text'] != false;
    final allowMedia = media ?? current['group_allow_member_media'] != false;
    final allowStickers = stickersGifs ?? current['group_allow_member_stickers_gifs'] != false;
    setState(() => busy = true);
    try {
      await db.rpc('set_group_posting_rules', params: {
        'p_conversation_id': widget.conversationId,
        'p_allow_member_text': allowText,
        'p_allow_member_media': allowMedia,
        'p_allow_member_stickers_gifs': allowStickers,
      });
      final persisted = Map<String, dynamic>.from(await db.from('conversations')
          .select('group_allow_member_text,group_allow_member_media,group_allow_member_stickers_gifs,only_admins_can_post')
          .eq('id', widget.conversationId).single());
      if (persisted['group_allow_member_text'] != allowText ||
          persisted['group_allow_member_media'] != allowMedia ||
          persisted['group_allow_member_stickers_gifs'] != allowStickers) {
        throw StateError('مجوزهای جدید از سرور تأیید نشدند.');
      }
      if (mounted) setState(() => group = {...current, ...persisted});
      toast('قفل‌های ارسال گروه ذخیره شد.');
    } catch (e) {
      toast('تغییر اختیارات ارسال ناموفق بود: $e');
      await load();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> updateSettings({String? title, String? description, String? username, bool? publicGroup, bool? approval, bool? adminsPost, bool? adminsAdd, bool? reactions, int? autoDeleteSeconds}) async {
    final changesRestrictedSettings = username != null || publicGroup != null || approval != null || adminsPost != null || adminsAdd != null || reactions != null || autoDeleteSeconds != null;
    if (!canEditGroup || (changesRestrictedSettings && !canChangeGroupRules) || group == null || busy) return;
    final g = group!;
    setState(() => busy = true);
    try {
      final params = <String, dynamic>{
        'p_conversation_id': widget.conversationId,
        'p_title': title ?? g['title'],
        'p_description': description ?? g['description'],
        'p_avatar_url': g['avatar_url'],
        'p_is_public': publicGroup ?? g['is_public'] ?? false,
        'p_username': username ?? g['username'],
        'p_join_approval': approval ?? g['join_approval'] ?? false,
        'p_only_admins_can_post': adminsPost ?? g['only_admins_can_post'] ?? false,
        'p_only_admins_can_add': adminsAdd ?? g['only_admins_can_add'] ?? false,
        'p_auto_delete_seconds': autoDeleteSeconds ?? g['auto_delete_seconds'] ?? 0,
        'p_allow_reactions': reactions ?? g['allow_reactions'] ?? true,
      };
      await db.rpc('update_group_settings', params: params);
      final persisted = Map<String, dynamic>.from(await db
          .from('conversations')
          .select('title,description,avatar_url,is_public,username,join_approval,only_admins_can_post,only_admins_can_add,auto_delete_seconds,allow_reactions')
          .eq('id', widget.conversationId)
          .single());
      String? normalized(dynamic value) {
        final text = value?.toString().trim() ?? '';
        return text.isEmpty ? null : text;
      }
      final verified = persisted['title'] == params['p_title'] &&
          persisted['description'] == params['p_description'] &&
          persisted['avatar_url'] == params['p_avatar_url'] &&
          persisted['is_public'] == params['p_is_public'] &&
          normalized(persisted['username']) == normalized(params['p_username']) &&
          persisted['join_approval'] == params['p_join_approval'] &&
          persisted['only_admins_can_post'] == params['p_only_admins_can_post'] &&
          persisted['only_admins_can_add'] == params['p_only_admins_can_add'] &&
          (persisted['auto_delete_seconds'] as num?)?.toInt() == (params['p_auto_delete_seconds'] as num?)?.toInt() &&
          persisted['allow_reactions'] == params['p_allow_reactions'];
      if (!verified) throw StateError('تنظیمات تازه گروه از سرور تأیید نشد.');
      if (mounted) setState(() => group = {...g, ...persisted});
      await load();
      toast('تنظیمات گروه ذخیره و از سرور تأیید شد.');
    } catch (e) {
      toast('تنظیمات ذخیره نشد: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> deleteGroup() async {
    if (!owner || busy) return;
    final c = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(title: const Text('حذف کامل گروه'), content: TextField(controller: c, decoration: const InputDecoration(labelText: 'بنویسید: حذف گروه')), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لغو')), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim() == 'حذف گروه'), child: const Text('حذف دائمی'))])) ?? false;
    c.dispose();
    if (!ok) return;
    setState(() => busy = true);
    try { await db.rpc('delete_group', params: {'p_conversation_id': widget.conversationId}); if (mounted) Navigator.pop(context, true); }
    catch (e) { toast('حذف گروه ناموفق بود: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override void initState() { super.initState(); load(); }

  @override void dispose() {
    if (_groupSettingsChannel != null) db.removeChannel(_groupSettingsChannel!);
    super.dispose();
  }

  @override Widget build(BuildContext context) {
    if (loading) return Scaffold(appBar: AppBar(title: const Text('مدیریت گروه')), body: const AppSkeletonList(count: 4));
    if (group == null) return Scaffold(
      appBar: AppBar(title: const Text('مدیریت گروه')),
      body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_rounded, size: 42),
        const SizedBox(height: 10),
        const Text('اطلاعات گروه بارگذاری نشد.', textAlign: TextAlign.center),
        if ((loadError ?? '').isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(loadError!, textAlign: TextAlign.center)),
        FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('تلاش دوباره')),
      ])),
    );
    if (!admin && !canChangeGroupRules) return Scaffold(
      appBar: AppBar(title: const Text('مدیریت گروه')),
      body: const Center(child: Text('برای مدیریت گروه مجوز لازم دارید.')),
    );
    final g = group!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final groupDescription = (g['description'] ?? '').toString().trim();
    final groupUsername = (g['username'] ?? '').toString().trim();
    final managerCount = members.where((m) =>
        m['role'] == 'admin' || m['role'] == 'moderator').length;
    final visibleMembers = members.where((m) {
      if (memberQuery.isEmpty) return true;
      final id = m['user_id'].toString();
      return nameOf(id).toLowerCase().contains(memberQuery) ||
          (profiles[id]?['username'] ?? '').toString().toLowerCase().contains(memberQuery);
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدیریت گروه'),
        actions: [
          if (canEditGroup)
            IconButton(
              tooltip: 'تغییر عکس گروه',
              onPressed: busy ? null : changeGroupAvatar,
              icon: const Icon(Icons.camera_alt_outlined),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 8),
            child: ManagementSectionSelector(
              value: _managementTab,
              labels: const ['اعضا', 'ارسال', 'حریم', 'پیشرفته'],
              onChanged: (value) => setState(() => _managementTab = value),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [
                    scheme.primaryContainer.withValues(alpha: .72),
                    scheme.surface,
                  ],
                ),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: scheme.surface,
                        backgroundImage: (g['avatar_url'] ?? '').toString().isEmpty
                            ? null
                            : NetworkImage(g['avatar_url'].toString()),
                        child: (g['avatar_url'] ?? '').toString().isEmpty
                            ? Icon(Icons.groups_rounded, color: scheme.primary, size: 27)
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (g['title'] ?? widget.title).toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              groupUsername.isNotEmpty
                                  ? '@$groupUsername'
                                  : (g['is_public'] == true ? 'گروه عمومی' : 'گروه خصوصی'),
                              textDirection: groupUsername.isNotEmpty ? TextDirection.ltr : TextDirection.rtl,
                              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'ویرایش مشخصات',
                        onPressed: canEditGroup && !busy ? editInfo : null,
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ],
                  ),
                  if (groupDescription.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      groupDescription,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.people_alt_outlined, size: 16),
                        label: Text('${members.length} عضو'),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.admin_panel_settings_outlined, size: 16),
                        label: Text('${managerCount} مدیر و ناظر'),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          g['is_public'] == true ? Icons.public_rounded : Icons.lock_outline_rounded,
                          size: 16,
                        ),
                        label: Text(g['is_public'] == true ? 'عمومی' : 'خصوصی'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_managementTab == 0) ...[
          if (owner) ...[
            const AppSectionHeading(
              title: 'مدیریت و اعضا',
              subtitle: 'دسترسی‌ها و افراد این گروه',
            ),
            AppPressableTile(
              icon: Icons.admin_panel_settings_rounded,
              title: 'مدیران گروه',
              subtitle: '${members.where((m) => m['role'] == 'admin' || m['role'] == 'moderator').length} مدیر و ناظر',
              onTap: busy ? null : manageAdmins,
            ),
            const SizedBox(height: 8),
          ],
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.people_alt_rounded),
                  title: const Text('اعضای گروه'),
                  subtitle: Text('${members.length} عضو'),
                  trailing: const Icon(Icons.people_alt_outlined),
                ),
                if (canAddMembers)
                  ListTile(
                    leading: const Icon(Icons.person_add_alt_1_rounded),
                    title: const Text('افزودن عضو'),
                    onTap: busy ? null : addMembers,
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                  child: TextField(
                    onChanged: (v) => setState(() => memberQuery = v.trim().toLowerCase()),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'جستجوی عضو',
                      isDense: true,
                    ),
                  ),
                ),
                ...visibleMembers.take(30).map((m) {
                  final id = m['user_id'].toString();
                  final isOwner = g['created_by']?.toString() == id;
                  final role = (m['role'] ?? 'member').toString();
                  final isMuted = memberRestrictions[id]?['muted'] == true;
                  final avatar = avatarOf(id);
                  final canRemoveThisMember = !isOwner && canRemoveMembers;
                  return ListTile(
                    dense: true,
                    onLongPress: busy ? null : () => showMemberActions(id, role, isMuted, isOwner),
                    leading: CircleAvatar(
                      backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                      child: avatar.isEmpty ? const Icon(Icons.person_outline) : null,
                    ),
                    title: Text(nameOf(id)),
                    subtitle: Text(isOwner ? 'مالک' : role == 'admin' ? 'مدیر' : role == 'moderator' ? 'ناظر' : 'عضو'),
                    trailing: isOwner
                        ? const Icon(Icons.lock_outline_rounded)
                        : PopupMenuButton<String>(
                            enabled: !busy && (owner || canRemoveThisMember || canMuteMembers),
                            onSelected: (v) {
                              if (v == 'admin') setRole(id, 'admin');
                              if (v == 'moderator') setRole(id, 'moderator');
                              if (v == 'member') setRole(id, 'member');
                              if (v == 'permissions') {
                                Navigator.push(context, MaterialPageRoute(builder: (_) => GroupAdminPermissionsPage(
                                  conversationId: widget.conversationId,
                                  adminUserId: id,
                                  adminName: nameOf(id),
                                )));
                              }
                              if (v == 'mute') setMemberMute(id, true);
                              if (v == 'unmute') setMemberMute(id, false);
                              if (v == 'remove') removeMember(id);
                              if (v == 'ban') banMember(id);
                            },
                            itemBuilder: (_) => [
                              if (owner && role != 'admin')
                                const PopupMenuItem(value: 'admin', child: Text('مدیر کردن')),
                              if (owner && role != 'moderator')
                                const PopupMenuItem(value: 'moderator', child: Text('ناظر کردن')),
                              if (owner && role != 'member')
                                const PopupMenuItem(value: 'member', child: Text('عضو عادی')),
                              if (owner && role == 'admin')
                                const PopupMenuItem(value: 'permissions', child: Text('اختیارات این مدیر')),
                              if (canMuteMembers)
                                PopupMenuItem(value: isMuted ? 'unmute' : 'mute', child: Text(isMuted ? 'رفع محدودیت ارسال' : 'محدودکردن ارسال')),
                              if (canRemoveThisMember)
                                const PopupMenuItem(value: 'remove', child: Text('حذف از گروه')),
                              if (canRemoveMembers && !isOwner)
                                const PopupMenuItem(value: 'ban', child: Text('محروم‌کردن')),
                            ],
                          ),
                  );
                }),
                if (visibleMembers.length > 30)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('برای دیدن اعضای بیشتر، جستجو کنید.'),
                  ),
              ],
          ),
          ),

          if (owner) ...[
            const SizedBox(height: 8),
            AppPressableTile(
              icon: Icons.person_off_outlined,
              title: 'اعضای حذف‌شده و درخواست‌ها',
              subtitle: 'بازگردانی اعضا و بررسی درخواست‌های پیوستن',
              accent: scheme.secondary,
              onTap: busy
                  ? null
                  : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GroupAdvancedAdminPage(
                            conversationId: widget.conversationId,
                            title: widget.title,
                          ),
                        ),
                      ),
            ),
          ],
          ],
          if (_managementTab == 1) ...[
          const SizedBox(height: 8),
          AppSectionHeading(
            title: 'دسترسی‌ها و قوانین',
            subtitle: 'کنترل مستقیم ارسال، عضویت و محدودیت‌های گروه',
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  title: const Text('ارسال پیام (send_messages)'),
                  subtitle: const Text('خاموش: فقط مالک و مدیران می‌توانند پیام متنی بفرستند.'),
                  value: g['group_allow_member_text'] != false,
                  onChanged: canChangeGroupRules && !busy ? (v) => updatePostingRules(text: v) : null,
                ),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  title: const Text('ارسال رسانه (send_media) و فایل'),
                  subtitle: const Text('خاموش: فقط مالک و مدیران می‌توانند رسانه بفرستند.'),
                  value: g['group_allow_member_media'] != false,
                  onChanged: canChangeGroupRules && !busy ? (v) => updatePostingRules(media: v) : null,
                ),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  title: const Text('ارسال استیکر (send_stickers) و GIF'),
                  subtitle: const Text('خاموش: فقط مالک و مدیران می‌توانند استیکر بفرستند.'),
                  value: g['group_allow_member_stickers_gifs'] != false,
                  onChanged: canChangeGroupRules && !busy ? (v) => updatePostingRules(stickersGifs: v) : null,
                ),
                if (admin)
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    title: const Text('تأیید درخواست عضویت'),
                    subtitle: const Text('پیوستن افراد جدید پس از تأیید مالک یا مدیر انجام شود.'),
                    value: g['join_approval'] == true,
                    onChanged: canChangeGroupRules && !busy ? (v) => updateSettings(approval: v) : null,
                  ),
                if (admin)
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    title: const Text('افزودن اعضا توسط اعضا'),
                    value: g['only_admins_can_add'] != true,
                    onChanged: canChangeGroupRules && !busy ? (v) => updateSettings(adminsAdd: !v) : null,
                  ),
  
                ListTile(
                  leading: const Icon(Icons.perm_media_outlined),
                  title: const Text('مجوز رسانه، فایل و لینک'),
                  subtitle: const Text('تنظیم جداگانه برای نقش‌های اعضا و مدیران'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: !canChangeGroupRules || busy ? null : () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => ConversationPermissionMatrixPage(
                      conversationId: widget.conversationId,
                      title: widget.title,
                    ),
                  )),
                ),
              ],
            ),
          ),

          ],
          if (_managementTab == 2) ...[
          const SizedBox(height: 8),
          AppSectionHeading(
            title: 'حریم خصوصی و نمایش',
            subtitle: 'کنترل دیده‌شدن اعضا و رفتار محتوای گروه',
          ),
          if (admin && g['is_public'] != true) ...[
            const SizedBox(height: 8),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.pan_tool_alt_rounded, color: Colors.redAccent),
                    title: const Text('محافظت از محتوای گروه خصوصی'),
                    subtitle: const Text('کپی، فوروارد و اشتراک‌گذاری از داخل برنامه غیرفعال می‌شود؛ در اندروید اسکرین‌شات و ضبط صفحه نیز تا حد پشتیبانی دستگاه مسدود می‌شود.'),
                    value: g['group_protect_content'] == true,
                    onChanged: busy ? null : (v) => updateGroupDisplaySettings(protectContent: v),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  SwitchListTile(
                    secondary: const Icon(Icons.visibility_off_rounded),
                    title: const Text('پنهان کردن اعضا'),
                    subtitle: const Text('فهرست اعضا برای کاربران عادی نمایش داده نشود؛ مدیران همچنان دسترسی مدیریتی دارند.'),
                    value: g['group_hide_members'] == true,
                    onChanged: busy ? null : (v) => updateGroupDisplaySettings(hideMembers: v),
                  ),
                ],
              ),
            ),
          ],
          if (admin) ...[
            const SizedBox(height: 8),
            Card(
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                secondary: const Icon(Icons.emoji_emotions_outlined),
                title: const Text('واکنش به پیام‌ها'),
                subtitle: const Text('اجازهٔ واکنش با ایموجی برای اعضای همین گروه'),
                value: g['allow_reactions'] != false,
                onChanged: canChangeGroupRules && !busy
                    ? (v) => updateSettings(reactions: v)
                    : null,
              ),
            ),
  
          ],
          if (admin) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.campaign_rounded, color: Colors.deepPurpleAccent),
                title: const Text('نوع گروه'),
                subtitle: Text(g['is_public'] == true ? 'عمومی' : 'خصوصی'),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: busy ? null : () => changePublicVisibility(g['is_public'] != true),
              ),
            ),
          ],
          if (admin) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: const Text('حذف خودکار پیام‌ها'),
                subtitle: Text(autoDeleteLabel((g['auto_delete_seconds'] as num?)?.toInt() ?? 0)),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: busy ? null : chooseAutoDelete,
              ),
            ),
          ],
          ],
          if (_managementTab == 3) ...[
          const SizedBox(height: 8),
          AppSectionHeading(
            title: 'رفتار و ظاهر گروه',
            subtitle: 'تنظیمات تکمیلی، قوانین و دعوت',
          ),
          if (admin) ...[
            const SizedBox(height: 8),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                ListTile(leading: const Icon(Icons.speed_rounded), title: const Text('Slow Mode'),
                  subtitle: Text('فاصله ارسال: ${(customSettings['slow_mode_seconds'] as num?)?.toInt() ?? 0} ثانیه'),
                  trailing: DropdownButton<int>(value: [0,5,10,15,30,60,120,300].contains((customSettings['slow_mode_seconds'] as num?)?.toInt()) ? (customSettings['slow_mode_seconds'] as num?)?.toInt() ?? 0 : 0,
                    items: const [0,5,10,15,30,60,120,300].map((v)=>DropdownMenuItem(value:v,child:Text(v==0?'خاموش':'$v ثانیه'))).toList(),
                    onChanged: !canChangeGroupRules || busy ? null : (v) { if(v!=null) updateCustomSettings(slowMode:v); }),
                ),
                ListTile(leading: const Icon(Icons.rule_rounded), title: const Text('قوانین گروه'),
                  subtitle: Text((customSettings['rules'] ?? '').toString().isEmpty ? 'قوانینی ثبت نشده' : (customSettings['rules'] as String)),
                  onTap: !canChangeGroupRules || busy ? null : () => editGroupTextSetting(title:'قوانین گروه',field:'rules')),
                ListTile(leading: const Icon(Icons.waving_hand_rounded), title: const Text('پیام خوشامدگویی'),
                  subtitle: Text((customSettings['welcome_message'] ?? '').toString().isEmpty ? 'پیام خوشامدگویی ثبت نشده' : (customSettings['welcome_message'] as String)),
                  onTap: !canChangeGroupRules || busy ? null : () => editGroupTextSetting(title:'پیام خوشامدگویی',field:'welcome_message')),
                SwitchListTile(title: const Text('مدیر ناشناس'), value: customSettings['anonymous_admins_enabled'] == true,
                  onChanged: owner && !busy ? (v)=>updateCustomSettings(anonymous:v) : null),
                ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('تم گروه'),
                  subtitle: Text((customSettings['theme_key'] ?? 'default').toString()),
                  trailing: DropdownButton<String>(value: ['default','blue','green','purple','rose','amber'].contains((customSettings['theme_key'] ?? 'default').toString()) ? (customSettings['theme_key'] ?? 'default').toString() : 'default',
                    items: const [DropdownMenuItem(value:'default',child:Text('پیش‌فرض')),DropdownMenuItem(value:'blue',child:Text('آبی')),DropdownMenuItem(value:'green',child:Text('سبز')),DropdownMenuItem(value:'purple',child:Text('بنفش')),DropdownMenuItem(value:'rose',child:Text('رز')),DropdownMenuItem(value:'amber',child:Text('کهربایی'))],
                    onChanged: !canChangeGroupRules || busy ? null : (v) { if(v!=null) updateCustomSettings(themeKey:v); }),
                ),
                ListTile(leading: const Icon(Icons.label_outline_rounded), title: const Text('برچسب گروه'),
                  subtitle: Text((customSettings['group_tag'] ?? 'بدون برچسب').toString()),
                  onTap: !canChangeGroupRules || busy ? null : () async { final c=TextEditingController(text:(customSettings['group_tag']??'').toString()); final v=await showDialog<String>(context:context,builder:(d)=>AlertDialog(title:const Text('برچسب گروه'),content:TextField(controller:c,maxLength:32),actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('لغو')),FilledButton(onPressed:()=>Navigator.pop(d,c.text),child:const Text('ذخیره'))])); c.dispose(); if(v!=null) updateCustomSettings(tag:v); }),
                ],
              ),
            ),
          ],
          if (canManageInvite) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('لینک دعوت'),
                subtitle: Text(canCreateInvite ? 'ساخت، کپی و اشتراک‌گذاری لینک دعوت' : 'مدیریت لینک‌های دعوت فعال'),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: busy ? null : () => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => ConversationInvitePage(
                    conversationId: widget.conversationId,
                    title: widget.title,
                    type: 'group',
                  ),
                )),
              ),
            ),
          ],
          ],
          if (busy)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    ); }
}
