import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

typedef GapresanNotificationTap = Future<void> Function(Map<String, dynamic> data);

class GapresanNotificationService {
  GapresanNotificationService._();
  static final GapresanNotificationService instance = GapresanNotificationService._();

  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  GapresanNotificationTap? _onTap;
  bool _initialized = false;

  static const AndroidNotificationChannel _direct = AndroidNotificationChannel(
    'direct_messages',
    'پیام‌های خصوصی',
    description: 'اعلان پیام‌های خصوصی گپ‌رسان',
    importance: Importance.max,
    playSound: true,
  );
  static const AndroidNotificationChannel _groups = AndroidNotificationChannel(
    'group_messages',
    'پیام‌های گروهی',
    description: 'اعلان پیام‌های گروهی گپ‌رسان',
    importance: Importance.max,
    playSound: true,
  );
  static const AndroidNotificationChannel _channels = AndroidNotificationChannel(
    'channel_messages',
    'پیام‌های کانال',
    description: 'اعلان پیام‌های کانال گپ‌رسان',
    importance: Importance.max,
    playSound: true,
  );

  Future<void> initialize({required GapresanNotificationTap onNotificationTap}) async {
    if (kIsWeb) return;
    _onTap = onNotificationTap;
    if (_initialized) return;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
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
      await android?.createNotificationChannel(_direct);
      await android?.createNotificationChannel(_groups);
      await android?.createNotificationChannel(_channels);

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
    final conversationId = (data['conversation_id'] ?? '').toString();
    final title = message.notification?.title ?? 'گپ‌رسان';
    final body = message.notification?.body ?? 'پیام جدید دریافت کردید';
    final channelId = (data['channel_id'] ?? 'direct_messages').toString();
    final channel = switch (channelId) {
      'group_messages' => _groups,
      'channel_messages' => _channels,
      _ => _direct,
    };
    await _local.show(
      message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch.remainder(0x7fffffff),
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          visibility: NotificationVisibility.private,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(data),
    );
    debugPrint('Gapresan foreground notification displayed for $conversationId');
  }

  Future<void> _dispatch(Map<String, dynamic> data) async {
    try {
      await _onTap?.call(data);
    } catch (error, stack) {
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
