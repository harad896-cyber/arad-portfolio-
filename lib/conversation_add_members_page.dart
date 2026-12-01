import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ConversationAddMembersPage extends StatefulWidget {
  final String conversationId;
  final String title;
  const ConversationAddMembersPage({super.key, required this.conversationId, required this.title});
  @override State<ConversationAddMembersPage> createState() => _ConversationAddMembersPageState();
}

class _ConversationAddMembersPageState extends State<ConversationAddMembersPage> {
  final db = Supabase.instance.client;
  final search = TextEditingController();
  List<Map<String,dynamic>> results = [];
  final Set<String> selected = {};
  Set<String> existing = {};
  bool loading = false;
  bool saving = false;
  String? error;

  Future<void> findPeople() async {
    final q = search.text.trim().replaceAll('%','').replaceAll(',','');
    if (q.length < 2) { setState(() { results = []; error = 'برای جستجو حداقل دو نویسه وارد کنید.'; }); return; }
    setState(() { loading = true; error = null; });
    try {
      final current = await db.from('conversation_members').select('user_id').eq('conversation_id', widget.conversationId);
      existing = List<Map<String,dynamic>>.from(current).map((r) => r['user_id'].toString()).toSet();
      final byName = await db.from('profiles').select('id,display_name,username,avatar_url').ilike('display_name','%$q%').limit(30);
      final byUsername = await db.from('profiles').select('id,display_name,username,avatar_url').ilike('username','%$q%').limit(30);
      final merged = <String,Map<String,dynamic>>{};
      for (final row in [...List<Map<String,dynamic>>.from(byName),...List<Map<String,dynamic>>.from(byUsername)]) {
        final id = row['id']?.toString() ?? '';
        if (id.isNotEmpty && !existing.contains(id) && id != db.auth.currentUser?.id) merged[id] = row;
      }
      if (!mounted) return;
      setState(() { results = merged.values.toList(); selected.removeWhere((id) => !merged.containsKey(id)); loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = 'جستجوی کاربران ناموفق بود: $e'; loading = false; });
    }
  }

  Future<void> addSelected() async {
    if (saving || selected.isEmpty) return;
    setState(() => saving = true);
    try {
      final count = await db.rpc('add_group_members', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_ids': selected.toList(),
      });
      if (!mounted) return;
      Navigator.pop(context, count);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('افزودن عضو ناموفق بود: $e')));
    } finally { if (mounted) setState(() => saving = false); }
  }

  @override void dispose() { search.dispose(); super.dispose(); }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('افزودن عضو به ${widget.title}')),
    body: Column(children: [
      Padding(padding: const EdgeInsets.all(12), child: TextField(
        controller: search,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => findPeople(),
        decoration: InputDecoration(
          hintText: 'نام یا نام کاربری',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: IconButton(onPressed: loading ? null : findPeople, icon: const Icon(Icons.search_rounded)),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        ),
      )),
      if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      if (loading) const LinearProgressIndicator(),
      Expanded(child: results.isEmpty
        ? Center(child: Text(loading ? 'در حال جستجو…' : 'برای پیدا کردن کاربر، نام یا نام کاربری را جستجو کنید.'))
        : ListView.builder(itemCount: results.length,itemBuilder: (context,index) {
            final person=results[index], id=person['id'].toString();
            final name=(person['display_name'] ?? person['username'] ?? 'کاربر').toString();
            final avatar=(person['avatar_url'] ?? '').toString();
            return CheckboxListTile(
              value: selected.contains(id),
              onChanged: (v)=>setState(()=>v==true?selected.add(id):selected.remove(id)),
              secondary: CircleAvatar(backgroundImage: avatar.isEmpty?null:NetworkImage(avatar),child: avatar.isEmpty?const Icon(Icons.person_outline_rounded):null),
              title: Text(name),
              subtitle: Text((person['username'] ?? '').toString().isEmpty?'':'@${person['username']}'),
            );
          })),
      SafeArea(top:false, child: Padding(padding: const EdgeInsets.all(12), child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: saving || selected.isEmpty ? null : addSelected,
          icon: saving ? const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)) : const Icon(Icons.person_add_alt_1_rounded),
          label: Text(saving ? 'در حال افزودن…' : 'افزودن ${selected.length} عضو'),
        ),
      ))),
    ]),
  );
}
