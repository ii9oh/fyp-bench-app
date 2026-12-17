/// `ThemeData` built from the tokens, so Material widgets that the
/// components wrap (switch, text field, dialog, app bar) already wear the
/// palette.
///
/// Copied in shape from Nuvai-CRM-App `NuvaiTheme`
/// (docs/research/03-real-code.md §7): an `abstract final class` with a
/// `resolve` and `light`/`dark` getters. Components still read tokens, not the
/// `ColorScheme`; the scheme exists so that nothing Material draws on its own
/// falls back to the default purple.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/style/bench_tokens.dart';

/// The app's two themes.
abstract final class BenchTheme {
  /// The theme for [brightness]. [reduceMotion] swaps the motion group for
  /// [BenchMotion.reduced].
  static ThemeData resolve(Brightness brightness, {bool reduceMotion = false}) {
    final tokens = BenchTokens.resolve(
      brightness,
      reduceMotion: reduceMotion,
    );
    final c = tokens.colours;
    final type = tokens.typography;
    final space = tokens.space;
    final shape = tokens.shape;

    OutlineInputBorder field(Color colour, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(shape.radiusField),
      borderSide: BorderSide(color: colour, width: width),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme(brightness, c),
      extensions: <ThemeExtension<dynamic>>[tokens],
      scaffoldBackgroundColor: c.bgCanvas,
      canvasColor: c.bgCanvas,
      // The press feedback is a fill change, not an expanding ink circle.
      splashFactory: NoSplash.splashFactory,
      textTheme: _textTheme(type, c),
      appBarTheme: AppBarTheme(
        backgroundColor: c.bgCanvas,
        foregroundColor: c.textPrimary,
        surfaceTintColor: c.bgCanvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: type.titleLarge.copyWith(color: c.textPrimary),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.bgSurface,
        surfaceTintColor: c.bgSurface,
        barrierColor: c.bgScrim,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(shape.radiusDialog),
        ),
        titleTextStyle: type.titleSmall.copyWith(color: c.textPrimary),
        contentTextStyle: type.bodyMedium.copyWith(color: c.textSecondary),
      ),
      dividerTheme: DividerThemeData(
        color: c.borderHairline,
        thickness: shape.borderWidthHairline,
        space: shape.borderWidthHairline,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.bgSunken,
        isDense: true,
        contentPadding: EdgeInsetsDirectional.symmetric(
          horizontal: space.padFieldX,
          vertical: space.padFieldY,
        ),
        hintStyle: type.bodyMedium.copyWith(color: c.textPlaceholder),
        labelStyle: type.label.copyWith(color: c.textSecondary),
        floatingLabelStyle: type.label.copyWith(color: c.textAccent),
        border: field(c.borderDefault, shape.borderWidthControl),
        enabledBorder: field(c.borderDefault, shape.borderWidthControl),
        focusedBorder: field(c.borderFocus, shape.borderWidthEmphasis),
        disabledBorder: field(c.borderHairline, shape.borderWidthControl),
        errorBorder: field(c.textDanger, shape.borderWidthControl),
        focusedErrorBorder: field(c.textDanger, shape.borderWidthEmphasis),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? c.textDisabled
              : states.contains(WidgetState.selected)
              ? c.textOnActionPrimary
              : c.iconSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? c.bgActionDisabled
              : states.contains(WidgetState.selected)
              ? c.bgActionPrimary
              : c.bgSunken,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? c.bgActionPrimary
              : c.borderDefault,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.fillProgress,
        linearTrackColor: c.bgProgressTrack,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.borderFocus,
        selectionColor: c.bgAccentSubtle,
        selectionHandleColor: c.borderFocus,
      ),
    );
  }

  /// The light theme with standard motion.
  static ThemeData get light => resolve(Brightness.light);

  /// The dark theme with standard motion.
  static ThemeData get dark => resolve(Brightness.dark);

  /// How long a light/dark switch animates.
  static Duration get themeAnimationDuration =>
      BenchMotion.standard.themeSwitch;

  /// The curve of a light/dark switch.
  static Curve get themeAnimationCurve => BenchMotion.standard.curve;

  /// Maps the semantic palette onto Material's roles. One accent, one ink:
  /// `secondary` and `tertiary` are ink rather than invented second hues.
  static ColorScheme colorScheme(Brightness brightness, BenchColours c) =>
      ColorScheme(
        brightness: brightness,
        primary: c.bgActionPrimary,
        onPrimary: c.textOnActionPrimary,
        primaryContainer: c.bgAccentSubtle,
        onPrimaryContainer: c.textAccent,
        secondary: c.iconPrimary,
        onSecondary: c.bgSurface,
        secondaryContainer: c.bgSunken,
        onSecondaryContainer: c.textPrimary,
        tertiary: c.iconPrimary,
        onTertiary: c.bgSurface,
        error: c.bgActionDanger,
        onError: c.textOnActionDanger,
        errorContainer: c.bgDangerSubtle,
        onErrorContainer: c.textDanger,
        surface: c.bgCanvas,
        onSurface: c.textPrimary,
        onSurfaceVariant: c.textSecondary,
        surfaceContainerLowest: c.bgCanvas,
        surfaceContainerLow: c.bgSurface,
        surfaceContainer: c.bgSurface,
        surfaceContainerHigh: c.bgSurface,
        surfaceContainerHighest: c.bgSunken,
        // Equal to `surface` so Material's elevation tint is a no-op.
        surfaceTint: c.bgCanvas,
        outline: c.borderDefault,
        outlineVariant: c.borderHairline,
        inverseSurface: c.textPrimary,
        onInverseSurface: c.bgCanvas,
        inversePrimary: c.bgAccentSubtle,
        shadow: c.bgScrim,
        scrim: c.bgScrim,
      );

  static TextTheme _textTheme(BenchTypography t, BenchColours c) {
    TextStyle on(TextStyle s) => s.copyWith(color: c.textPrimary);
    return TextTheme(
      headlineSmall: on(t.titleLarge),
      titleLarge: on(t.titleLarge),
      titleMedium: on(t.titleMedium),
      titleSmall: on(t.titleSmall),
      bodyLarge: on(t.bodyMedium),
      bodyMedium: on(t.bodyMedium),
      bodySmall: on(t.bodySmall),
      labelLarge: on(t.label),
      labelMedium: on(t.label),
      labelSmall: on(t.caption),
    );
  }
}
