import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'polish_widgets.dart';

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

  Widget _permissionSection({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<String> keys,
  }) {
    return AppOptionSection(
      title: title,
      subtitle: subtitle,
      icon: icon,
      initiallyExpanded: false,
      children: [
        for (final key in keys)
          SwitchListTile(
            value: _values[key] ?? false,
            onChanged: _saving != null ? null : (value) => _set(key, value),
            title: Text(_permissions[key] ?? key),
            secondary: _saving == key
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    Icons.tune_rounded,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('اختیارات مدیر'),
        centerTitle: false,
      ),
      body: _loading
          ? const AppSkeletonList(count: 5)
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 38),
                        const SizedBox(height: 10),
                        const Text('اختیارات مدیر بارگذاری نشد.'),
                        const SizedBox(height: 6),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('تلاش دوباره'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                  children: [
                    Card(
                      elevation: 0,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 23,
                              child: const Icon(Icons.admin_panel_settings_rounded),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.adminName,
                                    style: const TextStyle(fontWeight: FontWeight.w900),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'اختیارات این مدیر را جداگانه تنظیم کنید.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const AppStatePill(
                              label: 'اختصاصی',
                              icon: Icons.verified_user_outlined,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const AppSectionHeading(
                      title: 'دسترسی‌های مدیر',
                      subtitle: 'هر اختیار را جداگانه روشن یا خاموش کنید',
                    ),
                    _permissionSection(
                      title: 'پیام و محتوا',
                      subtitle: 'ارسال، رسانه و مدیریت پیام‌ها',
                      icon: Icons.chat_bubble_outline_rounded,
                      keys: const [
                        'SEND_MESSAGE',
                        'SEND_MEDIA',
                        'PIN_MESSAGE',
                        'DELETE_ANY_MESSAGE',
                        'REACT',
                      ],
                    ),
                    _permissionSection(
                      title: 'اعضا و دعوت',
                      subtitle: 'افزودن عضو و مدیریت لینک دعوت',
                      icon: Icons.group_add_outlined,
                      keys: const [
                        'ADD_MEMBER',
                        'CREATE_INVITE_LINK',
                        'REVOKE_INVITE_LINK',
                        'VIEW_MEMBERS',
                      ],
                    ),
                    _permissionSection(
                      title: 'مدیریت و نظارت',
                      subtitle: 'ویرایش گروه و کنترل رفتار اعضا',
                      icon: Icons.shield_outlined,
                      keys: const [
                        'EDIT_GROUP_INFO',
                        'MUTE_MEMBER',
                        'BAN_MEMBER',
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'تغییر هر اختیار پس از تأیید سرور ذخیره می‌شود.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
    );
  }
}
