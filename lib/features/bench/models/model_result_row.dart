/// One results row: runner.py's keys exactly, then the monitor fields
/// (docs/DESIGN.md §6.2, D15).
///
/// The row is built from the `/v1/chat/completions` response the way
/// HARNESS `bench/runner.py` builds it:
///
/// * `output_text` is `choices[0].message.content or ""`;
/// * `prompt_tokens` / `output_tokens` are `timings.prompt_n` /
///   `timings.predicted_n`, falling back to `usage` only when the timings key
///   is absent (Python's `dict.get(key, default)`);
/// * `ttft_ms` is `timings.prompt_ms` (non-streaming: prefill time is the
///   time to first token), `prefill_tps` / `decode_tps` are
///   `timings.prompt_per_second` / `timings.predicted_per_second`;
/// * `wall_s` is rounded to 3 decimals.
///
/// There is no `parsed_answer`, `gold` or `correct`: the Mac adds them in
/// `bench/ingest_app.py`. Monitor fields are null where the platform has no
/// value; [ModelResultRow.toJson] always writes every key.
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:fyp_bench/features/bench/models/model_bench_request.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_window.dart';
import 'package:meta/meta.dart';

/// The run-constant fields every row of one run repeats.
@immutable
final class ModelRowContext {
  /// Creates the context.
  const ModelRowContext({
    required this.runId,
    required this.platform,
    required this.device,
    required this.osVersion,
    required this.runtimeBuild,
    required this.model,
    required this.method,
    required this.variant,
    required this.bits,
    required this.quantFileSha256,
    required this.notes,
    this.runtime = 'llama.cpp',
  });

  /// `<yyyyMMdd-HHmmss>-<platform>-<model>-<variant>` (UTC).
  final String runId;

  /// `android` or `ios`.
  final String platform;

  /// The phone model.
  final String device;

  /// The OS version.
  final String osVersion;

  /// Always `llama.cpp`.
  final String runtime;

  /// The engine's `/props` `build_info`, e.g. `b11434-5e03bdd87`.
  final String? runtimeBuild;

  /// The plan job's model.
  final String model;

  /// The plan job's method.
  final String method;

  /// The plan job's variant.
  final String variant;

  /// The plan job's bits.
  final num bits;

  /// The plan job's verified SHA-256, or null.
  final String? quantFileSha256;

  /// The plan job's notes, plus `charging_override` when it applied.
  final String notes;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelRowContext &&
          other.runId == runId &&
          other.platform == platform &&
          other.device == device &&
          other.osVersion == osVersion &&
          other.runtime == runtime &&
          other.runtimeBuild == runtimeBuild &&
          other.model == model &&
          other.method == method &&
          other.variant == variant &&
          other.bits == bits &&
          other.quantFileSha256 == quantFileSha256 &&
          other.notes == notes;

  @override
  int get hashCode => Object.hash(
    runId,
    platform,
    device,
    osVersion,
    runtime,
    runtimeBuild,
    model,
    method,
    variant,
    bits,
    quantFileSha256,
    notes,
  );

  @override
  String toString() => 'ModelRowContext($runId, $platform, $model/$variant)';
}

/// A results row.
@immutable
final class ModelResultRow {
  /// Creates a row.
  const ModelResultRow({
    required this.runId,
    required this.timestamp,
    required this.platform,
    required this.device,
    required this.osVersion,
    required this.runtime,
    required this.runtimeBuild,
    required this.model,
    required this.method,
    required this.variant,
    required this.bits,
    required this.quantFileSha256,
    required this.benchmark,
    required this.capability,
    required this.language,
    required this.itemId,
    required this.outputText,
    required this.finishReason,
    required this.promptTokens,
    required this.outputTokens,
    required this.ttftMs,
    required this.prefillTps,
    required this.decodeTps,
    required this.wallS,
    required this.notes,
    required this.requestId,
    this.metrics = ModelMetricsWindow.empty,
  });

  factory ModelResultRow._parse(Object? json) {
    const ref = 'ModelResultRow';
    final map = jsonObject(json, ref);
    for (final key in runnerKeys) {
      if (!map.containsKey(key)) throw FormatException('$ref.$key');
    }
    final hasMetrics = map.containsKey('n_samples');
    final metrics = hasMetrics
        ? ModelMetricsWindow.fromJson(map)
        : const Success(ModelMetricsWindow.empty);
    return ModelResultRow(
      runId: jsonString(map, 'run_id', ref),
      timestamp: jsonString(map, 'timestamp', ref),
      platform: jsonString(map, 'platform', ref),
      device: jsonString(map, 'device', ref, allowEmpty: true),
      osVersion: jsonString(map, 'os_version', ref, allowEmpty: true),
      runtime: jsonString(map, 'runtime', ref),
      runtimeBuild: jsonStringOrNull(map, 'runtime_build', ref),
      model: jsonString(map, 'model', ref),
      method: jsonString(map, 'method', ref),
      variant: jsonString(map, 'variant', ref),
      bits: jsonNum(map, 'bits', ref),
      quantFileSha256: jsonStringOrNull(map, 'quant_file_sha256', ref),
      benchmark: jsonString(map, 'benchmark', ref),
      capability: jsonString(map, 'capability', ref),
      language: jsonString(map, 'language', ref),
      itemId: jsonString(map, 'item_id', ref),
      outputText: jsonString(map, 'output_text', ref, allowEmpty: true),
      finishReason: jsonStringOrNull(map, 'finish_reason', ref),
      promptTokens: jsonIntOrNull(map, 'prompt_tokens', ref),
      outputTokens: jsonIntOrNull(map, 'output_tokens', ref),
      ttftMs: jsonDoubleOrNull(map, 'ttft_ms', ref),
      prefillTps: jsonDoubleOrNull(map, 'prefill_tps', ref),
      decodeTps: jsonDoubleOrNull(map, 'decode_tps', ref),
      wallS: jsonDoubleOrNull(map, 'wall_s', ref) ?? 0,
      notes: jsonString(map, 'notes', ref, allowEmpty: true),
      requestId: jsonString(map, 'request_id', ref),
      metrics: switch (metrics) {
        Success(:final value) => value,
        Failure(:final failure) => throw FormatException(failure.reference),
      },
    );
  }

  /// Parses one line of a results file. Never throws.
  static ResultOf<ModelResultRow> fromJson(Object? json) {
    try {
      return Success(ModelResultRow._parse(json));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// Builds the row for [request] from the engine's [response], the way
  /// runner.py does.
  static ResultOf<ModelResultRow> fromResponse({
    required ModelRowContext context,
    required ModelBenchRequest request,
    required Map<String, Object?> response,
    required double wallS,
    required String timestamp,
    required String requestId,
    ModelMetricsWindow metrics = ModelMetricsWindow.empty,
  }) {
    const ref = 'ModelResultRow.response';
    try {
      final choices = jsonList(response, 'choices', ref);
      if (choices.isEmpty) throw const FormatException('$ref.choices');
      final choice = jsonObject(choices.first, '$ref.choices[0]');
      final message = jsonMap(choice, 'message', '$ref.choices[0]');
      final content = message['content'];
      final timings = jsonMap(response, 'timings', ref, orEmpty: true);
      final usage = jsonMap(response, 'usage', ref, orEmpty: true);
      Object? pick(String key, String fallback) =>
          timings.containsKey(key) ? timings[key] : usage[fallback];
      double? number(Object? value) => value is num ? value.toDouble() : null;
      return Success(
        ModelResultRow(
          runId: context.runId,
          timestamp: timestamp,
          platform: context.platform,
          device: context.device,
          osVersion: context.osVersion,
          runtime: context.runtime,
          runtimeBuild: context.runtimeBuild,
          model: context.model,
          method: context.method,
          variant: context.variant,
          bits: context.bits,
          quantFileSha256: context.quantFileSha256,
          benchmark: request.benchmark,
          capability: request.capability,
          language: request.language,
          itemId: request.itemId,
          outputText: content is String ? content : '',
          finishReason: switch (choice['finish_reason']) {
            final String s => s,
            _ => null,
          },
          promptTokens: asInt(pick('prompt_n', 'prompt_tokens')),
          outputTokens: asInt(pick('predicted_n', 'completion_tokens')),
          ttftMs: number(timings['prompt_ms']),
          prefillTps: number(timings['prompt_per_second']),
          decodeTps: number(timings['predicted_per_second']),
          wallS: roundTo(wallS, 3),
          notes: context.notes,
          requestId: requestId,
          metrics: metrics,
        ),
      );
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// runner.py's row keys before scoring, in its order.
  static const List<String> runnerKeys = <String>[
    'run_id',
    'timestamp',
    'platform',
    'device',
    'os_version',
    'runtime',
    'runtime_build',
    'model',
    'method',
    'variant',
    'bits',
    'quant_file_sha256',
    'benchmark',
    'capability',
    'language',
    'item_id',
    'output_text',
    'finish_reason',
    'prompt_tokens',
    'output_tokens',
    'ttft_ms',
    'prefill_tps',
    'decode_tps',
    'wall_s',
    'notes',
    'request_id',
  ];

  /// The monitor keys, in docs/DESIGN.md §6.2 order.
  static const List<String> monitorKeys = <String>[
    'peak_rss_mb',
    'rss_anon_mb',
    'energy_j',
    'energy_j_current_integral',
    'charge_uah_start',
    'charge_uah_end',
    'thermal_start',
    'thermal_end',
    'battery_pct_start',
    'battery_pct_end',
    'battery_temp_c_start',
    'battery_temp_c_end',
    'low_power_mode',
    'usb_powered',
    'n_samples',
  ];

  /// The run id.
  final String runId;

  /// When the row was written: UTC ISO-8601 with `+00:00`, as Python's
  /// `datetime.now(timezone.utc).isoformat()` writes it.
  final String timestamp;

  /// `android` or `ios`.
  final String platform;

  /// The phone model.
  final String device;

  /// The OS version.
  final String osVersion;

  /// `llama.cpp`.
  final String runtime;

  /// The engine build, e.g. `b11434-5e03bdd87`.
  final String? runtimeBuild;

  /// The model.
  final String model;

  /// The method.
  final String method;

  /// The variant.
  final String variant;

  /// Bits per weight.
  final num bits;

  /// The model file's SHA-256, or null.
  final String? quantFileSha256;

  /// The benchmark.
  final String benchmark;

  /// The capability.
  final String capability;

  /// The language.
  final String language;

  /// The item id.
  final String itemId;

  /// The model's answer text.
  final String outputText;

  /// `stop` or `length`.
  final String? finishReason;

  /// Prompt tokens.
  final int? promptTokens;

  /// Generated tokens.
  final int? outputTokens;

  /// Prefill time, ms.
  final double? ttftMs;

  /// Prefill tokens per second.
  final double? prefillTps;

  /// Decode tokens per second.
  final double? decodeTps;

  /// Request wall time, s.
  final double wallS;

  /// Notes.
  final String notes;

  /// Eight hex characters, as runner.py's `uuid4().hex[:8]`.
  final String requestId;

  /// The item's metrics window.
  final ModelMetricsWindow metrics;

  /// The row, every key present, runner.py's order then the monitor keys.
  Map<String, Object?> toJson() => <String, Object?>{
    'run_id': runId,
    'timestamp': timestamp,
    'platform': platform,
    'device': device,
    'os_version': osVersion,
    'runtime': runtime,
    'runtime_build': runtimeBuild,
    'model': model,
    'method': method,
    'variant': variant,
    'bits': bits,
    'quant_file_sha256': quantFileSha256,
    'benchmark': benchmark,
    'capability': capability,
    'language': language,
    'item_id': itemId,
    'output_text': outputText,
    'finish_reason': finishReason,
    'prompt_tokens': promptTokens,
    'output_tokens': outputTokens,
    'ttft_ms': ttftMs,
    'prefill_tps': prefillTps,
    'decode_tps': decodeTps,
    'wall_s': wallS,
    'notes': notes,
    'request_id': requestId,
    ...metrics.toRowFields(),
  };

  /// A copy with the given fields replaced.
  ModelResultRow copyWith({
    String? runId,
    String? timestamp,
    String? outputText,
    String? notes,
    String? requestId,
    double? wallS,
    double? decodeTps,
    ModelMetricsWindow? metrics,
  }) => ModelResultRow(
    runId: runId ?? this.runId,
    timestamp: timestamp ?? this.timestamp,
    platform: platform,
    device: device,
    osVersion: osVersion,
    runtime: runtime,
    runtimeBuild: runtimeBuild,
    model: model,
    method: method,
    variant: variant,
    bits: bits,
    quantFileSha256: quantFileSha256,
    benchmark: benchmark,
    capability: capability,
    language: language,
    itemId: itemId,
    outputText: outputText ?? this.outputText,
    finishReason: finishReason,
    promptTokens: promptTokens,
    outputTokens: outputTokens,
    ttftMs: ttftMs,
    prefillTps: prefillTps,
    decodeTps: decodeTps ?? this.decodeTps,
    wallS: wallS ?? this.wallS,
    notes: notes ?? this.notes,
    requestId: requestId ?? this.requestId,
    metrics: metrics ?? this.metrics,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelResultRow && jsonEquals(other.toJson(), toJson());

  @override
  int get hashCode => jsonHash(toJson());

  @override
  String toString() => 'ModelResultRow($runId, $itemId)';
}
