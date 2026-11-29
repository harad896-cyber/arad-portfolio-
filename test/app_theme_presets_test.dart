import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/app_theme_presets.dart';

void main() {
  group('App theme presets', () {
    test('provides a broad catalog with unique names', () {
      expect(AppThemePresets.all.length, greaterThanOrEqualTo(40));
      expect(
        AppThemePresets.all.map((preset) => preset.name).toSet().length,
        AppThemePresets.all.length,
      );
    });

    test('every preset exposes usable preview colors and a matching brightness mode', () {
      for (final preset in AppThemePresets.all) {
        expect(preset.color, inInclusiveRange(0xFF000000, 0xFFFFFFFF));
        expect(preset.accent, inInclusiveRange(0xFF000000, 0xFFFFFFFF));
        expect(preset.backgroundColor, Color(preset.color));
        expect(preset.accentColor, Color(preset.accent));
        expect(preset.previewTextColor, preset.isDark ? Colors.white : const Color(0xFF172033));
        expect(
          preset.isDark,
          Color(preset.color).computeLuminance() < 0.42,
          reason: 'Brightness mode should follow the selected surface for ${preset.name}',
        );
      }
      expect(AppThemePresets.all.any((preset) => preset.isDark), isTrue);
      expect(AppThemePresets.all.any((preset) => !preset.isDark), isTrue);
    });
  });
}
