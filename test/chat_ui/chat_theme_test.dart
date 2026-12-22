import 'package:arad_messenger/chat_ui/chat_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GapResanChatTheme.bubbleRadius', () {
    test('Telegram style uses compact joined corners', () {
      final outgoing = GapResanChatTheme.bubbleRadius(
        true,
        style: 'تلگرامی',
      );
      final incoming = GapResanChatTheme.bubbleRadius(
        false,
        style: 'تلگرامی',
      );

      expect(outgoing.topLeft.x, 20);
      expect(outgoing.bottomRight.x, 5);
      expect(incoming.bottomLeft.x, 5);
      expect(incoming.bottomRight.x, 20);
    });

    test('capsule style keeps a larger, softer silhouette', () {
      final radius = GapResanChatTheme.bubbleRadius(
        true,
        style: 'کپسولی',
      );

      expect(radius.topLeft.x, 28);
      expect(radius.bottomRight.x, 14);
    });

    test('grouped messages tighten only the connected top corner', () {
      final outgoing = GapResanChatTheme.bubbleRadius(
        true,
        grouped: true,
        style: 'تلگرامی',
      );
      final incoming = GapResanChatTheme.bubbleRadius(
        false,
        grouped: true,
        style: 'تلگرامی',
      );

      expect(outgoing.topRight.x, 5);
      expect(outgoing.topLeft.x, 20);
      expect(incoming.topLeft.x, 5);
      expect(incoming.topRight.x, 20);
    });

    test('unknown styles safely retain the default soft shape', () {
      final fallback = GapResanChatTheme.bubbleRadius(true);
      final unknown = GapResanChatTheme.bubbleRadius(
        true,
        style: 'future-style',
      );

      expect(unknown, fallback);
    });
  });
}
