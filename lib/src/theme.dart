library;

import 'package:material_ui/material_ui.dart';

import 'config.dart';

class KTheme {
  static const ui = 'NotoSansSinhala';
  static const head = 'NotoSerifSinhala';
  static const fallback = ['Inter', 'NotoSansSinhala'];

  static ThemeData build(Brightness b) {
    final dark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: Brand.red, brightness: b).copyWith(
      primary: dark ? const Color(0xFFFF5468) : Brand.red,
      onPrimary: Colors.white,
      secondary: Brand.gold,
      onSecondary: Brand.ink,
      tertiary: dark ? const Color(0xFF6EA8FF) : Brand.navy,
      surface: dark ? const Color(0xFF0D1420) : const Color(0xFFF4F6F9),
      onSurface: dark ? const Color(0xFFE7ECF3) : Brand.ink,
      onSurfaceVariant: dark ? const Color(0xFF9AA7B8) : const Color(0xFF5B6779),
      surfaceContainerLowest: dark ? const Color(0xFF0A1019) : Colors.white,
      surfaceContainerLow: dark ? const Color(0xFF121B29) : Colors.white,
      surfaceContainer: dark ? const Color(0xFF162131) : const Color(0xFFEEF1F5),
      surfaceContainerHigh: dark ? const Color(0xFF1B2739) : const Color(0xFFE6EAF0),
      surfaceContainerHighest: dark ? const Color(0xFF223047) : const Color(0xFFDDE3EB),
      outline: dark ? const Color(0xFF34435A) : const Color(0xFFCCD3DD),
      outlineVariant: dark ? const Color(0xFF243246) : const Color(0xFFE2E7EE),
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      fontFamily: ui,
      fontFamilyFallback: fallback,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
    );
    final t = base.textTheme;
    return base.copyWith(
      textTheme: t.copyWith(
        headlineLarge: t.headlineLarge?.copyWith(fontFamily: head, fontWeight: FontWeight.w700, height: 1.35, letterSpacing: 0),
        headlineMedium: t.headlineMedium?.copyWith(fontFamily: head, fontWeight: FontWeight.w700, height: 1.38, letterSpacing: 0),
        headlineSmall: t.headlineSmall?.copyWith(fontFamily: head, fontWeight: FontWeight.w700, height: 1.4, letterSpacing: 0),
        titleLarge: t.titleLarge?.copyWith(fontFamily: head, fontWeight: FontWeight.w700, height: 1.42, letterSpacing: 0),
        titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.45, letterSpacing: 0),
        titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.45, letterSpacing: 0),
        bodyLarge: t.bodyLarge?.copyWith(height: 1.7, letterSpacing: 0),
        bodyMedium: t.bodyMedium?.copyWith(height: 1.6, letterSpacing: 0),
        bodySmall: t.bodySmall?.copyWith(height: 1.5, letterSpacing: 0),
        labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0),
        labelMedium: t.labelMedium?.copyWith(letterSpacing: 0),
        labelSmall: t.labelSmall?.copyWith(letterSpacing: .2),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? const Color(0xFF0D1420) : Colors.white,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        shadowColor: Colors.black26,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: ui, fontFamilyFallback: fallback, fontSize: 18, fontWeight: FontWeight.w700, color: scheme.onSurface),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: scheme.outlineVariant)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dark ? const Color(0xFF0D1420) : Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: dark ? .22 : .12),
        height: 66,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: ui,
            fontFamilyFallback: fallback,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant)),
        iconTheme: WidgetStateProperty.resolveWith(
            (s) => IconThemeData(size: 24, color: s.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: dark ? const Color(0xFF0D1420) : Colors.white,
        indicatorColor: scheme.primary.withValues(alpha: dark ? .22 : .12),
        selectedIconTheme: IconThemeData(color: scheme.primary),
        selectedLabelTextStyle: TextStyle(fontFamily: ui, fontFamilyFallback: fallback, fontWeight: FontWeight.w700, color: scheme.primary, fontSize: 13),
        unselectedLabelTextStyle: TextStyle(fontFamily: ui, fontFamilyFallback: fallback, color: scheme.onSurfaceVariant, fontSize: 13),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primary,
        labelStyle: TextStyle(fontFamily: ui, fontFamilyFallback: fallback, fontWeight: FontWeight.w600, fontSize: 13.5, color: scheme.onSurface),
        secondaryLabelStyle: const TextStyle(fontFamily: ui, fontFamilyFallback: fallback, fontWeight: FontWeight.w700, fontSize: 13.5, color: Colors.white),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        showCheckmark: false,
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFF223047) : Brand.navy,
        contentTextStyle: const TextStyle(fontFamily: ui, fontFamilyFallback: fallback, color: Colors.white, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontFamily: ui, fontFamilyFallback: fallback, fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: BorderSide(color: scheme.outline),
          textStyle: const TextStyle(fontFamily: ui, fontFamilyFallback: fallback, fontWeight: FontWeight.w700, fontSize: 14.5),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      listTileTheme: ListTileThemeData(iconColor: scheme.onSurfaceVariant, contentPadding: const EdgeInsets.symmetric(horizontal: 18)),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : null),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      }),
    );
  }
}
