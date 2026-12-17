/// A card: one surface with a hairline edge, holding one topic of the screen.
///
/// Copied in shape from Nuvai-CRM-App `DefaultCard`
/// (docs/research/03-real-code.md §7). `DefaultCard.plain` holds any child;
/// `DefaultCard.titled` puts a `DefaultSectionHeader` above it, which is how
/// the four cards of `ScreenBench` (Device, Plan, Run, Results) are built.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/default_section_header.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// A surface with a hairline border and card padding.
class DefaultCard extends StatelessWidget {
  /// A card around [child] with no header.
  const DefaultCard.plain({required this.child, super.key})
    : title = null,
      trailing = null;

  /// A card with a [title] header (and optional [trailing] widget at the end
  /// of the header row) above [child].
  const DefaultCard.titled({
    required String this.title,
    required this.child,
    this.trailing,
    super.key,
  });

  /// The card's header text, or null for a plain card.
  final String? title;

  /// A widget at the end of the header row, such as a status chip.
  final Widget? trailing;

  /// The card's content.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colours;
    final space = context.space;
    final shape = context.shape;
    final title = this.title;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(shape.radiusCard),
        border: Border.all(
          color: c.borderHairline,
          width: shape.borderWidthHairline,
        ),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: space.padCardX,
          vertical: space.padCardY,
        ),
        child: title == null
            ? child
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  DefaultSectionHeader(title: title, trailing: trailing),
                  SizedBox(height: space.gapGroup),
                  child,
                ],
              ),
      ),
    );
  }
}
