/// تنظیم امن سرورهای ICE برای تماس‌های یک‌به‌یک گپ‌رسان.
class RtcIceServerConfig {
  RtcIceServerConfig._();

  static const String _configuredTurnUrls =
      String.fromEnvironment('TURN_URLS', defaultValue: '');
  static const String _legacyTurnUrl =
      String.fromEnvironment('TURN_URL', defaultValue: '');
  static const String _turnUsername =
      String.fromEnvironment('TURN_USERNAME', defaultValue: '');
  static const String _turnCredential =
      String.fromEnvironment('TURN_CREDENTIAL', defaultValue: '');

  /// خروجی قابل تزریق است تا پیکربندی بدون شبکه هم تست شود.
  static List<Map<String, dynamic>> buildIceServers({
    String? turnUrls,
    String? legacyTurnUrl,
    String? username,
    String? credential,
  }) {
    final servers = <Map<String, dynamic>>[
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
    ];

    final rawUrls = (turnUrls ?? _configuredTurnUrls).trim().isNotEmpty
        ? (turnUrls ?? _configuredTurnUrls)
        : (legacyTurnUrl ?? _legacyTurnUrl);
    final urls = rawUrls
        .split(RegExp(r'[,;\s]+'))
        .map((value) => value.trim())
        .where((value) =>
            value.startsWith('turn:') || value.startsWith('turns:'))
        .toSet()
        .toList();

    final user = (username ?? _turnUsername).trim();
    final secret = credential ?? _turnCredential;
    // TURN بدون اعتبارنامه معتبر، عمداً به WebRTC معرفی نمی‌شود.
    if (urls.isNotEmpty && user.isNotEmpty && secret.isNotEmpty) {
      servers.add({
        'urls': urls,
        'username': user,
        'credential': secret,
      });
    }
    return servers;
  }

  static Map<String, dynamic> peerConfiguration({
    String? turnUrls,
    String? legacyTurnUrl,
    String? username,
    String? credential,
  }) {
    return {
      'iceServers': buildIceServers(
        turnUrls: turnUrls,
        legacyTurnUrl: legacyTurnUrl,
        username: username,
        credential: credential,
      ),
      'iceCandidatePoolSize': 10,
      'iceTransportPolicy': 'all',
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    };
  }
}
