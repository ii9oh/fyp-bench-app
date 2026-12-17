/// `plan.json`: what the Mac asked this phone to run (docs/DESIGN.md §6.1).
///
/// The engine arguments live here, per platform, so no default is hidden in
/// code (docs/DESIGN.md D4). The receiver token is a secret: it is kept out
/// of [ModelPlan.toString] and out of every failure reference.
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:meta/meta.dart';

/// A benchmark plan.
@immutable
final class ModelPlan {
  /// Creates a plan.
  const ModelPlan({
    required this.planId,
    required this.platformEngineArgs,
    required this.jobs,
    this.minCooldownS = 0,
    this.idleBaselineS = 0,
    this.cooldownBetweenItemsS = 0,
    this.receiverUrl = '',
    this.receiverToken = '',
  });

  factory ModelPlan._parse(Object? json) {
    const ref = 'ModelPlan';
    final map = jsonObject(json, ref);
    final argsMap = jsonMap(map, 'platform_engine_args', ref);
    final engineArgs = <String, List<String>>{
      for (final key in argsMap.keys)
        key: jsonStringList(argsMap, key, '$ref.platform_engine_args'),
    };
    final rawJobs = jsonList(map, 'jobs', ref);
    final jobs = <ModelPlanJob>[
      for (var i = 0; i < rawJobs.length; i++)
        ModelPlanJob.parseOrThrow(rawJobs[i], '$ref.jobs[$i]'),
    ];
    final ids = <String>{};
    for (var i = 0; i < jobs.length; i++) {
      if (!ids.add(jobs[i].jobId)) {
        throw FormatException('$ref.jobs[$i].job_id');
      }
    }
    int seconds(String key) {
      final value = jsonIntOrNull(map, key, ref) ?? 0;
      if (value < 0) throw FormatException('$ref.$key');
      return value;
    }

    final betweenItems =
        jsonDoubleOrNull(map, 'cooldown_between_items_s', ref) ?? 0;
    if (betweenItems < 0) {
      throw const FormatException('$ref.cooldown_between_items_s');
    }
    return ModelPlan(
      planId: jsonString(map, 'plan_id', ref),
      platformEngineArgs: engineArgs,
      minCooldownS: seconds('min_cooldown_s'),
      idleBaselineS: seconds('idle_baseline_s'),
      cooldownBetweenItemsS: betweenItems,
      receiverUrl: jsonStringOrNull(map, 'receiver_url', ref) ?? '',
      receiverToken: jsonStringOrNull(map, 'receiver_token', ref) ?? '',
      jobs: jobs,
    );
  }

  /// Parses `plan.json`. Never throws.
  static ResultOf<ModelPlan> fromJson(Object? json) {
    try {
      return Success(ModelPlan._parse(json));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// The plan's name, e.g. `pilot-2026-10-20`.
  final String planId;

  /// Engine arguments after `-m <model>`, keyed by `android` / `ios`.
  final Map<String, List<String>> platformEngineArgs;

  /// Minimum seconds between two jobs.
  final int minCooldownS;

  /// Seconds of idle measurement before each job.
  final int idleBaselineS;

  /// Seconds to wait between two items (runner.py `--cooldown`).
  final double cooldownBetweenItemsS;

  /// The Mac receiver URL, or empty.
  final String receiverUrl;

  /// The receiver's `X-Bench-Token`, or empty.
  final String receiverToken;

  /// The jobs, in the order they run.
  final List<ModelPlanJob> jobs;

  /// The engine arguments for [platform], or null if the plan has none.
  List<String>? engineArgsFor(String platform) => platformEngineArgs[platform];

  /// The `plan.json` shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'plan_id': planId,
    'platform_engine_args': platformEngineArgs,
    'min_cooldown_s': minCooldownS,
    'idle_baseline_s': idleBaselineS,
    'cooldown_between_items_s': cooldownBetweenItemsS,
    'receiver_url': receiverUrl,
    'receiver_token': receiverToken,
    'jobs': <Map<String, Object?>>[for (final job in jobs) job.toJson()],
  };

  /// A copy with the given fields replaced.
  ModelPlan copyWith({
    String? planId,
    Map<String, List<String>>? platformEngineArgs,
    int? minCooldownS,
    int? idleBaselineS,
    double? cooldownBetweenItemsS,
    String? receiverUrl,
    String? receiverToken,
    List<ModelPlanJob>? jobs,
  }) => ModelPlan(
    planId: planId ?? this.planId,
    platformEngineArgs: platformEngineArgs ?? this.platformEngineArgs,
    minCooldownS: minCooldownS ?? this.minCooldownS,
    idleBaselineS: idleBaselineS ?? this.idleBaselineS,
    cooldownBetweenItemsS: cooldownBetweenItemsS ?? this.cooldownBetweenItemsS,
    receiverUrl: receiverUrl ?? this.receiverUrl,
    receiverToken: receiverToken ?? this.receiverToken,
    jobs: jobs ?? this.jobs,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelPlan &&
          other.planId == planId &&
          jsonEquals(other.platformEngineArgs, platformEngineArgs) &&
          other.minCooldownS == minCooldownS &&
          other.idleBaselineS == idleBaselineS &&
          other.cooldownBetweenItemsS == cooldownBetweenItemsS &&
          other.receiverUrl == receiverUrl &&
          other.receiverToken == receiverToken &&
          jsonEquals(other.jobs, jobs);

  @override
  int get hashCode => Object.hash(
    planId,
    jsonHash(platformEngineArgs),
    minCooldownS,
    idleBaselineS,
    cooldownBetweenItemsS,
    receiverUrl,
    receiverToken,
    Object.hashAll(jobs),
  );

  @override
  String toString() => 'ModelPlan($planId, ${jobs.length} jobs)';
}
