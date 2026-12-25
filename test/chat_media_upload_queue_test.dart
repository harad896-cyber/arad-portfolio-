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
  test('re-enqueueing the same client id replaces its payload without duplicating the row', () async {
    final first = Uint8List.fromList([1, 2, 3]);
    final second = Uint8List.fromList([7, 8, 9, 10]);

    await ChatMediaUploadQueue.enqueue(
      key: 'media-outbox-test',
      clientMessageId: 'client-media-duplicate',
      bytes: first,
      fileName: 'first.bin',
      mimeType: 'application/octet-stream',
      messageType: 'file',
      senderId: 'user-1',
      createdAt: '2026-12-12T00:00:00Z',
    );
    await ChatMediaUploadQueue.enqueue(
      key: 'media-outbox-test',
      clientMessageId: 'client-media-duplicate',
      bytes: second,
      fileName: 'second.bin',
      mimeType: 'application/octet-stream',
      messageType: 'file',
      senderId: 'user-1',
      createdAt: '2026-12-12T00:00:01Z',
    );

    final restored = await ChatMediaUploadQueue.restore('media-outbox-test');
    expect(restored, hasLength(1));
    expect(restored.single['file_name'], 'second.bin');
    expect(restored.single['local_bytes'], second);
  });

  test('does not overwrite a damaged queue index when enqueueing', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('media-outbox-test', '{damaged');

    await expectLater(
      ChatMediaUploadQueue.enqueue(
        key: 'media-outbox-test',
        clientMessageId: 'client-media-new',
        bytes: Uint8List.fromList([1, 2, 3]),
        fileName: 'new.bin',
        mimeType: 'application/octet-stream',
        messageType: 'file',
        senderId: 'user-1',
        createdAt: '2026-12-12T00:00:00Z',
      ),
      throwsFormatException,
    );

    expect(prefs.getString('media-outbox-test'), '{damaged');
    expect(prefs.getString('media-outbox-test:blob:client-media-new'), isNull);
  });

  test('does not delete queued bytes when the index cannot be decoded', () async {
    final prefs = await SharedPreferences.getInstance();
    const blobKey = 'media-outbox-test:blob:client-media-keep';
    await prefs.setString('media-outbox-test', '{damaged');
    await prefs.setString(blobKey, 'AQID');

    await expectLater(
      ChatMediaUploadQueue.remove('media-outbox-test', 'client-media-keep'),
      throwsFormatException,
    );

    expect(prefs.getString(blobKey), 'AQID');
  });

}
