/// Structural equality for chat-list snapshots returned by background refreshes.
///
/// Supabase creates fresh map instances on every read. Comparing identity would
/// therefore repaint the whole home page even when the conversation data did
/// not change. This compares the small, already-loaded snapshot in place and
/// lets the UI retain its previous list/projection when the payload is equal.
class ConversationListSnapshot {
  ConversationListSnapshot._();

  static bool areValuesEqual(Object? left, Object? right) =>
      _deepEquals(left, right);

  static bool hasSameContent(
    List<Map<String, dynamic>> current,
    List<Map<String, dynamic>> next,
  ) {
    if (identical(current, next)) return true;
    if (current.length != next.length) return false;

    for (var index = 0; index < current.length; index++) {
      if (!_deepEquals(current[index], next[index])) return false;
    }
    return true;
  }

  static bool _deepEquals(Object? left, Object? right) {
    if (identical(left, right)) return true;
    if (left == null || right == null) return left == right;

    if (left is Map && right is Map) {
      if (left.length != right.length) return false;
      for (final entry in left.entries) {
        if (!right.containsKey(entry.key) ||
            !_deepEquals(entry.value, right[entry.key])) {
          return false;
        }
      }
      return true;
    }

    if (left is List && right is List) {
      if (left.length != right.length) return false;
      for (var index = 0; index < left.length; index++) {
        if (!_deepEquals(left[index], right[index])) return false;
      }
      return true;
    }

    if (left is Set && right is Set) {
      if (left.length != right.length) return false;
      return left.every(
        (value) => right.any((candidate) => _deepEquals(value, candidate)),
      );
    }

    return left == right;
  }
}
