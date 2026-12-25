import 'dart:async';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'main.dart' show supabase, trUi, showMsg, openAradLink;


/// Shared visual identity for the private Saved Messages space.
/// Use the same mark in the profile shortcut and inside the saved-message page.
class SavedMessagesIdentityMark extends StatelessWidget {
  final double size;
  const SavedMessagesIdentityMark({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary,
                  Color.lerp(scheme.primary, scheme.tertiary, .48)!,
                ],
              ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: .20),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Center(
              child: Icon(
                Icons.bookmark_rounded,
                size: size * .52,
                color: scheme.onPrimary,
              ),
            ),
          ),
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * .36,
              height: size * .36,
              decoration: BoxDecoration(
                color: scheme.surface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: scheme.primary.withValues(alpha: .28),
                  width: 1.4,
                ),
              ),
              child: Icon(
                Icons.lock_rounded,
                size: size * .21,
                color: scheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SavedMessagesPage extends StatefulWidget {
  const SavedMessagesPage({super.key});
  @override
  State<SavedMessagesPage> createState() => _SavedMessagesPageState();
}

class _SavedMessagesPageState extends State<SavedMessagesPage> {
  static const int _pageSize = 60;
  final _search = TextEditingController();
  final _noteController = TextEditingController();
  bool _sendingNote = false;
  final _listScroll = ScrollController();
  final Map<String, Future<String?>> _urlCache = {};
  List<Map<String, dynamic>> _items = [];
  Map<String, String> _titles = {};
  String _query = '';
  Timer? _searchDebounce;
  int _nextOffset = 0;
  int _requestGeneration = 0;
  bool _hasMore = true;
  bool _loading = true;
  bool _refreshing = false;
  bool _loadingMore = false;
  bool _failed = false;
  final Set<String> _deleting = {};
  String? _ownerUserId;
  StreamSubscription<dynamic>? _authSubscription;

  @override
  void initState() {
    super.initState();
    _ownerUserId = supabase.auth.currentUser?.id;
    _listScroll.addListener(_onListScroll);
    _authSubscription = supabase.auth.onAuthStateChange.listen((event) {
      final nextUserId = event.session?.user.id;
      if (nextUserId == _ownerUserId) return;
      _ownerUserId = nextUserId;
      _requestGeneration++;
      _urlCache.clear();
      _titles.clear();
      if (!mounted) return;
      setState(() {
        _items = [];
        _nextOffset = 0;
        _hasMore = true;
        _loading = nextUserId != null;
        _refreshing = false;
        _loadingMore = false;
        _failed = nextUserId == null;
      });
      if (nextUserId != null) unawaited(_load());
    });
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _authSubscription?.cancel();
    _listScroll.removeListener(_onListScroll);
    _listScroll.dispose();
    _search.dispose();
    _noteController.dispose();
    super.dispose();
  }


  Future<void> _sendNote() async {
    final uid = _ownerUserId;
    final body = _noteController.text.trim();
    if (uid == null || body.isEmpty || _sendingNote) return;
    if (supabase.auth.currentUser?.id != uid) {
      showMsg(context, 'برای نوشتن یادداشت ابتدا وارد حساب خود شوید.');
      return;
    }
    setState(() => _sendingNote = true);
    try {
      await supabase.from('saved_messages').insert({
        'user_id': uid,
        'body': body,
        'message_type': 'text',
      }).select('id').single().timeout(const Duration(seconds: 10));
      if (!mounted) return;
      _noteController.clear();
      await _load();
    } catch (error) {
      if (mounted) showMsg(context, 'ثبت یادداشت انجام نشد: ${error.toString()}');
    } finally {
      if (mounted) setState(() => _sendingNote = false);
    }
  }

  Future<void> _sendAttachment() async {
    final uid = _ownerUserId;
    if (uid == null || _sendingNote || supabase.auth.currentUser?.id != uid) {
      if (mounted) showMsg(context, 'برای ارسال فایل ابتدا وارد حساب خود شوید.');
      return;
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw StateError('خواندن فایل انتخاب‌شده ناموفق بود؛ دوباره انتخاب کنید.');
      }
      if (bytes.length > 50 * 1024 * 1024) {
        throw StateError('حجم فایل نباید بیشتر از ۵۰ مگابایت باشد.');
      }
      final name = file.name.trim().isEmpty ? 'attachment' : file.name.trim();
      final extension = name.contains('.') ? name.split('.').last.toLowerCase() : '';
      final mime = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        'mp4' || 'm4v' => 'video/mp4',
        'mov' => 'video/quicktime',
        'm4a' => 'audio/mp4',
        'aac' => 'audio/aac',
        'mp3' => 'audio/mpeg',
        'ogg' || 'opus' => 'audio/ogg',
        'pdf' => 'application/pdf',
        'txt' => 'text/plain',
        _ => 'application/octet-stream',
      };
      final type = mime.startsWith('image/') ? 'image'
          : mime.startsWith('video/') ? 'video'
          : mime.startsWith('audio/') ? 'audio' : 'file';
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final safeName = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final storagePath = '$uid/saved/$stamp-$safeName';
      if (mounted) setState(() => _sendingNote = true);
      await supabase.storage.from('saved-messages').uploadBinary(
        storagePath,
        bytes,
        fileOptions: FileOptions(contentType: mime, upsert: false),
      ).timeout(const Duration(seconds: 45));
      try {
        await supabase.from('saved_messages').insert({
          'user_id': uid,
          'body': name,
          'message_type': type,
          'storage_path': storagePath,
          'bucket_id': 'saved-messages',
          'file_name': name,
          'mime_type': mime,
          'file_size': bytes.length,
        }).select('id').single().timeout(const Duration(seconds: 12));
      } catch (_) {
        try {
          await supabase.storage.from('saved-messages').remove([storagePath]);
        } catch (cleanupError) {
          debugPrint('Saved attachment cleanup deferred: $cleanupError');
        }
        rethrow;
      }
      _urlCache.remove('saved-messages/$storagePath');
      await _load();
    } catch (error) {
      if (mounted) showMsg(context, 'ارسال رسانه به پیام‌های ذخیره‌شده ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _sendingNote = false);
    }
  }

  Future<void> _editNote(Map<String, dynamic> note) async {
    final uid = _ownerUserId;
    final id = note['id']?.toString() ?? '';
    if (uid == null || id.isEmpty || supabase.auth.currentUser?.id != uid) return;
    final controller = TextEditingController(text: (note['body'] ?? '').toString());
    final edited = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ویرایش یادداشت'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          textDirection: ui.TextDirection.rtl,
          decoration: const InputDecoration(
            hintText: 'یادداشت شخصی خودت را بنویس...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('ذخیره')),
        ],
      ),
    );
    controller.dispose();
    if (edited == null || edited.trim().isEmpty || !mounted) return;
    try {
      final updated = await supabase.from('saved_messages')
          .update({'body': edited.trim(), 'message_type': 'text'})
          .eq('id', id).eq('user_id', uid)
          .select('id').maybeSingle()
          .timeout(const Duration(seconds: 8));
      if (updated == null) throw StateError('یادداشت پیدا نشد یا اجازه ویرایش ندارید.');
      await _load();
    } catch (error) {
      if (mounted) showMsg(context, 'ویرایش یادداشت انجام نشد: $error');
    }
  }

  void _onListScroll() {
    if (!_listScroll.hasClients || _loading || _refreshing || _loadingMore || _deleting.isNotEmpty || !_hasMore) return;
    if (_listScroll.position.extentAfter < 720) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadTitles(Iterable<Map<String, dynamic>> items) async {
    final ids = items.map((m) => m['conversation_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty && !_titles.containsKey(id))
        .toSet().toList();
    if (ids.isEmpty) return;
    try {
      final rows = await supabase.from('conversations')
          .select('id,title,username').inFilter('id', ids)
          .timeout(const Duration(seconds: 6));
      for (final row in List<Map<String, dynamic>>.from(rows)) {
        final id = row['id']?.toString() ?? '';
        final title = (row['title'] ?? row['username'] ?? '').toString().trim();
        if (id.isNotEmpty && title.isNotEmpty) _titles[id] = title;
      }
    } catch (error) {
      debugPrint('Saved message conversation labels unavailable: $error');
    }
  }

  Future<void> _load() async {
    if (_loading && _items.isNotEmpty) return;
    final uid = _ownerUserId;
    if (uid == null || supabase.auth.currentUser?.id != uid) {
      if (mounted) setState(() { _loading = false; _failed = true; });
      return;
    }
    final generation = ++_requestGeneration;
    setState(() {
      _loading = _items.isEmpty;
      _refreshing = _items.isNotEmpty;
      _loadingMore = false;
      _failed = false;
      _nextOffset = 0;
      _hasMore = true;
    });
    try {
      final rows = await supabase.from('saved_messages').select(
        'id,source_message_id,conversation_id,sender_id,source_created_at,body,'
        'message_type,storage_path,bucket_id,file_name,mime_type,file_size,'
        'duration_ms,created_at',
      ).eq('user_id', uid)
       .order('created_at', ascending: false)
       .order('id', ascending: false)
       .range(0, _pageSize - 1)
       .timeout(const Duration(seconds: 12));
      final page = List<Map<String, dynamic>>.from(rows);
      await _loadTitles(page);
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _items = page;
        _nextOffset = page.length;
        _hasMore = page.length == _pageSize;
        _loading = false;
        _refreshing = false;
        _failed = false;
      });
    } catch (error, stack) {
      debugPrint('Saved messages load failed: $error');
      debugPrintStack(stackTrace: stack);
      if (!mounted || generation != _requestGeneration) return;
      setState(() { _loading = false; _refreshing = false; _failed = _items.isEmpty; });
      showMsg(context, 'بارگذاری پیام‌های ذخیره‌شده ناموفق بود: $error');
    }
  }

  Future<void> _loadMore() async {
    final uid = _ownerUserId;
    if (uid == null || supabase.auth.currentUser?.id != uid ||
        _loading || _refreshing || _loadingMore || _deleting.isNotEmpty || !_hasMore) return;
    final generation = _requestGeneration;
    setState(() => _loadingMore = true);
    try {
      final rows = await supabase.from('saved_messages').select(
        'id,source_message_id,conversation_id,sender_id,source_created_at,body,'
        'message_type,storage_path,bucket_id,file_name,mime_type,file_size,'
        'duration_ms,created_at',
      ).eq('user_id', uid)
       .order('created_at', ascending: false)
       .order('id', ascending: false)
       .range(_nextOffset, _nextOffset + _pageSize - 1)
       .timeout(const Duration(seconds: 12));
      final page = List<Map<String, dynamic>>.from(rows);
      await _loadTitles(page);
      if (!mounted || generation != _requestGeneration) return;
      final knownIds = _items.map((m) => m['id']?.toString()).toSet();
      final additions = page.where((m) => !knownIds.contains(m['id']?.toString()));
      setState(() {
        _items = [..._items, ...additions];
        _nextOffset += page.length;
        _hasMore = page.length == _pageSize;
        _loadingMore = false;
      });
    } catch (error) {
      debugPrint('Saved messages next page failed: $error');
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _loadingMore = false);
      showMsg(context, 'بارگذاری پیام‌های بیشتر ناموفق بود؛ دوباره پایین بروید.');
    }
  }

  String _type(Map<String, dynamic> m) =>
      (m['message_type'] ?? 'text').toString().toLowerCase();
  String _mime(Map<String, dynamic> m) =>
      (m['mime_type'] ?? '').toString().toLowerCase();
  String _path(Map<String, dynamic> m) => (m['storage_path'] ?? '').toString();

  bool _audio(Map<String, dynamic> m) {
    final type = _type(m), mime = _mime(m), path = _path(m).toLowerCase();
    return type.contains('audio') || type.contains('voice') ||
        mime.startsWith('audio/') ||
        RegExp(r'\.(m4a|aac|mp3|ogg|opus|wav)(\?|$)').hasMatch(path);
  }

  bool _image(Map<String, dynamic> m) {
    final type = _type(m), mime = _mime(m), path = _path(m).toLowerCase();
    return type == 'image' || type == 'gif' || mime.startsWith('image/') ||
        RegExp(r'\.(jpe?g|png|webp|gif)(\?|$)').hasMatch(path);
  }

  bool _video(Map<String, dynamic> m) {
    final type = _type(m), mime = _mime(m), path = _path(m).toLowerCase();
    return type == 'video' || mime.startsWith('video/') ||
        RegExp(r'\.(mp4|mov|webm|mkv)(\?|$)').hasMatch(path);
  }

  bool _file(Map<String, dynamic> m) =>
      _path(m).isNotEmpty && !_audio(m) && !_image(m) && !_video(m);
  bool _link(Map<String, dynamic> m) =>
      RegExp(r'https?://|www\.|arad://|gapresan://|@[A-Za-z0-9_]{2,32}')
          .hasMatch((m['body'] ?? '').toString());

  bool _matches(Map<String, dynamic> m) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final conversationId = m['conversation_id']?.toString() ?? '';
    return [
      m['body'], m['file_name'], m['mime_type'], _titles[conversationId],
    ].whereType<Object>().join(' ').toLowerCase().contains(q);
  }

  List<Map<String, dynamic>> get _visible =>
      _items.where(_matches).toList(growable: false);

  String _label(Map<String, dynamic> m) {
    final body = (m['body'] ?? '').toString().trim();
    if (body.isNotEmpty) return body;
    if (_image(m)) return 'تصویر ذخیره‌شده';
    if (_video(m)) return 'ویدئوی ذخیره‌شده';
    if (_audio(m)) return 'پیام صوتی ذخیره‌شده';
    if (_file(m)) return 'فایل ذخیره‌شده';
    return 'پیام ذخیره‌شده';
  }

  String _size(dynamic value) {
    final bytes = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes بایت';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} کیلوبایت';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} مگابایت';
  }

  String _date(Map<String, dynamic> m) {
    final raw = (m['created_at'] ?? m['source_created_at'] ?? '').toString();
    final date = DateTime.tryParse(raw)?.toLocal();
    return date == null ? 'ذخیره‌شده' : DateFormat('yyyy/MM/dd  HH:mm').format(date);
  }

  Future<String?> _signedUrl(Map<String, dynamic> m) {
    final path = _path(m);
    if (path.isEmpty) return Future<String?>.value(null);
    final bucket = (m['bucket_id'] ?? 'chat-media').toString();
    final key = '$bucket/$path';
    return _urlCache.putIfAbsent(key, () async {
      try {
        return await supabase.storage.from(bucket).createSignedUrl(path, 3600)
            .timeout(const Duration(seconds: 8));
      } catch (error) {
        // Do not permanently cache a failed/expired URL; a later rebuild or
        // refresh can retry without reloading the saved-message timeline.
        _urlCache.remove(key);
        debugPrint('Saved message image unavailable: $error');
        return null;
      }
    });
  }

  Widget _icon(IconData icon, ColorScheme scheme) => Container(
    width: 58, height: 58,
    decoration: BoxDecoration(
      color: scheme.primary.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Icon(icon, color: scheme.primary, size: 25),
  );

  Widget _leading(Map<String, dynamic> m, ColorScheme scheme) {
    if (_image(m) && _path(m).isNotEmpty) {
      return FutureBuilder<String?>(
        future: _signedUrl(m),
        builder: (context, snapshot) {
          final url = snapshot.data;
          if (url == null || url.isEmpty) return _icon(Icons.image_outlined, scheme);
          return ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: CachedNetworkImage(
              imageUrl: url, width: 58, height: 58, fit: BoxFit.cover,
              fadeInDuration: const Duration(milliseconds: 100),
              placeholder: (_, __) => _icon(Icons.image_outlined, scheme),
              errorWidget: (_, __, ___) => _icon(Icons.broken_image_outlined, scheme),
            ),
          );
        },
      );
    }
    final icon = _video(m) ? Icons.play_circle_outline_rounded
        : _audio(m) ? Icons.graphic_eq_rounded
        : _file(m) ? Icons.insert_drive_file_outlined
        : _link(m) ? Icons.link_rounded : Icons.notes_rounded;
    return _icon(icon, scheme);
  }

  Future<void> _open(Map<String, dynamic> m) async {
    if (!mounted) return;
    final conversationId = m['conversation_id']?.toString() ?? '';
    if (conversationId.isEmpty) {
      if ((m['source_message_id'] ?? '').toString().isEmpty) {
        await _editNote(m);
      } else {
        showMsg(context, 'یادداشت شخصی را می‌توانید همین‌جا ویرایش کنید.');
      }
      return;
    }
    final sourceId = m['source_message_id']?.toString() ?? '';
    await openAradLink(context, Uri(
      scheme: 'arad',
      host: sourceId.isEmpty ? 'conversation' : 'chat',
      pathSegments: sourceId.isEmpty
          ? [conversationId] : [conversationId, 'message', sourceId],
    ));
  }

  Future<void> _remove(String id) async {
    final uid = _ownerUserId;
    if (uid == null || supabase.auth.currentUser?.id != uid || _deleting.contains(id)) return;
    final index = _items.indexWhere((m) => m['id']?.toString() == id);
    if (index < 0) return;
    final removed = _items[index];
    setState(() {
      _deleting.add(id);
      _items = [..._items]..removeAt(index);
    });
    try {
      final deleted = await supabase.from('saved_messages').delete()
          .eq('id', id).eq('user_id', uid)
          .select('id').maybeSingle()
          .timeout(const Duration(seconds: 8));
      if (deleted == null) throw StateError('پیام ذخیره‌شده پیدا نشد یا اجازه حذف ندارید.');
      // Offset pagination counts server rows, not the locally visible list.
      // Compensate for a successful deletion so the next page has no gap.
      if (_nextOffset > 0) _nextOffset -= 1;
      final bucket = (removed['bucket_id'] ?? '').toString();
      final path = _path(removed);
      if (bucket == 'saved-messages' && path.startsWith('$uid/')) {
        try {
          await supabase.storage.from('saved-messages').remove([path])
              .timeout(const Duration(seconds: 8));
        } catch (storageError) {
          // The database row is already gone; leave cleanup recoverable and
          // never roll back a successful private-row deletion.
          debugPrint('Saved media cleanup deferred: $storageError');
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          if (!_items.any((m) => m['id']?.toString() == id)) {
            final restoreAt = index.clamp(0, _items.length).toInt();
            _items = [..._items]..insert(restoreAt, removed);
          }
        });
        showMsg(context, 'حذف پیام انجام نشد: $error');
      }
    } finally {
      if (mounted) setState(() => _deleting.remove(id));
    }
  }

  Future<void> _confirmRemove(Map<String, dynamic> m) async {
    final id = m['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف از پیام‌های ذخیره‌شده؟'),
        content: const Text('این کار فقط نسخه ذخیره‌شده شما را حذف می‌کند.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (yes == true) await _remove(id);
  }

  Widget _card(Map<String, dynamic> m, ColorScheme scheme) {
    final duration = m['duration_ms'] is num
        ? Duration(milliseconds: (m['duration_ms'] as num).toInt()) : null;
    final durationLabel = duration == null ? ''
        : '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
    final conversationId = m['conversation_id']?.toString() ?? '';
    final details = [
      conversationId.isEmpty ? 'دفتر شخصی' : (_titles[conversationId] ?? 'پیام ذخیره‌شده'),
      _date(m),
      if (_size(m['file_size']).isNotEmpty) _size(m['file_size']),
      if (durationLabel.isNotEmpty) durationLabel,
    ].join('  •  ');
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .88,
        ),
        child: Card(
      margin: EdgeInsets.zero, elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(m),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Row(children: [
            _leading(m, scheme),
            const SizedBox(width: 11),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_label(m), maxLines: 3, overflow: TextOverflow.ellipsis,
                  textDirection: ui.TextDirection.rtl,
                  style: const TextStyle(fontSize: 14.5, height: 1.4,
                      fontWeight: FontWeight.w600)),
                const SizedBox(height: 5),
                Text(details, maxLines: 2, overflow: TextOverflow.ellipsis,
                  textDirection: ui.TextDirection.rtl,
                  style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                if ((m['file_name'] ?? '').toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(m['file_name'].toString(), maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: scheme.primary)),
                ],
              ],
            )),
            const SizedBox(width: 3),
            Column(mainAxisSize: MainAxisSize.min, children: [
              if ((m['source_message_id'] ?? '').toString().isEmpty)
                IconButton(
                  tooltip: 'ویرایش یادداشت',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _editNote(m),
                  icon: const Icon(Icons.edit_outlined, size: 19),
                )
              else
                IconButton(
                  tooltip: 'باز کردن پیام اصلی',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _open(m),
                  icon: const Icon(Icons.open_in_new_rounded, size: 19),
                ),
              IconButton(
                tooltip: 'حذف از ذخیره‌شده‌ها',
                visualDensity: VisualDensity.compact,
                onPressed: () => _confirmRemove(m),
                icon: Icon(Icons.delete_outline_rounded, size: 19, color: scheme.error),
              ),
            ]),
          ]),
        ),
        ),
      ),
      ),
    );
  }

  Widget _savedMessagesMark(ColorScheme scheme, {double size = 56}) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary,
                  Color.lerp(scheme.primary, scheme.tertiary, .48)!,
                ],
              ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: .22),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Center(
              child: Icon(
                Icons.bookmark_rounded,
                size: size * .52,
                color: scheme.onPrimary,
              ),
            ),
          ),
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * .36,
              height: size * .36,
              decoration: BoxDecoration(
                color: scheme.surface,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.primary.withValues(alpha: .28), width: 1.5),
              ),
              child: Icon(
                Icons.lock_rounded,
                size: size * .21,
                color: scheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _privacyHeader(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            scheme.primaryContainer.withValues(alpha: .82),
            scheme.surfaceContainerHigh,
          ],
        ),
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: scheme.primary.withValues(alpha: .18)),
      ),
      child: Row(children: [
        _savedMessagesMark(scheme, size: 62),
        const SizedBox(width: 13),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('پیام‌های ذخیره‌شده',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: scheme.onSurface)),
            const SizedBox(height: 4),
            Text('مثل گفتگوی خصوصی با خودت؛ یادداشت بنویس و پیام‌ها و فایل‌های مهم را همین‌جا نگه دار.',
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, height: 1.35,
                color: scheme.onSurfaceVariant)),
            const SizedBox(height: 7),
            Row(children: [
              Icon(Icons.shield_rounded, size: 14, color: scheme.primary),
              const SizedBox(width: 4),
              Text('خصوصی', style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w800, color: scheme.primary)),
              const SizedBox(width: 10),
              Icon(Icons.bookmarks_outlined, size: 14, color: scheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text('${_items.length} پیام',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ]),
          ],
        )),
      ]),
    ),
  );

  Widget _empty(ColorScheme scheme, {required bool noResults}) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    children: [
      const SizedBox(height: 70),
      Icon(noResults ? Icons.search_off_rounded : Icons.bookmark_border_rounded,
          size: 54, color: scheme.onSurfaceVariant.withValues(alpha: .65)),
      const SizedBox(height: 14),
      Center(child: Text(
        noResults ? 'پیامی با این جستجو پیدا نشد.' : 'هنوز پیامی ذخیره نکرده‌اید.',
        style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
      )),
      const SizedBox(height: 8),
      Center(child: Text(
        noResults ? 'عبارت جستجو را تغییر دهید.' : 'از کادر پایین پیام یا رسانه بفرستید.',
        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
      )),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final visible = _visible;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 62,
        leading: Padding(
          padding: const EdgeInsetsDirectional.only(start: 10),
          child: Center(child: _savedMessagesMark(scheme, size: 40)),
        ),
        title: const Text('پیام‌های ذخیره‌شده'),
        actions: [
          IconButton(tooltip: 'تازه‌سازی', onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Column(children: [
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed && _items.isEmpty
            ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cloud_off_rounded, size: 42),
                const SizedBox(height: 10),
                const Text('بارگذاری انجام نشد.'),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(onPressed: _load,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('تلاش دوباره')),
              ]))
            : visible.isEmpty
              ? _empty(scheme, noResults: _items.isNotEmpty)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    controller: _listScroll,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
                    itemCount: visible.length + (_loadingMore ? 1 : 0),
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      if (i >= visible.length) {
                        return const Padding(
                          padding: EdgeInsets.all(18),
                          child: Center(child: SizedBox(
                            width: 22, height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )),
                        );
                      }
                      final item = visible[i];
                      return KeyedSubtree(
                        key: ValueKey(item['id']?.toString() ?? 'saved-$i'),
                        child: RepaintBoundary(child: _card(item, scheme)),
                      );
                    },
                  ),
                )),
      ]),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'ارسال عکس، ویدیو یا فایل',
                onPressed: _sendingNote ? null : _sendAttachment,
                icon: const Icon(Icons.attach_file_rounded),
                color: Theme.of(context).colorScheme.primary,
              ),
              Expanded(
                child: TextField(
                  controller: _noteController,
                  minLines: 1,
                  maxLines: 5,
                  textDirection: ui.TextDirection.rtl,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                  ),
                  onSubmitted: (_) => _sendNote(),
                  decoration: InputDecoration(
                    hintText: 'پیام بنویسید...',
                    filled: true,
                    isDense: true,
                    hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                width: 48,
                child: FilledButton(
                  onPressed: _sendingNote ? null : _sendNote,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                  ),
                  child: _sendingNote
                      ? const SizedBox(width: 18, height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
