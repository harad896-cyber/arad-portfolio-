import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/rtc_ice_config.dart';

void main() {
  group('RtcIceServerConfig', () {
    test('always includes public STUN discovery servers', () {
      final servers = RtcIceServerConfig.buildIceServers();
      expect(servers.length, 2);
      expect(servers.first['urls'], 'stun:stun.l.google.com:19302');
      expect(servers.last['urls'], 'stun:stun.cloudflare.com:3478');
    });

    test('does not expose TURN URLs without both credentials', () {
      final servers = RtcIceServerConfig.buildIceServers(
        turnUrls: const ['turn:relay.example.test:3478'],
        username: 'gapresan',
        credential: '',
      );
      expect(servers.length, 2);
    });

    test('supports multiple authenticated TURN endpoints', () {
      final servers = RtcIceServerConfig.buildIceServers(
        turnUrls: const [
          'turn:relay.example.test:3478',
          'turns:relay.example.test:5349',
        ],
        username: 'short-lived-user',
        credential: 'short-lived-secret',
      );
      expect(servers.length, 3);
      expect(
        servers.last['urls'],
        ['turn:relay.example.test:3478', 'turns:relay.example.test:5349'],
      );
      expect(servers.last['username'], 'short-lived-user');
      expect(servers.last['credential'], 'short-lived-secret');
    });

    test('ignores malformed and non-TURN URLs', () {
      final servers = RtcIceServerConfig.buildIceServers(
        turnUrls: const [
          'https://relay.example.test',
          'stun:other.test:3478',
          'invalid',
        ],
        username: 'u',
        credential: 'p',
      );
      expect(servers.length, 2);
    });

    test('builds a complete peer connection configuration', () {
      final config = RtcIceServerConfig.peerConfiguration();
      expect(config['iceTransportPolicy'], 'all');
      expect(config['sdpSemantics'], 'unified-plan');
      expect(config['iceCandidatePoolSize'], 10);
    });
  });
}
