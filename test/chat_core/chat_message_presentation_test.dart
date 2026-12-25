import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/chat_message_presentation.dart';

void main() {
  group('ChatMessagePresentation', () {
    test('channel posts are presented as authored by the channel', () {
      expect(
        ChatMessagePresentation.isOutgoingBubble(
          conversationType: 'channel',
          senderId: 'admin-user',
          currentUserId: 'subscriber-user',
        ),
        isTrue,
      );
    });

    test('channel posts never expose personal sender identity', () {
      expect(
        ChatMessagePresentation.shouldShowPersonalSender(
          conversationType: 'channel',
          mine: false,
          groupedWithPrevious: false,
        ),
        isFalse,
      );
    });

    test('direct messages retain sender-side presentation', () {
      expect(
        ChatMessagePresentation.isOutgoingBubble(
          conversationType: 'direct',
          senderId: 'peer',
          currentUserId: 'me',
        ),
        isFalse,
      );
      expect(
        ChatMessagePresentation.shouldShowPersonalSender(
          conversationType: 'direct',
          mine: false,
          groupedWithPrevious: false,
        ),
        isTrue,
      );
    });
  });
}
