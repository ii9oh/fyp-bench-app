/// The one place the app asks what time it is.
///
/// Notifiers and repos read `ref.read(providerClock)()` instead of calling
/// `DateTime.now()`, so tests can pin time with
/// `providerClock.overrideWithValue(() => fixed)` and the `run_id`, the row
/// `timestamp` and the ETA maths become deterministic. Always UTC, because the
/// `run_id` is UTC (docs/DESIGN.md §6.2) and the Mac compares timestamps across
/// phones in different time zones.
///
/// Durations of a measurement are not taken from here: wall time can jump
/// (NTP, a time-zone change), so elapsed times use a `Stopwatch` or the
/// native monotonic `t_ns` (docs/DESIGN.md §7).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Returns the current wall-clock time in UTC.
typedef ClockNow = DateTime Function();

/// The current UTC time, overridable in tests.
final Provider<ClockNow> providerClock = Provider<ClockNow>(
  (ref) => _utcNow,
);

DateTime _utcNow() => DateTime.now().toUtc();
