/// The state classes clear a nullable field only through its `without*`
/// method: a null through `copyWith` keeps the value (house-style-2).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/state/state_bench.dart';
import 'package:fyp_bench/features/bench/state/state_results.dart';

const ModelFailure _failure = ModelFailure(
  kind: FailureKind.device,
  reference: 'x',
);

void main() {
  final finished = DateTime.utc(2026, 10, 20);
  final full = StateBench(
    status: BenchStatus.cancelled,
    itemsDone: 4,
    failure: _failure,
    cooldownRemainingS: 3,
    finishedAt: finished,
    etaS: 12,
  );

  test('copyWith never clears', () {
    expect(full.copyWith(), full);
    expect(full.copyWith(itemsDone: 5).failure, _failure);
  });

  test('each without* clears its field and only its field', () {
    expect(full.withoutFailure().failure, isNull);
    expect(full.withoutCooldown().cooldownRemainingS, isNull);
    expect(full.withoutFinishedAt().finishedAt, isNull);
    expect(full.withoutEta().etaS, isNull);
    expect(
      full.withoutFailure(),
      StateBench(
        status: BenchStatus.cancelled,
        itemsDone: 4,
        cooldownRemainingS: 3,
        finishedAt: finished,
        etaS: 12,
      ),
    );
  });

  test('StateResults.withoutFailure keeps the rest', () {
    const results = StateResults(
      receiverUrl: 'http://x',
      receiverEdited: true,
      failure: _failure,
    );
    expect(results.copyWith().failure, _failure);
    expect(
      results.withoutFailure(),
      const StateResults(receiverUrl: 'http://x', receiverEdited: true),
    );
  });
}
