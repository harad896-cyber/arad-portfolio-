import 'dart:async';
import 'dart:convert';

import 'gapresan_push_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

typedef GapresanNotificationTap = Future<void> Function(Map<String, dynamic> data);
typedef GapresanForegroundNotification = void Function(Map<String, dynamic> data, String title, String body);

class GapresanNotificationService {
  GapresanNotificationService._();
  static final GapresanNotificationService instance = GapresanNotificationService._();

  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  GapresanNotificationTap? _onTap;
  GapresanForegroundNotification? _onForeground;
  bool _initialized = false;
  // FCM's initial-message callback and the local-notification launch callback
  // can both surface the same payload during cold start. Deduplicate by the
  // stable message ID so one tap opens one destination only.
  final Set<String> _dispatchedNotificationKeys = <String>{};

  // New ID: Android does not allow upgrading importance on an existing channel.
  static const AndroidNotificationChannel _highImportance = AndroidNotificationChannel(
    'high_importance_channel',
    'اعلان‌های مهم گپ‌رسان',
    description: 'اعلان شناور و صدادار پیام‌های گپ‌رسان',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  Future<void> initialize({required GapresanNotificationTap onNotificationTap, required GapresanForegroundNotification onForegroundMessage}) async {
    if (kIsWeb) return;
    _onTap = onNotificationTap;
    _onForeground = onForegroundMessage;
    if (_initialized) return;
    try {
      await GapresanPushService.ensureFirebaseInitialized();
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );
      await _local.initialize(
        settings,
        onDidReceiveNotificationResponse: (response) {
          final raw = response.payload;
          if (raw == null || raw.isEmpty) return;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map) {
              unawaited(_dispatch(Map<String, dynamic>.from(decoded)));
            }
          } catch (error) {
            debugPrint('Gapresan notification payload invalid: $error');
          }
        },
      );
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(_highImportance);

      _foregroundSubscription = FirebaseMessaging.onMessage.listen(_showForeground);
      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => unawaited(_dispatch(message.data)),
      );
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) await _dispatch(initial.data);

      final launch = await _local.getNotificationAppLaunchDetails();
      final response = launch?.notificationResponse;
      if (launch?.didNotificationLaunchApp == true && response?.payload != null) {
        final decoded = jsonDecode(response!.payload!);
        if (decoded is Map) await _dispatch(Map<String, dynamic>.from(decoded));
      }
      _initialized = true;
    } catch (error, stack) {
      debugPrint('Gapresan local notification initialization failed: $error');
      debugPrintStack(stackTrace: stack);
    }
  }

  Future<void> _showForeground(RemoteMessage message) async {
    final data = Map<String, dynamic>.from(message.data);
    final title = message.notification?.title ?? 'گپ‌رسان';
    final body = message.notification?.body ?? 'پیام جدید دریافت کردید';

    // Android intentionally suppresses FCM's system notification while the
    // app is foregrounded. In this state the app-level OverlayEntry is the
    // single presentation surface; showing a local notification here would
    // create a duplicate banner above the same in-app banner.
    debugPrint(
      'Gapresan foreground FCM received: '
      'message=${data['message_id'] ?? message.messageId} '
      'conversation=${data['conversation_id'] ?? 'unknown'}',
    );
    _onForeground?.call(data, title, body);
  }

  Future<void> _dispatch(Map<String, dynamic> data) async {
    final stableId = (data['message_id'] ??
            data['notification_id'] ??
            data['id'] ??
            '')
        .toString()
        .trim();
    final conversationId = (data['conversation_id'] ?? '').toString().trim();
    // Scope deduplication to the destination as well as the message. This
    // avoids suppressing a legitimate tap if two notification sources reuse
    // the same short ID in different conversations.
    final dispatchKey = stableId.isEmpty
        ? ''
        : conversationId.isEmpty
            ? stableId
            : '$conversationId:$stableId';
    if (dispatchKey.isNotEmpty && !_dispatchedNotificationKeys.add(dispatchKey)) {
      debugPrint('Duplicate notification tap ignored: $dispatchKey');
      return;
    }
    if (_dispatchedNotificationKeys.length > 512) {
      _dispatchedNotificationKeys.remove(_dispatchedNotificationKeys.first);
    }
    try {
      await _onTap?.call(data);
    } catch (error, stack) {
      // Allow retry after a failed navigation attempt.
      if (dispatchKey.isNotEmpty) _dispatchedNotificationKeys.remove(dispatchKey);
      debugPrint('Gapresan notification navigation failed: $error');
      debugPrintStack(stackTrace: stack);
    }
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    _foregroundSubscription = null;
    _openedSubscription = null;
    _initialized = false;
  }
}
