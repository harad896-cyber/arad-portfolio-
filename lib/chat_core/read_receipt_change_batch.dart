/// Coalesces Realtime read-receipt events by message and reader.
///
/// The last operation for each reader wins, so an insert followed by a delete
/// in the same UI frame cannot leave a stale read receipt on a message bubble.
class ReadReceiptChangeBatch {
  final Map<String, Map<String, Map<String, dynamic>?>> _pending =
      <String, Map<String, Map<String, dynamic>?>>{};

  bool get isEmpty => _pending.isEmpty;
  int get messageCount => _pending.length;

  void stage({
    required String messageId,
    required String readerId,
    required Map<String, dynamic>? receipt,
  }) {
    if (messageId.isEmpty || readerId.isEmpty) return;
    final messageChanges =
        _pending.putIfAbsent(messageId, () => <String, Map<String, dynamic>?>{});
    messageChanges[readerId] =
        receipt == null ? null : Map<String, dynamic>.from(receipt);
  }

  Map<String, Map<String, Map<String, dynamic>?>> take() {
    if (_pending.isEmpty) {
      return <String, Map<String, Map<String, dynamic>?>>{};
    }
    final result = <String, Map<String, Map<String, dynamic>?>>{
      for (final entry in _pending.entries)
        entry.key: Map<String, Map<String, dynamic>?>.from(entry.value),
    };
    _pending.clear();
    return result;
  }

  void clear() => _pending.clear();
}
