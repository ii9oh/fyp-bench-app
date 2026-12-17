/// The one device-metrics channel, `fyp_bench/device_metrics`
/// (docs/DESIGN.md D12, §7): `deviceInfo`, `snapshot`, `setKeepAwake`.
///
/// Kotlin and Swift send raw values with NaN already replaced by null; this
/// service only parses them into the models, so what is measured is what the
/// platform reported. A missing handler (a widget test, a desktop run) or a
/// platform error is a [FailureKind.device] result, never a throw.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/model_device_info.dart';
import 'package:fyp_bench/features/bench/models/model_metrics_snapshot.dart';

/// The device-metrics channel.
class ServiceDeviceMetrics {
  /// Creates the service over [channel].
  const ServiceDeviceMetrics([this.channel = defaultChannel]);

  /// The channel the Kotlin and Swift handlers register.
  static const MethodChannel defaultChannel = MethodChannel(
    'fyp_bench/device_metrics',
  );

  /// The channel.
  final MethodChannel channel;

  Future<ResultOf<Map<String, Object?>>> _map(String method) async {
    try {
      final reply = await channel.invokeMapMethod<String, Object?>(method);
      if (reply == null) {
        return Failure(
          ModelFailure(
            kind: FailureKind.device,
            reference: 'ServiceDeviceMetrics.$method',
            message: 'no reply',
          ),
        );
      }
      return Success(reply);
    } on PlatformException catch (e) {
      return Failure(
        ModelFailure(
          kind: FailureKind.device,
          reference: 'ServiceDeviceMetrics.$method',
          message: '${e.code}: ${e.message}',
        ),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        ModelFailure(
          kind: FailureKind.device,
          reference: 'ServiceDeviceMetrics.$method',
          message: e.message,
        ),
      );
    }
  }

  /// What the phone is.
  Future<ResultOf<ModelDeviceInfo>> deviceInfo() async =>
      switch (await _map('deviceInfo')) {
        Success(:final value) => ModelDeviceInfo.fromJson(value),
        Failure(:final failure) => Failure(failure),
      };

  /// One raw metrics sample.
  Future<ResultOf<ModelMetricsSnapshot>> snapshot() async =>
      switch (await _map('snapshot')) {
        Success(:final value) => ModelMetricsSnapshot.fromJson(value),
        Failure(:final failure) => Failure(failure),
      };

  /// Keeps the screen on (Android `FLAG_KEEP_SCREEN_ON`, iOS
  /// `isIdleTimerDisabled`) while [enabled].
  Future<ResultOf<void>> setKeepAwake({required bool enabled}) async {
    const ref = 'ServiceDeviceMetrics.setKeepAwake';
    try {
      await channel.invokeMethod<void>('setKeepAwake', <String, Object?>{
        'enabled': enabled,
      });
      return const Success<void>(null);
    } on PlatformException catch (e) {
      return Failure(
        ModelFailure(
          kind: FailureKind.device,
          reference: ref,
          message: '${e.code}: ${e.message}',
        ),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        ModelFailure(
          kind: FailureKind.device,
          reference: ref,
          message: e.message,
        ),
      );
    }
  }
}

/// The device-metrics channel.
final Provider<ServiceDeviceMetrics> providerServiceDeviceMetrics =
    Provider<ServiceDeviceMetrics>((ref) => const ServiceDeviceMetrics());
