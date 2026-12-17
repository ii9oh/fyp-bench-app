/// A linear progress bar: overall run progress, or an indeterminate line over
/// content that is refreshing.
///
/// Progress indicators live only in `lib/core/components`
/// (test/house_rules_test.dart), so every bar in the app looks and announces
/// the same.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// A rounded linear progress bar.
class DefaultProgressBar extends StatelessWidget {
  /// A bar at [value] (0 to 1), animating to each new value.
  ///
  /// [semanticsLabel] says what is progressing (for example the Run card
  /// title); the spoken value is the percentage. Flutter requires a progress
  /// node's value to be numeric, so "Job 2 of 6" belongs in the text beside
  /// the bar, not here.
  const DefaultProgressBar.determinate({
    required double this.value,
    required this.semanticsLabel,
    super.key,
  }) : assert(value >= 0 && value <= 1, 'value is a fraction: 0 to 1.');

  /// A bar with no known end.
  const DefaultProgressBar.indeterminate({
    required this.semanticsLabel,
    super.key,
  }) : value = null;

  /// The fraction done, or null for indeterminate.
  final double? value;

  /// What is progressing.
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colours;
    final space = context.space;
    final radius = BorderRadius.circular(context.shape.radiusPill);

    Widget bar(double? v) => ClipRRect(
      borderRadius: radius,
      child: LinearProgressIndicator(
        value: v,
        minHeight: space.progressHeight,
        color: c.fillProgress,
        backgroundColor: c.bgProgressTrack,
        semanticsLabel: semanticsLabel,
      ),
    );

    final value = this.value;
    if (value == null) return bar(null);
    final motion = context.motion;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: motion.progress,
      curve: motion.curve,
      builder: (context, animated, _) => bar(animated),
    );
  }
}
