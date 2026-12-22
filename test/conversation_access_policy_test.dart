import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/conversation_access_policy.dart';

void main() {
  group('ConversationAccessPolicy', () {
    test('channel typing composer is hidden from every non-manager role', () {
      expect(ConversationAccessPolicy.canShowMessageComposer(
        type: 'channel', role: 'owner', metadataReady: true,
      ), isTrue);
      expect(ConversationAccessPolicy.canShowMessageComposer(
        type: 'channel', role: 'admin', metadataReady: true,
      ), isTrue);
      for (final role in ['subscriber', 'publisher', 'moderator', 'member', 'guest', '']) {
        expect(ConversationAccessPolicy.canShowMessageComposer(
          type: 'channel', role: role, metadataReady: true,
        ), isFalse, reason: '$role must not see the channel composer');
      }
      expect(ConversationAccessPolicy.canShowMessageComposer(
        type: 'channel', role: 'owner', metadataReady: false,
      ), isFalse, reason: 'Never flash a composer before the server role is known');
      expect(ConversationAccessPolicy.canShowMessageComposer(
        type: 'channel', role: ' ADMIN ', metadataReady: true,
      ), isTrue, reason: 'Normalize the server-issued role before evaluating access');
    });

    test('channel composer requires the explicit publish permission', () {
      expect(ConversationAccessPolicy.canShowChannelComposer(
        role: 'owner',
        permissions: const {},
      ), isTrue);
      expect(ConversationAccessPolicy.canShowChannelComposer(
        role: 'admin',
        permissions: const {'send_messages': true},
      ), isTrue);
      expect(ConversationAccessPolicy.canShowChannelComposer(
        role: 'admin',
        permissions: const {'send_messages': false},
      ), isFalse);
      for (final role in ['subscriber', 'publisher', 'moderator', 'member', 'guest']) {
        expect(ConversationAccessPolicy.canShowChannelComposer(
          role: role,
          permissions: const {'send_messages': true},
        ), isFalse, reason: '$role must never receive the channel composer');
      }
    });

    test('channel composer requires the explicit manager publish permission', () {
      expect(
        ConversationAccessPolicy.canShowChannelComposer(
          role: 'owner',
          permissions: const {},
        ),
        isTrue,
      );
      expect(
        ConversationAccessPolicy.canShowChannelComposer(
          role: 'admin',
          permissions: const {'send_messages': true},
        ),
        isTrue,
      );
      expect(
        ConversationAccessPolicy.canShowChannelComposer(
          role: 'admin',
          permissions: const {'send_messages': false},
        ),
        isFalse,
      );
      for (final role in ['subscriber', 'publisher', 'moderator', 'member', 'guest', '']) {
        expect(
          ConversationAccessPolicy.canShowChannelComposer(
            role: role,
            permissions: const {'send_messages': true, 'send_media': true},
          ),
          isFalse,
          reason: '$role must never receive the broadcast composer',
        );
      }
    });

    test('quick action strip is visible only in groups', () {
      expect(
        ConversationAccessPolicy.shouldShowConversationQuickBar(
          type: 'group',
          accessReady: true,
        ),
        isTrue,
      );
      for (final type in ['channel', 'direct', 'saved']) {
        expect(
          ConversationAccessPolicy.shouldShowConversationQuickBar(
            type: type,
            accessReady: true,
          ),
          isFalse,
          reason: '$type must not show the group action strip',
        );
      }
      expect(
        ConversationAccessPolicy.shouldShowConversationQuickBar(
          type: 'group',
          accessReady: false,
        ),
        isFalse,
      );
    });

    test('direct and group chats keep their normal composer surface', () {
      expect(ConversationAccessPolicy.canShowMessageComposer(
        type: 'direct', role: '', metadataReady: true,
      ), isTrue);
      expect(ConversationAccessPolicy.canShowMessageComposer(
        type: 'group', role: 'member', metadataReady: true,
      ), isTrue);
      for (final role in ['guest', 'subscriber', 'publisher', '']) {
        expect(ConversationAccessPolicy.canShowMessageComposer(
          type: 'group', role: role, metadataReady: true,
        ), isFalse, reason: '$role is not an active group member');
      }
      expect(ConversationAccessPolicy.canShowMessageComposer(
        type: 'group', role: ' MEMBER ', metadataReady: true,
      ), isTrue, reason: 'Role comparison tolerates harmless API whitespace/case');
    });

    test('closed groups show a lock notice instead of an editable composer', () {
      expect(ConversationAccessPolicy.shouldShowGroupPostingClosedNotice(
        type: 'group', role: 'member',
        canSendText: false, canSendMedia: false, canSendStickers: false,
      ), isTrue);
      expect(ConversationAccessPolicy.shouldShowGroupPostingClosedNotice(
        type: 'group', role: 'member',
        canSendText: true, canSendMedia: false, canSendStickers: false,
      ), isFalse);
      expect(ConversationAccessPolicy.shouldShowGroupPostingClosedNotice(
        type: 'group', role: 'admin',
        canSendText: false, canSendMedia: false, canSendStickers: false,
      ), isFalse);
      expect(ConversationAccessPolicy.shouldShowGroupPostingClosedNotice(
        type: 'group', role: '',
        canSendText: false, canSendMedia: false, canSendStickers: false,
      ), isFalse, reason: 'Unknown roles must not receive group-only controls');
      expect(ConversationAccessPolicy.shouldShowGroupPostingClosedNotice(
        type: 'group', role: ' MEMBER ',
        canSendText: false, canSendMedia: false, canSendStickers: false,
      ), isTrue, reason: 'Normalize verified member roles');
    });

    test('pre-keyboard scroll snapshot beats the resized viewport position', () {
      expect(
        ConversationAccessPolicy.resolveKeyboardScrollAnchor(
          capturedBeforeResize: false,
          currentNearLatest: true,
        ),
        isFalse,
        reason: 'Opening the keyboard must not pull a reader out of older history',
      );
      expect(
        ConversationAccessPolicy.resolveKeyboardScrollAnchor(
          capturedBeforeResize: true,
          currentNearLatest: false,
        ),
        isTrue,
        reason: 'A reader who was at latest stays anchored above the keyboard',
      );
      expect(
        ConversationAccessPolicy.resolveKeyboardScrollAnchor(
          capturedBeforeResize: null,
          currentNearLatest: true,
        ),
        isTrue,
      );
      expect(
        ConversationAccessPolicy.resolveKeyboardScrollAnchor(
          capturedBeforeResize: false,
          currentNearLatest: false,
          composerTapRequestedLatest: true,
        ),
        isTrue,
        reason: 'An explicit tap on the composer must lift the latest message above the keyboard',
      );
    });

    test('keyboard follows the latest bubble only from a latest/reply anchor', () {
      expect(ConversationAccessPolicy.isNearLatestMessage(
        pixels: 760, maxScrollExtent: 900,
      ), isTrue);
      expect(ConversationAccessPolicy.isNearLatestMessage(
        pixels: 400, maxScrollExtent: 900,
      ), isFalse);
      expect(ConversationAccessPolicy.shouldFollowLatestAfterKeyboard(
        wasNearLatestBeforeResize: true, isReplying: false,
      ), isTrue);
      expect(ConversationAccessPolicy.shouldFollowLatestAfterKeyboard(
        wasNearLatestBeforeResize: false, isReplying: true,
      ), isTrue);
      expect(ConversationAccessPolicy.shouldFollowLatestAfterKeyboard(
        wasNearLatestBeforeResize: false, isReplying: false,
      ), isFalse);
    });


    test('channel composer requires an explicit owner/admin publish capability', () {
      expect(ConversationAccessPolicy.canShowChannelComposer(
        role: 'owner', permissions: const {},
      ), isTrue);
      expect(ConversationAccessPolicy.canShowChannelComposer(
        role: 'admin', permissions: const {'send_messages': true},
      ), isTrue);
      for (final role in ['subscriber', 'publisher', 'moderator', 'member', 'guest', '']) {
        expect(ConversationAccessPolicy.canShowChannelComposer(
          role: role,
          permissions: const {'send_messages': true, 'send_media': true},
        ), isFalse, reason: '$role must never see a channel typing field');
      }
      expect(ConversationAccessPolicy.canShowChannelComposer(
        role: 'admin', permissions: const {'send_messages': false, 'send_media': true},
      ), isFalse, reason: 'Media permission alone is not a publish grant');
      expect(ConversationAccessPolicy.canShowChannelComposer(
        role: ' ADMIN ', permissions: const {'send_messages': true},
      ), isTrue);
    });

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
