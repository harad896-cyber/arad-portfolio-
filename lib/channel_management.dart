import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'polish_widgets.dart';
import 'conversation_security_service.dart';
import 'conversation_permission_matrix_page.dart';

class ConversationInvitePage extends StatefulWidget {
  final String conversationId, title, type;
  const ConversationInvitePage({super.key, required this.conversationId, required this.title, required this.type});
  @override State<ConversationInvitePage> createState()=>_ConversationInvitePageState();
}

class _ConversationInvitePageState extends State<ConversationInvitePage> {
  final db=Supabase.instance.client;
  String? code;
  String? inviteId;
  bool loading=true,busy=false,requiresApproval=false,groupRequiresApproval=false,activeInviteExists=false,canRevokeInvite=false,canCreateInvite=false;
  int maxUses=0,activeInviteCount=0;
  DateTime? expiresAt;
  bool get channel=>widget.type=='channel';
  String get link=>code==null?'':'https://bkbdcqequyvubjmrbpqo.supabase.co/functions/v1/invite-redirect?code=${Uri.encodeComponent(code!)}';
  void toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}

  Future<void> load({bool ensureInvite = false}) async {
    try {
      final results=await Future.wait<dynamic>([
        db.from('conversations').select('join_approval').eq('id',widget.conversationId).maybeSingle(),
        db.rpc('get_active_conversation_invite',params:{'p_conversation_id':widget.conversationId}),
        ConversationSecurityService(db).loadAccess(widget.conversationId),
        db.rpc('get_channel_subscriber_count', params: {'p_conversation_id': widget.conversationId}),
        () async {
          try {
            return await db.rpc('list_conversation_member_restrictions', params: {'p_conversation_id': widget.conversationId});
          } catch (_) {
            return <Map<String, dynamic>>[];
          }
        }(),
      ]);
      final conversation=results[0] as Map?;
      final invite=results[1] as Map?;
      final access=results[2] as ConversationAccess;
      if(access.type!=widget.type) throw StateError('نوع گفتگو با صفحه دعوت یکسان نیست.');
      if(mounted)setState((){
        canCreateInvite=access.role == 'owner' || access.can('create_invite_link');
        groupRequiresApproval=conversation?['join_approval']==true;
        inviteId=invite?['id']?.toString();
        canRevokeInvite=access.role == 'owner' || invite?['can_revoke']==true;
        activeInviteCount=(invite?['active_count'] as num? ?? 0).toInt();
        requiresApproval=groupRequiresApproval || invite?['requires_approval']==true;
        activeInviteExists=activeInviteCount>0;
        loading=false;
      });
      // Invite tokens are intentionally stored as hashes, so an old raw URL
      // cannot be reconstructed when the page is opened again. Create a fresh
      // one-time-display token on entry (older links remain valid until revoked)
      // so the owner always sees a copyable/shareable URL on this screen.
      if (ensureInvite && canCreateInvite && code == null && mounted) {
        await make(automatic: true);
      }
    } catch(e) {
      if(mounted)setState(()=>loading=false);
      debugPrint('Invite metadata load failed: $e');
    }
  }

  Future<void> _pickExpiry() async {
    final now=DateTime.now();
    final initial=expiresAt ?? now.add(const Duration(days:7));
    final date=await showDatePicker(context:context,initialDate:initial.isBefore(now)?now:initial,firstDate:now,lastDate:now.add(const Duration(days:365)),helpText:'تاریخ انقضای لینک');
    if(date==null || !mounted)return;
    final time=await showTimePicker(context:context,initialTime:TimeOfDay.fromDateTime(initial),helpText:'ساعت انقضای لینک');
    if(time==null || !mounted)return;
    final value=DateTime(date.year,date.month,date.day,time.hour,time.minute);
    if(!value.isAfter(now)){toast('زمان انقضا باید در آینده باشد.');return;}
    setState(()=>expiresAt=value);
  }

  Future<void> make({bool automatic = false}) async {
    if(!canCreateInvite){toast('مجوز ساخت لینک دعوت را ندارید.');return;}
    if(busy)return;
    setState(()=>busy=true);
    try {
      final r=await ConversationSecurityService(db).createInvite(
        widget.conversationId,
        expiresAt: expiresAt,
        maxUses: maxUses == 0 ? null : maxUses,
        approval: requiresApproval || groupRequiresApproval,
      ).timeout(const Duration(seconds: 15));
      final createdToken = (r['token'] ?? '').toString().trim();
      if (!RegExp(r'^[a-f0-9]{64}
      if (!automatic) toast('لینک اختصاصی ${channel?'کانال':'گروه'} ساخته شد.');
    } catch(e) {
      toast('ساخت لینک ناموفق بود: $e');
    } finally {
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> revoke() async {
    if((code==null && !activeInviteExists)||busy)return;
    if(!canRevokeInvite){toast('ابطال لینک فقط برای مدیر یا نقشی با مجوز REVOKE_INVITE_LINK مجاز است.');return;}
    setState(()=>busy=true);
    try {
      if (inviteId != null) await ConversationSecurityService(db).revokeInvite(inviteId!);
      if(mounted)setState(() { code=null; inviteId=null; activeInviteCount=(activeInviteCount-1).clamp(0,999999); activeInviteExists=activeInviteCount>0; });
      await load();
      toast('لینک دعوت در سرور باطل شد.');
    } catch(e) {
      toast('باطل کردن لینک ناموفق بود: $e');
    } finally {
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> revokeAll() async {
    if(!canRevokeInvite || busy || activeInviteCount==0)return;
    setState(()=>busy=true);
    try {
      await db.rpc('revoke_all_conversation_invites',params:{'p_conversation_id':widget.conversationId});
      if(mounted)setState(() { code=null; inviteId=null; activeInviteCount=0; activeInviteExists=false; });
      toast('تمام لینک‌های دعوت فعال باطل شدند.');
    } catch(e) {
      toast('ابطال لینک‌ها ناموفق بود: $e');
    } finally {
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> copy(String value)async{await Clipboard.setData(ClipboardData(text:value));toast('کپی شد.');}
  Future<void> share()async{if(link.isNotEmpty)await Share.share('${widget.title}\n${channel?'لینک دعوت کانال':'لینک دعوت گروه'}:\n$link');}
  @override void initState(){super.initState();load(ensureInvite: true);}

  @override Widget build(BuildContext context) {
    final localExpiry=expiresAt==null?'بدون انقضا':'${expiresAt!.year}/${expiresAt!.month.toString().padLeft(2,'0')}/${expiresAt!.day.toString().padLeft(2,'0')} • ${expiresAt!.hour.toString().padLeft(2,'0')}:${expiresAt!.minute.toString().padLeft(2,'0')}';
    if(loading)return Scaffold(appBar:AppBar(title:Text(channel?'لینک کانال':'لینک گروه')),body:const AppSkeletonList(count:5));
    return Scaffold(
      appBar:AppBar(title:Text(channel?'لینک دعوت کانال':'لینک دعوت گروه')),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(children:[
          Icon(channel?Icons.campaign_rounded:Icons.groups_rounded,size:48,color:Theme.of(context).colorScheme.primary),
          const SizedBox(height:10),Text(widget.title,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900)),
          const SizedBox(height:5),Text(channel?'دعوت امن برای عضویت در کانال':'دعوت امن برای عضویت در گروه'),
        ]))),
        const SizedBox(height:12),
        Card(child:Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:8),child:Column(children:[
          ListTile(contentPadding:EdgeInsets.zero,title:const Text('حداکثر تعداد استفاده'),subtitle:const Text('پس از رسیدن به این تعداد، لینک خودکار نامعتبر می‌شود.'),
            trailing:DropdownButton<int>(value:maxUses,items:const [
              DropdownMenuItem(value:0,child:Text('نامحدود')),DropdownMenuItem(value:1,child:Text('۱ بار')),
              DropdownMenuItem(value:10,child:Text('۱۰ بار')),DropdownMenuItem(value:50,child:Text('۵۰ بار')),
            ],onChanged:busy?null:(v)=>setState(()=>maxUses=v??0))),
          const Divider(height:1),
          ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.schedule_rounded),title:const Text('تاریخ و ساعت انقضا'),
            subtitle:Text(localExpiry),trailing:TextButton(onPressed:busy?null:_pickExpiry,child:Text(expiresAt==null?'انتخاب':'تغییر'))),
          if(expiresAt!=null)Align(alignment:AlignmentDirectional.centerEnd,child:TextButton(onPressed:busy?null:()=>setState(()=>expiresAt=null),child:const Text('حذف زمان انقضا'))),
        ]))),
        if(canCreateInvite) Card(child:SwitchListTile(secondary:const Icon(Icons.verified_user_rounded),title:const Text('نیاز به تأیید مدیر'),
          subtitle:const Text('درخواست عضویت تا زمان تأیید مدیر در حالت انتظار می‌ماند.'),
          value:requiresApproval || groupRequiresApproval,onChanged:(busy || groupRequiresApproval)?null:(v)=>setState(()=>requiresApproval=v))),
        if(code==null && (canCreateInvite || canRevokeInvite))...[
          if(activeInviteExists)Card(child:ListTile(leading:const Icon(Icons.info_outline_rounded),title:const Text('یک لینک فعال وجود دارد'),
            subtitle:const Text('به دلیل ذخیره‌نشدن متن خام توکن، لینک قبلی دوباره نمایش داده نمی‌شود. لینک‌های قبلی تا زمان ابطال توسط مدیر معتبر می‌مانند.'))),
          if(canCreateInvite)
            Card(child:ListTile(leading:const Icon(Icons.link_rounded),title:Text(activeInviteExists?'ساخت لینک تازه':'هنوز لینک فعالی وجود ندارد'),
              subtitle:const Text('توکن تصادفی ۲۵۶ بیتی ساخته و فقط هش آن در پایگاه داده نگهداری می‌شود.'),
              trailing:FilledButton(onPressed:busy?null:make,child:Text(activeInviteExists?'ساخت تازه':'ساخت لینک')))),
        ],
        if(code!=null)...[
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
            QrImageView(data:link,size:190,backgroundColor:Colors.white),const SizedBox(height:8),
            const Text('این لینک را فقط با افراد موردنظر به اشتراک بگذارید.',textAlign:TextAlign.center),
          ]))),
          Card(child:ListTile(leading:const Icon(Icons.link),title:const Text('لینک دعوت'),subtitle:SelectableText(link),
            trailing:IconButton(onPressed:()=>copy(link),icon:const Icon(Icons.copy)))),
          FilledButton.icon(onPressed:busy?null:share,icon:const Icon(Icons.share),label:const Text('اشتراک‌گذاری لینک')),
          OutlinedButton.icon(onPressed:busy?null:make,icon:const Icon(Icons.autorenew),label:const Text('ساخت لینک جدید')),
        ],
        if((activeInviteExists || code!=null) && canRevokeInvite)TextButton.icon(onPressed:busy?null:revoke,icon:const Icon(Icons.link_off_rounded),label:const Text('باطل‌کردن این لینک')),
        if(activeInviteCount>1 && canRevokeInvite)OutlinedButton.icon(onPressed:busy?null:revokeAll,icon:const Icon(Icons.link_off_rounded),label:Text('ابطال همه لینک‌های فعال ($activeInviteCount)')),
        if(busy)const Padding(padding:EdgeInsets.all(16),child:Center(child:CircularProgressIndicator())),
      ]),
    );
  }
}

class ChannelManagementPage extends StatefulWidget{
  final String conversationId,title;
  const ChannelManagementPage({super.key,required this.conversationId,required this.title});
  @override State<ChannelManagementPage> createState()=>_ChannelManagementPageState();
}
class _ChannelManagementPageState extends State<ChannelManagementPage>{
  final db=Supabase.instance.client; Map<String,dynamic>? c; List<Map<String,dynamic>> subscribers=[]; List<Map<String,dynamic>> channelAdmins=[]; int subscriberCount=0; bool loading=true,busy=false,canManage=false,canEditChannel=false,canAddSubscribers=false,canRemoveSubscribers=false,canMuteSubscribers=false; String? loadError; int _managementTab=0;
  Map<String, Map<String, dynamic>> memberRestrictions = {};
  bool get owner=>c!=null&&c!['created_by']?.toString().isEmpty==false&&c!['created_by'].toString()==db.auth.currentUser?.id;
  String _roleFor(Map<String, dynamic> member) {
    final id = member['user_id']?.toString() ?? '';
    if (id.isEmpty) return 'subscriber';
    if (id == c?['created_by']?.toString()) return 'owner';
    final adminRows = channelAdmins.where((row) => row['user_id']?.toString() == id).toList();
    final role = (adminRows.isEmpty ? null : adminRows.first['role'])?.toString()
        ?? member['role']?.toString();
    if (role == 'owner') return 'owner';
    if (role == 'admin') return 'admin';
    if (role == 'publisher') return 'publisher';
    if (role == 'moderator') return 'moderator';
    return 'subscriber';
  }
  int get _subscriberCount => subscribers.where((m) => _roleFor(m) == 'subscriber').length;
  int get _adminCount => subscribers.where((m) => _roleFor(m) == 'admin').length;
  int get _publisherCount => subscribers.where((m) => _roleFor(m) == 'publisher').length;
  int get _moderatorCount => subscribers.where((m) => _roleFor(m) == 'moderator').length;
  void toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> load() async {
    if (mounted) setState(() { loading = true; loadError = null; });
    final conversationId = widget.conversationId;
    final uid = db.auth.currentUser?.id;
    try {
      // The conversation row is the minimum required to render the page.
      // Optional lists/counts must never prevent the owner's controls from opening.
      final row = await db.from('conversations')
          .select('id,type,title,description,avatar_url,created_by,username,is_public,join_approval,only_admins_can_post,only_admins_can_add,allow_reactions,auto_delete_seconds,channel_mode,channel_id,external_mapping_enabled,channel_signature_enabled,pinned_message_id,group_protect_content')
          .eq('id', conversationId).single()
          .timeout(const Duration(seconds: 8));
      final r = Map<String, dynamic>.from(row);
      if (r['type']?.toString() != 'channel') {
        throw StateError('این شناسه مربوط به کانال نیست؛ برای گروه از مدیریت گروه استفاده کنید.');
      }
      final isOwner = r['created_by']?.toString() == uid;

      // Resolve server permissions, but do not make a verified owner wait for
      // an unrelated/slow permission RPC merely to render the management page.
      ConversationAccess? access;
      if (!isOwner) {
        access = await ConversationSecurityService(db).loadAccess(conversationId)
            .timeout(const Duration(seconds: 7));
        if (access.type != 'channel') throw StateError('این صفحه فقط برای کانال است.');
      }

      Future<List<Map<String, dynamic>>> readRows(Future<dynamic> request, String label) async {
        try {
          final value = await request.timeout(const Duration(seconds: 7));
          if (value is List) return List<Map<String, dynamic>>.from(value);
        } catch (error) {
          debugPrint('$label unavailable: $error');
        }
        return <Map<String, dynamic>>[];
      }

      final results = await Future.wait<dynamic>([
        readRows(
          db.from('conversation_members').select('user_id,role,joined_at')
              .eq('conversation_id', conversationId).order('joined_at'),
          'Channel members',
        ),
        readRows(
          db.from('conversation_admins').select('user_id,role')
              .eq('conversation_id', conversationId),
          'Channel admins',
        ),
        (() async {
          try {
            final value = await db.rpc('get_channel_subscriber_count', params: {
              'p_conversation_id': conversationId,
            }).timeout(const Duration(seconds: 5));
            return (value as num?)?.toInt() ?? 0;
          } catch (error) {
            debugPrint('Channel subscriber count unavailable: $error');
            return null;
          }
        })(),
        readRows(
          db.rpc('list_conversation_member_restrictions', params: {
            'p_conversation_id': conversationId,
          }),
          'Channel member restrictions',
        ),
      ]);

      if (!mounted || widget.conversationId != conversationId) return;
      final loadedMembers = results[0] as List<Map<String, dynamic>>;
      final loadedAdmins = results[1] as List<Map<String, dynamic>>;
      final loadedSubscriberCount = results[2] as int?;
      final loadedRestrictions = results[3] as List<Map<String, dynamic>>;
      final role = access?.role ?? (isOwner ? 'owner' : 'member');
      setState(() {
        c = r;
        subscribers = loadedMembers;
        channelAdmins = loadedAdmins;
        subscriberCount = loadedSubscriberCount ?? loadedMembers.length;
        canManage = isOwner || role == 'admin';
        canEditChannel = isOwner || role == 'admin' || (access?.can('edit_group_info') ?? false);
        canAddSubscribers = isOwner || (access?.can('add_members') ?? false);
        canRemoveSubscribers = isOwner || (access?.can('ban_members') ?? false);
        canMuteSubscribers = isOwner || (access?.can('mute_members') ?? false);
        memberRestrictions = {for (final item in loadedRestrictions) item['user_id'].toString(): item};
        loadError = null;
        loading = false;
      });
    } catch (error) {
      if (!mounted || widget.conversationId != conversationId) return;
      setState(() {
        loading = false;
        loadError = error.toString();
      });
      toast('مدیریت کانال بارگذاری نشد؛ دوباره تلاش کنید.');
      debugPrint('Channel management load failed: $error');
    }
  }
  Future<void> save({String? title,String? description,String? username,bool? public,bool? approval,bool? adminsPost,bool? adminsAdd,bool? reactions,int? autoDeleteSeconds}) async {
    if (!canEditChannel || c == null || busy) return;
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
        'p_only_admins_can_post': true,
        'p_only_admins_can_add': true,
        'p_auto_delete_seconds': autoDeleteSeconds ?? current['auto_delete_seconds'] ?? 0,
        'p_allow_reactions': reactions ?? current['allow_reactions'] ?? true,
      };
      await db.rpc('update_channel_settings', params: params);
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
  Future<void> updateSignatureSetting(bool enabled) async {
    if (!canEditChannel || busy) return;
    setState(() => busy = true);
    try {
      await db.rpc('update_channel_signature_setting', params: {
        'p_conversation_id': widget.conversationId,
        'p_enabled': enabled,
      });
      final persisted = await db.from('conversations')
          .select('channel_signature_enabled')
          .eq('id', widget.conversationId).single();
      if (persisted['channel_signature_enabled'] != enabled) {
        throw StateError('تنظیم امضای کانال از سرور تأیید نشد.');
      }
      if (mounted) setState(() => c = {...?c, ...persisted});
      toast(enabled ? 'امضای مدیران زیر پست‌ها فعال شد.' : 'امضای مدیران غیرفعال شد.');
    } catch (e) {
      toast('تغییر تنظیم امضا ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> updateContentProtection(bool enabled) async {
    if (!canEditChannel || busy) return;
    setState(() => busy = true);
    try {
      await db.rpc('update_channel_protection_setting', params: {
        'p_conversation_id': widget.conversationId,
        'p_enabled': enabled,
      });
      final persisted = await db.from('conversations')
          .select('group_protect_content')
          .eq('id', widget.conversationId).single();
      if (persisted['group_protect_content'] != enabled) {
        throw StateError('تنظیم محافظت محتوا از سرور تأیید نشد.');
      }
      if (mounted) setState(() => c = {...?c, ...persisted});
      toast(enabled
          ? 'محافظت محتوا فعال شد؛ گزینه‌های کپی و اشتراک‌گذاری در برنامه بسته شدند.'
          : 'محافظت محتوا غیرفعال شد.');
    } catch (e) {
      toast('تغییر محافظت محتوا ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> updatePublicationSettings({String? channelId, String? mode, bool? mapping}) async {
    if (!owner || c == null || busy) return;
    final current = c!;
    final nextId = (channelId ?? current['channel_id'] ?? '').toString().trim();
    final nextMode = mode ?? (current['channel_mode'] ?? 'one_way').toString();
    final nextMapping = mapping ?? current['external_mapping_enabled'] == true;
    setState(() => busy = true);
    try {
      await db.rpc('set_channel_publication_settings', params: {
        'p_conversation_id': widget.conversationId,
        'p_channel_id': nextId,
        'p_channel_mode': nextMode,
        'p_external_mapping_enabled': nextMapping,
      });
      final persisted = Map<String, dynamic>.from(await db.from('conversations')
          .select('channel_id,channel_mode,external_mapping_enabled,only_admins_can_post')
          .eq('id', widget.conversationId).single());
      if (persisted['channel_id'] != nextId || persisted['channel_mode'] != nextMode || persisted['external_mapping_enabled'] != nextMapping) {
        throw StateError('تنظیمات انتشار از سرور تأیید نشد.');
      }
      if (mounted) setState(() => c = {...current, ...persisted});
      await load();
      toast('شناسه و شیوه انتشار کانال ذخیره شد.');
    } catch (e) {
      toast('ذخیره تنظیمات انتشار ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editChannelId() async {
    if (!owner || busy) return;
    final controller = TextEditingController(text: (c?['channel_id'] ?? '').toString());
    final value = await showDialog<String>(context: context, builder: (dialog) => AlertDialog(
      title: const Text('شناسه یکتای کانال'),
      content: TextField(controller: controller, autofocus: true, maxLength: 64, textDirection: TextDirection.ltr, autocorrect: false,
        decoration: const InputDecoration(hintText: 'my.channel_01', helperText: '۶ تا ۶۴ کاراکتر؛ فقط a-z، عدد، نقطه و آندرلاین')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(dialog, controller.text.trim()), child: const Text('ذخیره')),
      ],
    ));
    controller.dispose();
    if (value == null) return;
    await updatePublicationSettings(channelId: value);
  }
  Future<void> changeAvatar()async{if(!canEditChannel||busy||c==null)return;final source=await showModalBottomSheet<ImageSource>(context:context,builder:(s)=>SafeArea(child:Wrap(children:[ListTile(leading:const Icon(Icons.photo_library_rounded),title:const Text('انتخاب از گالری'),onTap:()=>Navigator.pop(s,ImageSource.gallery)),ListTile(leading:const Icon(Icons.camera_alt_rounded),title:const Text('دوربین'),onTap:()=>Navigator.pop(s,ImageSource.camera))])));if(source==null)return;final file=await ImagePicker().pickImage(source:source,imageQuality:85,maxWidth:1200);if(file==null)return;setState(()=>busy=true);try{final bytes=await file.readAsBytes();final path='channels/${widget.conversationId}/avatar-${DateTime.now().millisecondsSinceEpoch}.jpg';await db.storage.from('avatars').uploadBinary(path,bytes,fileOptions:const FileOptions(upsert:true,contentType:'image/jpeg'));final url=db.storage.from('avatars').getPublicUrl(path);final x=c!;await db.rpc('update_channel_settings',params:{'p_conversation_id':widget.conversationId,'p_title':x['title'],'p_description':x['description'],'p_avatar_url':url,'p_is_public':x['is_public']??false,'p_username':x['username'],'p_join_approval':x['join_approval']??false,'p_only_admins_can_post':true,'p_only_admins_can_add':true,'p_auto_delete_seconds':x['auto_delete_seconds']??0,'p_allow_reactions':x['allow_reactions']??true});
      final persistedAvatar=await db.from('conversations').select('avatar_url').eq('id',widget.conversationId).single();
      if(persistedAvatar['avatar_url']?.toString()!=url)throw StateError('عکس کانال از سرور تأیید نشد.');
      if(mounted)setState(()=>c={...x,...persistedAvatar});
      await load();toast('عکس کانال تغییر کرد و از سرور تأیید شد.');}catch(e){toast('تغییر عکس کانال ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}

  Future<void> removeAvatar() async {
    if (!canEditChannel || busy || c == null) return;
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

  /// Owner-only bulk manager picker for channels; the owner is never a candidate.
  Future<void> manageChannelAdmins() async {
    if (!owner || busy || c == null) return;
    final ownerId = c?['created_by']?.toString();
    final candidates = subscribers.where((m) => m['user_id']?.toString() != ownerId).toList();
    final candidateIds = candidates.map((m) => m['user_id'].toString()).toSet().toList();
    final profileRows = candidateIds.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await db.from('profiles')
          .select('id,display_name,username,avatar_url').inFilter('id', candidateIds));
    final profilesById = {for (final p in profileRows) p['id'].toString(): p};
    final selected = <String>{
      for (final member in candidates)
        if (_roleFor(member) == 'admin') member['user_id'].toString(),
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
                      const Text('انتخاب مدیران کانال', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text('مشترکان موردنظر را تیک بزنید. مالک کانال قابل تغییر نیست؛ برداشتن تیک، دسترسی مدیریت را لغو می‌کند.',
                        style: TextStyle(color: Theme.of(sheet).colorScheme.onSurfaceVariant, fontSize: 12)),
                      const SizedBox(height: 8),
                      Text('مدیر انتخاب‌شده: ${selected.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: candidates.isEmpty
                    ? const Center(child: Text('هنوز مشترکی برای تعیین مدیریت وجود ندارد.'))
                    : ListView.builder(
                        itemCount: candidates.length,
                        itemBuilder: (context, index) {
                          final member = candidates[index];
                          final id = member['user_id'].toString();
                          final role = _roleFor(member);
                          return CheckboxListTile(
                            value: selected.contains(id),
                            onChanged: busy ? null : (value) => setSheet(() {
                              if (value == true) {
                                selected.add(id);
                              } else {
                                selected.remove(id);
                              }
                            }),
                            secondary: CircleAvatar(
                              backgroundImage: (profilesById[id]?['avatar_url'] ?? '').toString().isEmpty
                                  ? null : NetworkImage(profilesById[id]!['avatar_url'].toString()),
                              child: (profilesById[id]?['avatar_url'] ?? '').toString().isEmpty
                                  ? Icon(role == 'admin' ? Icons.admin_panel_settings_rounded : Icons.person_outline_rounded)
                                  : null,
                            ),
                            title: Text((profilesById[id]?['display_name'] ?? profilesById[id]?['username'] ?? 'مشترک').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(role == 'admin' ? 'مدیر فعلی' : role == 'moderator' ? 'ناظر' : 'مشترک'),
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
      for (final member in candidates)
        if (_roleFor(member) == 'admin') member['user_id'].toString(),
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
          await db.rpc('set_channel_member_role', params: {
            'p_conversation_id': widget.conversationId,
            'p_user_id': id,
            'p_role': 'admin',
          });
          succeeded++;
        } catch (error) {
          failures.add(id);
          debugPrint('Promote channel admin failed for $id: $error');
        }
      }
      for (final id in demote) {
        try {
          await db.rpc('set_channel_member_role', params: {
            'p_conversation_id': widget.conversationId,
            'p_user_id': id,
            'p_role': 'subscriber',
          });
          succeeded++;
        } catch (error) {
          failures.add(id);
          debugPrint('Demote channel admin failed for $id: $error');
        }
      }
      await load();
      if (failures.isEmpty) {
        toast('$succeeded تغییر نقش با موفقیت ثبت شد.');
      } else {
        toast('$succeeded تغییر ثبت شد؛ برای ${failures.length} نفر خطا رخ داد.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> setSubscriberRole(String userId, String role) async {
    final canAssignPublisher = canManage && (role == 'publisher' || role == 'subscriber');
    final canAssignAdmin = owner && role == 'admin';
    final canAssignLegacyModerator = owner && role == 'moderator';
    if (!(canAssignPublisher || canAssignAdmin || canAssignLegacyModerator) ||
        busy || userId == c?['created_by']?.toString()) return;
    setState(() => busy = true);
    try {
      await db.rpc('set_channel_member_role', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': userId,
        'p_role': role,
      });
      await load();
      toast(role == 'admin' ? 'کاربر به مدیر کانال ارتقا یافت.' : role == 'publisher' ? 'کاربر به ناشر کانال ارتقا یافت.' : role == 'moderator' ? 'کاربر به ناظر قدیمی کانال ارتقا یافت.' : 'نقش کاربر به دنبال‌کننده عادی بازگشت.');
    } catch (e) {
      toast('تغییر نقش مدیر ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> setSubscriberMute(String userId, bool muted) async {
    if (!canMuteSubscribers || busy) return;
    try {
      await db.rpc('set_conversation_member_mute', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': userId,
        'p_muted': muted,
        'p_expires_at': muted ? DateTime.now().add(const Duration(hours: 1)).toUtc().toIso8601String() : null,
      });
      await load();
      toast(muted ? 'مشترک برای یک ساعت بی‌صدا شد.' : 'محدودیت ارسال مشترک برداشته شد.');
    } catch (e) {
      toast('تغییر وضعیت بی‌صدایی ناموفق بود: $e');
    }
  }

  Future<void> removeSubscriber(String userId) async {
    if (!canRemoveSubscribers || busy || userId == c?['created_by']?.toString()) return;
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
    if (!canAddSubscribers || busy) return;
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
                  final matches = await ConversationSecurityService(db)
                      .searchAddableUsers(widget.conversationId, term);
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
                hintText: 'نام، @نام‌کاربری یا شماره تلفن',
              )),
              const SizedBox(height: 8),
              Expanded(child: visible.isEmpty ? const Center(child: Text('مخاطبی پیدا نشد.')) :
                ListView.builder(itemCount: visible.length, itemBuilder: (_, i) {
                  final person = visible[i]; final id = person['id'].toString();
                  final avatarUrl = (person['avatar_url'] ?? '').toString();
                  return CheckboxListTile(
                    value: selected.contains(id),
                    onChanged: (value) {
                      if (value == true && selected.length >= 50) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('در هر نوبت حداکثر ۵۰ مشترک انتخاب کنید.')),
                        );
                        return;
                      }
                      setDialog(() {
                        if (value == true) { selected.add(id); } else { selected.remove(id); }
                      });
                    },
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
                              final isModerator = channelAdmins.any(
                                (a) => a['user_id']?.toString() == id && a['role'] == 'moderator',
                              ) || member['role'] == 'moderator';
                              final isPublisher = channelAdmins.any(
                                (a) => a['user_id']?.toString() == id && a['role'] == 'publisher',
                              );
                              final isOwner = id == c?['created_by']?.toString();
                              final isMuted = memberRestrictions[id]?['muted'] == true;
                              final canTargetMute = id != c?['created_by']?.toString() &&
                                  (owner || (!isAdmin && !isModerator));
                              final role = isOwner ? 'مالک کانال' : (isAdmin ? 'مدیر کانال' : (isPublisher ? 'ناشر کانال' : (isModerator ? 'ناظر قدیمی کانال' : 'دنبال‌کننده')));
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                                  child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded) : null,
                                ),
                                title: Text((person['display_name'] ?? person['username'] ?? 'کاربر').toString()),
                                subtitle: Text('${(person['username'] ?? '').toString().isEmpty ? '' : '@${person['username']} · '}$role'),
                                trailing: isOwner
                                    ? const Icon(Icons.lock_rounded)
                                    : ((canManage || ((canRemoveSubscribers || canMuteSubscribers) && canTargetMute))
                                        ? PopupMenuButton<String>(
                                            enabled: !busy,
                                            onSelected: (value) {
                                              if (value == 'remove') {
                                                removeSubscriber(id).then((_) {
                                                  if (sheet.mounted) setSheet(() {});
                                                });
                                              } else if (value == 'mute' || value == 'unmute') {
                                                setSubscriberMute(id, value == 'mute').then((_) {
                                                  if (sheet.mounted) setSheet(() {});
                                                });
                                              } else if (canManage) {
                                                setSubscriberRole(id, value).then((_) {
                                                  if (sheet.mounted) setSheet(() {});
                                                });
                                              }
                                            },
                                            itemBuilder: (_) => <PopupMenuEntry<String>>[
                                              if (owner && !isAdmin)
                                                const PopupMenuItem(
                                                  value: 'admin',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.admin_panel_settings_rounded),
                                                    title: Text('مدیر کردن'),
                                                  ),
                                                ),
                                              if (canManage && !isPublisher && !isAdmin && !isModerator)
                                                const PopupMenuItem(
                                                  value: 'publisher',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.campaign_rounded),
                                                    title: Text('ناشر کردن'),
                                                  ),
                                                ),
                                              if (canManage && isPublisher)
                                                const PopupMenuItem(
                                                  value: 'subscriber',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.person_rounded),
                                                    title: Text('بازگرداندن به دنبال‌کننده'),
                                                  ),
                                                ),
                                              if (owner && !isModerator)
                                                const PopupMenuItem(
                                                  value: 'moderator',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.shield_outlined),
                                                    title: Text('ناظر کردن'),
                                                  ),
                                                ),
                                              if (owner && (isAdmin || isModerator))
                                                const PopupMenuItem(
                                                  value: 'subscriber',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.person_rounded),
                                                    title: Text('بازگرداندن به مشترک'),
                                                  ),
                                                ),
                                              if (canMuteSubscribers && canTargetMute)
                                                PopupMenuItem(
                                                  value: isMuted ? 'unmute' : 'mute',
                                                  child: Text(isMuted ? 'رفع بی‌صدایی' : 'بی‌صدا کردن برای ۱ ساعت'),
                                                ),
                                              if (canRemoveSubscribers && canTargetMute)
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

  Future<void> edit()async{if(!canEditChannel||c==null)return;final t=TextEditingController(text:'${c!['title']??widget.title}'),d=TextEditingController(text:'${c!['description']??''}'),u=TextEditingController(text:'${c!['username']??''}');await showDialog(context:context,builder:(q)=>AlertDialog(title:const Text('ویرایش کانال'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:t,decoration:const InputDecoration(labelText:'نام کانال')),TextField(controller:u,decoration:const InputDecoration(labelText:'نام کاربری',prefixText:'@')),TextField(controller:d,maxLines:3,decoration:const InputDecoration(labelText:'توضیحات'))]),actions:[TextButton(onPressed:()=>Navigator.pop(q),child:const Text('لغو')),FilledButton(onPressed:(){Navigator.pop(q);save(title:t.text.trim(),description:d.text.trim(),username:u.text.trim().replaceFirst('@',''));},child:const Text('ذخیره'))]));t.dispose();d.dispose();u.dispose();}
  Future<void> delete()async{if(!owner||busy)return;final ok=await showDialog<bool>(context:context,builder:(q)=>AlertDialog(title:const Text('حذف کامل کانال'),content:const Text('کانال و پیام‌های آن برای همه حذف می‌شود.'),actions:[TextButton(onPressed:()=>Navigator.pop(q,false),child:const Text('لغو')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(q).colorScheme.error,foregroundColor:Theme.of(q).colorScheme.onError),onPressed:()=>Navigator.pop(q,true),child:const Text('حذف دائمی'))]))??false;if(!ok)return;setState(()=>busy=true);try{await db.rpc('delete_channel',params:{'p_conversation_id':widget.conversationId});if(mounted)Navigator.pop(context,true);}catch(e){toast('حذف ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}
  @override void initState(){super.initState();load();}
  @override Widget build(BuildContext context) {
    if (loading) return Scaffold(appBar: AppBar(title: const Text('مدیریت کانال')), body: const AppSkeletonList(count: 4));
    if (c == null) return Scaffold(
      appBar: AppBar(title: const Text('مدیریت کانال')),
      body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_rounded, size: 42), const SizedBox(height: 10),
        const Text('اطلاعات کانال بارگذاری نشد.', textAlign: TextAlign.center),
        if ((loadError ?? '').isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(loadError!, textAlign: TextAlign.center)),
        FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('تلاش دوباره')),
      ])),
    );
    final x = c!;
    final scheme = Theme.of(context).colorScheme;
    final channelDescription = (x['description'] ?? '').toString().trim();
    final channelUsername = (x['username'] ?? '').toString().trim();
    final staffCount = _adminCount + _publisherCount + _moderatorCount;
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدیریت کانال'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 8),
            child: ManagementSectionSelector(
              value: _managementTab,
              labels: const ['اعضا', 'انتشار', 'دعوت و حذف'],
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
                      GestureDetector(
                        onTap: canEditChannel && !busy ? changeAvatar : null,
                        child: CircleAvatar(
                          radius: 28,
                          backgroundColor: scheme.surface,
                          backgroundImage: (x['avatar_url'] ?? '').toString().isEmpty
                              ? null
                              : NetworkImage(x['avatar_url'].toString()),
                          child: (x['avatar_url'] ?? '').toString().isEmpty
                              ? Icon(Icons.campaign_rounded, color: scheme.primary, size: 27)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (x['title'] ?? widget.title).toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              channelUsername.isEmpty
                                  ? (x['is_public'] == true ? 'کانال عمومی' : 'کانال خصوصی')
                                  : '@$channelUsername',
                              textDirection: TextDirection.ltr,
                              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'ویرایش مشخصات',
                        onPressed: canEditChannel && !busy ? edit : null,
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ],
                  ),
                  if (channelDescription.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      channelDescription,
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
                        label: Text('$subscriberCount مشترک'),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.admin_panel_settings_outlined, size: 16),
                        label: Text('$staffCount مدیر و ناظر'),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          x['is_public'] == true ? Icons.public_rounded : Icons.lock_outline_rounded,
                          size: 16,
                        ),
                        label: Text(x['is_public'] == true ? 'عمومی' : 'خصوصی'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_managementTab == 0) ...[
          AppSectionHeading(
            title: 'مدیریت اعضا',
            subtitle: 'فهرست مشترکان و سطح دسترسی تیم کانال',
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.people_alt_rounded),
                  title: const Text('مشترکان و مدیران'),
                  subtitle: Text('$subscriberCount مشترک • $_adminCount مدیر'),
                ),
                ListTile(
                  leading: const Icon(Icons.people_outline_rounded),
                  title: const Text('مشاهده و مدیریت اعضا'),
                  onTap: showSubscribers,
                ),
                if (owner)
                  ListTile(
                    leading: const Icon(Icons.admin_panel_settings_rounded),
                    title: const Text('انتخاب مدیران کانال'),
                    subtitle: Text('$_adminCount مدیر فعلی'),
                    onTap: busy ? null : manageChannelAdmins,
                  ),
                if (canAddSubscribers)
                  ListTile(
                    leading: const Icon(Icons.person_add_alt_1_rounded),
                    title: const Text('افزودن مشترک'),
                    onTap: busy ? null : addSubscribers,
                  ),
              ],
            ),
          ),
          ],
          if (_managementTab == 1) ...[
          const SizedBox(height: 8),
          AppSectionHeading(
            title: 'انتشار و دسترسی',
            subtitle: 'همهٔ تنظیمات اصلی کانال همین‌جا قابل تغییر است',
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_rounded),
                  title: const Text('انتشار یک‌طرفه کانال'),
                  subtitle: const Text('فقط مالک، مدیران و ناشران مجاز می‌توانند پست منتشر کنند؛ مشترکان فقط مشاهده و واکنش دارند.'),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.public_rounded),
                  title: const Text('کانال عمومی'),
                  value: x['is_public'] == true,
                  onChanged: canEditChannel && !busy ? (v) => save(public: v) : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.verified_user_outlined),
                  title: const Text('تأیید عضویت توسط مدیریت'),
                  value: x['join_approval'] == true,
                  onChanged: canEditChannel && !busy ? (v) => save(approval: v) : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.shield_outlined),
                  title: const Text('محافظت از محتوای کانال'),
                  subtitle: const Text('گزینه‌های کپی و اشتراک‌گذاری پست‌ها در برنامه غیرفعال می‌شوند.'),
                  value: x['group_protect_content'] == true,
                  onChanged: canEditChannel && !busy ? updateContentProtection : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.verified_outlined),
                  title: const Text('نمایش امضای مدیر زیر پست‌ها'),
                  subtitle: const Text('نام مدیر منتشرکننده زیر پیام‌های کانال نمایش داده می‌شود.'),
                  value: x['channel_signature_enabled'] == true,
                  onChanged: canEditChannel && !busy ? updateSignatureSetting : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.emoji_emotions_outlined),
                  title: const Text('واکنش مشترکان به پست‌ها'),
                  value: x['allow_reactions'] != false,
                  onChanged: canEditChannel && !busy ? (v) => save(reactions: v) : null,
                ),
              ],
            ),
          ),
          ],
          if (_managementTab == 2) ...[
          const SizedBox(height: 8),
          AppSectionHeading(title: 'لینک‌ها و مدیریت نهایی'),
          if (canManage) ...[
            const SizedBox(height: 8),
            AppPressableTile(
              icon: Icons.link_rounded,
              title: 'لینک دعوت کانال',
              subtitle: 'ساخت، کپی یا باطل‌کردن لینک',
              accent: scheme.secondary,
              onTap: () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => ConversationInvitePage(
                  conversationId: widget.conversationId,
                  title: widget.title,
                  type: 'channel',
                ),
              )),
            ),
          ],
          if (owner) ...[
            const SizedBox(height: 8),
            AppPressableTile(
              icon: Icons.delete_forever_rounded,
              title: 'حذف کانال',
              subtitle: 'حذف کانال و پست‌های آن برای همه',
              destructive: true,
              onTap: busy ? null : delete,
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
, caseSensitive: false).hasMatch(createdToken)) {
        throw StateError('توکن دعوت معتبر از سرور دریافت نشد.');
      }
      if(mounted)setState(() {
        code=createdToken;
        inviteId=r['id']?.toString();
        canRevokeInvite=r['can_revoke']==true;
        activeInviteCount=(r['active_count'] as num? ?? activeInviteCount+1).toInt();
        activeInviteExists=true;
      });
      if (!automatic) toast('لینک اختصاصی ${channel?'کانال':'گروه'} ساخته شد.');
    } catch(e) {
      toast('ساخت لینک ناموفق بود: $e');
    } finally {
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> revoke() async {
    if((code==null && !activeInviteExists)||busy)return;
    if(!canRevokeInvite){toast('ابطال لینک فقط برای مدیر یا نقشی با مجوز REVOKE_INVITE_LINK مجاز است.');return;}
    setState(()=>busy=true);
    try {
      if (inviteId != null) await ConversationSecurityService(db).revokeInvite(inviteId!);
      if(mounted)setState(() { code=null; inviteId=null; activeInviteCount=(activeInviteCount-1).clamp(0,999999); activeInviteExists=activeInviteCount>0; });
      await load();
      toast('لینک دعوت در سرور باطل شد.');
    } catch(e) {
      toast('باطل کردن لینک ناموفق بود: $e');
    } finally {
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> revokeAll() async {
    if(!canRevokeInvite || busy || activeInviteCount==0)return;
    setState(()=>busy=true);
    try {
      await db.rpc('revoke_all_conversation_invites',params:{'p_conversation_id':widget.conversationId});
      if(mounted)setState(() { code=null; inviteId=null; activeInviteCount=0; activeInviteExists=false; });
      toast('تمام لینک‌های دعوت فعال باطل شدند.');
    } catch(e) {
      toast('ابطال لینک‌ها ناموفق بود: $e');
    } finally {
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> copy(String value)async{await Clipboard.setData(ClipboardData(text:value));toast('کپی شد.');}
  Future<void> share()async{if(link.isNotEmpty)await Share.share('${widget.title}\n${channel?'لینک دعوت کانال':'لینک دعوت گروه'}:\n$link');}
  @override void initState(){super.initState();load(ensureInvite: true);}

  @override Widget build(BuildContext context) {
    final localExpiry=expiresAt==null?'بدون انقضا':'${expiresAt!.year}/${expiresAt!.month.toString().padLeft(2,'0')}/${expiresAt!.day.toString().padLeft(2,'0')} • ${expiresAt!.hour.toString().padLeft(2,'0')}:${expiresAt!.minute.toString().padLeft(2,'0')}';
    if(loading)return Scaffold(appBar:AppBar(title:Text(channel?'لینک کانال':'لینک گروه')),body:const AppSkeletonList(count:5));
    return Scaffold(
      appBar:AppBar(title:Text(channel?'لینک دعوت کانال':'لینک دعوت گروه')),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(children:[
          Icon(channel?Icons.campaign_rounded:Icons.groups_rounded,size:48,color:Theme.of(context).colorScheme.primary),
          const SizedBox(height:10),Text(widget.title,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900)),
          const SizedBox(height:5),Text(channel?'دعوت امن برای عضویت در کانال':'دعوت امن برای عضویت در گروه'),
        ]))),
        const SizedBox(height:12),
        Card(child:Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:8),child:Column(children:[
          ListTile(contentPadding:EdgeInsets.zero,title:const Text('حداکثر تعداد استفاده'),subtitle:const Text('پس از رسیدن به این تعداد، لینک خودکار نامعتبر می‌شود.'),
            trailing:DropdownButton<int>(value:maxUses,items:const [
              DropdownMenuItem(value:0,child:Text('نامحدود')),DropdownMenuItem(value:1,child:Text('۱ بار')),
              DropdownMenuItem(value:10,child:Text('۱۰ بار')),DropdownMenuItem(value:50,child:Text('۵۰ بار')),
            ],onChanged:busy?null:(v)=>setState(()=>maxUses=v??0))),
          const Divider(height:1),
          ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.schedule_rounded),title:const Text('تاریخ و ساعت انقضا'),
            subtitle:Text(localExpiry),trailing:TextButton(onPressed:busy?null:_pickExpiry,child:Text(expiresAt==null?'انتخاب':'تغییر'))),
          if(expiresAt!=null)Align(alignment:AlignmentDirectional.centerEnd,child:TextButton(onPressed:busy?null:()=>setState(()=>expiresAt=null),child:const Text('حذف زمان انقضا'))),
        ]))),
        if(canCreateInvite) Card(child:SwitchListTile(secondary:const Icon(Icons.verified_user_rounded),title:const Text('نیاز به تأیید مدیر'),
          subtitle:const Text('درخواست عضویت تا زمان تأیید مدیر در حالت انتظار می‌ماند.'),
          value:requiresApproval || groupRequiresApproval,onChanged:(busy || groupRequiresApproval)?null:(v)=>setState(()=>requiresApproval=v))),
        if(code==null && (canCreateInvite || canRevokeInvite))...[
          if(activeInviteExists)Card(child:ListTile(leading:const Icon(Icons.info_outline_rounded),title:const Text('یک لینک فعال وجود دارد'),
            subtitle:const Text('به دلیل ذخیره‌نشدن متن خام توکن، لینک قبلی دوباره نمایش داده نمی‌شود. لینک‌های قبلی تا زمان ابطال توسط مدیر معتبر می‌مانند.'))),
          if(canCreateInvite)
            Card(child:ListTile(leading:const Icon(Icons.link_rounded),title:Text(activeInviteExists?'ساخت لینک تازه':'هنوز لینک فعالی وجود ندارد'),
              subtitle:const Text('توکن تصادفی ۲۵۶ بیتی ساخته و فقط هش آن در پایگاه داده نگهداری می‌شود.'),
              trailing:FilledButton(onPressed:busy?null:make,child:Text(activeInviteExists?'ساخت تازه':'ساخت لینک')))),
        ],
        if(code!=null)...[
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
            QrImageView(data:link,size:190,backgroundColor:Colors.white),const SizedBox(height:8),
            const Text('این لینک را فقط با افراد موردنظر به اشتراک بگذارید.',textAlign:TextAlign.center),
          ]))),
          Card(child:ListTile(leading:const Icon(Icons.link),title:const Text('لینک دعوت'),subtitle:SelectableText(link),
            trailing:IconButton(onPressed:()=>copy(link),icon:const Icon(Icons.copy)))),
          FilledButton.icon(onPressed:busy?null:share,icon:const Icon(Icons.share),label:const Text('اشتراک‌گذاری لینک')),
          OutlinedButton.icon(onPressed:busy?null:make,icon:const Icon(Icons.autorenew),label:const Text('ساخت لینک جدید')),
        ],
        if((activeInviteExists || code!=null) && canRevokeInvite)TextButton.icon(onPressed:busy?null:revoke,icon:const Icon(Icons.link_off_rounded),label:const Text('باطل‌کردن این لینک')),
        if(activeInviteCount>1 && canRevokeInvite)OutlinedButton.icon(onPressed:busy?null:revokeAll,icon:const Icon(Icons.link_off_rounded),label:Text('ابطال همه لینک‌های فعال ($activeInviteCount)')),
        if(busy)const Padding(padding:EdgeInsets.all(16),child:Center(child:CircularProgressIndicator())),
      ]),
    );
  }
}

class ChannelManagementPage extends StatefulWidget{
  final String conversationId,title;
  const ChannelManagementPage({super.key,required this.conversationId,required this.title});
  @override State<ChannelManagementPage> createState()=>_ChannelManagementPageState();
}
class _ChannelManagementPageState extends State<ChannelManagementPage>{
  final db=Supabase.instance.client; Map<String,dynamic>? c; List<Map<String,dynamic>> subscribers=[]; List<Map<String,dynamic>> channelAdmins=[]; int subscriberCount=0; bool loading=true,busy=false,canManage=false,canEditChannel=false,canAddSubscribers=false,canRemoveSubscribers=false,canMuteSubscribers=false; String? loadError; int _managementTab=0;
  Map<String, Map<String, dynamic>> memberRestrictions = {};
  bool get owner=>c!=null&&c!['created_by']?.toString().isEmpty==false&&c!['created_by'].toString()==db.auth.currentUser?.id;
  String _roleFor(Map<String, dynamic> member) {
    final id = member['user_id']?.toString() ?? '';
    if (id.isEmpty) return 'subscriber';
    if (id == c?['created_by']?.toString()) return 'owner';
    final adminRows = channelAdmins.where((row) => row['user_id']?.toString() == id).toList();
    final role = (adminRows.isEmpty ? null : adminRows.first['role'])?.toString()
        ?? member['role']?.toString();
    if (role == 'owner') return 'owner';
    if (role == 'admin') return 'admin';
    if (role == 'publisher') return 'publisher';
    if (role == 'moderator') return 'moderator';
    return 'subscriber';
  }
  int get _subscriberCount => subscribers.where((m) => _roleFor(m) == 'subscriber').length;
  int get _adminCount => subscribers.where((m) => _roleFor(m) == 'admin').length;
  int get _publisherCount => subscribers.where((m) => _roleFor(m) == 'publisher').length;
  int get _moderatorCount => subscribers.where((m) => _roleFor(m) == 'moderator').length;
  void toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> load() async {
    if (mounted) setState(() { loading = true; loadError = null; });
    final conversationId = widget.conversationId;
    final uid = db.auth.currentUser?.id;
    try {
      // The conversation row is the minimum required to render the page.
      // Optional lists/counts must never prevent the owner's controls from opening.
      final row = await db.from('conversations')
          .select('id,type,title,description,avatar_url,created_by,username,is_public,join_approval,only_admins_can_post,only_admins_can_add,allow_reactions,auto_delete_seconds,channel_mode,channel_id,external_mapping_enabled,channel_signature_enabled,pinned_message_id,group_protect_content')
          .eq('id', conversationId).single()
          .timeout(const Duration(seconds: 8));
      final r = Map<String, dynamic>.from(row);
      if (r['type']?.toString() != 'channel') {
        throw StateError('این شناسه مربوط به کانال نیست؛ برای گروه از مدیریت گروه استفاده کنید.');
      }
      final isOwner = r['created_by']?.toString() == uid;

      // Resolve server permissions, but do not make a verified owner wait for
      // an unrelated/slow permission RPC merely to render the management page.
      ConversationAccess? access;
      if (!isOwner) {
        access = await ConversationSecurityService(db).loadAccess(conversationId)
            .timeout(const Duration(seconds: 7));
        if (access.type != 'channel') throw StateError('این صفحه فقط برای کانال است.');
      }

      Future<List<Map<String, dynamic>>> readRows(Future<dynamic> request, String label) async {
        try {
          final value = await request.timeout(const Duration(seconds: 7));
          if (value is List) return List<Map<String, dynamic>>.from(value);
        } catch (error) {
          debugPrint('$label unavailable: $error');
        }
        return <Map<String, dynamic>>[];
      }

      final results = await Future.wait<dynamic>([
        readRows(
          db.from('conversation_members').select('user_id,role,joined_at')
              .eq('conversation_id', conversationId).order('joined_at'),
          'Channel members',
        ),
        readRows(
          db.from('conversation_admins').select('user_id,role')
              .eq('conversation_id', conversationId),
          'Channel admins',
        ),
        (() async {
          try {
            final value = await db.rpc('get_channel_subscriber_count', params: {
              'p_conversation_id': conversationId,
            }).timeout(const Duration(seconds: 5));
            return (value as num?)?.toInt() ?? 0;
          } catch (error) {
            debugPrint('Channel subscriber count unavailable: $error');
            return null;
          }
        })(),
        readRows(
          db.rpc('list_conversation_member_restrictions', params: {
            'p_conversation_id': conversationId,
          }),
          'Channel member restrictions',
        ),
      ]);

      if (!mounted || widget.conversationId != conversationId) return;
      final loadedMembers = results[0] as List<Map<String, dynamic>>;
      final loadedAdmins = results[1] as List<Map<String, dynamic>>;
      final loadedSubscriberCount = results[2] as int?;
      final loadedRestrictions = results[3] as List<Map<String, dynamic>>;
      final role = access?.role ?? (isOwner ? 'owner' : 'member');
      setState(() {
        c = r;
        subscribers = loadedMembers;
        channelAdmins = loadedAdmins;
        subscriberCount = loadedSubscriberCount ?? loadedMembers.length;
        canManage = isOwner || role == 'admin';
        canEditChannel = isOwner || role == 'admin' || (access?.can('edit_group_info') ?? false);
        canAddSubscribers = isOwner || (access?.can('add_members') ?? false);
        canRemoveSubscribers = isOwner || (access?.can('ban_members') ?? false);
        canMuteSubscribers = isOwner || (access?.can('mute_members') ?? false);
        memberRestrictions = {for (final item in loadedRestrictions) item['user_id'].toString(): item};
        loadError = null;
        loading = false;
      });
    } catch (error) {
      if (!mounted || widget.conversationId != conversationId) return;
      setState(() {
        loading = false;
        loadError = error.toString();
      });
      toast('مدیریت کانال بارگذاری نشد؛ دوباره تلاش کنید.');
      debugPrint('Channel management load failed: $error');
    }
  }
  Future<void> save({String? title,String? description,String? username,bool? public,bool? approval,bool? adminsPost,bool? adminsAdd,bool? reactions,int? autoDeleteSeconds}) async {
    if (!canEditChannel || c == null || busy) return;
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
        'p_only_admins_can_post': true,
        'p_only_admins_can_add': true,
        'p_auto_delete_seconds': autoDeleteSeconds ?? current['auto_delete_seconds'] ?? 0,
        'p_allow_reactions': reactions ?? current['allow_reactions'] ?? true,
      };
      await db.rpc('update_channel_settings', params: params);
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
  Future<void> updateSignatureSetting(bool enabled) async {
    if (!canEditChannel || busy) return;
    setState(() => busy = true);
    try {
      await db.rpc('update_channel_signature_setting', params: {
        'p_conversation_id': widget.conversationId,
        'p_enabled': enabled,
      });
      final persisted = await db.from('conversations')
          .select('channel_signature_enabled')
          .eq('id', widget.conversationId).single();
      if (persisted['channel_signature_enabled'] != enabled) {
        throw StateError('تنظیم امضای کانال از سرور تأیید نشد.');
      }
      if (mounted) setState(() => c = {...?c, ...persisted});
      toast(enabled ? 'امضای مدیران زیر پست‌ها فعال شد.' : 'امضای مدیران غیرفعال شد.');
    } catch (e) {
      toast('تغییر تنظیم امضا ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> updateContentProtection(bool enabled) async {
    if (!canEditChannel || busy) return;
    setState(() => busy = true);
    try {
      await db.rpc('update_channel_protection_setting', params: {
        'p_conversation_id': widget.conversationId,
        'p_enabled': enabled,
      });
      final persisted = await db.from('conversations')
          .select('group_protect_content')
          .eq('id', widget.conversationId).single();
      if (persisted['group_protect_content'] != enabled) {
        throw StateError('تنظیم محافظت محتوا از سرور تأیید نشد.');
      }
      if (mounted) setState(() => c = {...?c, ...persisted});
      toast(enabled
          ? 'محافظت محتوا فعال شد؛ گزینه‌های کپی و اشتراک‌گذاری در برنامه بسته شدند.'
          : 'محافظت محتوا غیرفعال شد.');
    } catch (e) {
      toast('تغییر محافظت محتوا ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> updatePublicationSettings({String? channelId, String? mode, bool? mapping}) async {
    if (!owner || c == null || busy) return;
    final current = c!;
    final nextId = (channelId ?? current['channel_id'] ?? '').toString().trim();
    final nextMode = mode ?? (current['channel_mode'] ?? 'one_way').toString();
    final nextMapping = mapping ?? current['external_mapping_enabled'] == true;
    setState(() => busy = true);
    try {
      await db.rpc('set_channel_publication_settings', params: {
        'p_conversation_id': widget.conversationId,
        'p_channel_id': nextId,
        'p_channel_mode': nextMode,
        'p_external_mapping_enabled': nextMapping,
      });
      final persisted = Map<String, dynamic>.from(await db.from('conversations')
          .select('channel_id,channel_mode,external_mapping_enabled,only_admins_can_post')
          .eq('id', widget.conversationId).single());
      if (persisted['channel_id'] != nextId || persisted['channel_mode'] != nextMode || persisted['external_mapping_enabled'] != nextMapping) {
        throw StateError('تنظیمات انتشار از سرور تأیید نشد.');
      }
      if (mounted) setState(() => c = {...current, ...persisted});
      await load();
      toast('شناسه و شیوه انتشار کانال ذخیره شد.');
    } catch (e) {
      toast('ذخیره تنظیمات انتشار ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editChannelId() async {
    if (!owner || busy) return;
    final controller = TextEditingController(text: (c?['channel_id'] ?? '').toString());
    final value = await showDialog<String>(context: context, builder: (dialog) => AlertDialog(
      title: const Text('شناسه یکتای کانال'),
      content: TextField(controller: controller, autofocus: true, maxLength: 64, textDirection: TextDirection.ltr, autocorrect: false,
        decoration: const InputDecoration(hintText: 'my.channel_01', helperText: '۶ تا ۶۴ کاراکتر؛ فقط a-z، عدد، نقطه و آندرلاین')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(dialog, controller.text.trim()), child: const Text('ذخیره')),
      ],
    ));
    controller.dispose();
    if (value == null) return;
    await updatePublicationSettings(channelId: value);
  }
  Future<void> changeAvatar()async{if(!canEditChannel||busy||c==null)return;final source=await showModalBottomSheet<ImageSource>(context:context,builder:(s)=>SafeArea(child:Wrap(children:[ListTile(leading:const Icon(Icons.photo_library_rounded),title:const Text('انتخاب از گالری'),onTap:()=>Navigator.pop(s,ImageSource.gallery)),ListTile(leading:const Icon(Icons.camera_alt_rounded),title:const Text('دوربین'),onTap:()=>Navigator.pop(s,ImageSource.camera))])));if(source==null)return;final file=await ImagePicker().pickImage(source:source,imageQuality:85,maxWidth:1200);if(file==null)return;setState(()=>busy=true);try{final bytes=await file.readAsBytes();final path='channels/${widget.conversationId}/avatar-${DateTime.now().millisecondsSinceEpoch}.jpg';await db.storage.from('avatars').uploadBinary(path,bytes,fileOptions:const FileOptions(upsert:true,contentType:'image/jpeg'));final url=db.storage.from('avatars').getPublicUrl(path);final x=c!;await db.rpc('update_channel_settings',params:{'p_conversation_id':widget.conversationId,'p_title':x['title'],'p_description':x['description'],'p_avatar_url':url,'p_is_public':x['is_public']??false,'p_username':x['username'],'p_join_approval':x['join_approval']??false,'p_only_admins_can_post':true,'p_only_admins_can_add':true,'p_auto_delete_seconds':x['auto_delete_seconds']??0,'p_allow_reactions':x['allow_reactions']??true});
      final persistedAvatar=await db.from('conversations').select('avatar_url').eq('id',widget.conversationId).single();
      if(persistedAvatar['avatar_url']?.toString()!=url)throw StateError('عکس کانال از سرور تأیید نشد.');
      if(mounted)setState(()=>c={...x,...persistedAvatar});
      await load();toast('عکس کانال تغییر کرد و از سرور تأیید شد.');}catch(e){toast('تغییر عکس کانال ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}

  Future<void> removeAvatar() async {
    if (!canEditChannel || busy || c == null) return;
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

  /// Owner-only bulk manager picker for channels; the owner is never a candidate.
  Future<void> manageChannelAdmins() async {
    if (!owner || busy || c == null) return;
    final ownerId = c?['created_by']?.toString();
    final candidates = subscribers.where((m) => m['user_id']?.toString() != ownerId).toList();
    final candidateIds = candidates.map((m) => m['user_id'].toString()).toSet().toList();
    final profileRows = candidateIds.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await db.from('profiles')
          .select('id,display_name,username,avatar_url').inFilter('id', candidateIds));
    final profilesById = {for (final p in profileRows) p['id'].toString(): p};
    final selected = <String>{
      for (final member in candidates)
        if (_roleFor(member) == 'admin') member['user_id'].toString(),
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
                      const Text('انتخاب مدیران کانال', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text('مشترکان موردنظر را تیک بزنید. مالک کانال قابل تغییر نیست؛ برداشتن تیک، دسترسی مدیریت را لغو می‌کند.',
                        style: TextStyle(color: Theme.of(sheet).colorScheme.onSurfaceVariant, fontSize: 12)),
                      const SizedBox(height: 8),
                      Text('مدیر انتخاب‌شده: ${selected.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: candidates.isEmpty
                    ? const Center(child: Text('هنوز مشترکی برای تعیین مدیریت وجود ندارد.'))
                    : ListView.builder(
                        itemCount: candidates.length,
                        itemBuilder: (context, index) {
                          final member = candidates[index];
                          final id = member['user_id'].toString();
                          final role = _roleFor(member);
                          return CheckboxListTile(
                            value: selected.contains(id),
                            onChanged: busy ? null : (value) => setSheet(() {
                              if (value == true) {
                                selected.add(id);
                              } else {
                                selected.remove(id);
                              }
                            }),
                            secondary: CircleAvatar(
                              backgroundImage: (profilesById[id]?['avatar_url'] ?? '').toString().isEmpty
                                  ? null : NetworkImage(profilesById[id]!['avatar_url'].toString()),
                              child: (profilesById[id]?['avatar_url'] ?? '').toString().isEmpty
                                  ? Icon(role == 'admin' ? Icons.admin_panel_settings_rounded : Icons.person_outline_rounded)
                                  : null,
                            ),
                            title: Text((profilesById[id]?['display_name'] ?? profilesById[id]?['username'] ?? 'مشترک').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(role == 'admin' ? 'مدیر فعلی' : role == 'moderator' ? 'ناظر' : 'مشترک'),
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
      for (final member in candidates)
        if (_roleFor(member) == 'admin') member['user_id'].toString(),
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
          await db.rpc('set_channel_member_role', params: {
            'p_conversation_id': widget.conversationId,
            'p_user_id': id,
            'p_role': 'admin',
          });
          succeeded++;
        } catch (error) {
          failures.add(id);
          debugPrint('Promote channel admin failed for $id: $error');
        }
      }
      for (final id in demote) {
        try {
          await db.rpc('set_channel_member_role', params: {
            'p_conversation_id': widget.conversationId,
            'p_user_id': id,
            'p_role': 'subscriber',
          });
          succeeded++;
        } catch (error) {
          failures.add(id);
          debugPrint('Demote channel admin failed for $id: $error');
        }
      }
      await load();
      if (failures.isEmpty) {
        toast('$succeeded تغییر نقش با موفقیت ثبت شد.');
      } else {
        toast('$succeeded تغییر ثبت شد؛ برای ${failures.length} نفر خطا رخ داد.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> setSubscriberRole(String userId, String role) async {
    final canAssignPublisher = canManage && (role == 'publisher' || role == 'subscriber');
    final canAssignAdmin = owner && role == 'admin';
    final canAssignLegacyModerator = owner && role == 'moderator';
    if (!(canAssignPublisher || canAssignAdmin || canAssignLegacyModerator) ||
        busy || userId == c?['created_by']?.toString()) return;
    setState(() => busy = true);
    try {
      await db.rpc('set_channel_member_role', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': userId,
        'p_role': role,
      });
      await load();
      toast(role == 'admin' ? 'کاربر به مدیر کانال ارتقا یافت.' : role == 'publisher' ? 'کاربر به ناشر کانال ارتقا یافت.' : role == 'moderator' ? 'کاربر به ناظر قدیمی کانال ارتقا یافت.' : 'نقش کاربر به دنبال‌کننده عادی بازگشت.');
    } catch (e) {
      toast('تغییر نقش مدیر ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> setSubscriberMute(String userId, bool muted) async {
    if (!canMuteSubscribers || busy) return;
    try {
      await db.rpc('set_conversation_member_mute', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': userId,
        'p_muted': muted,
        'p_expires_at': muted ? DateTime.now().add(const Duration(hours: 1)).toUtc().toIso8601String() : null,
      });
      await load();
      toast(muted ? 'مشترک برای یک ساعت بی‌صدا شد.' : 'محدودیت ارسال مشترک برداشته شد.');
    } catch (e) {
      toast('تغییر وضعیت بی‌صدایی ناموفق بود: $e');
    }
  }

  Future<void> removeSubscriber(String userId) async {
    if (!canRemoveSubscribers || busy || userId == c?['created_by']?.toString()) return;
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
    if (!canAddSubscribers || busy) return;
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
                  final matches = await ConversationSecurityService(db)
                      .searchAddableUsers(widget.conversationId, term);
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
                hintText: 'نام، @نام‌کاربری یا شماره تلفن',
              )),
              const SizedBox(height: 8),
              Expanded(child: visible.isEmpty ? const Center(child: Text('مخاطبی پیدا نشد.')) :
                ListView.builder(itemCount: visible.length, itemBuilder: (_, i) {
                  final person = visible[i]; final id = person['id'].toString();
                  final avatarUrl = (person['avatar_url'] ?? '').toString();
                  return CheckboxListTile(
                    value: selected.contains(id),
                    onChanged: (value) {
                      if (value == true && selected.length >= 50) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('در هر نوبت حداکثر ۵۰ مشترک انتخاب کنید.')),
                        );
                        return;
                      }
                      setDialog(() {
                        if (value == true) { selected.add(id); } else { selected.remove(id); }
                      });
                    },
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
                              final isModerator = channelAdmins.any(
                                (a) => a['user_id']?.toString() == id && a['role'] == 'moderator',
                              ) || member['role'] == 'moderator';
                              final isPublisher = channelAdmins.any(
                                (a) => a['user_id']?.toString() == id && a['role'] == 'publisher',
                              );
                              final isOwner = id == c?['created_by']?.toString();
                              final isMuted = memberRestrictions[id]?['muted'] == true;
                              final canTargetMute = id != c?['created_by']?.toString() &&
                                  (owner || (!isAdmin && !isModerator));
                              final role = isOwner ? 'مالک کانال' : (isAdmin ? 'مدیر کانال' : (isPublisher ? 'ناشر کانال' : (isModerator ? 'ناظر قدیمی کانال' : 'دنبال‌کننده')));
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                                  child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded) : null,
                                ),
                                title: Text((person['display_name'] ?? person['username'] ?? 'کاربر').toString()),
                                subtitle: Text('${(person['username'] ?? '').toString().isEmpty ? '' : '@${person['username']} · '}$role'),
                                trailing: isOwner
                                    ? const Icon(Icons.lock_rounded)
                                    : ((canManage || ((canRemoveSubscribers || canMuteSubscribers) && canTargetMute))
                                        ? PopupMenuButton<String>(
                                            enabled: !busy,
                                            onSelected: (value) {
                                              if (value == 'remove') {
                                                removeSubscriber(id).then((_) {
                                                  if (sheet.mounted) setSheet(() {});
                                                });
                                              } else if (value == 'mute' || value == 'unmute') {
                                                setSubscriberMute(id, value == 'mute').then((_) {
                                                  if (sheet.mounted) setSheet(() {});
                                                });
                                              } else if (canManage) {
                                                setSubscriberRole(id, value).then((_) {
                                                  if (sheet.mounted) setSheet(() {});
                                                });
                                              }
                                            },
                                            itemBuilder: (_) => <PopupMenuEntry<String>>[
                                              if (owner && !isAdmin)
                                                const PopupMenuItem(
                                                  value: 'admin',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.admin_panel_settings_rounded),
                                                    title: Text('مدیر کردن'),
                                                  ),
                                                ),
                                              if (canManage && !isPublisher && !isAdmin && !isModerator)
                                                const PopupMenuItem(
                                                  value: 'publisher',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.campaign_rounded),
                                                    title: Text('ناشر کردن'),
                                                  ),
                                                ),
                                              if (canManage && isPublisher)
                                                const PopupMenuItem(
                                                  value: 'subscriber',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.person_rounded),
                                                    title: Text('بازگرداندن به دنبال‌کننده'),
                                                  ),
                                                ),
                                              if (owner && !isModerator)
                                                const PopupMenuItem(
                                                  value: 'moderator',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.shield_outlined),
                                                    title: Text('ناظر کردن'),
                                                  ),
                                                ),
                                              if (owner && (isAdmin || isModerator))
                                                const PopupMenuItem(
                                                  value: 'subscriber',
                                                  child: ListTile(
                                                    contentPadding: EdgeInsets.zero,
                                                    leading: Icon(Icons.person_rounded),
                                                    title: Text('بازگرداندن به مشترک'),
                                                  ),
                                                ),
                                              if (canMuteSubscribers && canTargetMute)
                                                PopupMenuItem(
                                                  value: isMuted ? 'unmute' : 'mute',
                                                  child: Text(isMuted ? 'رفع بی‌صدایی' : 'بی‌صدا کردن برای ۱ ساعت'),
                                                ),
                                              if (canRemoveSubscribers && canTargetMute)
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

  Future<void> edit()async{if(!canEditChannel||c==null)return;final t=TextEditingController(text:'${c!['title']??widget.title}'),d=TextEditingController(text:'${c!['description']??''}'),u=TextEditingController(text:'${c!['username']??''}');await showDialog(context:context,builder:(q)=>AlertDialog(title:const Text('ویرایش کانال'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:t,decoration:const InputDecoration(labelText:'نام کانال')),TextField(controller:u,decoration:const InputDecoration(labelText:'نام کاربری',prefixText:'@')),TextField(controller:d,maxLines:3,decoration:const InputDecoration(labelText:'توضیحات'))]),actions:[TextButton(onPressed:()=>Navigator.pop(q),child:const Text('لغو')),FilledButton(onPressed:(){Navigator.pop(q);save(title:t.text.trim(),description:d.text.trim(),username:u.text.trim().replaceFirst('@',''));},child:const Text('ذخیره'))]));t.dispose();d.dispose();u.dispose();}
  Future<void> delete()async{if(!owner||busy)return;final ok=await showDialog<bool>(context:context,builder:(q)=>AlertDialog(title:const Text('حذف کامل کانال'),content:const Text('کانال و پیام‌های آن برای همه حذف می‌شود.'),actions:[TextButton(onPressed:()=>Navigator.pop(q,false),child:const Text('لغو')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(q).colorScheme.error,foregroundColor:Theme.of(q).colorScheme.onError),onPressed:()=>Navigator.pop(q,true),child:const Text('حذف دائمی'))]))??false;if(!ok)return;setState(()=>busy=true);try{await db.rpc('delete_channel',params:{'p_conversation_id':widget.conversationId});if(mounted)Navigator.pop(context,true);}catch(e){toast('حذف ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}
  @override void initState(){super.initState();load();}
  @override Widget build(BuildContext context) {
    if (loading) return Scaffold(appBar: AppBar(title: const Text('مدیریت کانال')), body: const AppSkeletonList(count: 4));
    if (c == null) return Scaffold(
      appBar: AppBar(title: const Text('مدیریت کانال')),
      body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_rounded, size: 42), const SizedBox(height: 10),
        const Text('اطلاعات کانال بارگذاری نشد.', textAlign: TextAlign.center),
        if ((loadError ?? '').isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(loadError!, textAlign: TextAlign.center)),
        FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('تلاش دوباره')),
      ])),
    );
    final x = c!;
    final scheme = Theme.of(context).colorScheme;
    final channelDescription = (x['description'] ?? '').toString().trim();
    final channelUsername = (x['username'] ?? '').toString().trim();
    final staffCount = _adminCount + _publisherCount + _moderatorCount;
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدیریت کانال'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 8),
            child: ManagementSectionSelector(
              value: _managementTab,
              labels: const ['اعضا', 'انتشار', 'دعوت و حذف'],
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
                      GestureDetector(
                        onTap: canEditChannel && !busy ? changeAvatar : null,
                        child: CircleAvatar(
                          radius: 28,
                          backgroundColor: scheme.surface,
                          backgroundImage: (x['avatar_url'] ?? '').toString().isEmpty
                              ? null
                              : NetworkImage(x['avatar_url'].toString()),
                          child: (x['avatar_url'] ?? '').toString().isEmpty
                              ? Icon(Icons.campaign_rounded, color: scheme.primary, size: 27)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (x['title'] ?? widget.title).toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              channelUsername.isEmpty
                                  ? (x['is_public'] == true ? 'کانال عمومی' : 'کانال خصوصی')
                                  : '@$channelUsername',
                              textDirection: TextDirection.ltr,
                              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'ویرایش مشخصات',
                        onPressed: canEditChannel && !busy ? edit : null,
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ],
                  ),
                  if (channelDescription.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      channelDescription,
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
                        label: Text('$subscriberCount مشترک'),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.admin_panel_settings_outlined, size: 16),
                        label: Text('$staffCount مدیر و ناظر'),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          x['is_public'] == true ? Icons.public_rounded : Icons.lock_outline_rounded,
                          size: 16,
                        ),
                        label: Text(x['is_public'] == true ? 'عمومی' : 'خصوصی'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_managementTab == 0) ...[
          AppSectionHeading(
            title: 'مدیریت اعضا',
            subtitle: 'فهرست مشترکان و سطح دسترسی تیم کانال',
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.people_alt_rounded),
                  title: const Text('مشترکان و مدیران'),
                  subtitle: Text('$subscriberCount مشترک • $_adminCount مدیر'),
                ),
                ListTile(
                  leading: const Icon(Icons.people_outline_rounded),
                  title: const Text('مشاهده و مدیریت اعضا'),
                  onTap: showSubscribers,
                ),
                if (owner)
                  ListTile(
                    leading: const Icon(Icons.admin_panel_settings_rounded),
                    title: const Text('انتخاب مدیران کانال'),
                    subtitle: Text('$_adminCount مدیر فعلی'),
                    onTap: busy ? null : manageChannelAdmins,
                  ),
                if (canAddSubscribers)
                  ListTile(
                    leading: const Icon(Icons.person_add_alt_1_rounded),
                    title: const Text('افزودن مشترک'),
                    onTap: busy ? null : addSubscribers,
                  ),
              ],
            ),
          ),
          ],
          if (_managementTab == 1) ...[
          const SizedBox(height: 8),
          AppSectionHeading(
            title: 'انتشار و دسترسی',
            subtitle: 'همهٔ تنظیمات اصلی کانال همین‌جا قابل تغییر است',
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_rounded),
                  title: const Text('انتشار یک‌طرفه کانال'),
                  subtitle: const Text('فقط مالک، مدیران و ناشران مجاز می‌توانند پست منتشر کنند؛ مشترکان فقط مشاهده و واکنش دارند.'),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.public_rounded),
                  title: const Text('کانال عمومی'),
                  value: x['is_public'] == true,
                  onChanged: canEditChannel && !busy ? (v) => save(public: v) : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.verified_user_outlined),
                  title: const Text('تأیید عضویت توسط مدیریت'),
                  value: x['join_approval'] == true,
                  onChanged: canEditChannel && !busy ? (v) => save(approval: v) : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.shield_outlined),
                  title: const Text('محافظت از محتوای کانال'),
                  subtitle: const Text('گزینه‌های کپی و اشتراک‌گذاری پست‌ها در برنامه غیرفعال می‌شوند.'),
                  value: x['group_protect_content'] == true,
                  onChanged: canEditChannel && !busy ? updateContentProtection : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.verified_outlined),
                  title: const Text('نمایش امضای مدیر زیر پست‌ها'),
                  subtitle: const Text('نام مدیر منتشرکننده زیر پیام‌های کانال نمایش داده می‌شود.'),
                  value: x['channel_signature_enabled'] == true,
                  onChanged: canEditChannel && !busy ? updateSignatureSetting : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.emoji_emotions_outlined),
                  title: const Text('واکنش مشترکان به پست‌ها'),
                  value: x['allow_reactions'] != false,
                  onChanged: canEditChannel && !busy ? (v) => save(reactions: v) : null,
                ),
              ],
            ),
          ),
          ],
          if (_managementTab == 2) ...[
          const SizedBox(height: 8),
          AppSectionHeading(title: 'لینک‌ها و مدیریت نهایی'),
          if (canManage) ...[
            const SizedBox(height: 8),
            AppPressableTile(
              icon: Icons.link_rounded,
              title: 'لینک دعوت کانال',
              subtitle: 'ساخت، کپی یا باطل‌کردن لینک',
              accent: scheme.secondary,
              onTap: () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => ConversationInvitePage(
                  conversationId: widget.conversationId,
                  title: widget.title,
                  type: 'channel',
                ),
              )),
            ),
          ],
          if (owner) ...[
            const SizedBox(height: 8),
            AppPressableTile(
              icon: Icons.delete_forever_rounded,
              title: 'حذف کانال',
              subtitle: 'حذف کانال و پست‌های آن برای همه',
              destructive: true,
              onTap: busy ? null : delete,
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
