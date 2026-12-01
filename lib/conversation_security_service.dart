import 'package:flutter/services.dart';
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
    final permissions = Map<String, dynamic>.from(map['permissions'] as Map? ?? const {});
    return ConversationAccess(
      type: map['type']?.toString() ?? 'group',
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

  Future<void> revokeInvite(String inviteId) async {
    await client.rpc('revoke_secure_conversation_invite', params: {'p_invite_link_id': inviteId});
  }

  Future<Map<String, dynamic>> joinByToken(String token) async {
    final raw = await client.rpc('join_conversation_with_invite', params: {'p_token': token});
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<void> leave(String id) async {
    await client.rpc('leave_conversation', params: {'p_conversation_id': id});
  }

  Future<void> setRolePermission(String id, String role, String permission, bool enabled) async {
    await client.rpc('set_conversation_role_permission', params: {
      'p_conversation_id': id, 'p_role': role, 'p_permission': permission, 'p_enabled': enabled,
    });
  }

  Future<void> copyInvite(String token, String type) async {
    await Clipboard.setData(ClipboardData(text: 'https://gapresan.app/invite/$token'));
  }
}
