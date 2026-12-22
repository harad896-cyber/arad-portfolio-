/// Memoizes the filtered/sorted home conversation list.
///
/// HomePage rebuilds for small visual changes (scroll chrome, selections,
/// dialogs). Those rebuilds should not re-filter and re-sort hundreds of chat
/// rows when the underlying list and filters have not changed.
class ConversationListProjection {
  List<Map<String, dynamic>>? _cached;
  List<Map<String, dynamic>>? _sourceChats;
  Map<String, Set<String>>? _sourceFolders;
  Set<String>? _sourceArchived;
  Set<String>? _sourceUnread;
  Set<String>? _sourcePinned;
  Set<String>? _sourceMuted;
  int _revision = 0;
  int _cachedRevision = -1;
  int _cachedFilter = -1;
  String? _cachedFolderId;

  /// Call after mutating a source collection in place.
  void invalidate() {
    _revision++;
  }

  List<Map<String, dynamic>> project({
    required List<Map<String, dynamic>> chats,
    required int selectedFilter,
    required String? selectedFolderId,
    required Map<String, Set<String>> folderAssignments,
    required Set<String> archivedChatIds,
    required Set<String> manuallyUnreadChatIds,
    required Set<String> pinnedChatIds,
    required Set<String> mutedChatIds,
  }) {
    final cacheIsValid = _cached != null &&
        identical(_sourceChats, chats) &&
        identical(_sourceFolders, folderAssignments) &&
        identical(_sourceArchived, archivedChatIds) &&
        identical(_sourceUnread, manuallyUnreadChatIds) &&
        identical(_sourcePinned, pinnedChatIds) &&
        identical(_sourceMuted, mutedChatIds) &&
        _cachedRevision == _revision &&
        _cachedFilter == selectedFilter &&
        _cachedFolderId == selectedFolderId;
    if (cacheIsValid) return _cached!;

    final type = selectedFilter >= 1 && selectedFilter <= 3
        ? const ['direct', 'group', 'channel'][selectedFilter - 1]
        : null;
    final unreadOnly = selectedFilter == 4;
    final archivedOnly = selectedFilter == 5;
    final pinnedOnly = selectedFilter == 6;
    final mutedOnly = selectedFilter == 7;
    final folderSet = selectedFolderId == null
        ? null
        : (folderAssignments[selectedFolderId] ?? const <String>{});

    final result = chats.where((chat) {
      final id = chat['id']?.toString() ?? '';
      final matchesType = type == null || chat['type']?.toString() == type;
      final matchesFolder = folderSet == null || folderSet.contains(id);
      final unreadCount =
          int.tryParse('${chat['unread_count'] ?? chat['unread'] ?? 0}') ?? 0;
      final isUnread = unreadCount > 0 ||
          chat['unread'] == true ||
          manuallyUnreadChatIds.contains(id);
      final isArchived = archivedChatIds.contains(id);
      final isPinned = pinnedChatIds.contains(id);
      final isMuted = mutedChatIds.contains(id);
      return matchesType &&
          matchesFolder &&
          (archivedOnly ? isArchived : !isArchived) &&
          (!unreadOnly || isUnread) &&
          (!pinnedOnly || isPinned) &&
          (!mutedOnly || isMuted);
    }).toList()
      ..sort((a, b) {
        final aPinned = pinnedChatIds.contains(a['id']?.toString() ?? '');
        final bPinned = pinnedChatIds.contains(b['id']?.toString() ?? '');
        if (aPinned != bPinned) return aPinned ? -1 : 1;
        final aTime = (a['_last']?['created_at'] ?? '').toString();
        final bTime = (b['_last']?['created_at'] ?? '').toString();
        final byRecentActivity = bTime.compareTo(aTime);
        if (byRecentActivity != 0) return byRecentActivity;
        // Equal timestamps must keep a deterministic order across refreshes.
        return (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString());
      });

    _cached = result;
    _sourceChats = chats;
    _sourceFolders = folderAssignments;
    _sourceArchived = archivedChatIds;
    _sourceUnread = manuallyUnreadChatIds;
    _sourcePinned = pinnedChatIds;
    _sourceMuted = mutedChatIds;
    _cachedRevision = _revision;
    _cachedFilter = selectedFilter;
    _cachedFolderId = selectedFolderId;
    return result;
  }
}
