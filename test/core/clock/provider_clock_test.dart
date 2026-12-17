/// `providerClock`: UTC by default, pinnable in tests.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';

void main() {
  test('the default clock is UTC', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(providerClock)().isUtc, isTrue);
  });

  test('a test can pin the time', () {
    final fixed = DateTime.utc(2026, 10, 20, 12);
    final container = ProviderContainer(
      overrides: [providerClock.overrideWithValue(() => fixed)],
    );
    addTearDown(container.dispose);
    expect(container.read(providerClock)(), fixed);
  });
}
