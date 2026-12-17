/// Runs the plan: the Plan and Run cards' notifier (docs/DESIGN.md §8, D8,
/// D9, D16, §6.2).
///
/// **Start** checks the charging guard (refused while charging, or while the
/// charge state cannot be read, unless test mode is on, which marks every
/// row `charging_override`), turns keep-awake on, verifies every pending
/// job's model SHA-256 once (a mismatch fails that job; a digest is cached
/// by path, size and modification time, so a resume does not hash again),
/// starts the 500 ms sampler and then, for each job that is not done:
///
/// 1. cools down, before **every** job including the first and a resumed
///    one, for `min_cooldown_s` and until the thermal state is nominal and
///    the battery is within [NotifierBench.cooldownToleranceC] of its
///    temperature at Start (or [NotifierBench.maxThermalWaitS] passes); the
///    outcome is written to the session's `segments` entry in the meta. A
///    charger found connected here stops the run, unless test mode is on;
/// 2. measures the idle baseline for `idle_baseline_s`, which also
///    calibrates the current reading;
/// 3. loads the model with the plan's engine arguments for this platform;
/// 4. sends one warm-up request, which is not logged;
/// 5. replays every request without a row yet (resume by `item_id`),
///    appending and flushing one row per item, and pausing while the app is
///    in the background. An item that ran partly in the background is
///    discarded and re-run once after the app returns (a second time it is
///    logged with `backgrounded` in its notes); a row whose window saw a
///    charger is logged with `charging` in its notes;
/// 6. frees the model (D9: in-process switching is safe) and finalises the
///    `.meta.json`.
///
/// The background pause also holds the baseline, the load and the warm-up;
/// a warm-up that failed while the app was away is retried once after it
/// returns. The app lifecycle is followed here, with an
/// [AppLifecycleListener] the notifier owns, not by the screen.
///
/// A resume continues the job's latest run file only when its engine
/// arguments and model checksum are unchanged; otherwise the job fails and
/// says why, so one file never mixes configurations.
///
/// A job that fails (load, checksum, a request) is marked failed and the
/// run moves on; only a failure that makes results impossible to write
/// (device channel, engine library, results file) fails the run. **Stop**
/// cancels the in-flight request through `fyp_engine_cancel`; the cancelled
/// item is not logged, no request is sent after Stop, and the next Start
/// resumes from it.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    hide AsyncData, AsyncError, AsyncLoading, AsyncValue;
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';
import 'package:fyp_bench/core/ffi/service_engine.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/core/services/service_metrics_sampler.dart';
import 'package:fyp_bench/features/bench/models/model_bench_request.dart';
import 'package:fyp_bench/features/bench/models/model_device_info.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';
import 'package:fyp_bench/features/bench/models/model_plan.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/models/model_result_row.dart';
import 'package:fyp_bench/features/bench/models/model_run_meta.dart';
import 'package:fyp_bench/features/bench/repo/repo_bench.dart';
import 'package:fyp_bench/features/bench/state/notifier_device.dart';
import 'package:fyp_bench/features/bench/state/state_bench.dart';

/// Waits for a duration. Overridden in tests so a 30 s baseline and a 120 s
/// cooldown take no time.
typedef BenchSleep = Future<void> Function(Duration duration);

/// The run's sleep.
final Provider<BenchSleep> providerBenchSleep = Provider<BenchSleep>(
  (ref) => Future<void>.delayed,
);

/// The Plan and Run cards' state.
final NotifierProvider<NotifierBench, StateBench> providerBench =
    NotifierProvider<NotifierBench, StateBench>(NotifierBench.new);

typedef _JobOutcome = ({JobStatus status, ModelFailure? failure, bool abort});

typedef _RunContext = ({
  ModelPlanFiles files,
  ModelDeviceInfo device,
  List<String> engineArgs,
  Map<String, Object?> engineInfo,
  Map<String, List<ModelBenchRequest>> requests,
  Map<String, int> checksumMs,
  bool chargingOverride,
});

typedef _Cooldown = ({
  Map<String, Object?> outcome,
  ModelMetricsSnapshot? last,
});

typedef _Checksum = ({int bytes, DateTime modified, String digest});

/// Loads the plan and runs it.
class NotifierBench extends Notifier<StateBench> {
  /// Seconds between thermal checks once `min_cooldown_s` has passed.
  static const int thermalPollS = 10;

  /// The longest the cooldown waits for a cool phone beyond
  /// `min_cooldown_s`; after that the next job starts anyway, and the
  /// segment records `timed_out`.
  static const int maxThermalWaitS = 1800;

  /// How far above its temperature at Start the battery may be when a job
  /// starts, °C. Android's thermal status stays nominal well past the
  /// temperatures that change throughput on the C51, so the cooldown also
  /// waits on the battery temperature.
  static const double cooldownToleranceC = 2;

  /// The failure reference when Start is refused, or the run stopped,
  /// because the phone is charging and test mode is off; the Run card words
  /// it specially.
  static const String chargingReference = 'NotifierBench.start.charging';

  /// The failure reference when Start is refused because the charge state
  /// cannot be read and test mode is off.
  static const String chargeUnknownReference =
      'NotifierBench.start.chargeUnknown';

  // house:allow raw-duration — the countdown's step: one second.
  static const Duration _second = Duration(seconds: 1);

  int _generation = 0;
  bool _active = false;
  bool _stopRequested = false;
  bool _pauseRequested = false;
  bool _inEngineCall = false;
  bool _backgroundedDuringCall = false;
  Completer<void>? _resume;
  String? _tag;
  String? _samplesRunId;
  final List<Map<String, Object?>> _pendingSamples = <Map<String, Object?>>[];
  final Map<String, List<double>> _walls = <String, List<double>>{};
  final Map<String, _Checksum> _checksums = <String, _Checksum>{};
  final Random _random = Random.secure();

  @override
  StateBench build() {
    // The lifecycle belongs to the run, so the state layer follows it: the
    // screen stays declarative.
    final lifecycle = AppLifecycleListener(onStateChange: onLifecycle);
    ref.onDispose(() {
      lifecycle.dispose();
      _stopRequested = true;
      _completeResume();
    });
    final scope = ref;
    final generation = ++_generation;
    unawaited(Future<void>.microtask(() => _loadPlan(scope, generation)));
    return StateBench(plan: AsyncLoading(since: ref.read(providerClock)()));
  }

  void _update(StateBench Function(StateBench s) change) {
    if (ref.mounted) state = change(state);
  }

  // ---- Plan ----

  /// Reads `plan.json` again, keeping the plan on screen. Ignored while a
  /// run is active.
  Future<void> reloadPlan() async {
    if (_active || !ref.mounted) return;
    state = state.copyWith(
      plan: AsyncLoading(
        previous: state.plan.valueOrNull,
        since: ref.read(providerClock)(),
      ),
    );
    await _loadPlan(ref, ++_generation);
  }

  Future<void> _loadPlan(
    Ref scope,
    int generation, {
    bool keepRunStatuses = false,
  }) async {
    if (!scope.mounted) return;
    final result = await scope.read(providerRepoBench).loadPlan();
    if (!scope.mounted || generation != _generation) return;
    final now = scope.read(providerClock)();
    switch (result) {
      case Success<ModelPlanFiles?>(value: null):
        state = state.copyWith(
          plan: AsyncEmpty(EmptyReason.firstRun, asOf: now),
          jobStatuses: const <String, JobStatus>{},
          jobTotal: 0,
          itemsDone: 0,
          itemsTotal: 0,
        );
      case Success<ModelPlanFiles?>(value: final ModelPlanFiles files):
        final statuses = <String, JobStatus>{
          for (final job in files.jobs)
            job.jobId: job.isComplete
                ? JobStatus.done
                : keepRunStatuses &&
                      (state.statusOf(job.jobId) == JobStatus.failed ||
                          state.statusOf(job.jobId) == JobStatus.skipped)
                ? state.statusOf(job.jobId)
                : JobStatus.pending,
        };
        state = state.copyWith(
          plan: AsyncReady(files, asOf: now),
          jobStatuses: statuses,
          jobFailures: keepRunStatuses
              ? state.jobFailures
              : const <String, ModelFailure>{},
          jobTotal: files.jobs.length,
          itemsTotal: files.totalRequests,
          itemsDone: _rowsDone(files),
        );
      case Failure<ModelPlanFiles?>(:final failure):
        state = state.copyWith(
          plan: AsyncFailed(failure, previous: state.plan.valueOrNull),
        );
    }
  }

  static int _rowsDone(ModelPlanFiles files) => files.jobs.fold(
    0,
    (sum, job) => sum + min(job.rowsDone, job.requestCount),
  );

  // ---- Controls ----

  /// Turns test mode (start while charging) on or off. Not while running.
  void setTestMode({required bool enabled}) {
    if (_active) return;
    state = state.copyWith(testMode: enabled).withoutFailure();
  }

  /// Starts the run, or resumes a paused one. A second call while a run is
  /// active does nothing.
  Future<void> start() async {
    if (state.status == BenchStatus.paused) {
      _pauseRequested = false;
      _completeResume();
      return;
    }
    if (_active) return;
    final files = state.plan.valueOrNull;
    if (files == null) return;
    _active = true;
    _stopRequested = false;
    _pauseRequested = false;
    try {
      await _run(files);
    } finally {
      _active = false;
    }
  }

  /// Stops the run. The in-flight request is cancelled and not logged, and
  /// no request is sent after this; a reply that arrived complete before the
  /// cancel took effect is a whole measurement and is kept.
  void stop() {
    if (!_active) return;
    _stopRequested = true;
    ref.read(providerServiceEngine).cancel();
    _completeResume();
  }

  /// Follows the app lifecycle: pause in the background (iOS cannot use
  /// Metal there), resume in the foreground. Called by the notifier's own
  /// [AppLifecycleListener].
  void onLifecycle(AppLifecycleState lifecycle) {
    if (!_active) return;
    switch (lifecycle) {
      case AppLifecycleState.paused:
        _pauseRequested = true;
        if (_inEngineCall) _backgroundedDuringCall = true;
      case AppLifecycleState.resumed:
        _pauseRequested = false;
        _completeResume();
      case AppLifecycleState.detached ||
          AppLifecycleState.inactive ||
          AppLifecycleState.hidden:
        break;
    }
  }

  void _completeResume() {
    final resume = _resume;
    if (resume != null && !resume.isCompleted) resume.complete();
  }

  Future<void> _pauseGate() async {
    if (!_pauseRequested || _stopRequested) return;
    _update((s) => s.copyWith(status: BenchStatus.paused));
    final resume = _resume = Completer<void>();
    await resume.future;
    _resume = null;
  }

  bool get _stopping => _stopRequested || !ref.mounted;

  // ---- Run ----

  void _failRun(ModelFailure failure) => _update(
    (s) => s.copyWith(
      status: BenchStatus.failed,
      failure: failure,
      finishedAt: ref.read(providerClock)(),
    ),
  );

  void _markJob(String jobId, JobStatus status, [ModelFailure? failure]) =>
      _update(
        (s) => s.copyWith(
          jobStatuses: <String, JobStatus>{...s.jobStatuses, jobId: status},
          jobFailures: failure == null
              ? s.jobFailures
              : <String, ModelFailure>{...s.jobFailures, jobId: failure},
        ),
      );

  Future<void> _run(ModelPlanFiles files) async {
    final metrics = ref.read(providerServiceDeviceMetrics);
    final engine = ref.read(providerServiceEngine);
    final clock = ref.read(providerClock);
    final repo = ref.read(providerRepoBench);
    final sampler = ref.read(providerServiceMetricsSampler);
    final deviceNotifier = ref.read(providerDevice.notifier);
    state = state.withoutFailure();

    // D16: refused while charging, and while the charge state cannot be
    // read (an unknown is not "unplugged"), unless test mode is on.
    final atStart = (await metrics.snapshot()).valueOrNull;
    if (!ref.mounted) return;
    final charging = atStart?.isCharging;
    if (charging != false && !state.testMode) {
      state = state.copyWith(
        status: BenchStatus.idle,
        failure: ModelFailure(
          kind: FailureKind.device,
          reference: charging == null
              ? chargeUnknownReference
              : chargingReference,
        ),
      );
      return;
    }

    final ModelDeviceInfo device;
    switch (await metrics.deviceInfo()) {
      case Success(:final value):
        device = value;
      case Failure(:final failure):
        return _failRun(failure);
    }
    final engineArgs = files.plan.engineArgsFor(device.platform);
    if (engineArgs == null) {
      return _failRun(
        ModelFailure(
          kind: FailureKind.format,
          reference: 'ModelPlan.platform_engine_args.${device.platform}',
        ),
      );
    }
    final Map<String, Object?> engineInfo;
    switch (await engine.info()) {
      case Success(:final value):
        engineInfo = value;
      case Failure(:final failure):
        return _failRun(failure);
    }
    if (!ref.mounted) return;

    final requests = <String, List<ModelBenchRequest>>{};
    final requestFailures = <String, ModelFailure>{};
    for (final job in files.plan.jobs) {
      switch (await repo.loadRequests(job)) {
        case Success(:final value):
          requests[job.jobId] = value;
        case Failure(:final failure):
          requestFailures[job.jobId] = failure;
      }
    }
    if (!ref.mounted) return;

    _walls.clear();
    _pendingSamples.clear();
    _samplesRunId = null;
    state = state
        .copyWith(
          status: BenchStatus.loadingModel,
          startedAt: clock(),
          jobIndex: 0,
          itemIndex: 0,
          jobTotal: files.jobs.length,
          itemsTotal: files.totalRequests,
          itemsDone: _rowsDone(files),
          jobStatuses: <String, JobStatus>{
            for (final job in files.jobs)
              job.jobId: job.isComplete ? JobStatus.done : JobStatus.pending,
          },
          jobFailures: const <String, ModelFailure>{},
        )
        .withoutFinishedAt()
        .withoutEta()
        .withoutCooldown();
    for (final entry in requestFailures.entries) {
      _markJob(entry.key, JobStatus.failed, entry.value);
    }

    await metrics.setKeepAwake(enabled: true);
    deviceNotifier.pausePolling();
    ModelFailure? abort;
    ModelFailure? refused;
    try {
      // Every checksum first, once, before any cooldown or baseline:
      // hashing a GGUF keeps a core and the storage busy for seconds, which
      // must not land between a cooldown and the baseline it protects.
      final checksumMs = await _verifyChecksums(files, engine, repo);
      final context = (
        files: files,
        device: device,
        engineArgs: engineArgs,
        engineInfo: engineInfo,
        requests: requests,
        checksumMs: checksumMs,
        chargingOverride: charging != false,
      );
      sampler.start(sink: _onSample);
      for (var i = 0; i < files.plan.jobs.length; i++) {
        if (_stopping) break;
        final job = files.plan.jobs[i];
        final jobFiles = files.jobs[i];
        if (jobFiles.isComplete ||
            state.statusOf(job.jobId) == JobStatus.failed) {
          continue;
        }
        if (!jobFiles.hasModel) {
          _markJob(
            job.jobId,
            JobStatus.skipped,
            ModelFailure(
              kind: FailureKind.io,
              reference: RepoBench.modelPath(job),
              message: 'model file not found',
            ),
          );
          continue;
        }
        final cooldown = await _coolDown(files.plan, atStart?.batteryTempC);
        if (_stopping) break;
        // D16 holds for the whole run, not only at Start.
        if ((cooldown.last?.isCharging ?? false) && !state.testMode) {
          refused = const ModelFailure(
            kind: FailureKind.device,
            reference: chargingReference,
          );
          break;
        }
        final outcome = await _runJob(i, job, jobFiles, context, cooldown);
        _markJob(job.jobId, outcome.status, outcome.failure);
        if (outcome.abort) {
          abort = outcome.failure;
          break;
        }
      }
    } finally {
      sampler.stop();
      await _settleSamples();
      await engine.free();
      await metrics.setKeepAwake(enabled: false);
      if (ref.mounted) deviceNotifier.resumePolling();
    }
    if (!ref.mounted) return;
    if (abort != null) {
      _failRun(abort);
    } else {
      state = state
          .copyWith(
            status: _stopRequested || refused != null
                ? BenchStatus.cancelled
                : BenchStatus.finished,
            finishedAt: clock(),
            failure: refused,
          )
          .withoutCooldown();
    }
    await _loadPlan(ref, ++_generation, keepRunStatuses: true);
  }

  /// Verifies the SHA-256 of every pending job that carries one; a mismatch
  /// or an unreadable file fails that job. Returns the hashing time per job.
  Future<Map<String, int>> _verifyChecksums(
    ModelPlanFiles files,
    ServiceEngine engine,
    RepoBench repo,
  ) async {
    final elapsed = <String, int>{};
    for (var i = 0; i < files.plan.jobs.length; i++) {
      if (_stopping) break;
      final job = files.plan.jobs[i];
      final jobFiles = files.jobs[i];
      final expected = job.sha256;
      if (expected == null ||
          jobFiles.isComplete ||
          !jobFiles.hasModel ||
          state.statusOf(job.jobId) == JobStatus.failed) {
        continue;
      }
      _update((s) => s.copyWith(jobIndex: i + 1));
      final watch = Stopwatch()..start();
      final digest = await _checksum(engine, repo, job, jobFiles);
      elapsed[job.jobId] = watch.elapsedMilliseconds;
      final failure = switch (digest) {
        Failure(:final failure) => failure,
        Success(:final value) when value.toLowerCase() != expected =>
          ModelFailure(
            kind: FailureKind.format,
            reference: '${job.jobId}.sha256',
            message: 'expected $expected, file is $value',
          ),
        Success() => null,
      };
      if (failure != null) _markJob(job.jobId, JobStatus.failed, failure);
    }
    return elapsed;
  }

  /// The model's digest, from the cache when its path, size and
  /// modification time are unchanged.
  Future<ResultOf<String>> _checksum(
    ServiceEngine engine,
    RepoBench repo,
    ModelPlanJob job,
    ModelJobFiles files,
  ) async {
    final modified = (await repo.modelModified(job)).valueOrNull;
    final bytes = files.modelBytes;
    final cached = _checksums[files.modelPath];
    if (cached != null &&
        cached.bytes == bytes &&
        cached.modified == modified) {
      return Success(cached.digest);
    }
    final digest = await engine.sha256File(files.modelPath);
    if (digest case Success(
      :final value,
    ) when modified != null && bytes != null) {
      _checksums[files.modelPath] = (
        bytes: bytes,
        modified: modified,
        digest: value,
      );
    }
    return digest;
  }

  void _onSample(ModelMetricsSnapshot sample) {
    _pendingSamples.add(<String, Object?>{...sample.toJson(), 'tag': _tag});
    if (ref.mounted) ref.read(providerDevice.notifier).observe(sample);
  }

  Future<void> _flushSamples() async {
    final runId = _samplesRunId;
    if (runId == null || _pendingSamples.isEmpty || !ref.mounted) return;
    final batch = List<Map<String, Object?>>.of(_pendingSamples);
    _pendingSamples.clear();
    // Samples are supporting evidence; a failed write must not stop rows.
    await ref.read(providerRepoBench).appendSamples(runId, batch);
  }

  /// Writes the pending samples to the current run's file, or drops them
  /// when the job has no file (it stopped or failed before its sidecar):
  /// they must never land in another job's file.
  Future<void> _settleSamples() async {
    if (_samplesRunId == null) {
      _pendingSamples.clear();
    } else {
      await _flushSamples();
    }
  }

  /// Sleeps [seconds] one second at a time; returns the seconds slept.
  Future<int> _wait(int seconds, {void Function(int left)? onTick}) async {
    if (_stopping) return 0;
    final sleep = ref.read(providerBenchSleep);
    var slept = 0;
    for (var left = seconds; left > 0; left--) {
      if (_stopping) break;
      onTick?.call(left);
      await sleep(_second);
      slept++;
    }
    return slept;
  }

  static bool _isCool(ModelMetricsSnapshot? s, double? referenceTempC) {
    final level = s?.thermalLevel;
    final temp = s?.batteryTempC;
    final levelOk = level == null || level == ThermalLevel.nominal;
    final tempOk =
        temp == null ||
        referenceTempC == null ||
        temp <= referenceTempC + cooldownToleranceC;
    return levelOk && tempOk;
  }

  Future<_Cooldown> _coolDown(ModelPlan plan, double? referenceTempC) async {
    // Read before the first await: the notifier may be disposed meanwhile.
    final metrics = ref.read(providerServiceDeviceMetrics);
    _update((s) => s.copyWith(status: BenchStatus.coolingDown));
    final first = (await metrics.snapshot()).valueOrNull;
    var waited = await _wait(
      plan.minCooldownS,
      onTick: (left) => _update((s) => s.copyWith(cooldownRemainingS: left)),
    );
    ModelMetricsSnapshot? last;
    var timedOut = false;
    var extra = 0;
    while (!_stopping) {
      last = (await metrics.snapshot()).valueOrNull;
      if (_isCool(last, referenceTempC)) break;
      if (extra >= maxThermalWaitS) {
        timedOut = true;
        break;
      }
      _update((s) => s.copyWith(cooldownRemainingS: 0));
      final slept = await _wait(thermalPollS);
      extra += thermalPollS;
      waited += slept;
    }
    _update((s) => s.withoutCooldown());
    return (
      outcome: <String, Object?>{
        'waited_s': waited,
        'timed_out': timedOut,
        'reference_temp_c': referenceTempC,
        'temp_start_c': first?.batteryTempC,
        'temp_end_c': last?.batteryTempC,
        'thermal_start': first?.thermalRaw,
        'thermal_end': last?.thermalRaw,
        'headroom_start': first?.thermalHeadroom,
        'headroom_end': last?.thermalHeadroom,
      },
      last: last,
    );
  }

  static String _iso(DateTime time) {
    final text = time.toUtc().toIso8601String();
    return text.endsWith('Z')
        ? '${text.substring(0, text.length - 1)}+00:00'
        : text;
  }

  String _requestId() => <String>[
    for (var i = 0; i < 4; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  Iterable<String> _remainingBenchmarks(
    _RunContext context,
    int jobIndex,
    List<ModelBenchRequest> currentRemaining,
  ) sync* {
    for (final request in currentRemaining) {
      yield request.benchmark;
    }
    final jobs = context.files.plan.jobs;
    for (var i = jobIndex + 1; i < jobs.length; i++) {
      final job = jobs[i];
      final files = context.files.jobs[i];
      final status = state.statusOf(job.jobId);
      if (status == JobStatus.done ||
          status == JobStatus.failed ||
          !files.hasModel) {
        continue;
      }
      for (final request
          in context.requests[job.jobId] ?? const <ModelBenchRequest>[]) {
        if (!files.itemIdsDone.contains(request.itemId)) {
          yield request.benchmark;
        }
      }
    }
  }

  /// [args] without the `-m <path>` pair: the model's absolute path changes
  /// with the app container, the configuration does not.
  static List<String> _withoutModelPath(List<String> args) => <String>[
    for (var i = 0; i < args.length; i++)
      if (args[i] == '-m' || args[i] == '--model')
        ...() {
          i++;
          return const <String>[];
        }()
      else
        args[i],
  ];

  /// Why [previous] cannot be continued with [job] and [engineArgs], or
  /// null when it can.
  static String? _resumeMismatch(
    ModelRunMeta previous,
    ModelPlanJob job,
    List<String> engineArgs,
  ) {
    final before = _withoutModelPath(previous.engineArgs);
    if (!listEquals(before, engineArgs)) {
      return 'engine args were "${before.join(' ')}", '
          'are "${engineArgs.join(' ')}"';
    }
    if (previous.job.sha256 != job.sha256) {
      return 'model sha256 was ${previous.job.sha256}, is ${job.sha256}';
    }
    return null;
  }

  Future<_JobOutcome> _runJob(
    int index,
    ModelPlanJob job,
    ModelJobFiles jobFiles,
    _RunContext context,
    _Cooldown cooldown,
  ) async {
    _samplesRunId = null;
    try {
      return await _replay(index, job, jobFiles, context, cooldown);
    } finally {
      await _settleSamples();
      _samplesRunId = null;
    }
  }

  /// The un-logged warm-up: null when it succeeded, else why not. Waits out
  /// a background pause first, and retries once a warm-up that failed while
  /// the app was away.
  Future<ModelFailure?> _warmUp(
    ServiceEngine engine,
    ModelBenchRequest first,
    Map<String, Object?> timings,
  ) async {
    var retried = false;
    while (true) {
      await _pauseGate();
      if (_stopping) {
        return const ModelFailure(
          kind: FailureKind.cancelled,
          reference: 'NotifierBench.warmUp',
        );
      }
      _update((s) => s.copyWith(status: BenchStatus.warmUp));
      _tag = 'warmup';
      _inEngineCall = true;
      _backgroundedDuringCall = false;
      final watch = Stopwatch()..start();
      final warm = await engine.chat(first.body);
      timings['warmup_ms'] = watch.elapsedMilliseconds;
      _inEngineCall = false;
      _tag = null;
      final failure = switch (warm) {
        Success() => null,
        Failure(:final failure) => failure,
      };
      if (failure == null || failure.kind == FailureKind.cancelled) {
        return failure;
      }
      if (!_backgroundedDuringCall || retried) return failure;
      retried = true;
    }
  }

  Future<_JobOutcome> _replay(
    int index,
    ModelPlanJob job,
    ModelJobFiles jobFiles,
    _RunContext context,
    _Cooldown cooldown,
  ) async {
    // Read every provider before the first await.
    final repo = ref.read(providerRepoBench);
    final engine = ref.read(providerServiceEngine);
    final sampler = ref.read(providerServiceMetricsSampler);
    final clock = ref.read(providerClock);
    final sleep = ref.read(providerBenchSleep);
    final plan = context.files.plan;
    final requests = context.requests[job.jobId] ?? const <ModelBenchRequest>[];
    final todo = <ModelBenchRequest>[
      for (final r in requests)
        if (!jobFiles.itemIdsDone.contains(r.itemId)) r,
    ];
    const pending = (status: JobStatus.pending, failure: null, abort: false);
    if (todo.isEmpty) {
      return (status: JobStatus.done, failure: null, abort: false);
    }
    _JobOutcome failed(ModelFailure failure) =>
        (status: JobStatus.failed, failure: failure, abort: false);

    _markJob(job.jobId, JobStatus.running);
    var rows = jobFiles.rowsDone;
    _update(
      (s) => s.copyWith(
        status: BenchStatus.loadingModel,
        jobIndex: index + 1,
        itemIndex: rows,
        itemTotal: requests.length,
      ),
    );
    final runId =
        jobFiles.runId ??
        RepoBench.runIdFor(clock(), context.device.platform, job);
    final previousMeta = jobFiles.runId == null
        ? null
        : (await repo.readMeta(runId)).valueOrNull;

    if (previousMeta != null) {
      // One file, one configuration.
      final mismatch = _resumeMismatch(previousMeta, job, context.engineArgs);
      if (mismatch != null) {
        return failed(
          ModelFailure(
            kind: FailureKind.format,
            reference: '${job.jobId}.resume',
            message: '$runId cannot be resumed: $mismatch',
          ),
        );
      }
      // A row torn by the killed session must not swallow the next one.
      if (await repo.repairRows(runId) case Failure(:final failure)) {
        return failed(failure);
      }
      // The sidecar exists, so this session's samples have a file now.
      _samplesRunId = runId;
    }
    final timings = <String, Object?>{
      if (context.checksumMs[job.jobId] case final int ms) 'sha256_ms': ms,
    };

    // Idle baseline; it also calibrates the current reading.
    await _pauseGate();
    if (_stopping) return pending;
    _update((s) => s.copyWith(status: BenchStatus.baseline));
    _tag = 'baseline';
    await sampler.openWindow();
    await _wait(plan.idleBaselineS);
    final baseline = await sampler.closeWindow(calibrate: true);
    _tag = null;
    if (_stopping) return pending;

    // Load.
    await _pauseGate();
    if (_stopping) return pending;
    _update((s) => s.copyWith(status: BenchStatus.loadingModel));
    final argv = <String>[
      'llama-server',
      '-m',
      jobFiles.modelPath,
      ...context.engineArgs,
    ];
    final loadWatch = Stopwatch()..start();
    final loaded = await engine.load(argv);
    timings['load_ms'] = loadWatch.elapsedMilliseconds;
    if (loaded case Failure(:final failure)) return failed(failure);
    final props = (await engine.props()).valueOrNull ?? <String, Object?>{};
    if (_stopping) {
      await engine.free();
      return pending;
    }

    // Warm-up: one request, not logged.
    final warmFailure = await _warmUp(engine, todo.first, timings);
    if (warmFailure != null) {
      await engine.free();
      return warmFailure.kind == FailureKind.cancelled
          ? pending
          : failed(warmFailure);
    }

    // The sidecar, before the first row. This session is a new segment.
    final engineArgs = argv.sublist(1);
    final earlier = previousMeta?.segments ?? const <Map<String, Object?>>[];
    final segmentStart = <String, Object?>{
      'started_at': _iso(clock()),
      'first_item_id': todo.first.itemId,
      'engine_args': engineArgs,
      'idle_baseline': baseline.toJson(),
      'calibration': sampler.calibration?.toJson(),
      'timings': timings,
      'cooldown': cooldown.outcome,
    };
    var appended = 0;
    var backgroundedRetries = 0;
    var backgroundedRows = 0;
    var chargingRows = 0;
    List<Map<String, Object?>> segments() => <Map<String, Object?>>[
      ...earlier,
      <String, Object?>{
        ...segmentStart,
        'rows_appended': appended,
        'backgrounded_retries': backgroundedRetries,
        'backgrounded_rows': backgroundedRows,
        'charging_rows': chargingRows,
        'process_peak_rss_mb': switch (sampler.latest?.peakMemoryBytes) {
          final int bytes => (bytes / (1024 * 1024)).roundToDouble(),
          null => null,
        },
      },
    ];
    final memoryMetric = ModelRunMeta.memoryMetricFor(context.device.platform);
    var meta = previousMeta == null
        ? ModelRunMeta(
            runId: runId,
            planId: plan.planId,
            job: job,
            platform: context.device.platform,
            engineArgs: engineArgs,
            deviceInfo: context.device,
            appVersion: RepoBench.appVersion,
            startedAt: _iso(clock()),
            engineInfo: context.engineInfo,
            engineProps: props,
            idleBaseline: baseline,
            calibration: sampler.calibration,
            chargingOverride: context.chargingOverride,
            timings: timings,
            memoryMetric: memoryMetric,
            segments: segments(),
          )
        : previousMeta
              .copyWith(
                status: RunStatus.running,
                resumes: previousMeta.resumes + 1,
                engineArgs: engineArgs,
                engineInfo: context.engineInfo,
                engineProps: props,
                deviceInfo: context.device,
                appVersion: RepoBench.appVersion,
                idleBaseline: baseline,
                calibration: sampler.calibration,
                chargingOverride:
                    previousMeta.chargingOverride || context.chargingOverride,
                timings: timings,
                memoryMetric: memoryMetric,
                segments: segments(),
              )
              // A resumed run is running: an earlier session's end and
              // failure no longer describe it.
              .withoutFinishedAt()
              .withoutFailure();
    if (await repo.writeMeta(meta) case Failure(:final failure)) {
      await engine.free();
      return (status: JobStatus.failed, failure: failure, abort: true);
    }
    _samplesRunId = runId;
    await _flushSamples();

    final buildInfo = props['build_info'];
    final rowContext = ModelRowContext(
      runId: runId,
      platform: context.device.platform,
      device: context.device.model,
      osVersion: context.device.osVersion,
      runtimeBuild: buildInfo is String ? buildInfo : null,
      model: job.model,
      method: job.method,
      variant: job.variant,
      bits: job.bits,
      quantFileSha256: job.sha256,
      notes: <String>[
        job.notes,
        if (context.chargingOverride) 'charging_override',
      ].where((n) => n.isNotEmpty).join('; '),
    );

    ModelFailure? jobFailure;
    var abort = false;
    final retried = <String>{};
    var k = 0;
    items:
    while (k < todo.length) {
      await _pauseGate();
      if (_stopping) break;
      final request = todo[k];
      _update(
        (s) => s.copyWith(status: BenchStatus.running, itemIndex: rows + 1),
      );
      _tag = request.itemId;
      _inEngineCall = true;
      _backgroundedDuringCall = false;
      await sampler.openWindow();
      // Stop may land while the window takes its first sample. No chat is
      // in flight then, so there is nothing to cancel: send none.
      if (_stopping) {
        await sampler.closeWindow();
        _inEngineCall = false;
        _tag = null;
        break;
      }
      final watch = Stopwatch()..start();
      final reply = await engine.chat(request.body);
      watch.stop();
      final window = await sampler.closeWindow();
      _inEngineCall = false;
      _tag = null;
      final backgrounded = _backgroundedDuringCall;
      if (reply case Failure(:final failure)) {
        if (failure.kind == FailureKind.cancelled) break;
        // iOS cannot use Metal in the background: an item that failed while
        // the app was away is retried once after it comes back.
        if (backgrounded && retried.add(request.itemId)) {
          backgroundedRetries++;
          continue;
        }
        jobFailure = failure;
        break;
      }
      // An item that ran partly in the background did not measure the
      // phone the study describes (no Metal on iOS, a throttled scheduler):
      // its reply is discarded and it is re-run once after the app returns.
      if (backgrounded && retried.add(request.itemId)) {
        backgroundedRetries++;
        continue;
      }
      final built = ModelResultRow.fromResponse(
        context: rowContext,
        request: request,
        response: reply.valueOrNull ?? const <String, Object?>{},
        wallS: watch.elapsedMicroseconds / 1e6,
        timestamp: _iso(clock()),
        requestId: _requestId(),
        metrics: window,
      );
      final ModelResultRow row;
      switch (built) {
        case Success(:final value):
          final charged = window.chargingSamples > 0;
          final notes = <String>[
            value.notes,
            if (backgrounded) 'backgrounded',
            if (charged) 'charging',
          ].where((n) => n.isNotEmpty).join('; ');
          row = notes == value.notes ? value : value.copyWith(notes: notes);
          if (backgrounded) backgroundedRows++;
          if (charged) chargingRows++;
        case Failure(:final failure):
          jobFailure = failure;
          break items;
      }
      if (await repo.appendRow(row) case Failure(:final failure)) {
        jobFailure = failure;
        abort = true;
        break;
      }
      rows++;
      k++;
      appended++;
      (_walls[row.benchmark] ??= <double>[]).add(row.wallS);
      await _flushSamples();
      final eta = estimateRemainingS(
        _walls,
        _remainingBenchmarks(context, index, todo.sublist(k)),
      );
      _update(
        (s) => (eta == null ? s.withoutEta() : s.copyWith(etaS: eta)).copyWith(
          itemsDone: s.itemsDone + 1,
          lastRow: row,
        ),
      );
      if (plan.cooldownBetweenItemsS > 0 && k < todo.length) {
        await sleep(
          Duration(
            milliseconds: (plan.cooldownBetweenItemsS * 1000).round(),
          ),
        );
      }
    }
    await engine.free();
    await _flushSamples();

    // Done means every request of the current file has a row: the items
    // left to do ran out, not a count that may include rows for items the
    // file no longer has.
    final status = jobFailure != null
        ? JobStatus.failed
        : k >= todo.length
        ? JobStatus.done
        : JobStatus.pending;
    meta = meta.copyWith(
      status: switch (status) {
        JobStatus.done => RunStatus.done,
        JobStatus.failed => RunStatus.failed,
        _ => RunStatus.cancelled,
      },
      finishedAt: _iso(clock()),
      rowsWritten: jobFiles.itemIdsDone.length + appended,
      failure: jobFailure?.toString(),
      segments: segments(),
    );
    if (await repo.writeMeta(meta) case Failure(:final failure)) {
      return (status: JobStatus.failed, failure: failure, abort: true);
    }
    return (status: status, failure: jobFailure, abort: abort);
  }
}
