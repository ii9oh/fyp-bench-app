/// The one entry point.
///
/// No `main_development.dart` / `main_staging.dart`: flavour is configuration
/// (`--dart-define`, see `lib/core/config/model_config.dart`), not a file
/// (ADR 0001).
library;

import 'package:fyp_bench/bootstrap.dart';

Future<void> main() => bootstrap();
