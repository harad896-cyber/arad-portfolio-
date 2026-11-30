/// Rollout switches for the staged chat-core migration.
///
/// Keep messageSequenceV1 disabled until the next stage wires seq into reads,
/// pagination, and realtime reconciliation. Enable with:
/// --dart-define=GAPRESAN_CHAT_SEQUENCE_V1=true
class ChatCoreFeatureFlags {
  ChatCoreFeatureFlags._();

  static const bool messageSequenceV1 = bool.fromEnvironment(
    'GAPRESAN_CHAT_SEQUENCE_V1',
    defaultValue: false,
  );
}
