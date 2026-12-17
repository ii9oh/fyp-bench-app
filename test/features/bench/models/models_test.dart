/// The hand-written models: every `fromJson` round-trips its `toJson`, and
/// every malformed input is a `Failure` naming where it went wrong.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/model_bench_request.dart';
import 'package:fyp_bench/features/bench/models/model_current_calibration.dart';
import 'package:fyp_bench/features/bench/models/model_device_info.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_window.dart';
import 'package:fyp_bench/features/bench/models/model_plan.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/models/model_result_row.dart';
import 'package:fyp_bench/features/bench/models/model_run_meta.dart';

import '../../../helpers/fakes_bench.dart';

/// Through real JSON text, as the files carry it.
Object? _wire(Object? json) => jsonDecode(jsonEncode(json));

String _reference<T>(ResultOf<T> result) => switch (result) {
  Failure(:final failure) => failure.reference,
  Success() => fail('expected a failure, got $result'),
};

const ModelRowContext _context = ModelRowContext(
  runId: '20261020-101112-android-m-Q4_K_M',
  platform: 'android',
  device: 'C51',
  osVersion: '14',
  runtimeBuild: 'b1-5e03bdd',
  model: 'm',
  method: 'gguf',
  variant: 'Q4_K_M',
  bits: 4,
  quantFileSha256: 'abc',
  notes: '',
);

void main() {
  group('ModelPlan', () {
    final plan = fixturePlan(<ModelPlanJob>[
      fixtureJob('a', sha256: 'ABC', kwargs: {'enable_thinking': false}),
      fixtureJob('b'),
    ]);

    test('round-trips through plan.json', () {
      final parsed = ModelPlan.fromJson(_wire(plan.toJson()));
      // The SHA is normalised to lower case on the way in.
      expect(parsed.valueOrNull?.jobs.first.sha256, 'abc');
      final again = ModelPlan.fromJson(_wire(parsed.valueOrNull!.toJson()));
      expect(again, Success(parsed.valueOrNull!));
      expect(parsed.valueOrNull!.engineArgsFor('android'), <String>[
        '-c',
        '4096',
        '-t',
        '8',
        '--jinja',
      ]);
    });

    test('refuses a missing plan_id, a duplicate job and a path', () {
      final json = plan.toJson()..remove('plan_id');
      expect(_reference(ModelPlan.fromJson(json)), 'ModelPlan.plan_id');

      final dup = plan.copyWith(jobs: [fixtureJob('a'), fixtureJob('a')]);
      expect(
        _reference(ModelPlan.fromJson(_wire(dup.toJson()))),
        'ModelPlan.jobs[1].job_id',
      );

      final escape = plan.copyWith(
        jobs: [fixtureJob('a').copyWith(file: '../etc/passwd')],
      );
      expect(
        _reference(ModelPlan.fromJson(_wire(escape.toJson()))),
        'ModelPlan.jobs[0].file',
      );
      expect(_reference(ModelPlan.fromJson('nope')), 'ModelPlan');
    });

    test('keeps the receiver token out of toString', () {
      expect(plan.toString(), isNot(contains('secret')));
    });
  });

  group('ModelPlanJob', () {
    test('round-trips and copies', () {
      final job = fixtureJob('m', sha256: 'abc', kwargs: {'k': 1});
      expect(ModelPlanJob.fromJson(_wire(job.toJson())), Success(job));
      expect(job.copyWith(notes: 'x').notes, 'x');
      expect(job.copyWith(notes: 'x'), isNot(job));
    });

    test('refuses a non-number bits', () {
      final json = fixtureJob('m').toJson()..['bits'] = 'four';
      expect(_reference(ModelPlanJob.fromJson(json)), 'ModelPlanJob.bits');
    });
  });

  group('ModelBenchRequest', () {
    final request = fixtureRequest('gsm8k-1');

    test('round-trips', () {
      expect(
        ModelBenchRequest.fromJson(_wire(request.toJson())),
        Success(request),
      );
    });

    test('needs body.messages', () {
      final json = request.toJson()..['body'] = <String, Object?>{};
      expect(
        _reference(ModelBenchRequest.fromJson(json)),
        'ModelBenchRequest.body.messages',
      );
    });

    test('merges job kwargs on top of the exported ones', () {
      final merged = request.withTemplateKwargs(<String, Object?>{
        'enable_thinking': false,
        'date_string': 'job wins',
      });
      expect(merged.body['chat_template_kwargs'], <String, Object?>{
        'date_string': 'job wins',
        'enable_thinking': false,
      });
      // The original body is untouched.
      expect(
        (request.body['chat_template_kwargs']! as Map)['date_string'],
        '26 Jul 2024',
      );
      expect(request.withTemplateKwargs(const {}), same(request));
    });
  });

  group('ModelDeviceInfo', () {
    test('round-trips and copies', () {
      expect(
        ModelDeviceInfo.fromJson(_wire(fixtureDevice.toJson())),
        const Success(fixtureDevice),
      );
      expect(fixtureDevice.copyWith(model: 'X').model, 'X');
    });

    test('refuses an unknown platform', () {
      final json = fixtureDevice.toJson()..['platform'] = 'web';
      expect(
        _reference(ModelDeviceInfo.fromJson(json)),
        'ModelDeviceInfo.platform',
      );
    });
  });

  group('ModelMetricsSnapshot', () {
    test('round-trips the raw map with t_ns first', () {
      final s = androidSnapshot(tNs: 5);
      expect(s.toJson().keys.first, 't_ns');
      expect(ModelMetricsSnapshot.fromJson(_wire(s.toJson())), Success(s));
      expect(s.copyWith(tNs: 6).tNs, 6);
    });

    test('needs t_ns', () {
      expect(
        _reference(ModelMetricsSnapshot.fromJson(<String, Object?>{})),
        'ModelMetricsSnapshot.t_ns',
      );
    });

    test('reads Android values', () {
      final s = androidSnapshot(tNs: 1, plugged: 2, thermal: 3);
      expect(s.charge, BatteryCharge.charging);
      expect(s.isCharging, isTrue);
      expect(s.thermalLevel, ThermalLevel.serious);
      expect(s.batteryPct, 80);
      expect(s.batteryTempC, 31.2);
      expect(s.memoryBytes, 400000 * 1024);
      expect(s.peakMemoryBytes, 512000 * 1024);
    });

    test('reads iOS values', () {
      const s = ModelMetricsSnapshot(
        tNs: 1,
        raw: <String, Object?>{
          't_ns': 1,
          'battery_level': 0.42,
          'battery_state': 1,
          'thermal_state': 2,
          'low_power_mode': true,
          'phys_footprint_b': 1048576,
        },
      );
      expect(s.batteryPct, 42);
      expect(s.charge, BatteryCharge.discharging);
      expect(s.thermalLevel, ThermalLevel.serious);
      expect(s.lowPowerMode, isTrue);
      expect(s.memoryBytes, 1048576);
    });

    test('maps Android thermal status onto four levels', () {
      expect(ThermalLevel.fromAndroid(0), ThermalLevel.nominal);
      expect(ThermalLevel.fromAndroid(2), ThermalLevel.fair);
      expect(ThermalLevel.fromAndroid(6), ThermalLevel.critical);
      expect(ThermalLevel.fromAndroid(null), isNull);
      expect(ThermalLevel.fromIos(9), isNull);
    });
  });

  group('ModelCurrentCalibration', () {
    test('µA when |median| ≥ 10000, sign from the median', () {
      final c = ModelCurrentCalibration.fromIdle(<int>[-300000, -310000, -5]);
      expect(c?.unit, 'uA');
      expect(c?.dischargeSign, -1);
      expect(c?.medianRaw, -300000);
    });

    test('a charge-sign reading is not a discharge current', () {
      final c = ModelCurrentCalibration.fromIdle(<int>[-300000])!;
      expect(c.amps(-500000), 0.5);
      expect(c.amps(500000), isNull);
      expect(c.amps(0), 0);
    });

    test('mA otherwise; none from empty or all-zero readings', () {
      final c = ModelCurrentCalibration.fromIdle(<int>[310, 300, 320]);
      expect(c?.unit, 'mA');
      expect(c?.dischargeSign, 1);
      expect(c?.amps(500), 0.5);
      expect(ModelCurrentCalibration.fromIdle(<int>[]), isNull);
      expect(ModelCurrentCalibration.fromIdle(<int>[0, 0]), isNull);
    });

    test('round-trips and refuses an unknown unit', () {
      final c = ModelCurrentCalibration.fromIdle(<int>[-300000])!;
      expect(ModelCurrentCalibration.fromJson(_wire(c.toJson())), Success(c));
      final bad = c.toJson()..['unit'] = 'A';
      expect(
        _reference(ModelCurrentCalibration.fromJson(bad)),
        'ModelCurrentCalibration',
      );
    });
  });

  group('ModelMetricsWindow', () {
    test('round-trips its JSON', () {
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0),
        androidSnapshot(tNs: 1000000000, charge: 2999000),
      ], calibration: ModelCurrentCalibration.fromIdle(<int>[-400000]));
      expect(ModelMetricsWindow.fromJson(_wire(w.toJson())), Success(w));
    });

    test('refuses a wrong type', () {
      expect(
        _reference(
          ModelMetricsWindow.fromJson(<String, Object?>{'n_samples': 'x'}),
        ),
        'ModelMetricsWindow.n_samples',
      );
    });
  });

  group('ModelResultRow', () {
    final request = fixtureRequest('gsm8k-7');

    ModelResultRow build(Map<String, Object?> response) =>
        ModelResultRow.fromResponse(
          context: _context,
          request: request,
          response: response,
          wallS: 1.23456,
          timestamp: '2026-10-20T10:11:12.000+00:00',
          requestId: 'deadbeef',
        ).valueOrNull!;

    test('is built the way runner.py builds it', () {
      final row = build(chatResponse('42'));
      expect(row.outputText, '42');
      expect(row.finishReason, 'stop');
      expect(row.promptTokens, 10);
      expect(row.outputTokens, 5);
      expect(row.ttftMs, 12.5);
      expect(row.prefillTps, 800.0);
      expect(row.decodeTps, 20.0);
      expect(row.wallS, 1.235);
      expect(row.runtime, 'llama.cpp');
    });

    test('falls back to usage only when timings lack the key', () {
      final response = chatResponse('x')
        ..['timings'] = <String, Object?>{'prompt_ms': 3};
      final row = build(response);
      expect(row.promptTokens, 11);
      expect(row.outputTokens, 4);
    });

    test('null content is an empty output, as runner.py logs it', () {
      final response = chatResponse('x');
      (((response['choices']! as List).first! as Map)['message']!
              as Map)['content'] =
          null;
      expect(build(response).outputText, '');
    });

    test('no choices is a failure', () {
      final result = ModelResultRow.fromResponse(
        context: _context,
        request: request,
        response: <String, Object?>{'choices': <Object?>[]},
        wallS: 1,
        timestamp: 't',
        requestId: 'r',
      );
      expect(_reference(result), 'ModelResultRow.response.choices');
    });

    test('writes runner.py keys, then the monitor keys, every one', () {
      final row = build(chatResponse('42'));
      expect(row.toJson().keys.toList(), <String>[
        ...ModelResultRow.runnerKeys,
        ...ModelResultRow.monitorKeys,
      ]);
      expect(row.toJson()['energy_j'], isNull);
      expect(row.toJson()['n_samples'], 0);
    });

    test('round-trips', () {
      final row = build(chatResponse('42')).copyWith(
        metrics: ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
          androidSnapshot(tNs: 0),
          androidSnapshot(tNs: 500000000),
        ]),
      );
      expect(ModelResultRow.fromJson(_wire(row.toJson())), Success(row));
    });

    test('the row context names itself in a failing expect '
        '(house-style-12)', () {
      expect(
        _context.toString(),
        'ModelRowContext(20261020-101112-android-m-Q4_K_M, android, m/Q4_K_M)',
      );
    });

    test('refuses a row missing a runner key', () {
      final json = build(chatResponse('42')).toJson()..remove('request_id');
      expect(
        _reference(ModelResultRow.fromJson(json)),
        'ModelResultRow.request_id',
      );
    });
  });

  group('ModelRunMeta', () {
    final meta = ModelRunMeta(
      runId: 'r1',
      planId: 'pilot-test',
      job: fixtureJob('m'),
      platform: 'android',
      engineArgs: const <String>['-m', '/x.gguf', '-c', '4096'],
      deviceInfo: fixtureDevice,
      appVersion: '1.0.0+1',
      startedAt: '2026-10-20T10:11:12.000+00:00',
      engineInfo: const <String, Object?>{'llama_commit': '5e03bdd'},
      idleBaseline: ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0),
        androidSnapshot(tNs: 1000000000),
      ]),
      calibration: ModelCurrentCalibration.fromIdle(<int>[-400000]),
      timings: const <String, Object?>{'load_ms': 900},
    );

    test('round-trips and carries what ingest_app.py reads', () {
      final json = meta.toJson();
      expect(json['run_id'], 'r1');
      expect((json['job']! as Map)['requests'], 'smoke.jsonl');
      expect(ModelRunMeta.fromJson(_wire(json)), Success(meta));
      final done = meta.copyWith(status: RunStatus.done, rowsWritten: 3);
      expect(ModelRunMeta.fromJson(_wire(done.toJson())), Success(done));
    });

    test('segments and the memory metric round-trip; failure and end '
        'clear only through without*', () {
      final failed = meta.copyWith(
        status: RunStatus.failed,
        failure: 'boom',
        finishedAt: 'then',
        memoryMetric: ModelRunMeta.memoryMetricFor('ios'),
        segments: const <Map<String, Object?>>[
          <String, Object?>{'started_at': 'a', 'rows_appended': 2},
        ],
      );
      expect(ModelRunMeta.fromJson(_wire(failed.toJson())), Success(failed));
      expect(failed.memoryMetric, 'phys_footprint_sampled');
      // A null through copyWith keeps the value; the clearers do not.
      expect(failed.copyWith().failure, 'boom');
      final resumed = failed.withoutFailure().withoutFinishedAt();
      expect(resumed.failure, isNull);
      expect(resumed.finishedAt, isNull);
      expect(resumed.segments, failed.segments);
      // An older sidecar without the new keys still parses.
      final old = meta.toJson()
        ..remove('segments')
        ..remove('memory_metric');
      expect(ModelRunMeta.fromJson(_wire(old)).valueOrNull?.segments, isEmpty);
    });

    test('refuses an unknown status', () {
      final json = meta.toJson()..['status'] = 'exploded';
      expect(_reference(ModelRunMeta.fromJson(json)), 'ModelRunMeta.status');
    });
  });
}
