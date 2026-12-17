/// `ScreenBench` in English and Arabic: the empty plan, a plan that failed
/// to parse, a run in progress and a finished run. Every expected string is
/// read from the localisations, so the same assertions hold in both.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';
import 'package:fyp_bench/core/components/default_button.dart';
import 'package:fyp_bench/core/ffi/service_engine.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/features/bench/models/helper_harness.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/models/model_result_row.dart';
import 'package:fyp_bench/features/bench/repo/repo_bench.dart';
import 'package:fyp_bench/features/bench/state/notifier_bench.dart';
import 'package:fyp_bench/features/bench/state/notifier_results.dart';
import 'package:fyp_bench/features/bench/state/state_bench.dart';
import 'package:fyp_bench/features/bench/view/screens/screen_bench.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_progress_card_widget.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_results_card_widget.dart';

import '../../../helpers/fakes_bench.dart';
import '../../../helpers/pump_app.dart';

/// A bench notifier frozen at [fixed]: no plan read, no run.
class _FixedNotifierBench extends NotifierBench {
  _FixedNotifierBench(this.fixed);

  final StateBench fixed;

  @override
  StateBench build() => fixed;
}

final DateTime _now = DateTime.utc(2026, 10, 20, 9, 30);

ModelPlanFiles _files() {
  final jobs = <ModelPlanJob>[fixtureJob('a'), fixtureJob('b')];
  return ModelPlanFiles(
    plan: fixturePlan(jobs),
    jobs: <ModelJobFiles>[
      ModelJobFiles(
        jobId: jobs[0].jobId,
        requestCount: 3,
        modelPath: '/m/a.gguf',
        modelBytes: 770 * 1024 * 1024,
      ),
      ModelJobFiles(
        jobId: jobs[1].jobId,
        requestCount: 3,
        modelPath: '/m/b.gguf',
      ),
    ],
  );
}

ModelResultRow _lastRow({bool withSpeed = true}) => ModelResultRow.fromResponse(
  context: const ModelRowContext(
    runId: 'r',
    platform: 'android',
    device: 'C51',
    osVersion: '14',
    runtimeBuild: 'b1',
    model: 'a',
    method: 'gguf',
    variant: 'Q4_K_M',
    bits: 4,
    quantFileSha256: null,
    notes: '',
  ),
  request: fixtureRequest('gsm8k-2'),
  response: chatResponse('x')..remove(withSpeed ? '' : 'timings'),
  wallS: 6.2,
  timestamp: 't',
  requestId: 'abcd1234',
).valueOrNull!;

void main() {
  late FakeRepoBench repo;
  late FakeServiceDeviceMetrics metrics;

  setUp(() {
    repo = FakeRepoBench();
    metrics = FakeServiceDeviceMetrics();
  });

  List<Override> overrides([StateBench? fixed]) => <Override>[
    providerRepoBench.overrideWithValue(repo),
    providerServiceDeviceMetrics.overrideWithValue(metrics),
    providerServiceEngine.overrideWithValue(FakeServiceEngine()),
    providerClock.overrideWithValue(() => _now),
    if (fixed != null)
      providerBench.overrideWith(() => _FixedNotifierBench(fixed)),
  ];

  Future<AppLocalizations> pump(
    WidgetTester tester,
    Locale locale, [
    StateBench? fixed,
  ]) async {
    tester.view
      ..physicalSize = const Size(800, 4000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const ScreenBench(),
      locale: locale,
      overrides: overrides(fixed),
    );
    await tester.pump();
    final context = tester.element(find.byType(ScreenBench));
    expect(Directionality.of(context), directionOf(locale));
    return AppLocalizations.of(context);
  }

  DefaultButton runAction(WidgetTester tester) => tester.widget<DefaultButton>(
    find.byKey(BenchProgressCardWidget.actionKey),
  );

  for (final locale in localesUnderTest) {
    group('in ${locale.languageCode}', () {
      testWidgets('no plan: the empty state says how to push one', (
        tester,
      ) async {
        final l10n = await pump(tester, locale);
        expect(find.text(l10n.benchPlanEmptyHeadline), findsOneWidget);
        expect(find.text(l10n.benchPlanEmptyBody), findsOneWidget);
        expect(find.text(l10n.benchPlanActionReload), findsOneWidget);
        expect(find.text(l10n.benchRunEmptyHeadline), findsOneWidget);
        expect(find.text(l10n.benchResultsEmptyHeadline), findsOneWidget);
        // The device card shows the fake phone.
        expect(find.text('C51'), findsOneWidget);
        expect(find.text(l10n.benchDeviceValueOs('android', '14')), findsOne);
        expect(
          find.text(l10n.benchDeviceValueThermal('nominal')),
          findsOneWidget,
        );
        // Start needs a plan.
        expect(runAction(tester).onPressed, isNull);
        expect(
          find.text(pullCommandFor('android')),
          findsOneWidget,
        );
      });

      testWidgets('a plan that fails to parse: error with a retry', (
        tester,
      ) async {
        repo.plan = const Failure(
          ModelFailure(
            kind: FailureKind.format,
            reference: 'requests/smoke.jsonl:4',
          ),
        );
        final l10n = await pump(tester, locale);
        expect(find.text(l10n.benchPlanErrorHeadline), findsOneWidget);
        expect(find.text(l10n.commonFailureBody('format')), findsOneWidget);
        expect(
          find.text(l10n.commonFailureReference('requests/smoke.jsonl:4')),
          findsOneWidget,
        );
        // Retry reads the plan again; now there is none.
        repo.plan = const Success(null);
        await tester.tap(find.text(l10n.commonActionRetry));
        await tester.pump();
        await tester.pump();
        expect(find.text(l10n.benchPlanEmptyHeadline), findsOneWidget);
      });

      testWidgets('a ready plan lists its jobs and Start is enabled', (
        tester,
      ) async {
        repo.plan = Success(_files());
        final l10n = await pump(tester, locale);
        expect(find.text('pilot-test'), findsOneWidget);
        expect(find.text(l10n.benchPlanValueJob('a', 'Q4_K_M')), findsOne);
        expect(find.text(l10n.benchPlanValueRequests(3)), findsNWidgets(2));
        expect(
          find.text(
            l10n.benchPlanValueModelPresent(l10n.benchPlanValueSize(770)),
          ),
          findsOneWidget,
        );
        expect(find.text(l10n.benchPlanValueModelMissing), findsOneWidget);
        expect(
          find.text(l10n.benchPlanValueStatus('pending')),
          findsNWidgets(2),
        );
        expect(runAction(tester).onPressed, isNotNull);
        expect(runAction(tester).label, l10n.benchRunActionStart);
      });

      testWidgets('running: progress, phase, last item, Stop confirms', (
        tester,
      ) async {
        repo.results = const Success(<ModelResultFile>[
          ModelResultFile(name: 'r.jsonl', bytes: 900, lines: 2),
        ]);
        final files = _files();
        final l10n = await pump(
          tester,
          locale,
          StateBench(
            plan: AsyncReady(files),
            status: BenchStatus.running,
            jobStatuses: const <String, JobStatus>{
              'a__Q4_K_M': JobStatus.running,
            },
            jobIndex: 1,
            jobTotal: 2,
            itemIndex: 3,
            itemTotal: 3,
            itemsDone: 2,
            itemsTotal: 6,
            lastRow: _lastRow(),
            startedAt: _now.subtract(const Duration(seconds: 125)),
            etaS: 61,
          ),
        );
        expect(find.text(l10n.benchRunValueJobProgress(1, 2)), findsOne);
        expect(find.text(l10n.benchRunValueItemProgress(3, 3)), findsOne);
        // In English the phase and the job chip both read "Running".
        expect(find.text(l10n.benchRunValuePhase('running')), findsWidgets);
        expect(
          find.text(l10n.benchRunValueLastItem('gsm8k-2', 20, 6.2)),
          findsOneWidget,
        );
        expect(find.text(l10n.benchRunValueDuration(2, 5)), findsOneWidget);
        expect(find.text(l10n.benchRunValueDuration(1, 1)), findsOneWidget);
        expect(find.text(l10n.benchPlanValueStatus('running')), findsWidgets);
        expect(find.text('r.jsonl'), findsOneWidget);
        expect(find.text(l10n.benchResultsValueRows(2)), findsOneWidget);
        // Its files are still being written: no upload during a run.
        expect(
          tester
              .widget<DefaultButton>(
                find.byKey(BenchResultsCardWidget.uploadKey),
              )
              .onPressed,
          isNull,
        );
        expect(find.text(l10n.benchResultsHintRunActive), findsOneWidget);

        expect(runAction(tester).label, l10n.benchRunActionStop);
        await tester.tap(find.byKey(BenchProgressCardWidget.actionKey));
        await tester.pumpAndSettle();
        expect(find.text(l10n.benchRunStopConfirmTitle), findsOneWidget);
        await tester.tap(find.text(l10n.benchRunStopConfirmCancel));
        await tester.pumpAndSettle();
        expect(find.text(l10n.benchRunStopConfirmTitle), findsNothing);
      });

      testWidgets('finished: every job done, Start has nothing left', (
        tester,
      ) async {
        final files = _files();
        final l10n = await pump(
          tester,
          locale,
          StateBench(
            plan: AsyncReady(files),
            status: BenchStatus.finished,
            jobStatuses: const <String, JobStatus>{
              'a__Q4_K_M': JobStatus.done,
              'b__Q4_K_M': JobStatus.done,
            },
            jobIndex: 2,
            jobTotal: 2,
            itemIndex: 3,
            itemTotal: 3,
            itemsDone: 6,
            itemsTotal: 6,
            lastRow: _lastRow(),
            startedAt: _now.subtract(const Duration(minutes: 10)),
            finishedAt: _now,
          ),
        );
        expect(find.text(l10n.benchRunValuePhase('finished')), findsOne);
        expect(find.text(l10n.benchPlanValueStatus('done')), findsNWidgets(2));
        expect(find.text(l10n.benchRunValueDuration(10, 0)), findsOneWidget);
        expect(runAction(tester).onPressed, isNull);
      });

      testWidgets('a run that failed shows the error over the progress', (
        tester,
      ) async {
        final l10n = await pump(
          tester,
          locale,
          StateBench(
            plan: AsyncReady(_files()),
            status: BenchStatus.failed,
            startedAt: _now,
            finishedAt: _now,
            failure: const ModelFailure(
              kind: FailureKind.io,
              reference: 'RepoBench.appendRow',
            ),
          ),
        );
        expect(find.text(l10n.benchRunErrorHeadline), findsOneWidget);
        expect(find.text(l10n.commonFailureBody('io')), findsOneWidget);
      });

      testWidgets('the pull command follows the phone, and is never guessed '
          '(house-style-1)', (tester) async {
        metrics.info = const Failure(
          ModelFailure(kind: FailureKind.device, reference: 'deviceInfo'),
        );
        final l10n = await pump(tester, locale);
        expect(find.text(pullCommandFor('android')), findsNothing);
        expect(find.text(l10n.benchResultsPullUnavailable), findsOneWidget);
      });

      testWidgets('an iPhone gets the iOS pull command (house-style-1)', (
        tester,
      ) async {
        metrics.info = Success(fixtureDevice.copyWith(platform: 'ios'));
        await pump(tester, locale);
        expect(find.text(pullCommandFor('ios')), findsOneWidget);
        expect(find.text(pullCommandFor('android')), findsNothing);
      });

      testWidgets('a failed refresh keeps the results list under a banner '
          '(house-style-3)', (tester) async {
        repo.results = const Success(<ModelResultFile>[
          ModelResultFile(name: 'r.jsonl', bytes: 900, lines: 2),
        ]);
        final l10n = await pump(tester, locale);
        expect(find.text('r.jsonl'), findsOneWidget);
        repo.results = const Failure(
          ModelFailure(kind: FailureKind.io, reference: 'results'),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ScreenBench)),
        );
        await container.read(providerResults.notifier).refresh();
        await tester.pumpAndSettle();
        expect(find.text('r.jsonl'), findsOneWidget);
        expect(find.text(l10n.commonFailureBody('io')), findsOneWidget);
      });

      testWidgets('readings that fail from the first poll say so, with a '
          'retry, not "Not reported" (house-style-4)', (tester) async {
        metrics.snapshotFailure = const ModelFailure(
          kind: FailureKind.device,
          reference: 'ServiceDeviceMetrics.snapshot',
        );
        final l10n = await pump(tester, locale);
        expect(find.text(l10n.benchDeviceErrorHeadline), findsOneWidget);
        expect(find.text(l10n.commonFailureBody('device')), findsOneWidget);
        expect(find.text(l10n.benchDeviceValueUnavailable), findsNothing);
        // The phone itself was read: its rows stay.
        expect(find.text('C51'), findsOneWidget);
        metrics.snapshotFailure = null;
        await tester.tap(find.text(l10n.commonActionRetry));
        await tester.pumpAndSettle();
        expect(find.text(l10n.benchDeviceErrorHeadline), findsNothing);
        expect(
          find.text(l10n.benchDeviceValueThermal('nominal')),
          findsOneWidget,
        );
      });

      testWidgets('an unknown is not drawn as zero (house-style-5)', (
        tester,
      ) async {
        final files = _files();
        final l10n = await pump(
          tester,
          locale,
          StateBench(
            plan: AsyncReady(
              ModelPlanFiles(
                plan: files.plan,
                // Job b has no files entry: its count is unknown.
                jobs: <ModelJobFiles>[files.jobs.first],
              ),
            ),
            status: BenchStatus.cancelled,
            jobIndex: 1,
            jobTotal: 2,
            itemIndex: 2,
            itemTotal: 3,
            itemsDone: 2,
            itemsTotal: 6,
            lastRow: _lastRow(withSpeed: false),
            startedAt: _now.subtract(const Duration(minutes: 1)),
            finishedAt: _now,
          ),
        );
        expect(
          find.text(l10n.benchRunValueLastItemNoSpeed('gsm8k-2', 6.2)),
          findsOneWidget,
        );
        expect(
          find.text(l10n.benchRunValueLastItem('gsm8k-2', 0, 6.2)),
          findsNothing,
        );
        // A stopped run has no time left to show, and certainly not 0.
        expect(find.text(l10n.benchRunLabelEta), findsNothing);
        expect(find.text(l10n.benchRunValueDuration(0, 0)), findsNothing);
        expect(find.text(l10n.benchPlanValueRequestsUnknown), findsOneWidget);
        expect(find.text(l10n.benchPlanValueRequests(0)), findsNothing);
      });

      testWidgets('Start refused for an unknown charge state says why', (
        tester,
      ) async {
        final l10n = await pump(
          tester,
          locale,
          StateBench(
            plan: AsyncReady(_files()),
            failure: const ModelFailure(
              kind: FailureKind.device,
              reference: NotifierBench.chargeUnknownReference,
            ),
          ),
        );
        expect(find.text(l10n.benchRunBlockedChargeUnknown), findsOneWidget);
      });

      testWidgets('Start refused while charging says why', (tester) async {
        final l10n = await pump(
          tester,
          locale,
          StateBench(
            plan: AsyncReady(_files()),
            failure: const ModelFailure(
              kind: FailureKind.device,
              reference: NotifierBench.chargingReference,
            ),
          ),
        );
        expect(find.text(l10n.benchRunBlockedCharging), findsOneWidget);
        expect(find.text(l10n.benchRunLabelTestMode), findsOneWidget);
      });
    });
  }
}
