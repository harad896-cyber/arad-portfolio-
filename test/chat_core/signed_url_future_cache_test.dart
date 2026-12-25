import 'package:arad_messenger/chat_core/signed_url_future_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SignedUrlFutureCache', () {
    test('shares an in-flight signed URL request for the same key', () async {
      final cache = SignedUrlFutureCache();
      var calls = 0;

      Future<String> create() async {
        calls++;
        await Future<void>.delayed(Duration.zero);
        return 'https://example.test/signed-avatar';
      }

      final first = cache.resolve('user-a:avatars:123/avatar.jpg', create);
      final second = cache.resolve('user-a:avatars:123/avatar.jpg', create);

      expect(identical(first, second), isTrue);
      expect(await first, 'https://example.test/signed-avatar');
      expect(calls, 1);
      expect(cache.length, 1);
    });

    test('expires signed URLs before their server-side expiry', () async {
      var now = DateTime.utc(2026, 12, 22);
      final cache = SignedUrlFutureCache(
        ttl: const Duration(minutes: 50),
        clock: () => now,
      );
      var calls = 0;

      Future<String> create() async => 'url-${++calls}';

      expect(await cache.resolve('avatar', create), 'url-1');
      now = now.add(const Duration(minutes: 49));
      expect(await cache.resolve('avatar', create), 'url-1');
      now = now.add(const Duration(minutes: 2));
      expect(await cache.resolve('avatar', create), 'url-2');
      expect(calls, 2);
    });

    test('evicts the least-recently-used entry when capacity is reached', () async {
      final cache = SignedUrlFutureCache(maxEntries: 2);
      final calls = <String, int>{};

      Future<String> load(String key) async {
        calls.update(key, (value) => value + 1, ifAbsent: () => 1);
        return key;
      }

      await cache.resolve('a', () => load('a'));
      await cache.resolve('b', () => load('b'));
      await cache.resolve('a', () => load('a'));
      await cache.resolve('c', () => load('c'));
      await cache.resolve('b', () => load('b'));

      expect(cache.length, 2);
      expect(calls, {'a': 1, 'b': 2, 'c': 1});
    });

    test('does not retain failed signed URL requests', () async {
      final cache = SignedUrlFutureCache();
      var calls = 0;

      await expectLater(
        cache.resolve('avatar', () async {
          calls++;
          throw StateError('temporary storage failure');
        }),
        throwsStateError,
      );
      await Future<void>.delayed(Duration.zero);

      expect(await cache.resolve('avatar', () async {
        calls++;
        return 'recovered';
      }), 'recovered');
      expect(calls, 2);
    });

    test('rejects empty cache keys', () {
      final cache = SignedUrlFutureCache();
      expect(
        () => cache.resolve('  ', () async => 'unused'),
        throwsArgumentError,
      );
    });
  });
}
