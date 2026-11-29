import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_wallpaper.dart';

void main() {
  group('Chat wallpaper catalog', () {
    test('provides at least twenty distinct styles', () {
      expect(ChatWallpaperCatalog.all.length, greaterThanOrEqualTo(27));
      final ids = ChatWallpaperCatalog.all.map((preset) => preset.id).toSet();
      final names = ChatWallpaperCatalog.all.map((preset) => preset.name).toSet();
      expect(ids.length, ChatWallpaperCatalog.all.length);
      expect(names.length, ChatWallpaperCatalog.all.length);
      expect(ids, containsAll(['space', 'galaxy', 'aurora', 'ocean', 'music', 'orbit', 'sakura', 'ember', 'rain', 'linen', 'moon', 'candy', 'volcano']));
    });

    test('every wallpaper has opaque valid colors and an accent', () {
      for (final preset in ChatWallpaperCatalog.all) {
        expect(preset.start, inInclusiveRange(0xFF000000, 0xFFFFFFFF));
        expect(preset.end, inInclusiveRange(0xFF000000, 0xFFFFFFFF));
        expect(preset.accent, inInclusiveRange(0xFF000000, 0xFFFFFFFF));
        expect(preset.name.trim(), isNotEmpty);
      }
      expect(ChatWallpaperCatalog.all.any((preset) => preset.isDark), isTrue);
      expect(ChatWallpaperCatalog.all.any((preset) => !preset.isDark), isTrue);
    });

    testWidgets('every wallpaper style paints without throwing', (tester) async {
      for (final preset in ChatWallpaperCatalog.all) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 640,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(preset.start), Color(preset.end)],
                    ),
                  ),
                  child: ChatWallpaperOverlay(
                    style: preset.id,
                    accent: Color(preset.accent),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: 'Wallpaper ${preset.id} should paint safely');
      }
    });

    test('wallpaper painter only repaints when style or accent changes', () {
      const first = ChatWallpaperPainter(style: 'space', accent: Colors.blue);
      const same = ChatWallpaperPainter(style: 'space', accent: Colors.blue);
      const otherStyle = ChatWallpaperPainter(style: 'ocean', accent: Colors.blue);
      const otherAccent = ChatWallpaperPainter(style: 'space', accent: Colors.pink);

      expect(first.shouldRepaint(same), isFalse);
      expect(first.shouldRepaint(otherStyle), isTrue);
      expect(first.shouldRepaint(otherAccent), isTrue);
    });
  });
}
