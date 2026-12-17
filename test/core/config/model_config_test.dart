/// `ModelConfig`: defaults, equality, and a token that never reaches a log.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/config/model_config.dart';

void main() {
  test('with no --dart-define both values are empty', () {
    const config = ModelConfig.fromEnvironment();
    expect(config.receiverUrl, isEmpty);
    expect(config.receiverToken, isEmpty);
    expect(config.hasReceiver, isFalse);
  });

  test('equality is by value', () {
    const a = ModelConfig(
      receiverUrl: 'http://m:8765/upload',
      receiverToken: 't',
    );
    const b = ModelConfig(
      receiverUrl: 'http://m:8765/upload',
      receiverToken: 't',
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a.hasReceiver, isTrue);
  });

  test('toString never prints the token', () {
    const config = ModelConfig(receiverUrl: 'u', receiverToken: 'secret');
    expect(config.toString(), isNot(contains('secret')));
  });

  test('providerConfig can be overridden, as bootstrap does', () {
    const config = ModelConfig(receiverUrl: 'u', receiverToken: 't');
    final container = ProviderContainer(
      overrides: [providerConfig.overrideWithValue(config)],
    );
    addTearDown(container.dispose);
    expect(container.read(providerConfig), config);
  });
}
