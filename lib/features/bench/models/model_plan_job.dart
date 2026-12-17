/// One job of a plan: a model file to load and a requests file to replay
/// through it (docs/DESIGN.md §6.1).
///
/// Written by HARNESS `scripts/make_plan.py`; the keys are its keys. `bits`
/// stays a `num` because the Mac writes `4` for a whole number and `4.5` for
/// a mixed quantisation, and the row carries it back the way it came.
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:meta/meta.dart';

/// A plan job.
@immutable
final class ModelPlanJob {
  /// Creates a job.
  const ModelPlanJob({
    required this.jobId,
    required this.model,
    required this.method,
    required this.variant,
    required this.bits,
    required this.file,
    required this.requests,
    this.sha256,
    this.chatTemplateKwargs = const <String, Object?>{},
    this.notes = '',
  });

  factory ModelPlanJob._parse(Object? json, String ref) {
    final map = jsonObject(json, ref);
    final sha = jsonStringOrNull(map, 'sha256', ref);
    return ModelPlanJob(
      jobId: jsonString(map, 'job_id', ref),
      model: jsonString(map, 'model', ref),
      method: jsonString(map, 'method', ref),
      variant: jsonString(map, 'variant', ref),
      bits: jsonNum(map, 'bits', ref),
      file: _fileName(jsonString(map, 'file', ref), '$ref.file'),
      requests: _fileName(jsonString(map, 'requests', ref), '$ref.requests'),
      sha256: sha == null || sha.isEmpty ? null : sha.toLowerCase(),
      chatTemplateKwargs: jsonMap(
        map,
        'chat_template_kwargs',
        ref,
        orEmpty: true,
      ),
      notes: jsonStringOrNull(map, 'notes', ref) ?? '',
    );
  }

  /// Parses inside another model's `_parse`, letting the
  /// [FormatException] through.
  factory ModelPlanJob.parseOrThrow(Object? json, String ref) =>
      ModelPlanJob._parse(json, ref);

  /// Parses one entry of `plan.json`'s `jobs`. Never throws.
  static ResultOf<ModelPlanJob> fromJson(
    Object? json, {
    String ref = 'ModelPlanJob',
  }) {
    try {
      return Success(ModelPlanJob._parse(json, ref));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  // A plan names files inside fyp_bench/models and fyp_bench/requests; a
  // path separator would let it reach outside them.
  static String _fileName(String value, String ref) {
    if (value.contains('/') || value.contains(r'\') || value.startsWith('.')) {
      throw FormatException(ref);
    }
    return value;
  }

  /// `<model>__<variant>` (or with the method), unique within a plan.
  final String jobId;

  /// The model name the rows carry, e.g. `llama-3.2-1b-instruct`.
  final String model;

  /// The quantisation method, e.g. `gguf`.
  final String method;

  /// The quantisation variant, e.g. `Q4_K_M`.
  final String variant;

  /// Bits per weight, as the Mac wrote it.
  final num bits;

  /// The GGUF file name inside `fyp_bench/models/`.
  final String file;

  /// The requests file name inside `fyp_bench/requests/`.
  final String requests;

  /// Lowercase hex SHA-256 of [file], or null when the plan has none.
  final String? sha256;

  /// Merged into every body's `chat_template_kwargs`; the job wins on a key
  /// clash (docs/DESIGN.md D6).
  final Map<String, Object?> chatTemplateKwargs;

  /// Free text copied into every row's `notes`.
  final String notes;

  /// The `plan.json` shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'job_id': jobId,
    'model': model,
    'method': method,
    'variant': variant,
    'bits': bits,
    'file': file,
    'sha256': sha256,
    'requests': requests,
    'chat_template_kwargs': chatTemplateKwargs,
    'notes': notes,
  };

  /// A copy with the given fields replaced.
  ModelPlanJob copyWith({
    String? jobId,
    String? model,
    String? method,
    String? variant,
    num? bits,
    String? file,
    String? requests,
    String? sha256,
    Map<String, Object?>? chatTemplateKwargs,
    String? notes,
  }) => ModelPlanJob(
    jobId: jobId ?? this.jobId,
    model: model ?? this.model,
    method: method ?? this.method,
    variant: variant ?? this.variant,
    bits: bits ?? this.bits,
    file: file ?? this.file,
    requests: requests ?? this.requests,
    sha256: sha256 ?? this.sha256,
    chatTemplateKwargs: chatTemplateKwargs ?? this.chatTemplateKwargs,
    notes: notes ?? this.notes,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelPlanJob &&
          other.jobId == jobId &&
          other.model == model &&
          other.method == method &&
          other.variant == variant &&
          other.bits == bits &&
          other.file == file &&
          other.requests == requests &&
          other.sha256 == sha256 &&
          jsonEquals(other.chatTemplateKwargs, chatTemplateKwargs) &&
          other.notes == notes;

  @override
  int get hashCode => Object.hash(
    jobId,
    model,
    method,
    variant,
    bits,
    file,
    requests,
    sha256,
    jsonHash(chatTemplateKwargs),
    notes,
  );

  @override
  String toString() => 'ModelPlanJob($jobId)';
}
