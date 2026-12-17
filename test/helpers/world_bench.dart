/// Builds a `fyp_bench/` world on disk for repo and notifier tests: a
/// plan, its requests files, model files, and rows and sidecars of earlier
/// runs.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fyp_bench/features/bench/models/model_bench_request.dart';
import 'package:fyp_bench/features/bench/models/model_plan.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/models/model_result_row.dart';
import 'package:fyp_bench/features/bench/models/model_run_meta.dart';
import 'package:fyp_bench/features/bench/repo/repo_bench.dart';

import 'fakes_bench.dart';

/// Writes [plan], its requests files and (for [withModels]) model files.
void writeWorld(
  Directory root,
  ModelPlan plan, {
  List<String> itemIds = const <String>['gsm8k-1', 'gsm8k-2', 'mmlu-1'],
  Set<String> withModels = const <String>{},
}) {
  final dir = Directory('${root.path}/fyp_bench')..createSync(recursive: true);
  File('${dir.path}/plan.json').writeAsStringSync(jsonEncode(plan.toJson()));
  for (final job in plan.jobs) {
    File('${dir.path}/requests/${job.requests}')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        itemIds
            .map(
              (id) => jsonEncode(
                fixtureRequest(
                  id,
                  benchmark: id.split('-').first,
                ).toJson(),
              ),
            )
            .join('\n'),
      );
    if (withModels.contains(job.model)) {
      File('${dir.path}/models/${job.file}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List<int>.filled(2 * 1024 * 1024, 1));
    }
  }
}

/// A row of [runId] for [request].
ModelResultRow rowFor(String runId, ModelBenchRequest request) =>
    ModelResultRow.fromResponse(
      context: ModelRowContext(
        runId: runId,
        platform: 'android',
        device: 'C51',
        osVersion: '14',
        runtimeBuild: 'b1',
        model: 'a',
        method: 'gguf',
        variant: 'Q4_K_M',
        bits: 4,
        quantFileSha256: null,
        notes: '',
      ),
      request: request,
      response: chatResponse('x'),
      wallS: 2,
      timestamp: '2026-10-20T10:00:00+00:00',
      requestId: 'abcd1234',
    ).valueOrNull!;

/// A running sidecar of [runId] for [job], written with the fixture plan's
/// Android engine arguments (so a resume of it is allowed) unless
/// [engineArgs] says otherwise.
ModelRunMeta metaFor(
  String runId,
  ModelPlanJob job, {
  String plan = 'pilot-test',
  List<String>? engineArgs,
}) => ModelRunMeta(
  runId: runId,
  planId: plan,
  job: job,
  platform: 'android',
  engineArgs:
      engineArgs ??
      <String>[
        '-m',
        '/old/container/models/${job.file}',
        '-c',
        '4096',
        '-t',
        '8',
        '--jinja',
      ],
  deviceInfo: fixtureDevice,
  appVersion: RepoBench.appVersion,
  startedAt: '2026-10-20T10:00:00+00:00',
);
