import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../call_session.dart';
import '../ludo_lobby.dart';
import '../main.dart' show supabase, showMsg, avatar, trUi, friendlyError, ensureDirectConversationForUser, ChatPage, openAvatarPreview, SharedMediaPage, buildGapresanRichLinks, openAradLink;
import '../polish_widgets.dart';
import 'profile_realtime_sync.dart';
import 'profile_shared_media_tabs.dart';

class PublicUserProfilePage extends StatefulWidget {
  final Map<String, dynamic> profile;
  PublicUserProfilePage({super.key, required this.profile});
  @override State<PublicUserProfilePage> createState() => _PublicUserProfilePageState();
}

class _PublicUserProfilePageState extends State<PublicUserProfilePage> {
  Map<String, dynamic> liveProfile = <String, dynamic>{};
  final ProfileRealtimeSync _profileSync = ProfileRealtimeSync(supabase);
  bool busy = false;
  bool isContact = false;
  bool isBlocked = false;
  String localName = '';
  late Future<List<Map<String, dynamic>>> _mutualGroupsFuture;
  Map<String, dynamic> get profile => liveProfile.isEmpty ? widget.profile : liveProfile;
  String get displayName {
    if (localName.trim().isNotEmpty) return localName.trim();
    for (final key in const ['display_name', 'full_name', 'username']) {
      final value = (profile[key] ?? '').toString().trim();
      if (value.isNotEmpty) return value;
    }
    return 'کاربر';
  }
  String get username => '${profile['username'] ?? ''}'.trim();

  Future<void> _openBioLinkUsername(String rawUsername) async {
    final value = rawUsername.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (value.isEmpty) return;
    try {
      // Prefer a conversation match so a channel/group handle always opens
      // that exact conversation instead of an unrelated profile with same text.
      Map<String, dynamic>? conversation = await supabase.from('conversations')
          .select('id,type,title,username').eq('username', value).maybeSingle();
      if (conversation == null &&
          RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}

  @override
  void initState() {
    super.initState();
    liveProfile = Map<String, dynamic>.from(widget.profile);
    final targetId = liveProfile['id']?.toString() ?? '';
    _mutualGroupsFuture = _loadMutualGroups(targetId);
    unawaited(_restoreCachedPublicProfile(targetId));
    unawaited(_loadLatestPublicProfile(targetId));
    _profileSync.bind(
      channelName: 'public-profile-$targetId',
      profileIds: [targetId],
      onUpdate: (row) {
        if (!mounted || row['id']?.toString() != targetId) return;
        final merged = <String, dynamic>{...liveProfile, ...row};
        setState(() => liveProfile = merged);
        unawaited(_cachePublicProfile(targetId, merged));
      },
    );
    _loadLocalContactSettings();
  }

  @override
  void didUpdateWidget(covariant PublicUserProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldId = oldWidget.profile['id']?.toString() ?? '';
    final newId = widget.profile['id']?.toString() ?? '';
    if (oldId == newId) return;
    liveProfile = Map<String, dynamic>.from(widget.profile);
    _mutualGroupsFuture = _loadMutualGroups(newId);
    unawaited(_restoreCachedPublicProfile(newId));
    unawaited(_loadLatestPublicProfile(newId));
    _profileSync.bind(
      channelName: 'public-profile-$newId',
      profileIds: [newId],
      onUpdate: (row) {
        if (!mounted || row['id']?.toString() != newId) return;
        final merged = <String, dynamic>{...liveProfile, ...row};
        setState(() => liveProfile = merged);
        unawaited(_cachePublicProfile(newId, merged));
      },
    );
    _loadLocalContactSettings();
  }

  String _publicProfileCacheKey(String targetId) =>
      'arad_public_profile_v1_$targetId';

  Future<void> _cachePublicProfile(String targetId, Map<String, dynamic> row) async {
    if (targetId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
      await prefs.setString(_publicProfileCacheKey(targetId), jsonEncode(row));
    } catch (error) {
      debugPrint('Public profile cache write failed: $error');
    }
  }

  Future<void> _loadLatestPublicProfile(String targetId) async {
    if (targetId.isEmpty) return;
    try {
      Map<String, dynamic>? row;
      try {
        row = await supabase.from('profiles')
            .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified,created_at,joined_at,profile_status,status_emoji,name_emoji')
            .eq('id', targetId).maybeSingle()
            .timeout(const Duration(seconds: 7));
      } catch (schemaError) {
        debugPrint('Public profile optional fields unavailable; using base fields: $schemaError');
        row = await supabase.from('profiles')
            .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified')
            .eq('id', targetId).maybeSingle()
            .timeout(const Duration(seconds: 7));
      }
      if (!mounted || profile['id']?.toString() != targetId || row == null) return;
      final fresh = Map<String, dynamic>.from(row);
      final merged = <String, dynamic>{...liveProfile, ...fresh};
      setState(() => liveProfile = merged);
      await _cachePublicProfile(targetId, merged);
    } catch (error) {
      debugPrint('Public profile refresh failed; showing cached profile: $error');
    }
  }

  Future<void> _restoreCachedPublicProfile(String targetId) async {
    if (targetId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
      final raw = prefs.getString(_publicProfileCacheKey(targetId));
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map && mounted && profile['id']?.toString() == targetId) {
          final cached = Map<String, dynamic>.from(decoded);
          final merged = <String, dynamic>{...cached, ...liveProfile};
          final changed = ['display_name','full_name','username','bio','avatar_url','is_verified']
              .any((key) => (liveProfile[key] == null || '${liveProfile[key]}'.trim().isEmpty) && cached[key] != null);
          if (changed) setState(() => liveProfile = merged);
        }
      }
      // Keep the latest profile snapshot available for the next offline open.
      await prefs.setString(_publicProfileCacheKey(targetId), jsonEncode(liveProfile));
    } catch (error) {
      debugPrint('Public profile local cache unavailable: $error');
    }
  }

  @override
  void dispose() {
    _profileSync.dispose();
    super.dispose();
  }

  Future<void> _loadLocalContactSettings() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || targetId == uid) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final alias = prefs.getString('contact_alias_${uid}_${targetId}') ?? '';
      if (mounted && alias.isNotEmpty) setState(() => localName = alias);
      final results = await Future.wait<dynamic>([
        supabase.from('contacts').select('id').eq('user_id', uid).eq('contact_id', targetId).maybeSingle().timeout(const Duration(seconds: 4)),
        supabase.from('user_blocks').select('id,blocker_id').or('and(blocker_id.eq.$uid,blocked_id.eq.$targetId),and(blocker_id.eq.$targetId,blocked_id.eq.$uid)').timeout(const Duration(seconds: 4)),
      ]).timeout(const Duration(seconds: 5));
      final row = results[0];
      final blockRows = results[1];
      if (mounted) setState(() {
        localName = alias;
        isContact = row != null;
        isBlocked = (blockRows as List).isNotEmpty;
      });
    } catch (_) {}
  }

  Future<void> _editLocalName() async {
    final controller = TextEditingController(text: localName);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trUi('نام اختصاصی مخاطب')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 48,
          decoration: InputDecoration(hintText: 'فقط برای شما نمایش داده می‌شود'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(trUi('انصراف'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: Text(trUi('ذخیره'))),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'contact_alias_${uid}_${targetId}';
    if (value.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
    if (mounted) setState(() => localName = value);
    if (mounted) showMsg(context, value.isEmpty ? 'نام اختصاصی پاک شد.' : 'نام اختصاصی ذخیره شد.');
  }

  Future<void> _toggleContact() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || uid == targetId) return;
    try {
      if (isContact) {
        await supabase.from('contacts').delete().eq('user_id', uid).eq('contact_id', targetId);
        if (mounted) setState(() => isContact = false);
        if (mounted) showMsg(context, 'مخاطب از فهرست شما حذف شد.');
      } else {
        await supabase.from('contacts').upsert(
          {'user_id': uid, 'contact_id': targetId},
          onConflict: 'user_id,contact_id',
        );
        if (mounted) setState(() => isContact = true);
        if (mounted) showMsg(context, 'به مخاطبین شما اضافه شد.');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'تغییر مخاطب ناموفق بود: ${friendlyError(e.toString())}');
    }
  }

  Future<void> _toggleBlock() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || uid == targetId || busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isBlocked ? 'رفع مسدودی کاربر' : 'مسدود کردن کاربر'),
        content: Text(isBlocked
            ? 'این کاربر دوباره می‌تواند برای شما پیام مستقیم بفرستد.'
            : 'این کاربر نمی‌تواند برای شما پیام مستقیم ارسال کند و شما هم نمی‌توانید به او پیام بدهید.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trUi('انصراف'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isBlocked ? 'رفع مسدودی' : 'مسدود کردن'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      if (isBlocked) {
        await supabase.from('user_blocks').delete()
            .eq('blocker_id', uid).eq('blocked_id', targetId);
        if (mounted) setState(() => isBlocked = false);
        if (mounted) showMsg(context, 'مسدودی کاربر برداشته شد.');
      } else {
        await supabase.from('user_blocks').insert({
          'blocker_id': uid,
          'blocked_id': targetId,
        });
        if (mounted) setState(() {
          isBlocked = true;
        });
        if (mounted) showMsg(context, 'کاربر مسدود شد؛ ارسال پیام مستقیم متوقف شد.');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'تغییر وضعیت مسدودی ناموفق بود: ${friendlyError(e.toString())}');
    }
  }

  Future<void> _openChat() async {
    if (isBlocked) {
      showMsg(context, 'برای گفتگو، ابتدا مسدودی این کاربر را بردارید.');
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      final conversationId = (await ensureDirectConversationForUser(profile))?.trim() ?? '';
      if (conversationId.isEmpty || conversationId == 'null') {
        throw StateError('گفتگوی شخصی از سرور دریافت نشد.');
      }
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) throw StateError('نشست کاربری پایان یافته است؛ دوباره وارد شوید.');
      // Verify that the RPC-created direct conversation is visible to this
      // account before navigating. This catches stale IDs and RLS failures
      // here instead of opening an empty chat screen.
      final rows = await Future.wait<dynamic>([
        supabase.from('conversations').select('id,type,title')
            .eq('id', conversationId).maybeSingle(),
        supabase.from('conversation_members').select('user_id')
            .eq('conversation_id', conversationId).eq('user_id', uid).maybeSingle(),
      ]).timeout(const Duration(seconds: 10));
      final conversation = rows[0] as Map<String, dynamic>?;
      final membership = rows[1];
      if (conversation == null || conversation['type'] != 'direct' || membership == null) {
        throw StateError('گفتگوی شخصی آماده نیست؛ دوباره تلاش کنید.');
      }
      if (!mounted) return;
      await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
        builder: (_) => ChatPage(
          id: conversationId,
          title: (conversation['title'] ?? displayName).toString(),
        ),
      ));
    } catch (e) {
      if (mounted) showMsg(context, 'باز کردن گفتگو ناموفق بود: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _startCall({required bool video}) async {
    if (isBlocked) {
      showMsg(context, 'برای تماس، ابتدا مسدودی این کاربر را بردارید.');
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      final conversationId = await ensureDirectConversationForUser(profile);
      if (conversationId == null) throw Exception('گفتگوی شخصی برای تماس پیدا نشد.');
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => CallSessionPage(
        conversationId: conversationId, title: displayName, video: video,
      )));
    } catch (e) {
      if (mounted) showMsg(context, 'شروع تماس ناموفق بود: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final verified = profile['is_verified'] == true;
    final bio = '${profile['bio'] ?? ''}'.trim();
    final isSelf = supabase.auth.currentUser?.id == profile['id']?.toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('حساب کاربری')),
        actions: [
          if (!isSelf) PopupMenuButton<String>(
            tooltip: 'گزینه‌های مخاطب',
            iconSize: 21,
            padding: const EdgeInsets.all(7),
            constraints: BoxConstraints(minWidth: 38, minHeight: 38),
            icon: Icon(Icons.more_vert_rounded),
            onSelected: (value) async {
              if (value == 'rename') await _editLocalName();
              if (value == 'contact') await _toggleContact();
              if (value == 'block') await _toggleBlock();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'rename', child: ListTile(dense: true, leading: Icon(Icons.edit_rounded), title: Text(trUi('نام‌گذاری مخاطب')))),
              PopupMenuItem(value: 'contact', child: ListTile(dense: true, leading: Icon(isContact ? Icons.person_remove_alt_1_rounded : Icons.person_add_alt_1_rounded), title: Text(isContact ? 'حذف از مخاطبین' : 'افزودن به مخاطبین'))),
              PopupMenuItem(value: 'block', child: ListTile(dense: true, leading: Icon(isBlocked ? Icons.lock_open_rounded : Icons.block_rounded), title: Text(isBlocked ? 'رفع مسدودی' : 'مسدود کردن کاربر'))),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  s.primary.withValues(alpha: .13),
                  s.tertiary.withValues(alpha: .07),
                  s.surface.withValues(alpha: .82),
                ],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: s.primary.withValues(alpha: .14)),
              boxShadow: [BoxShadow(color: s.primary.withValues(alpha: .06), blurRadius: 22, offset: Offset(0, 8))],
            ),
            child: Column(children: [
              GestureDetector(
                onTap: () => openAvatarPreview(context, profile),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [s.primary, s.tertiary, s.primary.withValues(alpha: .45)]),
                    boxShadow: [BoxShadow(color: s.primary.withValues(alpha: .20), blurRadius: 20, spreadRadius: 1)],
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: s.surface),
                    child: SizedBox(
                      width: 104,
                      height: 104,
                      child: Hero(
                        tag: 'profile-avatar-${profile['id'] ?? 'unknown'}',
                        child: avatar(profile, size: 104),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 7,
                runSpacing: 4,
                children: [
                  Text(displayName, textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, height: 1.2, letterSpacing: -.3)),
                  if ('${profile['name_emoji'] ?? ''}'.trim().isNotEmpty)
                    Text('${profile['name_emoji']}', style: const TextStyle(fontSize: 20)),
                ],
              ),
              const SizedBox(height: 3),
              Text('حساب کاربری در گپ‌رسان',
                style: TextStyle(fontSize: 11, color: s.onSurfaceVariant, letterSpacing: .15)),
              if (verified) ...[const SizedBox(height: 5), AnimatedVerifiedBadge(size: 19)],
              if ('${profile['profile_status'] ?? ''}'.trim().isNotEmpty) ...[
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: s.surfaceContainerHighest.withValues(alpha: .62),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if ('${profile['status_emoji'] ?? ''}'.trim().isNotEmpty)
                      Text('${profile['status_emoji']}', style: const TextStyle(fontSize: 15)),
                    const SizedBox(width: 5),
                    Flexible(child: Text('${profile['profile_status']}', maxLines: 2,
                      overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                      style: TextStyle(color: s.onSurfaceVariant, fontSize: 12, height: 1.3))),
                  ]),
                ),
              ],
              if (username.isNotEmpty) Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(5),
                    onTap: () => _openBioLinkUsername(username),
                    child: Text('@$username', textDirection: TextDirection.ltr,
                      style: const TextStyle(color: Color(0xFF168BFF), fontSize: 14,
                        fontWeight: FontWeight.w800, decoration: TextDecoration.underline)),
                  ),
                  const SizedBox(width: 7),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    padding: EdgeInsets.zero,
                    tooltip: 'کپی آیدی کاربر',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: '@$username'));
                      if (context.mounted) showMsg(context, 'آیدی کاربر کپی شد.');
                    },
                    icon: Icon(Icons.copy_rounded, size: 15, color: s.onSurfaceVariant),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
                decoration: BoxDecoration(
                  color: s.surfaceContainerHighest.withValues(alpha: .48),
                  borderRadius: BorderRadius.circular(19),
                  border: Border.all(color: s.outlineVariant.withValues(alpha: .55)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(Icons.auto_awesome_rounded, size: 17, color: s.primary),
                    const SizedBox(width: 7),
                    const Text('درباره من', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                  ]),
                  const SizedBox(height: 9),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.format_quote_rounded, size: 22, color: s.primary.withValues(alpha: .72)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: bio.isEmpty
                        ? Text('این کاربر هنوز توضیحی درباره خودش ننوشته است.',
                            textAlign: TextAlign.start,
                            style: TextStyle(color: s.onSurfaceVariant, fontSize: 12, height: 1.7))
                        : buildGapresanRichLinks(
                            context,
                            bio,
                            textColor: s.onSurface,
                            linkColor: const Color(0xFF168BFF),
                            style: TextStyle(color: s.onSurface, fontSize: 13, height: 1.75),
                            onUsername: _openBioLinkUsername,
                          ),
                    ),
                  ]),
                ]),
              ),
              const SizedBox(height: 8),
              Text(isSelf ? 'پروفایل شما' : (isContact ? 'در فهرست مخاطبین شما' : 'پروفایل کاربر'), style: TextStyle(color: s.onSurfaceVariant, fontSize: 11)),
            ]),
          ),
          if (!isSelf) ...[
            const SizedBox(height: 14),
            if (isBlocked)
              SizedBox(
                width: double.infinity,
                child: _profileAction(context, Icons.block_rounded, 'این کاربر مسدود است', null),
              )
            else Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 48,
                  child: _profileAction(context, Icons.chat_bubble_rounded, 'ارسال پیام', busy ? null : _openChat),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: _profileAction(context, Icons.call_rounded, 'تماس صوتی', busy ? null : () => _startCall(video: false)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: _profileAction(context, Icons.videocam_rounded, 'تماس تصویری', busy ? null : () => _startCall(video: true)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
          if (!isSelf) ...[
            const SizedBox(height: 14),
            // Shared media belongs only on another user's public profile.
            // The signed-in account page stays focused on identity and settings.
            ProfileSharedMediaTabs(client: supabase, userId: profile['id']?.toString() ?? ''),
          ],
          if (!isSelf) ...[
            SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: busy ? null : _toggleBlock,
              icon: Icon(isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
                  color: Theme.of(context).colorScheme.error),
              label: Text(isBlocked ? 'رفع مسدودی کاربر' : 'مسدود کردن کاربر',
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            )),
          ],
          if (!isSelf && !isBlocked) ...[
            SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: busy ? null : () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => const LudoLobbyPage(),
              )),
              icon: Icon(Icons.casino_rounded),
              label: Text('دعوت به بازی منچ'),
            )),
          ],
          if (!isSelf) ...[
          const SizedBox(height: 18),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _mutualGroupsFuture,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) return Card(child: ListTile(leading: Icon(Icons.groups_rounded), title: Text(trUi('گروه‌های مشترک')), subtitle: Text(trUi('در حال بررسی…'))));
              final groups = snap.data ?? [];
              return Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(leading: Icon(Icons.groups_rounded), title: Text(trUi('گروه‌های مشترک'))),
                if (groups.isEmpty) Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16), child: Text(trUi('هیچ گروه مشترکی ندارید.'))),
                ...groups.map((g) => ListTile(
                  leading: CircleAvatar(child: Icon((g['type'] ?? 'group') == 'channel' ? Icons.campaign_rounded : Icons.groups_rounded)),
                  title: Text('${g['title'] ?? 'گروه'}'),
                  subtitle: Text('${g['type'] == 'channel' ? 'کانال' : 'گروه'} مشترک'),
                  trailing: Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage(id: '${g['id']}', title: '${g['title'] ?? 'گروه'}'))),
                )),
              ]));
            },
          ),
          const SizedBox(height: 12),
          ],
        ],
        ),
      ),
    );
  }

  Widget _profileAction(BuildContext context, IconData icon, String label, VoidCallback? onTap) {
    final s = Theme.of(context).colorScheme;
    return Material(
      color: s.surfaceContainerHighest.withValues(alpha: .55),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: s.primary, size: 20),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _loadMutualGroups(String targetId) async {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null || targetId.isEmpty || uid == targetId) return [];
    final cacheKey = 'arad_mutual_groups_v1_${uid}_$targetId';
    final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
    final cached = prefs.getString(cacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final decoded = jsonDecode(cached);
        if (decoded is List) {
          final cachedRows = decoded.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
          // Return cached groups instantly, then refresh on the next profile open.
          return cachedRows;
        }
      } catch (_) {}
    }
    final memberships = await Future.wait<dynamic>([
      supabase.from('conversation_members').select('conversation_id').eq('user_id', uid).timeout(const Duration(seconds: 5)),
      supabase.from('conversation_members').select('conversation_id').eq('user_id', targetId).timeout(const Duration(seconds: 5)),
    ]).timeout(const Duration(seconds: 6));
    final mine = memberships[0] as List;
    final theirs = memberships[1] as List;
    final mineIds = (mine as List).map((e) => '${e['conversation_id']}').toSet();
    final shared = (theirs as List).map((e) => '${e['conversation_id']}').where(mineIds.contains).toSet().toList();
    if (shared.isEmpty) return [];
    final rows = await supabase.from('conversations').select('id,type,title').inFilter('id', shared).inFilter('type', ['group', 'channel']).timeout(const Duration(seconds: 6));
    final result = List<Map<String, dynamic>>.from(rows);
    unawaited(prefs.setString(cacheKey, jsonEncode(result)));
    return result;
  }

  Future<void> _openChatMedia() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final id = await ensureDirectConversationForUser(profile);
      if (id == null) throw Exception('گفتگوی خصوصی پیدا نشد.');
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => SharedMediaPage(conversationId: id)));
    } catch (e) {
      if (mounted) showMsg(context, 'رسانه‌ها باز نشد: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
).hasMatch(value)) {
        conversation = await supabase.from('conversations')
            .select('id,type,title,username').eq('id', value).maybeSingle();
      }
      if (conversation != null && mounted) {
        final id = conversation['id'].toString();
        if (conversation['type'] == 'direct') {
          await openAradLink(context, Uri(
            scheme: 'arad', host: 'conversation', pathSegments: [id],
          ));
        } else {
          await openAradLink(context, Uri(
            scheme: 'arad', host: 'group', pathSegments: [id],
          ));
        }
        return;
      }

      Map<String, dynamic>? user = await supabase.from('profiles')
          .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified,created_at,joined_at')
          .eq('username', value).maybeSingle();
      if (user == null &&
          RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}

  @override
  void initState() {
    super.initState();
    liveProfile = Map<String, dynamic>.from(widget.profile);
    final targetId = liveProfile['id']?.toString() ?? '';
    _mutualGroupsFuture = _loadMutualGroups(targetId);
    unawaited(_restoreCachedPublicProfile(targetId));
    unawaited(_loadLatestPublicProfile(targetId));
    _profileSync.bind(
      channelName: 'public-profile-$targetId',
      profileIds: [targetId],
      onUpdate: (row) {
        if (!mounted || row['id']?.toString() != targetId) return;
        final merged = <String, dynamic>{...liveProfile, ...row};
        setState(() => liveProfile = merged);
        unawaited(_cachePublicProfile(targetId, merged));
      },
    );
    _loadLocalContactSettings();
  }

  @override
  void didUpdateWidget(covariant PublicUserProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldId = oldWidget.profile['id']?.toString() ?? '';
    final newId = widget.profile['id']?.toString() ?? '';
    if (oldId == newId) return;
    liveProfile = Map<String, dynamic>.from(widget.profile);
    _mutualGroupsFuture = _loadMutualGroups(newId);
    unawaited(_restoreCachedPublicProfile(newId));
    unawaited(_loadLatestPublicProfile(newId));
    _profileSync.bind(
      channelName: 'public-profile-$newId',
      profileIds: [newId],
      onUpdate: (row) {
        if (!mounted || row['id']?.toString() != newId) return;
        final merged = <String, dynamic>{...liveProfile, ...row};
        setState(() => liveProfile = merged);
        unawaited(_cachePublicProfile(newId, merged));
      },
    );
    _loadLocalContactSettings();
  }

  String _publicProfileCacheKey(String targetId) =>
      'arad_public_profile_v1_$targetId';

  Future<void> _cachePublicProfile(String targetId, Map<String, dynamic> row) async {
    if (targetId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
      await prefs.setString(_publicProfileCacheKey(targetId), jsonEncode(row));
    } catch (error) {
      debugPrint('Public profile cache write failed: $error');
    }
  }

  Future<void> _loadLatestPublicProfile(String targetId) async {
    if (targetId.isEmpty) return;
    try {
      Map<String, dynamic>? row;
      try {
        row = await supabase.from('profiles')
            .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified,created_at,joined_at,profile_status,status_emoji,name_emoji')
            .eq('id', targetId).maybeSingle()
            .timeout(const Duration(seconds: 7));
      } catch (schemaError) {
        debugPrint('Public profile optional fields unavailable; using base fields: $schemaError');
        row = await supabase.from('profiles')
            .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified')
            .eq('id', targetId).maybeSingle()
            .timeout(const Duration(seconds: 7));
      }
      if (!mounted || profile['id']?.toString() != targetId || row == null) return;
      final fresh = Map<String, dynamic>.from(row);
      final merged = <String, dynamic>{...liveProfile, ...fresh};
      setState(() => liveProfile = merged);
      await _cachePublicProfile(targetId, merged);
    } catch (error) {
      debugPrint('Public profile refresh failed; showing cached profile: $error');
    }
  }

  Future<void> _restoreCachedPublicProfile(String targetId) async {
    if (targetId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
      final raw = prefs.getString(_publicProfileCacheKey(targetId));
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map && mounted && profile['id']?.toString() == targetId) {
          final cached = Map<String, dynamic>.from(decoded);
          final merged = <String, dynamic>{...cached, ...liveProfile};
          final changed = ['display_name','full_name','username','bio','avatar_url','is_verified']
              .any((key) => (liveProfile[key] == null || '${liveProfile[key]}'.trim().isEmpty) && cached[key] != null);
          if (changed) setState(() => liveProfile = merged);
        }
      }
      // Keep the latest profile snapshot available for the next offline open.
      await prefs.setString(_publicProfileCacheKey(targetId), jsonEncode(liveProfile));
    } catch (error) {
      debugPrint('Public profile local cache unavailable: $error');
    }
  }

  @override
  void dispose() {
    _profileSync.dispose();
    super.dispose();
  }

  Future<void> _loadLocalContactSettings() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || targetId == uid) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final alias = prefs.getString('contact_alias_${uid}_${targetId}') ?? '';
      if (mounted && alias.isNotEmpty) setState(() => localName = alias);
      final results = await Future.wait<dynamic>([
        supabase.from('contacts').select('id').eq('user_id', uid).eq('contact_id', targetId).maybeSingle().timeout(const Duration(seconds: 4)),
        supabase.from('user_blocks').select('id,blocker_id').or('and(blocker_id.eq.$uid,blocked_id.eq.$targetId),and(blocker_id.eq.$targetId,blocked_id.eq.$uid)').timeout(const Duration(seconds: 4)),
      ]).timeout(const Duration(seconds: 5));
      final row = results[0];
      final blockRows = results[1];
      if (mounted) setState(() {
        localName = alias;
        isContact = row != null;
        isBlocked = (blockRows as List).isNotEmpty;
      });
    } catch (_) {}
  }

  Future<void> _editLocalName() async {
    final controller = TextEditingController(text: localName);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trUi('نام اختصاصی مخاطب')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 48,
          decoration: InputDecoration(hintText: 'فقط برای شما نمایش داده می‌شود'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(trUi('انصراف'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: Text(trUi('ذخیره'))),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'contact_alias_${uid}_${targetId}';
    if (value.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
    if (mounted) setState(() => localName = value);
    if (mounted) showMsg(context, value.isEmpty ? 'نام اختصاصی پاک شد.' : 'نام اختصاصی ذخیره شد.');
  }

  Future<void> _toggleContact() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || uid == targetId) return;
    try {
      if (isContact) {
        await supabase.from('contacts').delete().eq('user_id', uid).eq('contact_id', targetId);
        if (mounted) setState(() => isContact = false);
        if (mounted) showMsg(context, 'مخاطب از فهرست شما حذف شد.');
      } else {
        await supabase.from('contacts').upsert(
          {'user_id': uid, 'contact_id': targetId},
          onConflict: 'user_id,contact_id',
        );
        if (mounted) setState(() => isContact = true);
        if (mounted) showMsg(context, 'به مخاطبین شما اضافه شد.');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'تغییر مخاطب ناموفق بود: ${friendlyError(e.toString())}');
    }
  }

  Future<void> _toggleBlock() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || uid == targetId || busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isBlocked ? 'رفع مسدودی کاربر' : 'مسدود کردن کاربر'),
        content: Text(isBlocked
            ? 'این کاربر دوباره می‌تواند برای شما پیام مستقیم بفرستد.'
            : 'این کاربر نمی‌تواند برای شما پیام مستقیم ارسال کند و شما هم نمی‌توانید به او پیام بدهید.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trUi('انصراف'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isBlocked ? 'رفع مسدودی' : 'مسدود کردن'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      if (isBlocked) {
        await supabase.from('user_blocks').delete()
            .eq('blocker_id', uid).eq('blocked_id', targetId);
        if (mounted) setState(() => isBlocked = false);
        if (mounted) showMsg(context, 'مسدودی کاربر برداشته شد.');
      } else {
        await supabase.from('user_blocks').insert({
          'blocker_id': uid,
          'blocked_id': targetId,
        });
        if (mounted) setState(() {
          isBlocked = true;
        });
        if (mounted) showMsg(context, 'کاربر مسدود شد؛ ارسال پیام مستقیم متوقف شد.');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'تغییر وضعیت مسدودی ناموفق بود: ${friendlyError(e.toString())}');
    }
  }

  Future<void> _openChat() async {
    if (isBlocked) {
      showMsg(context, 'برای گفتگو، ابتدا مسدودی این کاربر را بردارید.');
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      final conversationId = (await ensureDirectConversationForUser(profile))?.trim() ?? '';
      if (conversationId.isEmpty || conversationId == 'null') {
        throw StateError('گفتگوی شخصی از سرور دریافت نشد.');
      }
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) throw StateError('نشست کاربری پایان یافته است؛ دوباره وارد شوید.');
      // Verify that the RPC-created direct conversation is visible to this
      // account before navigating. This catches stale IDs and RLS failures
      // here instead of opening an empty chat screen.
      final rows = await Future.wait<dynamic>([
        supabase.from('conversations').select('id,type,title')
            .eq('id', conversationId).maybeSingle(),
        supabase.from('conversation_members').select('user_id')
            .eq('conversation_id', conversationId).eq('user_id', uid).maybeSingle(),
      ]).timeout(const Duration(seconds: 10));
      final conversation = rows[0] as Map<String, dynamic>?;
      final membership = rows[1];
      if (conversation == null || conversation['type'] != 'direct' || membership == null) {
        throw StateError('گفتگوی شخصی آماده نیست؛ دوباره تلاش کنید.');
      }
      if (!mounted) return;
      await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
        builder: (_) => ChatPage(
          id: conversationId,
          title: (conversation['title'] ?? displayName).toString(),
        ),
      ));
    } catch (e) {
      if (mounted) showMsg(context, 'باز کردن گفتگو ناموفق بود: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _startCall({required bool video}) async {
    if (isBlocked) {
      showMsg(context, 'برای تماس، ابتدا مسدودی این کاربر را بردارید.');
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      final conversationId = await ensureDirectConversationForUser(profile);
      if (conversationId == null) throw Exception('گفتگوی شخصی برای تماس پیدا نشد.');
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => CallSessionPage(
        conversationId: conversationId, title: displayName, video: video,
      )));
    } catch (e) {
      if (mounted) showMsg(context, 'شروع تماس ناموفق بود: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final verified = profile['is_verified'] == true;
    final bio = '${profile['bio'] ?? ''}'.trim();
    final isSelf = supabase.auth.currentUser?.id == profile['id']?.toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('حساب کاربری')),
        actions: [
          if (!isSelf) PopupMenuButton<String>(
            tooltip: 'گزینه‌های مخاطب',
            iconSize: 21,
            padding: const EdgeInsets.all(7),
            constraints: BoxConstraints(minWidth: 38, minHeight: 38),
            icon: Icon(Icons.more_vert_rounded),
            onSelected: (value) async {
              if (value == 'rename') await _editLocalName();
              if (value == 'contact') await _toggleContact();
              if (value == 'block') await _toggleBlock();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'rename', child: ListTile(dense: true, leading: Icon(Icons.edit_rounded), title: Text(trUi('نام‌گذاری مخاطب')))),
              PopupMenuItem(value: 'contact', child: ListTile(dense: true, leading: Icon(isContact ? Icons.person_remove_alt_1_rounded : Icons.person_add_alt_1_rounded), title: Text(isContact ? 'حذف از مخاطبین' : 'افزودن به مخاطبین'))),
              PopupMenuItem(value: 'block', child: ListTile(dense: true, leading: Icon(isBlocked ? Icons.lock_open_rounded : Icons.block_rounded), title: Text(isBlocked ? 'رفع مسدودی' : 'مسدود کردن کاربر'))),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  s.primary.withValues(alpha: .13),
                  s.tertiary.withValues(alpha: .07),
                  s.surface.withValues(alpha: .82),
                ],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: s.primary.withValues(alpha: .14)),
              boxShadow: [BoxShadow(color: s.primary.withValues(alpha: .06), blurRadius: 22, offset: Offset(0, 8))],
            ),
            child: Column(children: [
              GestureDetector(
                onTap: () => openAvatarPreview(context, profile),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [s.primary, s.tertiary, s.primary.withValues(alpha: .45)]),
                    boxShadow: [BoxShadow(color: s.primary.withValues(alpha: .20), blurRadius: 20, spreadRadius: 1)],
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: s.surface),
                    child: SizedBox(
                      width: 104,
                      height: 104,
                      child: Hero(
                        tag: 'profile-avatar-${profile['id'] ?? 'unknown'}',
                        child: avatar(profile, size: 104),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 7,
                runSpacing: 4,
                children: [
                  Text(displayName, textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, height: 1.2, letterSpacing: -.3)),
                  if ('${profile['name_emoji'] ?? ''}'.trim().isNotEmpty)
                    Text('${profile['name_emoji']}', style: const TextStyle(fontSize: 20)),
                ],
              ),
              const SizedBox(height: 3),
              Text('حساب کاربری در گپ‌رسان',
                style: TextStyle(fontSize: 11, color: s.onSurfaceVariant, letterSpacing: .15)),
              if (verified) ...[const SizedBox(height: 5), AnimatedVerifiedBadge(size: 19)],
              if ('${profile['profile_status'] ?? ''}'.trim().isNotEmpty) ...[
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: s.surfaceContainerHighest.withValues(alpha: .62),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if ('${profile['status_emoji'] ?? ''}'.trim().isNotEmpty)
                      Text('${profile['status_emoji']}', style: const TextStyle(fontSize: 15)),
                    const SizedBox(width: 5),
                    Flexible(child: Text('${profile['profile_status']}', maxLines: 2,
                      overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                      style: TextStyle(color: s.onSurfaceVariant, fontSize: 12, height: 1.3))),
                  ]),
                ),
              ],
              if (username.isNotEmpty) Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SelectableText('@$username', textDirection: TextDirection.ltr,
                    style: TextStyle(color: s.primary, fontSize: 14, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 7),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    padding: EdgeInsets.zero,
                    tooltip: 'کپی آیدی کاربر',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: '@$username'));
                      if (context.mounted) showMsg(context, 'آیدی کاربر کپی شد.');
                    },
                    icon: Icon(Icons.copy_rounded, size: 15, color: s.onSurfaceVariant),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
                decoration: BoxDecoration(
                  color: s.surfaceContainerHighest.withValues(alpha: .48),
                  borderRadius: BorderRadius.circular(19),
                  border: Border.all(color: s.outlineVariant.withValues(alpha: .55)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(Icons.auto_awesome_rounded, size: 17, color: s.primary),
                    const SizedBox(width: 7),
                    const Text('درباره من', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                  ]),
                  const SizedBox(height: 9),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.format_quote_rounded, size: 22, color: s.primary.withValues(alpha: .72)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: bio.isEmpty
                        ? Text('این کاربر هنوز توضیحی درباره خودش ننوشته است.',
                            textAlign: TextAlign.start,
                            style: TextStyle(color: s.onSurfaceVariant, fontSize: 12, height: 1.7))
                        : buildGapresanRichLinks(
                            context,
                            bio,
                            textColor: s.onSurface,
                            linkColor: s.primary,
                            style: TextStyle(color: s.onSurface, fontSize: 13, height: 1.75),
                            onUsername: _openBioLinkUsername,
                          ),
                    ),
                  ]),
                ]),
              ),
              const SizedBox(height: 8),
              Text(isSelf ? 'پروفایل شما' : (isContact ? 'در فهرست مخاطبین شما' : 'پروفایل کاربر'), style: TextStyle(color: s.onSurfaceVariant, fontSize: 11)),
            ]),
          ),
          if (!isSelf) ...[
            const SizedBox(height: 14),
            if (isBlocked)
              SizedBox(
                width: double.infinity,
                child: _profileAction(context, Icons.block_rounded, 'این کاربر مسدود است', null),
              )
            else Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 48,
                  child: _profileAction(context, Icons.chat_bubble_rounded, 'ارسال پیام', busy ? null : _openChat),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: _profileAction(context, Icons.call_rounded, 'تماس صوتی', busy ? null : () => _startCall(video: false)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: _profileAction(context, Icons.videocam_rounded, 'تماس تصویری', busy ? null : () => _startCall(video: true)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
          if (!isSelf) ...[
            const SizedBox(height: 14),
            // Shared media belongs only on another user's public profile.
            // The signed-in account page stays focused on identity and settings.
            ProfileSharedMediaTabs(client: supabase, userId: profile['id']?.toString() ?? ''),
          ],
          if (!isSelf) ...[
            SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: busy ? null : _toggleBlock,
              icon: Icon(isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
                  color: Theme.of(context).colorScheme.error),
              label: Text(isBlocked ? 'رفع مسدودی کاربر' : 'مسدود کردن کاربر',
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            )),
          ],
          if (!isSelf && !isBlocked) ...[
            SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: busy ? null : () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => const LudoLobbyPage(),
              )),
              icon: Icon(Icons.casino_rounded),
              label: Text('دعوت به بازی منچ'),
            )),
          ],
          if (!isSelf) ...[
          const SizedBox(height: 18),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _mutualGroupsFuture,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) return Card(child: ListTile(leading: Icon(Icons.groups_rounded), title: Text(trUi('گروه‌های مشترک')), subtitle: Text(trUi('در حال بررسی…'))));
              final groups = snap.data ?? [];
              return Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(leading: Icon(Icons.groups_rounded), title: Text(trUi('گروه‌های مشترک'))),
                if (groups.isEmpty) Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16), child: Text(trUi('هیچ گروه مشترکی ندارید.'))),
                ...groups.map((g) => ListTile(
                  leading: CircleAvatar(child: Icon((g['type'] ?? 'group') == 'channel' ? Icons.campaign_rounded : Icons.groups_rounded)),
                  title: Text('${g['title'] ?? 'گروه'}'),
                  subtitle: Text('${g['type'] == 'channel' ? 'کانال' : 'گروه'} مشترک'),
                  trailing: Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage(id: '${g['id']}', title: '${g['title'] ?? 'گروه'}'))),
                )),
              ]));
            },
          ),
          const SizedBox(height: 12),
          ],
        ],
        ),
      ),
    );
  }

  Widget _profileAction(BuildContext context, IconData icon, String label, VoidCallback? onTap) {
    final s = Theme.of(context).colorScheme;
    return Material(
      color: s.surfaceContainerHighest.withValues(alpha: .55),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: s.primary, size: 20),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _loadMutualGroups(String targetId) async {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null || targetId.isEmpty || uid == targetId) return [];
    final cacheKey = 'arad_mutual_groups_v1_${uid}_$targetId';
    final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
    final cached = prefs.getString(cacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final decoded = jsonDecode(cached);
        if (decoded is List) {
          final cachedRows = decoded.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
          // Return cached groups instantly, then refresh on the next profile open.
          return cachedRows;
        }
      } catch (_) {}
    }
    final memberships = await Future.wait<dynamic>([
      supabase.from('conversation_members').select('conversation_id').eq('user_id', uid).timeout(const Duration(seconds: 5)),
      supabase.from('conversation_members').select('conversation_id').eq('user_id', targetId).timeout(const Duration(seconds: 5)),
    ]).timeout(const Duration(seconds: 6));
    final mine = memberships[0] as List;
    final theirs = memberships[1] as List;
    final mineIds = (mine as List).map((e) => '${e['conversation_id']}').toSet();
    final shared = (theirs as List).map((e) => '${e['conversation_id']}').where(mineIds.contains).toSet().toList();
    if (shared.isEmpty) return [];
    final rows = await supabase.from('conversations').select('id,type,title').inFilter('id', shared).inFilter('type', ['group', 'channel']).timeout(const Duration(seconds: 6));
    final result = List<Map<String, dynamic>>.from(rows);
    unawaited(prefs.setString(cacheKey, jsonEncode(result)));
    return result;
  }

  Future<void> _openChatMedia() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final id = await ensureDirectConversationForUser(profile);
      if (id == null) throw Exception('گفتگوی خصوصی پیدا نشد.');
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => SharedMediaPage(conversationId: id)));
    } catch (e) {
      if (mounted) showMsg(context, 'رسانه‌ها باز نشد: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
).hasMatch(value)) {
        user = await supabase.from('profiles')
            .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified,created_at,joined_at')
            .eq('id', value).maybeSingle();
      }
      if (user != null && mounted) {
        await Navigator.push(context, MaterialPageRoute(
          builder: (_) => PublicUserProfilePage(profile: Map<String, dynamic>.from(user!)),
        ));
        return;
      }
      if (mounted) showMsg(context, 'این آیدی کاربر، گفتگو، گروه یا کانال پیدا نشد.');
    } catch (error) {
      if (mounted) showMsg(context, 'باز کردن پیوند ناموفق بود: ${friendlyError(error.toString())}');
    }
  }

  @override
  void initState() {
    super.initState();
    liveProfile = Map<String, dynamic>.from(widget.profile);
    final targetId = liveProfile['id']?.toString() ?? '';
    _mutualGroupsFuture = _loadMutualGroups(targetId);
    unawaited(_restoreCachedPublicProfile(targetId));
    unawaited(_loadLatestPublicProfile(targetId));
    _profileSync.bind(
      channelName: 'public-profile-$targetId',
      profileIds: [targetId],
      onUpdate: (row) {
        if (!mounted || row['id']?.toString() != targetId) return;
        final merged = <String, dynamic>{...liveProfile, ...row};
        setState(() => liveProfile = merged);
        unawaited(_cachePublicProfile(targetId, merged));
      },
    );
    _loadLocalContactSettings();
  }

  @override
  void didUpdateWidget(covariant PublicUserProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldId = oldWidget.profile['id']?.toString() ?? '';
    final newId = widget.profile['id']?.toString() ?? '';
    if (oldId == newId) return;
    liveProfile = Map<String, dynamic>.from(widget.profile);
    _mutualGroupsFuture = _loadMutualGroups(newId);
    unawaited(_restoreCachedPublicProfile(newId));
    unawaited(_loadLatestPublicProfile(newId));
    _profileSync.bind(
      channelName: 'public-profile-$newId',
      profileIds: [newId],
      onUpdate: (row) {
        if (!mounted || row['id']?.toString() != newId) return;
        final merged = <String, dynamic>{...liveProfile, ...row};
        setState(() => liveProfile = merged);
        unawaited(_cachePublicProfile(newId, merged));
      },
    );
    _loadLocalContactSettings();
  }

  String _publicProfileCacheKey(String targetId) =>
      'arad_public_profile_v1_$targetId';

  Future<void> _cachePublicProfile(String targetId, Map<String, dynamic> row) async {
    if (targetId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
      await prefs.setString(_publicProfileCacheKey(targetId), jsonEncode(row));
    } catch (error) {
      debugPrint('Public profile cache write failed: $error');
    }
  }

  Future<void> _loadLatestPublicProfile(String targetId) async {
    if (targetId.isEmpty) return;
    try {
      Map<String, dynamic>? row;
      try {
        row = await supabase.from('profiles')
            .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified,created_at,joined_at,profile_status,status_emoji,name_emoji')
            .eq('id', targetId).maybeSingle()
            .timeout(const Duration(seconds: 7));
      } catch (schemaError) {
        debugPrint('Public profile optional fields unavailable; using base fields: $schemaError');
        row = await supabase.from('profiles')
            .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified')
            .eq('id', targetId).maybeSingle()
            .timeout(const Duration(seconds: 7));
      }
      if (!mounted || profile['id']?.toString() != targetId || row == null) return;
      final fresh = Map<String, dynamic>.from(row);
      final merged = <String, dynamic>{...liveProfile, ...fresh};
      setState(() => liveProfile = merged);
      await _cachePublicProfile(targetId, merged);
    } catch (error) {
      debugPrint('Public profile refresh failed; showing cached profile: $error');
    }
  }

  Future<void> _restoreCachedPublicProfile(String targetId) async {
    if (targetId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
      final raw = prefs.getString(_publicProfileCacheKey(targetId));
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map && mounted && profile['id']?.toString() == targetId) {
          final cached = Map<String, dynamic>.from(decoded);
          final merged = <String, dynamic>{...cached, ...liveProfile};
          final changed = ['display_name','full_name','username','bio','avatar_url','is_verified']
              .any((key) => (liveProfile[key] == null || '${liveProfile[key]}'.trim().isEmpty) && cached[key] != null);
          if (changed) setState(() => liveProfile = merged);
        }
      }
      // Keep the latest profile snapshot available for the next offline open.
      await prefs.setString(_publicProfileCacheKey(targetId), jsonEncode(liveProfile));
    } catch (error) {
      debugPrint('Public profile local cache unavailable: $error');
    }
  }

  @override
  void dispose() {
    _profileSync.dispose();
    super.dispose();
  }

  Future<void> _loadLocalContactSettings() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || targetId == uid) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final alias = prefs.getString('contact_alias_${uid}_${targetId}') ?? '';
      if (mounted && alias.isNotEmpty) setState(() => localName = alias);
      final results = await Future.wait<dynamic>([
        supabase.from('contacts').select('id').eq('user_id', uid).eq('contact_id', targetId).maybeSingle().timeout(const Duration(seconds: 4)),
        supabase.from('user_blocks').select('id,blocker_id').or('and(blocker_id.eq.$uid,blocked_id.eq.$targetId),and(blocker_id.eq.$targetId,blocked_id.eq.$uid)').timeout(const Duration(seconds: 4)),
      ]).timeout(const Duration(seconds: 5));
      final row = results[0];
      final blockRows = results[1];
      if (mounted) setState(() {
        localName = alias;
        isContact = row != null;
        isBlocked = (blockRows as List).isNotEmpty;
      });
    } catch (_) {}
  }

  Future<void> _editLocalName() async {
    final controller = TextEditingController(text: localName);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trUi('نام اختصاصی مخاطب')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 48,
          decoration: InputDecoration(hintText: 'فقط برای شما نمایش داده می‌شود'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(trUi('انصراف'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: Text(trUi('ذخیره'))),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'contact_alias_${uid}_${targetId}';
    if (value.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
    if (mounted) setState(() => localName = value);
    if (mounted) showMsg(context, value.isEmpty ? 'نام اختصاصی پاک شد.' : 'نام اختصاصی ذخیره شد.');
  }

  Future<void> _toggleContact() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || uid == targetId) return;
    try {
      if (isContact) {
        await supabase.from('contacts').delete().eq('user_id', uid).eq('contact_id', targetId);
        if (mounted) setState(() => isContact = false);
        if (mounted) showMsg(context, 'مخاطب از فهرست شما حذف شد.');
      } else {
        await supabase.from('contacts').upsert(
          {'user_id': uid, 'contact_id': targetId},
          onConflict: 'user_id,contact_id',
        );
        if (mounted) setState(() => isContact = true);
        if (mounted) showMsg(context, 'به مخاطبین شما اضافه شد.');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'تغییر مخاطب ناموفق بود: ${friendlyError(e.toString())}');
    }
  }

  Future<void> _toggleBlock() async {
    final uid = supabase.auth.currentUser?.id;
    final targetId = profile['id']?.toString();
    if (uid == null || targetId == null || uid == targetId || busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isBlocked ? 'رفع مسدودی کاربر' : 'مسدود کردن کاربر'),
        content: Text(isBlocked
            ? 'این کاربر دوباره می‌تواند برای شما پیام مستقیم بفرستد.'
            : 'این کاربر نمی‌تواند برای شما پیام مستقیم ارسال کند و شما هم نمی‌توانید به او پیام بدهید.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trUi('انصراف'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isBlocked ? 'رفع مسدودی' : 'مسدود کردن'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      if (isBlocked) {
        await supabase.from('user_blocks').delete()
            .eq('blocker_id', uid).eq('blocked_id', targetId);
        if (mounted) setState(() => isBlocked = false);
        if (mounted) showMsg(context, 'مسدودی کاربر برداشته شد.');
      } else {
        await supabase.from('user_blocks').insert({
          'blocker_id': uid,
          'blocked_id': targetId,
        });
        if (mounted) setState(() {
          isBlocked = true;
        });
        if (mounted) showMsg(context, 'کاربر مسدود شد؛ ارسال پیام مستقیم متوقف شد.');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'تغییر وضعیت مسدودی ناموفق بود: ${friendlyError(e.toString())}');
    }
  }

  Future<void> _openChat() async {
    if (isBlocked) {
      showMsg(context, 'برای گفتگو، ابتدا مسدودی این کاربر را بردارید.');
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      final conversationId = (await ensureDirectConversationForUser(profile))?.trim() ?? '';
      if (conversationId.isEmpty || conversationId == 'null') {
        throw StateError('گفتگوی شخصی از سرور دریافت نشد.');
      }
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) throw StateError('نشست کاربری پایان یافته است؛ دوباره وارد شوید.');
      // Verify that the RPC-created direct conversation is visible to this
      // account before navigating. This catches stale IDs and RLS failures
      // here instead of opening an empty chat screen.
      final rows = await Future.wait<dynamic>([
        supabase.from('conversations').select('id,type,title')
            .eq('id', conversationId).maybeSingle(),
        supabase.from('conversation_members').select('user_id')
            .eq('conversation_id', conversationId).eq('user_id', uid).maybeSingle(),
      ]).timeout(const Duration(seconds: 10));
      final conversation = rows[0] as Map<String, dynamic>?;
      final membership = rows[1];
      if (conversation == null || conversation['type'] != 'direct' || membership == null) {
        throw StateError('گفتگوی شخصی آماده نیست؛ دوباره تلاش کنید.');
      }
      if (!mounted) return;
      await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
        builder: (_) => ChatPage(
          id: conversationId,
          title: (conversation['title'] ?? displayName).toString(),
        ),
      ));
    } catch (e) {
      if (mounted) showMsg(context, 'باز کردن گفتگو ناموفق بود: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _startCall({required bool video}) async {
    if (isBlocked) {
      showMsg(context, 'برای تماس، ابتدا مسدودی این کاربر را بردارید.');
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      final conversationId = await ensureDirectConversationForUser(profile);
      if (conversationId == null) throw Exception('گفتگوی شخصی برای تماس پیدا نشد.');
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => CallSessionPage(
        conversationId: conversationId, title: displayName, video: video,
      )));
    } catch (e) {
      if (mounted) showMsg(context, 'شروع تماس ناموفق بود: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final verified = profile['is_verified'] == true;
    final bio = '${profile['bio'] ?? ''}'.trim();
    final isSelf = supabase.auth.currentUser?.id == profile['id']?.toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('حساب کاربری')),
        actions: [
          if (!isSelf) PopupMenuButton<String>(
            tooltip: 'گزینه‌های مخاطب',
            iconSize: 21,
            padding: const EdgeInsets.all(7),
            constraints: BoxConstraints(minWidth: 38, minHeight: 38),
            icon: Icon(Icons.more_vert_rounded),
            onSelected: (value) async {
              if (value == 'rename') await _editLocalName();
              if (value == 'contact') await _toggleContact();
              if (value == 'block') await _toggleBlock();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'rename', child: ListTile(dense: true, leading: Icon(Icons.edit_rounded), title: Text(trUi('نام‌گذاری مخاطب')))),
              PopupMenuItem(value: 'contact', child: ListTile(dense: true, leading: Icon(isContact ? Icons.person_remove_alt_1_rounded : Icons.person_add_alt_1_rounded), title: Text(isContact ? 'حذف از مخاطبین' : 'افزودن به مخاطبین'))),
              PopupMenuItem(value: 'block', child: ListTile(dense: true, leading: Icon(isBlocked ? Icons.lock_open_rounded : Icons.block_rounded), title: Text(isBlocked ? 'رفع مسدودی' : 'مسدود کردن کاربر'))),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  s.primary.withValues(alpha: .13),
                  s.tertiary.withValues(alpha: .07),
                  s.surface.withValues(alpha: .82),
                ],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: s.primary.withValues(alpha: .14)),
              boxShadow: [BoxShadow(color: s.primary.withValues(alpha: .06), blurRadius: 22, offset: Offset(0, 8))],
            ),
            child: Column(children: [
              GestureDetector(
                onTap: () => openAvatarPreview(context, profile),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [s.primary, s.tertiary, s.primary.withValues(alpha: .45)]),
                    boxShadow: [BoxShadow(color: s.primary.withValues(alpha: .20), blurRadius: 20, spreadRadius: 1)],
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: s.surface),
                    child: SizedBox(
                      width: 104,
                      height: 104,
                      child: Hero(
                        tag: 'profile-avatar-${profile['id'] ?? 'unknown'}',
                        child: avatar(profile, size: 104),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 7,
                runSpacing: 4,
                children: [
                  Text(displayName, textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, height: 1.2, letterSpacing: -.3)),
                  if ('${profile['name_emoji'] ?? ''}'.trim().isNotEmpty)
                    Text('${profile['name_emoji']}', style: const TextStyle(fontSize: 20)),
                ],
              ),
              const SizedBox(height: 3),
              Text('حساب کاربری در گپ‌رسان',
                style: TextStyle(fontSize: 11, color: s.onSurfaceVariant, letterSpacing: .15)),
              if (verified) ...[const SizedBox(height: 5), AnimatedVerifiedBadge(size: 19)],
              if ('${profile['profile_status'] ?? ''}'.trim().isNotEmpty) ...[
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: s.surfaceContainerHighest.withValues(alpha: .62),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if ('${profile['status_emoji'] ?? ''}'.trim().isNotEmpty)
                      Text('${profile['status_emoji']}', style: const TextStyle(fontSize: 15)),
                    const SizedBox(width: 5),
                    Flexible(child: Text('${profile['profile_status']}', maxLines: 2,
                      overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                      style: TextStyle(color: s.onSurfaceVariant, fontSize: 12, height: 1.3))),
                  ]),
                ),
              ],
              if (username.isNotEmpty) Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SelectableText('@$username', textDirection: TextDirection.ltr,
                    style: TextStyle(color: s.primary, fontSize: 14, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 7),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    padding: EdgeInsets.zero,
                    tooltip: 'کپی آیدی کاربر',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: '@$username'));
                      if (context.mounted) showMsg(context, 'آیدی کاربر کپی شد.');
                    },
                    icon: Icon(Icons.copy_rounded, size: 15, color: s.onSurfaceVariant),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
                decoration: BoxDecoration(
                  color: s.surfaceContainerHighest.withValues(alpha: .48),
                  borderRadius: BorderRadius.circular(19),
                  border: Border.all(color: s.outlineVariant.withValues(alpha: .55)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(Icons.auto_awesome_rounded, size: 17, color: s.primary),
                    const SizedBox(width: 7),
                    const Text('درباره من', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                  ]),
                  const SizedBox(height: 9),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.format_quote_rounded, size: 22, color: s.primary.withValues(alpha: .72)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: bio.isEmpty
                        ? Text('این کاربر هنوز توضیحی درباره خودش ننوشته است.',
                            textAlign: TextAlign.start,
                            style: TextStyle(color: s.onSurfaceVariant, fontSize: 12, height: 1.7))
                        : buildGapresanRichLinks(
                            context,
                            bio,
                            textColor: s.onSurface,
                            linkColor: s.primary,
                            style: TextStyle(color: s.onSurface, fontSize: 13, height: 1.75),
                            onUsername: _openBioLinkUsername,
                          ),
                    ),
                  ]),
                ]),
              ),
              const SizedBox(height: 8),
              Text(isSelf ? 'پروفایل شما' : (isContact ? 'در فهرست مخاطبین شما' : 'پروفایل کاربر'), style: TextStyle(color: s.onSurfaceVariant, fontSize: 11)),
            ]),
          ),
          if (!isSelf) ...[
            const SizedBox(height: 14),
            if (isBlocked)
              SizedBox(
                width: double.infinity,
                child: _profileAction(context, Icons.block_rounded, 'این کاربر مسدود است', null),
              )
            else Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 48,
                  child: _profileAction(context, Icons.chat_bubble_rounded, 'ارسال پیام', busy ? null : _openChat),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: _profileAction(context, Icons.call_rounded, 'تماس صوتی', busy ? null : () => _startCall(video: false)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: _profileAction(context, Icons.videocam_rounded, 'تماس تصویری', busy ? null : () => _startCall(video: true)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
          if (!isSelf) ...[
            const SizedBox(height: 14),
            // Shared media belongs only on another user's public profile.
            // The signed-in account page stays focused on identity and settings.
            ProfileSharedMediaTabs(client: supabase, userId: profile['id']?.toString() ?? ''),
          ],
          if (!isSelf) ...[
            SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: busy ? null : _toggleBlock,
              icon: Icon(isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
                  color: Theme.of(context).colorScheme.error),
              label: Text(isBlocked ? 'رفع مسدودی کاربر' : 'مسدود کردن کاربر',
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            )),
          ],
          if (!isSelf && !isBlocked) ...[
            SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: busy ? null : () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => const LudoLobbyPage(),
              )),
              icon: Icon(Icons.casino_rounded),
              label: Text('دعوت به بازی منچ'),
            )),
          ],
          if (!isSelf) ...[
          const SizedBox(height: 18),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _mutualGroupsFuture,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) return Card(child: ListTile(leading: Icon(Icons.groups_rounded), title: Text(trUi('گروه‌های مشترک')), subtitle: Text(trUi('در حال بررسی…'))));
              final groups = snap.data ?? [];
              return Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(leading: Icon(Icons.groups_rounded), title: Text(trUi('گروه‌های مشترک'))),
                if (groups.isEmpty) Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16), child: Text(trUi('هیچ گروه مشترکی ندارید.'))),
                ...groups.map((g) => ListTile(
                  leading: CircleAvatar(child: Icon((g['type'] ?? 'group') == 'channel' ? Icons.campaign_rounded : Icons.groups_rounded)),
                  title: Text('${g['title'] ?? 'گروه'}'),
                  subtitle: Text('${g['type'] == 'channel' ? 'کانال' : 'گروه'} مشترک'),
                  trailing: Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage(id: '${g['id']}', title: '${g['title'] ?? 'گروه'}'))),
                )),
              ]));
            },
          ),
          const SizedBox(height: 12),
          ],
        ],
        ),
      ),
    );
  }

  Widget _profileAction(BuildContext context, IconData icon, String label, VoidCallback? onTap) {
    final s = Theme.of(context).colorScheme;
    return Material(
      color: s.surfaceContainerHighest.withValues(alpha: .55),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: s.primary, size: 20),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _loadMutualGroups(String targetId) async {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null || targetId.isEmpty || uid == targetId) return [];
    final cacheKey = 'arad_mutual_groups_v1_${uid}_$targetId';
    final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
    final cached = prefs.getString(cacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final decoded = jsonDecode(cached);
        if (decoded is List) {
          final cachedRows = decoded.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
          // Return cached groups instantly, then refresh on the next profile open.
          return cachedRows;
        }
      } catch (_) {}
    }
    final memberships = await Future.wait<dynamic>([
      supabase.from('conversation_members').select('conversation_id').eq('user_id', uid).timeout(const Duration(seconds: 5)),
      supabase.from('conversation_members').select('conversation_id').eq('user_id', targetId).timeout(const Duration(seconds: 5)),
    ]).timeout(const Duration(seconds: 6));
    final mine = memberships[0] as List;
    final theirs = memberships[1] as List;
    final mineIds = (mine as List).map((e) => '${e['conversation_id']}').toSet();
    final shared = (theirs as List).map((e) => '${e['conversation_id']}').where(mineIds.contains).toSet().toList();
    if (shared.isEmpty) return [];
    final rows = await supabase.from('conversations').select('id,type,title').inFilter('id', shared).inFilter('type', ['group', 'channel']).timeout(const Duration(seconds: 6));
    final result = List<Map<String, dynamic>>.from(rows);
    unawaited(prefs.setString(cacheKey, jsonEncode(result)));
    return result;
  }

  Future<void> _openChatMedia() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final id = await ensureDirectConversationForUser(profile);
      if (id == null) throw Exception('گفتگوی خصوصی پیدا نشد.');
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => SharedMediaPage(conversationId: id)));
    } catch (e) {
      if (mounted) showMsg(context, 'رسانه‌ها باز نشد: ${friendlyError(e.toString())}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
