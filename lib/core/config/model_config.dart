/// What this build knows at compile time, from `--dart-define`.
///
/// **Flavour is configuration, not a file** (the house rule from Nuvai
/// `docs/build/01-workspace.md` §5): one `main.dart`, and the few values that
/// differ between a lab run and a home run arrive as `--dart-define`s.
///
/// Both default to empty. The plan file pushed from the Mac carries
/// `receiver_url` and `receiver_token` (docs/DESIGN.md §6.1), and that is the
/// normal source; these are the fallback when a plan has none, and the
/// Results card's receiver field is prefilled from whichever is set
/// (docs/DESIGN.md §8). Example:
///
/// ```sh
/// flutter run --dart-define=RECEIVER_URL=http://192.168.0.80:8765/upload \
///             --dart-define=RECEIVER_TOKEN=...
/// ```
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The compile-time configuration of this build.
@immutable
class ModelConfig {
  /// Creates a configuration. Prefer [ModelConfig.fromEnvironment].
  const ModelConfig({required this.receiverUrl, required this.receiverToken});

  /// Reads the `--dart-define`s, defaulting to empty.
  const ModelConfig.fromEnvironment()
    : receiverUrl = const String.fromEnvironment('RECEIVER_URL'),
      receiverToken = const String.fromEnvironment('RECEIVER_TOKEN');

  /// The Mac receiver's upload URL (`bench/receive.py`), or empty.
  final String receiverUrl;

  /// The shared secret sent as `X-Bench-Token`, or empty.
  final String receiverToken;

  /// Whether this build carries a receiver URL of its own.
  bool get hasReceiver => receiverUrl.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelConfig &&
          other.receiverUrl == receiverUrl &&
          other.receiverToken == receiverToken;

  @override
  int get hashCode => Object.hash(receiverUrl, receiverToken);

  // The token is a secret; it never goes to a log line.
  @override
  String toString() =>
      'ModelConfig(receiverUrl: $receiverUrl, '
      'receiverToken: ${receiverToken.isEmpty ? 'unset' : 'set'})';
}

/// This build's configuration. `bootstrap()` overrides it with the value it
/// read, so the whole app sees one instance; the default is the same read.
final Provider<ModelConfig> providerConfig = Provider<ModelConfig>(
  (ref) => const ModelConfig.fromEnvironment(),
);
