import 'package:supabase_flutter/supabase_flutter.dart';

class ConversationAccess {
  final String type;
  final String role;
  final Map<String, bool> permissions;
  const ConversationAccess({required this.type, required this.role, required this.permissions});
  bool can(String key) => permissions[key] == true;
  bool get isManager => role == 'owner' || role == 'admin';
}

class ConversationSecurityService {
  final SupabaseClient client;
  ConversationSecurityService(this.client);

  Future<ConversationAccess> loadAccess(String conversationId) async {
    final raw = await client.rpc('get_conversation_access', params: {'p_conversation_id': conversationId});
    final map = Map<String, dynamic>.from(raw as Map);
    final resolvedType = map['type']?.toString() ?? '';
    if (!const {'direct','group','channel','saved'}.contains(resolvedType)) {
      throw StateError('نوع گفتگو از سرور معتبر دریافت نشد؛ دسترسی ارسال بسته شد.');
    }
    final permissions = Map<String, dynamic>.from(map['permissions'] as Map? ?? const {});
    permissions['comments_enabled'] = map['comments_enabled'] == true;
    // One authoritative server round-trip returns the complete permission
    // snapshot. Do not call the SECURITY DEFINER helper once per permission.
    permissions['remove_members'] = permissions['ban_members'] == true;
    return ConversationAccess(
      type: resolvedType,
      role: map['role']?.toString() ?? 'member',
      permissions: permissions.map((k, v) => MapEntry(k, v == true)),
    );
  }

  Future<Map<String, dynamic>> createInvite(String id, {DateTime? expiresAt, int? maxUses, bool approval = false}) async {
    final raw = await client.rpc('create_secure_conversation_invite', params: {
      'p_conversation_id': id,
      'p_expires_at': expiresAt?.toUtc().toIso8601String(),
      'p_max_uses': maxUses,
      'p_requires_approval': approval,
    });
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<Map<String, dynamic>> getActiveInvite(String conversationId) async {
    final raw = await client.rpc('get_active_conversation_invite', params: {
      'p_conversation_id': conversationId,
    });
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<void> revokeInvite(String inviteId) async {
    await client.rpc('revoke_secure_conversation_invite', params: {'p_invite_link_id': inviteId});
  }

  Future<Map<String, dynamic>> joinByToken(String token) async {
    final raw = await client.rpc('join_conversation_with_invite', params: {'p_token': token});
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<List<Map<String, dynamic>>> searchAddableUsers(String conversationId, String query) async {
    final raw = await client.rpc('search_conversation_addable_users', params: {
      'p_conversation_id': conversationId,
      'p_query': query,
    });
    return List<Map<String, dynamic>>.from(
      (raw as List).map((row) => Map<String, dynamic>.from(row as Map)),
    );
  }

  Future<String> addMember(String conversationId, String userId) async {
    final raw = await client.rpc('add_conversation_member', params: {
      'p_conversation_id': conversationId,
      'p_user_id': userId,
    });
    return (raw as Map)['status']?.toString() ?? 'unknown';
  }

  Future<void> reportConversation(String conversationId, String reason, {String details = ''}) async {
    await client.rpc('report_conversation', params: {
      'p_conversation_id': conversationId,
      'p_reason': reason,
      'p_details': details,
    });
  }

  Future<void> updateSharedSettings(
    String id, {
    required bool allowReactions,
    required String whoCanReact,
    required bool commentsEnabled,
    required String whoCanComment,
  }) async {
    await client.rpc('update_conversation_shared_settings', params: {
      'p_conversation_id': id,
      'p_allow_reactions': allowReactions,
      'p_who_can_react': whoCanReact,
      'p_comments_enabled': commentsEnabled,
      'p_who_can_comment': whoCanComment,
    });
  }

  Future<void> leave(String id) async {
    await client.rpc('leave_conversation', params: {'p_conversation_id': id});
  }

  Future<void> setRolePermission(String id, String role, String permission, bool enabled) async {
    await client.rpc('set_conversation_role_permission', params: {
      'p_conversation_id': id, 'p_role': role, 'p_permission': permission, 'p_enabled': enabled,
    });
  }

  Future<void> setChatPermissionSetting(String id, String permission, bool enabled) async {
    await client.rpc('set_chat_permission_setting', params: {
      'p_chat_id': id,
      'p_permission_code': permission,
      'p_enabled': enabled,
    });
  }
}
