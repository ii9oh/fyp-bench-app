/// What the phone is: the `deviceInfo` reply of the `fyp_bench/device_metrics`
/// channel (docs/DESIGN.md §7). Read once per run and written into every
/// row (`platform`, `device`, `os_version`) and the `.meta.json` sidecar.
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:meta/meta.dart';

/// The device description.
@immutable
final class ModelDeviceInfo {
  /// Creates a description.
  const ModelDeviceInfo({
    required this.platform,
    required this.model,
    required this.osVersion,
    this.manufacturer,
    this.soc,
    this.totalRamB,
    this.cpuCores,
  });

  factory ModelDeviceInfo._parse(Object? json) {
    const ref = 'ModelDeviceInfo';
    final map = jsonObject(json, ref);
    final platform = jsonString(map, 'platform', ref);
    if (platform != 'android' && platform != 'ios') {
      throw const FormatException('$ref.platform');
    }
    return ModelDeviceInfo(
      platform: platform,
      model: jsonString(map, 'model', ref),
      osVersion: jsonString(map, 'os_version', ref, allowEmpty: true),
      manufacturer: jsonStringOrNull(map, 'manufacturer', ref),
      soc: jsonStringOrNull(map, 'soc', ref),
      totalRamB: jsonIntOrNull(map, 'total_ram_b', ref),
      cpuCores: jsonIntOrNull(map, 'cpu_cores', ref),
    );
  }

  /// Parses the channel reply. Never throws.
  static ResultOf<ModelDeviceInfo> fromJson(Object? json) {
    try {
      return Success(ModelDeviceInfo._parse(json));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// `android` or `ios`: the row's `platform` and the key into the plan's
  /// `platform_engine_args`.
  final String platform;

  /// `Build.MODEL` or `hw.machine`: the row's `device`.
  final String model;

  /// The OS version: the row's `os_version`.
  final String osVersion;

  /// `Build.MANUFACTURER` (Apple on iOS).
  final String? manufacturer;

  /// `Build.SOC_MODEL` (Android 12+), or null.
  final String? soc;

  /// Physical memory in bytes.
  final int? totalRamB;

  /// CPU core count.
  final int? cpuCores;

  /// The channel shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'platform': platform,
    'model': model,
    'manufacturer': manufacturer,
    'os_version': osVersion,
    'soc': soc,
    'total_ram_b': totalRamB,
    'cpu_cores': cpuCores,
  };

  /// A copy with the given fields replaced.
  ModelDeviceInfo copyWith({
    String? platform,
    String? model,
    String? osVersion,
    String? manufacturer,
    String? soc,
    int? totalRamB,
    int? cpuCores,
  }) => ModelDeviceInfo(
    platform: platform ?? this.platform,
    model: model ?? this.model,
    osVersion: osVersion ?? this.osVersion,
    manufacturer: manufacturer ?? this.manufacturer,
    soc: soc ?? this.soc,
    totalRamB: totalRamB ?? this.totalRamB,
    cpuCores: cpuCores ?? this.cpuCores,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelDeviceInfo &&
          other.platform == platform &&
          other.model == model &&
          other.osVersion == osVersion &&
          other.manufacturer == manufacturer &&
          other.soc == soc &&
          other.totalRamB == totalRamB &&
          other.cpuCores == cpuCores;

  @override
  int get hashCode => Object.hash(
    platform,
    model,
    osVersion,
    manufacturer,
    soc,
    totalRamB,
    cpuCores,
  );

  @override
  String toString() => 'ModelDeviceInfo($platform, $model, $osVersion)';
}
