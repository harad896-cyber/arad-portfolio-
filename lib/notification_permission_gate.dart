import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// First-run notification education shown inside the app's Navigator context.
/// The native Android permission is requested only after the user chooses Enable.
class NotificationPermissionGate extends StatefulWidget {
  final Widget child;
  const NotificationPermissionGate({super.key, required this.child});

  @override
  State<NotificationPermissionGate> createState() => _NotificationPermissionGateState();
}

class _NotificationPermissionGateState extends State<NotificationPermissionGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeExplainNotifications());
  }

  Future<void> _maybeExplainNotifications() async {
    try {
      final status = await Permission.notification.status;
      if (status.isGranted || !mounted) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('notification_permission_explained_v1') == true || !mounted) return;
      await prefs.setBool('notification_permission_explained_v1', true);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.notifications_active_rounded, size: 34),
          title: const Text('اعلان‌های گپ‌رسان را روشن کنید'),
          content: const Text(
            'برای باخبرشدن از پیام‌های خصوصی، گروه‌ها، کانال‌ها و تماس‌های ورودی، اجازهٔ اعلان لازم است. '
            'اگر اعلان‌ها خاموش باشند ممکن است پیام یا تماس را به‌موقع نبینید.',
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.right,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('فعلاً لغو'),
            ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(dialogContext);
                final result = await Permission.notification.request();
                if (result.isPermanentlyDenied || result.isRestricted) {
                  await openAppSettings();
                }
              },
              icon: const Icon(Icons.notifications_active_rounded),
              label: const Text('روشن‌کردن اعلان‌ها'),
            ),
          ],
        ),
      );
    } catch (error) {
      debugPrint('Notification permission prompt failed: $error');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Reusable entry point for the Notifications settings screen.
class NotificationPermissionSettingsTile extends StatefulWidget {
  const NotificationPermissionSettingsTile({super.key});

  @override
  State<NotificationPermissionSettingsTile> createState() => _NotificationPermissionSettingsTileState();
}

class _NotificationPermissionSettingsTileState extends State<NotificationPermissionSettingsTile> {
  PermissionStatus? _status;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final status = await Permission.notification.status;
    if (mounted) setState(() => _status = status);
  }

  Future<void> _enable() async {
    var status = await Permission.notification.status;
    if (status.isPermanentlyDenied || status.isRestricted) {
      await openAppSettings();
    } else {
      status = await Permission.notification.request();
      if (!status.isGranted && mounted) await openAppSettings();
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _status?.isGranted == true;
    return Card(
      child: ListTile(
        leading: Icon(
          enabled ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
          color: enabled ? Colors.green : Theme.of(context).colorScheme.error,
        ),
        title: const Text('اجازهٔ اعلان‌های گوشی'),
        subtitle: Text(
          _status == null
              ? 'در حال بررسی وضعیت…'
              : enabled
                  ? 'اعلان‌های گپ‌رسان در گوشی مجاز هستند'
                  : 'برای دریافت اعلان پیام و تماس، دسترسی را روشن کنید',
        ),
        trailing: enabled
            ? const Icon(Icons.check_circle_rounded, color: Colors.green)
            : const Icon(Icons.chevron_left_rounded),
        onTap: enabled ? _refresh : _enable,
      ),
    );
  }
}
