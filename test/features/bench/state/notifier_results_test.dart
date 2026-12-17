/// `NotifierResults`: Upload all runs once however often it is tapped, never
/// while a run is writing its files, and the pull command waits for the
/// phone's platform instead of guessing one.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/features/bench/models/helper_harness.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/repo/repo_bench.dart';
import 'package:fyp_bench/features/bench/state/notifier_bench.dart';
import 'package:fyp_bench/features/bench/state/notifier_results.dart';
import 'package:fyp_bench/features/bench/state/state_bench.dart';

import '../../../helpers/fakes_bench.dart';

class _FixedNotifierBench extends NotifierBench {
  _FixedNotifierBench(this.fixed);

  final StateBench fixed;

  @override
  StateBench build() => fixed;
}

void main() {
  late FakeRepoBench repo;
  late FakeServiceDeviceMetrics metrics;

  setUp(() {
    repo = FakeRepoBench()
      ..results = const Success(<ModelResultFile>[
        ModelResultFile(name: 'a.jsonl', bytes: 10, lines: 1),
        ModelResultFile(name: 'a.meta.json', bytes: 10, lines: 1),
      ]);
    metrics = FakeServiceDeviceMetrics();
  });

  ProviderContainer container([
    BenchStatus status = BenchStatus.idle,
  ]) {
    final c = ProviderContainer(
      overrides: [
        providerRepoBench.overrideWithValue(repo),
        providerServiceDeviceMetrics.overrideWithValue(metrics),
        providerClock.overrideWithValue(() => DateTime.utc(2026, 10, 20)),
        providerBench.overrideWith(
          () => _FixedNotifierBench(StateBench(status: status)),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a second tap during the refresh does not upload twice '
      '(dart-correctness-8)', () async {
    final c = container();
    final notifier = c.read(providerResults.notifier)
      ..setReceiverUrl('http://127.0.0.1:8765/upload');
    await pumpEventQueue();
    final gate = repo.listGate = Completer<void>();
    final first = notifier.uploadAll();
    final second = notifier.uploadAll();
    gate.complete();
    await Future.wait(<Future<void>>[first, second]);
    expect(repo.uploaded, <String>['a.jsonl', 'a.meta.json']);
  });

  test('Upload all does nothing while a run is active '
      '(dart-correctness-8)', () async {
    final c = container(BenchStatus.running);
    final notifier = c.read(providerResults.notifier)
      ..setReceiverUrl('http://127.0.0.1:8765/upload');
    await pumpEventQueue();
    await notifier.uploadAll();
    expect(repo.uploaded, isEmpty);
  });

  test('the pull command waits for the platform (house-style-1)', () async {
    final completer = Completer<void>();
    metrics.info = Success(fixtureDevice.copyWith(platform: 'ios'));
    final c = container();
    // Device info is still loading: no command, and certainly not Android.
    expect(c.read(providerPullCommand), isNull);
    c.listen<String?>(providerPullCommand, (_, next) {
      if (next != null && !completer.isCompleted) completer.complete();
    });
    await completer.future;
    expect(c.read(providerPullCommand), pullCommandFor('ios'));
  });
}
