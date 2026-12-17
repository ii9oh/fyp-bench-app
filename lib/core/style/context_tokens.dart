/// The only way a widget reads a token: `context.colours.textPrimary`,
/// `context.space.gapGroup`.
///
/// Copied from Nuvai-CRM-App `NuvaiTokensContext`
/// (docs/research/03-real-code.md §7).
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/style/bench_tokens.dart';

/// Token access on a [BuildContext].
extension BenchTokensContext on BuildContext {
  /// The whole token set. One map lookup.
  ///
  /// The `!` is deliberate: a `ThemeData` without [BenchTokens] is a
  /// configuration error, and a silent default would ship the wrong colours
  /// with no symptom.
  BenchTokens get tokens => Theme.of(this).extension<BenchTokens>()!;

  /// Shorthand for `tokens.colours`.
  BenchColours get colours => tokens.colours;

  /// Shorthand for `tokens.typography`.
  BenchTypography get typography => tokens.typography;

  /// Shorthand for `tokens.space`.
  BenchSpace get space => tokens.space;

  /// Shorthand for `tokens.shape`.
  BenchShape get shape => tokens.shape;

  /// Shorthand for `tokens.motion`.
  BenchMotion get motion => tokens.motion;
}
