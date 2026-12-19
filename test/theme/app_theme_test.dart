import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:arad_messenger/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('Gapresan design system', () {
    test('light and dark themes share typography and component geometry', () {
      final light = AppTheme.light(seed: 0xFF1687D9);
      final dark = AppTheme.dark(seed: 0xFF1687D9);

      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.textTheme.bodyMedium?.fontFamily, startsWith('Vazirmatn'));
      expect(dark.textTheme.bodyMedium?.fontFamily, startsWith('Vazirmatn'));
      expect(light.cardTheme.shape, isA<RoundedRectangleBorder>());
      expect(dark.cardTheme.shape, isA<RoundedRectangleBorder>());
      expect(light.inputDecorationTheme.filled, isTrue);
      expect(dark.inputDecorationTheme.filled, isTrue);
      expect(light.bottomSheetTheme.showDragHandle, isTrue);
      expect(dark.bottomSheetTheme.showDragHandle, isTrue);
      expect(light.dialogTheme.shape, isA<RoundedRectangleBorder>());
      expect(dark.dialogTheme.shape, isA<RoundedRectangleBorder>());
    });

    test('design tokens stay aligned with the product spacing scale', () {
      expect(AppSpacing.xs, 4);
      expect(AppSpacing.sm, 8);
      expect(AppSpacing.md, 12);
      expect(AppSpacing.lg, 16);
      expect(AppSpacing.xl, 24);
      expect(AppRadii.message, 18);
      expect(AppRadii.card, 14);
      expect(AppRadii.button, 12);
      expect(AppRadii.composer, 24);
      expect(AppRadii.sheet, 24);
      expect(AppType.message, 15);
    });
  });
}
