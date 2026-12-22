import 'package:arad_messenger/chat_core/read_receipt_change_batch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ReadReceiptChangeBatch', () {
    test('coalesces multiple readers into one message group', () {
      final batch = ReadReceiptChangeBatch();

      batch.stage(
        messageId: 'message-1',
        readerId: 'reader-a',
        receipt: {'message_id': 'message-1', 'reader_id': 'reader-a'},
      );
      batch.stage(
        messageId: 'message-1',
        readerId: 'reader-b',
        receipt: {'message_id': 'message-1', 'reader_id': 'reader-b'},
      );
      batch.stage(
        messageId: 'message-2',
        readerId: 'reader-c',
        receipt: {'message_id': 'message-2', 'reader_id': 'reader-c'},
      );

      expect(batch.messageCount, 2);
      final pending = batch.take();
      expect(pending.length, 2);
      expect(pending['message-1']?.length, 2);
      expect(batch.isEmpty, isTrue);
    });

    test('last operation per reader wins, including deletion', () {
      final batch = ReadReceiptChangeBatch();

      batch.stage(
        messageId: 'message-1',
        readerId: 'reader-a',
        receipt: {'reader_id': 'reader-a', 'created_at': 'old'},
      );
      batch.stage(
        messageId: 'message-1',
        readerId: 'reader-a',
        receipt: {'reader_id': 'reader-a', 'created_at': 'new'},
      );
      batch.stage(
        messageId: 'message-1',
        readerId: 'reader-b',
        receipt: {'reader_id': 'reader-b'},
      );
      batch.stage(
        messageId: 'message-1',
        readerId: 'reader-b',
        receipt: null,
      );

      final pending = batch.take();
      expect(pending['message-1']?['reader-a']?['created_at'], 'new');
      expect(pending['message-1']?['reader-b'], isNull);
    });

    test('ignores invalid IDs and supports clear', () {
      final batch = ReadReceiptChangeBatch();
      batch.stage(
        messageId: '',
        readerId: 'reader-a',
        receipt: {'reader_id': 'reader-a'},
      );
      batch.stage(
        messageId: 'message-1',
        readerId: '',
        receipt: {'reader_id': ''},
      );
      expect(batch.isEmpty, isTrue);

      batch.stage(
        messageId: 'message-1',
        readerId: 'reader-a',
        receipt: {'reader_id': 'reader-a'},
      );
      batch.clear();
      expect(batch.isEmpty, isTrue);
    });
  });
}
