/// The 500 ms metrics sampler and its measurement windows (docs/DESIGN.md
/// §7).
///
/// * A `Timer.periodic` polls `snapshot`. `Timer.periodic` does not wait
///   for its callback, so a tick that finds the previous call still in
///   flight is **skipped** (and counted), never queued.
/// * Every sample goes to the sink (the `<run_id>.samples.jsonl` writer) and,
///   while a window is open, into the window.
/// * [ServiceMetricsSampler.openWindow] and
///   [ServiceMetricsSampler.closeWindow] each take a boundary sample of
///   their own, so a 300 ms item still has a start and an end.
/// * Closing the idle-baseline window with `calibrate: true` decides the
///   current unit and sign for the windows after it.
///
/// The engine runs on its own isolate (docs/DESIGN.md D8), so the UI
/// isolate's timer keeps firing while a request decodes.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/features/bench/models/model_current_calibration.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_window.dart';

/// Receives every sample the sampler takes.
typedef SampleSink = void Function(ModelMetricsSnapshot sample);

/// The sampler.
class ServiceMetricsSampler {
  /// Creates a sampler over [metrics], polling every [interval].
  ServiceMetricsSampler(
    this.metrics, {
    // house:allow raw-duration — the sampling period docs/DESIGN.md §7 fixes.
    this.interval = const Duration(milliseconds: 500),
  });

  /// The channel.
  final ServiceDeviceMetrics metrics;

  /// The polling period.
  final Duration interval;

  Timer? _timer;
  SampleSink? _sink;
  bool _inFlight = false;
  List<ModelMetricsSnapshot>? _window;

  /// Ticks skipped because the previous call was still in flight.
  int skippedTicks = 0;

  /// Calls that came back as a failure.
  int failedSamples = 0;

  /// The current-reading calibration from the latest idle baseline.
  ModelCurrentCalibration? calibration;

  /// The most recent sample, from a tick or a boundary.
  ModelMetricsSnapshot? latest;

  /// Whether the timer is running.
  bool get isRunning => _timer != null;

  /// Whether a window is open.
  bool get isWindowOpen => _window != null;

  /// Starts polling, sending every sample to [sink].
  void start({SampleSink? sink}) {
    _sink = sink;
    _timer ??= Timer.periodic(interval, (_) => unawaited(tick()));
  }

  /// Stops polling. An open window stays open.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _sink = null;
  }

  /// One timer tick: a sample, unless the previous one is still in flight.
  @visibleForTesting
  Future<void> tick() async {
    if (_inFlight) {
      skippedTicks++;
      return;
    }
    _inFlight = true;
    try {
      await _sample();
    } finally {
      _inFlight = false;
    }
  }

  Future<void> _sample() async {
    switch (await metrics.snapshot()) {
      case Success(:final value):
        _take(value);
      case Failure():
        failedSamples++;
    }
  }

  void _take(ModelMetricsSnapshot sample) {
    latest = sample;
    _window?.add(sample);
    _sink?.call(sample);
  }

  /// Opens a window and takes its start sample.
  Future<void> openWindow() async {
    _window = <ModelMetricsSnapshot>[];
    await _sample();
  }

  /// Takes the end sample, closes the window and aggregates it. With
  /// [calibrate], the window's currents first become the [calibration] (a
  /// window with no current readings keeps the previous one).
  Future<ModelMetricsWindow> closeWindow({bool calibrate = false}) async {
    if (_window == null) return ModelMetricsWindow.empty;
    await _sample();
    final samples = _window ?? const <ModelMetricsSnapshot>[];
    _window = null;
    if (calibrate) {
      calibration =
          ModelCurrentCalibration.fromIdle(<int>[
            for (final s in samples)
              if (s.currentNowRaw case final int raw) raw,
          ]) ??
          calibration;
    }
    return ModelMetricsWindow.aggregate(samples, calibration: calibration);
  }

  /// Stops everything.
  void dispose() {
    stop();
    _window = null;
  }
}

/// The app's one sampler.
final Provider<ServiceMetricsSampler> providerServiceMetricsSampler =
    Provider<ServiceMetricsSampler>((ref) {
      final sampler = ServiceMetricsSampler(
        ref.watch(providerServiceDeviceMetrics),
      );
      ref.onDispose(sampler.dispose);
      return sampler;
    });
