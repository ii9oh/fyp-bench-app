/// `ModelAsync`: the four branches, `valueOrNull`, and value equality.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/result/result_of.dart';

void main() {
  const failure = ModelFailure(
    kind: FailureKind.io,
    reference: 'RepoBench.readPlan',
  );
  final at = DateTime.utc(2026, 10, 20, 9);

  group('valueOrNull', () {
    test('a ready value is returned', () {
      expect(const AsyncReady<int>(3).valueOrNull, 3);
    });

    test('a loading refresh keeps its previous value', () {
      expect(const AsyncLoading<int>(previous: 2).valueOrNull, 2);
      expect(const AsyncLoading<int>().valueOrNull, isNull);
    });

    test('a failure keeps its previous value', () {
      expect(const AsyncFailed<int>(failure, previous: 4).valueOrNull, 4);
      expect(const AsyncFailed<int>(failure).valueOrNull, isNull);
    });

    test('empty has no value', () {
      expect(const AsyncEmpty<int>(EmptyReason.firstRun).valueOrNull, isNull);
    });
  });

  group('equality', () {
    test('equal fields are equal, with equal hash codes', () {
      expect(AsyncLoading<int>(since: at), AsyncLoading<int>(since: at));
      expect(
        AsyncLoading<int>(since: at).hashCode,
        AsyncLoading<int>(since: at).hashCode,
      );
      expect(AsyncReady<int>(1, asOf: at), AsyncReady<int>(1, asOf: at));
      expect(
        const AsyncEmpty<int>(EmptyReason.completed),
        const AsyncEmpty<int>(EmptyReason.completed),
      );
      expect(
        const AsyncFailed<int>(failure, previous: 1),
        const AsyncFailed<int>(failure, previous: 1),
      );
    });

    test('a different field or branch is not equal', () {
      expect(
        const AsyncReady<int>(1),
        isNot(const AsyncReady<int>(1, isStale: true)),
      );
      expect(
        const AsyncEmpty<int>(EmptyReason.firstRun),
        isNot(const AsyncEmpty<int>(EmptyReason.completed)),
      );
      expect(
        const AsyncLoading<int>(previous: 1),
        isNot(const AsyncReady<int>(1)),
      );
    });
  });

  test('a switch over the four branches is exhaustive without default', () {
    String name(ModelAsync<int> s) => switch (s) {
      AsyncLoading<int>() => 'loading',
      AsyncReady<int>() => 'ready',
      AsyncEmpty<int>() => 'empty',
      AsyncFailed<int>() => 'failed',
    };
    expect(name(const AsyncLoading<int>()), 'loading');
    expect(name(const AsyncReady<int>(1)), 'ready');
    expect(name(const AsyncEmpty<int>(EmptyReason.unavailable)), 'empty');
    expect(name(const AsyncFailed<int>(failure)), 'failed');
  });

  test('toString names the branch', () {
    expect(
      const AsyncEmpty<int>(EmptyReason.firstRun).toString(),
      contains('firstRun'),
    );
    expect(const AsyncFailed<int>(failure).toString(), contains('io'));
  });
}
