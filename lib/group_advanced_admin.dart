import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'polish_widgets.dart';

class GroupAdvancedAdminPage extends StatefulWidget {
  final String conversationId; final String title;
  const GroupAdvancedAdminPage({super.key,required this.conversationId,required this.title});
  @override State<GroupAdvancedAdminPage> createState()=>_GroupAdvancedAdminPageState();
}
class _GroupAdvancedAdminPageState extends State<GroupAdvancedAdminPage>{
  final db=Supabase.instance.client; bool loading=true,busy=false,owner=false;
  List<Map<String,dynamic>> requests=[],banned=[],removedMembers=[],pinned=[],messages=[],admins=[];
  Map<String,Map<String,dynamic>> profiles={};
  bool removedHistoryAvailable=true;
  String nameOf(String id)=>(profiles[id]?['display_name']??profiles[id]?['username']??'کاربر').toString();
  String avatarOf(String id)=>(profiles[id]?['avatar_url']??'').toString();
  void toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> load()async{
    try{
      final group=Map<String,dynamic>.from(await db.from('conversations').select('created_by,type').eq('id',widget.conversationId).single());
      final isOwner=db.auth.currentUser?.id!=null && group['created_by']?.toString()==db.auth.currentUser!.id && group['type']=='group';
      if(!isOwner){if(mounted)setState(() { owner=false; loading=false; });return;}
      final legacyRequests=List<Map<String,dynamic>>.from(await db.from('group_join_requests').select('id,user_id,created_at,status').eq('conversation_id',widget.conversationId).eq('status','pending').order('created_at',ascending:false))
          .map((r)=>{...r,'request_source':'legacy'}).toList();
      final unifiedRequests=List<Map<String,dynamic>>.from(await db.rpc('list_conversation_join_requests',params:{'p_conversation_id':widget.conversationId}) as List)
          .map((r)=>{...r,'request_source':'unified'}).toList();
      final rs=<Map<String,dynamic>>[...legacyRequests,...unifiedRequests]
        ..sort((a,b)=>(DateTime.tryParse('${b['created_at']??''}')??DateTime(1970))
            .compareTo(DateTime.tryParse('${a['created_at']??''}')??DateTime(1970)));
      final adminRows=List<Map<String,dynamic>>.from(await db.from('conversation_admins').select('user_id,role').eq('conversation_id',widget.conversationId).order('role'));
      final bs=List<Map<String,dynamic>>.from(await db.from('group_banned_members').select('user_id,reason,created_at').eq('conversation_id',widget.conversationId).order('created_at',ascending:false));
      var removedRows=<Map<String,dynamic>>[];
      var removedAvailable=true;
      try{
        removedRows=List<Map<String,dynamic>>.from(
          await db.rpc('list_group_removed_members',params:{'p_conversation_id':widget.conversationId}) as List,
        );
      }catch(error){
        removedAvailable=false;
        debugPrint('Removed-member history RPC unavailable: $error');
      }
      final ps=List<Map<String,dynamic>>.from(await db.from('group_pinned_messages').select('message_id,pinned_by,pinned_at').eq('conversation_id',widget.conversationId).order('pinned_at',ascending:false));
      final ms=List<Map<String,dynamic>>.from(await db.from('messages').select('id,sender_id,body,message_type,created_at').eq('conversation_id',widget.conversationId).order('created_at',ascending:false).limit(60));
      final ids=<String>{
        ...rs.map((x)=>x['user_id'].toString()),
        ...adminRows.map((x)=>x['user_id'].toString()),
        ...bs.map((x)=>x['user_id'].toString()),
        ...removedRows.map((x)=>x['user_id'].toString()),
        ...removedRows.where((x)=>x['removed_by']!=null).map((x)=>x['removed_by'].toString()),
        ...ms.map((x)=>x['sender_id'].toString()),
      };
      final prof=ids.isEmpty?<Map<String,dynamic>>[]:List<Map<String,dynamic>>.from(await db.from('profiles').select('id,display_name,username,avatar_url,is_verified').inFilter('id',ids.toList()));
      if(!mounted)return; setState(() {
        owner=true;
        requests=rs;
        admins=adminRows;
        banned=bs;
        removedMembers=removedRows;
        removedHistoryAvailable=removedAvailable;
        pinned=ps;
        messages=ms;
        profiles={for(final p in prof)p['id'].toString():p};
        loading=false;
      });
    }catch(e){if(mounted){setState(()=>loading=false);toast('مدیریت پیشرفته بارگذاری نشد: $e');}}
  }
  Future<void> review(String id,bool approve,{required bool legacy})async{
    if(!owner||busy)return;
    setState(()=>busy=true);
    try{
      if(legacy){
        await db.rpc('review_group_join_request',params:{'p_request_id':id,'p_approve':approve});
      }else{
        await db.rpc('review_conversation_join_request',params:{'p_request_id':id,'p_approve':approve});
      }
      toast(approve?'درخواست پذیرفته شد.':'درخواست رد شد.');
      await load();
    }catch(e){toast('عملیات ناموفق بود: $e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> restoreRemoved(String id)async{
    if(!owner||busy)return;
    final confirmed=await showDialog<bool>(
      context:context,
      builder:(dialog)=>AlertDialog(
        title:const Text('بازگرداندن عضو'),
        content:Text('${nameOf(id)} دوباره به گروه اضافه شود؟ دسترسی او با نقش عضو عادی فعال می‌شود و نقش مدیریتی قبلی بازنمی‌گردد.'),
        actions:[
          TextButton(
            onPressed:()=>Navigator.pop(dialog,false),
            child:const Text('انصراف'),
          ),
          FilledButton.icon(
            onPressed:()=>Navigator.pop(dialog,true),
            icon:const Icon(Icons.person_add_alt_1_rounded),
            label:const Text('بازگرداندن'),
          ),
        ],
      ),
    )??false;
    if(!confirmed||!mounted)return;
    setState(()=>busy=true);
    try{
      final restored=await db.rpc('restore_group_member',params:{
        'p_conversation_id':widget.conversationId,
        'p_user_id':id,
      });
      if(restored!=true){
        toast('این عضو قبلاً بازگردانده شده است.');
      }else{
        toast('عضو با نقش عادی به گروه بازگردانده شد.');
      }
      await load();
    }catch(error){
      toast('بازگردانی عضو ناموفق بود: $error');
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> unban(String id)async{if(!owner||busy)return;setState(()=>busy=true);try{await db.rpc('unban_group_member',params:{'p_conversation_id':widget.conversationId,'p_user_id':id});toast('محرومیت برداشته شد.');await load();}catch(e){toast('رفع محرومیت ناموفق بود: $e');}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> restrict(String id)async{
    if(!owner||busy)return;
    final form=await showDialog<Map<String,dynamic>>(context:context,builder:(d){
      bool msg=true,media=true,links=true;int duration=0;
      return StatefulBuilder(builder:(d,setD)=>AlertDialog(
        title:Text('محدودیت '+nameOf(id)),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('ارسال پیام'),value:msg,onChanged:(v)=>setD(()=>msg=v)),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('ارسال رسانه و فایل'),value:media,onChanged:(v)=>setD(()=>media=v)),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('ارسال لینک'),value:links,onChanged:(v)=>setD(()=>links=v)),
          const SizedBox(height:8),
          DropdownButtonFormField<int>(
            value:duration,
            decoration:const InputDecoration(labelText:'مدت محدودیت',border:OutlineInputBorder()),
            items:const [
              DropdownMenuItem(value:0,child:Text('دائمی تا لغو مدیر')),
              DropdownMenuItem(value:3600,child:Text('۱ ساعت')),
              DropdownMenuItem(value:86400,child:Text('۲۴ ساعت')),
              DropdownMenuItem(value:604800,child:Text('۷ روز')),
            ],
            onChanged:(v)=>setD(()=>duration=v??0),
          ),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(d),child:const Text('لغو')),
          FilledButton(onPressed:()=>Navigator.pop(d,{'msg':msg,'media':media,'links':links,'duration':duration}),child:const Text('اعمال محدودیت')),
        ],
      ));
    });
    if(form==null)return;
    setState(()=>busy=true);
    try{
      final seconds=(form['duration'] as num?)?.toInt()??0;
      final expires=seconds==0?null:DateTime.now().toUtc().add(Duration(seconds:seconds)).toIso8601String();
      await db.rpc('restrict_group_member',params:{
        'p_conversation_id':widget.conversationId,
        'p_user_id':id,
        'p_can_send_messages':form['msg']??true,
        'p_can_send_media':form['media']??true,
        'p_can_send_links':form['links']??true,
        'p_expires_at':expires,
      });
      toast(seconds==0?'محدودیت دائمی اعمال شد.':'محدودیت موقت اعمال شد.');
      await load();
    }catch(e){toast('اعمال محدودیت ناموفق بود: $e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> pin(String id) async {
    if (!owner || busy) return;
    setState(() => busy = true);
    try {
      await db.rpc('pin_group_message', params: {
        'p_conversation_id': widget.conversationId,
        'p_message_id': id,
      });
      toast('پیام سنجاق شد.');
      await load();
    } catch (e) {
      toast('سنجاق کردن ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> unpin(String id) async {
    if (!owner || busy) return;
    setState(() => busy = true);
    try {
      await db.rpc('unpin_group_message', params: {
        'p_conversation_id': widget.conversationId,
        'p_message_id': id,
      });
      toast('سنجاق برداشته شد.');
      await load();
    } catch (e) {
      toast('برداشتن سنجاق ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override void initState(){super.initState();load();}
  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('مدیریت پیشرفته')),
        body: const AppSkeletonList(count: 6),
      );
    }
    if (!owner) {
      return Scaffold(
        appBar: AppBar(title: const Text('مدیریت پیشرفته')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline_rounded, size: 48),
                const SizedBox(height: 12),
                const Text('این بخش فقط برای مالک گروه قابل دسترسی است.', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: load,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('بررسی دوباره'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final pinnedIds = pinned.map((p) => p['message_id'].toString()).toSet();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدیریت پیشرفته'),
        actions: [
          IconButton(
            tooltip: 'تازه‌سازی',
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('مدیران و اختیارات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(
                    'اختیارات نقش‌ها در «ماتریس دسترسی» تنظیم می‌شود تا یک مرجع واحد و هماهنگ وجود داشته باشد.',
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (admins.isEmpty)
                    const ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.admin_panel_settings_outlined),
                      title: Text('مدیر دیگری تعیین نشده است'),
                    ),
                  ...admins.map((m) {
                    final id = m['user_id'].toString();
                    final a = avatarOf(id);
                    return ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 19,
                        backgroundImage: a.isNotEmpty ? NetworkImage(a) : null,
                        child: a.isEmpty ? const Icon(Icons.person, size: 19) : null,
                      ),
                      title: Text(nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        id == db.auth.currentUser?.id ? 'مالک گروه' : (m['role'] == 'moderator' ? 'ناظر گروه' : (m['role'] == 'owner' ? 'مالک گروه' : 'مدیر گروه')),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              leading: const Icon(Icons.how_to_reg_rounded),
              title: const Text('درخواست‌های عضویت', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${requests.length} درخواست در انتظار بررسی'),
              children: requests.isEmpty
                  ? [const ListTile(dense: true, title: Text('درخواستی برای بررسی وجود ندارد.'))]
                  : requests.map((r) {
                      final id = r['user_id'].toString();
                      final a = avatarOf(id);
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 19,
                          backgroundImage: a.isNotEmpty ? NetworkImage(a) : null,
                          child: a.isEmpty ? const Icon(Icons.person, size: 19) : null,
                        ),
                        title: Text(nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(r['request_source']=='legacy' ? 'درخواست قدیمی عضویت' : 'درخواست عضویت از لینک امن'),
                        trailing: Wrap(
                          spacing: 0,
                          children: [
                            IconButton(
                              tooltip: 'رد درخواست',
                              onPressed: busy ? null : () => review(r['id'].toString(), false, legacy: r['request_source']=='legacy'),
                              icon: const Icon(Icons.close_rounded),
                            ),
                            IconButton(
                              tooltip: 'پذیرش درخواست',
                              onPressed: busy ? null : () => review(r['id'].toString(), true, legacy: r['request_source']=='legacy'),
                              icon: const Icon(Icons.check_rounded),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              leading: const Icon(Icons.person_add_alt_1_rounded),
              title: const Text('اعضای حذف‌شده', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(removedHistoryAvailable ? '${removedMembers.length} نفر' : 'تاریخچه نیاز به به‌روزرسانی پایگاه داده دارد'),
              children: !removedHistoryAvailable
                  ? [const ListTile(
                      dense: true,
                      title: Text('برای فعال‌شدن فهرست حذف‌شده‌ها، مهاجرت پایگاه داده باید اجرا شود.'),
                    )]
                  : removedMembers.isEmpty
                      ? [const ListTile(dense: true, title: Text('عضو حذف‌شده‌ای برای بازگردانی وجود ندارد.'))]
                      : removedMembers.map((r) {
                          final id = r['user_id'].toString();
                          final removedAt = DateTime.tryParse('${r['removed_at'] ?? ''}')?.toLocal();
                          final removedAtLabel = removedAt == null
                              ? 'زمان حذف نامشخص'
                              : 'حذف در ${removedAt.year}/${removedAt.month.toString().padLeft(2,'0')}/${removedAt.day.toString().padLeft(2,'0')}';
                          final actorId = r['removed_by']?.toString() ?? '';
                          final actorLabel = actorId.isEmpty ? '' : ' • توسط ${nameOf(actorId)}';
                          final previousRole = (r['previous_role'] ?? 'member').toString();
                          final roleLabel = previousRole == 'admin'
                              ? 'مدیر'
                              : previousRole == 'moderator'
                                  ? 'ناظر'
                                  : 'عضو';
                          final avatar = avatarOf(id);
                          return ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 19,
                              backgroundImage: avatar.isNotEmpty ? NetworkImage(avatar) : null,
                              child: avatar.isEmpty ? const Icon(Icons.person, size: 19) : null,
                            ),
                            title: Text(nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('$removedAtLabel • نقش قبلی: $roleLabel$actorLabel',
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                            trailing: TextButton.icon(
                              onPressed: busy ? null : () => restoreRemoved(id),
                              icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                              label: const Text('بازگردانی'),
                            ),
                          );
                        }).toList(),
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              leading: const Icon(Icons.block_rounded),
              title: const Text('محروم‌شده‌ها', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${banned.length} نفر'),
              children: banned.isEmpty
                  ? [const ListTile(dense: true, title: Text('عضو محروم‌شده‌ای وجود ندارد.'))]
                  : banned.map((b) {
                      final id = b['user_id'].toString();
                      final a = avatarOf(id);
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 19,
                          backgroundImage: a.isNotEmpty ? NetworkImage(a) : null,
                          child: a.isEmpty ? const Icon(Icons.person, size: 19) : null,
                        ),
                        title: Text(nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text((b['reason'] ?? 'بدون دلیل').toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: Wrap(
                          spacing: 0,
                          children: [
                            IconButton(
                              tooltip: 'رفع محرومیت',
                              onPressed: busy ? null : () => unban(id),
                              icon: const Icon(Icons.lock_open_rounded),
                            ),
                            IconButton(
                              tooltip: 'تنظیم محدودیت',
                              onPressed: busy ? null : () => restrict(id),
                              icon: const Icon(Icons.tune_rounded),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
            ),
          ),

        ],
      ),
    );
  }
}
