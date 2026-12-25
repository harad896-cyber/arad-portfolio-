import 'package:arad_messenger/chat_ui/chat_message_timestamp_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatMessageTimestampCache', () {
    test('formats a stable message timestamp only once', () {
      final cache = ChatMessageTimestampCache();
      var dateCalls = 0;
      var timeCalls = 0;

      ChatMessageTimestampLabels resolve() => cache.resolve(
        messageId: 'message-1',
        sourceTimestamp: '2026-12-22T08:10:00Z',
        cacheContext: '2026-12-22:240',
        formatDate: (_) {
          dateCalls++;
          return 'امروز';
        },
        formatTime: (_) {
          timeCalls++;
          return '۱۲:۱۰';
        },
      );

      final first = resolve();
      final second = resolve();
      expect(identical(first, second), isTrue);
      expect(dateCalls, 1);
      expect(timeCalls, 1);
      expect(
        first.localDateTime,
        DateTime.parse('2026-12-22T08:10:00Z').toLocal(),
      );
    });

    test('invalidates when source timestamp or local date changes', () {
      final cache = ChatMessageTimestampCache();
      var calls = 0;

      String resolve(String timestamp, String context) => cache.resolve(
        messageId: 'message-1',
        sourceTimestamp: timestamp,
        cacheContext: context,
        formatDate: (_) => 'date-${++calls}',
        formatTime: (_) => 'time',
      ).date;

      expect(resolve('08:10Z', '2026-12-22:240'), 'date-1');
      expect(resolve('08:10Z', '2026-12-23:240'), 'date-2');
      expect(resolve('09:10Z', '2026-12-23:240'), 'date-3');
      expect(calls, 3);
    });

    test('evicts least-recently-used entries when capacity is reached', () {
      final cache = ChatMessageTimestampCache(maxEntries: 2);
      var calls = 0;

      String resolve(String id) => cache.resolve(
        messageId: id,
        sourceTimestamp: id,
        cacheContext: 'today',
        formatDate: (_) => 'date-${++calls}',
        formatTime: (_) => 'time',
      ).date;

      resolve('a');
      resolve('b');
      resolve('a');
      resolve('c');
      resolve('b');
      expect(cache.length, 2);
      expect(calls, 4);
    });

    test('does not cache messages without stable server IDs', () {
      final cache = ChatMessageTimestampCache();
      var calls = 0;

      final first = cache.resolve(
        messageId: '',
        sourceTimestamp: '2026-12-22T08:10:00Z',
        cacheContext: 'today',
        formatDate: (_) { calls++; return 'date'; },
        formatTime: (_) { calls++; return 'time'; },
      );
      cache.resolve(
        messageId: '',
        sourceTimestamp: '2026-12-22T08:10:00Z',
        cacheContext: 'today',
        formatDate: (_) { calls++; return 'date'; },
        formatTime: (_) { calls++; return 'time'; },
      );
      expect(first.localDateTime, isNotNull);
      expect(calls, 4);
      expect(cache.length, 0);
    });
  });
}
