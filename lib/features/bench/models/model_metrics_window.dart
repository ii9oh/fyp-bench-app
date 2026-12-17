/// The metrics of one window (an item, the idle baseline, a warm-up),
/// aggregated from the snapshots taken inside it (docs/DESIGN.md §6.2, §7).
///
/// [ModelMetricsWindow.aggregate] is pure, so the energy maths is tested
/// without a channel:
///
/// * **`energy_j`** (Android) is the charge-counter drop × the end voltage,
///   exactly as HARNESS `bench/android_monitor.py` computes it, so app rows
///   compare with the earlier tethered rows.
/// * **`energy_j_current_integral`** (Android) is the trapezoid integral of
///   |I|·V over native `t_ns`, with I read through the idle
///   [ModelCurrentCalibration]. Pairs with a missing reading, or a reading
///   with the charge sign, are skipped and [ModelMetricsWindow.coveredS] says
///   how much of the window was covered.
/// * iOS has neither; its battery deltas are `battery_pct_start/end`.
///
/// **Memory is sampled, never the process high-water mark.** Android VmHWM
/// and iOS `ledger_phys_footprint_peak` only grow for the life of the
/// process and cannot be reset per item, so after a larger model they
/// would carry its peak into every later row. `peak_rss_mb` is therefore
/// the highest *sampled* current memory in the window: Android VmRSS (which
/// counts the mmapped GGUF pages) or iOS `phys_footprint` (which does not).
/// `rss_anon_mb` is the comparable column across platforms: Android RssAnon,
/// and on iOS the window's peak `phys_footprint`, which likewise leaves the
/// clean mmapped weights out. The `.meta.json` names the metric
/// (`memory_metric`).
///
/// A snapshot whose `t_ns` is not after the previous one is dropped: the
/// sampler's tick and a boundary sample can race.
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:fyp_bench/features/bench/models/model_current_calibration.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';
import 'package:meta/meta.dart';

/// Volts from the Android battery voltage, which is documented in mV; a
/// value above 100000 can only be µV and is read as such.
double voltsFromMv(int raw) => raw > 100000 ? raw / 1e6 : raw / 1e3;

/// An aggregated metrics window.
@immutable
final class ModelMetricsWindow {
  /// Creates a window. Prefer [ModelMetricsWindow.aggregate].
  const ModelMetricsWindow({
    required this.nSamples,
    this.durationS = 0,
    this.peakRssMb,
    this.rssAnonMb,
    this.energyJ,
    this.energyJCurrentIntegral,
    this.coveredS = 0,
    this.chargeUahStart,
    this.chargeUahEnd,
    this.thermalStart,
    this.thermalEnd,
    this.batteryPctStart,
    this.batteryPctEnd,
    this.batteryTempCStart,
    this.batteryTempCEnd,
    this.lowPowerMode,
    this.usbPowered,
    this.meanCurrentA,
    this.meanPowerW,
    this.meanBatteryTempC,
    this.currentRawMedian,
    this.chargingSamples = 0,
  });

  factory ModelMetricsWindow._parse(Object? json) {
    const ref = 'ModelMetricsWindow';
    final map = jsonObject(json, ref);
    return ModelMetricsWindow(
      nSamples: jsonInt(map, 'n_samples', ref),
      durationS: jsonDoubleOrNull(map, 'duration_s', ref) ?? 0,
      peakRssMb: jsonDoubleOrNull(map, 'peak_rss_mb', ref),
      rssAnonMb: jsonDoubleOrNull(map, 'rss_anon_mb', ref),
      energyJ: jsonDoubleOrNull(map, 'energy_j', ref),
      energyJCurrentIntegral: jsonDoubleOrNull(
        map,
        'energy_j_current_integral',
        ref,
      ),
      coveredS: jsonDoubleOrNull(map, 'covered_s', ref) ?? 0,
      chargeUahStart: jsonIntOrNull(map, 'charge_uah_start', ref),
      chargeUahEnd: jsonIntOrNull(map, 'charge_uah_end', ref),
      thermalStart: jsonIntOrNull(map, 'thermal_start', ref),
      thermalEnd: jsonIntOrNull(map, 'thermal_end', ref),
      batteryPctStart: jsonIntOrNull(map, 'battery_pct_start', ref),
      batteryPctEnd: jsonIntOrNull(map, 'battery_pct_end', ref),
      batteryTempCStart: jsonDoubleOrNull(map, 'battery_temp_c_start', ref),
      batteryTempCEnd: jsonDoubleOrNull(map, 'battery_temp_c_end', ref),
      lowPowerMode: jsonBoolOrNull(map, 'low_power_mode', ref),
      usbPowered: jsonBoolOrNull(map, 'usb_powered', ref),
      meanCurrentA: jsonDoubleOrNull(map, 'mean_current_a', ref),
      meanPowerW: jsonDoubleOrNull(map, 'mean_power_w', ref),
      meanBatteryTempC: jsonDoubleOrNull(map, 'mean_battery_temp_c', ref),
      currentRawMedian: jsonIntOrNull(map, 'current_raw_median', ref),
      chargingSamples: jsonIntOrNull(map, 'charging_samples', ref) ?? 0,
    );
  }

  /// Aggregates [samples] (in the order taken), reading current through
  /// [calibration] when there is one.
  factory ModelMetricsWindow.aggregate(
    List<ModelMetricsSnapshot> samples, {
    ModelCurrentCalibration? calibration,
  }) {
    final kept = <ModelMetricsSnapshot>[];
    for (final s in samples) {
      if (kept.isEmpty || s.tNs > kept.last.tNs) kept.add(s);
    }
    if (kept.isEmpty) return empty;
    final first = kept.first;
    final last = kept.last;

    int? maxOf(Iterable<int?> values) {
      int? best;
      for (final v in values) {
        if (v != null && (best == null || v > best)) best = v;
      }
      return best;
    }

    double? mb(int? bytes) =>
        bytes == null ? null : roundTo(bytes / (1024 * 1024), 1);

    final peakBytes = maxOf(kept.map((s) => s.memoryBytes));
    final anonKb = maxOf(kept.map((s) => s.rssAnonKb));
    final footprintBytes = maxOf(kept.map((s) => s.physFootprintB));

    // android_monitor.py: drop_uah * 1e-6 * 3600 * voltage_mv * 1e-3.
    double? energyJ;
    final chargeStart = first.chargeCounterUah;
    final chargeEnd = last.chargeCounterUah;
    final voltageEnd = last.voltageMv;
    if (chargeStart != null && chargeEnd != null && voltageEnd != null) {
      energyJ = roundTo(
        (chargeStart - chargeEnd) * 1e-6 * 3600 * voltsFromMv(voltageEnd),
        3,
      );
    }

    double? watts(ModelMetricsSnapshot s) {
      final raw = s.currentNowRaw;
      final mv = s.voltageMv;
      if (calibration == null || raw == null || mv == null) return null;
      final amps = calibration.amps(raw);
      return amps == null ? null : amps * voltsFromMv(mv);
    }

    var integral = 0.0;
    var covered = 0.0;
    for (var i = 1; i < kept.length; i++) {
      final p0 = watts(kept[i - 1]);
      final p1 = watts(kept[i]);
      if (p0 == null || p1 == null) continue;
      final dt = (kept[i].tNs - kept[i - 1].tNs) / 1e9;
      integral += (p0 + p1) / 2 * dt;
      covered += dt;
    }

    final currents = <int>[
      for (final s in kept)
        if (s.currentNowRaw case final int raw) raw,
    ];
    final discharge = <double>[
      if (calibration != null)
        for (final raw in currents)
          if (calibration.amps(raw) case final double a) a,
    ];
    final sortedCurrents = [...currents]..sort();
    final temps = <double>[
      for (final s in kept)
        if (s.batteryTempC case final double t) t,
    ];
    double? mean(Iterable<double> values) =>
        values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;

    return ModelMetricsWindow(
      nSamples: kept.length,
      durationS: (last.tNs - first.tNs) / 1e9,
      peakRssMb: mb(peakBytes),
      rssAnonMb: anonKb != null
          ? roundTo(anonKb / 1024, 1)
          : mb(footprintBytes),
      energyJ: energyJ,
      energyJCurrentIntegral: covered > 0 ? roundTo(integral, 3) : null,
      coveredS: covered,
      chargeUahStart: chargeStart,
      chargeUahEnd: chargeEnd,
      thermalStart: first.thermalRaw,
      thermalEnd: last.thermalRaw,
      batteryPctStart: first.batteryPct,
      batteryPctEnd: last.batteryPct,
      batteryTempCStart: first.batteryTempC,
      batteryTempCEnd: last.batteryTempC,
      lowPowerMode: last.lowPowerMode,
      usbPowered: last.isCharging,
      meanCurrentA: mean(discharge),
      meanPowerW: covered > 0 ? integral / covered : null,
      meanBatteryTempC: mean(temps),
      currentRawMedian: sortedCurrents.isEmpty
          ? null
          : sortedCurrents[sortedCurrents.length ~/ 2],
      chargingSamples: kept.where((s) => s.isCharging ?? false).length,
    );
  }

  /// Parses the [toJson] shape (the `.meta.json` idle baseline). Never
  /// throws.
  static ResultOf<ModelMetricsWindow> fromJson(Object? json) {
    try {
      return Success(ModelMetricsWindow._parse(json));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// A window with no samples: every monitor field null, `n_samples` 0.
  static const ModelMetricsWindow empty = ModelMetricsWindow(nSamples: 0);

  /// How many snapshots were aggregated.
  final int nSamples;

  /// Seconds from the first to the last snapshot.
  final double durationS;

  /// The highest sampled memory in the window, MiB: Android VmRSS (mmapped
  /// weights included), iOS `phys_footprint` (excluded). See the library
  /// doc.
  final double? peakRssMb;

  /// The highest sampled anonymous memory, MiB: Android RssAnon, iOS
  /// `phys_footprint`. Comparable across platforms.
  final double? rssAnonMb;

  /// Charge-counter energy, J (Android).
  final double? energyJ;

  /// Current-integral energy, J (Android, calibrated).
  final double? energyJCurrentIntegral;

  /// Seconds of the window the current integral covers.
  final double coveredS;

  /// Charge counter at the start, µAh (Android).
  final int? chargeUahStart;

  /// Charge counter at the end, µAh (Android).
  final int? chargeUahEnd;

  /// The platform's thermal number at the start.
  final int? thermalStart;

  /// The platform's thermal number at the end.
  final int? thermalEnd;

  /// Battery percent at the start.
  final int? batteryPctStart;

  /// Battery percent at the end.
  final int? batteryPctEnd;

  /// Battery temperature at the start, °C (Android).
  final double? batteryTempCStart;

  /// Battery temperature at the end, °C (Android).
  final double? batteryTempCEnd;

  /// Low Power Mode at the end (iOS).
  final bool? lowPowerMode;

  /// A charger was connected at the end.
  final bool? usbPowered;

  /// Mean |I|, A (Android, calibrated). The idle baseline's current.
  final double? meanCurrentA;

  /// Mean power over the covered seconds, W. The idle baseline's power.
  final double? meanPowerW;

  /// Mean battery temperature, °C (Android).
  final double? meanBatteryTempC;

  /// Median raw `CURRENT_NOW`: what an idle window calibrates from.
  final int? currentRawMedian;

  /// Snapshots in the window that saw a charger connected. A row whose
  /// window has any is marked `charging` in its notes.
  final int chargingSamples;

  /// The monitor fields of a results row, in docs/DESIGN.md §6.2 order.
  Map<String, Object?> toRowFields() => <String, Object?>{
    'peak_rss_mb': peakRssMb,
    'rss_anon_mb': rssAnonMb,
    'energy_j': energyJ,
    'energy_j_current_integral': energyJCurrentIntegral,
    'charge_uah_start': chargeUahStart,
    'charge_uah_end': chargeUahEnd,
    'thermal_start': thermalStart,
    'thermal_end': thermalEnd,
    'battery_pct_start': batteryPctStart,
    'battery_pct_end': batteryPctEnd,
    'battery_temp_c_start': batteryTempCStart,
    'battery_temp_c_end': batteryTempCEnd,
    'low_power_mode': lowPowerMode,
    'usb_powered': usbPowered,
    'n_samples': nSamples,
  };

  /// Every field: the row fields plus the window's duration and means.
  Map<String, Object?> toJson() => <String, Object?>{
    ...toRowFields(),
    'duration_s': durationS,
    'covered_s': coveredS,
    'mean_current_a': meanCurrentA,
    'mean_power_w': meanPowerW,
    'mean_battery_temp_c': meanBatteryTempC,
    'current_raw_median': currentRawMedian,
    'charging_samples': chargingSamples,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelMetricsWindow && jsonEquals(other.toJson(), toJson());

  @override
  int get hashCode => jsonHash(toJson());

  @override
  String toString() =>
      'ModelMetricsWindow($nSamples samples, ${durationS}s, '
      'energy $energyJ / $energyJCurrentIntegral J)';
}
