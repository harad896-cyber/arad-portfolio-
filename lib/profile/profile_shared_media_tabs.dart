import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../voice_message_player.dart';

/// Telegram-style media tabs embedded directly under a user's profile bio.
class ProfileSharedMediaTabs extends StatefulWidget {
  final SupabaseClient client;
  final String userId;
  final String? conversationId;
  const ProfileSharedMediaTabs({super.key, required this.client, required this.userId, this.conversationId});
  @override
  State<ProfileSharedMediaTabs> createState() => _ProfileSharedMediaTabsState();
}

class _ProfileSharedMediaTabsState extends State<ProfileSharedMediaTabs>
    with AutomaticKeepAliveClientMixin {
  static const int pageSize = 48;
  static final RegExp links = RegExp(r'https?://[^\s]+|t\.me/[^\s]+|@[A-Za-z0-9_]{5,}');
  final List<Map<String, dynamic>> messages = [];
  final Map<String, Map<String, dynamic>> attachments = {};
  // Reuse signed media URLs across widget rebuilds; the one-hour URL lifetime
  // is longer than a profile tab's typical viewing session.
  final Map<String, ({Future<String?> future, DateTime expiresAt})> _signedUrlCache = {};
  bool loading = true, loadingMore = false, hasMore = true;
  int offset = 0;
  String? error;
  RealtimeChannel? _realtimeChannel;
  Timer? _refreshDebounce;
  int _loadEpoch = 0;
  // Tombstones protect the visible profile from stale in-flight page loads.
  // They are populated immediately by realtime delete events and re-applied
  // after every server query before any item can be rendered.
  final Set<String> _hiddenMessageIds = <String>{};

  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    load(reset: true);
    _bindRealtime();
  }

  void _bindRealtime() {
    final uid = widget.client.auth.currentUser?.id;
    if (uid == null || (widget.userId.isEmpty && (widget.conversationId ?? '').isEmpty)) return;
    _realtimeChannel = widget.client.channel('profile-shared-media-${widget.conversationId ?? widget.userId}-$uid')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'messages',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: widget.conversationId == null ? 'sender_id' : 'conversation_id', value: widget.conversationId ?? widget.userId),
        callback: (payload) {
          final row = payload.newRecord.isNotEmpty ? payload.newRecord : payload.oldRecord;
          final id = row['id']?.toString();
          final isHardDelete = payload.eventType == PostgresChangeEvent.delete;
          final deleted = isHardDelete || row['deleted_at'] != null ||
              (row['message_type'] ?? '').toString().toLowerCase() == 'system';
          if (deleted && id != null) {
            _hiddenMessageIds.add(id);
            _removeMessageImmediately(id);
          }
          _scheduleRefresh();
        },
      )
      // Postgres Realtime cannot apply a server-side filter to DELETE
      // payloads consistently. Check the old row locally so hard-deleted
      // messages disappear immediately while this profile remains open.
      .onPostgresChanges(
        event: PostgresChangeEvent.delete,
        schema: 'public',
        table: 'messages',
        callback: (payload) {
          final row = payload.oldRecord;
          final id = row['id']?.toString();
          if (id == null) return;
          // DELETE payloads are often reduced to the primary key by RLS.
          // Only remove an item if it is already in this profile's loaded
          // sender-filtered result set; that proves it belongs to this user
          // without relying on sender_id being present in oldRecord.
          final belongsToThisProfile = messages.any(
            (message) => message['id']?.toString() == id,
          );
          if (!belongsToThisProfile) return;
          _hiddenMessageIds.add(id);
          _removeMessageImmediately(id);
          _scheduleRefresh();
        },
      )
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'message_user_deletions',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
        callback: (payload) {
          final row = payload.newRecord.isNotEmpty ? payload.newRecord : payload.oldRecord;
          final id = row['message_id']?.toString();
          if (id != null) {
            if (payload.eventType == PostgresChangeEvent.delete) {
              _hiddenMessageIds.remove(id);
            } else {
              _hiddenMessageIds.add(id);
              _removeMessageImmediately(id);
            }
          }
          _scheduleRefresh();
        },
      )
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'message_attachments',
        callback: (payload) {
          final row = payload.newRecord.isNotEmpty ? payload.newRecord : payload.oldRecord;
          final messageId = row['message_id']?.toString();
          if (messageId != null) {
            _signedUrlCache.remove(messageId);
            if (payload.eventType == PostgresChangeEvent.delete) {
              _removeMessageImmediately(messageId);
            }
            _scheduleRefresh();
          }
        },
      )
      .subscribe();
  }

  void _removeMessageImmediately(String id) {
    if (!mounted) return;
    _hiddenMessageIds.add(id);
    final exists = messages.any((m) => m['id'].toString() == id);
    if (!exists) return;
    setState(() {
      messages.removeWhere((m) => m['id'].toString() == id);
      attachments.remove(id);
    _signedUrlCache.remove(id);
    });
  }

  void _scheduleRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) unawaited(load(reset: true));
    });
  }

  @override
  void didUpdateWidget(covariant ProfileSharedMediaTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId == widget.userId &&
        oldWidget.conversationId == widget.conversationId &&
        oldWidget.client == widget.client) return;
    _refreshDebounce?.cancel();
    final oldChannel = _realtimeChannel;
    _realtimeChannel = null;
    if (oldChannel != null) unawaited(widget.client.removeChannel(oldChannel));
    _loadEpoch++;
    messages.clear();
    attachments.clear();
    _signedUrlCache.clear();
    _hiddenMessageIds.clear();
    offset = 0;
    hasMore = true;
    loading = true;
    loadingMore = false;
    error = null;
    _bindRealtime();
    unawaited(load(reset: true));
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    final channel = _realtimeChannel;
    if (channel != null) unawaited(widget.client.removeChannel(channel));
    super.dispose();
  }

  Future<void> load({required bool reset}) async {
    if ((!reset && loadingMore) || (!reset && !hasMore)) return;
    final epoch = reset ? ++_loadEpoch : _loadEpoch;
    if (mounted) setState(() {
      if (reset) {
        // Keep the last successful page visible while refreshing. Clearing the
        // grid here caused a blank/loading flash on every realtime event and
        // made profile media feel slower than the underlying request.
        loading = messages.isEmpty;
        error = null;
        offset = 0;
        hasMore = true;
      } else {
        loadingMore = true;
      }
    });
    try {
      final uid = widget.client.auth.currentUser?.id;
      if (uid == null || ((widget.conversationId ?? '').trim().isEmpty && widget.userId.trim().isEmpty)) throw Exception('برای مشاهده رسانه‌ها وارد حساب شوید.');
      // Own profiles must query the signed-in user's messages too; RLS already
      // limits the result to conversations the current account can read.
      final conversationId = widget.conversationId?.trim();
      debugPrint('[ProfileSharedMedia] start viewer=$uid profileUser=${widget.userId} conversation=$conversationId selfProfile=${uid == widget.userId.trim()}');
      List<String>? sharedIds;
      if (conversationId != null && conversationId.isNotEmpty) {
        sharedIds = <String>[conversationId];
      } else if (uid != widget.userId) {
        final memberships = await Future.wait<dynamic>([
          widget.client.from('conversation_members').select('conversation_id').eq('user_id', uid),
          widget.client.from('conversation_members').select('conversation_id').eq('user_id', widget.userId),
        ]).timeout(const Duration(seconds: 10));
        final mine = (memberships[0] as List).map((r) => r['conversation_id'].toString()).toSet();
        sharedIds = (memberships[1] as List).map((r) => r['conversation_id'].toString()).where(mine.contains).toSet().toList();
        debugPrint('[ProfileSharedMedia] memberships viewer=${mine.length} profileUser=${(memberships[1] as List).length} sharedConversations=${sharedIds.length}');
        if (sharedIds.isEmpty) {
          debugPrint('[ProfileSharedMedia] user=${widget.userId} sharedConversations=0 rawPage=0 mediaCandidates=0 serverDeleted=0 visibleMessages=0 attachments=0 reason=no_shared_conversation');
          if (mounted && epoch == _loadEpoch) {
            setState(() { loading = false; loadingMore = false; hasMore = false; });
          }
          return;
        }
      }
      var query = widget.client.from('messages').select('id,conversation_id,sender_id,body,message_type,created_at,deleted_at')
          .isFilter('deleted_at', null);
      if (conversationId == null || conversationId.isEmpty) query = query.eq('sender_id', widget.userId);
      if (sharedIds != null) query = query.inFilter('conversation_id', sharedIds);
      final rawPage = List<Map<String, dynamic>>.from(await query
          .order('created_at', ascending: false).order('id', ascending: false)
          .range(offset, offset + pageSize - 1).timeout(const Duration(seconds: 12)));
      // Media/voice must not disappear behind a page full of newer text-only
      // messages. Fetch a separate bounded set of non-text messages on reset,
      // then merge it with the regular page used by the links tab.
      var mediaRows = <Map<String, dynamic>>[];
      var serverDeletedCount = 0;
      if (reset) {
        // Include attachment-backed messages even when message_type is
        // "text" or NULL. Older clients stored the media kind in the
        // attachment row, so filtering messages by message_type here silently
        // dropped valid images, files and voice notes before attachments were
        // ever queried.
        var mediaQuery = widget.client.from('messages')
            .select('id,conversation_id,sender_id,body,message_type,created_at,deleted_at')
            .isFilter('deleted_at', null);
        var deletedQuery = widget.client.from('messages')
            .select('id')
            .not('deleted_at', 'is', null)
            .neq('message_type', 'system');
        if (conversationId == null || conversationId.isEmpty) {
          mediaQuery = mediaQuery.eq('sender_id', widget.userId);
          deletedQuery = deletedQuery.eq('sender_id', widget.userId);
        }
        if (sharedIds != null) {
          mediaQuery = mediaQuery.inFilter('conversation_id', sharedIds);
          deletedQuery = deletedQuery.inFilter('conversation_id', sharedIds);
        }
        mediaRows = List<Map<String, dynamic>>.from(await mediaQuery
            .order('created_at', ascending: false).order('id', ascending: false)
            .limit(500).timeout(const Duration(seconds: 12)));
        final deletedRows = await deletedQuery.limit(500).timeout(const Duration(seconds: 8));
        serverDeletedCount = (deletedRows as List).length;
      }
      // Advance by rows fetched from the regular server page, not rows left
      // after deletion filtering or the additional media query.
      final nextOffset = offset + rawPage.length;
      final byId = <String, Map<String, dynamic>>{
        for (final row in rawPage) row['id'].toString(): row,
        for (final row in mediaRows) row['id'].toString(): row,
      };
      final page = byId.values.toList()
        ..sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
      debugPrint('[ProfileSharedMedia] user=${widget.userId} sharedConversations=${sharedIds?.length ?? 0} pageOffset=$offset rawPage=${rawPage.length} mediaCandidates=${mediaRows.length} serverDeleted=${serverDeletedCount} merged=${page.length}');
      final candidateIds = page.map((r) => r['id'].toString()).toList();
      final hidden = <String>{};
      if (candidateIds.isNotEmpty) {
        // Fail closed: never show a message in profile media when its personal
        // deletion marker cannot be checked (for example during an RLS/network error).
        final rows = await widget.client.from('message_user_deletions').select('message_id')
            .eq('user_id', uid).inFilter('message_id', candidateIds)
            .timeout(const Duration(seconds: 8));
        hidden.addAll((rows as List).map((r) => r['message_id'].toString()));
        // Carry server tombstones into the in-memory guard immediately, so an
        // overlapping page/realtime refresh cannot briefly re-render them.
        _hiddenMessageIds.addAll(hidden);
      }
      page.removeWhere((r) => hidden.contains(r['id'].toString()) ||
          _hiddenMessageIds.contains(r['id'].toString()) ||
          r['deleted_at'] != null || '${r['message_type'] ?? ''}'.toLowerCase() == 'system');
      final ids = page.map((r) => r['id'].toString()).toList();
      final next = <String, Map<String, dynamic>>{};
      var attachmentRowCount = 0;
      if (ids.isNotEmpty) {
        final rows = await widget.client.from('message_attachments')
            .select('message_id,storage_path,file_name,mime_type,file_size,duration_ms').inFilter('message_id', ids);
        final attachmentRows = List<Map<String, dynamic>>.from(rows);
        attachmentRowCount = attachmentRows.length;
        for (final row in attachmentRows) {
          next[row['message_id'].toString()] = row;
        }
      }
      // Re-check both server and realtime tombstones immediately before
      // publishing the page. A failed deletion-marker read throws into the
      // load error state above; it is never treated as an empty deletion list.
      page.removeWhere((row) =>
          hidden.contains(row['id'].toString()) ||
          _hiddenMessageIds.contains(row['id'].toString()));
      final visibleIds = page.map((row) => row['id'].toString()).toSet();
      next.removeWhere((messageId, _) => !visibleIds.contains(messageId));
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        if (reset) { messages
          ..clear()
          ..addAll(page); attachments
          ..clear()
          ..addAll(next); offset = nextOffset; }
        else { messages.addAll(page); attachments.addAll(next); offset = nextOffset; }
        hasMore = rawPage.length == pageSize; loading = false; loadingMore = false;
      });
      debugPrint('[ProfileSharedMedia] user=${widget.userId} rawPage=${rawPage.length} hiddenForMe=${hidden.length} visibleMessages=${page.length} attachmentRows=$attachmentRowCount mediaTab=${items(0).length} fileTab=${items(1).length} voiceTab=${items(2).length} linkTab=${items(3).length}');
    } catch (e, stack) {
      debugPrint('[ProfileSharedMedia] load failed user=${widget.userId} offset=$offset error=$e');
      debugPrintStack(stackTrace: stack);
      if (!mounted || epoch != _loadEpoch) return;
      setState(() { loading = false; loadingMore = false; error = e.toString(); });
    }
  }

  List<Map<String, dynamic>> items(int tab) => messages.where((m) {
    final type = (m['message_type'] ?? m['kind'] ?? m['type'] ?? 'text').toString().toLowerCase();
    final attachment = attachments[m['id'].toString()];
    final mime = (attachment?['mime_type'] ?? '').toString().toLowerCase();
    final path = (attachment?['storage_path'] ?? '').toString().toLowerCase();
    final body = (m['body'] ?? '').toString().trim();
    final bodyUri = Uri.tryParse(body);
    final bodyPath = (bodyUri?.path ?? body).toLowerCase();
    final isAudio = type.contains('voice') || type.contains('audio') || mime.startsWith('audio/') ||
        RegExp(r'\.(m4a|aac|mp3|ogg|opus|wav)(\?|$)').hasMatch(path) ||
        RegExp(r'\.(m4a|aac|mp3|ogg|opus|wav)(\?|$)').hasMatch(bodyPath);
    final isVideo = type == 'video' || mime.startsWith('video/') ||
        RegExp(r'\.(mp4|mov|webm|mkv)(\?|$)').hasMatch(path) ||
        RegExp(r'\.(mp4|mov|webm|mkv)(\?|$)').hasMatch(bodyPath);
    final isImage = type == 'image' || type == 'gif' || mime.startsWith('image/') ||
        RegExp(r'\.(jpe?g|png|webp|gif)(\?|$)').hasMatch(path) ||
        RegExp(r'\.(jpe?g|png|webp|gif)(\?|$)').hasMatch(bodyPath);
    final isMedia = isImage || isVideo;
    final hasAttachment = (attachment != null && path.isNotEmpty) ||
        (bodyUri != null && (bodyUri.scheme == 'https' || bodyUri.scheme == 'http') &&
         (bodyUri.host.endsWith('supabase.co') || bodyUri.path.contains('/storage/v1/object/')));
    switch (tab) {
      case 0: return isMedia;
      case 1: return hasAttachment && !isMedia && !isAudio;
      case 2: return isAudio;
      case 3:
        return !hasAttachment && !isAudio && !isMedia && links.hasMatch(body) &&
            !(bodyUri?.host.endsWith('supabase.co') ?? false);
      default: return false;
    }
  }).toList();

  Future<String?> signedUrl(Map<String, dynamic> message) {
    final id = message['id']?.toString() ?? '';
    final cached = _signedUrlCache[id];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.future;
    }
    final future = _resolveSignedUrl(message);
    if (id.isNotEmpty) {
      _signedUrlCache[id] = (
        future: future,
        expiresAt: DateTime.now().add(const Duration(minutes: 50)),
      );
    }
    return future;
  }

  Future<String?> _resolveSignedUrl(Map<String, dynamic> message) async {
    final storedPath = attachments[message['id'].toString()]?['storage_path']?.toString() ?? '';
    final body = (message['body'] ?? '').toString().trim();
    final uri = Uri.tryParse(body);
    final path = storedPath.isNotEmpty ? storedPath :
        (uri != null && (uri.scheme == 'https' || uri.scheme == 'http') ? body : '');
    if (path.isEmpty) return null;
    final direct = Uri.tryParse(path);
    if (direct != null && (direct.scheme == 'https' || direct.scheme == 'http')) return path;
    try { return await widget.client.storage.from('chat-media').createSignedUrl(path, 3600); }
    catch (_) { return null; }
  }

  Future<Uint8List> audioBytes(Map<String, dynamic> message) async {
    final storedPath = attachments[message['id'].toString()]?['storage_path']?.toString() ?? '';
    final body = (message['body'] ?? '').toString().trim();
    final uri = Uri.tryParse(body);
    final path = storedPath.isNotEmpty ? storedPath :
        (uri != null && (uri.scheme == 'https' || uri.scheme == 'http') ? body : '');
    if (path.isEmpty) throw Exception('مسیر فایل صوتی موجود نیست');
    final direct = Uri.tryParse(path);
    final bytes = direct != null && (direct.scheme == 'https' || direct.scheme == 'http')
        ? (await NetworkAssetBundle(direct).load('')).buffer.asUint8List()
        : await widget.client.storage.from('chat-media').download(path);
    if (bytes.isEmpty) throw Exception('فایل صوتی خالی است');
    return bytes;
  }

  Future<void> showImage(Map<String, dynamic> message) async {
    final url = await signedUrl(message);
    if (!mounted) return;
    if (url == null) { snack('تصویر در دسترس نیست.'); return; }
    await showDialog<void>(context: context, barrierColor: Colors.black.withValues(alpha: .96),
      builder: (ctx) => Dialog.fullscreen(backgroundColor: Colors.black,
        child: Stack(children: [
          Positioned.fill(child: Center(child: InteractiveViewer(minScale: .8, maxScale: 5,
            child: CachedNetworkImage(imageUrl: url, fit: BoxFit.contain,
              placeholder: (_, __) => const CircularProgressIndicator(),
              errorWidget: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white, size: 48))))),
          Positioned(top: MediaQuery.of(ctx).padding.top + 8, right: 12,
            child: IconButton.filledTonal(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded))),
        ])));
  }

  Future<void> openFile(Map<String, dynamic> message) async {
    final url = await signedUrl(message);
    if (!mounted) return;
    final uri = Uri.tryParse(url ?? '');
    if (uri == null) { snack('فایل در دسترس نیست.'); return; }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> showVideo(Map<String, dynamic> message) async {
    final url = await signedUrl(message);
    if (!mounted) return;
    final uri = Uri.tryParse(url ?? '');
    if (uri == null || !uri.hasScheme) {
      snack('ویدیو در دسترس نیست.');
      return;
    }
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => _ProfileVideoViewer(url: uri),
    );
  }

  Future<void> openLink(Map<String, dynamic> message) async {
    final body = (message['body'] ?? '').toString().trim();
    final raw = links.firstMatch(body)?.group(0) ?? body;
    final uri = Uri.tryParse(raw.startsWith('http') ? raw : 'https://' + raw);
    if (uri != null && (uri.host.endsWith('supabase.co') || uri.path.contains('/storage/v1/object/'))) {
      snack('پیوند فایل در بخش رسانه نمایش داده می‌شود.'); return;
    }
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else { snack('لینک معتبر پیدا نشد.'); }
  }

  void snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Widget empty(int tab, ColorScheme s) {
    const labels = ['هیچ رسانه‌ای یافت نشد', 'هیچ فایلی یافت نشد', 'هیچ صدایی یافت نشد', 'هیچ لینکی یافت نشد'];
    const icons = [Icons.perm_media_outlined, Icons.insert_drive_file_outlined, Icons.graphic_eq_rounded, Icons.link_rounded];
    return ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
      const SizedBox(height: 55), Icon(icons[tab], size: 50, color: s.onSurfaceVariant.withValues(alpha: .65)),
      const SizedBox(height: 12), Center(child: Text(labels[tab], style: TextStyle(color: s.onSurfaceVariant, fontWeight: FontWeight.w700))),
      if (hasMore) ...[
        const SizedBox(height: 12),
        Center(child: TextButton.icon(
          onPressed: loadingMore ? null : () => load(reset: false),
          icon: loadingMore
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.expand_more_rounded),
          label: const Text('بررسی موارد بیشتر'),
        )),
      ],
      const SizedBox(height: 160),
    ]);
  }

  Widget tab(int index, ColorScheme s) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null && messages.isEmpty) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.cloud_off_rounded, size: 42), const SizedBox(height: 8),
      const Text('بارگذاری رسانه‌ها ناموفق بود'),
      TextButton(onPressed: () => load(reset: true), child: const Text('تلاش دوباره')),
    ]));
    final data = items(index);
    if (data.isEmpty) return RefreshIndicator(onRefresh: () => load(reset: true), child: empty(index, s));
    if (index == 0) return RefreshIndicator(
      onRefresh: () => load(reset: true),
      child: LayoutBuilder(builder: (context, constraints) {
        final columns = (constraints.maxWidth / 112).floor().clamp(2, 4);
        final spacing = constraints.maxWidth < 360 ? 6.0 : 9.0;
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            childAspectRatio: .88,
          ),
          itemCount: data.length + (hasMore ? 1 : 0),
          itemBuilder: (ctx, i) {
            if (i == data.length) return Center(
              child: IconButton(
                tooltip: 'بارگذاری رسانه‌های بیشتر',
                onPressed: loadingMore ? null : () => load(reset: false),
                icon: loadingMore
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.more_horiz_rounded),
              ),
            );
            final m = data[i];
            final attachment = attachments[m['id'].toString()];
            final mime = (attachment?['mime_type'] ?? '').toString().toLowerCase();
            final type = (m['message_type'] ?? '').toString().toLowerCase();
            final isVideo = type == 'video' || mime.startsWith('video/');
            return RepaintBoundary(
              child: FutureBuilder<String?>(
                future: signedUrl(m),
                builder: (ctx, snap) => ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Material(
                    color: s.surfaceContainerHighest,
                    child: InkWell(
                      onTap: isVideo ? () => showVideo(m) : () => showImage(m),
                      child: Stack(fit: StackFit.expand, children: [
                        if (snap.data != null)
                          CachedNetworkImage(
                            imageUrl: snap.data!,
                            fit: BoxFit.cover,
                            memCacheWidth: 360,
                            memCacheHeight: 420,
                            maxWidthDiskCache: 540,
                            maxHeightDiskCache: 630,
                            fadeInDuration: const Duration(milliseconds: 150),
                            placeholder: (_, __) => DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [s.surfaceContainerHighest, s.surfaceContainerHigh],
                                ),
                              ),
                              child: Center(child: Icon(Icons.photo_outlined, color: s.onSurfaceVariant.withValues(alpha: .5))),
                            ),
                            errorWidget: (_, __, ___) => Center(
                              child: Icon(Icons.broken_image_outlined, color: s.onSurfaceVariant),
                            ),
                          )
                        else
                          Center(child: Icon(Icons.image_outlined, color: s.onSurfaceVariant)),
                        if (isVideo) ...[
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0x55000000)],
                              ),
                            ),
                          ),
                          const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 40)),
                          const Positioned(
                            right: 9,
                            bottom: 8,
                            child: Icon(Icons.videocam_rounded, color: Colors.white, size: 17),
                          ),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      }),
    );
    return RefreshIndicator(onRefresh: () => load(reset: true), child: ListView.separated(
      padding: const EdgeInsets.all(10), itemCount: data.length + (hasMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 6), itemBuilder: (ctx, i) {
        if (i == data.length) return Center(child: TextButton.icon(
          onPressed: loadingMore ? null : () => load(reset: false),
          icon: loadingMore ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.expand_more_rounded),
          label: const Text('بارگذاری موارد بیشتر')));
        final m = data[i]; final a = attachments[m['id'].toString()];
        final audio = index == 2; final path = a?['storage_path']?.toString() ?? '';
        final rawName = (a?['file_name'] ?? '').toString().trim();
        final title = rawName.isNotEmpty ? rawName : (audio ? 'پیام صوتی' : 'فایل پیوست');
        final fileSize = (a?['file_size'] as num?)?.toInt() ?? 0;
        final sizeLabel = fileSize > 0 ? (fileSize < 1024 * 1024 ? '${(fileSize / 1024).toStringAsFixed(0)} KB' : '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB') : '';
        return Card(child: Column(children: [
          ListTile(leading: CircleAvatar(child: Icon(index == 3 ? Icons.link_rounded : audio ? Icons.graphic_eq_rounded : Icons.insert_drive_file_rounded)),
            title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text([if (fileSize > 0 && !audio) sizeLabel, (m['created_at'] ?? '').toString()].where((v) => v.isNotEmpty).join(' • '), maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Icon(audio ? Icons.play_circle_outline_rounded : Icons.chevron_left_rounded),
            onTap: index == 3 ? () => openLink(m) : () => openFile(m)),
          if (audio) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Align(alignment: AlignmentDirectional.centerStart, child: VoiceMessagePlayer(
              initialDurationMs: (a?['duration_ms'] as num?)?.toInt() ?? 0,
              mimeType: (a?['mime_type'] ?? 'audio/mp4').toString(),
              loadAudio: () => audioBytes(m)))),
        ]));
      }));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = Theme.of(context).colorScheme;
    final mediaHeight = (MediaQuery.sizeOf(context).height * .52)
        .clamp(320.0, 520.0)
        .toDouble();
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: s.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: s.outlineVariant.withValues(alpha: .42),
              ),
            ),
            child: TabBar(
              isScrollable: false,
              dividerColor: Colors.transparent,
              indicatorSize: TabBarIndicatorSize.tab,
              indicatorPadding: const EdgeInsets.all(2),
              indicator: BoxDecoration(
                color: s.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              labelColor: s.onPrimaryContainer,
              unselectedLabelColor: s.onSurfaceVariant,
              labelStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              tabs: const [
                Tab(icon: Icon(Icons.photo_library_outlined, size: 18), text: 'رسانه'),
                Tab(icon: Icon(Icons.graphic_eq_rounded, size: 18), text: 'صداها'),
                Tab(icon: Icon(Icons.link_rounded, size: 18), text: 'لینک‌ها'),
              ],
            ),
          ),
          SizedBox(
            height: mediaHeight,
            child: TabBarView(
              children: [
                tab(0, s),
                tab(2, s),
                tab(3, s),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


class _ProfileVideoViewer extends StatefulWidget {
  final Uri url;
  const _ProfileVideoViewer({required this.url});

  @override
  State<_ProfileVideoViewer> createState() => _ProfileVideoViewerState();
}

class _ProfileVideoViewerState extends State<_ProfileVideoViewer> {
  late final VideoPlayerController _controller;
  bool _ready = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(widget.url);
    _controller.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _controller.play();
    }).catchError((Object error) {
      if (mounted) setState(() => _error = error);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: _error != null
                    ? const Icon(Icons.error_outline_rounded, color: Colors.white, size: 48)
                    : !_ready
                        ? const CircularProgressIndicator(color: Colors.white)
                        : AspectRatio(
                            aspectRatio: _controller.value.aspectRatio,
                            child: VideoPlayer(_controller),
                          ),
              ),
            ),
            if (_ready)
              Positioned(
                left: 18,
                right: 18,
                bottom: 20,
                child: Row(
                  children: [
                    IconButton(
                      color: Colors.white,
                      onPressed: () => setState(() {
                        _controller.value.isPlaying ? _controller.pause() : _controller.play();
                      }),
                      icon: Icon(_controller.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    ),
                    Expanded(
                      child: VideoProgressIndicator(
                        _controller,
                        allowScrubbing: true,
                        colors: const VideoProgressColors(
                          playedColor: Colors.white,
                          bufferedColor: Colors.white38,
                          backgroundColor: Colors.white24,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Positioned(
              top: 4,
              right: 8,
              child: IconButton(
                color: Colors.white,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
