import 'dart:async';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// FCM is only a transport. Device tokens are always attached to the
/// currently authenticated Supabase user; no broadcast topic is used.
@pragma('vm:entry-point')
Future<void> gapresanFirebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await GapresanPushService.ensureFirebaseInitialized();
}

class GapresanPushService with WidgetsBindingObserver {
  GapresanPushService._();
  static final GapresanPushService instance = GapresanPushService._();

  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<AuthState>? _authSubscription;
  bool _initialized = false;
  bool _registering = false;
  bool _registrationQueued = false;
  static Future<void>? _firebaseInitialization;

  static Future<void> ensureFirebaseInitialized() async {
    if (Firebase.apps.isNotEmpty) return;
    _firebaseInitialization ??= Firebase.initializeApp().then((_) {});
    await _firebaseInitialization;
  }

  /// Register before the real app tree starts so Android can dispatch FCM
  /// background messages even when the process is recreated by the OS.
  static Future<void> prepareBackgroundHandler() async {
    if (kIsWeb) return;
    await ensureFirebaseInitialized();
    FirebaseMessaging.onBackgroundMessage(
      gapresanFirebaseMessagingBackgroundHandler,
    );
    debugPrint('GapResan FCM background handler registered before app startup');
  }

  Future<void> initialize() async {
    if (kIsWeb || _initialized) return;
    try {
      await prepareBackgroundHandler();
      WidgetsBinding.instance.addObserver(this);
      _initialized = true;
      debugPrint('GapResan FCM service initialized; background handler registered');
      _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
        debugPrint('GapResan FCM auth event: ${state.event.name}');
        unawaited(registerCurrentDevice());
      });
      await registerCurrentDevice();
      _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((_) {
        unawaited(registerCurrentDevice());
      });
      FirebaseMessaging.onMessage.listen((message) {
        // Foreground presentation is handled by the app notification UI layer.
        debugPrint('GapResan push received in foreground: ${message.messageId}');
      });
    } catch (error, stack) {
      // Firebase configuration may be absent on non-Android builds. Do not
      // prevent the messenger from starting when push setup is unavailable.
      debugPrint('GapResan FCM initialization skipped: $error');
      debugPrintStack(stackTrace: stack);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _initialized) {
      debugPrint('GapResan FCM app resumed; refreshing device registration');
      unawaited(registerCurrentDevice());
    }
  }

  Future<void> registerCurrentDevice() async {
    if (!_initialized || kIsWeb) return;
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) {
      debugPrint('GapResan FCM registration skipped: no signed-in user');
      return;
    }
    if (_registering) {
      _registrationQueued = true;
      debugPrint('GapResan FCM registration queued: another registration is running');
      return;
    }
    _registering = true;
    try {
      var settings = await FirebaseMessaging.instance.getNotificationSettings();
      debugPrint('GapResan FCM permission status: ${settings.authorizationStatus.name}');
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        // Request through Firebase Messaging as well as the app's permission
        // gate, so Android 13+ cannot silently skip FCM authorization.
        settings = await FirebaseMessaging.instance.requestPermission(
          alert: true, badge: true, sound: true, provisional: false,
        );
        debugPrint('GapResan FCM permission request result: ${settings.authorizationStatus.name}');
      }
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        debugPrint('GapResan FCM registration paused: notification permission is not granted');
        return;
      }
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        debugPrint('GapResan FCM registration failed: Firebase returned an empty token');
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      var deviceId = prefs.getString('gapresan_push_device_id');
      if (deviceId == null || deviceId.isEmpty) {
        deviceId = '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
        await prefs.setString('gapresan_push_device_id', deviceId);
      }
      // Upsert only the signed-in user's token. RLS independently enforces
      // auth.uid() = user_id, preventing one account registering for another.
      debugPrint('GapResan FCM token acquired (length=${token.length}); upserting for user ${user.id}');
      final saved = await client.from('push_device_tokens').upsert({
        'user_id': user.id,
        'device_id': deviceId,
        'fcm_token': token,
        'platform': 'android',
        'is_active': true,
        'last_seen_at': DateTime.now().toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id,device_id')
          .select('user_id,device_id,is_active,updated_at')
          .single();
      // Confirm the row without ever logging the secret FCM token.
      debugPrint('GapResan FCM token upsert verified: user=${saved['user_id']} device=${saved['device_id']} active=${saved['is_active']} updated=${saved['updated_at']}');
    } catch (error, stack) {
      debugPrint('GapResan FCM token registration failed: $error');
      debugPrintStack(stackTrace: stack);
    } finally {
      _registering = false;
      if (_registrationQueued) {
        _registrationQueued = false;
        scheduleMicrotask(() => unawaited(registerCurrentDevice()));
      }
    }
  }

  Future<void> unregisterCurrentDevice() async {
    if (!_initialized || kIsWeb) return;
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    final deviceId = prefs.getString('gapresan_push_device_id');
    if (deviceId == null) return;
    await client.from('push_device_tokens')
        .delete()
        .eq('user_id', user.id)
        .eq('device_id', deviceId);
  }

  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    await _tokenSubscription?.cancel();
    await _authSubscription?.cancel();
  }
}
