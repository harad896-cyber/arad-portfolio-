import 'package:arad_messenger/chat_core/conversation_list_projection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConversationListProjection', () {
    final first = <String, dynamic>{
      'id': 'a',
      'type': 'direct',
      'unread_count': 0,
      '_last': {'created_at': '2026-01-01T10:00:00Z'},
    };
    final second = <String, dynamic>{
      'id': 'b',
      'type': 'group',
      'unread_count': 2,
      '_last': {'created_at': '2026-01-01T09:00:00Z'},
    };
    final third = <String, dynamic>{
      'id': 'c',
      'type': 'channel',
      'unread_count': 0,
      '_last': {'created_at': '2026-01-01T11:00:00Z'},
    };

    test('reuses the projection until a relevant input changes', () {
      final projection = ConversationListProjection();
      final chats = [first, second, third];
      final args = (
        folders: <String, Set<String>>{'work': {'a', 'b'}},
        archived: <String>{},
        unread: <String>{},
        pinned: <String>{},
        muted: <String>{},
      );

      final one = projection.project(
        chats: chats,
        selectedFilter: 0,
        selectedFolderId: null,
        folderAssignments: args.folders,
        archivedChatIds: args.archived,
        manuallyUnreadChatIds: args.unread,
        pinnedChatIds: args.pinned,
        mutedChatIds: args.muted,
      );
      final two = projection.project(
        chats: chats,
        selectedFilter: 0,
        selectedFolderId: null,
        folderAssignments: args.folders,
        archivedChatIds: args.archived,
        manuallyUnreadChatIds: args.unread,
        pinnedChatIds: args.pinned,
        mutedChatIds: args.muted,
      );

      expect(identical(one, two), isTrue);

      args.pinned.add('c');
      projection.invalidate();
      final three = projection.project(
        chats: chats,
        selectedFilter: 0,
        selectedFolderId: null,
        folderAssignments: args.folders,
        archivedChatIds: args.archived,
        manuallyUnreadChatIds: args.unread,
        pinnedChatIds: args.pinned,
        mutedChatIds: args.muted,
      );

      expect(identical(two, three), isFalse);
      expect(three.first['id'], 'c');
    });

    test('applies type, unread, archive, mute and folder filters', () {
      final projection = ConversationListProjection();
      final chats = [first, second, third];
      final folders = <String, Set<String>>{'work': {'a', 'b'}};
      final archived = <String>{'c'};
      final unread = <String>{'a'};
      final pinned = <String>{};
      final muted = <String>{'b'};

      List<String> ids(int filter, {String? folder}) => projection.project(
        chats: chats,
        selectedFilter: filter,
        selectedFolderId: folder,
        folderAssignments: folders,
        archivedChatIds: archived,
        manuallyUnreadChatIds: unread,
        pinnedChatIds: pinned,
        mutedChatIds: muted,
      ).map((chat) => chat['id'].toString()).toList();

      expect(ids(1), ['a']);
      expect(ids(2), ['b']);
      expect(ids(3), isEmpty); // Archived channels are hidden in the main list.
      expect(ids(4), ['a', 'b']); // Both server unread and manual unread.
      expect(ids(5), ['c']);
      expect(ids(7), ['b']);
      expect(ids(0, folder: 'work'), ['a', 'b']);
    });

    test('recomputes when source list identity changes', () {
      final projection = ConversationListProjection();
      final folders = <String, Set<String>>{};
      final archived = <String>{};
      final unread = <String>{};
      final pinned = <String>{};
      final muted = <String>{};
      final firstList = [first];
      final secondList = [third];

      projection.project(
        chats: firstList,
        selectedFilter: 0,
        selectedFolderId: null,
        folderAssignments: folders,
        archivedChatIds: archived,
        manuallyUnreadChatIds: unread,
        pinnedChatIds: pinned,
        mutedChatIds: muted,
      );

      final updated = projection.project(
        chats: secondList,
        selectedFilter: 0,
        selectedFolderId: null,
        folderAssignments: folders,
        archivedChatIds: archived,
        manuallyUnreadChatIds: unread,
        pinnedChatIds: pinned,
        mutedChatIds: muted,
      );

      expect(updated.map((chat) => chat['id']), ['c']);
    });
    test('orders equal-activity conversations deterministically by id', () {
      final projection = ConversationListProjection();
      final sameTime = [
        <String, dynamic>{'id': 'chat-b', '_last': {'created_at': '2026-12-22T10:00:00Z'}},
        <String, dynamic>{'id': 'chat-a', '_last': {'created_at': '2026-12-22T10:00:00Z'}},
      ];
      final result = projection.project(
        chats: sameTime,
        selectedFilter: 0,
        selectedFolderId: null,
        folderAssignments: <String, Set<String>>{},
        archivedChatIds: <String>{},
        manuallyUnreadChatIds: <String>{},
        pinnedChatIds: <String>{},
        mutedChatIds: <String>{},
      );
      expect(result.map((chat) => chat['id']), ['chat-a', 'chat-b']);
    });

  });
}
