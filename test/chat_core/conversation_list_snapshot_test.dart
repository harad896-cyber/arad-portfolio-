import 'package:arad_messenger/chat_core/conversation_list_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConversationListSnapshot', () {
    test('treats independently decoded nested rows as the same snapshot', () {
      final current = <Map<String, dynamic>>[
        {
          'id': 'chat-1',
          'unread_count': 2,
          '_peer': {
            'id': 'peer-1',
            'display_name': 'سارا',
            'badges': ['verified', 'friend'],
          },
          '_last': {
            'id': 'message-9',
            'created_at': '2026-12-22T09:00:00Z',
            'metadata': {'edited': false},
          },
        },
      ];
      final next = <Map<String, dynamic>>[
        {
          'id': 'chat-1',
          'unread_count': 2,
          '_peer': {
            'id': 'peer-1',
            'display_name': 'سارا',
            'badges': ['verified', 'friend'],
          },
          '_last': {
            'id': 'message-9',
            'created_at': '2026-12-22T09:00:00Z',
            'metadata': {'edited': false},
          },
        },
      ];

      expect(ConversationListSnapshot.hasSameContent(current, next), isTrue);
    });

    test('detects nested preview, profile, unread and ordering changes', () {
      final baseline = <Map<String, dynamic>>[
        {'id': 'chat-1', 'unread_count': 0, '_preview': 'سلام'},
        {'id': 'chat-2', 'unread_count': 1, '_preview': 'فایل'},
      ];

      expect(
        ConversationListSnapshot.hasSameContent(
          baseline,
          [
            {'id': 'chat-1', 'unread_count': 0, '_preview': 'سلام'},
            {'id': 'chat-2', 'unread_count': 1, '_preview': 'فایل'},
          ],
        ),
        isTrue,
      );
      expect(
        ConversationListSnapshot.hasSameContent(
          baseline,
          [
            {'id': 'chat-1', 'unread_count': 0, '_preview': 'پیام تازه'},
            {'id': 'chat-2', 'unread_count': 1, '_preview': 'فایل'},
          ],
        ),
        isFalse,
      );
      expect(
        ConversationListSnapshot.hasSameContent(
          baseline,
          [
            {'id': 'chat-2', 'unread_count': 1, '_preview': 'فایل'},
            {'id': 'chat-1', 'unread_count': 0, '_preview': 'سلام'},
          ],
        ),
        isFalse,
      );
    });

    test('handles empty and identical lists', () {
      final empty = <Map<String, dynamic>>[];
      expect(ConversationListSnapshot.hasSameContent(empty, []), isTrue);
      final same = <Map<String, dynamic>>[{'id': 'x'}];
      expect(ConversationListSnapshot.hasSameContent(same, same), isTrue);
    });
    test('compares nested preference maps and unordered sets', () {
      expect(
        ConversationListSnapshot.areValuesEqual(
          {'work': {'chat-b', 'chat-a'}},
          {'work': {'chat-a', 'chat-b'}},
        ),
        isTrue,
      );
      expect(
        ConversationListSnapshot.areValuesEqual(
          {'work': {'chat-a'}},
          {'work': {'chat-a', 'chat-b'}},
        ),
        isFalse,
      );
    });

  });
}
