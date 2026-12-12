import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/chat_core/chat_media_upload_queue.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('persists, restores and removes queued media bytes', () async {
    final bytes = Uint8List.fromList(List<int>.generate(256, (index) => index));
    final item = await ChatMediaUploadQueue.enqueue(
      key: 'media-outbox-test',
      clientMessageId: 'client-media-1',
      bytes: bytes,
      fileName: 'voice.m4a',
      mimeType: 'audio/mp4',
      messageType: 'audio',
      senderId: 'user-1',
      createdAt: '2026-12-12T00:00:00Z',
      durationMs: 1200,
    );

    expect(item['local_bytes'], bytes);
    final restored = await ChatMediaUploadQueue.restore('media-outbox-test');
    expect(restored, hasLength(1));
    expect(restored.single['client_message_id'], 'client-media-1');
    expect(restored.single['local_bytes'], bytes);
    expect(restored.single['duration_ms'], 1200);

    await ChatMediaUploadQueue.remove('media-outbox-test', 'client-media-1');
    expect(await ChatMediaUploadQueue.restore('media-outbox-test'), isEmpty);
  });
}
