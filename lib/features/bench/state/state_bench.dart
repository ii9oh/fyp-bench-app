/// The Plan and Run cards' state: the plan as found on the phone, and where
/// the run is (docs/DESIGN.md §8 cards 2 and 3, D16).
///
/// The run lifecycle is a real mode, so it is an enum ([BenchStatus]), not a
/// `ModelAsync`; only the plan read is a `ModelAsync`.
library;

import 'package:flutter/foundation.dart';
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/models/model_result_row.dart';

/// Where a run is.
enum BenchStatus {
  /// Nothing running.
  idle,

  /// Measuring the idle baseline before a job.
  baseline,

  /// Checking the model's checksum and loading it.
  loadingModel,

  /// The un-logged warm-up request after a load.
  warmUp,

  /// Replaying requests.
  running,

  /// Waiting between jobs for `min_cooldown_s` and a nominal thermal state.
  coolingDown,

  /// The app went to the background; the run waits between items.
  paused,

  /// Every job was attempted.
  finished,

  /// The run itself failed (the engine library, the device channel, the
  /// results file); see `StateBench.failure`.
  failed,

  /// Stopped by the person.
  cancelled;

  /// Whether a run is in progress (Start becomes Stop).
  bool get isActive => switch (this) {
    baseline ||
    loadingModel ||
    warmUp ||
    running ||
    coolingDown ||
    paused => true,
    idle || finished || failed || cancelled => false,
  };

  /// The value the `benchRunValuePhase` l10n `select` keys on.
  String get phaseWire => switch (this) {
    idle => 'idle',
    baseline => 'baseline',
    loadingModel => 'loading',
    warmUp => 'warmup',
    running => 'running',
    coolingDown => 'cooling',
    paused => 'paused',
    finished => 'finished',
    failed => 'failed',
    cancelled => 'cancelled',
  };
}

/// Where one plan job is.
enum JobStatus {
  /// Not run yet, or stopped part-way (Start resumes it).
  pending,

  /// Running now.
  running,

  /// A row for every request.
  done,

  /// The engine, the checksum or a request failed.
  failed,

  /// The model file is not on the phone.
  skipped;

  /// The value the `benchPlanValueStatus` l10n `select` keys on.
  String get wireValue => name;
}

/// Estimated seconds left: each remaining item costs the mean `wall_s` of
/// its benchmark so far, or the mean over every benchmark when its own has
/// no row yet. Null before the first row.
double? estimateRemainingS(
  Map<String, List<double>> wallsByBenchmark,
  Iterable<String> remainingBenchmarks,
) {
  final all = <double>[for (final walls in wallsByBenchmark.values) ...walls];
  if (all.isEmpty) return null;
  double mean(List<double> xs) => xs.reduce((a, b) => a + b) / xs.length;
  final overall = mean(all);
  final means = <String, double>{
    for (final entry in wallsByBenchmark.entries)
      if (entry.value.isNotEmpty) entry.key: mean(entry.value),
  };
  var total = 0.0;
  for (final benchmark in remainingBenchmarks) {
    total += means[benchmark] ?? overall;
  }
  return total;
}

/// The bench state.
@immutable
class StateBench {
  /// Creates the state.
  const StateBench({
    this.plan = const AsyncLoading<ModelPlanFiles>(),
    this.status = BenchStatus.idle,
    this.jobStatuses = const <String, JobStatus>{},
    this.jobFailures = const <String, ModelFailure>{},
    this.jobIndex = 0,
    this.jobTotal = 0,
    this.itemIndex = 0,
    this.itemTotal = 0,
    this.itemsDone = 0,
    this.itemsTotal = 0,
    this.lastRow,
    this.startedAt,
    this.finishedAt,
    this.etaS,
    this.cooldownRemainingS,
    this.testMode = false,
    this.failure,
  });

  /// The plan and its files.
  final ModelAsync<ModelPlanFiles> plan;

  /// Where the run is.
  final BenchStatus status;

  /// Each job's status, by `job_id`.
  final Map<String, JobStatus> jobStatuses;

  /// Why a failed or skipped job did not run, by `job_id`.
  final Map<String, ModelFailure> jobFailures;

  /// The current job, 1-based; 0 before the first.
  final int jobIndex;

  /// Jobs in the plan.
  final int jobTotal;

  /// The current item of the current job, 1-based; 0 before the first.
  final int itemIndex;

  /// Requests in the current job.
  final int itemTotal;

  /// Rows written across the plan, including earlier sessions.
  final int itemsDone;

  /// Requests across the plan.
  final int itemsTotal;

  /// The most recent row.
  final ModelResultRow? lastRow;

  /// When the run started (UTC).
  final DateTime? startedAt;

  /// When the run stopped (UTC).
  final DateTime? finishedAt;

  /// Estimated seconds left, or null while unknown.
  final double? etaS;

  /// Seconds left in the minimum cooldown.
  final int? cooldownRemainingS;

  /// Test mode: Start is allowed while charging (rows get
  /// `charging_override`).
  final bool testMode;

  /// Why Start was refused or the run failed.
  final ModelFailure? failure;

  /// Overall progress, 0..1.
  double get progress =>
      itemsTotal == 0 ? 0 : (itemsDone / itemsTotal).clamp(0, 1).toDouble();

  /// The status of [jobId].
  JobStatus statusOf(String jobId) => jobStatuses[jobId] ?? JobStatus.pending;

  /// A copy with the given fields replaced.
  ///
  /// A nullable field is set here and cleared only by its `without*`
  /// method ([withoutFailure], [withoutCooldown], [withoutFinishedAt],
  /// [withoutEta]): `copyWith(field: null)` keeps the old value, so a clear
  /// never hides behind a null (Nuvai ADR 0008).
  StateBench copyWith({
    ModelAsync<ModelPlanFiles>? plan,
    BenchStatus? status,
    Map<String, JobStatus>? jobStatuses,
    Map<String, ModelFailure>? jobFailures,
    int? jobIndex,
    int? jobTotal,
    int? itemIndex,
    int? itemTotal,
    int? itemsDone,
    int? itemsTotal,
    ModelResultRow? lastRow,
    DateTime? startedAt,
    DateTime? finishedAt,
    double? etaS,
    int? cooldownRemainingS,
    bool? testMode,
    ModelFailure? failure,
  }) => StateBench(
    plan: plan ?? this.plan,
    status: status ?? this.status,
    jobStatuses: jobStatuses ?? this.jobStatuses,
    jobFailures: jobFailures ?? this.jobFailures,
    jobIndex: jobIndex ?? this.jobIndex,
    jobTotal: jobTotal ?? this.jobTotal,
    itemIndex: itemIndex ?? this.itemIndex,
    itemTotal: itemTotal ?? this.itemTotal,
    itemsDone: itemsDone ?? this.itemsDone,
    itemsTotal: itemsTotal ?? this.itemsTotal,
    lastRow: lastRow ?? this.lastRow,
    startedAt: startedAt ?? this.startedAt,
    finishedAt: finishedAt ?? this.finishedAt,
    etaS: etaS ?? this.etaS,
    cooldownRemainingS: cooldownRemainingS ?? this.cooldownRemainingS,
    testMode: testMode ?? this.testMode,
    failure: failure ?? this.failure,
  );

  /// A copy with no [failure].
  StateBench withoutFailure() => _clearing(failure: true);

  /// A copy with no [cooldownRemainingS].
  StateBench withoutCooldown() => _clearing(cooldown: true);

  /// A copy with no [finishedAt].
  StateBench withoutFinishedAt() => _clearing(finishedAt: true);

  /// A copy with no [etaS].
  StateBench withoutEta() => _clearing(eta: true);

  StateBench _clearing({
    bool failure = false,
    bool cooldown = false,
    bool finishedAt = false,
    bool eta = false,
  }) => StateBench(
    plan: plan,
    status: status,
    jobStatuses: jobStatuses,
    jobFailures: jobFailures,
    jobIndex: jobIndex,
    jobTotal: jobTotal,
    itemIndex: itemIndex,
    itemTotal: itemTotal,
    itemsDone: itemsDone,
    itemsTotal: itemsTotal,
    lastRow: lastRow,
    startedAt: startedAt,
    finishedAt: finishedAt ? null : this.finishedAt,
    etaS: eta ? null : etaS,
    cooldownRemainingS: cooldown ? null : cooldownRemainingS,
    testMode: testMode,
    failure: failure ? null : this.failure,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StateBench &&
          other.plan == plan &&
          other.status == status &&
          mapEquals(other.jobStatuses, jobStatuses) &&
          mapEquals(other.jobFailures, jobFailures) &&
          other.jobIndex == jobIndex &&
          other.jobTotal == jobTotal &&
          other.itemIndex == itemIndex &&
          other.itemTotal == itemTotal &&
          other.itemsDone == itemsDone &&
          other.itemsTotal == itemsTotal &&
          other.lastRow == lastRow &&
          other.startedAt == startedAt &&
          other.finishedAt == finishedAt &&
          other.etaS == etaS &&
          other.cooldownRemainingS == cooldownRemainingS &&
          other.testMode == testMode &&
          other.failure == failure;

  @override
  int get hashCode => Object.hash(
    plan,
    status,
    Object.hashAllUnordered(jobStatuses.entries.map((e) => (e.key, e.value))),
    Object.hashAllUnordered(jobFailures.entries.map((e) => (e.key, e.value))),
    jobIndex,
    jobTotal,
    itemIndex,
    itemTotal,
    itemsDone,
    itemsTotal,
    lastRow,
    startedAt,
    finishedAt,
    etaS,
    cooldownRemainingS,
    testMode,
    failure,
  );

  @override
  String toString() =>
      'StateBench(${status.name}, job $jobIndex/$jobTotal, '
      'item $itemIndex/$itemTotal, $itemsDone/$itemsTotal)';
}
