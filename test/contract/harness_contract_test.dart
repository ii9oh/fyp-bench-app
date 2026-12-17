/// The Mac ↔ phone contract, checked on the host against real HARNESS
/// output (docs/DESIGN.md §6).
///
/// The fixtures in `test/fixtures/contract/` are not hand-written:
///
/// * `plan.json` is `scripts/make_plan.py` output;
/// * `requests/contract2.jsonl` and `requests/smoke30.jsonl` are
///   `bench/export_requests.py` output (`--benchmarks gsm8k mmlu --limit 1`
///   and `--limit 3`);
/// * `engine_responses.jsonl` holds the two `fyp_engine` chat responses
///   recorded for those two items in the parity run (docs/PARITY.md), with
///   the response's `model` path cut to the file name.
///
/// `tool/contract_check.sh` regenerates them, runs this file with
/// `--dart-define=FYP_CONTRACT_OUT=<dir>` so the run's results files are
/// copied out, and then feeds them to `bench/ingest_app.py` and
/// `bench/summarize.py`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';
import 'package:fyp_bench/core/ffi/service_engine.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/core/services/service_file_store.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:fyp_bench/features/bench/models/model_bench_request.dart';
import 'package:fyp_bench/features/bench/models/model_plan.dart';
import 'package:fyp_bench/features/bench/models/model_result_row.dart';
import 'package:fyp_bench/features/bench/models/model_run_meta.dart';
import 'package:fyp_bench/features/bench/state/notifier_bench.dart';
import 'package:fyp_bench/features/bench/state/state_bench.dart';

import '../helpers/fakes_bench.dart';

const String _fixtures = 'test/fixtures/contract';

/// Where to copy the run's results files for the Python side; empty skips
/// the copy.
const String _outDir = String.fromEnvironment('FYP_CONTRACT_OUT');

List<Map<String, Object?>> _jsonLines(String path) => <Map<String, Object?>>[
  for (final line in File(path).readAsLinesSync())
    if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, Object?>,
];

/// Answers each chat with the response the real engine gave for the request
/// with the same body.
class _RecordedEngine extends FakeServiceEngine {
  _RecordedEngine(this._byBody);

  final List<(Map<String, Object?>, Map<String, Object?>)> _byBody;

  @override
  Future<ResultOf<Map<String, Object?>>> chat(
    Map<String, Object?> body,
  ) async {
    chats.add(body);
    for (final (requestBody, response) in _byBody) {
      if (jsonEquals(requestBody, body)) return Success(response);
    }
    return const Failure(
      ModelFailure(kind: FailureKind.engine, reference: 'no recorded reply'),
    );
  }
}

void main() {
  // NotifierBench owns an AppLifecycleListener, which needs the binding.
  TestWidgetsFlutterBinding.ensureInitialized();
  group('HARNESS export_requests.py output', () {
    for (final name in <String>['contract2.jsonl', 'smoke30.jsonl']) {
      test('$name parses as ModelBenchRequest and round-trips', () {
        final lines = _jsonLines('$_fixtures/requests/$name');
        expect(lines, isNotEmpty);
        for (final line in lines) {
          final parsed = ModelBenchRequest.fromJson(line);
          expect(parsed, isA<Success<ModelBenchRequest>>(), reason: '$line');
          final request = parsed.valueOrNull!;
          expect(jsonEquals(request.toJson(), line), isTrue);
          // D6: the pinned date is in every exported body.
          expect(
            (request.body['chat_template_kwargs']!
                as Map<String, Object?>)['date_string'],
            '26 Jul 2024',
          );
        }
      });
    }
  });

  test('HARNESS make_plan.py output parses as ModelPlan and round-trips', () {
    final json = jsonDecode(File('$_fixtures/plan.json').readAsStringSync());
    final parsed = ModelPlan.fromJson(json);
    expect(parsed, isA<Success<ModelPlan>>());
    final plan = parsed.valueOrNull!;
    expect(plan.planId, 'contract-2026-10-20');
    expect(plan.jobs.single.jobId, 'llama-3.2-1b-instruct__Q4_K_M');
    expect(plan.jobs.single.bits, 4);
    expect(plan.engineArgsFor('android'), <String>[
      '-c',
      '4096',
      '-t',
      '8',
      '--jinja',
    ]);
    expect(jsonEquals(plan.toJson(), json), isTrue);
  });

  test('NotifierBench runs the HARNESS plan and writes what ingest_app '
      'reads', () async {
    final tmp = Directory.systemTemp.createTempSync('fyp_contract_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = Directory('${tmp.path}/fyp_bench')
      ..createSync(recursive: true);
    final planText = File('$_fixtures/plan.json').readAsStringSync();
    final plan = ModelPlan.fromJson(jsonDecode(planText)).valueOrNull!;
    final job = plan.jobs.single;
    File('${root.path}/plan.json').writeAsStringSync(planText);
    File('$_fixtures/requests/${job.requests}').copySync(
      (File(
        '${root.path}/requests/${job.requests}',
      )..createSync(recursive: true)).path,
    );
    final modelPath = '${root.path}/models/${job.file}';
    File(modelPath)
      ..createSync(recursive: true)
      ..writeAsBytesSync(List<int>.filled(1024, 1));

    final requests = _jsonLines('$_fixtures/requests/${job.requests}');
    final recorded = <String, Map<String, Object?>>{
      for (final line in _jsonLines('$_fixtures/engine_responses.jsonl'))
        line['item_id']! as String: line['response']! as Map<String, Object?>,
    };
    final engine = _RecordedEngine(
      <(Map<String, Object?>, Map<String, Object?>)>[
        for (final request in requests)
          (
            request['body']! as Map<String, Object?>,
            recorded[request['item_id']]!,
          ),
      ],
    )..defaultSha = job.sha256!;

    final container = ProviderContainer(
      overrides: [
        providerServiceEngine.overrideWithValue(engine),
        providerServiceDeviceMetrics.overrideWithValue(
          FakeServiceDeviceMetrics(),
        ),
        providerServiceFileStore.overrideWithValue(ServiceFileStore.under(tmp)),
        providerBenchSleep.overrideWithValue((_) async {}),
        providerClock.overrideWithValue(() => DateTime.utc(2026, 10, 20, 9)),
      ],
    );
    addTearDown(container.dispose);
    // Build the notifier and let it load the plan, as the screen does.
    container.listen<StateBench>(providerBench, (_, _) {});
    for (var i = 0; i < 20; i++) {
      await pumpEventQueue();
    }
    await container.read(providerBench.notifier).start();
    final state = container.read(providerBench);
    expect(state.status, BenchStatus.finished, reason: '$state');
    // One warm-up plus one chat per request.
    expect(engine.chats, hasLength(requests.length + 1));

    const runId = '20261020-090000-android-llama-3.2-1b-instruct-Q4_K_M';
    final results = '${root.path}/results';
    final rows = _jsonLines('$results/$runId.jsonl');
    expect(rows.map((r) => r['item_id']), <String>['gsm8k-263', 'mmlu-107']);
    for (final row in rows) {
      expect(row.keys.toList(), <String>[
        ...ModelResultRow.runnerKeys,
        ...ModelResultRow.monitorKeys,
      ]);
      final response = recorded[row['item_id']]!;
      final choice =
          (response['choices']! as List<Object?>).first!
              as Map<String, Object?>;
      final timings = response['timings']! as Map<String, Object?>;
      expect(
        row['output_text'],
        (choice['message']! as Map<String, Object?>)['content'],
      );
      expect(row['finish_reason'], choice['finish_reason']);
      expect(row['prompt_tokens'], timings['prompt_n']);
      expect(row['output_tokens'], timings['predicted_n']);
      expect(row['ttft_ms'], timings['prompt_ms']);
      expect(row['decode_tps'], timings['predicted_per_second']);
      expect(row['run_id'], runId);
      expect(row['quant_file_sha256'], job.sha256);
      expect(row['runtime_build'], 'b1-5e03bdd');
      expect(ModelResultRow.fromJson(row), isA<Success<ModelResultRow>>());
    }

    final metaJson =
        jsonDecode(File('$results/$runId.meta.json').readAsStringSync())
            as Map<String, Object?>;
    // The two keys bench/ingest_app.py reads from the sidecar.
    expect(metaJson['run_id'], runId);
    expect(
      (metaJson['job']! as Map<String, Object?>)['requests'],
      job.requests,
    );
    final meta = ModelRunMeta.fromJson(metaJson).valueOrNull!;
    expect(meta.status, RunStatus.done);
    expect(meta.rowsWritten, 2);
    expect(File('$results/$runId.samples.jsonl').existsSync(), isTrue);

    if (_outDir.isNotEmpty) {
      final out = Directory(_outDir)..createSync(recursive: true);
      for (final file in Directory(results).listSync().whereType<File>()) {
        file.copySync('${out.path}/${file.uri.pathSegments.last}');
      }
    }
  });
}
