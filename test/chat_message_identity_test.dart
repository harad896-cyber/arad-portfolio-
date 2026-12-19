import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/chat_message_identity.dart';
import 'package:arad_messenger/chat_core/chat_core_feature_flags.dart';

void main() {
  group('ChatMessageIdentity', () {
    test('parses sequence and client-generated identity', () {
      final identity = ChatMessageIdentity.fromJson({
        'id': 'message-1',
        'conversation_id': 'conversation-1',
        'client_message_id': 'client-uuid-1',
        'seq': 42,
      });

      expect(identity.messageId, 'message-1');
      expect(identity.conversationId, 'conversation-1');
      expect(identity.clientMessageId, 'client-uuid-1');
      expect(identity.sequence, 42);
      expect(identity.hasServerSequence, isTrue);
      expect(identity.hasClientIdentity, isTrue);
    });

    test('keeps legacy rows readable without new identity fields', () {
      final identity = ChatMessageIdentity.fromJson({
        'id': 'legacy-message',
        'conversation_id': 'conversation-1',
      });

      expect(identity.clientMessageId, isNull);
      expect(identity.sequence, isNull);
      expect(identity.hasServerSequence, isFalse);
      expect(identity.hasClientIdentity, isFalse);
    });

    test('rejects rows without stable server identifiers', () {
      expect(
        () => ChatMessageIdentity.fromJson({'conversation_id': 'conversation-1'}),
        throwsFormatException,
      );
    });
  });

  test('sequence rollout is disabled by default', () {
    expect(ChatCoreFeatureFlags.messageSequenceV1, isFalse);
  });
}
