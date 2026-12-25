import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'gapresan_push_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Explains why notifications matter before requesting Android permission.
class NotificationPermissionGate extends StatefulWidget {
  final Widget child;
  const NotificationPermissionGate({super.key, required this.child});

  @override
  State<NotificationPermissionGate> createState() => _NotificationPermissionGateState();
}

class _NotificationPermissionGateState extends State<NotificationPermissionGate> {
  bool _showingPrompt = false;
  bool _promptAttemptedThisSession = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeExplainNotifications());
  }

  Future<void> _maybeExplainNotifications() async {
    if (_showingPrompt || _promptAttemptedThisSession || !mounted) return;
    _showingPrompt = true;
    _promptAttemptedThisSession = true;
    try {
      final status = await Permission.notification.status;
      if (status.isGranted || !mounted) return;
      final prefs = await SharedPreferences.getInstance();
      // A previous dismissal must not permanently suppress the Android 13+
      // permission request. Retry once on each app session while still denied.
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.notifications_active_rounded, size: 34),
          title: const Text('اعلان‌های گپ‌رسان را روشن کنید'),
          content: const Text(
            'برای باخبرشدن از پیام‌های خصوصی، گروه‌ها، کانال‌ها و تماس‌های ورودی، اجازهٔ اعلان لازم است. '
            'برای اینکه پیام یا تماس را از دست ندهید، اعلان‌های گپ‌رسان را در گوشی روشن کنید.',
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.right,
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await prefs.setBool('notification_permission_explained_v2', true);
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('فعلاً لغو'),
            ),
            FilledButton.icon(
              onPressed: () async {
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                final result = await Permission.notification.request();
                await prefs.setBool('notification_permission_explained_v2', true);
                debugPrint('GapResan notification permission result: $result');
                if (result.isGranted) {
                  await GapresanPushService.instance.registerCurrentDevice();
                } else if (result.isPermanentlyDenied || result.isRestricted) {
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
    } finally {
      _showingPrompt = false;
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
    if (status.isGranted) {
      // The push service may have tried registration before the user enabled
      // notifications. Register immediately after permission is granted from
      // Settings as well as from the first-run permission dialog.
      await GapresanPushService.instance.initialize();
      await GapresanPushService.instance.registerCurrentDevice();
    }
    await _refresh();
  }

  Future<void> _handleTap() async {
    final status = await Permission.notification.status;
    if (!status.isGranted) {
      await _enable();
      return;
    }
    // A user can tap this tile to repair a missing/stale FCM registration even
    // when Android permission is already granted.
    await GapresanPushService.instance.initialize();
    await GapresanPushService.instance.registerCurrentDevice();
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
        onTap: _handleTap,
      ),
    );
  }
}
