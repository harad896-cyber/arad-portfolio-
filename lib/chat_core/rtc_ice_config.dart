/// ساخت پیکربندی ICE؛ اعتبارنامه TURN فقط از Edge Function امن دریافت می‌شود.
class RtcIceServerConfig {
  RtcIceServerConfig._();

  static List<Map<String, dynamic>> buildIceServers({
    List<String> turnUrls = const <String>[],
    String? username,
    String? credential,
  }) {
    final servers = <Map<String, dynamic>>[
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
    ];

    final urls = turnUrls
        .map((value) => value.trim())
        .where((value) =>
            value.startsWith('turn:') || value.startsWith('turns:'))
        .toSet()
        .toList();
    final user = username?.trim() ?? '';
    final secret = credential ?? '';

    // TURN بدون اعتبارنامه موقت معتبر، به WebRTC معرفی نمی‌شود.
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
    List<String> turnUrls = const <String>[],
    String? username,
    String? credential,
  }) {
    return {
      'iceServers': buildIceServers(
        turnUrls: turnUrls,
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
