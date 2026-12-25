/// Shared presentation rules for message bubbles in direct, group and channel chats.
class ChatMessagePresentation {
  const ChatMessagePresentation._();

  /// Channel posts belong to the channel identity, not to the admin account
  /// that submitted them. They therefore use the broadcast/outgoing bubble.
  static bool isOutgoingBubble({
    required String conversationType,
    required String? senderId,
    required String? currentUserId,
  }) {
    if (conversationType.trim().toLowerCase() == 'channel') return true;
    return senderId != null && senderId == currentUserId;
  }

  /// Never show a personal sender avatar/name on channel posts.
  static bool shouldShowPersonalSender({
    required String conversationType,
    required bool mine,
    required bool groupedWithPrevious,
  }) {
    if (conversationType.trim().toLowerCase() == 'channel') return false;
    return !mine && !groupedWithPrevious;
  }
}
