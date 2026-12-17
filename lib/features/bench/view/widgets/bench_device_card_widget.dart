/// Card 1, Device: the phone, its OS, battery and charging, thermal state
/// and the app's memory now (docs/DESIGN.md §8). Refreshed every 2 s while
/// idle by `NotifierDevice`, and by the run's sampler during a run.
///
/// Both regions go through `DefaultAsyncView`, so every `ModelAsync` branch
/// is drawn on purpose: a first read shows a skeleton, a failed one says why
/// with a retry, and a refresh that fails keeps the last reading under a
/// banner. "Not reported on this device" is kept for a value the platform
/// does not send, never for a value that has not been read yet.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    hide AsyncData, AsyncError, AsyncLoading, AsyncValue;
import 'package:fyp_bench/core/components/default_card.dart';
import 'package:fyp_bench/core/components/default_fact_row.dart';
import 'package:fyp_bench/core/components/states/default_async_view.dart';
import 'package:fyp_bench/core/components/states/default_empty_state.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/style/bench_tokens.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';
import 'package:fyp_bench/features/bench/models/model_device_info.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';
import 'package:fyp_bench/features/bench/state/notifier_device.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_failure_widget.dart';

/// The Device card.
class BenchDeviceCardWidget extends ConsumerWidget {
  /// Creates the card.
  const BenchDeviceCardWidget({super.key});

  /// The thermal state's colour token.
  static Color thermalColour(BenchColours c, ThermalLevel level) =>
      switch (level) {
        ThermalLevel.nominal => c.thermalNominal,
        ThermalLevel.fair => c.thermalFair,
        ThermalLevel.serious => c.thermalSerious,
        ThermalLevel.critical => c.thermalCritical,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final device = ref.watch(providerDevice);
    final notifier = ref.read(providerDevice.notifier);
    final space = context.space;
    void retryMetrics() => unawaited(notifier.refresh());

    return DefaultCard.titled(
      title: l10n.benchDeviceTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          DefaultAsyncView<ModelDeviceInfo>(
            state: device.info,
            loadingLabel: l10n.commonLoading,
            skeletonLines: 2,
            builder: (context, info) => _InfoRows(info: info),
            emptyBuilder: (context, empty) => DefaultEmptyState.line(
              reason: empty.reason,
              headline: l10n.benchDeviceValueUnavailable,
            ),
            failureBuilder: (context, failed) => BenchFailureWidget.region(
              headline: l10n.benchDeviceErrorHeadline,
              failure: failed.failure,
              onRetry: notifier.retryInfo,
            ),
            failureBannerBuilder: (context, failed) =>
                BenchFailureWidget.banner(
                  headline: l10n.benchDeviceErrorHeadline,
                  failure: failed.failure,
                  onRetry: notifier.retryInfo,
                ),
          ),
          SizedBox(height: space.gapStack),
          DefaultAsyncView<ModelMetricsSnapshot>(
            state: device.metrics,
            loadingLabel: l10n.commonLoading,
            builder: (context, snapshot) => _MetricRows(snapshot: snapshot),
            emptyBuilder: (context, empty) => DefaultEmptyState.line(
              reason: empty.reason,
              headline: l10n.benchDeviceValueUnavailable,
            ),
            failureBuilder: (context, failed) => BenchFailureWidget.region(
              headline: l10n.benchDeviceErrorHeadline,
              failure: failed.failure,
              onRetry: retryMetrics,
            ),
            failureBannerBuilder: (context, failed) =>
                BenchFailureWidget.banner(
                  headline: l10n.benchDeviceErrorHeadline,
                  failure: failed.failure,
                  onRetry: retryMetrics,
                ),
          ),
        ],
      ),
    );
  }
}

class _InfoRows extends StatelessWidget {
  const _InfoRows({required this.info});

  final ModelDeviceInfo info;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DefaultFactRow.plain(
          label: l10n.benchDeviceLabelModel,
          value: info.model,
        ),
        DefaultFactRow.plain(
          label: l10n.benchDeviceLabelOs,
          value: l10n.benchDeviceValueOs(info.platform, info.osVersion),
        ),
      ],
    );
  }
}

class _MetricRows extends StatelessWidget {
  const _MetricRows({required this.snapshot});

  final ModelMetricsSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // A reading exists; a null field is one this platform does not send.
    final unavailable = l10n.benchDeviceValueUnavailable;
    final percent = snapshot.batteryPct;
    final charge = snapshot.charge?.wireValue ?? 'unknown';
    final level = snapshot.thermalLevel;
    final memory = snapshot.memoryBytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DefaultFactRow.plain(
          label: l10n.benchDeviceLabelBattery,
          value: percent == null
              ? unavailable
              : l10n.benchDeviceValueBattery(percent, charge),
        ),
        if (level == null)
          DefaultFactRow.plain(
            label: l10n.benchDeviceLabelThermal,
            value: unavailable,
          )
        else
          DefaultFactRow.indicated(
            label: l10n.benchDeviceLabelThermal,
            value: l10n.benchDeviceValueThermal(level.wireValue),
            indicator: BenchDeviceCardWidget.thermalColour(
              context.colours,
              level,
            ),
          ),
        DefaultFactRow.plain(
          label: l10n.benchDeviceLabelMemory,
          value: memory == null
              ? unavailable
              : l10n.benchDeviceValueMemory(memory ~/ (1024 * 1024)),
        ),
      ],
    );
  }
}
