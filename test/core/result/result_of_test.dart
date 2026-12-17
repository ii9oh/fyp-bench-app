/// `ResultOf` and `ModelFailure`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/result/result_of.dart';

void main() {
  const failure = ModelFailure(
    kind: FailureKind.format,
    reference: 'ModelPlan.jobs[2].file',
    message: 'expected a string',
  );

  group('ResultOf', () {
    test('Success carries its value', () {
      const ResultOf<int> result = Success<int>(7);
      expect(result.valueOrNull, 7);
      expect(result.isSuccess, isTrue);
    });

    test('Failure carries a ModelFailure and no value', () {
      const ResultOf<int> result = Failure<int>(failure);
      expect(result.valueOrNull, isNull);
      expect(result.isSuccess, isFalse);
      expect((result as Failure<int>).failure.kind, FailureKind.format);
    });

    test('equality is by value', () {
      expect(const Success<int>(1), const Success<int>(1));
      expect(const Success<int>(1).hashCode, const Success<int>(1).hashCode);
      expect(const Success<int>(1), isNot(const Success<int>(2)));
      expect(const Failure<int>(failure), const Failure<int>(failure));
      expect(const Success<int>(1), isNot(const Failure<int>(failure)));
    });

    test('a switch is exhaustive without default', () {
      String describe(ResultOf<int> r) => switch (r) {
        Success<int>(:final value) => 'ok $value',
        Failure<int>(:final failure) => 'failed ${failure.kind.name}',
      };
      expect(describe(const Success<int>(3)), 'ok 3');
      expect(describe(const Failure<int>(failure)), 'failed format');
    });
  });

  group('ModelFailure', () {
    test('equality covers kind, reference and message', () {
      expect(
        failure,
        const ModelFailure(
          kind: FailureKind.format,
          reference: 'ModelPlan.jobs[2].file',
          message: 'expected a string',
        ),
      );
      expect(
        failure,
        isNot(
          const ModelFailure(
            kind: FailureKind.format,
            reference: 'ModelPlan.jobs[2].file',
          ),
        ),
      );
    });

    test('only a cancellation is not retryable', () {
      for (final kind in FailureKind.values) {
        expect(
          ModelFailure(kind: kind, reference: 'r').isRetryable,
          kind != FailureKind.cancelled,
          reason: kind.name,
        );
      }
    });

    test('the seven kinds are the ones DESIGN.md names', () {
      expect(FailureKind.values.map((k) => k.name), <String>[
        'engine',
        'io',
        'format',
        'http',
        'device',
        'cancelled',
        'unknown',
      ]);
    });

    test('toString carries the message for the log', () {
      expect(failure.toString(), contains('expected a string'));
    });
  });
}
