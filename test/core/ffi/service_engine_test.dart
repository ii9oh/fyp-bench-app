/// `ServiceEngineFfi` over the real worker isolate, with the native library
/// replaced by a Dart `EngineNative` opened inside the worker: the message
/// protocol, status mapping, reload after free, and failures as results.
library;

import 'dart:convert';
import 'dart:io' show sleep;
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/ffi/bindings_fyp_engine.dart';
import 'package:fyp_bench/core/ffi/service_engine.dart';
import 'package:fyp_bench/core/result/result_of.dart';

/// Cancels issued on the UI isolate (the worker has its own copy).
int _uiCancels = 0;

/// Lives in the worker isolate; one instance per worker. The UI isolate
/// opens its own for `cancel`.
class _DartEngine implements EngineNative {
  int _next = 0x1000;
  final Set<int> _live = <int>{};

  @override
  EngineLoadOutcome load(List<String> argv) {
    if (argv.length < 3 || argv[2].endsWith('bad.gguf')) {
      return (address: 0, error: 'failed to load model');
    }
    final address = _next += 0x10;
    _live.add(address);
    return (address: address, error: null);
  }

  @override
  EngineChatOutcome chat(int engine, String requestJson) {
    if (!_live.contains(engine)) {
      return (status: 500, body: '{"error":{"message":"freed"}}');
    }
    final body = jsonDecode(requestJson) as Map<String, Object?>;
    if (body['mode'] == 'throw') throw StateError('an Error, not an Exception');
    if (body['mode'] == 'slow') sleep(const Duration(milliseconds: 400));
    return switch (body['mode']) {
      'cancel' => (status: 499, body: '{"error":{"message":"cancelled"}}'),
      'bad' => (status: 400, body: '{"error":{"message":"bad request"}}'),
      _ => (
        status: 200,
        body: jsonEncode(<String, Object?>{
          'choices': <Object?>[
            <String, Object?>{
              'message': <String, Object?>{'content': 'ok $engine'},
            },
          ],
        }),
      ),
    };
  }

  @override
  String? applyTemplate(int engine, String requestJson) => '{"prompt":"p"}';

  @override
  String? props(int engine) => '{"build_info":"b1-5e03bdd","n_ctx":4096}';

  @override
  String? info() => '{"llama_commit":"5e03bdd","engine_version":"1"}';

  @override
  String? sha256File(String path) => path == '/missing' ? null : 'ab12';

  @override
  void cancel(int engine) => _uiCancels++;

  @override
  void free(int engine) => _live.remove(engine);
}

ResultOf<EngineNative> _openDart() => Success(_DartEngine());

ResultOf<EngineNative> _openNothing() => const Failure(
  ModelFailure(
    kind: FailureKind.engine,
    reference: 'BindingsFypEngine.open',
    message: 'libfyp_engine.so not found',
  ),
);

const List<String> _argv = <String>[
  'llama-server',
  '-m',
  '/models/m.gguf',
  '-c',
  '4096',
];

void main() {
  group('ServiceEngineFfi over the worker isolate', () {
    late ServiceEngineFfi engine;

    setUp(() {
      engine = ServiceEngineFfi(opener: _openDart);
      addTearDown(engine.dispose);
    });

    test('info needs no model', () async {
      final info = await engine.info();
      expect(info.valueOrNull?['llama_commit'], '5e03bdd');
    });

    test('load, props, chat, free, and load again', () async {
      expect(await engine.load(_argv), isA<Success<void>>());
      expect((await engine.props()).valueOrNull?['build_info'], 'b1-5e03bdd');
      final reply = await engine.chat(<String, Object?>{
        'messages': <Object?>[],
      });
      expect(reply, isA<Success<Map<String, Object?>>>());
      expect(await engine.free(), isA<Success<void>>());
      // D9: free → load in the same process.
      expect(await engine.load(_argv), isA<Success<void>>());
      expect(
        await engine.chat(<String, Object?>{'messages': <Object?>[]}),
        isA<Success<Map<String, Object?>>>(),
      );
    });

    test('a second load without a free is refused', () async {
      await engine.load(_argv);
      final again = await engine.load(_argv);
      expect((again as Failure<void>).failure.kind, FailureKind.engine);
    });

    test('a failed load carries the engine message', () async {
      final result = await engine.load(<String>[
        'llama-server',
        '-m',
        '/models/bad.gguf',
      ]);
      final failure = (result as Failure<void>).failure;
      expect(failure.reference, 'fyp_engine_load');
      expect(failure.message, 'failed to load model');
    });

    test('chat with no model is a failure', () async {
      final result = await engine.chat(<String, Object?>{});
      expect(
        (result as Failure<Map<String, Object?>>).failure.reference,
        'fyp_engine_chat',
      );
    });

    test('499 is cancelled; other statuses are engine failures', () async {
      await engine.load(_argv);
      final cancelled = await engine.chat(<String, Object?>{'mode': 'cancel'});
      expect(
        (cancelled as Failure<Map<String, Object?>>).failure.kind,
        FailureKind.cancelled,
      );
      final bad = await engine.chat(<String, Object?>{'mode': 'bad'});
      final failure = (bad as Failure<Map<String, Object?>>).failure;
      expect(failure.kind, FailureKind.engine);
      expect(failure.reference, 'fyp_engine_chat.400');
      expect(failure.message, 'bad request');
    });

    test('sha256 of an unreadable file is an io failure', () async {
      expect(await engine.sha256File('/m.gguf'), const Success('ab12'));
      final missing = await engine.sha256File('/missing');
      expect((missing as Failure<String>).failure.kind, FailureKind.io);
    });

    test('an Error in the worker is a failure, not a hang '
        '(dart-correctness-9)', () async {
      await engine.load(_argv);
      final result = await engine.chat(<String, Object?>{'mode': 'throw'});
      final failure = (result as Failure<Map<String, Object?>>).failure;
      expect(failure.reference, 'HelperEngineIsolate.EngineRequestChat');
      // The worker is still there.
      expect(
        await engine.chat(<String, Object?>{}),
        isA<Success<Map<String, Object?>>>(),
      );
    });

    test('a cancel is re-issued until its chat replies '
        '(dart-correctness-2)', () async {
      await engine.load(_argv);
      final reply = engine.chat(<String, Object?>{'mode': 'slow'});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final before = _uiCancels;
      engine.cancel();
      await reply;
      final issued = _uiCancels - before;
      // Once is not enough: a native chat that had not started yet would
      // clear a single cancel.
      expect(issued, greaterThan(1));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(_uiCancels - before, issued);
    });

    test('cancel with no chat in flight is a no-op', () async {
      engine.cancel();
      await engine.load(_argv);
      engine.cancel();
      expect(
        await engine.chat(<String, Object?>{}),
        isA<Success<Map<String, Object?>>>(),
      );
    });
  });

  test('an opener that cannot be sent fails the spawn, never throws '
      '(dart-correctness-9)', () async {
    final port = ReceivePort();
    addTearDown(port.close);
    final engine = ServiceEngineFfi(
      opener: () {
        // Captures a ReceivePort, which no isolate message may carry.
        port.hashCode;
        return _openDart();
      },
    );
    addTearDown(engine.dispose);
    final info = await engine.info();
    expect(
      (info as Failure<Map<String, Object?>>).failure.reference,
      'HelperEngineIsolate.spawn',
    );
  });

  test('a library that will not open fails every call, never throws', () async {
    final engine = ServiceEngineFfi(opener: _openNothing);
    addTearDown(engine.dispose);
    final info = await engine.info();
    expect(
      (info as Failure<Map<String, Object?>>).failure.message,
      'libfyp_engine.so not found',
    );
    expect(await engine.load(_argv), isA<Failure<void>>());
  });
}
