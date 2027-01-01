import 'package:flutter/material.dart';

/// Flincy visual system. Keep all shared visual decisions here so every
/// screen uses the same surfaces, spacing language, controls and typography.
abstract final class FlincyTheme {
  static const ink = Color(0xFF174B3A);
  static const muted = Color(0xFF71877B);
  static const canvas = Color(0xFFF4F3E9);
  static const surface = Color(0xFFFFFEF8);
  static const line = Color(0xFFE1E7DC);
  static const accent = Color(0xFF087F5B);
  static const accentDark = Color(0xFF066649);
  static const night = Color(0xFF10251D);
  static const nightSurface = Color(0xFF19352A);
  static const nightRaised = Color(0xFF234536);
  static const nightLine = Color(0xFF315643);

  static ThemeData light(Color seed) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.light,
      surface: surface,
    ).copyWith(
      primary: accent,
      onPrimary: Colors.white,
      secondary: const Color(0xFF20A88A),
      onSecondary: Colors.white,
      surface: surface,
      onSurface: ink,
      outline: line,
      outlineVariant: line,
    );
    return _build(scheme, false);
  }

  static ThemeData dark(Color seed) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
      surface: nightSurface,
    ).copyWith(
      primary: const Color(0xFF65C99B),
      onPrimary: const Color(0xFF10251D),
      secondary: const Color(0xFF9AD8B8),
      surface: nightSurface,
      onSurface: const Color(0xFFF1F4E9),
      outline: nightLine,
      outlineVariant: nightLine,
    );
    return _build(scheme, true);
  }

  static ThemeData _build(ColorScheme scheme, bool dark) {
    final foreground = dark ? const Color(0xFFF1F3FA) : ink;
    final secondary = dark ? const Color(0xFF9AA6BB) : muted;
    final background = dark ? night : canvas;
    final border = dark ? nightLine : line;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: background,
      fontFamily: 'Roboto',
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: foreground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: foreground,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.55,
        ),
        iconTheme: IconThemeData(color: foreground),
      ),
      textTheme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light)
          .textTheme
          .apply(bodyColor: foreground, displayColor: foreground),
      iconTheme: IconThemeData(color: secondary),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      cardTheme: CardThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: secondary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? nightRaised : const Color(0xFFEEF0E5),
        hintStyle: TextStyle(color: secondary),
        labelStyle: TextStyle(color: secondary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 48),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: TextStyle(color: foreground, fontSize: 21, fontWeight: FontWeight.w800),
        contentTextStyle: TextStyle(color: secondary, fontSize: 15),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: scheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: border),
        labelStyle: TextStyle(color: foreground, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: dark ? nightRaised : const Color(0xFFDCE6DA),
        circularTrackColor: dark ? nightRaised : const Color(0xFFE7EAF3),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: .13),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
          color: states.contains(WidgetState.selected) ? scheme.primary : secondary,
        )),
      ),
    );
  }
}
