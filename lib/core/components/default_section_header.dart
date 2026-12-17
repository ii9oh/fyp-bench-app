/// The header row of a card or a group: a title at the start, an optional
/// widget at the end.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// A title with an optional trailing widget.
class DefaultSectionHeader extends StatelessWidget {
  /// Creates a header for [title].
  const DefaultSectionHeader({required this.title, this.trailing, super.key});

  /// The header text.
  final String title;

  /// A widget at the end of the row, such as a status chip.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return Semantics(
      header: true,
      child: Row(
        children: <Widget>[
          Expanded(child: DefaultText.titleMedium(text: title)),
          if (trailing != null) ...<Widget>[
            SizedBox(width: context.space.gapInline),
            trailing,
          ],
        ],
      ),
    );
  }
}
