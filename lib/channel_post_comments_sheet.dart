import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ChannelPostCommentsSheet extends StatefulWidget {
  final String conversationId;
  final String postId;
  final bool canComment;
  final bool canDeleteAny;
  const ChannelPostCommentsSheet({
    super.key,
    required this.conversationId,
    required this.postId,
    required this.canComment,
    required this.canDeleteAny,
  });

  @override
  State<ChannelPostCommentsSheet> createState() => _ChannelPostCommentsSheetState();
}

class _ChannelPostCommentsSheetState extends State<ChannelPostCommentsSheet> {
  final _db = Supabase.instance.client;
  final _controller = TextEditingController();
  final _focus = FocusNode();
  List<Map<String,dynamic>> _comments = [];
  Map<String,Map<String,dynamic>> _profiles = {};
  bool _loading = true;
  bool _sending = false;
  String? _editingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _load() async {
    try {
      final rows = await _db.from('channel_post_comments')
          .select('id,user_id,body,created_at,edited_at,deleted_at')
          .eq('conversation_id', widget.conversationId)
          .eq('post_id', widget.postId)
          .order('created_at', ascending: true);
      final comments = List<Map<String,dynamic>>.from(rows as List);
      final ids = comments.map((e) => e['user_id'].toString()).toSet().toList();
      final profileRows = ids.isEmpty ? <Map<String,dynamic>>[] :
        List<Map<String,dynamic>>.from(await _db.from('profiles')
          .select('id,display_name,username,avatar_url,is_verified').inFilter('id', ids));
      if (!mounted) return;
      setState(() {
        _comments = comments;
        _profiles = {for (final p in profileRows) p['id'].toString(): p};
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
      _message('دیدگاه‌ها بارگذاری نشدند: $e');
    }
  }

  Future<void> _send() async {
    final body = _controller.text.trim();
    if (body.isEmpty || _sending) return;
    if (!widget.canComment) {
      _message('طبق تنظیمات کانال اجازه ثبت دیدگاه ندارید.');
      return;
    }
    final uid = _db.auth.currentUser?.id;
    if (uid == null) {
      _message('برای ثبت دیدگاه ابتدا وارد حساب شوید.');
      return;
    }
    setState(() => _sending = true);
    try {
      if (_editingId == null) {
        await _db.from('channel_post_comments').insert({
          'conversation_id': widget.conversationId,
          'post_id': widget.postId,
          'user_id': uid,
          'body': body,
        });
      } else {
        await _db.from('channel_post_comments').update({
          'body': body,
          'edited_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', _editingId!);
      }
      _controller.clear();
      _editingId = null;
      await _load();
    } catch (e) {
      _message('ثبت دیدگاه انجام نشد: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(Map<String,dynamic> comment) async {
    final uid = _db.auth.currentUser?.id;
    final own = comment['user_id']?.toString() == uid;
    if (!own && !widget.canDeleteAny) {
      _message('اجازه حذف این دیدگاه را ندارید.');
      return;
    }
    try {
      await _db.from('channel_post_comments').delete().eq('id', comment['id']);
      await _load();
    } catch (e) {
      _message('حذف دیدگاه انجام نشد: $e');
    }
  }

  void _edit(Map<String,dynamic> comment) {
    _editingId = comment['id'].toString();
    _controller.text = comment['body']?.toString() ?? '';
    _focus.requestFocus();
    setState(() {});
  }

  String _date(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    final h = date.hour.toString().padLeft(2,'0');
    final m = date.minute.toString().padLeft(2,'0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final uid = _db.auth.currentUser?.id;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .78,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: Row(children: [
                const Icon(Icons.mode_comment_outlined),
                const SizedBox(width: 9),
                Expanded(child: Text('دیدگاه‌های پست • ${_comments.length}',
                  style: const TextStyle(fontSize: 17,fontWeight: FontWeight.w900))),
                IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
              ]),
            ),
            Divider(height: 1,color: scheme.outlineVariant),
            Expanded(
              child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _comments.isEmpty
                  ? const Center(child: Text('هنوز دیدگاهی ثبت نشده است.'))
                  : ListView.separated(
                      padding: const EdgeInsets.all(14),
                      itemCount: _comments.length,
                      separatorBuilder: (_,__) => const SizedBox(height: 8),
                      itemBuilder: (context,index) {
                        final c = _comments[index];
                        final profile = _profiles[c['user_id']?.toString()] ?? <String,dynamic>{};
                        final avatar = (profile['avatar_url'] ?? '').toString();
                        final own = c['user_id']?.toString() == uid;
                        final deleted = c['deleted_at'] != null;
                        final name = (profile['display_name'] ?? profile['username'] ?? 'کاربر').toString();
                        return Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(alpha:.55),
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start,children: [
                            CircleAvatar(radius: 17,backgroundImage: avatar.isEmpty?null:NetworkImage(avatar),
                              child: avatar.isEmpty?const Icon(Icons.person_outline_rounded,size:17):null),
                            const SizedBox(width: 9),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
                              Row(children: [
                                Expanded(child: Text(name,style: const TextStyle(fontWeight: FontWeight.w800))),
                                Text(_date(c['created_at']),style: TextStyle(fontSize:11,color:scheme.onSurfaceVariant)),
                              ]),
                              const SizedBox(height: 4),
                              Text(deleted?'این دیدگاه حذف شده است.':c['body']?.toString() ?? '',
                                style: TextStyle(color: deleted?scheme.onSurfaceVariant:scheme.onSurface)),
                              if(c['edited_at']!=null && !deleted)
                                Padding(padding: const EdgeInsets.only(top:3),child: Text('ویرایش‌شده',
                                  style: TextStyle(fontSize:10,color:scheme.onSurfaceVariant))),
                            ])),
                            if(!deleted && (own || widget.canDeleteAny))
                              PopupMenuButton<String>(
                                tooltip: 'مدیریت دیدگاه',
                                onSelected: (v) => v=='edit' && own ? _edit(c) : _delete(c),
                                itemBuilder: (_) => [
                                  if(own) const PopupMenuItem(value:'edit',child:Text('ویرایش')),
                                  const PopupMenuItem(value:'delete',child:Text('حذف')),
                                ],
                              ),
                          ]),
                        );
                      },
                    ),
            ),
            if (!widget.canComment)
              Padding(padding: const EdgeInsets.fromLTRB(16,8,16,12),
                child: Text('دیدگاه‌ها فقط برای خواندن فعال‌اند؛ ثبت دیدگاه در تنظیمات کانال محدود شده است.',
                  style: TextStyle(fontSize:12,color:scheme.onSurfaceVariant))),
            Padding(
              padding: EdgeInsets.fromLTRB(12,8,12,12+MediaQuery.viewInsetsOf(context).bottom),
              child: Row(children: [
                Expanded(child: TextField(
                  controller: _controller,focusNode:_focus,minLines:1,maxLines:4,
                  enabled: widget.canComment && !_sending,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: _editingId==null?'نوشتن دیدگاه…':'ویرایش دیدگاه…',
                    filled:true,fillColor:scheme.surfaceContainerHighest,
                    border:OutlineInputBorder(borderRadius:BorderRadius.circular(22),borderSide:BorderSide.none),
                    contentPadding:const EdgeInsets.symmetric(horizontal:16,vertical:12),
                  ),
                )),
                const SizedBox(width:8),
                IconButton.filled(
                  onPressed: widget.canComment && !_sending ? _send : null,
                  icon: _sending ? const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2))
                    : Icon(_editingId==null?Icons.send_rounded:Icons.check_rounded),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
