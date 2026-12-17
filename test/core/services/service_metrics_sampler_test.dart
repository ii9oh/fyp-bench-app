/// The sampler's window maths (energy by charge counter and by current
/// integral, calibration, peaks, iOS deltas) and its polling rules (a tick
/// in flight is skipped, windows take their own boundary samples).
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_metrics_sampler.dart';
import 'package:fyp_bench/features/bench/models/model_current_calibration.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_window.dart';

import '../../helpers/fakes_bench.dart';

const int _second = 1000000000;

class _ScriptedMetrics extends FakeServiceDeviceMetrics {
  final List<ModelMetricsSnapshot> script = <ModelMetricsSnapshot>[];
  Completer<void>? gate;

  @override
  Future<ResultOf<ModelMetricsSnapshot>> snapshot() async {
    final gate = this.gate;
    if (gate != null) await gate.future;
    snapshots++;
    if (script.isEmpty) {
      return const Failure(
        ModelFailure(kind: FailureKind.device, reference: 'script'),
      );
    }
    return Success(script.removeAt(0));
  }
}

void main() {
  group('ModelMetricsWindow.aggregate', () {
    test('charge-counter energy is drop × end voltage (android_monitor)', () {
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0, voltage: 3900),
        androidSnapshot(tNs: _second, charge: 2999500, voltage: 3950),
        androidSnapshot(tNs: 2 * _second, charge: 2999000),
      ]);
      // 1000 µAh × 1e-6 × 3600 × 4.000 V = 14.4 J.
      expect(w.energyJ, closeTo(14.4, 1e-9));
      expect(w.chargeUahStart, 3000000);
      expect(w.chargeUahEnd, 2999000);
      expect(w.nSamples, 3);
      expect(w.durationS, 2);
    });

    test('the current integral is the trapezoid of |I|·V in µA', () {
      final calibration = ModelCurrentCalibration.fromIdle(<int>[-200000])!;
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0, current: -500000),
        androidSnapshot(tNs: _second, current: -500000),
        androidSnapshot(tNs: 3 * _second, current: -1000000),
      ], calibration: calibration);
      // 2 W for 1 s, then (2 + 4) / 2 W for 2 s = 2 + 6 = 8 J.
      expect(w.energyJCurrentIntegral, closeTo(8, 1e-9));
      expect(w.coveredS, 3);
      expect(w.meanPowerW, closeTo(8 / 3, 1e-9));
      expect(w.meanCurrentA, closeTo((0.5 + 0.5 + 1) / 3, 1e-9));
    });

    test('a phone reporting mA is read in mA', () {
      final calibration = ModelCurrentCalibration.fromIdle(<int>[300, 320])!;
      expect(calibration.unit, 'mA');
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0, current: 500),
        androidSnapshot(tNs: _second, current: 500),
      ], calibration: calibration);
      expect(w.energyJCurrentIntegral, closeTo(2, 1e-9));
    });

    test('no calibration, no current integral', () {
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0),
        androidSnapshot(tNs: _second),
      ]);
      expect(w.energyJCurrentIntegral, isNull);
      expect(w.coveredS, 0);
    });

    test('peaks, starts and ends; a sample out of order is dropped', () {
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 10, rssKb: 1024 * 100, capacity: 81),
        androidSnapshot(tNs: 5, rssKb: 1024 * 999),
        androidSnapshot(tNs: 20, rssKb: 1024 * 300, thermal: 2),
      ]);
      expect(w.nSamples, 2);
      expect(w.peakRssMb, 300);
      expect(w.thermalStart, 0);
      expect(w.thermalEnd, 2);
      expect(w.batteryPctStart, 81);
      expect(w.batteryPctEnd, 80);
      expect(w.usbPowered, isFalse);
      expect(w.batteryTempCStart, 31.2);
    });

    test('iOS: battery and thermal deltas, no energy', () {
      ModelMetricsSnapshot ios(int t, double level, int thermal) =>
          ModelMetricsSnapshot(
            tNs: t,
            raw: <String, Object?>{
              't_ns': t,
              'battery_level': level,
              'battery_state': 1,
              'thermal_state': thermal,
              'low_power_mode': false,
              'phys_footprint_b': 200 * 1024 * 1024,
              'footprint_peak_b': 900 * 1024 * 1024,
            },
          );
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        ios(0, 0.8, 0),
        ios(_second, 0.79, 1),
      ]);
      expect(w.batteryPctStart, 80);
      expect(w.batteryPctEnd, 79);
      expect(w.thermalStart, 0);
      expect(w.thermalEnd, 1);
      // Sampled phys_footprint, not the process-lifetime footprint peak;
      // rss_anon_mb carries it too, as the cross-platform column.
      expect(w.peakRssMb, 200);
      expect(w.rssAnonMb, 200);
      expect(w.energyJ, isNull);
      expect(w.energyJCurrentIntegral, isNull);
      expect(w.lowPowerMode, isFalse);
      expect(w.usbPowered, isFalse);
    });

    test('the peak is the window own: a lifetime high-water mark from an '
        'earlier, larger model is ignored', () {
      // VmHWM is 3 GB from a model loaded before; this item never went
      // above 900 MB.
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0, rssKb: 1024 * 800, hwmKb: 1024 * 3000),
        androidSnapshot(tNs: _second, rssKb: 1024 * 900, hwmKb: 1024 * 3000),
      ]);
      expect(w.peakRssMb, 900);
      expect(w.rssAnonMb, closeTo(300000 / 1024, 0.1));
    });

    test('charge-sign current is not energy; charger samples are counted', () {
      final calibration = ModelCurrentCalibration.fromIdle(<int>[-200000])!;
      final w = ModelMetricsWindow.aggregate(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0, current: -500000),
        androidSnapshot(tNs: _second, current: -500000),
        // A charger is plugged in: the current flips to the charge sign.
        androidSnapshot(tNs: 2 * _second, current: 700000, plugged: 2),
        androidSnapshot(tNs: 3 * _second, current: 700000, plugged: 2),
      ], calibration: calibration);
      // Only the first pair (2 W for 1 s) is integrated; abs() would have
      // added the charging current as load.
      expect(w.energyJCurrentIntegral, closeTo(2, 1e-9));
      expect(w.coveredS, 1);
      expect(w.meanCurrentA, closeTo(0.5, 1e-9));
      expect(w.chargingSamples, 2);
      expect(w.usbPowered, isTrue);
      expect(ModelMetricsWindow.fromJson(w.toJson()), Success(w));
    });

    test('no samples is the empty window', () {
      expect(
        ModelMetricsWindow.aggregate(const <ModelMetricsSnapshot>[]),
        ModelMetricsWindow.empty,
      );
    });
  });

  group('ServiceMetricsSampler', () {
    late _ScriptedMetrics metrics;
    late ServiceMetricsSampler sampler;

    setUp(() {
      metrics = _ScriptedMetrics();
      sampler = ServiceMetricsSampler(metrics);
      addTearDown(sampler.dispose);
    });

    test('skips a tick while the previous call is in flight', () async {
      metrics
        ..script.addAll(<ModelMetricsSnapshot>[
          androidSnapshot(tNs: 1),
          androidSnapshot(tNs: 2),
        ])
        ..gate = Completer<void>();
      final first = sampler.tick();
      await sampler.tick();
      expect(sampler.skippedTicks, 1);
      metrics.gate!.complete();
      metrics.gate = null;
      await first;
      expect(metrics.snapshots, 1);
      await sampler.tick();
      expect(metrics.snapshots, 2);
      expect(sampler.latest?.tNs, 2);
    });

    test('a window takes its own start and end samples', () async {
      metrics.script.addAll(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 0),
        androidSnapshot(tNs: _second, charge: 2999000),
      ]);
      await sampler.openWindow();
      expect(sampler.isWindowOpen, isTrue);
      final w = await sampler.closeWindow();
      expect(sampler.isWindowOpen, isFalse);
      expect(w.nSamples, 2);
      expect(w.energyJ, closeTo(14.4, 1e-9));
    });

    test(
      'closing the idle window with calibrate sets the calibration',
      () async {
        metrics.script.addAll(<ModelMetricsSnapshot>[
          androidSnapshot(tNs: 0, current: -250000),
          androidSnapshot(tNs: _second, current: -260000),
          androidSnapshot(tNs: 2 * _second, current: -400),
          androidSnapshot(tNs: 3 * _second, current: -400),
        ]);
        await sampler.openWindow();
        await sampler.closeWindow(calibrate: true);
        expect(sampler.calibration?.unit, 'uA');
        expect(sampler.calibration?.dischargeSign, -1);
        // A window that is not a baseline does not recalibrate.
        await sampler.openWindow();
        final w = await sampler.closeWindow();
        expect(sampler.calibration?.unit, 'uA');
        // 400 µA × 4 V for 1 s, rounded to 3 decimals.
        expect(w.energyJCurrentIntegral, closeTo(0.002, 1e-9));
      },
    );

    test('every sample goes to the sink while started', () async {
      final seen = <int>[];
      metrics.script.addAll(<ModelMetricsSnapshot>[
        androidSnapshot(tNs: 7),
        androidSnapshot(tNs: 8),
      ]);
      sampler.start(sink: (s) => seen.add(s.tNs));
      expect(sampler.isRunning, isTrue);
      await sampler.tick();
      await sampler.openWindow();
      sampler.stop();
      expect(sampler.isRunning, isFalse);
      expect(seen, <int>[7, 8]);
    });

    test('a failed sample is counted, not thrown', () async {
      await sampler.tick();
      expect(sampler.failedSamples, 1);
      expect(await sampler.closeWindow(), ModelMetricsWindow.empty);
    });
  });
}
