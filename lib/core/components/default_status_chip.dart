/// A small label that reports a state: a job's status, an upload's status,
/// test mode on.
///
/// The tone is the named constructor. Colour is never the only signal: the
/// label always says the state in words, so the chip reads the same in
/// greyscale and to a screen reader.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// The five chip tones.
enum ChipTone {
  /// Not started or not applicable: pending, not uploaded.
  neutral,

  /// In progress: running, uploading.
  accent,

  /// Finished well: done, uploaded.
  success,

  /// Needs attention but not broken: skipped, charging, test mode.
  caution,

  /// Failed.
  danger,
}

/// A compact status label on a tinted ground.
class DefaultStatusChip extends StatelessWidget {
  /// Not started or not applicable.
  const DefaultStatusChip.neutral({required this.label, this.icon, super.key})
    : tone = ChipTone.neutral;

  /// In progress.
  const DefaultStatusChip.accent({required this.label, this.icon, super.key})
    : tone = ChipTone.accent;

  /// Finished well.
  const DefaultStatusChip.success({required this.label, this.icon, super.key})
    : tone = ChipTone.success;

  /// Needs attention.
  const DefaultStatusChip.caution({required this.label, this.icon, super.key})
    : tone = ChipTone.caution;

  /// Failed.
  const DefaultStatusChip.danger({required this.label, this.icon, super.key})
    : tone = ChipTone.danger;

  /// Which tone. Set by the named constructor.
  final ChipTone tone;

  /// The state in words, from `context.l10n`.
  final String label;

  /// An optional icon before the label.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colours;
    final space = context.space;
    final (Color ground, Color content) = switch (tone) {
      ChipTone.neutral => (c.bgSunken, c.textSecondary),
      ChipTone.accent => (c.bgAccentSubtle, c.textAccent),
      ChipTone.success => (c.bgSuccessSubtle, c.textSuccess),
      ChipTone.caution => (c.bgCautionSubtle, c.textCaution),
      ChipTone.danger => (c.bgDangerSubtle, c.textDanger),
    };
    final icon = this.icon;
    return AnimatedContainer(
      duration: context.motion.short,
      curve: context.motion.curve,
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: space.padChipX,
        vertical: space.padChipY,
      ),
      decoration: BoxDecoration(
        color: ground,
        borderRadius: BorderRadius.circular(context.shape.radiusChip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            ExcludeSemantics(
              child: Icon(icon, size: space.iconSizeSmall, color: content),
            ),
            SizedBox(width: space.gapGlyph),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.caption.copyWith(color: content),
            ),
          ),
        ],
      ),
    );
  }
}
