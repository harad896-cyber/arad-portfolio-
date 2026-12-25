/// Shared, fail-closed rules for rendering conversation capabilities.
///
/// These helpers only interpret a server-issued permission snapshot. They are
/// not a replacement for Supabase RLS or SECURITY DEFINER authorization.
class ConversationAccessPolicy {
  ConversationAccessPolicy._();

  static const roles = <String>{
    'owner', 'admin', 'publisher', 'moderator', 'member', 'subscriber', 'guest',
  };
  static const types = <String>{'direct', 'group', 'channel', 'saved'};

  /// The compact action strip belongs to groups only. Channels are
  /// broadcast/read-only surfaces for subscribers and use their own header.
  static bool shouldShowConversationQuickBar({
    required String type,
    required bool accessReady,
  }) =>
      accessReady && type.trim().toLowerCase() == 'group';

  static bool canShowMessageComposer({
    required String type,
    required String role,
    required bool metadataReady,
  }) {
    final normalizedType = type.trim().toLowerCase();
    final normalizedRole = role.trim().toLowerCase();
    if (!metadataReady || !types.contains(normalizedType)) return false;

    // Channel composer is a publishing surface, not a discussion field.
    // Subscribers, publishers and moderators must never receive it. A linked
    // discussion (when enabled) belongs to its own discussion conversation.
    if (normalizedType == 'channel') {
      return normalizedRole == 'owner' || normalizedRole == 'admin';
    }

    // Groups expose the composer only to actual group roles. Guests or missing
    // role snapshots fail closed; a closed group shows its lock notice instead.
    if (normalizedType == 'group') {
      return const {'owner', 'admin', 'moderator', 'member'}
          .contains(normalizedRole);
    }

    return normalizedType == 'direct' || normalizedType == 'saved';
  }

  static bool shouldShowGroupPostingClosedNotice({
    required String type,
    required String role,
    required bool canSendText,
    required bool canSendMedia,
    required bool canSendStickers,
  }) {
    final normalizedType = type.trim().toLowerCase();
    final normalizedRole = role.trim().toLowerCase();
    if (normalizedType != 'group' ||
        !const {'member', 'moderator'}.contains(normalizedRole)) {
      return false;
    }
    return !canSendText && !canSendMedia && !canSendStickers;
  }

  static bool isNearLatestMessage({
    required double pixels,
    required double maxScrollExtent,
    double threshold = 320,
  }) =>
      (maxScrollExtent - pixels) <= threshold;

  static bool shouldFollowLatestAfterKeyboard({
    required bool wasNearLatestBeforeResize,
    required bool isReplying,
  }) =>
      isReplying || wasNearLatestBeforeResize;

  /// The pre-IME snapshot is authoritative when available. The current scroll
  /// extent may already have changed because Android resized the viewport.
  static bool resolveKeyboardScrollAnchor({
    required bool? capturedBeforeResize,
    required bool currentNearLatest,
    bool composerTapRequestedLatest = false,
  }) =>
      composerTapRequestedLatest ||
      (capturedBeforeResize ?? currentNearLatest);

  static bool canPublishChannel({
    required String type,
    required String role,
    required Map<String, bool> permissions,
  }) =>
      type == 'channel' &&
      const {'owner', 'admin'}.contains(role) &&
      (role == 'owner' || permissions['send_messages'] == true);

  /// The channel timeline is read-only for subscribers, publishers and
  /// moderators. Only the owner or an admin with the server's publish grant
  /// receives the composer surface.
  static bool canShowChannelComposer({
    required String role,
    required Map<String, bool> permissions,
  }) {
    final normalizedRole = role.trim().toLowerCase();
    return normalizedRole == 'owner' ||
        (normalizedRole == 'admin' && permissions['send_messages'] == true);
  }

  static bool canSendGroupMessage({
    required String type,
    required String role,
    required Map<String, bool> permissions,
  }) =>
      type == 'group' &&
      (role == 'owner' ||
          (const {'admin', 'moderator', 'member'}.contains(role) &&
              permissions['send_messages'] == true));

  /// Media is never granted merely because someone is an admin.
  /// Channel subscribers and guests remain read-only even if a stale or
  /// over-broad permission snapshot contains send_media=true.
  static bool canSendMedia({
    required String type,
    required String role,
    required Map<String, bool> permissions,
  }) {
    if (role == 'owner') return true;
    if (permissions['send_media'] != true) return false;
    if (type == 'channel') {
      return role == 'admin' && permissions['send_messages'] == true;
    }
    if (type == 'group') {
      return const {'admin', 'member', 'moderator'}.contains(role);
    }
    return const {'admin', 'member', 'moderator'}.contains(role);
  }

  static bool canManageGroupStructure(String role) => role == 'owner';
  static bool canManageAdmins(String role) => role == 'owner';
  static bool canManageChannelSettings(String role) =>
      role == 'owner' || role == 'admin';
}
