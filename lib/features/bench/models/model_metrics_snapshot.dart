/// One `snapshot` reply of the `fyp_bench/device_metrics` channel
/// (docs/DESIGN.md §7, D12).
///
/// Native code sends **raw** values and Dart normalises them, so the raw map
/// is kept whole: it is what `<run_id>.samples.jsonl` stores, and Python can
/// redo every normalisation from it. The typed getters read the documented
/// keys and return null for a key the platform does not send (or sends with
/// the wrong type), never a guess.
///
/// Android keys: `t_ns, current_now_raw, charge_counter_uah, capacity_pct,
/// voltage_mv, temp_dc, plugged, thermal_status, thermal_headroom, vm_rss_kb,
/// vm_hwm_kb, rss_anon_kb, rss_file_kb`. iOS keys: `t_ns, battery_level,
/// battery_state, thermal_state, low_power_mode, phys_footprint_b,
/// footprint_peak_b, available_memory_b`.
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:meta/meta.dart';

/// The thermal state, normalised across platforms to iOS's four levels.
enum ThermalLevel {
  /// iOS nominal; Android NONE.
  nominal,

  /// iOS fair; Android LIGHT or MODERATE.
  fair,

  /// iOS serious; Android SEVERE.
  serious,

  /// iOS critical; Android CRITICAL, EMERGENCY or SHUTDOWN.
  critical;

  /// The value the l10n `select` keys on.
  String get wireValue => name;

  /// Android `PowerManager.THERMAL_STATUS_*` (0..6).
  static ThermalLevel? fromAndroid(int? status) => switch (status) {
    null => null,
    0 => nominal,
    1 || 2 => fair,
    3 => serious,
    _ when status >= 4 => critical,
    _ => null,
  };

  /// iOS `ProcessInfo.ThermalState` raw value (0..3).
  static ThermalLevel? fromIos(int? state) => switch (state) {
    0 => nominal,
    1 => fair,
    2 => serious,
    3 => critical,
    _ => null,
  };
}

/// Whether the phone is drawing from the charger, as the l10n `select`
/// names it.
enum BatteryCharge {
  /// Plugged in and charging.
  charging,

  /// Plugged in and full.
  full,

  /// On battery.
  discharging;

  /// The value the l10n `select` keys on.
  String get wireValue => name;
}

/// A metrics snapshot.
@immutable
final class ModelMetricsSnapshot {
  /// Creates a snapshot at native monotonic time [tNs] with the [raw] map.
  const ModelMetricsSnapshot({
    required this.tNs,
    this.raw = const <String, Object?>{},
  });

  factory ModelMetricsSnapshot._parse(Object? json) {
    const ref = 'ModelMetricsSnapshot';
    final map = jsonObject(json, ref);
    return ModelMetricsSnapshot(
      tNs: jsonInt(map, 't_ns', ref),
      raw: Map<String, Object?>.unmodifiable(map),
    );
  }

  /// Parses the channel reply. Never throws.
  static ResultOf<ModelMetricsSnapshot> fromJson(Object? json) {
    try {
      return Success(ModelMetricsSnapshot._parse(json));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// Native monotonic nanoseconds (Android `elapsedRealtimeNanos`, iOS
  /// `CLOCK_UPTIME_RAW`). Only differences mean anything.
  final int tNs;

  /// Every key the platform sent, unmodified.
  final Map<String, Object?> raw;

  int? _int(String key) => asInt(raw[key]);

  double? _double(String key) => switch (raw[key]) {
    final num n => n.toDouble(),
    _ => null,
  };

  /// Android `BATTERY_PROPERTY_CURRENT_NOW`, unit and sign as the vendor
  /// reports them (see `ModelCurrentCalibration`).
  int? get currentNowRaw => _int('current_now_raw');

  /// Android `BATTERY_PROPERTY_CHARGE_COUNTER`, µAh.
  int? get chargeCounterUah => _int('charge_counter_uah');

  /// Android `BATTERY_PROPERTY_CAPACITY`, percent.
  int? get capacityPct => _int('capacity_pct');

  /// Android battery voltage, mV (sticky `ACTION_BATTERY_CHANGED`).
  int? get voltageMv => _int('voltage_mv');

  /// Android battery temperature, tenths of a degree C.
  int? get tempDc => _int('temp_dc');

  /// Android `EXTRA_PLUGGED`: 0 on battery, otherwise the charger kind.
  int? get plugged => _int('plugged');

  /// Android `PowerManager.getCurrentThermalStatus()` (API 29+), 0..6.
  int? get thermalStatus => _int('thermal_status');

  /// Android `getThermalHeadroom(0)` (API 30+).
  double? get thermalHeadroom => _double('thermal_headroom');

  /// Android `/proc/self/status` VmRSS, kB.
  int? get vmRssKb => _int('vm_rss_kb');

  /// Android `/proc/self/status` VmHWM (peak RSS), kB.
  int? get vmHwmKb => _int('vm_hwm_kb');

  /// Android `/proc/self/status` RssAnon, kB.
  int? get rssAnonKb => _int('rss_anon_kb');

  /// Android `/proc/self/status` RssFile, kB.
  int? get rssFileKb => _int('rss_file_kb');

  /// iOS `UIDevice.batteryLevel`, 0..1 (negative when unknown).
  double? get batteryLevel => _double('battery_level');

  /// iOS `UIDevice.batteryState`, as its raw value (0 unknown, 1 unplugged,
  /// 2 charging, 3 full) or its name.
  Object? get batteryState => raw['battery_state'];

  /// iOS `ProcessInfo.thermalState` raw value, 0..3.
  int? get thermalState => _int('thermal_state');

  /// iOS `isLowPowerModeEnabled`.
  bool? get lowPowerMode => switch (raw['low_power_mode']) {
    final bool b => b,
    _ => null,
  };

  /// iOS `task_vm_info.phys_footprint`, bytes.
  int? get physFootprintB => _int('phys_footprint_b');

  /// iOS `task_vm_info.ledger_phys_footprint_peak`, bytes.
  int? get footprintPeakB => _int('footprint_peak_b');

  /// iOS `os_proc_available_memory()`, bytes.
  int? get availableMemoryB => _int('available_memory_b');

  /// The platform's own thermal number (Android status or iOS state): what
  /// the rows' `thermal_start` / `thermal_end` carry.
  int? get thermalRaw => thermalStatus ?? thermalState;

  /// The thermal state on the four-level scale.
  ThermalLevel? get thermalLevel => thermalStatus != null
      ? ThermalLevel.fromAndroid(thermalStatus)
      : ThermalLevel.fromIos(thermalState);

  /// Battery percent: Android capacity, or iOS level × 100.
  int? get batteryPct {
    final capacity = capacityPct;
    if (capacity != null) return capacity;
    final level = batteryLevel;
    if (level == null || level < 0) return null;
    return (level * 100).round();
  }

  /// Charging, full or on battery; null when the platform cannot say.
  BatteryCharge? get charge {
    final plugged = this.plugged;
    if (plugged != null) {
      if (plugged == 0) return BatteryCharge.discharging;
      return capacityPct == 100 ? BatteryCharge.full : BatteryCharge.charging;
    }
    return switch (batteryState) {
      1 || 'unplugged' || 'discharging' => BatteryCharge.discharging,
      2 || 'charging' => BatteryCharge.charging,
      3 || 'full' => BatteryCharge.full,
      _ => null,
    };
  }

  /// Whether a charger is connected; null when unknown.
  bool? get isCharging => switch (charge) {
    null => null,
    BatteryCharge.discharging => false,
    BatteryCharge.charging || BatteryCharge.full => true,
  };

  /// The app's memory now, bytes: Android VmRSS or iOS phys_footprint.
  int? get memoryBytes {
    final rss = vmRssKb;
    return rss != null ? rss * 1024 : physFootprintB;
  }

  /// The app's peak memory so far, bytes: Android VmHWM or iOS footprint
  /// peak.
  int? get peakMemoryBytes {
    final hwm = vmHwmKb;
    return hwm != null ? hwm * 1024 : footprintPeakB;
  }

  /// Battery temperature in °C (Android only).
  double? get batteryTempC {
    final dc = tempDc;
    return dc == null ? null : dc / 10;
  }

  /// The raw map with `t_ns` first, as the samples file stores it.
  Map<String, Object?> toJson() => <String, Object?>{
    't_ns': tNs,
    for (final entry in raw.entries)
      if (entry.key != 't_ns') entry.key: entry.value,
  };

  /// A copy with the given fields replaced.
  ModelMetricsSnapshot copyWith({int? tNs, Map<String, Object?>? raw}) =>
      ModelMetricsSnapshot(tNs: tNs ?? this.tNs, raw: raw ?? this.raw);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelMetricsSnapshot &&
          other.tNs == tNs &&
          jsonEquals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hash(tNs, jsonHash(toJson()));

  @override
  String toString() => 'ModelMetricsSnapshot($tNs)';
}
