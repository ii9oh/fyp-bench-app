/// What a repository or service returns instead of throwing.
///
/// Copied in shape from Nuvai-CRM-App `packages/models/lib/src/state/
/// result_of.dart` and `model_failure.dart` (docs/research/03-real-code.md §5),
/// with the failure taxonomy cut down to the seven ways an offline benchmark
/// runner can fail (docs/DESIGN.md §4).
///
/// The rule it carries: **a repo or service method returns a result and never
/// throws.** Its body runs inside a guard that maps typed exceptions to a
/// [ModelFailure]; no bare `catch (e) {}`, no `rethrow`. The failure branch
/// carries a [ModelFailure] and nothing looser, so a `FileSystemException` or a
/// native error string never reaches the render tree.
///
/// Sealed, so a `switch` over it is exhaustive without a `default`, and the
/// compiler is what notices when a third branch is added. Plain Dart: no
/// Flutter import, so models and repos can use it in an isolate.
library;

import 'package:meta/meta.dart';

/// The seven ways something in FYP Bench can fail.
///
/// Each one is a different thing to tell the person holding the phone, which
/// is the test for whether a kind deserves to exist.
enum FailureKind {
  /// The llama.cpp engine refused: a model failed to load, a chat request came
  /// back with a non-200 status, or the native call reported an error.
  engine,

  /// The file system: a missing plan, an unreadable requests file, a results
  /// file that could not be appended or flushed.
  io,

  /// A file was read but its contents were not what the contract says
  /// (docs/DESIGN.md §6): bad JSON, a missing key, a wrong type.
  format,

  /// The upload to the Mac's receiver failed: refused connection, timeout, or
  /// a non-201 reply (docs/DESIGN.md D13).
  http,

  /// The device-metrics channel or a measurement guard refused, for example
  /// starting while charging without test mode (docs/DESIGN.md D16).
  device,

  /// The person pressed Stop. Not an error to apologise for, but a branch the
  /// caller has to handle, so it is a kind rather than a null.
  cancelled,

  /// Anything else. Always carries a [ModelFailure.reference] so it can be
  /// traced, because it is the one kind that cannot honestly say why.
  unknown,
}

/// A failure the interface can render: what kind, where, and optionally the
/// underlying message for the log.
@immutable
final class ModelFailure {
  /// Creates a failure of [kind] at [reference].
  const ModelFailure({
    required this.kind,
    required this.reference,
    this.message,
  });

  /// Which of the seven kinds this is. The interface picks its words from
  /// this, never from [message].
  final FailureKind kind;

  /// Where it happened, as a stable code-side address such as
  /// `ModelPlan.jobs[2].file` or `RepoBench.appendRow`. Shown small under the
  /// error so a screenshot of the phone is enough to find the line.
  final String reference;

  /// The underlying exception or engine message, for the log and the
  /// `.meta.json` sidecar. Never rendered as the headline: it is English,
  /// unlocalised, and written for a developer.
  final String? message;

  /// Whether retrying the same action could reasonably succeed.
  ///
  /// A cancellation is the person's own choice, so offering to retry it would
  /// be offering to undo what they just did.
  bool get isRetryable => kind != FailureKind.cancelled;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelFailure &&
          other.kind == kind &&
          other.reference == reference &&
          other.message == message;

  @override
  int get hashCode => Object.hash(kind, reference, message);

  @override
  String toString() =>
      'ModelFailure(${kind.name}, $reference'
      '${message == null ? '' : ', $message'})';
}

/// The outcome of a repository or service call: a value, or a failure the
/// interface can render.
@immutable
sealed class ResultOf<T> {
  /// Creates a result.
  const ResultOf();

  /// The value, or null where this is a [Failure].
  ///
  /// For call sites that genuinely do not care why something failed. Anything
  /// the person will see about the failure is read from the [Failure] branch
  /// by name.
  T? get valueOrNull => switch (this) {
    Success<T>(:final value) => value,
    Failure<T>() => null,
  };

  /// Whether this is a [Success].
  bool get isSuccess => this is Success<T>;
}

/// It worked, and here is what came back.
final class Success<T> extends ResultOf<T> {
  /// Creates a success carrying [value].
  const Success(this.value);

  /// What came back. `void` where the call has no result.
  final T value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Success<T> && other.value == value;

  @override
  int get hashCode => Object.hash(Success<T>, value);

  @override
  String toString() => 'Success($value)';
}

/// It did not work, and here is what to render.
final class Failure<T> extends ResultOf<T> {
  /// Creates a failure carrying [failure].
  const Failure(this.failure);

  /// Why, in the taxonomy the interface renders from.
  final ModelFailure failure;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Failure<T> && other.failure == failure;

  @override
  int get hashCode => Object.hash(Failure<T>, failure);

  @override
  String toString() => 'Failure(${failure.kind.name})';
}
