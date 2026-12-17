/// A single-line text input with a label.
///
/// Variants are named constructors: `.plain` for words, `.url` for an
/// address. A URL is Latin, left-to-right content even in an Arabic layout,
/// so `.url` fixes the text direction to LTR, turns autocorrect off and uses
/// the URL keyboard.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

enum _FieldKind { plain, url }

/// A labelled text field drawing its decoration from the theme.
class DefaultTextField extends StatelessWidget {
  /// A field for ordinary text.
  const DefaultTextField.plain({
    required this.label,
    required this.controller,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    super.key,
  }) : _kind = _FieldKind.plain;

  /// A field for a URL, such as the receiver address.
  const DefaultTextField.url({
    required this.label,
    required this.controller,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    super.key,
  }) : _kind = _FieldKind.url;

  /// The field's label.
  final String label;

  /// Holds the text. Owned by the caller.
  final TextEditingController controller;

  /// Placeholder shown while empty.
  final String? hint;

  /// Called on every edit.
  final ValueChanged<String>? onChanged;

  /// Called when the keyboard's done action is pressed.
  final ValueChanged<String>? onSubmitted;

  /// Whether the field accepts input.
  final bool enabled;

  final _FieldKind _kind;

  @override
  Widget build(BuildContext context) {
    final type = context.typography;
    final isUrl = _kind == _FieldKind.url;
    final textStyle = (isUrl ? type.mono : type.bodyMedium).copyWith(
      color: enabled
          ? context.colours.textPrimary
          : context.colours.textDisabled,
    );
    return TextField(
      controller: controller,
      enabled: enabled,
      style: textStyle,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.done,
      keyboardType: isUrl ? TextInputType.url : TextInputType.text,
      autocorrect: !isUrl,
      enableSuggestions: !isUrl,
      textDirection: isUrl ? TextDirection.ltr : null,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
  }
}
