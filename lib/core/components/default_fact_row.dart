/// One "label: value" line of a card: "Battery · 87% · on battery".
///
/// The label sits at the start, the value at the end, and both wrap rather
/// than truncate (a long model name stays readable at 200% text size). The
/// `.indicated` variant puts a status dot before the value, for the thermal
/// state; the value still says the state in words.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// A label and its value on one row.
class DefaultFactRow extends StatelessWidget {
  /// A plain label/value row.
  const DefaultFactRow.plain({
    required this.label,
    required this.value,
    super.key,
  }) : indicator = null;

  /// A label/value row with a status dot in [indicator], a colour read from
  /// `context.colours` (for example `thermalSerious`).
  const DefaultFactRow.indicated({
    required this.label,
    required this.value,
    required Color this.indicator,
    super.key,
  });

  /// What the value is.
  final String label;

  /// The value.
  final String value;

  /// The status dot's colour, if any.
  final Color? indicator;

  @override
  Widget build(BuildContext context) {
    final space = context.space;
    final indicator = this.indicator;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: DefaultText.label(text: label)),
          SizedBox(width: space.gapInline),
          Flexible(
            flex: 2,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (indicator != null) ...<Widget>[
                  ExcludeSemantics(
                    child: Container(
                      width: space.indicatorSize,
                      height: space.indicatorSize,
                      decoration: BoxDecoration(
                        color: indicator,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  SizedBox(width: space.gapInline),
                ],
                Flexible(
                  child: DefaultText.bodyMedium(
                    text: value,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
