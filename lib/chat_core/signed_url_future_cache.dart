import 'dart:collection';

/// A bounded LRU cache for short-lived signed media URL requests.
///
/// The cached Future is shared while a URL is valid, preventing multiple
/// widgets from generating duplicate signed URLs during rapid list rebuilds.
class SignedUrlFutureCache {
  SignedUrlFutureCache({
    this.maxEntries = 128,
    this.ttl = const Duration(minutes: 50),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    if (maxEntries < 1) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'Must be positive.');
    }
    if (ttl <= Duration.zero) {
      throw ArgumentError.value(ttl, 'ttl', 'Must be positive.');
    }
  }

  final int maxEntries;
  final Duration ttl;
  final DateTime Function() _clock;
  final LinkedHashMap<String, _SignedUrlEntry> _entries =
      LinkedHashMap<String, _SignedUrlEntry>();

  int get length => _entries.length;

  Future<String> resolve(
    String key,
    Future<String> Function() create,
  ) {
    if (key.trim().isEmpty) {
      throw ArgumentError.value(key, 'key', 'Must not be empty.');
    }

    final now = _clock();
    final cached = _entries.remove(key);
    if (cached != null && cached.expiresAt.isAfter(now)) {
      _entries[key] = cached;
      return cached.future;
    }

    final future = Future<String>.sync(create);
    final entry = _SignedUrlEntry(future: future, expiresAt: now.add(ttl));
    _entries[key] = entry;

    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }

    future.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_entries[key]?.future, future)) {
          _entries.remove(key);
        }
      },
    );

    return future;
  }

  void clear() => _entries.clear();
}

class _SignedUrlEntry {
  const _SignedUrlEntry({
    required this.future,
    required this.expiresAt,
  });

  final Future<String> future;
  final DateTime expiresAt;
}
