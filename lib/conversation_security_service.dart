import 'package:supabase_flutter/supabase_flutter.dart';
import 'chat_core/conversation_access_policy.dart';

/// Immutable permission snapshot returned by the server for one conversation.
class ConversationAccess {
  final String type;
  final String role;
  final Map<String, bool> permissions;
  const ConversationAccess({required this.type, required this.role, required this.permissions});
  bool can(String key) => permissions[key] == true;
  bool get isManager => role == 'owner' || role == 'admin';
  bool get canPublishChannel => ConversationAccessPolicy.canPublishChannel(
    type: type, role: role, permissions: permissions,
  );
  bool get canSendGroupMessage => ConversationAccessPolicy.canSendGroupMessage(
    type: type, role: role, permissions: permissions,
  );
  bool get canSendMedia => ConversationAccessPolicy.canSendMedia(
    type: type, role: role, permissions: permissions,
  );
}

/// The only client-side gateway for conversation access and invite operations.
/// Server RPC/RLS remains authoritative; this class never grants access locally.
class ConversationSecurityService {
  final SupabaseClient client;
  ConversationSecurityService(this.client);

  Future<ConversationAccess> loadAccess(String conversationId) async {
    final raw = await client.rpc('get_conversation_access', params: {'p_conversation_id': conversationId})
        .timeout(const Duration(seconds: 8));
    if (raw is! Map) throw StateError('پاسخ مجوزهای گفتگو از سرور معتبر نیست؛ دسترسی بسته شد.');
    final map = Map<String, dynamic>.from(raw);
    final type = (map['type']?.toString() ?? '').trim().toLowerCase();
    if (!ConversationAccessPolicy.types.contains(type)) {
      throw StateError('نوع گفتگو از سرور معتبر دریافت نشد؛ دسترسی ارسال بسته شد.');
    }
    final role = (map['role']?.toString() ?? '').trim().toLowerCase();
    if (!ConversationAccessPolicy.roles.contains(role)) {
      throw StateError('نقش کاربر معتبر نیست؛ دسترسی بسته شد.');
    }
    final rawPermissions = map['permissions'];
    final permissions = rawPermissions is Map
        ? Map<String, dynamic>.from(rawPermissions)
        : <String, dynamic>{};

    // Older migrations and the permission editor used slightly different
    // names for the same group capability. Normalize them once at the access
    // boundary so every screen reads the same canonical permission keys.
    const aliases = <String, List<String>>{
      'add_members': ['add_member'],
      'remove_members': ['remove_member', 'ban_members'],
      'mute_members': ['mute_member'],
      'delete_messages': ['delete_others_messages', 'delete_any_message'],
      'pin_messages': ['pin_message'],
      'send_messages': ['send_message'],
      'send_media': ['send_attachments'],
      'approve_join': ['approve_join_requests'],
      'create_invite_link': ['create_invite'],
      'revoke_invite_link': ['revoke_invite'],
    };
    for (final entry in aliases.entries) {
      if (permissions[entry.key] == true) continue;
      for (final alias in entry.value) {
        if (permissions[alias] == true) {
          permissions[entry.key] = true;
          break;
        }
      }
    }
    permissions['comments_enabled'] = map['comments_enabled'] == true;
    permissions['remove_members'] = permissions['remove_members'] == true ||
        permissions['ban_members'] == true ||
        permissions['remove_member'] == true;
    return ConversationAccess(
      type: type,
      role: role,
      permissions: permissions.map((k, v) => MapEntry(k, v == true)),
    );
  }

  Future<Map<String, dynamic>> createInvite(String id, {DateTime? expiresAt, int? maxUses, bool approval = false}) async {
    final raw = await client.rpc('create_secure_conversation_invite', params: {
      'p_conversation_id': id, 'p_expires_at': expiresAt?.toUtc().toIso8601String(),
      'p_max_uses': maxUses, 'p_requires_approval': approval,
    });
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<Map<String, dynamic>> getActiveInvite(String conversationId) async {
    final raw = await client.rpc('get_active_conversation_invite', params: {'p_conversation_id': conversationId});
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<void> revokeInvite(String inviteId) async {
    await client.rpc('revoke_secure_conversation_invite', params: {'p_invite_link_id': inviteId});
  }

  Future<Map<String, dynamic>> joinByToken(String token) async {
    final raw = await client.rpc('join_conversation_with_invite', params: {'p_token': token});
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<Map<String, dynamic>> createNamedInvite(
    String conversationId, {
    String? linkName,
    DateTime? expiresAt,
    int? maxUses,
    bool approval = false,
  }) async {
    final raw = await client.rpc('create_named_conversation_invite', params: {
      'p_conversation_id': conversationId,
      'p_link_name': linkName?.trim().isEmpty == true ? null : linkName?.trim(),
      'p_expires_at': expiresAt?.toUtc().toIso8601String(),
      'p_max_uses': maxUses,
      'p_requires_approval': approval,
    });
    if (raw is! Map) {
      throw StateError('پاسخ ساخت لینک دعوت معتبر نیست.');
    }
    return Map<String, dynamic>.from(raw);
  }

  Future<Map<String, dynamic>?> previewInvite(String token) async {
    final raw = await client.rpc('preview_conversation_invite', params: {
      'p_token': token.trim().toLowerCase(),
    }).timeout(const Duration(seconds: 10));
    if (raw == null) return null;
    if (raw is! Map) {
      throw StateError('پیش‌نمایش لینک دعوت از سرور معتبر نیست.');
    }
    return Map<String, dynamic>.from(raw);
  }

  Future<Map<String, dynamic>?> previewPublicConversation(String lookup) async {
    final raw = await client.rpc('preview_public_conversation', params: {
      'p_lookup': lookup.trim().replaceFirst(RegExp(r'^@'), ''),
    }).timeout(const Duration(seconds: 10));
    if (raw == null) return null;
    if (raw is! Map) {
      throw StateError('پیش‌نمایش گروه یا کانال از سرور معتبر نیست.');
    }
    return Map<String, dynamic>.from(raw);
  }

  Future<Map<String, dynamic>> joinPublicConversationById(
    String conversationId,
  ) async {
    final raw = await client.rpc('join_public_conversation_by_id', params: {
      'p_conversation_id': conversationId,
    }).timeout(const Duration(seconds: 15));
    if (raw is! Map) {
      throw StateError('پاسخ عضویت از سرور معتبر نیست.');
    }
    return Map<String, dynamic>.from(raw);
  }

  Future<List<Map<String, dynamic>>> searchAddableUsers(String conversationId, String query) async {
    final raw = await client.rpc('search_conversation_addable_users', params: {'p_conversation_id': conversationId, 'p_query': query});
    return List<Map<String, dynamic>>.from((raw as List).map((row) => Map<String, dynamic>.from(row as Map)));
  }

  Future<String> addMember(String conversationId, String userId) async {
    final raw = await client.rpc('add_conversation_member', params: {'p_conversation_id': conversationId, 'p_user_id': userId});
    return (raw as Map)['status']?.toString() ?? 'unknown';
  }

  Future<void> reportConversation(String conversationId, String reason, {String details = ''}) async {
    await client.rpc('report_conversation', params: {'p_conversation_id': conversationId, 'p_reason': reason, 'p_details': details});
  }

  Future<void> updateSharedSettings(String id, {required bool allowReactions, required String whoCanReact, required bool commentsEnabled, required String whoCanComment}) async {
    await client.rpc('update_conversation_shared_settings', params: {
      'p_conversation_id': id, 'p_allow_reactions': allowReactions, 'p_who_can_react': whoCanReact,
      'p_comments_enabled': commentsEnabled, 'p_who_can_comment': whoCanComment,
    });
  }

  Future<void> leave(String id) async {
    await client.rpc('leave_conversation', params: {'p_conversation_id': id});
  }

  Future<void> setRolePermission(String id, String role, String permission, bool enabled) async {
    await client.rpc('set_conversation_role_permission', params: {'p_conversation_id': id, 'p_role': role, 'p_permission': permission, 'p_enabled': enabled});
  }

  Future<void> setChatPermissionSetting(String id, String permission, bool enabled) async {
    await client.rpc('set_chat_permission_setting', params: {'p_chat_id': id, 'p_permission_code': permission, 'p_enabled': enabled});
  }
}
