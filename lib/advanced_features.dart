import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:local_auth/local_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'polish_widgets.dart';
import 'chat_background_page.dart';
import 'secret_chat.dart';

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = <({IconData icon, String title, String subtitle, String tag, Widget page, Color accent})>[
      (icon: Icons.wallpaper_rounded, title: 'پس‌زمینه‌های زنده', subtitle: 'فضای گفتگو را با تصویر، رنگ و الگو شخصی کن.', tag: 'شخصی‌سازی', page: const ChatBackgroundPage(), accent: const Color(0xFF8B78E8)),
      (icon: Icons.folder_special_rounded, title: 'پوشه‌های هوشمند', subtitle: 'گفتگوها را با دسته‌بندی دلخواه مرتب کن.', tag: 'نظم‌دهی', page: const ChatFolderManagerPage(), accent: const Color(0xFF36AFA0)),
      (icon: Icons.lock_person_rounded, title: 'گفتگوی محرمانه', subtitle: 'برای گفتگوهای دونفره، فضای جداگانه باز کن.', tag: 'حریم خصوصی', page: const _SecretChatEntryPage(), accent: const Color(0xFFDBA64C)),
      (icon: Icons.hourglass_bottom_rounded, title: 'پیام‌های زمان‌دار', subtitle: 'برای پیام‌های جدید، زمان انقضا تعیین کن.', tag: 'کنترل پیام', page: const MessageAutoDeletePage(), accent: const Color(0xFF4F9BDB)),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('امکانات پیشرفته'),
        centerTitle: false,
        scrolledUnderElevation: 0,
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 22),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [scheme.primary, Color.lerp(scheme.primary, scheme.tertiary, .55) ?? scheme.tertiary],
                  ),
                  boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: .20), blurRadius: 24, offset: const Offset(0, 10))],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                        width: 46, height: 46,
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(15), border: Border.all(color: Colors.white.withValues(alpha: .24))),
                        child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 25),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .14), borderRadius: BorderRadius.circular(20)),
                        child: const Text('GAPRESAN+', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
                      ),
                    ]),
                    const SizedBox(height: 17),
                    const Text('پیام‌رسان، به سبک خودت', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 7),
                    Text('ابزارهای کاربردی برای کنترل بهتر گفتگوها، امنیت بیشتر و تجربه‌ای شخصی‌تر.', style: TextStyle(color: Colors.white.withValues(alpha: .88), height: 1.65, fontSize: 13)),
                    const SizedBox(height: 16),
                    Row(children: [
                      _FeatureMetric(label: 'قابلیت‌های آماده', value: '۴'),
                      const SizedBox(width: 10),
                      _FeatureMetric(label: 'دسته‌بندی', value: '۳'),
                    ]),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Row(children: [
                Expanded(child: Text('ابزارهای شما', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900))),
                Text('همه متصل به برنامه', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                const SizedBox(width: 5),
                Icon(Icons.verified_rounded, color: scheme.primary, size: 16),
              ]),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 28),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.crossAxisExtent;
                final columns = width >= 700 ? 3 : width >= 440 ? 2 : 1;
                return SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final item = items[index];
                      return _AdvancedFeatureCard(
                        icon: item.icon,
                        title: item.title,
                        subtitle: item.subtitle,
                        tag: item.tag,
                        accent: item.accent,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => item.page)),
                      );
                    },
                    childCount: items.length,
                  ),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: columns == 1 ? 126 : 172,
                  ),
                );
              },
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 26),
              child: Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: scheme.outlineVariant.withValues(alpha: .55)),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.shield_outlined, color: scheme.primary),
                  const SizedBox(width: 11),
                  Expanded(child: Text('فقط قابلیت‌هایی نمایش داده می‌شوند که در نسخه فعلی به صفحه و عملکرد برنامه متصل‌اند؛ گزینه آزمایشی یا نمایشی با ابزار فعال اشتباه گرفته نمی‌شود.', style: TextStyle(color: scheme.onSurfaceVariant, height: 1.6, fontSize: 12))),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureMetric extends StatelessWidget {
  final String label;
  final String value;
  const _FeatureMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .13), borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.white.withValues(alpha: .18))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
      const SizedBox(width: 7),
      Text(label, style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 10, fontWeight: FontWeight.w600)),
    ]),
  );
}

class _AdvancedFeatureCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String tag;
  final Color accent;
  final VoidCallback onTap;
  const _AdvancedFeatureCard({required this.icon, required this.title, required this.subtitle, required this.tag, required this.accent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: scheme.outlineVariant.withValues(alpha: .55)),
          ),
          child: Row(children: [
            Container(
              width: 48, height: 48,
              decoration: BoxDecoration(color: accent.withValues(alpha: .13), borderRadius: BorderRadius.circular(16)),
              child: Icon(icon, color: accent, size: 25),
            ),
            const SizedBox(width: 13),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(tag, style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                const SizedBox(height: 4),
                Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11, height: 1.35)),
              ],
            )),
            const SizedBox(width: 5),
            Icon(Icons.arrow_forward_ios_rounded, size: 15, color: scheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

class _SecretChatEntryPage extends StatelessWidget {
  const _SecretChatEntryPage();

  @override
  Widget build(BuildContext context) => const _SecretChatLauncher();
}

class _SecretChatLauncher extends StatefulWidget {
  const _SecretChatLauncher();

  @override
  State<_SecretChatLauncher> createState() => _SecretChatLauncherState();
}

class _SecretChatLauncherState extends State<_SecretChatLauncher> {
  final supabase = Supabase.instance.client;
  bool loading = false;

  Future<void> _openSecretChat() async {
    if (loading) return;
    final uid = supabase.auth.currentUser?.id;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('برای باز کردن گفتگوی محرمانه ابتدا وارد حساب شوید.')),
      );
      return;
    }
    setState(() => loading = true);
    try {
      final memberships = List<Map<String, dynamic>>.from(
        await supabase.from('conversation_members').select('conversation_id').eq('user_id', uid),
      );
      final directIds = <String>[];
      for (final row in memberships) {
        final id = row['conversation_id'].toString();
        final members = List<Map<String, dynamic>>.from(
          await supabase.from('conversation_members').select('user_id').eq('conversation_id', id),
        );
        if (members.length == 2) directIds.add(id);
      }
      if (!mounted) return;
      if (directIds.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('هنوز گفتگوی دونفره‌ای ندارید.')),
        );
        return;
      }
      String? selected = directIds.first;
      final id = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('انتخاب گفتگوی محرمانه'),
          content: DropdownButtonFormField<String>(
            value: selected,
            items: directIds.map((id) => DropdownMenuItem(value: id, child: Text('گفتگو • ${id.substring(0, id.length > 8 ? 8 : id.length)}'))).toList(),
            onChanged: (value) => selected = value,
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('لغو')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, selected), child: const Text('باز کردن')),
          ],
        ),
      );
      if (id == null || !mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SecretChatPage(conversationId: id, title: 'گفتگوی محرمانه')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('باز کردن گفتگوی محرمانه ناموفق بود: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('گفتگوی محرمانه')),
    body: Center(
      child: FilledButton.icon(
        onPressed: loading ? null : _openSecretChat,
        icon: loading
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.lock_rounded),
        label: const Text('انتخاب گفتگوی دونفره'),
      ),
    ),
  );
}

class MessageAutoDeletePage extends StatefulWidget {
  const MessageAutoDeletePage({super.key});
  @override State<MessageAutoDeletePage> createState() => _MessageAutoDeletePageState();
}
class _MessageAutoDeletePageState extends State<MessageAutoDeletePage> {
  final supabase = Supabase.instance.client;
  bool loading = true, saving = false;
  List<Map<String,dynamic>> chats = [];
  Map<String,int> ttl = {};
  String? selected;
  static const options = <int, String>{0:'خاموش',86400:'۱ روز',604800:'۷ روز',2592000:'۳۰ روز'};
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    try {
      final uid=supabase.auth.currentUser?.id; if(uid==null)return;
      final ms=List<Map<String,dynamic>>.from(await supabase.from('conversation_members').select('conversation_id').eq('user_id',uid));
      final ids=ms.map((e)=>e['conversation_id']).toList();
      if(ids.isEmpty){if(mounted)setState(()=>loading=false);return;}
      chats=List<Map<String,dynamic>>.from(await supabase.from('conversations').select('id,type,title').inFilter('id',ids));
      final rows=List<Map<String,dynamic>>.from(await supabase.from('message_ttl').select('conversation_id,ttl_seconds').inFilter('conversation_id',ids));
      ttl={for(final r in rows) r['conversation_id'].toString():(r['ttl_seconds'] as num).toInt()};
      selected=chats.first['id'].toString();
    }catch(e){if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('بارگذاری حذف خودکار ناموفق بود: $e')));}
    if(mounted)setState(()=>loading=false);
  }
  Future<void> _save(int seconds) async {
    final id=selected; final uid=supabase.auth.currentUser?.id; if(id==null||uid==null)return;
    setState(()=>saving=true);
    try {
      if(seconds==0){await supabase.from('message_ttl').delete().eq('conversation_id',id);} else {await supabase.from('message_ttl').upsert({'conversation_id':id,'ttl_seconds':seconds,'enabled_by':uid,'updated_at':DateTime.now().toUtc().toIso8601String()});}
      ttl[id]=seconds; if(mounted){setState((){}); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تنظیم حذف خودکار ذخیره شد.')));}
    }catch(e){if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ذخیره تنظیم ناموفق بود: $e')));}finally{if(mounted)setState(()=>saving=false);}
  }
  @override Widget build(BuildContext context){
    final current=ttl[selected]??0;
    return Scaffold(appBar:AppBar(title:const Text('حذف خودکار پیام‌ها')),body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
      const Card(child:Padding(padding:EdgeInsets.all(16),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.timer_outlined),SizedBox(width:12),Expanded(child:Text('پس از انتخاب زمان، پیام‌های جدید این گفتگو در Backend زمان انقضا می‌گیرند و حذف آن‌ها توسط سرویس زمان‌بندی‌شده انجام می‌شود.'))]))),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(value:selected,decoration:const InputDecoration(labelText:'گفتگو'),items:chats.map((c)=>DropdownMenuItem(value:c['id'].toString(),child:Text((c['title']??(c['type']=='group'?'گروه':c['type']=='channel'?'کانال':'گفتگو')).toString()))).toList(),onChanged:(v)=>setState(()=>selected=v)),
      const SizedBox(height:18),
      ...options.entries.map((e)=>Card(child:RadioListTile<int>(value:e.key,groupValue:current,title:Text(e.value,style:const TextStyle(fontWeight:FontWeight.w700)),subtitle:e.key==0?const Text('پیام‌ها حذف خودکار نمی‌شوند.'):const Text('برای پیام‌های جدید'),onChanged:saving?null:(v){if(v!=null)_save(v);}))),
    ]));
  }
}

class ChatFolderManagerPage extends StatefulWidget {
  const ChatFolderManagerPage({super.key});
  @override State<ChatFolderManagerPage> createState() => _ChatFolderManagerPageState();
}

class _ChatFolderManagerPageState extends State<ChatFolderManagerPage> {
  final supabase = Supabase.instance.client;
  bool loading = true;
  List<Map<String, dynamic>> folders = [];
  List<Map<String, dynamic>> conversations = [];
  Map<String, Set<String>> assignments = {};
  String? selectedFolderId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) return;
      final folderRows = List<Map<String, dynamic>>.from(
        await supabase.from('chat_folders').select('id,name,icon_name,sort_order').eq('user_id', uid).order('sort_order').order('created_at'),
      );
      final memberRows = List<Map<String, dynamic>>.from(
        await supabase.from('conversation_members').select('conversation_id').eq('user_id', uid),
      );
      final ids = memberRows.map((e) => e['conversation_id']).toList();
      final convRows = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await supabase.from('conversations').select('id,type,title,avatar_url,description,username').inFilter('id', ids),
            );

      final peerIds = <String>{};
      final membersByConversation = <String, List<String>>{};
      if (ids.isNotEmpty) {
        final allMembers = List<Map<String, dynamic>>.from(
          await supabase.from('conversation_members').select('conversation_id,user_id').inFilter('conversation_id', ids),
        );
        for (final row in allMembers) {
          final cid = row['conversation_id'].toString();
          final uidValue = row['user_id'].toString();
          (membersByConversation[cid] ??= <String>[]).add(uidValue);
          if (uidValue != uid && convRows.any((c) => c['id'].toString() == cid && c['type'] == 'direct')) {
            peerIds.add(uidValue);
          }
        }
      }

      final profiles = peerIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await supabase.from('profiles').select('id,display_name,username,avatar_url').inFilter('id', peerIds.toList()),
            );
      final profileMap = {for (final p in profiles) p['id'].toString(): p};

      final enriched = convRows.map((c) {
        final copy = Map<String, dynamic>.from(c);
        if (copy['type'] == 'direct') {
          final peerId = (membersByConversation[copy['id'].toString()] ?? const <String>[])
              .firstWhere((id) => id != uid, orElse: () => '');
          copy['_title'] = profileMap[peerId]?['display_name'] ?? profileMap[peerId]?['username'] ?? 'گفتگوی خصوصی';
          copy['_avatar'] = profileMap[peerId]?['avatar_url'] ?? '';
        } else {
          copy['_title'] = copy['title'] ?? (copy['type'] == 'group' ? 'گروه' : 'کانال');
          copy['_avatar'] = copy['avatar_url'] ?? '';
        }
        return copy;
      }).toList()
        ..sort((a, b) => a['_title'].toString().compareTo(b['_title'].toString()));

      final itemRows = folderRows.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await supabase.from('chat_folder_items').select('folder_id,conversation_id').inFilter('folder_id', folderRows.map((f) => f['id']).toList()),
            );
      final map = <String, Set<String>>{};
      for (final f in folderRows) {
        map[f['id'].toString()] = <String>{};
      }
      for (final row in itemRows) {
        (map[row['folder_id'].toString()] ??= <String>{}).add(row['conversation_id'].toString());
      }

      if (!mounted) return;
      setState(() {
        folders = folderRows;
        conversations = enriched;
        assignments = map;
        selectedFolderId = selectedFolderId != null && map.containsKey(selectedFolderId) ? selectedFolderId : (folderRows.isEmpty ? null : folderRows.first['id'].toString());
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('پوشه‌ها بارگذاری نشد: ' + e.toString())));
      }
    }
  }

  Future<void> _createFolder() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('پوشه جدید'),
        content: TextField(controller: controller, autofocus: true, maxLength: 40, decoration: const InputDecoration(labelText: 'نام پوشه')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('لغو')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('ساخت')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    try {
      final uid = supabase.auth.currentUser!.id;
      await supabase.from('chat_folders').insert({'user_id': uid, 'name': name.trim(), 'sort_order': folders.length});
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت پوشه ناموفق بود: ' + e.toString())));
    }
  }

  Future<void> _renameFolder(Map<String, dynamic> folder) async {
    final controller = TextEditingController(text: folder['name']?.toString() ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ویرایش نام پوشه'),
        content: TextField(controller: controller, autofocus: true, maxLength: 40, decoration: const InputDecoration(labelText: 'نام پوشه')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('لغو')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('ذخیره')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    try {
      await supabase.from('chat_folders').update({'name': name}).eq('id', folder['id']);
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ویرایش پوشه ناموفق بود: ' + e.toString())));
    }
  }

  Future<void> _deleteFolder(Map<String, dynamic> folder) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف پوشه؟'),
        content: Text('پوشه «' + (folder['name']?.toString() ?? '') + '» و فقط تنظیم دسته‌بندی آن حذف می‌شود. گفتگوها حذف نمی‌شوند.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لغو')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    ) ?? false;
    if (!ok) return;
    try {
      await supabase.from('chat_folders').delete().eq('id', folder['id']);
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حذف پوشه ناموفق بود: ' + e.toString())));
    }
  }

  Future<void> _toggleConversation(String conversationId, bool selected) async {
    final folderId = selectedFolderId;
    if (folderId == null) return;
    try {
      if (selected) {
        await supabase.from('chat_folder_items').upsert({'folder_id': folderId, 'conversation_id': conversationId});
      } else {
        await supabase.from('chat_folder_items').delete().eq('folder_id', folderId).eq('conversation_id', conversationId);
      }
      setState(() {
        final set = assignments[folderId] ??= <String>{};
        if (selected) {
          set.add(conversationId);
        } else {
          set.remove(conversationId);
        }
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تغییر دسته‌بندی ناموفق بود: ' + e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = selectedFolderId;
    final assigned = selected == null ? <String>{} : (assignments[selected] ?? <String>{});
    return Scaffold(
      appBar: AppBar(
        title: const Text('پوشه‌های گفتگو'),
        actions: [
          IconButton(onPressed: _createFolder, tooltip: 'پوشه جدید', icon: const Icon(Icons.create_new_folder_outlined)),
          if (selected != null)
            PopupMenuButton<String>(
              onSelected: (v) {
                final folder = folders.firstWhere((f) => f['id'].toString() == selected);
                if (v == 'rename') _renameFolder(folder);
                if (v == 'delete') _deleteFolder(folder);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rename', child: Text('تغییر نام')),
                PopupMenuItem(value: 'delete', child: Text('حذف پوشه')),
              ],
            ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (folders.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: Row(
                      children: folders.map((folder) {
                        final id = folder['id'].toString();
                        return Padding(
                          padding: const EdgeInsets.only(left: 7),
                          child: ChoiceChip(
                            selected: id == selected,
                            avatar: const Icon(Icons.folder_rounded, size: 17),
                            label: Text(folder['name'].toString()),
                            onSelected: (_) => setState(() => selectedFolderId = id),
                          ),
                        );
                      }).toList(),
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('هنوز پوشه‌ای نساخته‌اید. از دکمه + یک پوشه بسازید.', textAlign: TextAlign.center),
                  ),
                if (selected != null)
                  Expanded(
                    child: conversations.isEmpty
                        ? const Center(child: Text('گفتگویی برای دسته‌بندی وجود ندارد.'))
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                            itemCount: conversations.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final c = conversations[i];
                              final id = c['id'].toString();
                              final checked = assigned.contains(id);
                              final title = c['_title']?.toString() ?? 'گفتگو';
                              final type = c['type']?.toString() ?? 'direct';
                              final avatarUrl = c['_avatar']?.toString() ?? '';
                              final icon = type == 'group' ? Icons.groups_rounded : type == 'channel' ? Icons.campaign_rounded : Icons.person_rounded;
                              return Card(
                                child: CheckboxListTile(
                                  value: checked,
                                  onChanged: (v) => _toggleConversation(id, v == true),
                                  secondary: CircleAvatar(
                                    backgroundImage: avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                                    child: avatarUrl.isEmpty ? Icon(icon) : null,
                                  ),
                                  title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  subtitle: Text(type == 'group' ? 'گروه' : type == 'channel' ? 'کانال' : 'گفتگوی خصوصی'),
                                ),
                              );
                            },
                          ),
                  )
                else
                  const Expanded(child: Center(child: Icon(Icons.folder_copy_outlined, size: 72))),
              ],
            ),
    );
  }
}

class _FeatureItem {
  final IconData icon; final String title; final String subtitle; final VoidCallback action;
  _FeatureItem(this.icon, this.title, this.subtitle, this.action);
}

class _FeatureSearchDelegate extends SearchDelegate<String> {
  @override
  List<Widget>? buildActions(BuildContext context) => [if (query.isNotEmpty) IconButton(onPressed: () => query = '', icon: const Icon(Icons.clear))];
  @override
  Widget? buildLeading(BuildContext context) => IconButton(onPressed: () => close(context, ''), icon: const Icon(Icons.arrow_back));
  @override
  Widget buildResults(BuildContext context) => Center(child: Text(query.isEmpty ? 'جستجو کنید' : 'جستجو برای «$query»'));
  @override
  Widget buildSuggestions(BuildContext context) => const Center(child: Text('کاربر، گفتگو یا پیام را جستجو کنید'));
}


String _normalizeSettingsPinDigits(String value) => value.runes.map((rune) {
  if (rune >= 0x06F0 && rune <= 0x06F9) return String.fromCharCode(0x30 + rune - 0x06F0);
  if (rune >= 0x0660 && rune <= 0x0669) return String.fromCharCode(0x30 + rune - 0x0660);
  return String.fromCharCode(rune);
}).join();

class AppLockSettingsPage extends StatefulWidget {
  const AppLockSettingsPage({super.key});
  @override State<AppLockSettingsPage> createState() => _AppLockSettingsPageState();
}

class _AppLockSettingsPageState extends State<AppLockSettingsPage> {
  @override
  void initState() {
    super.initState();
    _disablePinLock();
  }

  Future<void> _disablePinLock() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('app_lock_enabled', false);
    await prefs.setBool('app_lock_biometric', false);
    await const FlutterSecureStorage().delete(key: 'app_lock_pin');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('قفل برنامه')),
    body: ListView(padding: const EdgeInsets.all(16), children: const [
      Card(child: ListTile(
        leading: Icon(Icons.lock_open_rounded),
        title: Text('قفل PIN غیرفعال است'),
        subtitle: Text('قفل عددی و قفل اثر انگشت برای ورود به پیام‌رسان خاموش است.'),
      )),
      SizedBox(height: 12),
      Text('برای ورود به پیام‌رسان، PIN برنامه درخواست نمی‌شود.'),
    ]),
  );
}
