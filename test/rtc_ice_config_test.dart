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
        turnUrls: 'turn:relay.example.test:3478',
        username: 'gapresan',
        credential: '',
      );
      expect(servers.length, 2);
    });

    test('supports multiple authenticated TURN endpoints', () {
      final servers = RtcIceServerConfig.buildIceServers(
        turnUrls: 'turn:relay.example.test:3478, turns:relay.example.test:5349',
        username: 'ephemeral-user',
        credential: 'ephemeral-secret',
      );
      expect(servers.length, 3);
      expect(
        servers.last['urls'],
        ['turn:relay.example.test:3478', 'turns:relay.example.test:5349'],
      );
      expect(servers.last['username'], 'ephemeral-user');
      expect(servers.last['credential'], 'ephemeral-secret');
    });

    test('supports the legacy single TURN_URL setting', () {
      final servers = RtcIceServerConfig.buildIceServers(
        legacyTurnUrl: 'turn:legacy.example.test:3478',
        username: 'u',
        credential: 'p',
      );
      expect(servers.last['urls'], ['turn:legacy.example.test:3478']);
    });

    test('ignores malformed and non-TURN URLs', () {
      final servers = RtcIceServerConfig.buildIceServers(
        turnUrls: 'https://relay.example.test, stun:other.test:3478, invalid',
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
