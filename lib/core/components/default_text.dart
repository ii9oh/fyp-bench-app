/// Text, in one of the type slots and one of the semantic colours.
///
/// Copied in shape from Nuvai-CRM-App `DefaultText`
/// (docs/research/03-real-code.md §7): the slot is the named constructor
/// (`DefaultText.titleMedium(text: …)`), never a `TextStyle` at the call site.
/// Screens use this, never a bare `Text`.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/style/bench_tokens.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// Which semantic colour a [DefaultText] is drawn in.
enum TextColour {
  /// Body and headline text.
  textPrimary,

  /// Labels and supporting text.
  textSecondary,

  /// Placeholder-weight text.
  textPlaceholder,

  /// Text of something that cannot be used right now.
  textDisabled,

  /// An emphasised value.
  textAccent,

  /// A done or uploaded status.
  textSuccess,

  /// A warning.
  textCaution,

  /// A failure.
  textDanger;

  /// The colour this names in [colours].
  Color resolve(BenchColours colours) => switch (this) {
    textPrimary => colours.textPrimary,
    textSecondary => colours.textSecondary,
    textPlaceholder => colours.textPlaceholder,
    textDisabled => colours.textDisabled,
    textAccent => colours.textAccent,
    textSuccess => colours.textSuccess,
    textCaution => colours.textCaution,
    textDanger => colours.textDanger,
  };
}

enum _Slot {
  titleLarge,
  titleMedium,
  titleSmall,
  bodyMedium,
  bodySmall,
  label,
  caption,
  mono,
  metric;

  TextStyle resolve(BenchTypography t) => switch (this) {
    titleLarge => t.titleLarge,
    titleMedium => t.titleMedium,
    titleSmall => t.titleSmall,
    bodyMedium => t.bodyMedium,
    bodySmall => t.bodySmall,
    label => t.label,
    caption => t.caption,
    mono => t.mono,
    metric => t.metric,
  };
}

/// Text in a type slot. One named constructor per slot.
class DefaultText extends StatelessWidget {
  /// The app bar title.
  const DefaultText.titleLarge({
    required this.text,
    this.colour = TextColour.textPrimary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.titleLarge;

  /// A card title.
  const DefaultText.titleMedium({
    required this.text,
    this.colour = TextColour.textPrimary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.titleMedium;

  /// A row headline or dialog title.
  const DefaultText.titleSmall({
    required this.text,
    this.colour = TextColour.textPrimary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.titleSmall;

  /// Running text.
  const DefaultText.bodyMedium({
    required this.text,
    this.colour = TextColour.textPrimary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.bodyMedium;

  /// Secondary running text. Secondary colour by default.
  const DefaultText.bodySmall({
    required this.text,
    this.colour = TextColour.textSecondary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.bodySmall;

  /// A label: fact-row labels, chip text. Secondary colour by default.
  const DefaultText.label({
    required this.text,
    this.colour = TextColour.textSecondary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.label;

  /// The smallest text: references, hints. Secondary colour by default.
  const DefaultText.caption({
    required this.text,
    this.colour = TextColour.textSecondary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.caption;

  /// Machine text: ids, file names, commands.
  const DefaultText.mono({
    required this.text,
    this.colour = TextColour.textPrimary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.mono;

  /// A number that is the point of its row. Tabular figures.
  const DefaultText.metric({
    required this.text,
    this.colour = TextColour.textPrimary,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    super.key,
  }) : _slot = _Slot.metric;

  /// What it says. Always from `context.l10n` or data, never a literal.
  final String text;

  /// Which semantic colour.
  final TextColour colour;

  /// Truncates with an ellipsis after this many lines; null wraps freely.
  final int? maxLines;

  /// Alignment. `start`/`end` only, so it mirrors in Arabic.
  final TextAlign textAlign;

  /// What a screen reader says instead of [text], if different.
  final String? semanticsLabel;

  final _Slot _slot;

  @override
  Widget build(BuildContext context) {
    final style = _slot
        .resolve(context.typography)
        .copyWith(color: colour.resolve(context.colours));
    return Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      textAlign: textAlign,
      semanticsLabel: semanticsLabel,
    );
  }
}
