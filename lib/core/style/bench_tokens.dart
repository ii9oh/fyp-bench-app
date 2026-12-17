/// The one `ThemeExtension`: colours, typography, space, shape and motion.
///
/// Copied in shape from Nuvai-CRM-App `packages/nuvai_ui/lib/src/theme/
/// nuvai_tokens.dart` (docs/research/03-real-code.md §7): **one** extension
/// with five typed groups, because `ThemeData.lerp` interpolates extensions
/// pairwise and five separate extensions can half-snap on a theme switch.
///
/// This file is the token layer: the only place a raw `Color(0x…)`, a font
/// size, a spacing number or a `Duration` literal may appear
/// (test/house_rules_test.dart). Widgets read tokens through the
/// `BuildContext` extension in `context_tokens.dart` (`context.colours`,
/// `context.space`, …), never by number.
///
/// The palette is hand-authored for a calm scientific instrument: cool paper
/// grey, ink text, one petrol-blue accent, and status colours that are used
/// only to report state (thermal, job status), never to decorate.
library;

import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Semantic colours. Raw `Color(0x…)` appears only in this group.
@immutable
class BenchColours {
  /// Creates a colour set. Use [BenchColours.light] or [BenchColours.dark].
  const BenchColours({
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgSunken,
    required this.bgSkeleton,
    required this.borderHairline,
    required this.borderDefault,
    required this.borderFocus,
    required this.textPrimary,
    required this.textSecondary,
    required this.textPlaceholder,
    required this.textDisabled,
    required this.textAccent,
    required this.iconPrimary,
    required this.iconSecondary,
    required this.bgActionPrimary,
    required this.bgActionPrimaryPressed,
    required this.textOnActionPrimary,
    required this.bgActionSecondary,
    required this.bgActionSecondaryPressed,
    required this.borderActionSecondary,
    required this.textOnActionSecondary,
    required this.bgActionDanger,
    required this.bgActionDangerPressed,
    required this.textOnActionDanger,
    required this.bgActionDisabled,
    required this.textOnActionDisabled,
    required this.bgAccentSubtle,
    required this.bgSuccessSubtle,
    required this.textSuccess,
    required this.bgCautionSubtle,
    required this.textCaution,
    required this.bgDangerSubtle,
    required this.textDanger,
    required this.bgProgressTrack,
    required this.fillProgress,
    required this.thermalNominal,
    required this.thermalFair,
    required this.thermalSerious,
    required this.thermalCritical,
    required this.bgScrim,
  });

  /// The light palette: cool paper, ink text, one petrol-blue accent.
  static const BenchColours light = BenchColours(
    bgCanvas: Color(0xFFF5F6F8),
    bgSurface: Color(0xFFFFFFFF),
    bgSunken: Color(0xFFECEEF1),
    bgSkeleton: Color(0xFFE6E9ED),
    borderHairline: Color(0xFFE0E3E8),
    borderDefault: Color(0xFFC5CBD3),
    borderFocus: Color(0xFF1F6F8B),
    textPrimary: Color(0xFF15191E),
    textSecondary: Color(0xFF545D69),
    textPlaceholder: Color(0xFF828B96),
    textDisabled: Color(0xFFA9B0B9),
    textAccent: Color(0xFF1A6580),
    iconPrimary: Color(0xFF2A3038),
    iconSecondary: Color(0xFF6B7480),
    bgActionPrimary: Color(0xFF1F6F8B),
    bgActionPrimaryPressed: Color(0xFF175A71),
    textOnActionPrimary: Color(0xFFFFFFFF),
    bgActionSecondary: Color(0xFFFFFFFF),
    bgActionSecondaryPressed: Color(0xFFEEF3F5),
    borderActionSecondary: Color(0xFFB7C0CA),
    textOnActionSecondary: Color(0xFF15191E),
    bgActionDanger: Color(0xFFB42318),
    bgActionDangerPressed: Color(0xFF931C13),
    textOnActionDanger: Color(0xFFFFFFFF),
    bgActionDisabled: Color(0xFFE3E6EA),
    textOnActionDisabled: Color(0xFF9AA2AC),
    bgAccentSubtle: Color(0xFFE2EFF3),
    bgSuccessSubtle: Color(0xFFE3F2E8),
    textSuccess: Color(0xFF236B41),
    bgCautionSubtle: Color(0xFFFBF0D6),
    textCaution: Color(0xFF805600),
    bgDangerSubtle: Color(0xFFFCE8E6),
    textDanger: Color(0xFFA3211A),
    bgProgressTrack: Color(0xFFE0E5EA),
    fillProgress: Color(0xFF1F6F8B),
    thermalNominal: Color(0xFF2E8A55),
    thermalFair: Color(0xFFB07A00),
    thermalSerious: Color(0xFFC4561A),
    thermalCritical: Color(0xFFB42318),
    bgScrim: Color(0x66101418),
  );

  /// The dark palette: the same roles on a blue-black ground, the accent
  /// lifted for contrast.
  static const BenchColours dark = BenchColours(
    bgCanvas: Color(0xFF0E1115),
    bgSurface: Color(0xFF161A20),
    bgSunken: Color(0xFF0A0C0F),
    bgSkeleton: Color(0xFF1F242B),
    borderHairline: Color(0xFF252B33),
    borderDefault: Color(0xFF3A424D),
    borderFocus: Color(0xFF6DBAD3),
    textPrimary: Color(0xFFE6E9ED),
    textSecondary: Color(0xFFA1AAB5),
    textPlaceholder: Color(0xFF6E7782),
    textDisabled: Color(0xFF4A515A),
    textAccent: Color(0xFF7CC3DB),
    iconPrimary: Color(0xFFD5DAE0),
    iconSecondary: Color(0xFF8E97A2),
    bgActionPrimary: Color(0xFF5FB3CF),
    bgActionPrimaryPressed: Color(0xFF4A9DB9),
    textOnActionPrimary: Color(0xFF08171C),
    bgActionSecondary: Color(0xFF161A20),
    bgActionSecondaryPressed: Color(0xFF1E252D),
    borderActionSecondary: Color(0xFF46505C),
    textOnActionSecondary: Color(0xFFE6E9ED),
    bgActionDanger: Color(0xFFE5786D),
    bgActionDangerPressed: Color(0xFFCF6257),
    textOnActionDanger: Color(0xFF1F0806),
    bgActionDisabled: Color(0xFF23282F),
    textOnActionDisabled: Color(0xFF5A626C),
    bgAccentSubtle: Color(0xFF11303A),
    bgSuccessSubtle: Color(0xFF12291C),
    textSuccess: Color(0xFF7BCB9C),
    bgCautionSubtle: Color(0xFF2E2410),
    textCaution: Color(0xFFE6BA5C),
    bgDangerSubtle: Color(0xFF3A1613),
    textDanger: Color(0xFFF2958C),
    bgProgressTrack: Color(0xFF252B33),
    fillProgress: Color(0xFF5FB3CF),
    thermalNominal: Color(0xFF6CC08F),
    thermalFair: Color(0xFFE3B451),
    thermalSerious: Color(0xFFEE8D52),
    thermalCritical: Color(0xFFF08A80),
    bgScrim: Color(0x99050709),
  );

  /// The palette for [brightness].
  static BenchColours resolve(Brightness brightness) =>
      brightness == Brightness.light ? light : dark;

  /// The screen behind every card.
  final Color bgCanvas;

  /// A card or dialog surface, one step above the canvas.
  final Color bgSurface;

  /// A well inside a surface: code blocks, text fields.
  final Color bgSunken;

  /// The placeholder bars drawn while a card loads for the first time.
  final Color bgSkeleton;

  /// The 1 px edge of a card and the divider between rows.
  final Color borderHairline;

  /// The edge of an input or an unselected control.
  final Color borderDefault;

  /// The focus ring and the focused input edge.
  final Color borderFocus;

  /// Body and headline text.
  final Color textPrimary;

  /// Labels, captions and supporting text.
  final Color textSecondary;

  /// Hint text inside an empty field.
  final Color textPlaceholder;

  /// Text of a control that cannot be used right now.
  final Color textDisabled;

  /// An emphasised value or a link-like affordance.
  final Color textAccent;

  /// An icon that carries meaning on its own.
  final Color iconPrimary;

  /// A supporting icon beside a label.
  final Color iconSecondary;

  /// The one primary action on a card (Start, Upload all).
  final Color bgActionPrimary;

  /// The primary action while pressed.
  final Color bgActionPrimaryPressed;

  /// Label and spinner on [bgActionPrimary].
  final Color textOnActionPrimary;

  /// A secondary action's fill.
  final Color bgActionSecondary;

  /// A secondary action while pressed.
  final Color bgActionSecondaryPressed;

  /// A secondary action's outline.
  final Color borderActionSecondary;

  /// Label on [bgActionSecondary].
  final Color textOnActionSecondary;

  /// A destructive action (Stop).
  final Color bgActionDanger;

  /// A destructive action while pressed.
  final Color bgActionDangerPressed;

  /// Label on [bgActionDanger].
  final Color textOnActionDanger;

  /// Any action that cannot be used right now.
  final Color bgActionDisabled;

  /// Label on [bgActionDisabled].
  final Color textOnActionDisabled;

  /// A quiet accent ground: the running chip, a selected row.
  final Color bgAccentSubtle;

  /// Ground of a done or uploaded status.
  final Color bgSuccessSubtle;

  /// Text and icon of a done or uploaded status.
  final Color textSuccess;

  /// Ground of a warning: charging, test mode, skipped.
  final Color bgCautionSubtle;

  /// Text and icon of a warning.
  final Color textCaution;

  /// Ground of a failure banner or failed status.
  final Color bgDangerSubtle;

  /// Text and icon of a failure.
  final Color textDanger;

  /// The unfilled part of a progress bar.
  final Color bgProgressTrack;

  /// The filled part of a progress bar.
  final Color fillProgress;

  /// Thermal state nominal: safe to measure.
  final Color thermalNominal;

  /// Thermal state fair: warm, still measurable.
  final Color thermalFair;

  /// Thermal state serious: the run will cool down before the next job.
  final Color thermalSerious;

  /// Thermal state critical: results from now are throttled.
  final Color thermalCritical;

  /// The barrier behind a dialog. Never pure black.
  final Color bgScrim;

  /// A copy with the given colours replaced.
  BenchColours copyWith({
    Color? bgCanvas,
    Color? bgSurface,
    Color? bgSunken,
    Color? bgSkeleton,
    Color? borderHairline,
    Color? borderDefault,
    Color? borderFocus,
    Color? textPrimary,
    Color? textSecondary,
    Color? textPlaceholder,
    Color? textDisabled,
    Color? textAccent,
    Color? iconPrimary,
    Color? iconSecondary,
    Color? bgActionPrimary,
    Color? bgActionPrimaryPressed,
    Color? textOnActionPrimary,
    Color? bgActionSecondary,
    Color? bgActionSecondaryPressed,
    Color? borderActionSecondary,
    Color? textOnActionSecondary,
    Color? bgActionDanger,
    Color? bgActionDangerPressed,
    Color? textOnActionDanger,
    Color? bgActionDisabled,
    Color? textOnActionDisabled,
    Color? bgAccentSubtle,
    Color? bgSuccessSubtle,
    Color? textSuccess,
    Color? bgCautionSubtle,
    Color? textCaution,
    Color? bgDangerSubtle,
    Color? textDanger,
    Color? bgProgressTrack,
    Color? fillProgress,
    Color? thermalNominal,
    Color? thermalFair,
    Color? thermalSerious,
    Color? thermalCritical,
    Color? bgScrim,
  }) => BenchColours(
    bgCanvas: bgCanvas ?? this.bgCanvas,
    bgSurface: bgSurface ?? this.bgSurface,
    bgSunken: bgSunken ?? this.bgSunken,
    bgSkeleton: bgSkeleton ?? this.bgSkeleton,
    borderHairline: borderHairline ?? this.borderHairline,
    borderDefault: borderDefault ?? this.borderDefault,
    borderFocus: borderFocus ?? this.borderFocus,
    textPrimary: textPrimary ?? this.textPrimary,
    textSecondary: textSecondary ?? this.textSecondary,
    textPlaceholder: textPlaceholder ?? this.textPlaceholder,
    textDisabled: textDisabled ?? this.textDisabled,
    textAccent: textAccent ?? this.textAccent,
    iconPrimary: iconPrimary ?? this.iconPrimary,
    iconSecondary: iconSecondary ?? this.iconSecondary,
    bgActionPrimary: bgActionPrimary ?? this.bgActionPrimary,
    bgActionPrimaryPressed:
        bgActionPrimaryPressed ?? this.bgActionPrimaryPressed,
    textOnActionPrimary: textOnActionPrimary ?? this.textOnActionPrimary,
    bgActionSecondary: bgActionSecondary ?? this.bgActionSecondary,
    bgActionSecondaryPressed:
        bgActionSecondaryPressed ?? this.bgActionSecondaryPressed,
    borderActionSecondary: borderActionSecondary ?? this.borderActionSecondary,
    textOnActionSecondary: textOnActionSecondary ?? this.textOnActionSecondary,
    bgActionDanger: bgActionDanger ?? this.bgActionDanger,
    bgActionDangerPressed: bgActionDangerPressed ?? this.bgActionDangerPressed,
    textOnActionDanger: textOnActionDanger ?? this.textOnActionDanger,
    bgActionDisabled: bgActionDisabled ?? this.bgActionDisabled,
    textOnActionDisabled: textOnActionDisabled ?? this.textOnActionDisabled,
    bgAccentSubtle: bgAccentSubtle ?? this.bgAccentSubtle,
    bgSuccessSubtle: bgSuccessSubtle ?? this.bgSuccessSubtle,
    textSuccess: textSuccess ?? this.textSuccess,
    bgCautionSubtle: bgCautionSubtle ?? this.bgCautionSubtle,
    textCaution: textCaution ?? this.textCaution,
    bgDangerSubtle: bgDangerSubtle ?? this.bgDangerSubtle,
    textDanger: textDanger ?? this.textDanger,
    bgProgressTrack: bgProgressTrack ?? this.bgProgressTrack,
    fillProgress: fillProgress ?? this.fillProgress,
    thermalNominal: thermalNominal ?? this.thermalNominal,
    thermalFair: thermalFair ?? this.thermalFair,
    thermalSerious: thermalSerious ?? this.thermalSerious,
    thermalCritical: thermalCritical ?? this.thermalCritical,
    bgScrim: bgScrim ?? this.bgScrim,
  );

  /// Interpolates every colour, so a theme switch fades instead of
  /// snapping.
  BenchColours lerp(BenchColours other, double t) => BenchColours(
    bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
    bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
    bgSunken: Color.lerp(bgSunken, other.bgSunken, t)!,
    bgSkeleton: Color.lerp(bgSkeleton, other.bgSkeleton, t)!,
    borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
    borderDefault: Color.lerp(borderDefault, other.borderDefault, t)!,
    borderFocus: Color.lerp(borderFocus, other.borderFocus, t)!,
    textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
    textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
    textPlaceholder: Color.lerp(textPlaceholder, other.textPlaceholder, t)!,
    textDisabled: Color.lerp(textDisabled, other.textDisabled, t)!,
    textAccent: Color.lerp(textAccent, other.textAccent, t)!,
    iconPrimary: Color.lerp(iconPrimary, other.iconPrimary, t)!,
    iconSecondary: Color.lerp(iconSecondary, other.iconSecondary, t)!,
    bgActionPrimary: Color.lerp(bgActionPrimary, other.bgActionPrimary, t)!,
    bgActionPrimaryPressed: Color.lerp(
      bgActionPrimaryPressed,
      other.bgActionPrimaryPressed,
      t,
    )!,
    textOnActionPrimary: Color.lerp(
      textOnActionPrimary,
      other.textOnActionPrimary,
      t,
    )!,
    bgActionSecondary: Color.lerp(
      bgActionSecondary,
      other.bgActionSecondary,
      t,
    )!,
    bgActionSecondaryPressed: Color.lerp(
      bgActionSecondaryPressed,
      other.bgActionSecondaryPressed,
      t,
    )!,
    borderActionSecondary: Color.lerp(
      borderActionSecondary,
      other.borderActionSecondary,
      t,
    )!,
    textOnActionSecondary: Color.lerp(
      textOnActionSecondary,
      other.textOnActionSecondary,
      t,
    )!,
    bgActionDanger: Color.lerp(bgActionDanger, other.bgActionDanger, t)!,
    bgActionDangerPressed: Color.lerp(
      bgActionDangerPressed,
      other.bgActionDangerPressed,
      t,
    )!,
    textOnActionDanger: Color.lerp(
      textOnActionDanger,
      other.textOnActionDanger,
      t,
    )!,
    bgActionDisabled: Color.lerp(bgActionDisabled, other.bgActionDisabled, t)!,
    textOnActionDisabled: Color.lerp(
      textOnActionDisabled,
      other.textOnActionDisabled,
      t,
    )!,
    bgAccentSubtle: Color.lerp(bgAccentSubtle, other.bgAccentSubtle, t)!,
    bgSuccessSubtle: Color.lerp(bgSuccessSubtle, other.bgSuccessSubtle, t)!,
    textSuccess: Color.lerp(textSuccess, other.textSuccess, t)!,
    bgCautionSubtle: Color.lerp(bgCautionSubtle, other.bgCautionSubtle, t)!,
    textCaution: Color.lerp(textCaution, other.textCaution, t)!,
    bgDangerSubtle: Color.lerp(bgDangerSubtle, other.bgDangerSubtle, t)!,
    textDanger: Color.lerp(textDanger, other.textDanger, t)!,
    bgProgressTrack: Color.lerp(bgProgressTrack, other.bgProgressTrack, t)!,
    fillProgress: Color.lerp(fillProgress, other.fillProgress, t)!,
    thermalNominal: Color.lerp(thermalNominal, other.thermalNominal, t)!,
    thermalFair: Color.lerp(thermalFair, other.thermalFair, t)!,
    thermalSerious: Color.lerp(thermalSerious, other.thermalSerious, t)!,
    thermalCritical: Color.lerp(thermalCritical, other.thermalCritical, t)!,
    bgScrim: Color.lerp(bgScrim, other.bgScrim, t)!,
  );

  List<Color> get _all => <Color>[
    bgCanvas,
    bgSurface,
    bgSunken,
    bgSkeleton,
    borderHairline,
    borderDefault,
    borderFocus,
    textPrimary,
    textSecondary,
    textPlaceholder,
    textDisabled,
    textAccent,
    iconPrimary,
    iconSecondary,
    bgActionPrimary,
    bgActionPrimaryPressed,
    textOnActionPrimary,
    bgActionSecondary,
    bgActionSecondaryPressed,
    borderActionSecondary,
    textOnActionSecondary,
    bgActionDanger,
    bgActionDangerPressed,
    textOnActionDanger,
    bgActionDisabled,
    textOnActionDisabled,
    bgAccentSubtle,
    bgSuccessSubtle,
    textSuccess,
    bgCautionSubtle,
    textCaution,
    bgDangerSubtle,
    textDanger,
    bgProgressTrack,
    fillProgress,
    thermalNominal,
    thermalFair,
    thermalSerious,
    thermalCritical,
    bgScrim,
  ];

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! BenchColours) return false;
    final mine = _all;
    final theirs = other._all;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_all);
}

/// Type slots. Sizes are in logical pixels and scale with the system text
/// size; nothing clamps them below 200%.
///
/// The family is the platform's own (San Francisco on iOS, Roboto on Android),
/// so nothing is bundled or fetched. [mono] and [metric] use tabular figures
/// so a changing number does not make its row jitter.
@immutable
class BenchTypography {
  /// Creates a type set. Use [BenchTypography.standard].
  const BenchTypography({
    required this.titleLarge,
    required this.titleMedium,
    required this.titleSmall,
    required this.bodyMedium,
    required this.bodySmall,
    required this.label,
    required this.caption,
    required this.mono,
    required this.metric,
  });

  /// The one type scale.
  static const BenchTypography standard = BenchTypography(
    titleLarge: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w600,
      height: 1.27,
    ),
    titleMedium: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      height: 1.3,
    ),
    titleSmall: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      height: 1.33,
    ),
    bodyMedium: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w400,
      height: 1.4,
    ),
    bodySmall: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 1.38,
    ),
    label: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3),
    caption: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.33),
    mono: TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: <String>['Menlo', 'Courier New'],
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 1.4,
      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    ),
    metric: TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      height: 1.2,
      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    ),
  );

  /// The app bar title.
  final TextStyle titleLarge;

  /// A card title.
  final TextStyle titleMedium;

  /// A row headline inside a card, a dialog title.
  final TextStyle titleSmall;

  /// Running text.
  final TextStyle bodyMedium;

  /// Secondary running text: an empty-state body, a switch description.
  final TextStyle bodySmall;

  /// Button and chip labels, fact-row labels.
  final TextStyle label;

  /// The smallest text: references, timestamps, hints.
  final TextStyle caption;

  /// Machine text: file names, item ids, the pull command.
  final TextStyle mono;

  /// A number that is the point of the row: tok/s, progress, ETA.
  final TextStyle metric;

  /// A copy with the given slots replaced.
  BenchTypography copyWith({
    TextStyle? titleLarge,
    TextStyle? titleMedium,
    TextStyle? titleSmall,
    TextStyle? bodyMedium,
    TextStyle? bodySmall,
    TextStyle? label,
    TextStyle? caption,
    TextStyle? mono,
    TextStyle? metric,
  }) => BenchTypography(
    titleLarge: titleLarge ?? this.titleLarge,
    titleMedium: titleMedium ?? this.titleMedium,
    titleSmall: titleSmall ?? this.titleSmall,
    bodyMedium: bodyMedium ?? this.bodyMedium,
    bodySmall: bodySmall ?? this.bodySmall,
    label: label ?? this.label,
    caption: caption ?? this.caption,
    mono: mono ?? this.mono,
    metric: metric ?? this.metric,
  );

  /// Interpolates every slot.
  BenchTypography lerp(BenchTypography other, double t) => BenchTypography(
    titleLarge: TextStyle.lerp(titleLarge, other.titleLarge, t)!,
    titleMedium: TextStyle.lerp(titleMedium, other.titleMedium, t)!,
    titleSmall: TextStyle.lerp(titleSmall, other.titleSmall, t)!,
    bodyMedium: TextStyle.lerp(bodyMedium, other.bodyMedium, t)!,
    bodySmall: TextStyle.lerp(bodySmall, other.bodySmall, t)!,
    label: TextStyle.lerp(label, other.label, t)!,
    caption: TextStyle.lerp(caption, other.caption, t)!,
    mono: TextStyle.lerp(mono, other.mono, t)!,
    metric: TextStyle.lerp(metric, other.metric, t)!,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BenchTypography &&
          other.titleLarge == titleLarge &&
          other.titleMedium == titleMedium &&
          other.titleSmall == titleSmall &&
          other.bodyMedium == bodyMedium &&
          other.bodySmall == bodySmall &&
          other.label == label &&
          other.caption == caption &&
          other.mono == mono &&
          other.metric == metric;

  @override
  int get hashCode => Object.hash(
    titleLarge,
    titleMedium,
    titleSmall,
    bodyMedium,
    bodySmall,
    label,
    caption,
    mono,
    metric,
  );
}

// The spacing grid, library-private: a widget names a gap or a padding below,
// never a number. 2/4/8/12/16/24/32 and nothing between.
const double _s2 = 2;
const double _s4 = 4;
const double _s8 = 8;
const double _s12 = 12;
const double _s16 = 16;
const double _s24 = 24;
const double _s32 = 32;

/// Gaps (between siblings), paddings (inside a container) and sizes.
@immutable
class BenchSpace {
  /// Creates a space set; every value defaults to the standard grid.
  const BenchSpace({
    this.gapGlyph = _s2,
    this.gapInline = _s8,
    this.gapStack = _s12,
    this.gapGroup = _s16,
    this.gapBlock = _s24,
    this.gapSection = _s32,
    this.padScreenX = _s16,
    this.padScreenY = _s16,
    this.padCardX = _s16,
    this.padCardY = _s16,
    this.padControlX = _s16,
    this.padControlY = _s12,
    this.padChipX = _s8,
    this.padChipY = _s2,
    this.padFieldX = _s12,
    this.padFieldY = _s12,
    this.padDialog = _s24,
    this.iconSizeSmall = _s16,
    this.iconSizeDefault = 20,
    this.iconSizeLarge = _s24,
    this.iconSizeDisplay = 40,
    this.controlMinHeight = 44,
    this.progressHeight = 6,
    this.indicatorSize = _s8,
    this.skeletonLineHeight = _s12,
    this.gapSkeleton = _s4,
  });

  /// Between a glyph and its neighbour (a status dot and its text).
  final double gapGlyph;

  /// Between inline siblings in a row.
  final double gapInline;

  /// Between stacked lines inside one group.
  final double gapStack;

  /// Between groups inside a card.
  final double gapGroup;

  /// Between cards.
  final double gapBlock;

  /// Above a section that starts a new topic.
  final double gapSection;

  /// Screen edge padding, start and end.
  final double padScreenX;

  /// Screen edge padding, top and bottom of the scroll view.
  final double padScreenY;

  /// Card padding, start and end.
  final double padCardX;

  /// Card padding, top and bottom.
  final double padCardY;

  /// Button padding, start and end.
  final double padControlX;

  /// Button padding, top and bottom.
  final double padControlY;

  /// Chip padding, start and end.
  final double padChipX;

  /// Chip padding, top and bottom.
  final double padChipY;

  /// Text field content padding, start and end.
  final double padFieldX;

  /// Text field content padding, top and bottom.
  final double padFieldY;

  /// Dialog padding.
  final double padDialog;

  /// An icon inside a chip or a loader inside a control.
  final double iconSizeSmall;

  /// An icon beside a label.
  final double iconSizeDefault;

  /// A standalone icon, the error-state glyph.
  final double iconSizeLarge;

  /// The empty-state glyph.
  final double iconSizeDisplay;

  /// The minimum height of anything tappable (44 pt, Apple HIG).
  final double controlMinHeight;

  /// The thickness of a progress bar.
  final double progressHeight;

  /// The diameter of a status dot (thermal state).
  final double indicatorSize;

  /// The height of one skeleton bar.
  final double skeletonLineHeight;

  /// Between skeleton bars.
  final double gapSkeleton;

  /// A copy with the given values replaced.
  BenchSpace copyWith({
    double? gapGlyph,
    double? gapInline,
    double? gapStack,
    double? gapGroup,
    double? gapBlock,
    double? gapSection,
    double? padScreenX,
    double? padScreenY,
    double? padCardX,
    double? padCardY,
    double? padControlX,
    double? padControlY,
    double? padChipX,
    double? padChipY,
    double? padFieldX,
    double? padFieldY,
    double? padDialog,
    double? iconSizeSmall,
    double? iconSizeDefault,
    double? iconSizeLarge,
    double? iconSizeDisplay,
    double? controlMinHeight,
    double? progressHeight,
    double? indicatorSize,
    double? skeletonLineHeight,
    double? gapSkeleton,
  }) => BenchSpace(
    gapGlyph: gapGlyph ?? this.gapGlyph,
    gapInline: gapInline ?? this.gapInline,
    gapStack: gapStack ?? this.gapStack,
    gapGroup: gapGroup ?? this.gapGroup,
    gapBlock: gapBlock ?? this.gapBlock,
    gapSection: gapSection ?? this.gapSection,
    padScreenX: padScreenX ?? this.padScreenX,
    padScreenY: padScreenY ?? this.padScreenY,
    padCardX: padCardX ?? this.padCardX,
    padCardY: padCardY ?? this.padCardY,
    padControlX: padControlX ?? this.padControlX,
    padControlY: padControlY ?? this.padControlY,
    padChipX: padChipX ?? this.padChipX,
    padChipY: padChipY ?? this.padChipY,
    padFieldX: padFieldX ?? this.padFieldX,
    padFieldY: padFieldY ?? this.padFieldY,
    padDialog: padDialog ?? this.padDialog,
    iconSizeSmall: iconSizeSmall ?? this.iconSizeSmall,
    iconSizeDefault: iconSizeDefault ?? this.iconSizeDefault,
    iconSizeLarge: iconSizeLarge ?? this.iconSizeLarge,
    iconSizeDisplay: iconSizeDisplay ?? this.iconSizeDisplay,
    controlMinHeight: controlMinHeight ?? this.controlMinHeight,
    progressHeight: progressHeight ?? this.progressHeight,
    indicatorSize: indicatorSize ?? this.indicatorSize,
    skeletonLineHeight: skeletonLineHeight ?? this.skeletonLineHeight,
    gapSkeleton: gapSkeleton ?? this.gapSkeleton,
  );

  /// Interpolates every value.
  BenchSpace lerp(BenchSpace other, double t) {
    double l(double a, double b) => lerpDouble(a, b, t)!;
    return BenchSpace(
      gapGlyph: l(gapGlyph, other.gapGlyph),
      gapInline: l(gapInline, other.gapInline),
      gapStack: l(gapStack, other.gapStack),
      gapGroup: l(gapGroup, other.gapGroup),
      gapBlock: l(gapBlock, other.gapBlock),
      gapSection: l(gapSection, other.gapSection),
      padScreenX: l(padScreenX, other.padScreenX),
      padScreenY: l(padScreenY, other.padScreenY),
      padCardX: l(padCardX, other.padCardX),
      padCardY: l(padCardY, other.padCardY),
      padControlX: l(padControlX, other.padControlX),
      padControlY: l(padControlY, other.padControlY),
      padChipX: l(padChipX, other.padChipX),
      padChipY: l(padChipY, other.padChipY),
      padFieldX: l(padFieldX, other.padFieldX),
      padFieldY: l(padFieldY, other.padFieldY),
      padDialog: l(padDialog, other.padDialog),
      iconSizeSmall: l(iconSizeSmall, other.iconSizeSmall),
      iconSizeDefault: l(iconSizeDefault, other.iconSizeDefault),
      iconSizeLarge: l(iconSizeLarge, other.iconSizeLarge),
      iconSizeDisplay: l(iconSizeDisplay, other.iconSizeDisplay),
      controlMinHeight: l(controlMinHeight, other.controlMinHeight),
      progressHeight: l(progressHeight, other.progressHeight),
      indicatorSize: l(indicatorSize, other.indicatorSize),
      skeletonLineHeight: l(skeletonLineHeight, other.skeletonLineHeight),
      gapSkeleton: l(gapSkeleton, other.gapSkeleton),
    );
  }

  List<double> get _all => <double>[
    gapGlyph,
    gapInline,
    gapStack,
    gapGroup,
    gapBlock,
    gapSection,
    padScreenX,
    padScreenY,
    padCardX,
    padCardY,
    padControlX,
    padControlY,
    padChipX,
    padChipY,
    padFieldX,
    padFieldY,
    padDialog,
    iconSizeSmall,
    iconSizeDefault,
    iconSizeLarge,
    iconSizeDisplay,
    controlMinHeight,
    progressHeight,
    indicatorSize,
    skeletonLineHeight,
    gapSkeleton,
  ];

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! BenchSpace) return false;
    final mine = _all;
    final theirs = other._all;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_all);
}

/// Radii and border widths. The same in light and dark.
@immutable
class BenchShape {
  /// Creates a shape set; every value defaults to the standard one.
  const BenchShape({
    this.radiusCard = 12,
    this.radiusControl = 10,
    this.radiusField = 10,
    this.radiusChip = 6,
    this.radiusDialog = 16,
    this.radiusPill = 999,
    this.borderWidthHairline = 1,
    this.borderWidthControl = 1,
    this.borderWidthEmphasis = 2,
  });

  /// A card's corners.
  final double radiusCard;

  /// A button's corners.
  final double radiusControl;

  /// A text field's and a code block's corners.
  final double radiusField;

  /// A status chip's corners.
  final double radiusChip;

  /// A dialog's corners.
  final double radiusDialog;

  /// Fully rounded ends: a progress bar, a status dot.
  final double radiusPill;

  /// A card edge or a divider.
  final double borderWidthHairline;

  /// An input or secondary-button outline.
  final double borderWidthControl;

  /// A focused input, a spinner stroke.
  final double borderWidthEmphasis;

  /// A copy with the given values replaced.
  BenchShape copyWith({
    double? radiusCard,
    double? radiusControl,
    double? radiusField,
    double? radiusChip,
    double? radiusDialog,
    double? radiusPill,
    double? borderWidthHairline,
    double? borderWidthControl,
    double? borderWidthEmphasis,
  }) => BenchShape(
    radiusCard: radiusCard ?? this.radiusCard,
    radiusControl: radiusControl ?? this.radiusControl,
    radiusField: radiusField ?? this.radiusField,
    radiusChip: radiusChip ?? this.radiusChip,
    radiusDialog: radiusDialog ?? this.radiusDialog,
    radiusPill: radiusPill ?? this.radiusPill,
    borderWidthHairline: borderWidthHairline ?? this.borderWidthHairline,
    borderWidthControl: borderWidthControl ?? this.borderWidthControl,
    borderWidthEmphasis: borderWidthEmphasis ?? this.borderWidthEmphasis,
  );

  /// Interpolates every value.
  BenchShape lerp(BenchShape other, double t) {
    double l(double a, double b) => lerpDouble(a, b, t)!;
    return BenchShape(
      radiusCard: l(radiusCard, other.radiusCard),
      radiusControl: l(radiusControl, other.radiusControl),
      radiusField: l(radiusField, other.radiusField),
      radiusChip: l(radiusChip, other.radiusChip),
      radiusDialog: l(radiusDialog, other.radiusDialog),
      radiusPill: l(radiusPill, other.radiusPill),
      borderWidthHairline: l(borderWidthHairline, other.borderWidthHairline),
      borderWidthControl: l(borderWidthControl, other.borderWidthControl),
      borderWidthEmphasis: l(borderWidthEmphasis, other.borderWidthEmphasis),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BenchShape &&
          other.radiusCard == radiusCard &&
          other.radiusControl == radiusControl &&
          other.radiusField == radiusField &&
          other.radiusChip == radiusChip &&
          other.radiusDialog == radiusDialog &&
          other.radiusPill == radiusPill &&
          other.borderWidthHairline == borderWidthHairline &&
          other.borderWidthControl == borderWidthControl &&
          other.borderWidthEmphasis == borderWidthEmphasis;

  @override
  int get hashCode => Object.hash(
    radiusCard,
    radiusControl,
    radiusField,
    radiusChip,
    radiusDialog,
    radiusPill,
    borderWidthHairline,
    borderWidthControl,
    borderWidthEmphasis,
  );
}

/// The ease-out used for everything that moves: fast start, soft landing.
const Curve benchEaseOut = Cubic(0.23, 1, 0.32, 1);

/// Durations and curves. Swapped wholesale for [BenchMotion.reduced] when the
/// platform asks for reduced motion; never interpolated.
@immutable
class BenchMotion {
  /// Creates a motion set. Use [standard] or [reduced].
  const BenchMotion({
    required this.press,
    required this.short,
    required this.medium,
    required this.progress,
    required this.themeSwitch,
    this.curve = benchEaseOut,
  });

  /// The default motion.
  static const BenchMotion standard = BenchMotion(
    press: Duration(milliseconds: 80),
    short: Duration(milliseconds: 160),
    medium: Duration(milliseconds: 240),
    progress: Duration(milliseconds: 300),
    themeSwitch: Duration(milliseconds: 200),
  );

  /// Reduced motion: every change is instant.
  static const BenchMotion reduced = BenchMotion(
    press: Duration.zero,
    short: Duration.zero,
    medium: Duration.zero,
    progress: Duration.zero,
    themeSwitch: Duration.zero,
  );

  /// A pressed state's fill change.
  final Duration press;

  /// A small state change: a chip's colour, a switch.
  final Duration short;

  /// A region swapping branches (loading to ready).
  final Duration medium;

  /// A progress bar moving to its new value.
  final Duration progress;

  /// Light to dark.
  final Duration themeSwitch;

  /// The curve for all of the above.
  final Curve curve;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BenchMotion &&
          other.press == press &&
          other.short == short &&
          other.medium == medium &&
          other.progress == progress &&
          other.themeSwitch == themeSwitch &&
          other.curve == curve;

  @override
  int get hashCode =>
      Object.hash(press, short, medium, progress, themeSwitch, curve);
}

/// **One** `ThemeExtension` with five typed groups.
///
/// The group accessor for type is [typography], not `type`, because
/// `ThemeExtension` already declares `Object get type`.
@immutable
class BenchTokens extends ThemeExtension<BenchTokens> {
  /// Creates a token set from five resolved groups.
  const BenchTokens({
    required this.colours,
    required this.typography,
    required this.space,
    required this.shape,
    required this.motion,
  });

  /// The only constructor a theme should use: everything resolved once, at
  /// theme construction, never inside a widget.
  factory BenchTokens.resolve(
    Brightness brightness, {
    bool reduceMotion = false,
  }) => BenchTokens(
    colours: BenchColours.resolve(brightness),
    typography: BenchTypography.standard,
    space: const BenchSpace(),
    shape: const BenchShape(),
    motion: reduceMotion ? BenchMotion.reduced : BenchMotion.standard,
  );

  /// Semantic colours.
  final BenchColours colours;

  /// Type slots.
  final BenchTypography typography;

  /// Gaps, paddings and sizes.
  final BenchSpace space;

  /// Radii and border widths.
  final BenchShape shape;

  /// Durations and curves.
  final BenchMotion motion;

  @override
  BenchTokens copyWith({
    BenchColours? colours,
    BenchTypography? typography,
    BenchSpace? space,
    BenchShape? shape,
    BenchMotion? motion,
  }) => BenchTokens(
    colours: colours ?? this.colours,
    typography: typography ?? this.typography,
    space: space ?? this.space,
    shape: shape ?? this.shape,
    motion: motion ?? this.motion,
  );

  @override
  BenchTokens lerp(BenchTokens? other, double t) {
    // `ThemeData.lerp` passes null when the other theme lacks the extension.
    if (other == null) return this;
    return BenchTokens(
      colours: colours.lerp(other.colours, t),
      typography: typography.lerp(other.typography, t),
      space: space.lerp(other.space, t),
      shape: shape.lerp(other.shape, t),
      // A `Duration` has no meaningful midpoint and a `Curve` has no lerp:
      // motion switches at the halfway point instead.
      motion: t < 0.5 ? motion : other.motion,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BenchTokens &&
          other.colours == colours &&
          other.typography == typography &&
          other.space == space &&
          other.shape == shape &&
          other.motion == motion;

  @override
  int get hashCode => Object.hash(colours, typography, space, shape, motion);
}
