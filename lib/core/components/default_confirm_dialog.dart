/// A two-button confirmation: "Stop the run?" → Keep running / Stop run.
///
/// The tone of the confirming action is the named constructor. Open it with
/// `await DefaultConfirmDialog.destructive(...).show(context)`, which
/// resolves to true only when the person confirms; dismissing the dialog is a
/// no.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/default_button.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// A confirmation dialog.
class DefaultConfirmDialog extends StatelessWidget {
  /// Confirming throws work away or interrupts it.
  const DefaultConfirmDialog.destructive({
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.cancelLabel,
    super.key,
  }) : _tone = ButtonTone.destructive;

  /// Confirming is an ordinary action.
  const DefaultConfirmDialog.neutral({
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.cancelLabel,
    super.key,
  }) : _tone = ButtonTone.primary;

  /// The question.
  final String title;

  /// What happens if the answer is yes.
  final String body;

  /// The confirming verb.
  final String confirmLabel;

  /// The verb that keeps things as they are.
  final String cancelLabel;

  final ButtonTone _tone;

  /// Opens the dialog over [context]; true only if the person confirmed.
  Future<bool> show(BuildContext context) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (_) => this,
    );
    return answer ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final space = context.space;
    void confirm() => Navigator.of(context).pop(true);
    return AlertDialog(
      title: DefaultText.titleSmall(text: title),
      content: DefaultText.bodyMedium(
        text: body,
        colour: TextColour.textSecondary,
      ),
      contentPadding: EdgeInsetsDirectional.fromSTEB(
        space.padDialog,
        space.gapStack,
        space.padDialog,
        space.gapGroup,
      ),
      actionsPadding: EdgeInsetsDirectional.fromSTEB(
        space.padDialog,
        0,
        space.padDialog,
        space.padDialog,
      ),
      actions: <Widget>[
        DefaultButton.secondary(
          label: cancelLabel,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        switch (_tone) {
          ButtonTone.destructive => DefaultButton.destructive(
            label: confirmLabel,
            onPressed: confirm,
          ),
          ButtonTone.primary || ButtonTone.secondary => DefaultButton.primary(
            label: confirmLabel,
            onPressed: confirm,
          ),
        },
      ],
    );
  }
}
