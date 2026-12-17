/// The bench's files: the plan and requests the Mac pushed, the results the
/// app writes, and their upload (docs/DESIGN.md §6).
///
/// Never throws: every method returns a `ResultOf`, with the file-system and
/// HTTP errors already mapped by [ServiceFileStore] and [ServiceUploader].
///
/// * **Plan.** `plan.json` is parsed, every requests file it names is parsed
///   line by line (a bad line is a [FailureKind.format] failure naming the
///   file and line), and each job's model file and latest run file are
///   looked up. No `plan.json` is `Success(null)`, the Plan card's empty
///   state.
/// * **Merge.** [RepoBench.loadRequests] merges the job's
///   `chat_template_kwargs` into every body (the job wins; D6).
/// * **Resume.** A job's latest run is found by its `.meta.json` (same
///   `plan_id` and `job_id`); its rows' `item_id`s are what Start skips,
///   and only rows whose `item_id` is in the current requests file count
///   towards the job being complete.
/// * **Torn last line.** A results file whose last line does not parse (a
///   kill or a full disk mid-write) still loads: the line is skipped and
///   logged, and [RepoBench.repairRows] removes it before the next append.
///   A bad line anywhere else is still a [FailureKind.format] failure.
/// * **Append.** One row per call, flushed before the call returns. Samples
///   are appended in batches between items.
/// * **Upload.** A file is copied first, so its size and line count are
///   read from one snapshot even if a run appends meanwhile.
library;

import 'dart:convert';
import 'dart:developer' show log;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_file_store.dart';
import 'package:fyp_bench/core/services/service_uploader.dart';
import 'package:fyp_bench/features/bench/models/model_bench_request.dart';
import 'package:fyp_bench/features/bench/models/model_plan.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/models/model_result_row.dart';
import 'package:fyp_bench/features/bench/models/model_run_meta.dart';

/// The bench repository.
class RepoBench {
  /// Creates the repository.
  const RepoBench({required this.store, required this.uploader});

  /// The `fyp_bench/` directory.
  final ServiceFileStore store;

  /// The receiver client.
  final ServiceUploader uploader;

  /// The app version written to every `.meta.json`; kept equal to
  /// `pubspec.yaml`'s `version` by test/features/bench/repo.
  static const String appVersion = '1.0.0+1';

  /// The plan file, relative to `fyp_bench/`.
  static const String planPath = 'plan.json';

  /// The results folder, relative to `fyp_bench/`.
  static const String resultsDir = 'results';

  static final RegExp _unsafe = RegExp('[^A-Za-z0-9._-]');

  /// `<yyyyMMdd-HHmmss>-<platform>-<model>-<variant>` in UTC
  /// (docs/DESIGN.md §6.2), with any character the receiver's file-name
  /// rule refuses replaced by `_`.
  static String runIdFor(DateTime now, String platform, ModelPlanJob job) {
    final t = now.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}'
        '-${two(t.hour)}${two(t.minute)}${two(t.second)}';
    return '$stamp-$platform-${job.model}-${job.variant}'.replaceAll(
      _unsafe,
      '_',
    );
  }

  /// The results file of [runId].
  static String rowsPath(String runId) => '$resultsDir/$runId.jsonl';

  /// The metadata sidecar of [runId].
  static String metaPath(String runId) => '$resultsDir/$runId.meta.json';

  /// The raw-samples file of [runId].
  static String samplesPath(String runId) => '$resultsDir/$runId.samples.jsonl';

  /// The model file of [job], relative to `fyp_bench/`.
  static String modelPath(ModelPlanJob job) => 'models/${job.file}';

  /// The requests file of [job], relative to `fyp_bench/`.
  static String requestsPath(ModelPlanJob job) => 'requests/${job.requests}';

  /// JSON text with every non-finite double written as null: `jsonEncode`
  /// refuses NaN, and a NaN must not lose a row.
  static String encode(Object? value) => jsonEncode(_finite(value));

  static Object? _finite(Object? value) => switch (value) {
    final double d when !d.isFinite => null,
    final Map<Object?, Object?> m => <String, Object?>{
      for (final e in m.entries) '${e.key}': _finite(e.value),
    },
    final List<Object?> l => <Object?>[for (final v in l) _finite(v)],
    _ => value,
  };

  static Failure<T> _format<T>(String reference, [String? message]) =>
      Failure<T>(
        ModelFailure(
          kind: FailureKind.format,
          reference: reference,
          message: message,
        ),
      );

  static ResultOf<Object?> _decode(String text, String reference) {
    try {
      return Success(jsonDecode(text));
    } on FormatException catch (e) {
      return _format(reference, e.message);
    }
  }

  /// Reads `plan.json` and what is on the phone for each job. `Success(null)`
  /// when there is no plan.
  Future<ResultOf<ModelPlanFiles?>> loadPlan() async {
    final ModelPlan plan;
    switch (await store.readString(planPath)) {
      case Failure(:final failure):
        return Failure(failure);
      case Success(value: null):
        return const Success(null);
      case Success(value: final String text):
        final decoded = _decode(text, planPath);
        if (decoded case Failure(:final failure)) return Failure(failure);
        switch (ModelPlan.fromJson(decoded.valueOrNull)) {
          case Success(:final value):
            plan = value;
          case Failure(:final failure):
            return Failure(failure);
        }
    }

    final latest = await _latestRuns(plan.planId);
    if (latest case Failure(:final failure)) return Failure(failure);
    final runs = latest.valueOrNull ?? const <String, String>{};

    final idsByFile = <String, Set<String>>{};
    final jobs = <ModelJobFiles>[];
    for (final job in plan.jobs) {
      var ids = idsByFile[job.requests];
      if (ids == null) {
        switch (await _readRequests(job)) {
          case Success(:final value):
            ids = idsByFile[job.requests] = <String>{
              for (final request in value) request.itemId,
            };
          case Failure(:final failure):
            return Failure(failure);
        }
      }
      final modelPath = await store.absolutePath(RepoBench.modelPath(job));
      final modelBytes = await store.length(RepoBench.modelPath(job));
      if (modelBytes case Failure(:final failure)) return Failure(failure);
      if (modelPath case Failure(:final failure)) return Failure(failure);
      final runId = runs[job.jobId];
      var done = const <String>{};
      if (runId != null) {
        switch (await doneItemIds(runId)) {
          case Success(:final value):
            done = value;
          case Failure(:final failure):
            return Failure(failure);
        }
      }
      jobs.add(
        ModelJobFiles(
          jobId: job.jobId,
          requestCount: ids.length,
          modelPath: modelPath.valueOrNull ?? '',
          modelBytes: modelBytes.valueOrNull,
          runId: runId,
          // A row for an item the requests file no longer has is not
          // progress on this job.
          rowsDone: done.intersection(ids).length,
          itemIdsDone: done,
        ),
      );
    }
    return Success(ModelPlanFiles(plan: plan, jobs: jobs));
  }

  Future<ResultOf<List<ModelBenchRequest>>> _readRequests(
    ModelPlanJob job,
  ) async {
    final path = requestsPath(job);
    final List<String> lines;
    switch (await store.readLines(path)) {
      case Failure(:final failure):
        return Failure(failure);
      case Success(value: null):
        return Failure(
          ModelFailure(
            kind: FailureKind.io,
            reference: path,
            message: 'requests file not found',
          ),
        );
      case Success(:final List<String> value):
        lines = value;
    }
    final out = <ModelBenchRequest>[];
    final ids = <String>{};
    for (var i = 0; i < lines.length; i++) {
      final ref = '$path:${i + 1}';
      final decoded = _decode(lines[i], ref);
      if (decoded case Failure(:final failure)) return Failure(failure);
      switch (ModelBenchRequest.fromJson(decoded.valueOrNull, ref: ref)) {
        case Success(:final value):
          if (!ids.add(value.itemId)) return _format('$ref.item_id');
          out.add(value);
        case Failure(:final failure):
          return Failure(failure);
      }
    }
    return Success(out);
  }

  /// The requests of [job], in file order, with the job's
  /// `chat_template_kwargs` merged into every body.
  Future<ResultOf<List<ModelBenchRequest>>> loadRequests(
    ModelPlanJob job,
  ) async => switch (await _readRequests(job)) {
    Success(:final value) => Success(<ModelBenchRequest>[
      for (final request in value)
        request.withTemplateKwargs(job.chatTemplateKwargs),
    ]),
    Failure(:final failure) => Failure(failure),
  };

  /// `job_id` → the latest run id of [planId], from the `.meta.json` files.
  /// A sidecar that does not parse is not a run of this plan.
  Future<ResultOf<Map<String, String>>> _latestRuns(String planId) async {
    final files = await store.list(resultsDir);
    if (files case Failure(:final failure)) return Failure(failure);
    final latest = <String, String>{};
    for (final file in files.valueOrNull ?? const <StoredFile>[]) {
      if (!file.name.endsWith('.meta.json')) continue;
      final meta = await readMeta(
        file.name.substring(0, file.name.length - '.meta.json'.length),
      );
      final value = meta.valueOrNull;
      if (value == null || value.planId != planId) continue;
      final previous = latest[value.job.jobId];
      if (previous == null || value.runId.compareTo(previous) > 0) {
        latest[value.job.jobId] = value.runId;
      }
    }
    return Success(latest);
  }

  /// The rows of [runId]; empty when the file does not exist yet. A last
  /// line that does not parse is a torn write: it is skipped and logged.
  Future<ResultOf<List<ModelResultRow>>> readRows(String runId) async {
    final path = rowsPath(runId);
    final List<String> lines;
    switch (await store.readLines(path)) {
      case Failure(:final failure):
        return Failure(failure);
      case Success(:final value):
        lines = value ?? const <String>[];
    }
    final rows = <ModelResultRow>[];
    for (var i = 0; i < lines.length; i++) {
      final ref = '$path:${i + 1}';
      final row = _row(lines[i], ref);
      switch (row) {
        case Success(:final value):
          rows.add(value);
        case Failure(:final failure) when i == lines.length - 1:
          log(
            'skipped a torn last line: ${failure.reference}',
            name: 'fyp_bench',
          );
        case Failure(:final failure):
          return Failure(failure);
      }
    }
    return Success(rows);
  }

  static ResultOf<ModelResultRow> _row(String line, String ref) {
    final decoded = _decode(line, ref);
    if (decoded case Failure(:final failure)) return Failure(failure);
    return switch (ModelResultRow.fromJson(decoded.valueOrNull)) {
      Success(:final value) => Success(value),
      Failure(:final failure) => _format(ref, failure.reference),
    };
  }

  /// Makes [runId]'s results and samples files safe to append to: a torn
  /// last line is terminated when it is a whole row (or sample) and dropped
  /// otherwise (see [ServiceFileStore.repairTail]). Called before a resumed
  /// run appends its first row.
  Future<ResultOf<void>> repairRows(String runId) async {
    final rows = await store.repairTail(
      rowsPath(runId),
      keep: (tail) => _row(tail, rowsPath(runId)) is Success<ModelResultRow>,
    );
    if (rows case Failure(:final failure)) return Failure(failure);
    if (rows case Success(value: final String dropped)) {
      log(
        'dropped a torn last line of ${rowsPath(runId)} '
        '(${dropped.length} characters)',
        name: 'fyp_bench',
      );
    }
    final samples = await store.repairTail(
      samplesPath(runId),
      keep: (tail) => _decode(tail, samplesPath(runId)) is Success<Object?>,
    );
    return switch (samples) {
      Success() => const Success<void>(null),
      Failure(:final failure) => Failure(failure),
    };
  }

  /// The `item_id`s already in [runId]'s results file: what a resume skips.
  Future<ResultOf<Set<String>>> doneItemIds(String runId) async =>
      switch (await readRows(runId)) {
        Success(:final value) => Success(<String>{
          for (final row in value) row.itemId,
        }),
        Failure(:final failure) => Failure(failure),
      };

  /// Appends [row] to its run's results file and flushes it.
  Future<ResultOf<void>> appendRow(ModelResultRow row) =>
      store.appendLines(rowsPath(row.runId), <String>[encode(row.toJson())]);

  /// Appends raw metric samples to [runId]'s samples file.
  Future<ResultOf<void>> appendSamples(
    String runId,
    List<Map<String, Object?>> samples,
  ) => store.appendLines(samplesPath(runId), <String>[
    for (final sample in samples) encode(sample),
  ]);

  /// Writes [meta] as one line of JSON (so the receiver counts 1 line).
  Future<ResultOf<void>> writeMeta(ModelRunMeta meta) =>
      store.writeString(metaPath(meta.runId), '${encode(meta.toJson())}\n');

  /// The sidecar of [runId], or null when there is none.
  Future<ResultOf<ModelRunMeta?>> readMeta(String runId) async {
    final path = metaPath(runId);
    switch (await store.readString(path)) {
      case Failure(:final failure):
        return Failure(failure);
      case Success(value: null):
        return const Success(null);
      case Success(value: final String text):
        final decoded = _decode(text, path);
        if (decoded case Failure(:final failure)) return Failure(failure);
        return switch (ModelRunMeta.fromJson(decoded.valueOrNull)) {
          Success(:final value) => Success(value),
          Failure(:final failure) => Failure(failure),
        };
    }
  }

  /// Every file in `results/` with its size and non-empty line count.
  Future<ResultOf<List<ModelResultFile>>> listResults() async {
    final files = await store.list(resultsDir);
    if (files case Failure(:final failure)) return Failure(failure);
    final out = <ModelResultFile>[];
    for (final file in files.valueOrNull ?? const <StoredFile>[]) {
      if (file.name.endsWith('.tmp')) continue;
      final lines = await store.countLines('$resultsDir/${file.name}');
      if (lines case Failure(:final failure)) return Failure(failure);
      out.add(
        ModelResultFile(
          name: file.name,
          bytes: file.bytes,
          lines: lines.valueOrNull ?? 0,
        ),
      );
    }
    return Success(out);
  }

  /// When the model file of [job] was last modified, or null when it is
  /// not on the phone: with its size, what a cached checksum is keyed by.
  Future<ResultOf<DateTime?>> modelModified(ModelPlanJob job) =>
      store.modified(modelPath(job));

  /// Uploads one results file to [receiverUrl]. The file is copied first
  /// (a dot-file, so it is never listed) and the copy's bytes and lines are
  /// what is sent and checked: a run appending to the original meanwhile
  /// cannot make them disagree.
  Future<ResultOf<UploadReceipt>> upload(
    ModelResultFile file, {
    required String receiverUrl,
    required String token,
  }) async {
    final copy = '$resultsDir/.upload-${file.name}';
    final handle = await store.copy('$resultsDir/${file.name}', copy);
    if (handle case Failure(:final failure)) return Failure(failure);
    try {
      final lines = await store.countLines(copy);
      if (lines case Failure(:final failure)) return Failure(failure);
      return await uploader.upload(
        receiverUrl: receiverUrl,
        token: token,
        file: handle.valueOrNull!,
        name: file.name,
        expectedLines: lines.valueOrNull ?? 0,
      );
    } finally {
      await store.delete(copy);
    }
  }
}

/// The bench repository.
final Provider<RepoBench> providerRepoBench = Provider<RepoBench>(
  (ref) => RepoBench(
    store: ref.watch(providerServiceFileStore),
    uploader: ref.watch(providerServiceUploader),
  ),
);
