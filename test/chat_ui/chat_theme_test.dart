import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_ui/chat_theme.dart';

void main() {
  group('GapResanChatTheme bubble shapes', () {
    test('modern and minimal presets have compact, distinct corners', () {
      final modernMine = GapResanChatTheme.bubbleRadius(
        true,
        style: 'مدرن',
      );
      final minimalMine = GapResanChatTheme.bubbleRadius(
        true,
        style: 'مینیمال',
      );

      expect(modernMine.topLeft, const Radius.circular(18));
      expect(modernMine.topRight, const Radius.circular(18));
      expect(modernMine.bottomLeft, const Radius.circular(18));
      expect(modernMine.bottomRight, const Radius.circular(4));
      expect(minimalMine.topLeft, const Radius.circular(15));
      expect(minimalMine.topRight, const Radius.circular(15));
      expect(minimalMine.bottomRight, const Radius.circular(4));
    });

    test('grouped messages connect only on the sender edge', () {
      final mine = GapResanChatTheme.bubbleRadius(
        true,
        grouped: true,
        style: 'مدرن',
      );
      final incoming = GapResanChatTheme.bubbleRadius(
        false,
        grouped: true,
        style: 'مدرن',
      );

      expect(mine.topRight, const Radius.circular(4));
      expect(incoming.topLeft, const Radius.circular(4));
      expect(mine.topLeft, const Radius.circular(18));
      expect(incoming.topRight, const Radius.circular(18));
    });
  });
}
