/// The page frame: an app bar with the title, and the body.
///
/// Copied in shape from Nuvai-CRM-App `DefaultScaffold`
/// (docs/research/03-real-code.md §7). Screens use this, never a raw
/// `Scaffold`. FYP Bench has one screen, so there are two variants:
/// `.scrolling` (a column of cards, the bench screen) and `.body` (any single
/// child, for a placeholder or a test host).
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// A screen with a title bar.
class DefaultScaffold extends StatelessWidget {
  /// A scrolling column of [children], separated by the gap between cards.
  const DefaultScaffold.scrolling({
    required this.title,
    required List<Widget> this.children,
    super.key,
  }) : child = null;

  /// A single [child] under the title bar, padded to the screen edges.
  const DefaultScaffold.body({
    required this.title,
    required Widget this.child,
    super.key,
  }) : children = null;

  /// The app bar title.
  final String title;

  /// The cards, for `.scrolling`.
  final List<Widget>? children;

  /// The body, for `.body`.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final space = context.space;
    final padding = EdgeInsetsDirectional.fromSTEB(
      space.padScreenX,
      space.padScreenY,
      space.padScreenX,
      space.padScreenY,
    );
    final children = this.children;
    final body = children != null
        ? ListView.separated(
            padding: padding,
            itemCount: children.length,
            itemBuilder: (_, i) => children[i],
            separatorBuilder: (_, _) => SizedBox(height: space.gapBlock),
          )
        : Padding(padding: padding, child: child);
    return Scaffold(
      appBar: AppBar(title: DefaultText.titleLarge(text: title, maxLines: 1)),
      body: SafeArea(top: false, child: body),
    );
  }
}
