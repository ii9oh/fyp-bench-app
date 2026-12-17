/// A labelled on/off switch filling a row: "Test mode (allow charging)".
///
/// The whole row is the target (at least `controlMinHeight` tall) and one
/// semantics node, so a screen reader says the label, the description and the
/// state together.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// A switch with a label and an optional description.
class DefaultSwitchTile extends StatelessWidget {
  /// Creates a switch row. A null [onChanged] disables it.
  const DefaultSwitchTile({
    required this.label,
    required this.value,
    required this.onChanged,
    this.description,
    super.key,
  });

  /// What the switch controls.
  final String label;

  /// A line under the label explaining the consequence.
  final String? description;

  /// Whether it is on.
  final bool value;

  /// Called with the new value. Null disables the row.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final space = context.space;
    final onChanged = this.onChanged;
    final description = this.description;
    final enabled = onChanged != null;
    return MergeSemantics(
      child: InkWell(
        onTap: enabled ? () => onChanged(!value) : null,
        borderRadius: BorderRadius.circular(context.shape.radiusControl),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: space.controlMinHeight),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    DefaultText.bodyMedium(
                      text: label,
                      colour: enabled
                          ? TextColour.textPrimary
                          : TextColour.textDisabled,
                    ),
                    if (description != null) ...<Widget>[
                      SizedBox(height: space.gapGlyph),
                      DefaultText.bodySmall(text: description),
                    ],
                  ],
                ),
              ),
              SizedBox(width: space.gapInline),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}
