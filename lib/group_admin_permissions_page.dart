import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Owner-controlled per-person permissions for one group administrator.
/// The database RPC remains authoritative and writes an audit event per change.
class GroupAdminPermissionsPage extends StatefulWidget {
  final String conversationId;
  final String adminUserId;
  final String adminName;

  const GroupAdminPermissionsPage({
    super.key,
    required this.conversationId,
    required this.adminUserId,
    required this.adminName,
  });

  @override
  State<GroupAdminPermissionsPage> createState() => _GroupAdminPermissionsPageState();
}

class _GroupAdminPermissionsPageState extends State<GroupAdminPermissionsPage> {
  final _db = Supabase.instance.client;
  static const _permissions = <String, String>{
    'SEND_MESSAGE': 'ارسال پیام',
    'SEND_MEDIA': 'ارسال رسانه و فایل',
    'ADD_MEMBER': 'افزودن عضو',
    'CREATE_INVITE_LINK': 'ساخت لینک دعوت',
    'REVOKE_INVITE_LINK': 'ابطال لینک دعوت',
    'PIN_MESSAGE': 'سنجاق پیام',
    'DELETE_ANY_MESSAGE': 'حذف پیام دیگران',
    'EDIT_GROUP_INFO': 'ویرایش اطلاعات گروه',
    'MUTE_MEMBER': 'محدودکردن ارسال عضو',
    'BAN_MEMBER': 'حذف یا محروم‌کردن عضو',
    'VIEW_MEMBERS': 'مشاهده اعضا',
    'REACT': 'واکنش به پیام‌ها',
  };

  Map<String, bool> _values = {};
  bool _loading = true;
  String? _error;
  String? _saving;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final rows = await _db.rpc('get_group_admin_permissions', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': widget.adminUserId,
      });
      final next = <String, bool>{};
      for (final row in List<Map<String, dynamic>>.from(rows as List)) {
        final key = row['permission_key']?.toString();
        if (key != null) next[key] = row['enabled'] == true;
      }
      if (mounted) setState(() { _values = next; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _set(String permission, bool allowed) async {
    if (_saving != null) return;
    setState(() => _saving = permission);
    try {
      await _db.rpc('set_group_admin_permission', params: {
        'p_conversation_id': widget.conversationId,
        'p_user_id': widget.adminUserId,
        'p_permission': permission,
        'p_allowed': allowed,
      });
      if (mounted) setState(() => _values[permission] = allowed);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اختیار این مدیر ذخیره شد.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ذخیره اختیار ناموفق بود: $e')),
        );
      }
      await _load();
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اختیارات مدیر')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('اختیارات مدیر بارگذاری نشد.'),
                    const SizedBox(height: 8),
                    Text(_error!, textAlign: TextAlign.center),
                    TextButton(onPressed: _load, child: const Text('تلاش دوباره')),
                  ]),
                ))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.admin_panel_settings_rounded)),
                      title: Text(widget.adminName),
                      subtitle: const Text('فقط مالک گروه می‌تواند این اختیارات را تغییر دهد.'),
                    )),
                    const SizedBox(height: 8),
                    for (final entry in _permissions.entries)
                      Card(
                        child: SwitchListTile(
                          value: _values[entry.key] ?? false,
                          onChanged: _saving != null ? null : (value) => _set(entry.key, value),
                          title: Text(entry.value),
                          secondary: _saving == entry.key
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.tune_rounded),
                        ),
                      ),
                  ],
                ),
    );
  }
}
