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
      const {'owner', 'admin', 'publisher'}.contains(role) &&
      permissions['send_messages'] == true;

  static bool canSendGroupMessage({
    required String type,
    required String role,
    required Map<String, bool> permissions,
  }) =>
      type == 'group' &&
      (role == 'owner' || role == 'admin' || permissions['send_messages'] == true);

  static bool canSendMedia({
    required String role,
    required Map<String, bool> permissions,
  }) =>
      role == 'owner' || role == 'admin' || permissions['send_media'] == true;

  static bool canManageGroupStructure(String role) => role == 'owner';
  static bool canManageAdmins(String role) => role == 'owner';
  static bool canManageChannelSettings(String role) =>
      role == 'owner' || role == 'admin';
}
