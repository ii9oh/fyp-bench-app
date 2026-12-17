/// Hand-written Fakes for the bench seams: the engine, the device-metrics
/// channel and the repository, plus fixture builders. No mocktail: each
/// Fake records what it was asked and answers from a mutable script.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/ffi/service_engine.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/core/services/service_uploader.dart';
import 'package:fyp_bench/features/bench/models/model_bench_request.dart';
import 'package:fyp_bench/features/bench/models/model_device_info.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';
import 'package:fyp_bench/features/bench/models/model_plan.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/repo/repo_bench.dart';

/// The device every fixture runs on.
const ModelDeviceInfo fixtureDevice = ModelDeviceInfo(
  platform: 'android',
  model: 'C51',
  osVersion: '14',
  manufacturer: 'OUKITEL',
  soc: 'T606',
  totalRamB: 4 * 1024 * 1024 * 1024,
  cpuCores: 8,
);

/// A `/v1/chat/completions` reply in llama-server's shape.
Map<String, Object?> chatResponse(String content) => <String, Object?>{
  'choices': <Object?>[
    <String, Object?>{
      'index': 0,
      'message': <String, Object?>{'role': 'assistant', 'content': content},
      'finish_reason': 'stop',
    },
  ],
  'usage': <String, Object?>{'prompt_tokens': 11, 'completion_tokens': 4},
  'timings': <String, Object?>{
    'prompt_n': 10,
    'prompt_ms': 12.5,
    'prompt_per_second': 800.0,
    'predicted_n': 5,
    'predicted_per_second': 20.0,
  },
};

/// A request line as the export writes it.
ModelBenchRequest fixtureRequest(String itemId, {String benchmark = 'gsm8k'}) =>
    ModelBenchRequest(
      itemId: itemId,
      benchmark: benchmark,
      capability: 'reasoning',
      language: 'en',
      body: <String, Object?>{
        'messages': <Object?>[
          <String, Object?>{'role': 'user', 'content': 'Q $itemId'},
        ],
        'temperature': 0,
        'max_tokens': 256,
        'chat_template_kwargs': const <String, Object?>{
          'date_string': '26 Jul 2024',
        },
      },
    );

/// A plan job named after [model].
ModelPlanJob fixtureJob(
  String model, {
  String? sha256,
  String requests = 'smoke.jsonl',
  Map<String, Object?> kwargs = const <String, Object?>{},
}) => ModelPlanJob(
  jobId: '${model}__Q4_K_M',
  model: model,
  method: 'gguf',
  variant: 'Q4_K_M',
  bits: 4,
  file: '$model.gguf',
  requests: requests,
  sha256: sha256,
  chatTemplateKwargs: kwargs,
);

/// A plan over [jobs].
ModelPlan fixturePlan(
  List<ModelPlanJob> jobs, {
  int minCooldownS = 2,
  int idleBaselineS = 2,
}) => ModelPlan(
  planId: 'pilot-test',
  platformEngineArgs: const <String, List<String>>{
    'android': <String>['-c', '4096', '-t', '8', '--jinja'],
    'ios': <String>['-c', '4096', '-ngl', '99', '--jinja'],
  },
  minCooldownS: minCooldownS,
  idleBaselineS: idleBaselineS,
  receiverUrl: 'http://192.168.0.80:8765/upload',
  receiverToken: 'secret',
  jobs: jobs,
);

/// An Android snapshot.
ModelMetricsSnapshot androidSnapshot({
  required int tNs,
  int? plugged = 0,
  int thermal = 0,
  int current = -400000,
  int charge = 3000000,
  int voltage = 4000,
  int capacity = 80,
  int hwmKb = 512000,
  int rssKb = 400000,
  int tempDc = 312,
}) => ModelMetricsSnapshot(
  tNs: tNs,
  raw: <String, Object?>{
    't_ns': tNs,
    'current_now_raw': current,
    'charge_counter_uah': charge,
    'capacity_pct': capacity,
    'voltage_mv': voltage,
    'temp_dc': tempDc,
    'plugged': ?plugged,
    'thermal_status': thermal,
    'vm_rss_kb': rssKb,
    'vm_hwm_kb': hwmKb,
    'rss_anon_kb': 300000,
    'rss_file_kb': 100000,
  },
);

/// The device-metrics channel.
class FakeServiceDeviceMetrics extends Fake implements ServiceDeviceMetrics {
  /// Whether the charger is connected; null leaves `plugged` out (unknown).
  bool? charging = false;

  /// The Android thermal status reported.
  int thermal = 0;

  /// The battery temperature reported, tenths of a degree C.
  int tempDc = 312;

  /// When set, every `snapshot` answers this failure.
  ModelFailure? snapshotFailure;

  /// Runs at the start of every `snapshot`, before it answers.
  void Function()? onSnapshot;

  /// What `deviceInfo` answers.
  ResultOf<ModelDeviceInfo> info = const Success(fixtureDevice);

  /// Every `setKeepAwake` call, in order.
  final List<bool> keepAwake = <bool>[];

  /// How many snapshots were taken.
  int snapshots = 0;

  int _tNs = 0;

  @override
  Future<ResultOf<ModelDeviceInfo>> deviceInfo() async => info;

  @override
  Future<ResultOf<ModelMetricsSnapshot>> snapshot() async {
    onSnapshot?.call();
    snapshots++;
    final failure = snapshotFailure;
    if (failure != null) return Failure(failure);
    _tNs += 500000000;
    return Success(
      androidSnapshot(
        tNs: _tNs,
        plugged: switch (charging) {
          null => null,
          true => 2,
          false => 0,
        },
        thermal: thermal,
        charge: 3000000 - snapshots,
        tempDc: tempDc,
      ),
    );
  }

  @override
  Future<ResultOf<void>> setKeepAwake({required bool enabled}) async {
    keepAwake.add(enabled);
    return const Success<void>(null);
  }
}

/// The engine.
class FakeServiceEngine extends Fake implements ServiceEngine {
  /// Model paths whose load fails.
  final Set<String> failLoadFor = <String>{};

  /// SHA-256 answered per model path; absent paths answer [defaultSha].
  final Map<String, String> shaFor = <String, String>{};

  /// What [sha256File] answers when [shaFor] has no entry.
  String defaultSha = 'abc123';

  /// How many times [sha256File] ran.
  int shaCalls = 0;

  /// Runs at the start of every [sha256File].
  void Function()? onSha;

  /// Chat indices (warm-ups included) that answer an engine failure.
  final Set<int> failChats = <int>{};

  /// Chat indices whose reply has no `timings`.
  final Set<int> noTimingsChats = <int>{};

  /// Every argv loaded.
  final List<List<String>> loads = <List<String>>[];

  /// Every chat body, warm-ups included.
  final List<Map<String, Object?>> chats = <Map<String, Object?>>[];

  /// How many frees.
  int frees = 0;

  /// How many cancels.
  int cancels = 0;

  /// Runs before each chat answers (after it is recorded); may await.
  Future<void> Function(int chatIndex)? beforeReply;

  Completer<ResultOf<Map<String, Object?>>>? _inFlight;

  /// Holds the next chat open until [cancel] (or [releaseHeld]).
  bool holdNextChat = false;

  /// Whether a held chat is waiting.
  bool get isHolding => _inFlight != null;

  /// Answers a held chat normally.
  void releaseHeld() {
    _inFlight?.complete(Success(chatResponse('held')));
    _inFlight = null;
  }

  @override
  Future<ResultOf<Map<String, Object?>>> info() async =>
      const Success(<String, Object?>{
        'engine_version': '1',
        'llama_commit': '5e03bdd',
      });

  @override
  Future<ResultOf<String>> sha256File(String path) async {
    shaCalls++;
    onSha?.call();
    return Success(shaFor[path] ?? defaultSha);
  }

  @override
  Future<ResultOf<void>> load(List<String> argv) async {
    loads.add(argv);
    if (failLoadFor.contains(argv[2])) {
      return const Failure(
        ModelFailure(
          kind: FailureKind.engine,
          reference: 'fyp_engine_load',
          message: 'failed to load model',
        ),
      );
    }
    return const Success<void>(null);
  }

  @override
  Future<ResultOf<Map<String, Object?>>> props() async =>
      const Success(<String, Object?>{
        'build_info': 'b1-5e03bdd',
        'n_ctx': 4096,
      });

  @override
  Future<ResultOf<Map<String, Object?>>> chat(
    Map<String, Object?> body,
  ) async {
    final index = chats.length;
    chats.add(body);
    await beforeReply?.call(index);
    if (holdNextChat) {
      holdNextChat = false;
      final held = _inFlight = Completer<ResultOf<Map<String, Object?>>>();
      return held.future;
    }
    if (failChats.contains(index)) {
      return const Failure(
        ModelFailure(
          kind: FailureKind.engine,
          reference: 'fyp_engine_chat.500',
          message: 'Metal is not available in the background',
        ),
      );
    }
    final messages = body['messages']! as List<Object?>;
    final first = messages.first! as Map<String, Object?>;
    final response = chatResponse('A to ${first['content']}');
    if (noTimingsChats.contains(index)) response.remove('timings');
    return Success(response);
  }

  @override
  void cancel() {
    cancels++;
    _inFlight?.complete(
      const Failure(
        ModelFailure(
          kind: FailureKind.cancelled,
          reference: 'fyp_engine_chat.499',
        ),
      ),
    );
    _inFlight = null;
  }

  @override
  Future<ResultOf<void>> free() async {
    frees++;
    return const Success<void>(null);
  }

  @override
  Future<void> dispose() async {}
}

/// The repository, answering from fields (widget tests).
class FakeRepoBench extends Fake implements RepoBench {
  /// What `loadPlan` answers.
  ResultOf<ModelPlanFiles?> plan = const Success(null);

  /// What `listResults` answers.
  ResultOf<List<ModelResultFile>> results = const Success(<ModelResultFile>[]);

  /// When set, `listResults` waits for it before answering.
  Completer<void>? listGate;

  /// Every file name uploaded, in order.
  final List<String> uploaded = <String>[];

  @override
  Future<ResultOf<ModelPlanFiles?>> loadPlan() async => plan;

  @override
  Future<ResultOf<List<ModelResultFile>>> listResults() async {
    await listGate?.future;
    return results;
  }

  @override
  Future<ResultOf<UploadReceipt>> upload(
    ModelResultFile file, {
    required String receiverUrl,
    required String token,
  }) async {
    uploaded.add(file.name);
    return Success((bytes: file.bytes, lines: file.lines));
  }
}
