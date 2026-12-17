/// The empty branch of a region, driven by its [EmptyReason].
///
/// Copied in shape from Nuvai-CRM-App `DefaultEmptyState`
/// (docs/research/03-real-code.md §7). The reason picks the glyph and decides
/// whether an action is allowed: `awaitingInput` and `completed` are prompts
/// and good news, never buttons. Empty is not failure, so nothing here is
/// red.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/components/default_button.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// An empty region: glyph, headline, optional body and action.
class DefaultEmptyState extends StatelessWidget {
  /// The full empty state.
  const DefaultEmptyState({
    required this.reason,
    required this.headline,
    this.body,
    this.actionLabel,
    this.onAction,
    super.key,
  }) : assert(
         (actionLabel == null) == (onAction == null),
         'An action is a label and a callback, or neither.',
       ),
       assert(
         onAction == null ||
             (reason != EmptyReason.awaitingInput &&
                 reason != EmptyReason.completed),
         'awaitingInput is a prompt and completed is good news: no action.',
       ),
       _isLine = false;

  /// One line with no glyph, for a small region inside a card.
  const DefaultEmptyState.line({
    required this.reason,
    required this.headline,
    super.key,
  }) : body = null,
       actionLabel = null,
       onAction = null,
       _isLine = true;

  /// Why the region is empty.
  final EmptyReason reason;

  /// What is (not) here.
  final String headline;

  /// How to fill it, if there is a way.
  final String? body;

  /// The action's label.
  final String? actionLabel;

  /// The action.
  final VoidCallback? onAction;

  final bool _isLine;

  /// The glyph for [reason]. Never swapped between reasons: a first-run glyph
  /// on a finished state reads as "something is missing".
  static IconData glyphFor(EmptyReason reason) => switch (reason) {
    EmptyReason.firstRun => Icons.inbox_outlined,
    EmptyReason.awaitingInput => Icons.play_circle_outline,
    EmptyReason.completed => Icons.check_circle_outline,
    EmptyReason.unavailable => Icons.do_not_disturb_on_outlined,
  };

  @override
  Widget build(BuildContext context) {
    if (_isLine) {
      return DefaultText.bodySmall(text: headline);
    }
    final c = context.colours;
    final space = context.space;
    final body = this.body;
    final actionLabel = this.actionLabel;
    final onAction = this.onAction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ExcludeSemantics(
          child: Icon(
            glyphFor(reason),
            size: space.iconSizeDisplay,
            color: reason == EmptyReason.completed
                ? c.textSuccess
                : c.iconSecondary,
          ),
        ),
        SizedBox(height: space.gapStack),
        DefaultText.titleSmall(text: headline),
        if (body != null) ...<Widget>[
          SizedBox(height: space.gapInline),
          DefaultText.bodySmall(text: body),
        ],
        if (actionLabel != null && onAction != null) ...<Widget>[
          SizedBox(height: space.gapGroup),
          DefaultButton.secondary(label: actionLabel, onPressed: onAction),
        ],
      ],
    );
  }
}
