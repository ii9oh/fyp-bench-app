/// A plan as found on the phone: `plan.json` plus, per job, what is actually
/// in `fyp_bench/` for it (the requests count, the model file, any run file
/// already written). What the Plan card renders and what Start runs from.
library;

import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:fyp_bench/features/bench/models/model_plan.dart';
import 'package:meta/meta.dart';

/// One job's files.
@immutable
final class ModelJobFiles {
  /// Creates the description.
  const ModelJobFiles({
    required this.jobId,
    required this.requestCount,
    required this.modelPath,
    this.modelBytes,
    this.runId,
    this.rowsDone = 0,
    this.itemIdsDone = const <String>{},
  });

  /// The job.
  final String jobId;

  /// Lines in the job's requests file.
  final int requestCount;

  /// Absolute path the model file should be at.
  final String modelPath;

  /// The model file's size, or null when it is not on the phone.
  final int? modelBytes;

  /// The latest run file for this plan job, if one exists.
  final String? runId;

  /// Rows already in that run file whose `item_id` is in the current
  /// requests file: progress on this job.
  final int rowsDone;

  /// Every item id already in that run file (what a resume skips).
  final Set<String> itemIdsDone;

  /// Whether the model file is on the phone.
  bool get hasModel => modelBytes != null;

  /// Whether the latest run file holds a row for every request.
  bool get isComplete => runId != null && rowsDone >= requestCount;

  /// A copy with the given fields replaced.
  ModelJobFiles copyWith({
    int? requestCount,
    int? modelBytes,
    String? runId,
    int? rowsDone,
    Set<String>? itemIdsDone,
  }) => ModelJobFiles(
    jobId: jobId,
    requestCount: requestCount ?? this.requestCount,
    modelPath: modelPath,
    modelBytes: modelBytes ?? this.modelBytes,
    runId: runId ?? this.runId,
    rowsDone: rowsDone ?? this.rowsDone,
    itemIdsDone: itemIdsDone ?? this.itemIdsDone,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelJobFiles &&
          other.jobId == jobId &&
          other.requestCount == requestCount &&
          other.modelPath == modelPath &&
          other.modelBytes == modelBytes &&
          other.runId == runId &&
          other.rowsDone == rowsDone &&
          jsonEquals(
            other.itemIdsDone.toList()..sort(),
            itemIdsDone.toList()..sort(),
          );

  @override
  int get hashCode => Object.hash(
    jobId,
    requestCount,
    modelPath,
    modelBytes,
    runId,
    rowsDone,
    Object.hashAllUnordered(itemIdsDone),
  );

  @override
  String toString() => 'ModelJobFiles($jobId, $rowsDone/$requestCount)';
}

/// The plan plus its files.
@immutable
final class ModelPlanFiles {
  /// Creates the description. [jobs] is in plan order.
  const ModelPlanFiles({required this.plan, required this.jobs});

  /// `plan.json`.
  final ModelPlan plan;

  /// One entry per plan job, same order.
  final List<ModelJobFiles> jobs;

  /// The files of [jobId], or null.
  ModelJobFiles? filesOf(String jobId) {
    for (final job in jobs) {
      if (job.jobId == jobId) return job;
    }
    return null;
  }

  /// Every request across every job.
  int get totalRequests => jobs.fold(0, (sum, j) => sum + j.requestCount);

  /// A copy with [files] replacing the entry of the same job.
  ModelPlanFiles withJob(ModelJobFiles files) => ModelPlanFiles(
    plan: plan,
    jobs: <ModelJobFiles>[
      for (final job in jobs) job.jobId == files.jobId ? files : job,
    ],
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelPlanFiles &&
          other.plan == plan &&
          jsonEquals(other.jobs, jobs);

  @override
  int get hashCode => Object.hash(plan, Object.hashAll(jobs));

  @override
  String toString() => 'ModelPlanFiles(${plan.planId}, ${jobs.length} jobs)';
}

/// One file in `results/`.
@immutable
final class ModelResultFile {
  /// Creates the description.
  const ModelResultFile({
    required this.name,
    required this.bytes,
    required this.lines,
  });

  /// The file name, e.g. `20261020-101112-android-m-Q4_K_M.jsonl`.
  final String name;

  /// Size in bytes.
  final int bytes;

  /// Non-empty lines: rows for a results file, samples for a samples file,
  /// 1 for a `.meta.json`. The receiver counts the same way.
  final int lines;

  /// Whether this is a `<run_id>.jsonl` results file (not samples or meta).
  bool get isRows =>
      name.endsWith('.jsonl') && !name.endsWith('.samples.jsonl');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelResultFile &&
          other.name == name &&
          other.bytes == bytes &&
          other.lines == lines;

  @override
  int get hashCode => Object.hash(name, bytes, lines);

  @override
  String toString() => 'ModelResultFile($name, $lines lines)';
}
