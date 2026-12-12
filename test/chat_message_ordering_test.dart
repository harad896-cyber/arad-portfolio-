import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/chat_message_ordering.dart';

void main() {
  group('ChatMessageOrdering', () {
    test('uses server sequence even when client timestamps are skewed', () {
      final newer = {
        'id': 'b',
        'seq': 22,
        'created_at': '2026-11-30T09:00:00Z',
      };
      final older = {
        'id': 'a',
        'seq': 21,
        'created_at': '2026-11-30T10:00:00Z',
      };

      expect(
        ChatMessageOrdering.compareMessages(
          older,
          newer,
          preferSequence: true,
        ),
        lessThan(0),
      );
    });

    test('falls back to timestamp and id for pending and legacy rows', () {
      final first = {
        'id': 'a',
        'created_at': '2026-11-30T10:00:00Z',
      };
      final second = {
        'id': 'b',
        'created_at': '2026-11-30T10:00:01Z',
      };

      expect(
        ChatMessageOrdering.compareMessages(
          first,
          second,
          preferSequence: true,
        ),
        lessThan(0),
      );
      expect(
        ChatMessageOrdering.compareMessages(
          second,
          first,
          preferSequence: false,
        ),
        greaterThan(0),
      );
    });

    test('accepts numeric-string sequences from cached JSON', () {
      final first = {
        'id': 'first',
        'seq': '7',
        'created_at': '2026-11-30T10:00:00Z',
      };
      final second = {
        'id': 'second',
        'seq': '8',
        'created_at': '2026-11-30T09:00:00Z',
      };

      expect(
        ChatMessageOrdering.compareTimelineItems(
          first,
          second,
          preferSequence: true,
        ),
        lessThan(0),
      );
    });

    test('keeps non-message timeline events timestamp ordered', () {
      final earlier = {
        '__kind': 'call',
        'id': 'call-1',
        'created_at': '2026-11-30T10:00:00Z',
      };
      final later = {
        '__kind': 'system',
        'system_action': 'group_created',
        'created_at': '2026-11-30T10:00:01Z',
      };

      expect(
        ChatMessageOrdering.compareTimelineItems(
          earlier,
          later,
          preferSequence: true,
        ),
        lessThan(0),
      );
    });
    test('uses client message ids to keep optimistic rows in a stable order', () {
      final first = {
        'client_message_id': 'client-a',
        'created_at': '2026-12-12T10:00:00Z',
      };
      final second = {
        'client_message_id': 'client-b',
        'created_at': '2026-12-12T10:00:00Z',
      };

      expect(
        ChatMessageOrdering.compareMessages(first, second, preferSequence: false),
        lessThan(0),
      );
      expect(
        ChatMessageOrdering.compareTimelineItems(second, first, preferSequence: false),
        greaterThan(0),
      );
    });

  });
}
