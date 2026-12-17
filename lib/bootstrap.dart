/// Start-up: bind Flutter, route framework errors to the log, read the
/// compile-time configuration, then `runApp` under a `ProviderScope`.
///
/// Copied in shape from Nuvai-CRM-App `apps/mobile/lib/bootstrap.dart`
/// (docs/research/03-real-code.md §4). Anything that has to exist before the
/// first frame and cannot be built inside a provider (the engine library, the
/// device-metrics channel, the files directory) is created here and handed in
/// through [bootstrapOverrides], so tests replace exactly the same seams.
library;

import 'dart:async';
import 'dart:developer';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:fyp_bench/app/app_fyp_bench.dart';
import 'package:fyp_bench/core/config/model_config.dart';
import 'package:fyp_bench/core/ffi/service_engine.dart';

/// The provider overrides `bootstrap()` installs.
///
/// The configuration and the FFI engine. `providerServiceEngine` throws
/// until it is overridden, so only `bootstrap()` (or a test's Fake) can
/// reach the native library. The worker isolate is spawned on first use.
/// The device-metrics channel, the file store and the uploader need no
/// override: their providers build the platform implementations.
Future<List<Override>> bootstrapOverrides(ModelConfig config) async =>
    <Override>[
      providerConfig.overrideWithValue(config),
      providerServiceEngine.overrideWithValue(ServiceEngineFfi()),
    ];

/// Starts the app.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // `avoid_print` is an error here; `log` goes to the platform log (logcat,
  // the Xcode console) rather than stdout.
  FlutterError.onError = (details) {
    log(
      details.exceptionAsString(),
      name: 'fyp_bench',
      stackTrace: details.stack,
    );
  };

  const config = ModelConfig.fromEnvironment();
  final overrides = await bootstrapOverrides(config);

  runApp(ProviderScope(overrides: overrides, child: const AppFypBench()));
}
