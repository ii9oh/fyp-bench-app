/// One line of a requests file: an item and the exact body runner.py would
/// post for it (docs/DESIGN.md D5, §6.1).
///
/// The app never builds a prompt. The only change it makes to a body is
/// merging the plan job's `chat_template_kwargs` on top of the exported ones
/// ([ModelBenchRequest.withTemplateKwargs], docs/DESIGN.md D6).
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:meta/meta.dart';

/// A benchmark request.
@immutable
final class ModelBenchRequest {
  /// Creates a request.
  const ModelBenchRequest({
    required this.itemId,
    required this.benchmark,
    required this.capability,
    required this.language,
    required this.body,
  });

  factory ModelBenchRequest._parse(Object? json, String ref) {
    final map = jsonObject(json, ref);
    final body = jsonMap(map, 'body', ref);
    if (body['messages'] is! List) {
      throw FormatException('$ref.body.messages');
    }
    return ModelBenchRequest(
      itemId: jsonString(map, 'item_id', ref),
      benchmark: jsonString(map, 'benchmark', ref),
      capability: jsonString(map, 'capability', ref),
      language: jsonString(map, 'language', ref),
      body: body,
    );
  }

  /// Parses one decoded line. Never throws.
  static ResultOf<ModelBenchRequest> fromJson(
    Object? json, {
    String ref = 'ModelBenchRequest',
  }) {
    try {
      return Success(ModelBenchRequest._parse(json, ref));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// The benchmark item id, e.g. `gsm8k-263`. The resume key.
  final String itemId;

  /// The benchmark, e.g. `gsm8k`.
  final String benchmark;

  /// The capability the benchmark measures, e.g. `reasoning`.
  final String capability;

  /// The item's language, e.g. `en`.
  final String language;

  /// The `/v1/chat/completions` body, as exported.
  final Map<String, Object?> body;

  /// A copy whose body's `chat_template_kwargs` has [kwargs] merged on top.
  /// The job wins on a key clash; with no kwargs the body is unchanged.
  ModelBenchRequest withTemplateKwargs(Map<String, Object?> kwargs) {
    if (kwargs.isEmpty) return this;
    final merged = jsonCopy(body)! as Map<String, Object?>;
    final existing = merged['chat_template_kwargs'];
    merged['chat_template_kwargs'] = <String, Object?>{
      if (existing is Map) ...jsonCopy(existing)! as Map<String, Object?>,
      ...jsonCopy(kwargs)! as Map<String, Object?>,
    };
    return copyWith(body: merged);
  }

  /// The requests-file shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'item_id': itemId,
    'benchmark': benchmark,
    'capability': capability,
    'language': language,
    'body': body,
  };

  /// A copy with the given fields replaced.
  ModelBenchRequest copyWith({
    String? itemId,
    String? benchmark,
    String? capability,
    String? language,
    Map<String, Object?>? body,
  }) => ModelBenchRequest(
    itemId: itemId ?? this.itemId,
    benchmark: benchmark ?? this.benchmark,
    capability: capability ?? this.capability,
    language: language ?? this.language,
    body: body ?? this.body,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelBenchRequest &&
          other.itemId == itemId &&
          other.benchmark == benchmark &&
          other.capability == capability &&
          other.language == language &&
          jsonEquals(other.body, body);

  @override
  int get hashCode =>
      Object.hash(itemId, benchmark, capability, language, jsonHash(body));

  @override
  String toString() => 'ModelBenchRequest($itemId)';
}
