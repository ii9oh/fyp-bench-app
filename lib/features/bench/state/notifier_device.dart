/// Keeps the Device card current: `deviceInfo` once, `snapshot` every 2 s
/// while no run is active (docs/DESIGN.md §8 card 1).
///
/// During a run the timer stops ([NotifierDevice.pausePolling]) and the run's
/// 500 ms sampler feeds the card through [NotifierDevice.observe], so the
/// channel is never polled twice and the card stays live.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart'
    hide AsyncData, AsyncError, AsyncLoading, AsyncValue;
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/features/bench/models/model_device_info.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';
import 'package:fyp_bench/features/bench/state/state_device.dart';

/// The Device card's state.
final NotifierProvider<NotifierDevice, StateDevice> providerDevice =
    NotifierProvider<NotifierDevice, StateDevice>(NotifierDevice.new);

/// Reads and refreshes the device state.
class NotifierDevice extends Notifier<StateDevice> {
  /// How often the card refreshes while idle.
  // house:allow raw-duration — the Device card's idle refresh, DESIGN.md §8.
  static const Duration refreshInterval = Duration(seconds: 2);

  Timer? _timer;
  bool _inFlight = false;

  @override
  StateDevice build() {
    ref.onDispose(() => _timer?.cancel());
    final scope = ref;
    unawaited(Future<void>.microtask(() => _loadInfo(scope)));
    unawaited(Future<void>.microtask(refresh));
    _startTimer();
    return const StateDevice();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(refreshInterval, (_) => unawaited(refresh()));
  }

  Future<void> _loadInfo(Ref scope) async {
    if (!scope.mounted) return;
    final result = await scope.read(providerServiceDeviceMetrics).deviceInfo();
    if (!scope.mounted) return;
    state = state.copyWith(
      info: switch (result) {
        Success<ModelDeviceInfo>(:final value) => AsyncReady(
          value,
          asOf: scope.read(providerClock)(),
        ),
        Failure<ModelDeviceInfo>(:final failure) => AsyncFailed(
          failure,
          previous: state.info.valueOrNull,
        ),
      },
    );
  }

  /// Reads `deviceInfo` again.
  Future<void> retryInfo() => _loadInfo(ref);

  /// Takes one snapshot, unless one is already in flight.
  Future<void> refresh() async {
    if (_inFlight || !ref.mounted) return;
    _inFlight = true;
    final scope = ref;
    try {
      final result = await scope.read(providerServiceDeviceMetrics).snapshot();
      if (!scope.mounted) return;
      switch (result) {
        case Success<ModelMetricsSnapshot>(:final value):
          observe(value);
        case Failure<ModelMetricsSnapshot>(:final failure):
          state = state.copyWith(
            metrics: AsyncFailed(
              failure,
              previous: state.metrics.valueOrNull,
            ),
          );
      }
    } finally {
      _inFlight = false;
    }
  }

  /// Shows [snapshot] as the latest reading.
  void observe(ModelMetricsSnapshot snapshot) {
    if (!ref.mounted) return;
    state = state.copyWith(
      metrics: AsyncReady(snapshot, asOf: ref.read(providerClock)()),
    );
  }

  /// Stops the 2 s refresh (a run's sampler takes over).
  void pausePolling() {
    _timer?.cancel();
    _timer = null;
    if (ref.mounted) state = state.copyWith(isPolling: false);
  }

  /// Restarts the 2 s refresh.
  void resumePolling() {
    if (!ref.mounted) return;
    _startTimer();
    state = state.copyWith(isPolling: true);
    unawaited(refresh());
  }
}
