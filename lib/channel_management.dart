import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'polish_widgets.dart';

class ConversationInvitePage extends StatefulWidget {
  final String conversationId, title, type;
  const ConversationInvitePage({super.key, required this.conversationId, required this.title, required this.type});
  @override State<ConversationInvitePage> createState()=>_ConversationInvitePageState();
}
class _ConversationInvitePageState extends State<ConversationInvitePage>{
  final db=Supabase.instance.client; String? code; bool loading=true,busy=false,requiresApproval=false,groupRequiresApproval=false; int maxUses=0,expirationDays=0;
  bool get channel=>widget.type=='channel';
  String get link=>code==null?'':'https://bkbdcqequyvubjmrbpqo.supabase.co/functions/v1/invite-redirect?code=${Uri.encodeComponent(code!)}';
  void toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> load()async{try{final r=await db.from('conversations').select('invite_code,join_approval').eq('id',widget.conversationId).maybeSingle();if(mounted)setState((){code=(r?['invite_code']??'').toString().trim().isEmpty?null:r!['invite_code'].toString();groupRequiresApproval=r?['join_approval']==true;requiresApproval=groupRequiresApproval;loading=false;});}catch(_){if(mounted)setState(()=>loading=false);}}
  Future<void> make()async{if(busy)return;setState(()=>busy=true);try{final r=await db.rpc('create_conversation_invite',params:{'p_conversation_id':widget.conversationId,'p_max_uses':maxUses,'p_expires_at':expirationDays==0?null:DateTime.now().toUtc().add(Duration(days:expirationDays)).toIso8601String(),'p_requires_approval':(requiresApproval || groupRequiresApproval)});if(mounted)setState(()=>code=r.toString());toast('لینک ${channel?'کانال':'گروه'} ساخته شد.');}catch(e){toast('ساخت لینک ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> revoke()async{if(code==null||busy)return;setState(()=>busy=true);try{await db.rpc('revoke_conversation_invite',params:{'p_conversation_id':widget.conversationId});if(mounted)setState(()=>code=null);toast('لینک باطل شد.');}catch(e){toast('باطل کردن لینک ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> copy(String s)async{await Clipboard.setData(ClipboardData(text:s));toast('کپی شد.');}
  Future<void> share()async{if(link.isNotEmpty)await Share.share('${widget.title}\n${channel?'لینک کانال':'لینک گروه'}:\n$link\nکد: $code');}
  @override void initState(){super.initState();load();}
  @override Widget build(BuildContext context){if(loading)return Scaffold(appBar:AppBar(title:Text(channel?'لینک کانال':'لینک گروه')),body:const AppSkeletonList(count: 5));return Scaffold(appBar:AppBar(title:Text(channel?'لینک کانال':'لینک گروه')),body:ListView(padding:const EdgeInsets.all(16),children:[Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(children:[Icon(channel?Icons.campaign_rounded:Icons.groups_rounded,size:48,color:Theme.of(context).colorScheme.primary),const SizedBox(height:10),Text(widget.title,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900)),const SizedBox(height:5),Text(channel?'لینک دعوت کانال':'لینک دعوت گروه')])),),const SizedBox(height:12),Card(child:Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:8),child:Column(children:[
  ListTile(contentPadding:EdgeInsets.zero,title:const Text('محدودیت تعداد استفاده'),subtitle:const Text('تعداد دفعات قابل استفاده از لینک'),trailing:DropdownButton<int>(value:maxUses,items:const [DropdownMenuItem(value:0,child:Text('نامحدود')),DropdownMenuItem(value:1,child:Text('۱ بار')),DropdownMenuItem(value:10,child:Text('۱۰ بار')),DropdownMenuItem(value:50,child:Text('۵۰ بار'))],onChanged:busy?null:(v)=>setState(()=>maxUses=v??0))),
  const Divider(height:1),
  ListTile(contentPadding:EdgeInsets.zero,title:const Text('انقضای لینک'),subtitle:const Text('بعد از این زمان لینک دیگر معتبر نیست'),trailing:DropdownButton<int>(value:expirationDays,items:const [DropdownMenuItem(value:0,child:Text('بدون انقضا')),DropdownMenuItem(value:1,child:Text('۱ روز')),DropdownMenuItem(value:7,child:Text('۷ روز')),DropdownMenuItem(value:30,child:Text('۳۰ روز'))],onChanged:busy?null:(v)=>setState(()=>expirationDays=v??0))),
]))),
if(!channel)Card(child:SwitchListTile(secondary:const Icon(Icons.verified_user_rounded),title:const Text('عضویت با تأیید مدیر'),subtitle:const Text('اگر این گزینه یا تنظیم تأیید عضویت گروه فعال باشد، درخواست باید توسط مدیر تأیید شود. برای اعمال روی لینک موجود، لینک جدید بسازید.'),value:requiresApproval || groupRequiresApproval,onChanged:(busy || groupRequiresApproval)?null:(v)=>setState(()=>requiresApproval=v))),if(code==null)Card(child:ListTile(leading:const Icon(Icons.link_off),title:Text('لینک ${channel?'کانال':'گروه'} وجود ندارد'),subtitle:const Text('لینک جدید بسازید.'),trailing:FilledButton(onPressed:busy?null:make,child:const Text('ساخت')))),if(code!=null)...[Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[QrImageView(data:link,size:190,backgroundColor:Colors.white),const SizedBox(height:8),const Text('اسکن کنید تا لینک دعوت باز شود.',textAlign:TextAlign.center)]))),Card(child:ListTile(leading:const Icon(Icons.link),title:const Text('لینک دعوت'),subtitle:SelectableText(link),trailing:IconButton(onPressed:()=>copy(link),icon:const Icon(Icons.copy)))),Card(child:ListTile(leading:const Icon(Icons.key),title:const Text('کد دعوت'),subtitle:SelectableText(code!),trailing:IconButton(onPressed:()=>copy(code!),icon:const Icon(Icons.copy)))),FilledButton.icon(onPressed:busy?null:share,icon:const Icon(Icons.share),label:const Text('اشتراک‌گذاری')),OutlinedButton.icon(onPressed:busy?null:make,icon:const Icon(Icons.autorenew),label:const Text('ساخت لینک جدید')),TextButton.icon(onPressed:busy?null:revoke,icon:const Icon(Icons.link_off),label:const Text('باطل کردن لینک'))],if(busy)const Padding(padding:EdgeInsets.all(16),child:Center(child:CircularProgressIndicator()))]));}
}

class ChannelManagementPage extends StatefulWidget{
  final String conversationId,title;
  const ChannelManagementPage({super.key,required this.conversationId,required this.title});
  @override State<ChannelManagementPage> createState()=>_ChannelManagementPageState();
}
class _ChannelManagementPageState extends State<ChannelManagementPage>{
  final db=Supabase.instance.client; Map<String,dynamic>? c; List<Map<String,dynamic>> subscribers=[]; List<Map<String,dynamic>> channelAdmins=[]; bool loading=true,busy=false,canManage=false; String? loadError;
  bool get owner=>c!=null&&c!['created_by']?.toString().isEmpty==false&&c!['created_by'].toString()==db.auth.currentUser?.id;
  void toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> load() async {
    try {
      final uid = db.auth.currentUser?.id;
      // Fetch independent channel data together so opening management does not
      // wait for each Supabase round-trip in sequence.
      final results = await Future.wait<dynamic>([
        db.from('conversations')
            .select('id,type,title,description,avatar_url,created_by,username,is_public,join_approval,only_admins_can_post,only_admins_can_add,allow_reactions,auto_delete_seconds')
            .eq('id', widget.conversationId).single(),
        uid == null ? Future<dynamic>.value(null) : db.from('conversation_members')
            .select('role').eq('conversation_id', widget.conversationId)
            .eq('user_id', uid).maybeSingle(),
        db.from('conversation_members').select('user_id,role,joined_at')
            .eq('conversation_id', widget.conversationId).order('joined_at'),
        db.from('conversation_admins').select('user_id,role')
            .eq('conversation_id', widget.conversationId),
        uid == null ? Future<dynamic>.value(null) : db.from('conversation_admins')
            .select('role').eq('conversation_id', widget.conversationId)
            .eq('user_id', uid).maybeSingle(),
      ]);
      final r = Map<String, dynamic>.from(results[0] as Map);
      if (r['type']?.toString() != 'channel') {
        throw Exception('این شناسه مربوط به کانال نیست؛ برای گروه از مدیریت گروه استفاده کنید.');
      }
      final membership = results[1] as Map?;
      final role = membership?['role']?.toString();
      final memberAdmin = role == 'admin' || role == 'owner';
      final isOwner = uid != null && r['created_by']?.toString() == uid;
      final adminMembership = results[4] as Map?;
      final adminRole = adminMembership?['role']?.toString();
      // A row in conversation_admins is not enough: only privileged roles
      // may open management controls.
      final adminRecord = adminRole == 'admin' || adminRole == 'owner';
      final loadedMembers = List<Map<String, dynamic>>.from(results[2] as List);
      final loadedAdmins = List<Map<String, dynamic>>.from(results[3] as List);
      if (!mounted) return;
      setState(() {
        c = r;
        subscribers = loadedMembers;
        channelAdmins = loadedAdmins;
        canManage = isOwner || memberAdmin || adminRecord;
        loadError = null;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        loadError = e.toString();
      });
      toast('مدیریت کانال بارگذاری نشد.');
    }
  }
  Future<void> save({String? title,String? description,String? username,bool? public,bool? approval,bool? adminsPost,bool? adminsAdd,bool? reactions,int? autoDeleteSeconds}) async {
    if (!canManage || c == null || busy) return;
    final current = c!;
    setState(() => busy = true);
    try {
      final params = <String, dynamic>{
        'p_conversation_id': widget.conversationId,
        'p_title': title ?? current['title'],
        'p_description': description ?? current['description'],
        'p_avatar_url': current['avatar_url'],
        'p_is_public': public ?? current['is_public'] ?? false,
        'p_username': username ?? current['username'],
        'p_join_approval': approval ?? current['join_approval'] ?? false,
        'p_only_admins_can_post': adminsPost ?? current['only_admins_can_post'] ?? true,
        'p_only_admins_can_add': adminsAdd ?? current['only_admins_can_add'] ?? false,
        'p_auto_delete_seconds': autoDeleteSeconds ?? current['auto_delete_seconds'] ?? 0,
        'p_allow_reactions': reactions ?? current['allow_reactions'] ?? true,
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
      if (!verified) throw StateError('تنظیمات تازه کانال از سرور تأیید نشد.');
      if (mounted) setState(() => c = {...current, ...persisted});
      await load();
      toast('تنظیمات کانال ذخیره و از سرور تأیید شد.');
    } catch (e) {
      toast('ذخیره تنظیمات کانال ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  Future<void> changeAvatar()async{if(!canManage||busy||c==null)return;final source=await showModalBottomSheet<ImageSource>(context:context,builder:(s)=>SafeArea(child:Wrap(children:[ListTile(leading:const Icon(Icons.photo_library_rounded),title:const Text('انتخاب از گالری'),onTap:()=>Navigator.pop(s,ImageSource.gallery)),ListTile(leading:const Icon(Icons.camera_alt_rounded),title:const Text('دوربین'),onTap:()=>Navigator.pop(s,ImageSource.camera))])));if(source==null)return;final file=await ImagePicker().pickImage(source:source,imageQuality:85,maxWidth:1200);if(file==null)return;setState(()=>busy=true);try{final bytes=await file.readAsBytes();final path='channels/${widget.conversationId}/avatar-${DateTime.now().millisecondsSinceEpoch}.jpg';await db.storage.from('avatars').uploadBinary(path,bytes,fileOptions:const FileOptions(upsert:true,contentType:'image/jpeg'));final url=db.storage.from('avatars').getPublicUrl(path);final x=c!;await db.rpc('update_group_settings',params:{'p_conversation_id':widget.conversationId,'p_title':x['title'],'p_description':x['description'],'p_avatar_url':url,'p_is_public':x['is_public']??false,'p_username':x['username'],'p_join_approval':x['join_approval']??false,'p_only_admins_can_post':x['only_admins_can_post']??true,'p_only_admins_can_add':x['only_admins_can_add']??false,'p_auto_delete_seconds':x['auto_delete_seconds']??0,'p_allow_reactions':x['allow_reactions']??true});
      final persistedAvatar=await db.from('conversations').select('avatar_url').eq('id',widget.conversationId).single();
      if(persistedAvatar['avatar_url']?.toString()!=url)throw StateError('عکس کانال از سرور تأیید نشد.');
      if(mounted)setState(()=>c={...x,...persistedAvatar});
      await load();toast('عکس کانال تغییر کرد و از سرور تأیید شد.');}catch(e){toast('تغییر عکس کانال ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}

  Future<void> removeAvatar() async {
    if (!canManage || busy || c == null) return;
    final oldUrl = (c!['avatar_url'] ?? '').toString().trim();
    if (oldUrl.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('حذف عکس کانال'),
        content: const Text('عکس فعلی کانال حذف شود؟ تصویر پیش‌فرض نمایش داده خواهد شد.'),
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
        throw StateError('حذف عکس کانال از سرور تأیید نشد.');
      }
      if (mounted) setState(() => c = {...c!, ...persistedAvatar});
      final segments = Uri.tryParse(oldUrl)?.pathSegments ?? const <String>[];
      final bucketIndex = segments.indexOf('avatars');
      if (bucketIndex >= 0 && bucketIndex + 1 < segments.length) {
        final objectPath = segments.skip(bucketIndex + 1).join('/');
        try { await db.storage.from('avatars').remove([objectPath]); } catch (_) {}
      }
      await load();
      toast('عکس کانال حذف شد.');
    } catch (e) {
      toast('حذف عکس کانال ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> setSubscriberRole(String userId, String role) async {
    if (!owner || busy || userId == c?['created_by']?.toString()) return;
    setState(() => busy = true);
    try {
      await db.rpc('set_channel_member_role', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': userId,
        'p_role': role,
      });
      await load();
      toast(role == 'admin' ? 'کاربر به مدیر کانال ارتقا یافت.' : 'دسترسی مدیریت کاربر برداشته شد.');
    } catch (e) {
      toast('تغییر نقش مدیر ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> removeSubscriber(String userId) async {
    if (!canManage || busy || userId == c?['created_by']?.toString()) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('حذف مشترک'),
        content: const Text('این کاربر از کانال حذف شود؟ برای عضویت دوباره باید از لینک دعوت یا مدیر کانال اقدام کند.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('انصراف')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialog).colorScheme.error),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('حذف از کانال'),
          ),
        ],
      ),
    ) ?? false;
    if (!confirmed || !mounted) return;
    setState(() => busy = true);
    try {
      await db.rpc('remove_channel_subscriber', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': userId,
      });
      await load();
      toast('مشترک از کانال حذف شد.');
    } catch (e) {
      toast('حذف مشترک ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addSubscribers() async {
    if (!canManage || busy) return;
    final actor = db.auth.currentUser?.id;
    if (actor == null) { toast('برای افزودن مشترک باید وارد حساب شوید.'); return; }
    final existing = subscribers.map((m) => (m['user_id'] ?? '').toString()).toSet();
    final query = TextEditingController();
    final selected = <String>{};
    try {
      final contacts = await db.from('contacts').select('contact_id').eq('user_id', actor);
      final ids = (contacts as List)
          .map((row) => row['contact_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty && id != actor && !existing.contains(id))
          .toSet().toList();
      final people = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await db.from('profiles')
                  .select('id,display_name,username,avatar_url')
                  .inFilter('id', ids).limit(200));
      if (!mounted) return;
      var searchRequest = 0;
      var visiblePeople = List<Map<String, dynamic>>.from(people);
      final chosen = await showDialog<List<String>>(context: context, builder: (dialog) =>
        StatefulBuilder(builder: (dialog, setDialog) {
          final q = query.text.trim().toLowerCase();
          final visible = visiblePeople.where((p) =>
            (p['display_name'] ?? '').toString().toLowerCase().contains(q) ||
            (p['username'] ?? '').toString().toLowerCase().contains(q)).toList();
          return AlertDialog(
            title: const Text('افزودن مشترک به کانال'),
            content: SizedBox(width: 420, height: 420, child: Column(children: [
              TextField(controller: query, onChanged: (value) async {
                final requestId = ++searchRequest;
                final term = value.trim();
                if (term.isEmpty) {
                  setDialog(() {
                    visiblePeople = List<Map<String, dynamic>>.from(people);
                  });
                  return;
                }
                try {
                  final raw = await db.rpc('search_profiles', params: {'search_text': term});
                  final currentIds = subscribers
                      .map((member) => (member['user_id'] ?? '').toString())
                      .toSet();
                  final actorId = db.auth.currentUser?.id;
                  final matches = List<Map<String, dynamic>>.from(raw as List)
                      .where((person) {
                        final id = (person['id'] ?? '').toString();
                        return id.isNotEmpty &&
                            id != actorId &&
                            !existing.contains(id) &&
                            !currentIds.contains(id);
                      })
                      .toList();
                  if (dialog.mounted && requestId == searchRequest) {
                    setDialog(() {
                      visiblePeople = matches;
                    });
                  }
                } catch (_) {
                  if (dialog.mounted && requestId == searchRequest) {
                    final termLower = term.toLowerCase();
                    setDialog(() {
                      visiblePeople = people.where((person) =>
                        (person['display_name'] ?? '').toString().toLowerCase().contains(termLower) ||
                        (person['username'] ?? '').toString().toLowerCase().contains(termLower)).toList();
                    });
                  }
                }
              }, decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'جستجوی مخاطب، نام یا آیدی کاربر',
              )),
              const SizedBox(height: 8),
              Expanded(child: visible.isEmpty ? const Center(child: Text('مخاطبی پیدا نشد.')) :
                ListView.builder(itemCount: visible.length, itemBuilder: (_, i) {
                  final person = visible[i]; final id = person['id'].toString();
                  final avatarUrl = (person['avatar_url'] ?? '').toString();
                  return CheckboxListTile(
                    value: selected.contains(id),
                    onChanged: (value) => setDialog(() {
                      if (value == true) { selected.add(id); } else { selected.remove(id); }
                    }),
                    secondary: CircleAvatar(
                      backgroundImage: avatarUrl.isEmpty ? null : NetworkImage(avatarUrl),
                      child: avatarUrl.isEmpty ? const Icon(Icons.person_outline_rounded) : null),
                    title: Text((person['display_name'] ?? person['username'] ?? 'کاربر').toString()),
                    subtitle: Text((person['username'] ?? '').toString().isEmpty ? '' : '@' + person['username'].toString()),
                  );
                })),
            ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('لغو')),
              FilledButton(onPressed: selected.isEmpty ? null : () => Navigator.pop(dialog, selected.toList()),
                child: Text('افزودن (' + selected.length.toString() + ')')),
            ],
          );
        }));
      if (chosen == null || chosen.isEmpty) return;
      setState(() => busy = true);
      final result = await db.rpc('add_channel_subscribers', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_ids': chosen,
      });
      await load();
      final count = result is num ? result.toInt() : chosen.length;
      toast(count > 0 ? count.toString() + ' مشترک به کانال اضافه شد.' : 'مشترک جدیدی اضافه نشد.');
    } catch (e) {
      toast('افزودن مشترک انجام نشد: ' + e.toString());
    } finally {
      query.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> showSubscribers() async {
    final ids = subscribers
        .map((m) => (m['user_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    List<Map<String, dynamic>> people = [];
    try {
      if (ids.isNotEmpty) {
        people = List<Map<String, dynamic>>.from(
          await db.from('profiles')
              .select('id,display_name,username,avatar_url')
              .inFilter('id', ids),
        );
      }
    } catch (e) {
      toast('فهرست مشترکین بارگذاری نشد: $e');
      return;
    }
    if (!mounted) return;
    final byId = {for (final p in people) p['id'].toString(): p};
    final search = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          final q = search.text.trim().toLowerCase();
          final visible = subscribers.where((m) {
            final id = (m['user_id'] ?? '').toString();
            final p = byId[id] ?? {};
            final name = (p['display_name'] ?? p['username'] ?? 'کاربر').toString().toLowerCase();
            return q.isEmpty || name.contains(q) ||
                (p['username'] ?? '').toString().toLowerCase().contains(q);
          }).toList();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(sheet).height * .72,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('مشترکین کانال · ${subscribers.length}',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 10),
                        TextField(
                          controller: search,
                          onChanged: (_) => setSheet(() {}),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search_rounded),
                            hintText: 'جستجوی نام یا آیدی',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: visible.isEmpty
                        ? const Center(child: Text('مشترکی پیدا نشد.'))
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (context, index) {
                              final member = visible[index];
                              final id = (member['user_id'] ?? '').toString();
                              final person = byId[id] ?? {};
                              final avatar = (person['avatar_url'] ?? '').toString();
                              final isAdmin = channelAdmins.any(
                                (a) => a['user_id']?.toString() == id && a['role'] == 'admin',
                              ) || member['role'] == 'admin';
                              final isOwner = id == c?['created_by']?.toString();
                              final role = isOwner ? 'مالک کانال' : (isAdmin ? 'مدیر کانال' : 'مشترک');
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                                  child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded) : null,
                                ),
                                title: Text((person['display_name'] ?? person['username'] ?? 'کاربر').toString()),
                                subtitle: Text('${(person['username'] ?? '').toString().isEmpty ? '' : '@${person['username']} · '}$role'),
                                trailing: isOwner
                                    ? const Icon(Icons.lock_rounded)
                                    : (canManage
                                        ? PopupMenuButton<String>(
                                            enabled: !busy,
                                            onSelected: (value) {
                                              if (value == 'remove') {
                                                removeSubscriber(id).then((_) {
                                                  if (sheet.mounted) setSheet(() {});
                                                });
                                              } else if (owner) {
                                                setSubscriberRole(id, value).then((_) {
                                                  if (sheet.mounted) setSheet(() {});
                                                });
                                              }
                                            },
                                            itemBuilder: (_) => <PopupMenuEntry<String>>[
                                              if (owner)
                                                PopupMenuItem(
                                                  value: isAdmin ? 'member' : 'admin',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(isAdmin ? Icons.person_rounded : Icons.admin_panel_settings_rounded),
                                                    title: Text(isAdmin ? 'برداشتن مدیریت' : 'مدیر کردن'),
                                                  ),
                                                ),
                                              const PopupMenuItem(
                                                value: 'remove',
                                                child: ListTile(
                                                  contentPadding: EdgeInsets.zero,
                                                  leading: Icon(Icons.person_remove_alt_1_rounded),
                                                  title: Text('حذف از کانال'),
                                                ),
                                              ),
                                            ],
                                          )
                                        : null),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    search.dispose();
  }

  Future<void> edit()async{if(!canManage||c==null)return;final t=TextEditingController(text:'${c!['title']??widget.title}'),d=TextEditingController(text:'${c!['description']??''}'),u=TextEditingController(text:'${c!['username']??''}');await showDialog(context:context,builder:(q)=>AlertDialog(title:const Text('ویرایش کانال'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:t,decoration:const InputDecoration(labelText:'نام کانال')),TextField(controller:u,decoration:const InputDecoration(labelText:'نام کاربری',prefixText:'@')),TextField(controller:d,maxLines:3,decoration:const InputDecoration(labelText:'توضیحات'))]),actions:[TextButton(onPressed:()=>Navigator.pop(q),child:const Text('لغو')),FilledButton(onPressed:(){Navigator.pop(q);save(title:t.text.trim(),description:d.text.trim(),username:u.text.trim().replaceFirst('@',''));},child:const Text('ذخیره'))]));t.dispose();d.dispose();u.dispose();}
  Future<void> delete()async{if(!owner||busy)return;final ok=await showDialog<bool>(context:context,builder:(q)=>AlertDialog(title:const Text('حذف کامل کانال'),content:const Text('کانال و پیام‌های آن برای همه حذف می‌شود.'),actions:[TextButton(onPressed:()=>Navigator.pop(q,false),child:const Text('لغو')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(q).colorScheme.error,foregroundColor:Theme.of(q).colorScheme.onError),onPressed:()=>Navigator.pop(q,true),child:const Text('حذف دائمی'))]))??false;if(!ok)return;setState(()=>busy=true);try{await db.rpc('delete_channel',params:{'p_conversation_id':widget.conversationId});if(mounted)Navigator.pop(context,true);}catch(e){toast('حذف ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}
  @override void initState(){super.initState();load();}
  @override Widget build(BuildContext context){if(loading)return Scaffold(appBar:AppBar(title:const Text('مدیریت کانال')),body:const AppSkeletonList(count: 6));if(c==null)return Scaffold(appBar:AppBar(title:const Text('مدیریت کانال')),body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off_rounded,size:48),const SizedBox(height:12),const Text('اطلاعات کانال بارگذاری نشد. اتصال اینترنت یا دسترسی حساب را بررسی کنید.',textAlign:TextAlign.center),if((loadError??'').isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(loadError!,maxLines:3,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant))),const SizedBox(height:16),FilledButton.icon(onPressed:load,icon:const Icon(Icons.refresh_rounded),label:const Text('تلاش دوباره'))]))));final x=c!;return Scaffold(appBar:AppBar(title:const Text('مدیریت کانال')),body:ListView(padding:const EdgeInsets.all(16),children:[const Text('۱. نمای کلی کانال',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900)),const SizedBox(height:8),Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[GestureDetector(onTap:canManage&&!busy?changeAvatar:null,child:Stack(alignment:Alignment.bottomRight,children:[CircleAvatar(radius:42,backgroundImage:(x['avatar_url']??'').toString().isEmpty?null:NetworkImage(x['avatar_url'].toString()),child:(x['avatar_url']??'').toString().isEmpty?const Icon(Icons.campaign_rounded,size:38):null),if(canManage)Container(padding:const EdgeInsets.all(7),decoration:const BoxDecoration(color:Colors.black54,shape:BoxShape.circle),child:const Icon(Icons.camera_alt_rounded,color:Colors.white,size:16))])),if(canManage&&(x['avatar_url']??'').toString().isNotEmpty)TextButton.icon(onPressed:busy?null:removeAvatar,icon:const Icon(Icons.delete_outline_rounded),label:const Text('حذف عکس کانال')),const SizedBox(height:10),Text('${x['title']??widget.title}',textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:21)),const SizedBox(height:4),Text('${x['username']==null||x['username'].toString().isEmpty?'بدون نام کاربری':'@${x['username']}'} · ${x['is_public']==true?'عمومی':'خصوصی'}'),const SizedBox(height:10),Wrap(alignment:WrapAlignment.center,spacing:8,runSpacing:8,children:[OutlinedButton.icon(onPressed:showSubscribers,icon:const Icon(Icons.people_alt_rounded),label:Text(subscribers.length.toString()+' مشترک')),if(canManage)FilledButton.icon(onPressed:busy?null:addSubscribers,icon:const Icon(Icons.person_add_alt_1_rounded),label:const Text('افزودن مشترک'))])]))),const SizedBox(height:14),const Text('۲. هویت و لینک دعوت',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900)),const SizedBox(height:8),Card(child:Column(children:[ListTile(leading:const Icon(Icons.edit),title:const Text('ویرایش پروفایل کانال'),onTap:canManage?edit:null),const Divider(height:1),ListTile(leading:const Icon(Icons.link),title:const Text('لینک کانال'),subtitle:const Text('ساخت، کپی، اشتراک‌گذاری و باطل کردن'),onTap:canManage?()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ConversationInvitePage(conversationId:widget.conversationId,title:widget.title,type:'channel'))):null)])),const SizedBox(height:14),const Text('۳. دسترسی و انتشار',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900)),const SizedBox(height:8),Card(child:Column(children:[SwitchListTile(title:const Text('ارسال پیام فقط برای مدیران'),subtitle:const Text('روشن: فقط مدیران می‌توانند پست منتشر کنند. خاموش: اعضای مجاز هم می‌توانند.'),value:x['only_admins_can_post']??true,onChanged:canManage&&!busy?(v)=>save(adminsPost:v):null),const Divider(height:1),SwitchListTile(title:const Text('تأیید درخواست عضویت'),subtitle:const Text('روشن: درخواست افراد پیش از عضویت باید تأیید شود.'),value:x['join_approval']??false,onChanged:canManage&&!busy?(v)=>save(approval:v):null),const Divider(height:1),SwitchListTile(title:const Text('افزودن مشترک فقط توسط مدیران'),subtitle:const Text('روشن: فقط مدیران می‌توانند افراد را اضافه کنند.'),value:x['only_admins_can_add']??false,onChanged:canManage&&!busy?(v)=>save(adminsAdd:v):null),const Divider(height:1),SwitchListTile(title:const Text('واکنش به پست‌ها'),subtitle:const Text('امکان واکنش با ایموجی را برای مشترکین فعال یا غیرفعال می‌کند.'),value:x['allow_reactions']??true,onChanged:canManage&&!busy?(v)=>save(reactions:v):null),const Divider(height:1),SwitchListTile(title:const Text('قابل جستجو بودن کانال'),subtitle:const Text('روشن: کانال عمومی و قابل پیدا کردن است. خاموش: کانال خصوصی و فقط با دعوت.'),value:x['is_public']??false,onChanged:canManage&&!busy?(v)=>save(public:v):null),const Divider(height:1),ListTile(title:const Text('حذف خودکار پیام‌ها'),subtitle:const Text('پیام‌های جدید پس از مدت انتخاب‌شده خودکار حذف می‌شوند'),trailing:DropdownButton<int>(value:[0,86400,604800,2592000].contains(int.tryParse('${x['auto_delete_seconds']??0}')??0)?(int.tryParse('${x['auto_delete_seconds']??0}')??0):0,items:const [DropdownMenuItem(value:0,child:Text('خاموش')),DropdownMenuItem(value:86400,child:Text('۱ روز')),DropdownMenuItem(value:604800,child:Text('۷ روز')),DropdownMenuItem(value:2592000,child:Text('۳۰ روز'))],onChanged:canManage&&!busy?(v)=>save(autoDeleteSeconds:v??0):null))])),const SizedBox(height:14),const Text('۴. عملیات مالک',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900)),const SizedBox(height:8),Card(child:ListTile(leading:const Icon(Icons.delete_forever),title:const Text('حذف کامل کانال'),subtitle:const Text('فقط مالک کانال'),onTap:owner?delete:null)),if(busy)const Padding(padding:EdgeInsets.all(16),child:Center(child:CircularProgressIndicator()))]));}
}
