import 'dart:convert';
import 'dart:math' as math;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'polish_widgets.dart';
import 'chat_background_page.dart';
import 'secret_chat.dart';

/// Device-local app lock. The PIN is never stored in plaintext; only a salted
/// PBKDF2 hash is kept in Android/iOS secure storage.
class AppLockService {
  AppLockService._();

  static const _storage = FlutterSecureStorage();
  static const _enabledKey = 'app_lock_enabled';
  static const _hashKey = 'app_lock_pin_hash';
  static const _saltKey = 'app_lock_pin_salt';
  static final ValueNotifier<bool> enabledNotifier = ValueNotifier<bool>(false);
  static final _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 120000,
    bits: 256,
  );

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_enabledKey) == true &&
        await _storage.read(key: _hashKey) != null &&
        await _storage.read(key: _saltKey) != null;
    enabledNotifier.value = enabled;
    return enabled;
  }

  static Future<bool> hasPin() async =>
      await _storage.read(key: _hashKey) != null &&
      await _storage.read(key: _saltKey) != null;

  static Future<void> setEnabled(bool value) async {
    if (value && !await hasPin()) {
      throw StateError('ابتدا برای قفل برنامه یک رمز بسازید.');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
    enabledNotifier.value = value;
  }

  static Future<void> setPin(String pin) async {
    if (pin.length < 4 ||
        pin.length > 8 ||
        pin.codeUnits.any((unit) => unit < 48 || unit > 57)) {
      throw ArgumentError('رمز باید بین ۴ تا ۸ رقم باشد.');
    }
    final random = math.Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final key = await _kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: salt,
    );
    await _storage.write(key: _saltKey, value: base64Encode(salt));
    await _storage.write(
      key: _hashKey,
      value: base64Encode(await key.extractBytes()),
    );
    await setEnabled(true);
  }

  static Future<bool> verifyPin(String pin) async {
    final saltValue = await _storage.read(key: _saltKey);
    final hashValue = await _storage.read(key: _hashKey);
    if (saltValue == null || hashValue == null) return false;
    try {
      final salt = base64Decode(saltValue);
      final expected = base64Decode(hashValue);
      final key = await _kdf.deriveKey(
        secretKey: SecretKey(utf8.encode(pin)),
        nonce: salt,
      );
      final actual = await key.extractBytes();
      if (actual.length != expected.length) return false;
      var difference = 0;
      for (var i = 0; i < actual.length; i++) {
        difference |= actual[i] ^ expected[i];
      }
      return difference == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, false);
    enabledNotifier.value = false;
    await _storage.delete(key: _hashKey);
    await _storage.delete(key: _saltKey);
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
  @override
  State<AppLockSettingsPage> createState() => _AppLockSettingsPageState();
}

class _AppLockSettingsPageState extends State<AppLockSettingsPage> {
  bool loading = true;
  bool enabled = false;
  bool hasPin = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final values = await Future.wait<bool>([
        AppLockService.isEnabled(),
        AppLockService.hasPin(),
      ]);
      if (!mounted) return;
      setState(() {
        enabled = values[0];
        hasPin = values[1];
        loading = false;
      });
    } catch (error) {
      if (mounted) setState(() => loading = false);
      debugPrint('App lock settings load failed: $error');
    }
  }

  Future<String?> _askPin({required String title, String hint = 'رمز ۴ تا ۸ رقمی'}) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 8,
          decoration: InputDecoration(hintText: hint, counterText: ''),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('تأیید')),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _createPin() async {
    final first = await _askPin(title: 'ساخت رمز قفل برنامه');
    if (first == null || !mounted) return;
    if (first.length < 4 ||
        first.length > 8 ||
        first.codeUnits.any((unit) => unit < 48 || unit > 57)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
).hasMatch(first)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز باید بین ۴ تا ۸ رقم باشد.')));
      return;
    }
    final second = await _askPin(title: 'تکرار رمز قفل برنامه', hint: 'همان رمز را دوباره وارد کنید');
    if (second == null || !mounted) return;
    if (first != second) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دو رمز یکسان نیستند.')));
      return;
    }
    setState(() => busy = true);
    try {
      await AppLockService.setPin(first);
      if (mounted) {
        setState(() { enabled = true; hasPin = true; });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قفل برنامه فعال شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت رمز ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    if (value && !hasPin) {
      await _createPin();
      return;
    }
    if (!value) {
      final pin = await _askPin(title: 'برای خاموش‌کردن قفل، رمز فعلی را وارد کنید');
      if (pin == null || !mounted) return;
      setState(() => busy = true);
      try {
        if (!await AppLockService.verifyPin(pin)) {
          throw StateError('رمز فعلی درست نیست.');
        }
        await AppLockService.setEnabled(false);
        if (mounted) setState(() => enabled = false);
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    try {
      await AppLockService.setEnabled(true);
      if (mounted) setState(() => enabled = true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _changePin() async {
    final oldPin = await _askPin(title: 'رمز فعلی را وارد کنید');
    if (oldPin == null || !mounted) return;
    if (!await AppLockService.verifyPin(oldPin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز فعلی درست نیست.')));
      return;
    }
    await _createPin();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('قفل برنامه')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    value: enabled,
                    onChanged: busy ? null : _toggle,
                    secondary: Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: scheme.primary),
                    title: const Text('قفل با رمز عددی', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(enabled ? 'برای بازکردن گپ‌رسان، رمز لازم است.' : 'برای محافظت از برنامه یک رمز محلی بسازید.'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.password_rounded),
                    title: Text(hasPin ? 'تغییر رمز قفل' : 'ساخت رمز قفل'),
                    subtitle: const Text('رمز ۴ تا ۸ رقمی به‌صورت هش‌شده در حافظه امن دستگاه نگهداری می‌شود.'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: busy ? null : hasPin ? _changePin : _createPin,
                  ),
                ),
                if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}

class AdvancedFeaturesPage extends StatelessWidget {
  const AdvancedFeaturesPage({super.key});

  static const _features = <_FeatureSpec>[
    _FeatureSpec(Icons.wallpaper_rounded, 'پس‌زمینه‌های زنده', 'فضای گفتگو را با حال‌وهوای دلخواهت بساز', 'شخصی‌سازی', Color(0xFF9B8CFF), '01', _FeatureDestination.backgrounds),
    _FeatureSpec(Icons.folder_copy_rounded, 'پوشه‌های هوشمند', 'گپ‌ها را مرتب و همیشه دم‌دست نگه دار', 'بهره‌وری', Color(0xFF43D6B2), '02', _FeatureDestination.folders),
    _FeatureSpec(Icons.lock_person_rounded, 'گفتگوی محرمانه', 'برای گفتگوهای خصوصی، فضای جدا باز کن', 'حریم خصوصی', Color(0xFFFFC46B), '03', _FeatureDestination.secret),
    _FeatureSpec(Icons.timer_rounded, 'پیام‌های زمان‌دار', 'برای پیام‌های تازه، زمان انقضا تعیین کن', 'کنترل پیام', Color(0xFF63B8FF), '04', _FeatureDestination.expiry),
  ];

  Widget _open(BuildContext context, _FeatureDestination destination) {
    switch (destination) {
      case _FeatureDestination.backgrounds: return const ChatBackgroundPage();
      case _FeatureDestination.folders: return const ChatFolderManagerPage();
      case _FeatureDestination.secret: return const _SecretChatEntryPage();
      case _FeatureDestination.expiry: return const MessageAutoDeletePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D19),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فضای اختصاصی تو', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
            SizedBox(height: 2),
            Text('GAPRESAN STUDIO', style: TextStyle(fontSize: 9, letterSpacing: 2.2, fontWeight: FontWeight.w800, color: Color(0xFF8995B3))),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(end: 16),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .10))),
            child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB6A9FF), size: 19),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 25),
            child: _StudioHero(),
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 13),
            child: Row(children: [
              const Expanded(child: Text('ابزارهای تجربه تو', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
              Text('۴ قابلیت', style: TextStyle(color: colors.onSurfaceVariant.withValues(alpha: .9), fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 620 ? 3 : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _features[index];
                  return _StudioFeatureCard(
                    spec: item,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _open(context, item.destination))),
                  );
                }, childCount: _features.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 184,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: const Color(0xFF111A2B),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: .07)),
              ),
              child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF65D7B5), size: 20),
                SizedBox(width: 11),
                Expanded(child: Text('ابزارها به قابلیت‌های موجود گپ‌رسان متصل‌اند؛ تنظیمات و اطلاعات گفتگوهای فعلی حفظ می‌شوند.', style: TextStyle(color: Color(0xFFAAB5CA), height: 1.65, fontSize: 11.5))),
              ]),
            ),
          )),
        ],
      ),
    );
  }
}

enum _FeatureDestination { backgrounds, folders, secret, expiry }

class _FeatureSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color accent;
  final String number;
  final _FeatureDestination destination;
  const _FeatureSpec(this.icon, this.title, this.subtitle, this.category, this.accent, this.number, this.destination);
}

class _StudioHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 208,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF202C50), Color(0xFF121B32), Color(0xFF101626)]),
        border: Border.all(color: const Color(0xFF8998D8).withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: const Color(0xFF5968D8).withValues(alpha: .17), blurRadius: 35, offset: const Offset(0, 16))],
      ),
      child: Stack(children: [
        Positioned(top: -74, left: -45, child: Container(width: 220, height: 220, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .18), width: 1.2)))),
        Positioned(top: -42, left: -12, child: Container(width: 154, height: 154, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF9B8CFF).withValues(alpha: .12), width: 1.2)))),
        Positioned(top: 25, left: 25, child: Icon(Icons.blur_on_rounded, size: 90, color: Colors.white.withValues(alpha: .035))),
        Padding(
          padding: const EdgeInsets.all(21),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF9B8CFF).withValues(alpha: .18), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFC5BCFF), size: 20)),
              const SizedBox(width: 10),
              const Text('YOUR MESSENGER, REIMAGINED', style: TextStyle(color: Color(0xFFB7C2E4), fontSize: 9, letterSpacing: 1.25, fontWeight: FontWeight.w800)),
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF8F80F4).withValues(alpha: .16), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFFB4A9FF).withValues(alpha: .25))), child: const Text('PLUS', style: TextStyle(color: Color(0xFFD4CEFF), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1))),
            ]),
            const Spacer(),
            const Text('گپ‌رسان؛\nفراتر از یک گفتگو', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.35, fontWeight: FontWeight.w900, letterSpacing: -.4)),
            const SizedBox(height: 7),
            const Text('فضای گفتگو را مطابق سلیقه و نیازت تنظیم کن.', style: TextStyle(color: Color(0xFFB6C0D6), fontSize: 11.5)),
            const SizedBox(height: 13),
            Row(children: [
              _HeroPill(icon: Icons.tune_rounded, text: 'شخصی‌سازی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.shield_moon_rounded, text: 'حریم خصوصی'),
              const SizedBox(width: 7),
              _HeroPill(icon: Icons.bolt_rounded, text: 'هوشمند'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFFC1C9E2), size: 12), const SizedBox(width: 5), Text(text, style: const TextStyle(color: Color(0xFFD5DCEF), fontSize: 9, fontWeight: FontWeight.w700))]),
  );
}

class _StudioFeatureCard extends StatelessWidget {
  final _FeatureSpec spec;
  final VoidCallback onTap;
  const _StudioFeatureCard({required this.spec, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111A2A),
      borderRadius: BorderRadius.circular(23),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: spec.accent.withValues(alpha: .20)),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color.lerp(const Color(0xFF1B2740), spec.accent, .10)!, const Color(0xFF101827)]),
          ),
          child: Stack(children: [
            Positioned(top: -23, left: -23, child: Container(width: 95, height: 95, decoration: BoxDecoration(shape: BoxShape.circle, color: spec.accent.withValues(alpha: .055)))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 43, height: 43, decoration: BoxDecoration(color: spec.accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(15), border: Border.all(color: spec.accent.withValues(alpha: .23))), child: Icon(spec.icon, color: spec.accent, size: 22)),
                  const Spacer(),
                  Text(spec.number, style: TextStyle(color: spec.accent.withValues(alpha: .55), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ]),
                const Spacer(),
                Text(spec.category, style: TextStyle(color: spec.accent, fontSize: 9.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(spec.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(spec.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9EABC2), fontSize: 10.5, height: 1.45)),
                const SizedBox(height: 9),
                Row(children: [Text('ورود به ابزار', style: TextStyle(color: spec.accent, fontSize: 10, fontWeight: FontWeight.w800)), const SizedBox(width: 5), Icon(Icons.arrow_forward_rounded, color: spec.accent, size: 14)]),
              ]),
            ),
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
