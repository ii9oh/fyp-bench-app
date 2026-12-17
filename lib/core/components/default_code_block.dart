/// Machine text the person may need to copy: the `app_pull.sh` command.
///
/// Selectable, monospaced, on a sunken ground, with a Copy button that puts
/// the text on the clipboard and then shows [DefaultCodeBlock.copiedLabel].
/// Code is left-to-right content, so the text direction is fixed to LTR even
/// in an Arabic layout; the button stays at the layout's end.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// A copyable block of monospaced text.
class DefaultCodeBlock extends StatefulWidget {
  /// Creates a code block showing [code].
  const DefaultCodeBlock({
    required this.code,
    required this.copyLabel,
    required this.copiedLabel,
    this.onCopied,
    super.key,
  });

  /// The text, exactly as it should be pasted.
  final String code;

  /// The Copy button's label.
  final String copyLabel;

  /// The button's label once the text has been copied.
  final String copiedLabel;

  /// Called after the clipboard write completes.
  final VoidCallback? onCopied;

  @override
  State<DefaultCodeBlock> createState() => _DefaultCodeBlockState();
}

class _DefaultCodeBlockState extends State<DefaultCodeBlock> {
  bool _copied = false;

  @override
  void didUpdateWidget(DefaultCodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code) _copied = false;
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    widget.onCopied?.call();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colours;
    final space = context.space;
    final type = context.typography;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bgSunken,
        borderRadius: BorderRadius.circular(context.shape.radiusField),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: space.padFieldX,
          top: space.gapGlyph,
          bottom: space.gapGlyph,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: SelectableText(
                widget.code,
                textDirection: TextDirection.ltr,
                style: type.mono.copyWith(color: c.textPrimary),
              ),
            ),
            TextButton(
              onPressed: () => unawaited(_copy()),
              style: TextButton.styleFrom(
                foregroundColor: c.textAccent,
                minimumSize: Size.square(space.controlMinHeight),
                textStyle: type.label,
              ),
              child: Text(_copied ? widget.copiedLabel : widget.copyLabel),
            ),
          ],
        ),
      ),
    );
  }
}
