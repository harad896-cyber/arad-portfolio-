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
