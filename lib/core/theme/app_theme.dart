import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_typography.dart';

/// Builds the SLNews [ThemeData] for light and dark mode.
///
/// The Material defaults are deliberately flattened — no elevation tint, no
/// ripples on cards, hairline dividers — so the UI stays close to the
/// Samsung News reference.
///
/// `_build` only assembles the parts; each theme family has its own helper so a
/// change to one component does not require reading the whole theme.
abstract final class AppTheme {
  static ThemeData light() => _build(AppColors.light);

  static ThemeData dark() => _build(AppColors.dark);

  /// A pushed screen fades through instead of sliding in: the reference app
  /// gives no directional cue, and the fade keeps the reader's place.
  static const PageTransitionsTheme _pageTransitions = PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
    },
  );

  static ThemeData _build(AppColors colors) {
    final AppTypography typography = AppTypography(
      primaryText: colors.onSurface,
      secondaryText: colors.onSurfaceVariant,
      tertiaryText: colors.onSurfaceFaint,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: colors.brightness,
      colorScheme: _colorScheme(colors),
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      dividerColor: colors.divider,
      splashFactory: NoSplash.splashFactory,
      pageTransitionsTheme: _pageTransitions,
      textTheme: typography.toTextTheme(),
      fontFamily: AppTypography.fontFamily,
      fontFamilyFallback: AppTypography.fontFallback,
      appBarTheme: _appBarTheme(colors, typography),
      cardTheme: _cardTheme(colors),
      popupMenuTheme: _popupMenuTheme(colors, typography),
      dividerTheme: _dividerTheme(colors),
      iconTheme: _iconTheme(colors),
      bottomNavigationBarTheme: _bottomNavigationBarTheme(colors, typography),
      navigationBarTheme: _navigationBarTheme(colors, typography),
      filledButtonTheme: _filledButtonTheme(colors, typography),
      outlinedButtonTheme: _outlinedButtonTheme(colors, typography),
      textButtonTheme: _textButtonTheme(colors, typography),
      chipTheme: _chipTheme(colors, typography),
      progressIndicatorTheme: _progressIndicatorTheme(colors),
      snackBarTheme: _snackBarTheme(colors, typography),
    );
  }

  static ColorScheme _colorScheme(AppColors colors) {
    return ColorScheme.fromSeed(
      seedColor: colors.primary,
      brightness: colors.brightness,
    ).copyWith(
      primary: colors.primary,
      onPrimary: colors.onPrimary,
      surface: colors.surface,
      onSurface: colors.onSurface,
      onSurfaceVariant: colors.onSurfaceVariant,
      outlineVariant: colors.divider,
      error: colors.live,
    );
  }

  static AppBarTheme _appBarTheme(AppColors colors, AppTypography typography) {
    return AppBarTheme(
      backgroundColor: colors.canvas,
      surfaceTintColor: Colors.transparent,
      foregroundColor: colors.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: typography.screenTitle,
    );
  }

  static CardThemeData _cardTheme(AppColors colors) {
    return CardThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
    );
  }

  /// Menus sit on the page surface, not on Material 3's tinted container: the
  /// reference keeps the kebab menu the same white as the app bar, and the M3
  /// default (`surfaceContainer`) reads as grey beside it.
  static PopupMenuThemeData _popupMenuTheme(
    AppColors colors,
    AppTypography typography,
  ) {
    return PopupMenuThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
      textStyle: typography.button,
    );
  }

  static DividerThemeData _dividerTheme(AppColors colors) {
    return DividerThemeData(color: colors.divider, thickness: 1, space: 1);
  }

  static IconThemeData _iconTheme(AppColors colors) {
    return IconThemeData(color: colors.onSurface, size: 22);
  }

  static BottomNavigationBarThemeData _bottomNavigationBarTheme(
    AppColors colors,
    AppTypography typography,
  ) {
    return BottomNavigationBarThemeData(
      backgroundColor: colors.surface,
      selectedItemColor: colors.onSurface,
      unselectedItemColor: colors.onSurfaceFaint,
      selectedLabelStyle: typography.navLabel.copyWith(color: colors.onSurface),
      unselectedLabelStyle: typography.navLabel.copyWith(
        color: colors.onSurfaceFaint,
      ),
      type: BottomNavigationBarType.fixed,
      elevation: 0,
      showUnselectedLabels: true,
    );
  }

  static NavigationBarThemeData _navigationBarTheme(
    AppColors colors,
    AppTypography typography,
  ) {
    Color labelColor(Set<WidgetState> states) {
      return states.contains(WidgetState.selected)
          ? colors.onSurface
          : colors.onSurfaceFaint;
    }

    return NavigationBarThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      elevation: 0,
      height: 56,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith((
        Set<WidgetState> states,
      ) {
        return typography.navLabel.copyWith(color: labelColor(states));
      }),
      iconTheme: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
        return IconThemeData(color: labelColor(states), size: 24);
      }),
    );
  }

  static FilledButtonThemeData _filledButtonTheme(
    AppColors colors,
    AppTypography typography,
  ) {
    return FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: colors.surfaceInverse,
        foregroundColor: colors.onSurfaceInverse,
        textStyle: typography.button,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillRadius),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.md,
        ),
      ),
    );
  }

  static OutlinedButtonThemeData _outlinedButtonTheme(
    AppColors colors,
    AppTypography typography,
  ) {
    return OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.onSurface,
        textStyle: typography.button,
        side: BorderSide(color: colors.onSurface),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillRadius),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.sm,
        ),
      ),
    );
  }

  static TextButtonThemeData _textButtonTheme(
    AppColors colors,
    AppTypography typography,
  ) {
    return TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colors.onSurface,
        textStyle: typography.button,
      ),
    );
  }

  static ChipThemeData _chipTheme(AppColors colors, AppTypography typography) {
    return ChipThemeData(
      backgroundColor: colors.surface,
      selectedColor: colors.surfaceInverse,
      side: BorderSide(color: colors.divider),
      labelStyle: typography.chip,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillRadius),
    );
  }

  static ProgressIndicatorThemeData _progressIndicatorTheme(AppColors colors) {
    return ProgressIndicatorThemeData(color: colors.primary);
  }

  static SnackBarThemeData _snackBarTheme(
    AppColors colors,
    AppTypography typography,
  ) {
    return SnackBarThemeData(
      backgroundColor: colors.surfaceInverse,
      contentTextStyle: typography.meta.copyWith(
        color: colors.onSurfaceInverse,
      ),
      behavior: SnackBarBehavior.floating,
    );
  }
}
