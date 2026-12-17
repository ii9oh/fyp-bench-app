/// The four branches of a read, and why a region is empty.
///
/// Copied in shape from Nuvai-CRM-App `packages/models/lib/src/state/
/// model_async.dart` (docs/research/03-real-code.md §4–5). Hand-written,
/// sealed, no codegen (docs/DESIGN.md D10). Matched with Dart 3 patterns, so a
/// missing branch is a compile error rather than a blank card.
///
/// Riverpod ships its own `AsyncValue`/`AsyncLoading`; files that use both
/// import Riverpod with `hide AsyncData, AsyncError, AsyncLoading, AsyncValue`.
///
/// Four rules bind the type:
///
/// 1. **[AsyncEmpty] is a first-class branch**, not [AsyncReady] with a
///    zero-length list. "No plan pushed yet" and "the plan failed to parse"
///    must never render the same.
/// 2. **`previous` exists on both [AsyncLoading] and [AsyncFailed].** A refresh
///    that blanks the card the person was reading is a regression disguised as
///    a loading state.
/// 3. **`asOf` says when the value was read**, so a stale card can say so.
/// 4. **There is no `AsyncIdle`**: see [EmptyReason.awaitingInput].
///
/// Plain Dart (`package:meta` only): no Flutter import.
library;

import 'package:fyp_bench/core/result/result_of.dart';
import 'package:meta/meta.dart';

/// Why a region is empty. Required and positional: there is no default.
///
/// Nuvai has a fifth reason, `filtered`; one screen with no search or filter
/// has nothing to filter, so it is not carried here.
enum EmptyReason {
  /// Nothing has been put here yet: no `plan.json` pushed, no results written.
  /// The action is the way to make one (for the plan, `scripts/app_push.sh`).
  firstRun,

  /// Nothing has been asked for yet: no run started, so there is no current
  /// item. **No action**: a prompt, not a button.
  awaitingInput,

  /// There were some and they are finished, for example every job in the plan
  /// is done. **No action**. Good news, said once.
  completed,

  /// The value cannot exist on this platform or device, for example a battery
  /// current reading on iOS. Not a failure, and creating something will not
  /// fill it.
  unavailable,
}

/// The four branches of a read.
///
/// The subclass names have no `Model` prefix: they are a sealed hierarchy
/// matched by pattern at every call site (`AsyncReady<T>(:final value)`), and
/// the prefix rule is honoured by the base type.
@immutable
sealed class ModelAsync<T> {
  /// Base constructor. Construct one of the four subclasses.
  const ModelAsync();

  /// The value where there is one: [AsyncReady.value], or the retained
  /// `previous` of [AsyncLoading] and [AsyncFailed]. Null otherwise.
  ///
  /// Rule 2 in one getter: a card that renders this keeps its content through
  /// a refresh and through a failure.
  T? get valueOrNull => switch (this) {
    AsyncReady<T>(:final value) => value,
    AsyncLoading<T>(:final previous) => previous,
    AsyncFailed<T>(:final previous) => previous,
    AsyncEmpty<T>() => null,
  };
}

/// A read is in flight.
final class AsyncLoading<T> extends ModelAsync<T> {
  /// Creates the loading branch.
  const AsyncLoading({this.previous, this.since});

  /// The last good value, if this is a refresh rather than a first load.
  /// Non-null means the content stays on screen.
  final T? previous;

  /// When this load started (UTC), supplied by the notifier that issued it.
  final DateTime? since;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AsyncLoading<T> &&
          other.previous == previous &&
          other.since == since;

  @override
  int get hashCode => Object.hash(AsyncLoading<T>, previous, since);

  @override
  String toString() => 'AsyncLoading<$T>(previous: $previous)';
}

/// The read succeeded and there is something.
final class AsyncReady<T> extends ModelAsync<T> {
  /// Creates the ready branch over [value].
  const AsyncReady(this.value, {this.asOf, this.isStale = false});

  /// What came back.
  final T value;

  /// When it was read (UTC).
  final DateTime? asOf;

  /// Whether this value is known to be out of date, for example device
  /// readings kept while the refresh timer is paused during a run. The card
  /// still renders it in full; it is real, only old.
  final bool isStale;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AsyncReady<T> &&
          other.value == value &&
          other.asOf == asOf &&
          other.isStale == isStale;

  @override
  int get hashCode => Object.hash(AsyncReady<T>, value, asOf, isStale);

  @override
  String toString() => 'AsyncReady<$T>($value, isStale: $isStale)';
}

/// The read succeeded and there is nothing. Not a failure.
final class AsyncEmpty<T> extends ModelAsync<T> {
  /// Creates the empty branch for [reason].
  const AsyncEmpty(this.reason, {this.asOf});

  /// Why. Positional and required: there is no default.
  final EmptyReason reason;

  /// When the (empty) answer was read (UTC).
  final DateTime? asOf;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AsyncEmpty<T> && other.reason == reason && other.asOf == asOf;

  @override
  int get hashCode => Object.hash(AsyncEmpty<T>, reason, asOf);

  @override
  String toString() => 'AsyncEmpty<$T>(${reason.name})';
}

/// The read did not succeed.
final class AsyncFailed<T> extends ModelAsync<T> {
  /// Creates the failed branch carrying [failure].
  const AsyncFailed(this.failure, {this.previous});

  /// What went wrong, in the taxonomy the interface renders from.
  final ModelFailure failure;

  /// Content already on screen. **A failure never empties a card**: non-null
  /// means the previous value is rendered with an inline banner above it.
  final T? previous;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AsyncFailed<T> &&
          other.failure == failure &&
          other.previous == previous;

  @override
  int get hashCode => Object.hash(AsyncFailed<T>, failure, previous);

  @override
  String toString() => 'AsyncFailed<$T>(${failure.kind.name})';
}
