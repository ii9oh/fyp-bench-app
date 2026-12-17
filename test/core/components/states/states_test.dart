/// The loading / error / empty triad and `DefaultAsyncView`, in English and
/// Arabic.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/components/default_progress_bar.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/components/states/default_async_view.dart';
import 'package:fyp_bench/core/components/states/default_empty_state.dart';
import 'package:fyp_bench/core/components/states/default_error_state.dart';
import 'package:fyp_bench/core/components/states/default_loader.dart';
import 'package:fyp_bench/core/result/result_of.dart';

import '../../../helpers/pump_app.dart';

const ModelFailure _failure = ModelFailure(
  kind: FailureKind.format,
  reference: 'ModelPlan.jobs',
);

Widget _view(ModelAsync<String> state) => DefaultAsyncView<String>(
  state: state,
  loadingLabel: 'Loading',
  builder: (_, value) => DefaultText.bodyMedium(text: 'value:$value'),
  emptyBuilder: (_, empty) =>
      DefaultEmptyState.line(reason: empty.reason, headline: 'empty'),
  failureBuilder: (_, failed) => DefaultErrorState.region(
    headline: 'failed',
    message: failed.failure.kind.name,
  ),
  failureBannerBuilder: (_, failed) =>
      const DefaultErrorState.banner(headline: 'banner', message: 'm'),
);

void main() {
  for (final locale in localesUnderTest) {
    group('in ${locale.languageCode}', () {
      testWidgets('DefaultAsyncView renders each branch', (tester) async {
        Future<void> show(ModelAsync<String> state) =>
            tester.pumpComponent(_view(state), locale: locale);

        await show(const AsyncLoading<String>());
        expect(find.byKey(DefaultAsyncView.skeletonKey), findsOneWidget);

        await show(const AsyncLoading<String>(previous: 'old'));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('value:old'), findsOneWidget);
        expect(find.byKey(DefaultAsyncView.refreshLineKey), findsOneWidget);

        await show(const AsyncReady<String>('new'));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('value:new'), findsOneWidget);
        expect(find.byType(DefaultProgressBar), findsNothing);

        await show(const AsyncEmpty<String>(EmptyReason.firstRun));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('empty'), findsOneWidget);

        await show(const AsyncFailed<String>(_failure));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('failed'), findsOneWidget);
        expect(find.text('format'), findsOneWidget);

        await show(const AsyncFailed<String>(_failure, previous: 'kept'));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('banner'), findsOneWidget);
        expect(find.text('value:kept'), findsOneWidget);
        // A failure never empties a card: the region error is not drawn
        // over retained content.
        expect(find.text('failed'), findsNothing);
      });

      testWidgets('DefaultErrorState shows the reference and retries', (
        tester,
      ) async {
        var retries = 0;
        await tester.pumpComponent(
          DefaultErrorState.region(
            headline: 'The plan could not be read',
            message: 'Export it again.',
            reference: 'Reference: ModelPlan.jobs',
            retryLabel: 'Try again',
            onRetry: () => retries++,
          ),
          locale: locale,
        );
        expect(find.text('Reference: ModelPlan.jobs'), findsOneWidget);
        await tester.tap(find.text('Try again'));
        expect(retries, 1);
      });

      testWidgets('DefaultEmptyState picks its glyph from the reason', (
        tester,
      ) async {
        var actions = 0;
        await tester.pumpComponent(
          Column(
            children: <Widget>[
              DefaultEmptyState(
                reason: EmptyReason.firstRun,
                headline: 'No plan',
                body: 'Push one',
                actionLabel: 'Reload',
                onAction: () => actions++,
              ),
              const DefaultEmptyState(
                reason: EmptyReason.completed,
                headline: 'All done',
              ),
            ],
          ),
          locale: locale,
        );
        expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
        await tester.tap(find.text('Reload'));
        expect(actions, 1);
      });

      testWidgets('DefaultLoader has both legal variants', (tester) async {
        await tester.pumpComponent(
          const Row(
            children: <Widget>[
              DefaultLoader.inControl(),
              DefaultLoader.refresh(),
            ],
          ),
          locale: locale,
        );
        expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
      });
    });
  }

  test('every empty reason has its own glyph', () {
    final glyphs = EmptyReason.values.map(DefaultEmptyState.glyphFor).toSet();
    expect(glyphs, hasLength(EmptyReason.values.length));
  });

  test('a completed or awaitingInput state refuses an action', () {
    expect(
      () => DefaultEmptyState(
        reason: EmptyReason.completed,
        headline: 'h',
        actionLabel: 'a',
        onAction: () {},
      ),
      throwsAssertionError,
    );
  });

  test('a retry is a label and a callback, or neither', () {
    expect(
      () => DefaultErrorState.region(
        headline: 'h',
        message: 'm',
        retryLabel: 'r',
      ),
      throwsAssertionError,
    );
  });
}
