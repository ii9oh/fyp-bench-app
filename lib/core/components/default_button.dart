/// A button, in one of three tones, with a busy state.
///
/// Copied in shape from Nuvai-CRM-App `DefaultButton`
/// (docs/research/03-real-code.md §7): the tone is the named constructor
/// (`DefaultButton.primary`, `.secondary`, `.destructive`), never a flag.
/// A null [DefaultButton.onPressed] disables it.
///
/// **Busy freezes the width.** The label stays in the tree, unpainted, sizing
/// the box the spinner is centred in, so pressing Start does not make the row
/// jump. A busy button keeps its tone (it is working, not unavailable) and
/// ignores presses.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/states/default_loader.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// The three button tones.
enum ButtonTone {
  /// The one main action on a card: Start, Upload all.
  primary,

  /// Any other action: Reload plan, Copy, Keep running.
  secondary,

  /// An action that throws work away or interrupts it: Stop.
  destructive,
}

/// A tappable action with a text label.
class DefaultButton extends StatelessWidget {
  /// The main action on a card.
  const DefaultButton.primary({
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.isBusy = false,
    this.isFullWidth = false,
    super.key,
  }) : tone = ButtonTone.primary;

  /// A secondary action.
  const DefaultButton.secondary({
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.isBusy = false,
    this.isFullWidth = false,
    super.key,
  }) : tone = ButtonTone.secondary;

  /// A destructive action.
  const DefaultButton.destructive({
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.isBusy = false,
    this.isFullWidth = false,
    super.key,
  }) : tone = ButtonTone.destructive;

  /// Which tone. Set by the named constructor.
  final ButtonTone tone;

  /// The verb on the button, from `context.l10n`.
  final String label;

  /// What a press does. Null disables the button.
  final VoidCallback? onPressed;

  /// An optional icon before the label (start side, so it mirrors in RTL).
  final IconData? leadingIcon;

  /// Whether the action this button started is still running.
  final bool isBusy;

  /// Whether the button fills the width it is given.
  final bool isFullWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.colours;
    final space = context.space;
    final shape = context.shape;
    final type = context.typography;

    final (
      Color rest,
      Color pressed,
      Color content,
      Color? border,
    ) = switch (tone) {
      ButtonTone.primary => (
        c.bgActionPrimary,
        c.bgActionPrimaryPressed,
        c.textOnActionPrimary,
        null,
      ),
      ButtonTone.secondary => (
        c.bgActionSecondary,
        c.bgActionSecondaryPressed,
        c.textOnActionSecondary,
        c.borderActionSecondary,
      ),
      ButtonTone.destructive => (
        c.bgActionDanger,
        c.bgActionDangerPressed,
        c.textOnActionDanger,
        null,
      ),
    };

    final enabled = onPressed != null || isBusy;
    final foreground = enabled ? content : c.textOnActionDisabled;

    final text = Text(
      label,
      style: type.label.copyWith(color: foreground),
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );

    final labelSlot = isBusy
        ? Stack(
            alignment: AlignmentDirectional.center,
            children: <Widget>[
              Visibility.maintain(visible: false, child: text),
              const DefaultLoader.inControl(),
            ],
          )
        : text;

    final row = Row(
      mainAxisSize: isFullWidth ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (leadingIcon != null) ...<Widget>[
          Icon(leadingIcon, size: space.iconSizeDefault, color: foreground),
          SizedBox(width: space.gapInline),
        ],
        Flexible(child: labelSlot),
      ],
    );

    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll<Size>(
        Size(space.controlMinHeight, space.controlMinHeight),
      ),
      padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
        EdgeInsetsDirectional.symmetric(
          horizontal: space.padControlX,
          vertical: space.padControlY,
        ),
      ),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (!enabled) return c.bgActionDisabled;
        if (states.contains(WidgetState.pressed)) return pressed;
        return rest;
      }),
      foregroundColor: WidgetStatePropertyAll<Color>(foreground),
      overlayColor: WidgetStatePropertyAll<Color>(pressed.withValues(alpha: 0)),
      animationDuration: context.motion.press,
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(shape.radiusControl),
          side: border == null || !enabled
              ? BorderSide.none
              : BorderSide(color: border, width: shape.borderWidthControl),
        ),
      ),
    );

    return Semantics(
      button: true,
      enabled: onPressed != null && !isBusy,
      excludeSemantics: true,
      label: label,
      onTap: isBusy ? null : onPressed,
      child: IconTheme.merge(
        data: IconThemeData(color: foreground),
        child: TextButton(
          style: style,
          // Busy is inert: the press is ignored but the tone stays.
          onPressed: isBusy ? () {} : onPressed,
          child: row,
        ),
      ),
    );
  }
}
