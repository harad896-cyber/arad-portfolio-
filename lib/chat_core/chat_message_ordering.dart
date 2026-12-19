/// Canonical ordering for persisted chat messages and mixed timeline rows.
///
/// Server sequence wins when both rows have one. Pending/legacy rows fall back
/// to their timestamps and stable IDs so the rollout remains backwards-safe.
class ChatMessageOrdering {
  ChatMessageOrdering._();

  static int? _sequence(Map<String, dynamic> row) {
    final value = row['seq'];
    if (value is num) return value.toInt();
    return value == null ? null : int.tryParse(value.toString());
  }

  static DateTime _createdAt(Map<String, dynamic> row) =>
      DateTime.tryParse('${row['created_at'] ?? ''}') ??
      DateTime.fromMillisecondsSinceEpoch(0);

  static String _stableId(Map<String, dynamic> row) =>
      (row['id'] ??
              row['client_message_id'] ??
              row['system_action'] ??
              row['local_id'] ??
              '')
          .toString();

  static int compareMessages(
    Map<String, dynamic> a,
    Map<String, dynamic> b, {
    required bool preferSequence,
  }) {
    if (preferSequence) {
      final aSequence = _sequence(a);
      final bSequence = _sequence(b);
      if (aSequence != null && bSequence != null && aSequence != bSequence) {
        return aSequence.compareTo(bSequence);
      }
    }

    final byDate = _createdAt(a).compareTo(_createdAt(b));
    if (byDate != 0) return byDate;
    return _stableId(a).compareTo(_stableId(b));
  }

  static int compareTimelineItems(
    Map<String, dynamic> a,
    Map<String, dynamic> b, {
    required bool preferSequence,
  }) {
    if (preferSequence) {
      final aSequence = _sequence(a);
      final bSequence = _sequence(b);
      if (aSequence != null && bSequence != null && aSequence != bSequence) {
        return aSequence.compareTo(bSequence);
      }
    }

    final byDate = _createdAt(a).compareTo(_createdAt(b));
    if (byDate != 0) return byDate;
    return _stableId(a).compareTo(_stableId(b));
  }
}
