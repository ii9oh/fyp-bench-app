/// A [ModelFailure] in the bench cards' words: the body is chosen by
/// `FailureKind`, the reference is shown small, and a retry is offered when
/// the failure is retryable and the caller has one.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/states/default_error_state.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/result/result_of.dart';

/// A failure rendered with [DefaultErrorState].
class BenchFailureWidget extends StatelessWidget {
  /// Replaces the region's content.
  const BenchFailureWidget.region({
    required this.headline,
    required this.failure,
    this.onRetry,
    super.key,
  }) : _isBanner = false;

  /// Sits above content that is still on screen.
  const BenchFailureWidget.banner({
    required this.headline,
    required this.failure,
    this.onRetry,
    super.key,
  }) : _isBanner = true;

  /// What failed, already localised.
  final String headline;

  /// Why.
  final ModelFailure failure;

  /// What retry does, if anything.
  final VoidCallback? onRetry;

  final bool _isBanner;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final retry = failure.isRetryable ? onRetry : null;
    final message = l10n.commonFailureBody(failure.kind.name);
    final reference = l10n.commonFailureReference(failure.reference);
    final retryLabel = retry == null ? null : l10n.commonActionRetry;
    return _isBanner
        ? DefaultErrorState.banner(
            headline: headline,
            message: message,
            reference: reference,
            retryLabel: retryLabel,
            onRetry: retry,
          )
        : DefaultErrorState.region(
            headline: headline,
            message: message,
            reference: reference,
            retryLabel: retryLabel,
            onRetry: retry,
          );
  }
}
