/// The Device card's state: what the phone is, and its latest reading
/// (docs/DESIGN.md §8 card 1).
library;

import 'package:flutter/foundation.dart';
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/features/bench/models/model_device_info.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';

/// The device state.
@immutable
class StateDevice {
  /// Creates the state; both regions start loading.
  const StateDevice({
    this.info = const AsyncLoading<ModelDeviceInfo>(),
    this.metrics = const AsyncLoading<ModelMetricsSnapshot>(),
    this.isPolling = true,
  });

  /// `deviceInfo`, read once.
  final ModelAsync<ModelDeviceInfo> info;

  /// The latest `snapshot`: polled every 2 s while idle, fed by the run's
  /// sampler while a run is active.
  final ModelAsync<ModelMetricsSnapshot> metrics;

  /// Whether the 2 s refresh timer is running (false during a run).
  final bool isPolling;

  /// A copy with the given fields replaced.
  StateDevice copyWith({
    ModelAsync<ModelDeviceInfo>? info,
    ModelAsync<ModelMetricsSnapshot>? metrics,
    bool? isPolling,
  }) => StateDevice(
    info: info ?? this.info,
    metrics: metrics ?? this.metrics,
    isPolling: isPolling ?? this.isPolling,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StateDevice &&
          other.info == info &&
          other.metrics == metrics &&
          other.isPolling == isPolling;

  @override
  int get hashCode => Object.hash(info, metrics, isPolling);

  @override
  String toString() => 'StateDevice($info, $metrics, polling: $isPolling)';
}
