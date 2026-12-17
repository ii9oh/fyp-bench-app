/// The failed branch of a region: what went wrong, where, and a retry.
///
/// Copied in shape from Nuvai-CRM-App `DefaultErrorState`
/// (docs/research/03-real-code.md §7). The words come from the caller, which
/// picks them by `FailureKind` (`context.l10n.commonFailureBody(kind.name)`);
/// the reference (`ModelFailure.reference`) is shown small so a screenshot is
/// enough to find the line. A retry is a label and a callback, or neither.
///
/// `.region` replaces a card's content; `.banner` sits above content that is
/// still on screen (`AsyncFailed.previous`), because a failure never empties a
/// card.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/default_button.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

enum _ErrorPlacement { region, banner }

/// An error message with an optional retry.
class DefaultErrorState extends StatelessWidget {
  /// Replaces the region's content.
  const DefaultErrorState.region({
    required this.headline,
    required this.message,
    this.reference,
    this.retryLabel,
    this.onRetry,
    super.key,
  }) : assert(
         (retryLabel == null) == (onRetry == null),
         'A retry is a label and a callback, or neither.',
       ),
       _placement = _ErrorPlacement.region;

  /// Sits above content that is still shown.
  const DefaultErrorState.banner({
    required this.headline,
    required this.message,
    this.reference,
    this.retryLabel,
    this.onRetry,
    super.key,
  }) : assert(
         (retryLabel == null) == (onRetry == null),
         'A retry is a label and a callback, or neither.',
       ),
       _placement = _ErrorPlacement.banner;

  /// What failed, in one line.
  final String headline;

  /// Why, and what to do about it.
  final String message;

  /// The already-localised reference line, if any.
  final String? reference;

  /// The retry button's label.
  final String? retryLabel;

  /// What retry does.
  final VoidCallback? onRetry;

  final _ErrorPlacement _placement;

  @override
  Widget build(BuildContext context) {
    final c = context.colours;
    final space = context.space;
    final reference = this.reference;
    final retryLabel = this.retryLabel;
    final onRetry = this.onRetry;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ExcludeSemantics(
              child: Icon(
                Icons.error_outline,
                size: space.iconSizeLarge,
                color: c.textDanger,
              ),
            ),
            SizedBox(width: space.gapInline),
            Expanded(child: DefaultText.titleSmall(text: headline)),
          ],
        ),
        SizedBox(height: space.gapStack),
        DefaultText.bodyMedium(
          text: message,
          colour: TextColour.textSecondary,
        ),
        if (reference != null) ...<Widget>[
          SizedBox(height: space.gapInline),
          DefaultText.caption(text: reference),
        ],
        if (retryLabel != null && onRetry != null) ...<Widget>[
          SizedBox(height: space.gapGroup),
          DefaultButton.secondary(label: retryLabel, onPressed: onRetry),
        ],
      ],
    );

    final semantic = Semantics(liveRegion: true, child: content);
    return switch (_placement) {
      _ErrorPlacement.region => semantic,
      _ErrorPlacement.banner => DecoratedBox(
        decoration: BoxDecoration(
          color: c.bgDangerSubtle,
          borderRadius: BorderRadius.circular(context.shape.radiusField),
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: space.padFieldX,
            vertical: space.padFieldY,
          ),
          child: semantic,
        ),
      ),
    };
  }
}
