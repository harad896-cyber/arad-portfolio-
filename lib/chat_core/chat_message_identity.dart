/// Stable identity/order fields shared by online and offline chat messages.
///
/// Legacy rows may have neither clientMessageId nor sequence. The model keeps
/// both nullable so older persisted messages remain readable during rollout.
class ChatMessageIdentity {
  const ChatMessageIdentity({
    required this.messageId,
    required this.conversationId,
    this.clientMessageId,
    this.sequence,
  });

  final String messageId;
  final String conversationId;
  final String? clientMessageId;
  final int? sequence;

  bool get hasServerSequence => sequence != null;
  bool get hasClientIdentity =>
      clientMessageId != null && clientMessageId!.isNotEmpty;

  factory ChatMessageIdentity.fromJson(Map<String, dynamic> json) {
    final messageId = json['id']?.toString() ?? '';
    final conversationId = json['conversation_id']?.toString() ?? '';
    if (messageId.isEmpty || conversationId.isEmpty) {
      throw const FormatException(
        'Message identity requires id and conversation_id.',
      );
    }

    final rawSequence = json['seq'];
    final parsedSequence = rawSequence == null
        ? null
        : rawSequence is num
            ? rawSequence.toInt()
            : int.tryParse(rawSequence.toString());

    return ChatMessageIdentity(
      messageId: messageId,
      conversationId: conversationId,
      clientMessageId: json['client_message_id']?.toString(),
      sequence: parsedSequence,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': messageId,
        'conversation_id': conversationId,
        'client_message_id': clientMessageId,
        'seq': sequence,
      };
}
