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

  static bool canShowMessageComposer({
    required String type,
    required String role,
    required bool metadataReady,
  }) {
    if (!metadataReady || !types.contains(type)) return false;
    if (type != 'channel') return true;
    // A broadcast channel's normal subscribers/publishers never get a typing
    // surface. Only the owner and channel administrators can publish posts.
    return role == 'owner' || role == 'admin';
  }

  static bool shouldShowGroupPostingClosedNotice({
    required String type,
    required String role,
    required bool canSendText,
    required bool canSendMedia,
    required bool canSendStickers,
  }) {
    if (type != 'group' || role == 'owner' || role == 'admin') return false;
    return !canSendText && !canSendMedia && !canSendStickers;
  }

  static bool isNearLatestMessage({
    required double pixels,
    required double maxScrollExtent,
    double threshold = 240,
  }) =>
      (maxScrollExtent - pixels) <= threshold;

  static bool shouldFollowLatestAfterKeyboard({
    required bool wasNearLatestBeforeResize,
    required bool isReplying,
  }) =>
      isReplying || wasNearLatestBeforeResize;

  static bool canPublishChannel({
    required String type,
    required String role,
    required Map<String, bool> permissions,
  }) =>
      type == 'channel' &&
      const {'owner', 'admin'}.contains(role) &&
      (role == 'owner' || permissions['send_messages'] == true);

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
