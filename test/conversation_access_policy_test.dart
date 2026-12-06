import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/conversation_access_policy.dart';

void main() {
  group('ConversationAccessPolicy', () {
    test('channel publishing is restricted to permitted publishing roles', () {
      for (final role in ['owner', 'admin', 'publisher']) {
        expect(ConversationAccessPolicy.canPublishChannel(
          type: 'channel', role: role, permissions: const {'send_messages': true},
        ), isTrue);
      }
      for (final role in ['member', 'subscriber', 'moderator', 'guest']) {
        expect(ConversationAccessPolicy.canPublishChannel(
          type: 'channel', role: role, permissions: const {'send_messages': true},
        ), isFalse);
      }
    });

    test('group member sending follows its explicit permission', () {
      expect(ConversationAccessPolicy.canSendGroupMessage(
        type: 'group', role: 'member', permissions: const {'send_messages': true},
      ), isTrue);
      expect(ConversationAccessPolicy.canSendGroupMessage(
        type: 'group', role: 'member', permissions: const {},
      ), isFalse);
      expect(ConversationAccessPolicy.canSendGroupMessage(
        type: 'channel', role: 'member', permissions: const {'send_messages': true},
      ), isFalse);
    });

    test('only owner controls group structure and admin roster', () {
      expect(ConversationAccessPolicy.canManageGroupStructure('owner'), isTrue);
      expect(ConversationAccessPolicy.canManageAdmins('admin'), isFalse);
      expect(ConversationAccessPolicy.canManageGroupStructure('admin'), isFalse);
    });

    test('unknown permissions fail closed', () {
      expect(ConversationAccessPolicy.canSendMedia(
        role: 'member', permissions: const {},
      ), isFalse);
    });
  });
}
