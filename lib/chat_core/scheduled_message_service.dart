import 'package:supabase_flutter/supabase_flutter.dart';

class ScheduledMessageService {
  ScheduledMessageService(this._client);

  final SupabaseClient _client;

  Future<Map<String, dynamic>> schedule({
    required String conversationId,
    required String senderId,
    required String body,
    required DateTime scheduledFor,
    String? replyTo,
  }) async {
    final row = await _client.from('scheduled_messages').insert({
      'conversation_id': conversationId,
      'sender_id': senderId,
      'body': body.trim(),
      'message_type': 'text',
      'reply_to': replyTo,
      'scheduled_for': scheduledFor.toUtc().toIso8601String(),
    }).select().single();
    return Map<String, dynamic>.from(row);
  }

  Future<List<Map<String, dynamic>>> listForConversation(String conversationId) async {
    final rows = await _client
        .from('scheduled_messages')
        .select('id,body,reply_to,scheduled_for,status,error_message,created_at,sent_at')
        .eq('conversation_id', conversationId)
        .order('scheduled_for', ascending: false)
        .limit(50);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> cancel(String id) async {
    await _client
        .from('scheduled_messages')
        .update({
          'status': 'cancelled',
          'cancelled_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', id)
        .eq('status', 'pending');
  }
}
