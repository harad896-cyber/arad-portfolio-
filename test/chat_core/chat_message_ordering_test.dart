import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/chat_message_ordering.dart';

void main() {
  group('ChatMessageOrdering', () {
    test('uses server sequence when both messages have one', () {
      final older = <String, dynamic>{
        'id': 'z',
        'seq': 10,
        'created_at': '2026-12-11T10:00:00Z',
      };
      final newer = <String, dynamic>{
        'id': 'a',
        'seq': 11,
        'created_at': '2026-12-11T09:00:00Z',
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

    test('falls back to timestamp for legacy or pending rows', () {
      final older = <String, dynamic>{
        'id': 'legacy-a',
        'created_at': '2026-12-11T09:00:00Z',
      };
      final newer = <String, dynamic>{
        'id': 'legacy-b',
        'seq': 20,
        'created_at': '2026-12-11T10:00:00Z',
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

    test('uses stable ids when timestamps are equal', () {
      final a = <String, dynamic>{
        'id': 'a',
        'created_at': '2026-12-11T10:00:00Z',
      };
      final b = <String, dynamic>{
        'id': 'b',
        'created_at': '2026-12-11T10:00:00Z',
      };

      expect(
        ChatMessageOrdering.compareMessages(
          a,
          b,
          preferSequence: false,
        ),
        lessThan(0),
      );
    });

    test('orders mixed timeline rows by sequence when available', () {
      final system = <String, dynamic>{
        'system_action': 'member_joined',
        'seq': '31',
        'created_at': '2026-12-11T10:00:00Z',
      };
      final message = <String, dynamic>{
        'id': 'message-32',
        'seq': 32,
        'created_at': '2026-12-11T09:00:00Z',
      };

      expect(
        ChatMessageOrdering.compareTimelineItems(
          system,
          message,
          preferSequence: true,
        ),
        lessThan(0),
      );
    });
  });
}
