import 'package:flutter/material.dart';

/// A complete visual preset for the app and chat surfaces.
class AppThemePreset {
  const AppThemePreset({
    required this.name,
    required this.color,
    required this.accent,
  });

  final String name;
  final int color;
  final int accent;

  bool get isDark => Color(color).computeLuminance() < 0.42;

  Color get backgroundColor => Color(color);
  Color get accentColor => Color(accent);
  Color get previewTextColor => isDark ? Colors.white : const Color(0xFF172033);
  Color get softAccent => Color.lerp(backgroundColor, accentColor, .18)!;
}

class AppThemePresets {
  AppThemePresets._();

  static const all = <AppThemePreset>[
    AppThemePreset(name: 'شب آرام', color: 0xFF10131C, accent: 0xFF229ED9),
    AppThemePreset(name: 'آبی اقیانوسی', color: 0xFF102B3A, accent: 0xFF2A9D8F),
    AppThemePreset(name: 'بنفش مدرن', color: 0xFF25183D, accent: 0xFF8B5CF6),
    AppThemePreset(name: 'سبز جنگلی', color: 0xFF142D26, accent: 0xFF4CAF80),
    AppThemePreset(name: 'ذغالی', color: 0xFF25272B, accent: 0xFF5C9DED),
    AppThemePreset(name: 'روشن مینیمال', color: 0xFFF2F3F7, accent: 0xFF229ED9),
    AppThemePreset(name: 'صورتی ملایم', color: 0xFFF6EAF0, accent: 0xFFD85D91),
    AppThemePreset(name: 'آبی یخی', color: 0xFFE8F2FA, accent: 0xFF3689C9),
    AppThemePreset(name: 'غروب بنفش', color: 0xFF2B1B3D, accent: 0xFFE879F9),
    AppThemePreset(name: 'فیروزه‌ای', color: 0xFF103A3A, accent: 0xFF2DD4BF),
    AppThemePreset(name: 'کهکشانی', color: 0xFF17162E, accent: 0xFF818CF8),
    AppThemePreset(name: 'طلوع گرم', color: 0xFF3A241E, accent: 0xFFFF9F68),
    AppThemePreset(name: 'زمردی', color: 0xFF102A27, accent: 0xFF34D399),
    AppThemePreset(name: 'یاسی روشن', color: 0xFFF0EAFE, accent: 0xFF8B5CF6),
    AppThemePreset(name: 'رزگلد', color: 0xFF38212D, accent: 0xFFFB7185),
    AppThemePreset(name: 'آبی نیمه‌شب', color: 0xFF101D36, accent: 0xFF60A5FA),
    AppThemePreset(name: 'شن و ماسه', color: 0xFFF1E8D8, accent: 0xFFB77936),
    AppThemePreset(name: 'سبز نعنایی', color: 0xFFE4F7EF, accent: 0xFF159D78),
    AppThemePreset(name: 'مرجانی', color: 0xFF3A2024, accent: 0xFFFF7F6A),
    AppThemePreset(name: 'شفق قطبی', color: 0xFF10252D, accent: 0xFF6EE7B7),
    AppThemePreset(name: 'آبی سلطنتی', color: 0xFF101D43, accent: 0xFF60A5FA),
    AppThemePreset(name: 'طلایی لوکس', color: 0xFF292319, accent: 0xFFE8BD67),
    AppThemePreset(name: 'گرافیتی', color: 0xFF20242D, accent: 0xFFA3B3C7),
    AppThemePreset(name: 'بنفش نئونی', color: 0xFF211536, accent: 0xFFC084FC),
    AppThemePreset(name: 'جنگل مه‌آلود', color: 0xFF172B28, accent: 0xFF86B99B),
    AppThemePreset(name: 'یاقوت آبی', color: 0xFF14243D, accent: 0xFF4F9DFF),
    AppThemePreset(name: 'مرمر روشن', color: 0xFFF4F1EC, accent: 0xFF547C9E),
    AppThemePreset(name: 'لاجوردی', color: 0xFF142B52, accent: 0xFF7CB7FF),
    AppThemePreset(name: 'شکوفه گیلاس', color: 0xFFFFEEF2, accent: 0xFFDB6C91),
    AppThemePreset(name: 'مس و برنز', color: 0xFF30231D, accent: 0xFFD69A68),
    AppThemePreset(name: 'سبز کریستالی', color: 0xFFE7F5EF, accent: 0xFF238B69),
    AppThemePreset(name: 'بنفش مهتابی', color: 0xFF241F3D, accent: 0xFFA99BFF),
    AppThemePreset(name: 'آبی قطبی', color: 0xFFEAF5FC, accent: 0xFF397FBA),
    // Curated premium palettes with balanced surface/accent combinations.
    AppThemePreset(name: 'یخچال کریستالی', color: 0xFFF1FAFF, accent: 0xFF2878B8),
    AppThemePreset(name: 'سبز زیتونی', color: 0xFF292F20, accent: 0xFFB6C66A),
    AppThemePreset(name: 'آلبالویی لوکس', color: 0xFF321D2B, accent: 0xFFE879A8),
    AppThemePreset(name: 'آبی آسمانی', color: 0xFFEAF4FF, accent: 0xFF3979D6),
    AppThemePreset(name: 'قهوه‌ای موکا', color: 0xFF30251F, accent: 0xFFD6A77A),
    AppThemePreset(name: 'نعنایی آرام', color: 0xFFEAF8F2, accent: 0xFF16866B),
    AppThemePreset(name: 'گرافیت نقره‌ای', color: 0xFF20252B, accent: 0xFFB5C4D2),
    AppThemePreset(name: 'مرجان اقیانوسی', color: 0xFF17313A, accent: 0xFFFF927E),
    AppThemePreset(name: 'یاسی ابری', color: 0xFFF4F0FF, accent: 0xFF7757C8),
    AppThemePreset(name: 'زمرد شب', color: 0xFF102B25, accent: 0xFF55D6A5),
    AppThemePreset(name: 'کهربایی', color: 0xFF332719, accent: 0xFFFFC46B),
    AppThemePreset(name: 'رز روشن', color: 0xFFFFF0F3, accent: 0xFFC94F78),
  ];
}
