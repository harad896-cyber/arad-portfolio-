import 'dart:async';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// FCM is only a transport. Device tokens are always attached to the
/// currently authenticated Supabase user; no broadcast topic is used.
@pragma('vm:entry-point')
Future<void> gapresanFirebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await GapresanPushService.ensureFirebaseInitialized();
}

class GapresanPushService {
  GapresanPushService._();
  static final GapresanPushService instance = GapresanPushService._();

  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<AuthState>? _authSubscription;
  bool _initialized = false;
  bool _registering = false;
  static Future<void>? _firebaseInitialization;

  static Future<void> ensureFirebaseInitialized() async {
    if (Firebase.apps.isNotEmpty) return;
    _firebaseInitialization ??= Firebase.initializeApp().then((_) {});
    await _firebaseInitialization;
  }

  Future<void> initialize() async {
    if (kIsWeb || _initialized) return;
    try {
      await ensureFirebaseInitialized();
      FirebaseMessaging.onBackgroundMessage(gapresanFirebaseMessagingBackgroundHandler);
      _initialized = true;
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

  Future<void> registerCurrentDevice() async {
    if (!_initialized || kIsWeb) return;
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) {
      debugPrint('GapResan FCM registration skipped: no signed-in user');
      return;
    }
    if (_registering) return;
    _registering = true;
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        debugPrint('GapResan FCM registration waiting for notification permission: ${settings.authorizationStatus.name}');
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
      final registration = await client.from('push_device_tokens').upsert({
        'user_id': user.id,
        'device_id': deviceId,
        'fcm_token': token,
        'platform': 'android',
        'is_active': true,
        'last_seen_at': DateTime.now().toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id,device_id').select('user_id,device_id,is_active,updated_at').single();
      // Safe diagnostic: never log the FCM token itself.
      debugPrint('GapResan FCM token upsert confirmed: user=${registration['user_id']} active=${registration['is_active']} updated=${registration['updated_at']}');
    } catch (error, stack) {
      debugPrint('GapResan FCM token registration failed: $error');
      debugPrintStack(stackTrace: stack);
    } finally {
      _registering = false;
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
    await _tokenSubscription?.cancel();
    await _authSubscription?.cancel();
  }
}
