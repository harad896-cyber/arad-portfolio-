import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Shared visual tokens and Material themes for Gapresan.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 18;
  static const double xl = 26;
}

abstract final class AppRadii {
  static const double message = 18;
  static const double card = 18;
  static const double button = 14;
  static const double composer = 24;
  static const double sheet = 28;
}

abstract final class AppType {
  static const double header = 19;
  static const double sender = 13;
  static const double message = 15;
  static const double metadata = 11;
  static const double caption = 12;
  static const double section = 16;
}

abstract final class AppTheme {
  static const Color lightCanvas = Color(0xFFF4F7FC);
  static const Color darkCanvas = Color(0xFF0B1422);
  static const Color sentLight = Color(0xFFE1F2FF);
  static const Color receivedLight = Color(0xFFFFFFFF);
  static const Color sentDark = Color(0xFF183B55);
  static const Color receivedDark = Color(0xFF142238);
  static const Color readBlue = Color(0xFF42A5F5);

  static ThemeData light({required int seed}) => _build(
    seed: seed,
    brightness: Brightness.light,
  );

  static ThemeData dark({required int seed}) => _build(
    seed: seed,
    brightness: Brightness.dark,
  );

  static ThemeData _build({
    required int seed,
    required Brightness brightness,
  }) {
    final dark = brightness == Brightness.dark;
    final primary = Color(seed);
    final surface = dark ? const Color(0xFF122238) : Colors.white;
    final input = dark ? const Color(0xFF101F32) : const Color(0xFFF1F5FB);
    final foreground = dark ? const Color(0xFFF4F2FA) : const Color(0xFF17263A);
    final muted = dark ? const Color(0xFF9FB2C9) : const Color(0xFF718096);
    final outline = dark ? const Color(0xFF2A405B) : const Color(0xFFE2E6F0);
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      surface: dark ? const Color(0xFF0B1726) : Colors.white,
    ).copyWith(error: const Color(0xFFE05A63));

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.card),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadii.button),
      borderSide: BorderSide(color: outline),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Vazirmatn',
      textTheme: ThemeData(brightness: brightness).textTheme.apply(
        fontFamily: 'Vazirmatn',
        bodyColor: foreground,
        displayColor: foreground,
      ),
      scaffoldBackgroundColor: Colors.transparent,
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
      dividerColor: outline,
      dividerTheme: DividerThemeData(
        color: outline.withValues(alpha: .8),
        thickness: 0.7,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        shadowColor: primary.withValues(alpha: dark ? .16 : .10),
        backgroundColor: dark ? const Color(0xFF071A2D) : Colors.white.withValues(alpha: .92),
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Vazirmatn',
          fontSize: AppType.header,
          fontWeight: FontWeight.w800,
          color: foreground,
        ),
        iconTheme: IconThemeData(color: primary, size: 24),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shadowColor: Colors.transparent,
        color: surface.withValues(alpha: dark ? 1 : .88),
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: shape.copyWith(
          side: BorderSide(color: primary.withValues(alpha: dark ? .22 : .12)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        shape: shape,
        tileColor: surface.withValues(alpha: dark ? 1 : .78),
        selectedTileColor: primary.withValues(alpha: dark ? .25 : .12),
        iconColor: muted,
        minVerticalPadding: AppSpacing.md,
        titleTextStyle: TextStyle(fontFamily: 'Vazirmatn',
          color: foreground,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        subtitleTextStyle: TextStyle(fontFamily: 'Vazirmatn',
          color: muted,
          fontSize: AppType.caption,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: input,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md + 2,
        ),
        hintStyle: TextStyle(fontFamily: 'Vazirmatn',color: muted, fontSize: 14),
        labelStyle: TextStyle(fontFamily: 'Vazirmatn',color: foreground, fontSize: 14),
        floatingLabelStyle: TextStyle(fontFamily: 'Vazirmatn',
          color: primary,
          fontWeight: FontWeight.w700,
        ),
        helperStyle: TextStyle(fontFamily: 'Vazirmatn',color: muted, fontSize: AppType.caption),
        errorStyle: TextStyle(fontFamily: 'Vazirmatn',
          color: dark ? const Color(0xFFFF8A8A) : const Color(0xFFB42318),
          fontSize: AppType.caption,
        ),
        prefixIconColor: primary,
        suffixIconColor: muted,
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: primary, width: 1.7),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: primary,
        selectionColor: primary.withValues(alpha: .28),
        selectionHandleColor: primary,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(46, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.button),
          ),
          textStyle: TextStyle(fontFamily: 'Vazirmatn',
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(46, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.button),
          ),
          side: BorderSide(color: outline),
          textStyle: TextStyle(fontFamily: 'Vazirmatn',fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          textStyle: TextStyle(fontFamily: 'Vazirmatn',fontWeight: FontWeight.w700),
        ),
      ),
      iconTheme: IconThemeData(color: muted, size: 22),
      chipTheme: ChipThemeData(
        backgroundColor: input,
        selectedColor: primary.withValues(alpha: .16),
        side: BorderSide(color: outline),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        labelStyle: TextStyle(fontFamily: 'Vazirmatn',
          color: foreground,
          fontSize: AppType.caption,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: TextStyle(fontFamily: 'Vazirmatn',
          color: primary,
          fontSize: AppType.caption,
          fontWeight: FontWeight.w700,
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.sheet),
        ),
        titleTextStyle: TextStyle(fontFamily: 'Vazirmatn',
          color: foreground,
          fontSize: AppType.section,
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: TextStyle(fontFamily: 'Vazirmatn',color: muted, fontSize: 14),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: surface,
        showDragHandle: true,
        dragHandleColor: muted.withValues(alpha: .5),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadii.sheet),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? primary : muted),
        trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
            ? primary.withValues(alpha: .35)
            : outline),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        elevation: 2,
        shape: StadiumBorder(),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFF20344C) : const Color(0xFF17263A),
        contentTextStyle: TextStyle(fontFamily: 'Vazirmatn',color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.button),
        ),
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: primary.withValues(alpha: .14),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
