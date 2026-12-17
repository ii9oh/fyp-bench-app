/// How to read Android's `CURRENT_NOW` on this phone: its unit and its sign
/// (docs/DESIGN.md §7, docs/research/07-device-apis.md).
///
/// AOSP documents microamperes, negative while discharging; vendors ship
/// milliamperes and the opposite sign. So the idle baseline before each job,
/// taken unplugged, decides: the unit is µA when |median idle| ≥ 10000, else
/// mA; the discharge sign is the median's sign. Both are written to the
/// `.meta.json` so Python can check them.
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_json.dart';
import 'package:meta/meta.dart';

/// A current-reading calibration.
@immutable
final class ModelCurrentCalibration {
  /// Creates a calibration.
  const ModelCurrentCalibration({
    required this.microampsPerUnit,
    required this.dischargeSign,
    required this.medianRaw,
    required this.nSamples,
  });

  factory ModelCurrentCalibration._parse(Object? json) {
    const ref = 'ModelCurrentCalibration';
    final map = jsonObject(json, ref);
    final unit = jsonString(map, 'unit', ref);
    final sign = jsonInt(map, 'discharge_sign', ref);
    if ((unit != 'uA' && unit != 'mA') || (sign != 1 && sign != -1)) {
      throw const FormatException(ref);
    }
    return ModelCurrentCalibration(
      microampsPerUnit: unit == 'uA' ? 1 : 1000,
      dischargeSign: sign,
      medianRaw: jsonInt(map, 'median_raw', ref),
      nSamples: jsonInt(map, 'n_samples', ref),
    );
  }

  /// Parses the `.meta.json` shape. Never throws.
  static ResultOf<ModelCurrentCalibration> fromJson(Object? json) {
    try {
      return Success(ModelCurrentCalibration._parse(json));
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.format, reference: e.message),
      );
    }
  }

  /// The threshold on |median idle| between a µA and a mA reading.
  static const int microampThreshold = 10000;

  /// Calibrates from unplugged idle readings, or null when there are none
  /// (iOS, or a phone that does not report current) or they are all zero.
  static ModelCurrentCalibration? fromIdle(Iterable<int> raws) {
    final sorted = raws.toList()..sort();
    if (sorted.isEmpty) return null;
    final median = sorted[sorted.length ~/ 2];
    if (median == 0) return null;
    return ModelCurrentCalibration(
      microampsPerUnit: median.abs() >= microampThreshold ? 1 : 1000,
      dischargeSign: median < 0 ? -1 : 1,
      medianRaw: median,
      nSamples: sorted.length,
    );
  }

  /// 1 when the phone reports µA, 1000 when it reports mA.
  final int microampsPerUnit;

  /// −1 when discharge reads negative (AOSP), +1 when positive.
  final int dischargeSign;

  /// The median idle reading the decision was made from.
  final int medianRaw;

  /// How many idle readings there were.
  final int nSamples;

  /// `uA` or `mA`.
  String get unit => microampsPerUnit == 1 ? 'uA' : 'mA';

  /// |I| in amperes for a raw discharge reading, or null for a reading with
  /// the charge sign: current flowing **into** the battery is not energy the
  /// phone spent, and folding it in with `abs()` would count a charger as
  /// load.
  double? amps(int raw) {
    if (raw != 0 && raw.sign != dischargeSign) return null;
    return raw.abs() * microampsPerUnit / 1e6;
  }

  /// The `.meta.json` shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'unit': unit,
    'discharge_sign': dischargeSign,
    'median_raw': medianRaw,
    'n_samples': nSamples,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelCurrentCalibration &&
          other.microampsPerUnit == microampsPerUnit &&
          other.dischargeSign == dischargeSign &&
          other.medianRaw == medianRaw &&
          other.nSamples == nSamples;

  @override
  int get hashCode =>
      Object.hash(microampsPerUnit, dischargeSign, medianRaw, nSamples);

  @override
  String toString() =>
      'ModelCurrentCalibration($unit, sign $dischargeSign, '
      'median $medianRaw of $nSamples)';
}
