/// The spinner, in the two places a spinner is legal.
///
/// Copied from Nuvai-CRM-App `DefaultLoader` (docs/research/03-real-code.md
/// §7): **inside a control the person just pressed**, replacing its label
/// (`.inControl`), and **inside a refresh affordance** (`.refresh`). There is
/// no full-screen spinner: a card loading for the first time shows the
/// skeleton in `DefaultAsyncView` instead.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

enum _LoaderVariant { inControl, refresh }

/// An indeterminate circular spinner.
class DefaultLoader extends StatelessWidget {
  /// Small, replacing a control's label, in the control's content colour
  /// (read from the enclosing [IconTheme], which `DefaultButton` publishes).
  const DefaultLoader.inControl({super.key})
    : _variant = _LoaderVariant.inControl;

  /// Larger, inside a refresh affordance, in the secondary icon colour.
  const DefaultLoader.refresh({super.key}) : _variant = _LoaderVariant.refresh;

  final _LoaderVariant _variant;

  @override
  Widget build(BuildContext context) {
    final space = context.space;
    final colours = context.colours;
    final (double size, Color colour) = switch (_variant) {
      _LoaderVariant.inControl => (
        space.iconSizeSmall,
        IconTheme.of(context).color ?? colours.textOnActionPrimary,
      ),
      _LoaderVariant.refresh => (space.iconSizeLarge, colours.iconSecondary),
    };
    // The control around it carries the busy semantics; a second announcement
    // here would say the same thing twice.
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CircularProgressIndicator(
          strokeWidth: context.shape.borderWidthEmphasis,
          strokeCap: StrokeCap.round,
          color: colour,
        ),
      ),
    );
  }
}
