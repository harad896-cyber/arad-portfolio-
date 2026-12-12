import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/chat_message_navigator.dart';

void main() {
  group('ChatMessageNavigator.estimateOffset', () {
    test('maps first and last timeline rows to scroll bounds', () {
      expect(
        ChatMessageNavigator.estimateOffset(
          maxScrollExtent: 900,
          itemIndex: 0,
          itemCount: 10,
        ),
        0,
      );
      expect(
        ChatMessageNavigator.estimateOffset(
          maxScrollExtent: 900,
          itemIndex: 9,
          itemCount: 10,
        ),
        900,
      );
    });

    test('estimates the middle row proportionally', () {
      expect(
        ChatMessageNavigator.estimateOffset(
          maxScrollExtent: 1000,
          itemIndex: 4,
          itemCount: 9,
        ),
        500,
      );
    });

    test('handles empty, single-row and out-of-range inputs safely', () {
      expect(
        ChatMessageNavigator.estimateOffset(
          maxScrollExtent: 500,
          itemIndex: 0,
          itemCount: 1,
        ),
        0,
      );
      expect(
        ChatMessageNavigator.estimateOffset(
          maxScrollExtent: 500,
          itemIndex: 20,
          itemCount: 5,
        ),
        500,
      );
    });
  });
}
