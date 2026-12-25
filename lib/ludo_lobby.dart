import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'ludo_game.dart';

/// Social lobby entry point embedded in GapResan chat.
class LudoLobbyPage extends StatefulWidget {
  const LudoLobbyPage({
    super.key,
    this.conversationId,
    this.initialInviteToken,
    this.initialRoomCode,
    this.initialInviteUserId,
    this.initialInviteUserName,
  });
  final String? conversationId;
  final String? initialInviteToken;
  final String? initialRoomCode;
  /// When opened from a person's profile, create the room and invite that
  /// exact account instead of merely showing the generic lobby.
  final String? initialInviteUserId;
  final String? initialInviteUserName;
  @override
  State<LudoLobbyPage> createState() => _LudoLobbyPageState();
}

class _LudoLobbyPageState extends State<LudoLobbyPage> {
  final _db = Supabase.instance.client;
  final _code = TextEditingController();
  Map<String, dynamic>? _room;
  bool _busy = false;
  String? _error;
  int _maxPlayers = 4;
  bool _private = true;
  String _mode = 'standard';
  final Map<String, Future<Map<String, dynamic>?>> _profileCache = {};
  StreamSubscription<List<Map<String, dynamic>>>? _roomSubscription;
  StreamSubscription<List<Map<String, dynamic>>>? _inviteSubscription;
  Future<List<dynamic>>? _invitesFuture;
  bool _gameOpened = false;
  String? _notice;
  String? get _uid => _db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _code.text = widget.initialRoomCode ?? '';
    _invitesFuture = _loadMyInvites();
    _watchMyInvites();
  }

  Future<List<dynamic>> _loadMyInvites() async {
    final raw = await _db.rpc('get_my_ludo_invites')
        .timeout(const Duration(seconds: 10));
    return List<dynamic>.from(raw as List);
  }

  void _watchMyInvites() {
    final uid = _uid;
    if (uid == null) return;
    _inviteSubscription = _db
        .from('ludo_room_invites')
        .stream(primaryKey: ['id'])
        .eq('invited_user_id', uid)
        .listen((_) {
          if (!mounted) return;
          setState(() => _invitesFuture = _loadMyInvites());
        }, onError: (Object error) {
          debugPrint('Ludo invite inbox realtime subscription failed: $error');
        });
  }

  @override
  void dispose() {
    _roomSubscription?.cancel();
    _inviteSubscription?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _setRoom(Map<String, dynamic> room) {
    _invitesFuture = _loadMyInvites();
    setState(() => _room = room);
    _watchRoom(room['id'].toString());
  }

  Future<void> _notifyLudoInviteRecipient(String messageId) async {
    try {
      final response = await _db.functions.invoke(
        'send-message-push',
        body: {'message_id': messageId},
      ).timeout(const Duration(seconds: 8));
      debugPrint(
        'Ludo invite push response: status=${response.status} data=${response.data}',
      );
    } catch (error) {
      // A saved invite remains usable even if push delivery is temporarily down.
      debugPrint('Ludo invite push delivery failed: $error');
    }
  }

  void _watchRoom(String roomId) {
    _roomSubscription?.cancel();
    _roomSubscription = _db
        .from('ludo_rooms')
        .stream(primaryKey: ['id'])
        .eq('id', roomId)
        .listen((rows) {
          if (!mounted || rows.isEmpty) return;
          final status = rows.first['status']?.toString();
          if (_room != null && _room!['status'] != status) {
            setState(() => _room = {..._room!, 'status': status});
          }
          if (status != 'playing' || _gameOpened) return;
          _gameOpened = true;
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => LudoGamePage(roomId: roomId)),
          );
        }, onError: (Object error) {
          debugPrint('Ludo room status subscription failed: $error');
        });
  }

  Future<void> _createRoom() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final row = await _db.rpc('create_ludo_room', params: {
        'p_max_players': _maxPlayers,
        'p_is_private': _private,
        'p_game_mode': _mode,
        'p_fill_with_bots': false,
      }).timeout(const Duration(seconds: 12));
      final created = Map<String, dynamic>.from(row as Map);
      final targetUserId = widget.initialInviteUserId?.trim() ?? '';
      if (targetUserId.isNotEmpty && targetUserId != _uid) {
        try {
          final invited = await _db.rpc('invite_ludo_players', params: {
            'p_room_id': created['id'],
            'p_user_ids': [targetUserId],
          }).timeout(const Duration(seconds: 12));
          final count = invited is num ? invited.toInt() : int.tryParse('$invited') ?? 0;
          if (count < 1) {
            throw StateError('دعوت کاربر در سرور ثبت نشد؛ شاید قبلاً عضو اتاق باشد.');
          }
          final targetName = widget.initialInviteUserName?.trim().isNotEmpty == true
              ? widget.initialInviteUserName!.trim()
              : 'این کاربر';
          try {
            final directId = await _db.rpc('create_direct_conversation', params: {
              'p_peer_id': targetUserId,
            }).timeout(const Duration(seconds: 10));
            final directConversationId = directId?.toString() ?? '';
            if (directConversationId.isEmpty || directConversationId == 'null') {
              throw StateError('گفتگوی خصوصی برای ارسال اعلان دعوت ساخته نشد.');
            }
            final inviteMessage = await _db.from('messages').insert({
              'conversation_id': directConversationId,
              'sender_id': _uid,
              'body': '[[GAPRESAN_LUDO_INVITE]]${created['invite_token']}|${created['room_code']}',
              'message_type': 'text',
            }).select('id').single().timeout(const Duration(seconds: 12));
            unawaited(_notifyLudoInviteRecipient(inviteMessage['id'].toString()));
            _notice = 'دعوت منچ برای $targetName ثبت شد و پیام دعوت هم در گفتگوی خصوصی فرستاده شد.';
          } catch (deliveryError) {
            _notice = 'دعوت منچ برای $targetName در فهرست دعوت‌های دریافتی ثبت شد؛ پیام خصوصی ارسال نشد.';
            debugPrint('Ludo invitation DM delivery failed: $deliveryError');
          }
        } catch (inviteError) {
          _error = 'اتاق ساخته شد، اما دعوت این کاربر ثبت نشد: ${_friendly(inviteError)}';
        }
      }
      if (widget.conversationId != null) {
        // Group conversations may contain more than the RPC's 20-recipient
        // safety limit. Invite in bounded batches so one large group does not
        // silently prevent the chat invite card from being posted.
        try {
          final members = await _db.from('conversation_members').select('user_id')
            .eq('conversation_id', widget.conversationId!).neq('user_id', _uid ?? '');
          final targets = List<Map<String, dynamic>>.from(members)
            .map((m) => m['user_id'].toString()).toList();
          for (var start = 0; start < targets.length; start += 20) {
            final end = (start + 20 < targets.length) ? start + 20 : targets.length;
            await _db.rpc('invite_ludo_players', params: {
              'p_room_id': created['id'],
              'p_user_ids': targets.sublist(start, end),
            }).timeout(const Duration(seconds: 12));
          }
        } catch (inviteError) {
          debugPrint('Some Ludo group invitations could not be registered: $inviteError');
          if (mounted) {
            setState(() => _error = 'اتاق ساخته شد، اما ثبت همه دعوت‌های گروه کامل نشد.');
          }
        }
        // Posting the card is independent from recipient registration. This
        // keeps the invitation visible even if one invite batch fails.
        try {
          final card = '[[GAPRESAN_LUDO_INVITE]]${created['invite_token']}|${created['room_code']}';
          final inviteMessage = await _db.from('messages').insert({
            'conversation_id': widget.conversationId,
            'sender_id': _uid,
            'body': card,
            'message_type': 'text',
          }).select('id').single().timeout(const Duration(seconds: 12));
          unawaited(_notifyLudoInviteRecipient(inviteMessage['id'].toString()));
        } catch (cardError) {
          debugPrint('Ludo chat invite card could not be posted: $cardError');
        }
      }
      if (!mounted) return;
      _setRoom(created);
    } catch (e) { if (mounted) setState(() => _error = _friendly(e)); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _quickMatch() async {
    await _run(() async {
      final row = await _db.rpc('quick_match_ludo_room', params: {
        'p_game_mode': _mode,
      }).timeout(const Duration(seconds: 12));
      if (mounted) _setRoom(Map<String, dynamic>.from(row as Map));
    });
  }

  Future<void> _joinWithToken() async {
    final token = widget.initialInviteToken;
    if (token == null || token.isEmpty) return;
    await _run(() async {
      final row = await _db.rpc('join_ludo_room', params: {
        'p_room_code': null, 'p_invite_token': token,
      }).timeout(const Duration(seconds: 12));
      if (mounted) _setRoom(Map<String, dynamic>.from(row as Map));
    });
  }

  Future<void> _joinByCode() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'کد اتاق باید ۶ رقم باشد.');
      return;
    }
    await _run(() async {
      final row = await _db.rpc('join_ludo_room', params: {
        'p_room_code': code, 'p_invite_token': null,
      }).timeout(const Duration(seconds: 12));
      if (mounted) _setRoom(Map<String, dynamic>.from(row as Map));
    });
  }

  Future<void> _acceptInvite(Map<String, dynamic> invite) async {
    await _run(() async {
      final row = await _db.rpc('join_ludo_room', params: {
        'p_room_code': null, 'p_invite_token': invite['invite_token'],
      }).timeout(const Duration(seconds: 12));
      if (mounted) _setRoom(Map<String, dynamic>.from(row as Map));
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try { await action(); }
    catch (e) { if (mounted) setState(() => _error = _friendly(e)); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  String _friendly(Object error) {
    final value = error.toString();
    if (value.contains('ludo_room_expired_or_missing')) return 'اتاق پیدا نشد یا مهلت دعوت تمام شده است.';
    if (value.contains('ludo_invite_required')) return 'این اتاق خصوصی است؛ باید دعوت معتبر داشته باشی.';
    if (value.contains('ludo_room_full')) return 'ظرفیت اتاق تکمیل شده است.';
    if (value.contains('ludo_need_two_players')) return 'برای شروع مسابقه حداقل دو بازیکن لازم است.';
    if (value.contains('ludo_players_not_ready')) return 'همه بازیکنان باید گزینهٔ «من آماده‌ام» را بزنند.';
    if (value.contains('ludo_host_only_start')) return 'فقط سازندهٔ اتاق می‌تواند مسابقه را شروع کند.';
    if (value.contains('ludo_game_mode_not_supported') || value.contains('ludo_bots_not_supported')) return 'این حالت بازی هنوز پشتیبانی نمی‌شود؛ اتاق کلاسیک بساز.';
    if (value.contains('authentication_required')) return 'برای بازی باید وارد حساب شوی.';
    if (value.contains('duplicate key')) return 'این اتاق پر شده؛ یک اتاق دیگر را امتحان کن.';
    return value.replaceFirst('Exception: ', '');
  }

  Future<void> _inviteContacts() async {
    final room = _room;
    final uid = _uid;
    if (room == null || _busy || uid == null) return;

    // Start with the account's contacts for convenience, but do not restrict
    // invitations to contacts: every discoverable GapResan account can be
    // found by username or display name through the same server search used
    // by the global user directory.
    var rows = <Map<String, dynamic>>[];
    var searching = false;
    var searchError = '';
    final query = TextEditingController();
    final selected = <String>{};
    try {
      final contactRows = await _db.from('contacts')
          .select('contact_id')
          .eq('user_id', uid)
          .timeout(const Duration(seconds: 8));
      final contactIds = List<Map<String, dynamic>>.from(contactRows)
          .map((row) => row['contact_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty && id != uid)
          .toSet()
          .toList();
      if (contactIds.isNotEmpty) {
        final profiles = await _db.from('profiles')
            .select('id,display_name,username,avatar_url')
            .inFilter('id', contactIds)
            .order('display_name')
            .limit(200)
            .timeout(const Duration(seconds: 8));
        rows = List<Map<String, dynamic>>.from(profiles);
      }
    } catch (error) {
      // Contacts are only a convenience list. Keep the global search usable
      // even if the contact table is unavailable for this account.
      debugPrint('Ludo contact suggestions unavailable: $error');
    }
    if (!mounted) {
      query.dispose();
      return;
    }

    final ids = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refresh) {
          Future<void> searchUsers() async {
            final value = query.text.trim();
            if (value.length < 2) {
              refresh(() => searchError = 'برای جستجو حداقل دو نویسه وارد کنید.');
              return;
            }
            refresh(() {
              searching = true;
              searchError = '';
            });
            try {
              final result = await _db.rpc(
                'search_profiles',
                params: {'search_text': value},
              ).timeout(const Duration(seconds: 12));
              final found = List<Map<String, dynamic>>.from(result as List)
                  .where((profile) => profile['id']?.toString() != uid)
                  .toList();
              refresh(() {
                rows = found;
                searching = false;
                searchError = '';
              });
            } catch (error) {
              refresh(() {
                searching = false;
                searchError = 'جستجوی کاربران انجام نشد: $error';
              });
            }
          }

          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(context).size.height * .82,
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Text(
                      'دعوت کاربران به منچ',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TextField(
                      controller: query,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => searchUsers(),
                      decoration: InputDecoration(
                        hintText: 'جستجوی همه کاربران با نام یا شناسه',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: IconButton(
                          onPressed: searching ? null : searchUsers,
                          icon: const Icon(Icons.arrow_forward_rounded),
                          tooltip: 'جستجو',
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(15),
                        ),
                      ),
                    ),
                  ),
                  if (searching) const LinearProgressIndicator(),
                  if (searchError.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        searchError,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        query.text.trim().isEmpty ? 'مخاطبان شما' : 'نتیجه‌های جستجو',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  Expanded(
                    child: rows.isEmpty
                        ? Center(
                            child: Text(
                              searching
                                  ? 'در حال جستجو…'
                                  : 'کاربری پیدا نشد؛ نام یا شناسه را جستجو کنید.',
                            ),
                          )
                        : ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (_, index) {
                              final profile = rows[index];
                              final id = profile['id']?.toString() ?? '';
                              final name = (profile['display_name'] ??
                                      profile['username'] ??
                                      'کاربر')
                                  .toString();
                              final username = (profile['username'] ?? '').toString();
                              final avatarUrl = (profile['avatar_url'] ?? '').toString();
                              return CheckboxListTile(
                                value: id.isNotEmpty && selected.contains(id),
                                onChanged: id.isEmpty
                                    ? null
                                    : (value) => refresh(() {
                                          if (value == true) {
                                            selected.add(id);
                                          } else {
                                            selected.remove(id);
                                          }
                                        }),
                                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: username.isEmpty ? null : Text('@$username'),
                                secondary: CircleAvatar(
                                  backgroundImage: avatarUrl.startsWith('http')
                                      ? NetworkImage(avatarUrl)
                                      : null,
                                  child: avatarUrl.startsWith('http')
                                      ? null
                                      : Text(name.isEmpty ? '?' : name.characters.first),
                                ),
                              );
                            },
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: selected.isEmpty || searching
                            ? null
                            : () => Navigator.pop(sheetContext, selected.toList()),
                        icon: const Icon(Icons.send_rounded),
                        label: Text('ارسال دعوت به ${selected.length} نفر'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    query.dispose();
    if (ids == null || ids.isEmpty || !mounted) return;
    await _run(() async {
      var invitedCount = 0;
      // The server intentionally caps one RPC at 20 recipients. Batch larger
      // selections so inviting an entire searchable result set remains safe.
      for (var start = 0; start < ids.length; start += 20) {
        final end = (start + 20 < ids.length) ? start + 20 : ids.length;
        final rawCount = await _db.rpc('invite_ludo_players', params: {
          'p_room_id': room['id'],
          'p_user_ids': ids.sublist(start, end),
        }).timeout(const Duration(seconds: 12));
        invitedCount += (rawCount as num).toInt();
      }

      // Deliver a tappable invite card to each selected user's direct chat.
      // The room RPC remains authoritative for access to private rooms.
      var deliveredCount = 0;
      var deliveryFailures = 0;
      final inviteCard =
          '[[GAPRESAN_LUDO_INVITE]]${room['invite_token']}|${room['room_code']}';
      final targets = ids.toSet()
          .where((targetId) => targetId.isNotEmpty && targetId != uid)
          .toList(growable: false);
      for (var start = 0; start < targets.length; start += 4) {
        final end = start + 4 < targets.length ? start + 4 : targets.length;
        final results = await Future.wait(
          targets.sublist(start, end).map((targetId) async {
            try {
              final directId = await _db.rpc('create_direct_conversation', params: {
                'p_peer_id': targetId,
              }).timeout(const Duration(seconds: 10));
              final directConversationId = directId?.toString() ?? '';
              if (directConversationId.isEmpty || directConversationId == 'null') {
                throw StateError('گفتگوی خصوصی مقصد ساخته نشد.');
              }
              final inviteMessage = await _db.from('messages').insert({
                'conversation_id': directConversationId,
                'sender_id': uid,
                'body': inviteCard,
                'message_type': 'text',
              }).select('id').single().timeout(const Duration(seconds: 12));
              unawaited(_notifyLudoInviteRecipient(inviteMessage['id'].toString()));
              return true;
            } catch (error) {
              debugPrint('Ludo invite DM delivery failed for $targetId: $error');
              return false;
            }
          }),
        );
        deliveredCount += results.where((sent) => sent).length;
        deliveryFailures += results.length - results.where((sent) => sent).length;
      }
      if (mounted) {
        final suffix = deliveryFailures == 0
            ? ''
            : '؛ ارسال پیام به $deliveryFailures نفر ناموفق بود';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'دعوت برای $invitedCount نفر ثبت شد؛ پیام دعوت برای $deliveredCount نفر ارسال شد$suffix.',
            ),
          ),
        );
      }
    });
  }

  String _inviteLink(Map<String, dynamic> room) {
    return Uri(
      scheme: 'arad',
      host: 'ludo',
      queryParameters: {
        'token': room['invite_token'].toString(),
        'code': room['room_code'].toString(),
      },
    ).toString();
  }

  Future<void> _copyInvite() async {
    final room = _room;
    if (room == null) return;
    await Clipboard.setData(ClipboardData(text: _inviteLink(room)));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لینک دعوت منچ کپی شد.')));
  }

  Future<void> _shareInvite() async {
    final room = _room;
    if (room == null) return;
    await Share.share(
      'بیا در منچ گپ‌رسان بازی کنیم!\nکد اتاق: ${room['room_code']}\n${_inviteLink(room)}',
      subject: 'دعوت به بازی منچ گپ‌رسان',
    );
  }

  Future<void> _setReady(bool ready) async {
    final room = _room;
    if (room == null) return;
    await _run(() async {
      await _db.rpc('set_ludo_ready', params: {'p_room_id': room['id'], 'p_ready': ready});
    });
  }

  Future<void> _resumeMatch(String roomId) async {
    _gameOpened = true;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => LudoGamePage(roomId: roomId)),
    );
  }

  Future<void> _startMatch(String roomId) async {
    await _run(() async {
      _gameOpened = true;
      try {
        await _db.rpc('start_ludo_match', params: {'p_room_id': roomId})
            .timeout(const Duration(seconds: 15));
        if (!mounted) return;
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => LudoGamePage(roomId: roomId)),
        );
      } catch (_) {
        _gameOpened = false;
        rethrow;
      }
    });
  }

  Future<Map<String, dynamic>?> _profileFor(String userId) {
    return _profileCache.putIfAbsent(userId, () async {
      final row = await _db.from('profiles')
          .select('id,display_name,username,avatar_url')
          .eq('id', userId)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));
      return row == null ? null : Map<String, dynamic>.from(row);
    });
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    return Scaffold(
      appBar: AppBar(title: const Text('منچ دوستانه'), centerTitle: true),
      body: room == null ? _buildCreate() : _buildLobby(room),
    );
  }

  Widget _buildCreate() {
    return ListView(padding: const EdgeInsets.all(18), children: [
      Container(height: 150, decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(colors: [Color(0xff063e48), Color(0xff49206c), Color(0xffd89a20)]),
      ), child: const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.casino_rounded, color: Colors.white, size: 54),
        SizedBox(height: 8), Text('منچ گپ‌رسان', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
        Text('دوستانت را دعوت کن و دور هم بازی کنید', style: TextStyle(color: Colors.white70)),
      ]))),
      const SizedBox(height: 16),
      FilledButton.icon(
        key: const ValueKey('ludo-start-offline'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const LudoGamePage()),
        ),
        icon: const Icon(Icons.play_circle_fill_rounded, size: 25),
        label: const Text('شروع بازی منچ آفلاین'),
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          backgroundColor: const Color(0xFF087D68),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
        ),
      ),
      const SizedBox(height: 20),
      Text(
        widget.initialInviteUserId?.trim().isNotEmpty == true
            ? 'ساخت اتاق و دعوت از ${widget.initialInviteUserName?.trim().isNotEmpty == true ? widget.initialInviteUserName!.trim() : 'کاربر انتخاب‌شده'}'
            : 'ساخت اتاق جدید',
        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
      ),
      if (widget.initialInviteUserId?.trim().isNotEmpty == true) ...[
        const SizedBox(height: 5),
        const Text('پس از ساخت اتاق، دعوت برای همین حساب ثبت می‌شود و در دعوت‌های دریافتی او قرار می‌گیرد.'),
      ],
      const SizedBox(height: 8),
      SegmentedButton<int>(
        segments: const [ButtonSegment(value: 2,label:Text('۲ نفر')),ButtonSegment(value: 3,label:Text('۳ نفر')),ButtonSegment(value: 4,label:Text('۴ نفر'))],
        selected: {_maxPlayers}, onSelectionChanged: (v) => setState(() => _maxPlayers = v.first),
      ),
      const SizedBox(height: 12),
      const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.flag_rounded),
        title: Text('حالت بازی'),
        subtitle: Text('منچ کلاسیک چهارمهره‌ای'),
      ),
      SwitchListTile(value:_private,onChanged:(v)=>setState(()=>_private=v),title:const Text('اتاق خصوصی'),subtitle:const Text('فقط افراد دعوت‌شده می‌توانند وارد شوند.')),
      const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.smart_toy_outlined),
        title: Text('ربات‌های بازی'),
        subtitle: Text('این قابلیت هنوز فعال نشده و فعلاً بازیکن واقعی لازم است.'),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: _busy ? null : _createRoom,
        icon: _busy
            ? const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2))
            : const Icon(Icons.add_circle_outline),
        label: Text(widget.initialInviteUserId?.trim().isNotEmpty == true
            ? 'ساخت اتاق و دعوت همین کاربر'
            : 'ساخت اتاق و دعوت دوستان'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _busy ? null : _quickMatch,
        icon: const Icon(Icons.bolt_rounded),
        label: const Text('بازی سریع با بازیکنان آنلاین'),
      ),
      const Divider(height:32),
      if (widget.initialInviteToken != null) ...[
        FilledButton.icon(onPressed:_busy?null:_joinWithToken,icon:const Icon(Icons.login_rounded),label:const Text('پیوستن به اتاق دعوت‌شده')),
        const SizedBox(height:12),
      ],
      const Text('پیوستن با کد اتاق',style:TextStyle(fontWeight:FontWeight.w900)),
      const SizedBox(height:8),
      Row(children:[
        Expanded(child:TextField(controller:_code,keyboardType:TextInputType.number,maxLength:6,decoration:const InputDecoration(labelText:'کد ۶ رقمی',counterText:'',border:OutlineInputBorder()))),
        const SizedBox(width:8),FilledButton(onPressed:_busy?null:_joinByCode,child:const Text('پیوستن')),
      ]),
      const SizedBox(height:14),
      const Text('دعوت‌های دریافتی',style:TextStyle(fontWeight:FontWeight.w900)),
      const SizedBox(height:8),
      FutureBuilder<List<dynamic>>(
        future: _invitesFuture ?? _loadMyInvites(),
        builder:(context,snapshot){
          if(snapshot.hasError)return const Text('دعوت‌ها فعلاً بارگذاری نشدند.');
          if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
          final invites=List<Map<String,dynamic>>.from(snapshot.data!);
          if(invites.isEmpty)return const Text('دعوت تازه‌ای نداری.');
          return Column(children:invites.map((i)=>Card(child:ListTile(
            leading:const CircleAvatar(child:Icon(Icons.casino_rounded)),
            title:Text('${i['host_name']} دعوتت کرده'),
            subtitle:Text('کد اتاق ${i['room_code']}'),
            trailing:TextButton(onPressed:_busy?null:()=>_acceptInvite(i),child:const Text('بپیوند')),
          ))).toList());
        },
      ),
      if(_error!=null) Padding(padding:const EdgeInsets.only(top:12),child:Text(_error!,style:const TextStyle(color:Colors.red))),
    ]);
  }

  Widget _buildLobby(Map<String,dynamic> room) {
    final id=room['id'].toString();
    final playersStream=_db.from('ludo_room_players').stream(primaryKey:['room_id','user_id']).eq('room_id',id);
    return StreamBuilder<List<Map<String,dynamic>>>(
      stream:playersStream,
      builder:(context,snapshot){
        final players=(snapshot.data??const <Map<String,dynamic>>[]).toList()..sort((a,b)=>(a['seat'] as num).compareTo(b['seat'] as num));
        return ListView(padding:const EdgeInsets.all(18),children:[
          Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(
            borderRadius:BorderRadius.circular(22),color:Theme.of(context).colorScheme.surfaceContainerHighest,
            border:Border.all(color:Theme.of(context).colorScheme.primary.withValues(alpha:.35))),
            child:Column(children:[
              const Text('کد دعوت اتاق',style:TextStyle(fontWeight:FontWeight.w700)),
              const SizedBox(height:6),
              Text('${room['room_code']}',style:const TextStyle(fontSize:34,fontWeight:FontWeight.w900,letterSpacing:8)),
              Text('مهلت دعوت: ۱۰ دقیقه از زمان ساخت اتاق'),
              if (_notice != null) ...[
                const SizedBox(height: 8),
                Text(_notice!, textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700)),
              ],
              const SizedBox(height:10),
              Wrap(spacing:8,children:[
                OutlinedButton.icon(onPressed:_copyInvite,icon:const Icon(Icons.link_rounded),label:const Text('کپی لینک')),
                OutlinedButton.icon(onPressed:_shareInvite,icon:const Icon(Icons.share_rounded),label:const Text('اشتراک‌گذاری')),
                FilledButton.icon(onPressed:_busy?null:_inviteContacts,icon:const Icon(Icons.person_add_alt_1_rounded),label:const Text('دعوت کاربران')),
              ]),
            ]),
          ),
          const SizedBox(height:18),
          Text('بازیکنان ${players.length} از ${room['max_players']}',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),
          for(var seat=0;seat<(room['max_players'] as num).toInt();seat++)
            _seatCard(_playerAtSeat(players,seat),seat),
          const SizedBox(height:14),
          Builder(builder: (context) {
            final mine = players.where((p) => p['user_id']?.toString() == _uid).toList();
            final me = mine.isEmpty ? null : mine.first;
            final ready = me?['is_ready'] == true;
            final isHost = me?['is_host'] == true;
            final lobbyOpen = room['status'] == 'lobby';
            final canStart = lobbyOpen && players.length >= 2 && players.every((p) => p['is_ready'] == true);
            return Column(children: [
              OutlinedButton.icon(
                onPressed: _busy || me == null || !lobbyOpen ? null : () => _setReady(!ready),
                icon: Icon(ready ? Icons.hourglass_bottom_rounded : Icons.check_circle_outline),
                label: Text(ready ? 'لغو آمادگی' : 'من آماده‌ام'),
              ),
              if (!lobbyOpen) ...[
                const SizedBox(height: 10),
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: _busy ? null : () => _resumeMatch(id),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('بازگشت به مسابقه آنلاین'),
                )),
              ] else if (isHost) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy || !canStart ? null : () => _startMatch(id),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(canStart ? 'شروع مسابقه آنلاین' : 'در انتظار آمادگی حداقل دو بازیکن'),
                  ),
                ),
              ] else
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('پس از آماده‌شدن همهٔ بازیکنان، میزبان مسابقه را شروع می‌کند.',
                    textAlign: TextAlign.center),
                ),
            ]);
          }),
          const SizedBox(height:8),
          const Text('وضعیت بازیکنان به‌صورت زنده به‌روزرسانی می‌شود.',textAlign:TextAlign.center),
          if(snapshot.hasError)const Text('اتصال زنده قطع شده؛ صفحه را دوباره باز کن.',style:TextStyle(color:Colors.orange)),
          if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),
        ]);
      },
    );
  }

  Map<String, dynamic>? _playerAtSeat(
    List<Map<String, dynamic>> players,
    int seat,
  ) {
    for (final player in players) {
      if ((player['seat'] as num).toInt() == seat) return player;
    }
    return null;
  }

  Widget _seatCard(Map<String, dynamic>? player, int seat) {
    const colors = [Color(0xffe94b61), Color(0xff368be8), Color(0xffefb82f), Color(0xff21a886)];
    final userId = player?['user_id']?.toString();
    if (userId == null) {
      return Card(child: ListTile(
        leading: CircleAvatar(backgroundColor: colors[seat], child: const Icon(Icons.person_add_alt_1, color: Colors.white)),
        title: const Text('جای خالی', style: TextStyle(fontWeight: FontWeight.w800)),
        subtitle: const Text('منتظر پیوستن بازیکن'),
        trailing: Text(['قرمز', 'آبی', 'زرد', 'سبز'][seat]),
      ));
    }
    return FutureBuilder<Map<String, dynamic>?>(
      future: _profileFor(userId),
      builder: (context, snapshot) {
        final profile = snapshot.data;
        final name = (profile?['display_name'] ?? profile?['username'] ?? 'بازیکن ${seat + 1}').toString();
        final avatar = (profile?['avatar_url'] ?? '').toString();
        final initial = name.trim().isEmpty ? '?' : name.trim().characters.first;
        return Card(child: ListTile(
          leading: CircleAvatar(
            backgroundColor: colors[seat],
            backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
            child: avatar.isEmpty ? Text(initial, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)) : null,
          ),
          title: Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(player?['is_ready'] == true ? 'آماده' : 'در انتظار آمادگی'),
          trailing: Text(['قرمز', 'آبی', 'زرد', 'سبز'][seat]),
        ));
      },
    );
  }
}
