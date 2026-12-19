import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Subscribes only to profile rows already relevant to the visible screen.
/// Keeps profile refreshes independent from message-history reloads.
class ProfileRealtimeSync {
  ProfileRealtimeSync(this._client);

  final SupabaseClient _client;
  RealtimeChannel? _channel;
  int _generation = 0;

  void bind({
    required String channelName,
    required Iterable<String> profileIds,
    required void Function(Map<String, dynamic> profile) onUpdate,
  }) {
    final ids = profileIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet().toList()..sort();
    final generation = ++_generation;
    final previous = _channel;
    _channel = null;
    if (previous != null) unawaited(_client.removeChannel(previous));
    if (ids.isEmpty) return;

    var next = _client.channel('$channelName-$generation');
    for (var offset = 0; offset < ids.length; offset += 100) {
      final chunk = ids.skip(offset).take(100).toList(growable: false);
      next = next.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'profiles',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.inFilter,
          column: 'id',
          value: chunk,
        ),
        callback: (payload) {
          if (generation != _generation) return;
          final raw = payload.newRecord.isNotEmpty ? payload.newRecord : payload.oldRecord;
          if (raw is Map && raw.isNotEmpty) {
            onUpdate(Map<String, dynamic>.from(raw));
          }
        },
      );
    }
    _channel = next.subscribe();
  }

  void dispose() {
    final current = _channel;
    _channel = null;
    _generation++;
    if (current != null) unawaited(_client.removeChannel(current));
  }
}
