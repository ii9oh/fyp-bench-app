/// One region's four branches, in one place: the exhaustive `switch` over
/// [ModelAsync] that every async card goes through.
///
/// Copied in shape from Nuvai-CRM-App `DefaultAsyncView`
/// (docs/research/03-real-code.md §7), without its timing ladder: a phone on
/// a desk reading local files does not need a 400 ms skeleton delay.
///
/// * [AsyncLoading] with no `previous` → a skeleton of `skeletonLines` bars.
/// * [AsyncLoading] with `previous` → the previous content under an
///   indeterminate line. A refresh never blanks a card.
/// * [AsyncReady] → `builder`.
/// * [AsyncEmpty] → `emptyBuilder`.
/// * [AsyncFailed] with `previous` → `failureBannerBuilder` above the
///   previous content: **a failure never empties a card**, so the banner
///   builder is required, not optional. With nothing retained →
///   `failureBuilder`.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/components/default_progress_bar.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

/// Builds a region's content from its value.
typedef DefaultAsyncBuilder<T> = Widget Function(BuildContext context, T value);

/// Builds a region's empty branch.
typedef DefaultAsyncEmptyBuilder<T> =
    Widget Function(BuildContext context, AsyncEmpty<T> state);

/// Builds a region's failed branch.
typedef DefaultAsyncFailureBuilder<T> =
    Widget Function(BuildContext context, AsyncFailed<T> state);

/// Renders a [ModelAsync] with all four branches.
class DefaultAsyncView<T> extends StatelessWidget {
  /// Creates the view for [state].
  const DefaultAsyncView({
    required this.state,
    required this.builder,
    required this.emptyBuilder,
    required this.failureBuilder,
    required this.failureBannerBuilder,
    required this.loadingLabel,
    this.skeletonLines = 3,
    super.key,
  }) : assert(skeletonLines > 0, 'A skeleton has at least one line.');

  /// Key on the first-load skeleton, for tests.
  static const Key skeletonKey = ValueKey<String>('DefaultAsyncView.skeleton');

  /// Key on the refresh line above previous content, for tests.
  static const Key refreshLineKey = ValueKey<String>(
    'DefaultAsyncView.refreshLine',
  );

  /// The region's state.
  final ModelAsync<T> state;

  /// The ready branch, also used for retained `previous` values.
  final DefaultAsyncBuilder<T> builder;

  /// The empty branch.
  final DefaultAsyncEmptyBuilder<T> emptyBuilder;

  /// The failed branch with nothing retained.
  final DefaultAsyncFailureBuilder<T> failureBuilder;

  /// The banner over retained content after a failed refresh.
  final DefaultAsyncFailureBuilder<T> failureBannerBuilder;

  /// What a screen reader says while the region loads.
  final String loadingLabel;

  /// How many skeleton bars a first load shows.
  final int skeletonLines;

  @override
  Widget build(BuildContext context) {
    final space = context.space;
    final state = this.state;
    final branch = switch (state) {
      AsyncLoading<T>(previous: final T previous?) => Column(
        key: const ValueKey<String>('loading.previous'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          DefaultProgressBar.indeterminate(
            key: refreshLineKey,
            semanticsLabel: loadingLabel,
          ),
          SizedBox(height: space.gapStack),
          builder(context, previous),
        ],
      ),
      AsyncLoading<T>() => _Skeleton(
        key: skeletonKey,
        lines: skeletonLines,
        label: loadingLabel,
      ),
      AsyncReady<T>(:final value) => KeyedSubtree(
        key: const ValueKey<String>('ready'),
        child: builder(context, value),
      ),
      AsyncEmpty<T>() => KeyedSubtree(
        key: const ValueKey<String>('empty'),
        child: emptyBuilder(context, state),
      ),
      AsyncFailed<T>(previous: final T previous?) => Column(
        key: const ValueKey<String>('failed.previous'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          failureBannerBuilder(context, state),
          SizedBox(height: space.gapStack),
          builder(context, previous),
        ],
      ),
      AsyncFailed<T>() => KeyedSubtree(
        key: const ValueKey<String>('failed'),
        child: failureBuilder(context, state),
      ),
    };
    final motion = context.motion;
    return AnimatedSwitcher(
      duration: motion.medium,
      switchInCurve: motion.curve,
      switchOutCurve: motion.curve,
      layoutBuilder: (current, previous) => Stack(
        children: <Widget>[...previous, ?current],
      ),
      child: branch,
    );
  }
}

/// Bars the shape of text, drawn while a region loads for the first time.
class _Skeleton extends StatelessWidget {
  const _Skeleton({
    required this.lines,
    required this.label,
    super.key,
  });

  final int lines;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colours;
    final space = context.space;
    final radius = BorderRadius.circular(context.shape.radiusChip);
    return Semantics(
      label: label,
      liveRegion: true,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < lines; i++) ...<Widget>[
              if (i > 0) SizedBox(height: space.gapSkeleton + space.gapInline),
              // The last bar is shorter, the way a paragraph ends.
              FractionallySizedBox(
                widthFactor: i == lines - 1 && lines > 1 ? 0.6 : 1,
                child: Container(
                  height: space.skeletonLineHeight,
                  decoration: BoxDecoration(
                    color: c.bgSkeleton,
                    borderRadius: radius,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
