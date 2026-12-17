/// The provenance sidecar `<run_id>.meta.json` (docs/DESIGN.md §6.2, D15).
///
/// Rows stay exactly runner.py's shape, so everything that is true of the
/// whole run lives here instead: the engine's info and props, the plan job
/// (HARNESS `bench/ingest_app.py` reads `job.requests` to know how many rows
/// a complete run has, and `run_id` to match the file), the device, the
/// app version, the idle baseline, the current calibration, whether the
/// charging guard was overridden, and the load and warm-up timings.
///
/// A resumed run keeps its first `started_at` and counts its `resumes`. The
/// top-level engine, baseline, calibration and timings are the latest
/// session's; **every** session is also kept, in order, in `segments`
/// (`started_at`, `first_item_id`, `engine_args`, `idle_baseline`,
/// `calibration`, `timings`, `cooldown` and its row counters), so rows
/// written before a resume can still be matched to the baseline and
/// calibration they were measured against. A resume with different engine
/// arguments or a different model checksum is refused by the notifier, so
/// one file never mixes configurations.
///
/// `memory_metric` names what `peak_rss_mb` / `rss_anon_mb` measure on this
/// platform (`ModelMetricsWindow`'s library doc).
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:fyp_bench/features/bench/models/model_current_calibration.dart';
import 'package:fyp_bench/features/bench/models/model_device_info.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_window.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:meta/meta.dart';

/// Where a run file stands.
enum RunStatus {
  /// Rows are being appended.
  running,

  /// Every request has a row.
  done,

  /// The job failed (engine, checksum, file).
  failed,

  /// Stopped by the person or the app going away; Start resumes it.
  cancelled;

  /// The stored value.
  String get wireValue => name;

  /// The status stored as [value], or null.
  static RunStatus? parse(Object? value) {
    for (final status in values) {
      if (status.name == value) return status;
    }
    return null;
  }
}

/// A run's provenance.
@immutable
final class ModelRunMeta {
  /// Creates the sidecar.
  const ModelRunMeta({
    required this.runId,
    required this.planId,
    required this.job,
    required this.platform,
    required this.engineArgs,
    required this.deviceInfo,
    required this.appVersion,
    required this.startedAt,
    this.status = RunStatus.running,
    this.engineInfo = const <String, Object?>{},
    this.engineProps = const <String, Object?>{},
    this.idleBaseline,
    this.calibration,
    this.chargingOverride = false,
    this.timings = const <String, Object?>{},
    this.finishedAt,
    this.rowsWritten = 0,
    this.resumes = 0,
    this.failure,
    this.memoryMetric,
    this.segments = const <Map<String, Object?>>[],
  });

  factory ModelRunMeta._parse(Object? json) {
    const ref = 'ModelRunMeta';
    final map = jsonObject(json, ref);
    final status = RunStatus.parse(map['status']);
    if (status == null) throw const FormatException('$ref.status');
    T? optional<T>(String key, ResultOf<T> Function(Object?) parse) {
      final raw = map[key];
      if (raw == null) return null;
      return switch (parse(raw)) {
        Success<T>(:final value) => value,
        Failure<T>() => throw FormatException('$ref.$key'),
      };
    }

    return ModelRunMeta(
      runId: jsonString(map, 'run_id', ref),
      planId: jsonString(map, 'plan_id', ref),
      job: ModelPlanJob.parseOrThrow(map['job'], '$ref.job'),
      platform: jsonString(map, 'platform', ref),
      engineArgs: jsonStringList(map, 'engine_args', ref),
      deviceInfo:
          optional('device_info', ModelDeviceInfo.fromJson) ??
          (throw const FormatException('$ref.device_info')),
      appVersion: jsonString(map, 'app_version', ref),
      startedAt: jsonString(map, 'started_at', ref),
      status: status,
      engineInfo: jsonMap(map, 'engine_info', ref, orEmpty: true),
      engineProps: jsonMap(map, 'engine_props', ref, orEmpty: true),
      idleBaseline: optional('idle_baseline', ModelMetricsWindow.fromJson),
      calibration: optional('calibration', ModelCurrentCalibration.fromJson),
      chargingOverride: jsonBoolOrNull(map, 'charging_override', ref) ?? false,
      timings: jsonMap(map, 'timings', ref, orEmpty: true),
      finishedAt: jsonStringOrNull(map, 'finished_at', ref),
      rowsWritten: jsonIntOrNull(map, 'rows_written', ref) ?? 0,
      resumes: jsonIntOrNull(map, 'resumes', ref) ?? 0,
      failure: jsonStringOrNull(map, 'failure', ref),
      memoryMetric: jsonStringOrNull(map, 'memory_metric', ref),
      segments: map['segments'] == null
          ? const <Map<String, Object?>>[]
          : <Map<String, Object?>>[
              for (final (i, segment) in jsonList(map, 'segments', ref).indexed)
                jsonObject(segment, '$ref.segments[$i]'),
            ],
    );
  }

  /// Parses a `.meta.json`. Never throws.
  static ResultOf<ModelRunMeta> fromJson(Object? json) {
    try {
      return Success(ModelRunMeta._parse(json));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// What the memory columns measure on [platform]: sampled current memory,
  /// never the process high-water mark.
  static String memoryMetricFor(String platform) =>
      platform == 'ios' ? 'phys_footprint_sampled' : 'vm_rss_sampled';

  /// The run id; also the file name stem.
  final String runId;

  /// The plan this run belongs to.
  final String planId;

  /// The plan job, verbatim.
  final ModelPlanJob job;

  /// `android` or `ios`.
  final String platform;

  /// The full engine argv after `llama-server`.
  final List<String> engineArgs;

  /// `fyp_engine_info()`.
  final Map<String, Object?> engineInfo;

  /// `fyp_engine_props()` of the loaded model.
  final Map<String, Object?> engineProps;

  /// The device.
  final ModelDeviceInfo deviceInfo;

  /// The app's version (`pubspec.yaml` `version`).
  final String appVersion;

  /// UTC ISO-8601 of the first session.
  final String startedAt;

  /// Where the run stands.
  final RunStatus status;

  /// The idle window before the latest session's load: mean current, power
  /// and temperature.
  final ModelMetricsWindow? idleBaseline;

  /// How `CURRENT_NOW` was read.
  final ModelCurrentCalibration? calibration;

  /// Whether the run started while charging, in test mode.
  final bool chargingOverride;

  /// `sha256_ms`, `load_ms`, `warmup_ms` of the latest session.
  final Map<String, Object?> timings;

  /// UTC ISO-8601 when the run stopped, or null while running.
  final String? finishedAt;

  /// Rows in the results file when this was written.
  final int rowsWritten;

  /// How many times the run was resumed.
  final int resumes;

  /// The failure reference and message when [status] is failed.
  final String? failure;

  /// What `peak_rss_mb` / `rss_anon_mb` measure ([memoryMetricFor]); null
  /// in a sidecar written before it was recorded.
  final String? memoryMetric;

  /// One entry per session of this run, oldest first (see the library doc).
  final List<Map<String, Object?>> segments;

  /// The sidecar shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'run_id': runId,
    'plan_id': planId,
    'status': status.wireValue,
    'platform': platform,
    'started_at': startedAt,
    'finished_at': finishedAt,
    'rows_written': rowsWritten,
    'resumes': resumes,
    'app_version': appVersion,
    'job': job.toJson(),
    'engine_args': engineArgs,
    'engine_info': engineInfo,
    'engine_props': engineProps,
    'device_info': deviceInfo.toJson(),
    'idle_baseline': idleBaseline?.toJson(),
    'calibration': calibration?.toJson(),
    'charging_override': chargingOverride,
    'timings': timings,
    'failure': failure,
    'memory_metric': memoryMetric,
    'segments': segments,
  };

  /// A copy with the given fields replaced. [failure] and [finishedAt] are
  /// cleared only by [withoutFailure] and [withoutFinishedAt].
  ModelRunMeta copyWith({
    RunStatus? status,
    Map<String, Object?>? engineInfo,
    Map<String, Object?>? engineProps,
    List<String>? engineArgs,
    ModelDeviceInfo? deviceInfo,
    String? appVersion,
    ModelMetricsWindow? idleBaseline,
    ModelCurrentCalibration? calibration,
    bool? chargingOverride,
    Map<String, Object?>? timings,
    String? finishedAt,
    int? rowsWritten,
    int? resumes,
    String? failure,
    String? memoryMetric,
    List<Map<String, Object?>>? segments,
  }) => ModelRunMeta(
    runId: runId,
    planId: planId,
    job: job,
    platform: platform,
    engineArgs: engineArgs ?? this.engineArgs,
    deviceInfo: deviceInfo ?? this.deviceInfo,
    appVersion: appVersion ?? this.appVersion,
    startedAt: startedAt,
    status: status ?? this.status,
    engineInfo: engineInfo ?? this.engineInfo,
    engineProps: engineProps ?? this.engineProps,
    idleBaseline: idleBaseline ?? this.idleBaseline,
    calibration: calibration ?? this.calibration,
    chargingOverride: chargingOverride ?? this.chargingOverride,
    timings: timings ?? this.timings,
    finishedAt: finishedAt ?? this.finishedAt,
    rowsWritten: rowsWritten ?? this.rowsWritten,
    resumes: resumes ?? this.resumes,
    failure: failure ?? this.failure,
    memoryMetric: memoryMetric ?? this.memoryMetric,
    segments: segments ?? this.segments,
  );

  /// A copy with no [failure]: a resumed run that then succeeds must not
  /// keep an earlier session's failure.
  ModelRunMeta withoutFailure() => _clearing(failure: true);

  /// A copy with no [finishedAt]: a resumed run is running again.
  ModelRunMeta withoutFinishedAt() => _clearing(finishedAt: true);

  ModelRunMeta _clearing({bool failure = false, bool finishedAt = false}) =>
      ModelRunMeta(
        runId: runId,
        planId: planId,
        job: job,
        platform: platform,
        engineArgs: engineArgs,
        deviceInfo: deviceInfo,
        appVersion: appVersion,
        startedAt: startedAt,
        status: status,
        engineInfo: engineInfo,
        engineProps: engineProps,
        idleBaseline: idleBaseline,
        calibration: calibration,
        chargingOverride: chargingOverride,
        timings: timings,
        finishedAt: finishedAt ? null : this.finishedAt,
        rowsWritten: rowsWritten,
        resumes: resumes,
        failure: failure ? null : this.failure,
        memoryMetric: memoryMetric,
        segments: segments,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelRunMeta && jsonEquals(other.toJson(), toJson());

  @override
  int get hashCode => jsonHash(toJson());

  @override
  String toString() => 'ModelRunMeta($runId, ${status.name})';
}
