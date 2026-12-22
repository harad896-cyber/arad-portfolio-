import 'dart:collection';

/// Bounded cache for message date/time labels shown by chat bubbles.
class ChatMessageTimestampCache {
  ChatMessageTimestampCache({this.maxEntries = 512}) {
    if (maxEntries < 1) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'Must be positive.');
    }
  }

  final int maxEntries;
  final LinkedHashMap<String, _TimestampEntry> _entries =
      LinkedHashMap<String, _TimestampEntry>();

  int get length => _entries.length;

  ChatMessageTimestampLabels resolve({
    required String messageId,
    required String sourceTimestamp,
    required String cacheContext,
    required String Function(String) formatDate,
    required String Function(String) formatTime,
  }) {
    // Parse once even for system/call rows without stable message IDs.
    // They still need a local DateTime to build correct date separators.
    final localDateTime = DateTime.tryParse(sourceTimestamp)?.toLocal();

    // Optimistic messages without server IDs are too volatile to cache.
    if (messageId.isEmpty) {
      return ChatMessageTimestampLabels(
        date: formatDate(sourceTimestamp),
        time: formatTime(sourceTimestamp),
        localDateTime: localDateTime,
      );
    }

    final cached = _entries.remove(messageId);
    if (cached != null &&
        cached.sourceTimestamp == sourceTimestamp &&
        cached.cacheContext == cacheContext) {
      _entries[messageId] = cached;
      return cached.labels;
    }

    final labels = ChatMessageTimestampLabels(
      date: formatDate(sourceTimestamp),
      time: formatTime(sourceTimestamp),
      localDateTime: localDateTime,
    );
    _entries[messageId] = _TimestampEntry(
      sourceTimestamp: sourceTimestamp,
      cacheContext: cacheContext,
      labels: labels,
    );
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return labels;
  }

  void remove(String messageId) => _entries.remove(messageId);
  void clear() => _entries.clear();
}

class ChatMessageTimestampLabels {
  const ChatMessageTimestampLabels({
    required this.date,
    required this.time,
    this.localDateTime,
  });

  final String date;
  final String time;
  final DateTime? localDateTime;
}

class _TimestampEntry {
  const _TimestampEntry({
    required this.sourceTimestamp,
    required this.cacheContext,
    required this.labels,
  });

  final String sourceTimestamp;
  final String cacheContext;
  final ChatMessageTimestampLabels labels;
}
