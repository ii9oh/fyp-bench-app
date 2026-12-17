/// `RepoBench` on a real temporary `fyp_bench/`: plan and requests parsing,
/// the job kwargs merge, append and resume by `item_id`, the sidecar, and
/// the results listing.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_file_store.dart';
import 'package:fyp_bench/core/services/service_uploader.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/models/model_run_meta.dart';
import 'package:fyp_bench/features/bench/repo/repo_bench.dart';

import '../../../helpers/fakes_bench.dart';
import '../../../helpers/world_bench.dart';

void main() {
  late Directory tmp;
  late RepoBench repo;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('fyp_repo_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    repo = RepoBench(
      store: ServiceFileStore.under(tmp),
      uploader: const ServiceUploader(),
    );
  });

  test('no plan.json is Success(null), the empty state', () async {
    expect(await repo.loadPlan(), const Success<Object?>(null));
  });

  test('a plan is read with its request counts and model files', () async {
    final plan = fixturePlan(<ModelPlanJob>[fixtureJob('a'), fixtureJob('b')]);
    writeWorld(tmp, plan, withModels: <String>{'a'});
    final files = (await repo.loadPlan()).valueOrNull!;
    expect(files.plan, plan);
    expect(files.jobs.map((j) => j.requestCount), <int>[3, 3]);
    expect(files.jobs.first.modelBytes, 2 * 1024 * 1024);
    expect(files.jobs.first.modelPath, endsWith('fyp_bench/models/a.gguf'));
    expect(files.jobs.last.hasModel, isFalse);
    expect(files.totalRequests, 6);
  });

  test('a bad plan or requests line is a format failure naming it', () async {
    final plan = fixturePlan(<ModelPlanJob>[fixtureJob('a')]);
    writeWorld(tmp, plan);
    final requests = File('${tmp.path}/fyp_bench/requests/smoke.jsonl');
    requests.writeAsStringSync('${requests.readAsStringSync()}\n{"oops":1}\n');
    final failure = (await repo.loadPlan() as Failure<Object?>).failure;
    expect(failure.kind, FailureKind.format);
    expect(failure.reference, startsWith('requests/smoke.jsonl:4'));

    File('${tmp.path}/fyp_bench/plan.json').writeAsStringSync('{not json');
    final bad = (await repo.loadPlan() as Failure<Object?>).failure;
    expect(bad.reference, 'plan.json');
  });

  test('a missing requests file is an io failure', () async {
    final plan = fixturePlan(<ModelPlanJob>[fixtureJob('a')]);
    writeWorld(tmp, plan);
    File('${tmp.path}/fyp_bench/requests/smoke.jsonl').deleteSync();
    final failure = (await repo.loadPlan() as Failure<Object?>).failure;
    expect(failure.kind, FailureKind.io);
  });

  test("loadRequests merges the job's kwargs into every body", () async {
    final job = fixtureJob(
      'a',
      kwargs: <String, Object?>{'enable_thinking': false},
    );
    writeWorld(tmp, fixturePlan(<ModelPlanJob>[job]));
    final requests = (await repo.loadRequests(job)).valueOrNull!;
    expect(requests, hasLength(3));
    for (final r in requests) {
      expect(r.body['chat_template_kwargs'], <String, Object?>{
        'date_string': '26 Jul 2024',
        'enable_thinking': false,
      });
    }
  });

  test(
    'append, then resume: the latest run of the job and its item ids',
    () async {
      final job = fixtureJob('a');
      final plan = fixturePlan(<ModelPlanJob>[job]);
      writeWorld(tmp, plan, withModels: <String>{'a'});
      final requests = (await repo.loadRequests(job)).valueOrNull!;

      // An older run of the same job, and a run of another plan.
      await repo.writeMeta(metaFor('20261019-000000-android-a-Q4_K_M', job));
      await repo.writeMeta(
        metaFor('20261021-000000-android-a-Q4_K_M', job, plan: 'other'),
      );
      const runId = '20261020-000000-android-a-Q4_K_M';
      await repo.writeMeta(metaFor(runId, job));
      expect(
        await repo.appendRow(rowFor(runId, requests[0])),
        isA<Success<void>>(),
      );
      await repo.appendRow(rowFor(runId, requests[1]));

      final rows = (await repo.readRows(runId)).valueOrNull!;
      expect(rows.map((r) => r.itemId), <String>['gsm8k-1', 'gsm8k-2']);
      expect(rows.first, rowFor(runId, requests[0]));

      final files = (await repo.loadPlan()).valueOrNull!;
      final jobFiles = files.jobs.single;
      expect(jobFiles.runId, runId);
      expect(jobFiles.rowsDone, 2);
      expect(jobFiles.itemIdsDone, <String>{'gsm8k-1', 'gsm8k-2'});
      expect(jobFiles.isComplete, isFalse);

      await repo.appendRow(rowFor(runId, requests[2]));
      expect(
        (await repo.loadPlan()).valueOrNull!.jobs.single.isComplete,
        isTrue,
      );
    },
  );

  test('the sidecar is one line and reads back; samples append', () async {
    final job = fixtureJob('a');
    const runId = 'r-1';
    final meta = metaFor(runId, job).copyWith(status: RunStatus.done);
    await repo.writeMeta(meta);
    expect(await repo.readMeta(runId), Success<ModelRunMeta?>(meta));
    expect(await repo.readMeta('nope'), const Success<ModelRunMeta?>(null));
    await repo.appendSamples(runId, <Map<String, Object?>>[
      <String, Object?>{'t_ns': 1, 'x': double.nan},
      <String, Object?>{'t_ns': 2},
    ]);

    final listed = (await repo.listResults()).valueOrNull!;
    final byName = {for (final f in listed) f.name: f};
    expect(byName['r-1.meta.json']?.lines, 1);
    expect(byName['r-1.samples.jsonl']?.lines, 2);
    expect(byName['r-1.samples.jsonl']?.isRows, isFalse);
    // NaN is written as null rather than losing the line.
    final samples = File('${tmp.path}/fyp_bench/results/r-1.samples.jsonl');
    expect(samples.readAsLinesSync().first, '{"t_ns":1,"x":null}');
  });

  group('torn last lines (dart-correctness-4)', () {
    const runId = '20261020-000000-android-a-Q4_K_M';

    Future<String> setUpRun(String tail) async {
      final job = fixtureJob('a');
      writeWorld(tmp, fixturePlan(<ModelPlanJob>[job]), withModels: {'a'});
      await repo.writeMeta(metaFor(runId, job));
      final good = jsonEncode(
        rowFor(runId, fixtureRequest('gsm8k-1')).toJson(),
      );
      File(
        '${tmp.path}/fyp_bench/results/$runId.jsonl',
      ).writeAsStringSync('$good\n$tail');
      return good;
    }

    test('a torn last line is skipped, and the plan still loads', () async {
      await setUpRun('{"run_id": "2026');
      expect((await repo.readRows(runId)).valueOrNull, hasLength(1));
      final files = (await repo.loadPlan()).valueOrNull!;
      expect(files.jobs.single.itemIdsDone, <String>{'gsm8k-1'});
    });

    test('a bad line in the middle is still a format failure', () async {
      final good = await setUpRun('');
      File(
        '${tmp.path}/fyp_bench/results/$runId.jsonl',
      ).writeAsStringSync('{"oops"\n$good\n');
      final failure = (await repo.loadPlan() as Failure<Object?>).failure;
      expect(failure.kind, FailureKind.format);
      expect(failure.reference, 'results/$runId.jsonl:1');
    });

    test('repairRows drops a torn tail, so the next row is its own '
        'line', () async {
      await setUpRun('{"run_id": "2026');
      expect(await repo.repairRows(runId), isA<Success<void>>());
      final requests = (await repo.loadRequests(fixtureJob('a'))).valueOrNull!;
      await repo.appendRow(rowFor(runId, requests[1]));
      final rows = (await repo.readRows(runId)).valueOrNull!;
      expect(rows.map((r) => r.itemId), <String>['gsm8k-1', 'gsm8k-2']);
      expect(
        File('${tmp.path}/fyp_bench/results/$runId.jsonl').readAsLinesSync(),
        hasLength(2),
      );
    });

    test('repairRows keeps a whole row that only lost its newline', () async {
      final whole = jsonEncode(
        rowFor(runId, fixtureRequest('gsm8k-2')).toJson(),
      );
      await setUpRun(whole);
      await repo.repairRows(runId);
      final requests = (await repo.loadRequests(fixtureJob('a'))).valueOrNull!;
      await repo.appendRow(rowFor(runId, requests[2]));
      final rows = (await repo.readRows(runId)).valueOrNull!;
      expect(rows.map((r) => r.itemId), <String>[
        'gsm8k-1',
        'gsm8k-2',
        'mmlu-1',
      ]);
    });
  });

  test('rows for items no longer in the requests file are not progress '
      '(dart-correctness-7)', () async {
    final job = fixtureJob('a');
    writeWorld(tmp, fixturePlan(<ModelPlanJob>[job]), withModels: {'a'});
    const runId = '20261020-000000-android-a-Q4_K_M';
    await repo.writeMeta(metaFor(runId, job));
    for (final id in <String>['old-1', 'old-2', 'old-3']) {
      await repo.appendRow(rowFor(runId, fixtureRequest(id)));
    }
    final files = (await repo.loadPlan()).valueOrNull!.jobs.single;
    expect(files.rowsDone, 0);
    expect(files.isComplete, isFalse);
    expect(files.itemIdsDone, hasLength(3));
  });

  test('an upload sends a snapshot, and leaves no copy behind '
      '(dart-correctness-8)', () async {
    const runId = 'r-2';
    await repo.writeMeta(metaFor(runId, fixtureJob('a')));
    final file = (await repo.listResults()).valueOrNull!.single;
    // Nothing listens at this port: the upload fails, the copy is removed.
    final result = await repo.upload(
      file,
      receiverUrl: 'http://127.0.0.1:9/upload',
      token: 't',
    );
    expect(result, isA<Failure<Object?>>());
    final names = Directory(
      '${tmp.path}/fyp_bench/results',
    ).listSync().map((e) => e.uri.pathSegments.last).toList();
    expect(names, <String>['$runId.meta.json']);
  });

  test('run ids follow DESIGN.md §6.2 in UTC and stay file-name safe', () {
    final id = RepoBench.runIdFor(
      DateTime.utc(2026, 10, 20, 9, 8, 7),
      'android',
      fixtureJob('llama 3.2/1b'),
    );
    expect(id, '20261020-090807-android-llama_3.2_1b-Q4_K_M');
    expect(RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id), isTrue);
  });

  test('appVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsLinesSync();
    final version = pubspec
        .firstWhere((l) => l.startsWith('version:'))
        .substring('version:'.length)
        .trim();
    expect(RepoBench.appVersion, version);
  });
}
