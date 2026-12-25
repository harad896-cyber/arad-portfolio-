import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_ui/chat_theme.dart';

void main() {
  group('GapResanChatTheme bubble shapes', () {
    test('message bubbles stay slim and cap width on large screens', () {
      expect(GapResanChatTheme.messageMaxWidth(360), 252);
      expect(GapResanChatTheme.messageMaxWidth(800), 560);
      expect(GapResanChatTheme.messageMaxWidth(1200), 560);
    });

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

    test('glass and classic presets keep distinct rounded geometry', () {
      final glass = GapResanChatTheme.bubbleRadius(true, style: 'شیشه‌ای');
      final classic = GapResanChatTheme.bubbleRadius(true, style: 'کلاسیک');

      expect(glass.topLeft, const Radius.circular(22));
      expect(glass.bottomRight, const Radius.circular(7));
      expect(classic.topLeft, const Radius.circular(19));
      expect(classic.bottomRight, const Radius.circular(5));
    });

    test('neon, paper and flat presets expose distinct compact geometry', () {
      final neon = GapResanChatTheme.bubbleRadius(true, style: 'نئونی');
      final paper = GapResanChatTheme.bubbleRadius(true, style: 'کاغذی');
      final flat = GapResanChatTheme.bubbleRadius(true, style: 'تخت');

      expect(neon.topLeft, const Radius.circular(22));
      expect(paper.topLeft, const Radius.circular(18));
      expect(flat.topLeft, const Radius.circular(12));
      expect(flat.bottomRight, const Radius.circular(3));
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
