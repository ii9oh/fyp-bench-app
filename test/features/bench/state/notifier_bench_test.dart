/// `NotifierBench` end to end over a real temporary `fyp_bench/` with Fakes
/// for the engine and the device channel: the charging guard, progress
/// through two jobs, the un-logged warm-up, cancel, pause and resume, resume
/// after a kill, a failed load and a checksum mismatch.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';
import 'package:fyp_bench/core/ffi/service_engine.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/core/services/service_file_store.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/models/model_result_row.dart';
import 'package:fyp_bench/features/bench/models/model_run_meta.dart';
import 'package:fyp_bench/features/bench/state/notifier_bench.dart';
import 'package:fyp_bench/features/bench/state/state_bench.dart';

import '../../../helpers/fakes_bench.dart';
import '../../../helpers/world_bench.dart';

class _World {
  _World() : tmp = Directory.systemTemp.createTempSync('fyp_notifier_');

  final Directory tmp;
  final FakeServiceEngine engine = FakeServiceEngine();
  final FakeServiceDeviceMetrics metrics = FakeServiceDeviceMetrics();
  final List<StateBench> states = <StateBench>[];

  /// Called for every run sleep (which otherwise takes no time).
  void Function(Duration duration)? onSleep;
  ProviderContainer? _container;

  ProviderContainer get container => _container!;

  String get results => '${tmp.path}/fyp_bench/results';

  String modelPath(String model) => '${tmp.path}/fyp_bench/models/$model.gguf';

  NotifierBench get notifier => container.read(providerBench.notifier);

  StateBench get state => container.read(providerBench);

  Future<void> boot() async {
    _container =
        ProviderContainer(
          overrides: [
            providerServiceEngine.overrideWithValue(engine),
            providerServiceDeviceMetrics.overrideWithValue(metrics),
            providerServiceFileStore.overrideWithValue(
              ServiceFileStore.under(tmp),
            ),
            providerBenchSleep.overrideWithValue((d) async => onSleep?.call(d)),
            providerClock.overrideWithValue(
              () => DateTime.utc(2026, 10, 20, 9),
            ),
          ],
        )..listen<StateBench>(
          providerBench,
          (_, next) => states.add(next),
          fireImmediately: true,
        );
    await _settle();
  }

  /// Lets the run go until [condition] holds; fails (instead of spinning)
  /// if it never does or [run] ends first.
  Future<void> until(bool Function() condition, Future<void> run) async {
    var ended = false;
    unawaited(run.whenComplete(() => ended = true));
    for (var i = 0; i < 500; i++) {
      if (condition()) return;
      if (ended) break;
      await pumpEventQueue();
    }
    fail('condition never held; ended: $ended, state: $state');
  }

  Future<void> _settle() async {
    for (var i = 0; i < 20; i++) {
      await pumpEventQueue();
    }
  }

  List<Map<String, Object?>> rowsOf(String model) {
    final file = Directory(results).listSync().whereType<File>().where(
      (f) =>
          f.path.endsWith('-$model-Q4_K_M.jsonl') &&
          !f.path.endsWith('.samples.jsonl'),
    );
    if (file.isEmpty) return const <Map<String, Object?>>[];
    return <Map<String, Object?>>[
      for (final line in file.single.readAsLinesSync())
        if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, Object?>,
    ];
  }

  /// The `tag` of every sample in [model]'s samples file, in order.
  List<Object?> sampleTagsOf(String model) {
    final file = Directory(results).listSync().whereType<File>().firstWhere(
      (f) => f.path.endsWith('-$model-Q4_K_M.samples.jsonl'),
    );
    return <Object?>[
      for (final line in file.readAsLinesSync())
        if (line.trim().isNotEmpty)
          (jsonDecode(line) as Map<String, Object?>)['tag'],
    ];
  }

  bool hasFile(String suffix) => Directory(
    results,
  ).listSync().whereType<File>().any((f) => f.path.endsWith(suffix));

  /// Disposes the container now (the app going away mid-run).
  void disposeContainer() {
    _container?.dispose();
    _container = null;
  }

  Map<String, Object?> metaOf(String model) {
    final file = Directory(results).listSync().whereType<File>().firstWhere(
      (f) => f.path.endsWith('-$model-Q4_K_M.meta.json'),
    );
    return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  }

  void dispose() {
    _container?.dispose();
    tmp.deleteSync(recursive: true);
  }
}

/// Delivers [state] the way the engine does, through the lifecycle channel,
/// so the notifier's own `AppLifecycleListener` sees it.
Future<void> _platformLifecycle(AppLifecycleState state) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          SystemChannels.lifecycle.name,
          SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
          (_) {},
        );

Map<String, Object?> _segment(Map<String, Object?> meta, [int index = -1]) {
  final segments = meta['segments']! as List<Object?>;
  final at = index < 0 ? segments.length + index : index;
  return (segments[at]! as Map<Object?, Object?>).cast<String, Object?>();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _World world;
  final twoJobs = <ModelPlanJob>[fixtureJob('a'), fixtureJob('b')];

  setUp(() {
    world = _World();
    addTearDown(world.dispose);
  });

  test('loads the plan on build', () async {
    writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'a', 'b'});
    await world.boot();
    expect(world.state.plan.valueOrNull?.plan.planId, 'pilot-test');
    expect(world.state.jobTotal, 2);
    expect(world.state.itemsTotal, 6);
    expect(world.state.statusOf('a__Q4_K_M'), JobStatus.pending);
  });

  group('the charging guard', () {
    test('refuses Start while charging', () async {
      writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'a', 'b'});
      await world.boot();
      world.metrics.charging = true;
      await world.notifier.start();
      expect(world.state.status, BenchStatus.idle);
      expect(
        world.state.failure?.reference,
        NotifierBench.chargingReference,
      );
      expect(world.engine.loads, isEmpty);
      expect(world.metrics.keepAwake, isEmpty);
    });

    test('test mode runs anyway and marks rows charging_override', () async {
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
        withModels: {'a'},
      );
      await world.boot();
      world.metrics.charging = true;
      world.notifier.setTestMode(enabled: true);
      await world.notifier.start();
      expect(world.state.status, BenchStatus.finished);
      final rows = world.rowsOf('a');
      expect(rows, hasLength(3));
      // The guard was overridden, and every window saw the charger.
      expect(
        rows.every((r) => r['notes'] == 'charging_override; charging'),
        isTrue,
      );
      expect(world.metaOf('a')['charging_override'], isTrue);
    });
  });

  test(
    'runs 2 jobs × 3 items: progress, rows, meta, warm-up unlogged',
    () async {
      writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'a', 'b'});
      await world.boot();
      await world.notifier.start();
      final s = world.state;

      expect(s.status, BenchStatus.finished);
      expect(s.itemsDone, 6);
      expect(s.progress, 1);
      expect(s.statusOf('a__Q4_K_M'), JobStatus.done);
      expect(s.statusOf('b__Q4_K_M'), JobStatus.done);
      expect(s.lastRow?.itemId, 'mmlu-1');
      expect(s.etaS, 0);

      // The phases came in order, and the job / item counters moved.
      final phases = world.states.map((x) => x.status).toList();
      for (final phase in <BenchStatus>[
        BenchStatus.baseline,
        BenchStatus.loadingModel,
        BenchStatus.warmUp,
        BenchStatus.running,
        BenchStatus.coolingDown,
        BenchStatus.finished,
      ]) {
        expect(phases, contains(phase));
      }
      final running = world.states.where(
        (x) => x.status == BenchStatus.running,
      );
      expect(
        running.map((x) => (x.jobIndex, x.itemIndex)).toSet(),
        <(int, int)>{(1, 1), (1, 2), (1, 3), (2, 1), (2, 2), (2, 3)},
      );

      // One warm-up per job, never logged: 4 chats, 3 rows.
      expect(world.engine.chats, hasLength(8));
      expect(world.engine.loads.first, <String>[
        'llama-server',
        '-m',
        world.modelPath('a'),
        '-c',
        '4096',
        '-t',
        '8',
        '--jinja',
      ]);
      expect(world.metrics.keepAwake, <bool>[true, false]);

      final rows = world.rowsOf('a');
      expect(rows.map((r) => r['item_id']), <String>[
        'gsm8k-1',
        'gsm8k-2',
        'mmlu-1',
      ]);
      final row = rows.first;
      expect(row.keys.toList(), <String>[
        ...ModelResultRow.runnerKeys,
        ...ModelResultRow.monitorKeys,
      ]);
      expect(row['run_id'], '20261020-090000-android-a-Q4_K_M');
      expect(row['platform'], 'android');
      expect(row['device'], 'C51');
      expect(row['os_version'], '14');
      expect(row['runtime_build'], 'b1-5e03bdd');
      expect(row['output_text'], 'A to Q gsm8k-1');
      expect((row['n_samples']! as int) >= 2, isTrue);
      expect(row['energy_j'], isNotNull);
      expect(row['timestamp'], endsWith('+00:00'));
      expect((row['request_id']! as String).length, 8);

      final meta = world.metaOf('a');
      expect(meta['status'], RunStatus.done.wireValue);
      expect(meta['rows_written'], 3);
      expect((meta['job']! as Map)['requests'], 'smoke.jsonl');
      expect((meta['engine_info']! as Map)['llama_commit'], '5e03bdd');
      expect(meta['idle_baseline'], isNotNull);
      expect(meta['calibration'], isNotNull);
      expect(
        (meta['timings']! as Map).keys,
        containsAll(['load_ms', 'warmup_ms']),
      );
      expect(
        File(
          '${world.results}/20261020-090000-android-a-Q4_K_M.samples.jsonl',
        ).existsSync(),
        isTrue,
      );
    },
  );

  test('a second Start while running does nothing', () async {
    writeWorld(
      world.tmp,
      fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
      withModels: {'a'},
    );
    await world.boot();
    final first = world.notifier.start();
    final second = world.notifier.start();
    await Future.wait(<Future<void>>[first, second]);
    expect(world.engine.loads, hasLength(1));
    expect(world.rowsOf('a'), hasLength(3));
  });

  test('Stop cancels the item in flight; it is not logged', () async {
    writeWorld(
      world.tmp,
      fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
      withModels: {'a'},
    );
    await world.boot();
    world.engine.beforeReply = (i) async {
      // Chat 0 is the warm-up; hold the second real item.
      if (i == 2) world.engine.holdNextChat = true;
    };
    final run = world.notifier.start();
    await world.until(() => world.engine.isHolding, run);
    world.notifier.stop();
    await run;

    expect(world.engine.cancels, 1);
    expect(world.state.status, BenchStatus.cancelled);
    expect(world.state.statusOf('a__Q4_K_M'), JobStatus.pending);
    expect(world.rowsOf('a'), hasLength(1));
    expect(world.metaOf('a')['status'], RunStatus.cancelled.wireValue);
    expect(world.metrics.keepAwake.last, isFalse);
  });

  test('an item that ran into the background is discarded, then re-run '
      'after Start resumes', () async {
    writeWorld(
      world.tmp,
      fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
      withModels: {'a'},
    );
    await world.boot();
    world.engine.beforeReply = (i) async {
      if (i == 1) world.notifier.onLifecycle(AppLifecycleState.paused);
    };
    final run = world.notifier.start();
    await world.until(() => world.state.status == BenchStatus.paused, run);
    // The item in flight finished in the background: its reply measured a
    // backgrounded phone, so it is not logged, and nothing more is sent.
    expect(world.rowsOf('a'), isEmpty);
    expect(world.engine.chats, hasLength(2));
    await pumpEventQueue();
    expect(world.engine.chats, hasLength(2));

    await world.notifier.start();
    await run;
    expect(world.state.status, BenchStatus.finished);
    final rows = world.rowsOf('a');
    expect(rows.map((r) => r['item_id']), <String>[
      'gsm8k-1',
      'gsm8k-2',
      'mmlu-1',
    ]);
    // The re-run was in the foreground: no row is marked.
    expect(rows.every((r) => r['notes'] == ''), isTrue);
    // Warm-up, the discarded reply, then the three items.
    expect(world.engine.chats, hasLength(5));
    final segment = ((world.metaOf('a')['segments']! as List).single! as Map)
        .cast<String, Object?>();
    expect(segment['backgrounded_retries'], 1);
    expect(segment['backgrounded_rows'], 0);
  });

  test('the app returning to the foreground also resumes', () async {
    writeWorld(
      world.tmp,
      fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
      withModels: {'a'},
    );
    await world.boot();
    world.engine.beforeReply = (i) async {
      if (i == 2) world.notifier.onLifecycle(AppLifecycleState.paused);
    };
    final run = world.notifier.start();
    await world.until(() => world.state.status == BenchStatus.paused, run);
    world.notifier.onLifecycle(AppLifecycleState.resumed);
    await run;
    expect(world.rowsOf('a'), hasLength(3));
  });

  test('Start after a kill resumes the run file by item_id', () async {
    final job = fixtureJob('a');
    writeWorld(world.tmp, fixturePlan(<ModelPlanJob>[job]), withModels: {'a'});
    // A previous session wrote one row, then the app was killed.
    const runId = '20261019-120000-android-a-Q4_K_M';
    final dir = Directory(world.results)..createSync(recursive: true);
    File('${dir.path}/$runId.meta.json').writeAsStringSync(
      jsonEncode(metaFor(runId, job).toJson()),
    );
    File('${dir.path}/$runId.jsonl').writeAsStringSync(
      '${jsonEncode(rowFor(runId, fixtureRequest('gsm8k-1')).toJson())}\n',
    );

    await world.boot();
    expect(world.state.itemsDone, 1);
    await world.notifier.start();

    // Warm-up + the two missing items.
    expect(world.engine.chats, hasLength(3));
    final rows = world.rowsOf('a');
    expect(rows.map((r) => r['item_id']), <String>[
      'gsm8k-1',
      'gsm8k-2',
      'mmlu-1',
    ]);
    expect(rows.map((r) => r['run_id']).toSet(), <String>{runId});
    final meta = world.metaOf('a');
    expect(meta['resumes'], 1);
    expect(meta['status'], RunStatus.done.wireValue);
    expect(world.state.statusOf('a__Q4_K_M'), JobStatus.done);
  });

  test('a failed load fails that job and the run moves on', () async {
    writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'a', 'b'});
    await world.boot();
    world.engine.failLoadFor.add(world.modelPath('a'));
    await world.notifier.start();
    final s = world.state;
    expect(s.status, BenchStatus.finished);
    expect(s.statusOf('a__Q4_K_M'), JobStatus.failed);
    expect(s.jobFailures['a__Q4_K_M']?.reference, 'fyp_engine_load');
    expect(s.statusOf('b__Q4_K_M'), JobStatus.done);
    expect(world.rowsOf('b'), hasLength(3));
  });

  test('a checksum mismatch fails the job before loading it', () async {
    final jobs = <ModelPlanJob>[
      fixtureJob('a', sha256: 'expected'),
      fixtureJob('b', sha256: 'abc123'),
    ];
    writeWorld(world.tmp, fixturePlan(jobs), withModels: {'a', 'b'});
    await world.boot();
    await world.notifier.start();
    final s = world.state;
    expect(s.statusOf('a__Q4_K_M'), JobStatus.failed);
    expect(s.jobFailures['a__Q4_K_M']?.reference, 'a__Q4_K_M.sha256');
    expect(world.engine.loads.map((argv) => argv[2]), <String>[
      world.modelPath('b'),
    ]);
    expect(s.statusOf('b__Q4_K_M'), JobStatus.done);
    expect(world.rowsOf('b').first['quant_file_sha256'], 'abc123');
  });

  test('a job whose model file is missing is skipped', () async {
    writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'b'});
    await world.boot();
    await world.notifier.start();
    expect(world.state.statusOf('a__Q4_K_M'), JobStatus.skipped);
    expect(world.state.statusOf('b__Q4_K_M'), JobStatus.done);
  });

  test(
    'cooldown waits for min_cooldown_s and a nominal thermal state',
    () async {
      writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'a', 'b'});
      await world.boot();
      var hotSleeps = 0;
      world.engine.beforeReply = (i) async {
        // The phone is hot after the first job's last item.
        if (i == 3) world.metrics.thermal = 3;
      };
      world.onSleep = (_) {
        if (world.metrics.thermal != 0 && ++hotSleeps == 25) {
          world.metrics.thermal = 0;
        }
      };
      await world.notifier.start();

      final cooling = world.states
          .where((s) => s.status == BenchStatus.coolingDown)
          .map((s) => s.cooldownRemainingS)
          .toSet();
      // The 2 s countdown, then "waiting for a nominal state".
      expect(cooling, containsAll(<int?>[2, 1, 0]));
      // It kept polling while hot: 2 s minimum + three 10 s thermal waits.
      expect(hotSleeps, 25);
      expect(world.state.status, BenchStatus.finished);
      expect(world.state.statusOf('b__Q4_K_M'), JobStatus.done);
    },
  );

  group('regressions', () {
    test('the notifier follows the app lifecycle itself, with no screen '
        '(house-style-9)', () async {
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
        withModels: {'a'},
      );
      await world.boot();
      world.engine.beforeReply = (i) async {
        if (i == 2) await _platformLifecycle(AppLifecycleState.paused);
      };
      final run = world.notifier.start();
      await world.until(() => world.state.status == BenchStatus.paused, run);
      await _platformLifecycle(AppLifecycleState.resumed);
      await run;
      expect(world.state.status, BenchStatus.finished);
      expect(world.rowsOf('a'), hasLength(3));
    });

    test('Stop while an item window opens sends no request '
        '(dart-correctness-2)', () async {
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
        withModels: {'a'},
      );
      await world.boot();
      var stopped = false;
      world.metrics.onSnapshot = () {
        // The first item's opening sample: the warm-up is done, no chat is
        // in flight, so the engine's cancel has nothing to land on.
        if (!stopped &&
            world.engine.chats.length == 1 &&
            world.state.status == BenchStatus.running) {
          stopped = true;
          world.notifier.stop();
        }
      };
      await world.notifier.start();
      expect(stopped, isTrue);
      expect(world.engine.chats, hasLength(1));
      expect(world.rowsOf('a'), isEmpty);
      expect(world.state.status, BenchStatus.cancelled);
      expect(world.state.statusOf('a__Q4_K_M'), JobStatus.pending);
    });

    test('a background pause during the baseline holds the load '
        '(dart-correctness-3)', () async {
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
        withModels: {'a'},
      );
      await world.boot();
      var paused = false;
      world.onSleep = (_) {
        if (!paused && world.state.status == BenchStatus.baseline) {
          paused = true;
          world.notifier.onLifecycle(AppLifecycleState.paused);
        }
      };
      final run = world.notifier.start();
      await world.until(() => world.state.status == BenchStatus.paused, run);
      expect(world.engine.loads, isEmpty);
      world.notifier.onLifecycle(AppLifecycleState.resumed);
      await run;
      expect(world.engine.loads, hasLength(1));
      expect(world.rowsOf('a'), hasLength(3));
    });

    test('a warm-up that failed in the background is retried after resume '
        '(dart-correctness-3)', () async {
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
        withModels: {'a'},
      );
      await world.boot();
      world.engine.failChats.add(0);
      world.engine.beforeReply = (i) async {
        if (i == 0) world.notifier.onLifecycle(AppLifecycleState.paused);
      };
      final run = world.notifier.start();
      await world.until(() => world.state.status == BenchStatus.paused, run);
      world.notifier.onLifecycle(AppLifecycleState.resumed);
      await run;
      expect(world.state.statusOf('a__Q4_K_M'), JobStatus.done);
      // The failed warm-up, its retry, then three items.
      expect(world.engine.chats, hasLength(5));
      expect(world.rowsOf('a'), hasLength(3));
    });

    test('an unknown charge state refuses Start outside test mode '
        '(measurement-charging-guard)', () async {
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
        withModels: {'a'},
      );
      await world.boot();
      world.metrics.charging = null;
      await world.notifier.start();
      expect(world.state.status, BenchStatus.idle);
      expect(
        world.state.failure?.reference,
        NotifierBench.chargeUnknownReference,
      );
      expect(world.engine.loads, isEmpty);
    });

    test('a charger plugged in mid-run marks the row and stops the run '
        'before the next job (measurement-charging-guard)', () async {
      writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'a', 'b'});
      await world.boot();
      world.engine.beforeReply = (i) async {
        // During job a's last item.
        if (i == 3) world.metrics.charging = true;
      };
      await world.notifier.start();
      final rows = world.rowsOf('a');
      expect(rows.map((r) => r['notes']), <String>['', '', 'charging']);
      expect(_segment(world.metaOf('a'))['charging_rows'], 1);
      expect(world.state.status, BenchStatus.cancelled);
      expect(world.state.failure?.reference, NotifierBench.chargingReference);
      expect(world.state.statusOf('b__Q4_K_M'), JobStatus.pending);
      expect(world.engine.loads, hasLength(1));
    });

    test('the first job cools down too, waits for the battery temperature, '
        'and the outcome is in the meta (measurement-cooldown)', () async {
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[fixtureJob('a')]),
        withModels: {'a'},
      );
      await world.boot();
      // 31.2 °C at Start, then 40 °C: thermal status stays nominal, as it
      // does on the C51.
      world.metrics.onSnapshot = () {
        if (world.metrics.snapshots == 1) world.metrics.tempDc = 400;
      };
      var hotSleeps = 0;
      world.onSleep = (_) {
        if (world.state.status == BenchStatus.coolingDown &&
            world.metrics.tempDc == 400 &&
            ++hotSleeps == 15) {
          world.metrics.tempDc = 330;
        }
      };
      await world.notifier.start();
      final phases = world.states.map((x) => x.status).toList();
      expect(
        phases.indexOf(BenchStatus.coolingDown),
        lessThan(phases.indexOf(BenchStatus.baseline)),
      );
      final cooldown =
          (_segment(world.metaOf('a'))['cooldown']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(cooldown['reference_temp_c'], 31.2);
      expect(cooldown['temp_start_c'], 40.0);
      expect(cooldown['temp_end_c'], 33.0);
      // 2 s minimum, then two 10 s waits until 33.0 ≤ 31.2 + 2.
      expect(cooldown['waited_s'], 22);
      expect(cooldown['timed_out'], isFalse);
    });

    test('checksums run once at Start, before any cooldown, and are cached '
        'across a resume (measurement-sha-after-cooldown)', () async {
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[fixtureJob('a', sha256: 'abc123')]),
        withModels: {'a'},
      );
      await world.boot();
      final coolingBeforeSha = <bool>[];
      world.engine.onSha = () => coolingBeforeSha.add(
        world.states.any((x) => x.status == BenchStatus.coolingDown),
      );
      world.engine.beforeReply = (i) async {
        if (i == 2) world.engine.holdNextChat = true;
      };
      final run = world.notifier.start();
      await world.until(() => world.engine.isHolding, run);
      world.notifier.stop();
      await run;
      world.engine.beforeReply = null;
      await world.notifier.start();
      expect(world.state.statusOf('a__Q4_K_M'), JobStatus.done);
      expect(world.engine.shaCalls, 1);
      expect(coolingBeforeSha, <bool>[false]);
      final timings =
          (_segment(world.metaOf('a'), 0)['timings']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(timings.keys, contains('sha256_ms'));
    });

    test('a resume clears an earlier failure and keeps every session '
        '(dart-correctness-5, measurement-resume-meta-overwrite)', () async {
      final job = fixtureJob('a');
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[job]),
        withModels: {'a'},
      );
      const runId = '20261019-120000-android-a-Q4_K_M';
      final dir = Directory(world.results)..createSync(recursive: true);
      final previous = metaFor(runId, job).copyWith(
        status: RunStatus.failed,
        failure: 'ModelFailure(engine, fyp_engine_chat.500)',
        finishedAt: '2026-10-19T12:05:00+00:00',
        segments: const <Map<String, Object?>>[
          <String, Object?>{
            'started_at': '2026-10-19T12:00:00+00:00',
            'idle_baseline': <String, Object?>{'n_samples': 60},
          },
        ],
      );
      File(
        '${dir.path}/$runId.meta.json',
      ).writeAsStringSync(jsonEncode(previous.toJson()));
      File('${dir.path}/$runId.jsonl').writeAsStringSync(
        '${jsonEncode(rowFor(runId, fixtureRequest('gsm8k-1')).toJson())}\n',
      );
      await world.boot();
      await world.notifier.start();
      final meta = world.metaOf('a');
      expect(meta['status'], RunStatus.done.wireValue);
      expect(meta['failure'], isNull);
      expect(meta['resumes'], 1);
      expect(meta['memory_metric'], 'vm_rss_sampled');
      expect(meta['segments'], hasLength(2));
      expect(_segment(meta, 0)['started_at'], '2026-10-19T12:00:00+00:00');
      expect(
        (_segment(meta, 0)['idle_baseline']! as Map)['n_samples'],
        60,
      );
      expect(_segment(meta, 1)['first_item_id'], 'gsm8k-2');
      expect(_segment(meta, 1)['rows_appended'], 2);
    });

    test('a resume with different engine args is refused '
        '(measurement-resume-meta-overwrite)', () async {
      final job = fixtureJob('a');
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[job]),
        withModels: {'a'},
      );
      const runId = '20261019-120000-android-a-Q4_K_M';
      final dir = Directory(world.results)..createSync(recursive: true);
      File('${dir.path}/$runId.meta.json').writeAsStringSync(
        jsonEncode(
          metaFor(
            runId,
            job,
            engineArgs: const <String>['-m', '/m/a.gguf', '-c', '2048'],
          ).toJson(),
        ),
      );
      File('${dir.path}/$runId.jsonl').writeAsStringSync(
        '${jsonEncode(rowFor(runId, fixtureRequest('gsm8k-1')).toJson())}\n',
      );
      await world.boot();
      await world.notifier.start();
      expect(world.state.statusOf('a__Q4_K_M'), JobStatus.failed);
      expect(
        world.state.jobFailures['a__Q4_K_M']?.reference,
        'a__Q4_K_M.resume',
      );
      expect(world.engine.loads, isEmpty);
      expect(world.rowsOf('a'), hasLength(1));
    });

    test('a job stopped before its sidecar leaves no samples in another '
        "job's file (dart-correctness-6)", () async {
      writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'a', 'b'});
      await world.boot();
      world.onSleep = (_) {
        if (world.state.status == BenchStatus.baseline &&
            world.state.jobIndex == 2) {
          world.notifier.stop();
        }
      };
      await world.notifier.start();
      expect(world.state.status, BenchStatus.cancelled);
      final tags = world.sampleTagsOf('a');
      final lastItem = tags.lastIndexWhere(
        (t) => t is String && t != 'baseline' && t != 'warmup',
      );
      expect(lastItem, greaterThan(0));
      // Nothing of job b's baseline after job a's items.
      expect(tags.sublist(lastItem), isNot(contains('baseline')));
      expect(world.hasFile('-b-Q4_K_M.samples.jsonl'), isFalse);
    });

    test('rows for items the requests file no longer has do not complete '
        'the job (dart-correctness-7)', () async {
      final job = fixtureJob('a');
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[job]),
        withModels: {'a'},
      );
      const runId = '20261019-120000-android-a-Q4_K_M';
      final dir = Directory(world.results)..createSync(recursive: true);
      File(
        '${dir.path}/$runId.meta.json',
      ).writeAsStringSync(jsonEncode(metaFor(runId, job).toJson()));
      File('${dir.path}/$runId.jsonl').writeAsStringSync(
        <String>[
          for (final id in <String>['old-1', 'old-2'])
            jsonEncode(rowFor(runId, fixtureRequest(id)).toJson()),
        ].map((l) => '$l\n').join(),
      );
      await world.boot();
      expect(world.state.itemsDone, 0);
      world.engine.beforeReply = (i) async {
        if (i == 2) world.engine.holdNextChat = true;
      };
      final run = world.notifier.start();
      await world.until(() => world.engine.isHolding, run);
      world.notifier.stop();
      await run;
      // 2 stale rows + 1 new one is 3 rows, but 2 of 3 requests are left.
      expect(world.state.statusOf('a__Q4_K_M'), JobStatus.pending);
      expect(world.metaOf('a')['status'], RunStatus.cancelled.wireValue);
      expect(world.metaOf('a')['rows_written'], 3);
    });

    test('the app going away during a cooldown ends the run without an '
        'error (dart-correctness-10)', () async {
      writeWorld(world.tmp, fixturePlan(twoJobs), withModels: {'a', 'b'});
      await world.boot();
      world.onSleep = (_) {
        if (world.engine.chats.length == 4 &&
            world.state.status == BenchStatus.coolingDown) {
          world.disposeContainer();
        }
      };
      final run = world.notifier.start();
      await expectLater(run, completes);
      expect(world.engine.loads, hasLength(1));
      expect(world.metrics.keepAwake.last, isFalse);
    });

    test('a torn last row from a killed session is dropped and the run '
        'resumes (dart-correctness-4)', () async {
      final job = fixtureJob('a');
      writeWorld(
        world.tmp,
        fixturePlan(<ModelPlanJob>[job]),
        withModels: {'a'},
      );
      const runId = '20261019-120000-android-a-Q4_K_M';
      final dir = Directory(world.results)..createSync(recursive: true);
      File(
        '${dir.path}/$runId.meta.json',
      ).writeAsStringSync(jsonEncode(metaFor(runId, job).toJson()));
      final good = jsonEncode(
        rowFor(runId, fixtureRequest('gsm8k-1')).toJson(),
      );
      File(
        '${dir.path}/$runId.jsonl',
      ).writeAsStringSync('$good\n${good.substring(0, 40)}');
      await world.boot();
      expect(world.state.plan.valueOrNull, isNotNull);
      expect(world.state.itemsDone, 1);
      await world.notifier.start();
      // Every line parses: the torn tail did not swallow the next row.
      expect(world.rowsOf('a').map((r) => r['item_id']), <String>[
        'gsm8k-1',
        'gsm8k-2',
        'mmlu-1',
      ]);
    });
  });

  test('ETA is the per-benchmark mean × what is left', () {
    expect(estimateRemainingS(<String, List<double>>{}, <String>['a']), isNull);
    expect(
      estimateRemainingS(
        <String, List<double>>{
          'gsm8k': <double>[2, 4],
          'mmlu': <double>[1],
        },
        <String>['gsm8k', 'mmlu', 'arc'],
      ),
      // 3 (gsm8k mean) + 1 (mmlu) + 7/3 (overall mean for arc).
      closeTo(3 + 1 + 7 / 3, 1e-9),
    );
  });
}
