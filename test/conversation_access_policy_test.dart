import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/conversation_access_policy.dart';

void main() {
  group('ConversationAccessPolicy', () {
    test('channel publishing is restricted to owner and admin', () {
      for (final role in ['owner', 'admin']) {
        expect(ConversationAccessPolicy.canPublishChannel(
          type: 'channel', role: role, permissions: const {'send_messages': true},
        ), isTrue);
      }
      for (final role in ['publisher', 'member', 'subscriber', 'moderator', 'guest']) {
        expect(ConversationAccessPolicy.canPublishChannel(
          type: 'channel', role: role, permissions: const {'send_messages': true},
        ), isFalse);
      }
      expect(ConversationAccessPolicy.canPublishChannel(
        type: 'channel', role: 'admin', permissions: const {'send_messages': false},
      ), isFalse);
    });

    test('group member and admin sending follows explicit permission', () {
      for (final role in ['member', 'admin', 'moderator']) {
        expect(ConversationAccessPolicy.canSendGroupMessage(
          type: 'group', role: role, permissions: const {'send_messages': true},
        ), isTrue);
        expect(ConversationAccessPolicy.canSendGroupMessage(
          type: 'group', role: role, permissions: const {},
        ), isFalse);
      }
      expect(ConversationAccessPolicy.canSendGroupMessage(
        type: 'group', role: 'owner', permissions: const {},
      ), isTrue);
      expect(ConversationAccessPolicy.canSendGroupMessage(
        type: 'channel', role: 'member', permissions: const {'send_messages': true},
      ), isFalse);
      for (final role in ['subscriber', 'publisher', 'guest']) {
        expect(ConversationAccessPolicy.canSendGroupMessage(
          type: 'group', role: role, permissions: const {'send_messages': true},
        ), isFalse, reason: '$role must never gain group send access from a stale permission');
      }
    });

    test('channel media is limited to enabled publishers and managers', () {
      expect(ConversationAccessPolicy.canSendMedia(
        type: 'channel', role: 'subscriber',
        permissions: const {'send_media': true, 'send_messages': true},
      ), isFalse);
      expect(ConversationAccessPolicy.canSendMedia(
        type: 'channel', role: 'publisher',
        permissions: const {'send_media': true, 'send_messages': true},
      ), isFalse);
      expect(ConversationAccessPolicy.canSendMedia(
        type: 'channel', role: 'admin',
        permissions: const {'send_media': true, 'send_messages': false},
      ), isFalse);
      expect(ConversationAccessPolicy.canSendMedia(
        type: 'channel', role: 'owner', permissions: const {},
      ), isTrue);
    });

    test('group admin media follows its own explicit permission', () {
      expect(ConversationAccessPolicy.canSendMedia(
        type: 'group', role: 'admin', permissions: const {},
      ), isFalse);
      expect(ConversationAccessPolicy.canSendMedia(
        type: 'group', role: 'admin', permissions: const {'send_media': true},
      ), isTrue);
    });

    test('only owner controls group structure and admin roster', () {
      expect(ConversationAccessPolicy.canManageGroupStructure('owner'), isTrue);
      expect(ConversationAccessPolicy.canManageAdmins('admin'), isFalse);
      expect(ConversationAccessPolicy.canManageGroupStructure('admin'), isFalse);
    });

    test('unknown permissions fail closed', () {
      expect(ConversationAccessPolicy.canSendMedia(
        type: 'group', role: 'member', permissions: const {},
      ), isFalse);
    });
  });
}
