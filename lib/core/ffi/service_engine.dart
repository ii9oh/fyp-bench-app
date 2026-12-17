/// The engine as the rest of the app sees it: JSON in, `ResultOf` out, never
/// a throw (docs/DESIGN.md D1, D8).
///
/// [ServiceEngine] is the seam tests replace with a hand-written Fake;
/// [ServiceEngineFfi] is the real one, which spawns the worker isolate on
/// first use and keeps it for the app's life. `bootstrap()` installs it
/// through [providerServiceEngine], which throws until then, so a test that
/// forgets its Fake fails loudly instead of loading a native library.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fyp_bench/core/ffi/bindings_fyp_engine.dart';
import 'package:fyp_bench/core/ffi/helper_engine_isolate.dart';
import 'package:fyp_bench/core/result/result_of.dart';

/// The llama.cpp engine.
abstract class ServiceEngine {
  /// `fyp_engine_info()`: commit, build info and flags. Needs no model.
  Future<ResultOf<Map<String, Object?>>> info();

  /// SHA-256 of the file at [path], lowercase hex.
  Future<ResultOf<String>> sha256File(String path);

  /// Loads a model. [argv] is the full argv, `llama-server` first.
  Future<ResultOf<void>> load(List<String> argv);

  /// `/props` of the loaded model (`build_info`, `n_ctx`, ...).
  Future<ResultOf<Map<String, Object?>>> props();

  /// Sends [body] to `/v1/chat/completions` and returns the response JSON.
  ///
  /// Status 200 is a [Success]; 499 is a [FailureKind.cancelled] failure;
  /// any other status is a [FailureKind.engine] failure carrying the
  /// engine's error message.
  Future<ResultOf<Map<String, Object?>>> chat(Map<String, Object?> body);

  /// Asks an in-flight [chat] to stop.
  void cancel();

  /// Frees the loaded model, if any.
  Future<ResultOf<void>> free();

  /// Frees everything; the service is not used again.
  Future<void> dispose();
}

/// The FFI-backed engine.
class ServiceEngineFfi implements ServiceEngine {
  /// Creates the service; nothing is spawned until the first call.
  ServiceEngineFfi({this.opener = BindingsFypEngine.open});

  /// How the worker opens the library (a top-level or static function).
  final EngineNativeOpener opener;

  Future<ResultOf<HelperEngineIsolate>>? _helper;

  Future<ResultOf<HelperEngineIsolate>> _ensure() async {
    final pending = _helper ??= HelperEngineIsolate.spawn(opener: opener);
    final result = await pending;
    // A failed spawn is retried on the next call rather than remembered.
    if (result is Failure<HelperEngineIsolate> && identical(pending, _helper)) {
      _helper = null;
    }
    return result;
  }

  Future<ResultOf<T>> _with<T>(
    Future<ResultOf<T>> Function(HelperEngineIsolate helper) call,
  ) async => switch (await _ensure()) {
    Success(:final value) => call(value),
    Failure(:final failure) => Failure<T>(failure),
  };

  static ResultOf<Map<String, Object?>> _decodeObject(
    String text,
    String reference,
  ) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, Object?>) return Success(decoded);
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(
          kind: FailureKind.format,
          reference: reference,
          message: e.message,
        ),
      );
    }
    return Failure(
      ModelFailure(kind: FailureKind.format, reference: reference),
    );
  }

  static ResultOf<Map<String, Object?>> _decodeReply(
    ResultOf<String> reply,
    String reference,
  ) => switch (reply) {
    Success(:final value) => _decodeObject(value, reference),
    Failure(:final failure) => Failure(failure),
  };

  @override
  Future<ResultOf<Map<String, Object?>>> info() async =>
      _decodeReply(await _with((h) => h.info()), 'fyp_engine_info');

  @override
  Future<ResultOf<String>> sha256File(String path) =>
      _with((h) => h.sha256File(path));

  @override
  Future<ResultOf<void>> load(List<String> argv) async =>
      switch (await _with((h) => h.load(argv))) {
        Success() => const Success<void>(null),
        Failure(:final failure) => Failure<void>(failure),
      };

  @override
  Future<ResultOf<Map<String, Object?>>> props() async =>
      _decodeReply(await _with((h) => h.props()), 'fyp_engine_props');

  @override
  Future<ResultOf<Map<String, Object?>>> chat(
    Map<String, Object?> body,
  ) async {
    const ref = 'fyp_engine_chat';
    final reply = await _with((h) => h.chat(jsonEncode(body)));
    final EngineChatReply value;
    switch (reply) {
      case Success(value: final v):
        value = v;
      case Failure(:final failure):
        return Failure(failure);
    }
    final decoded = _decodeObject(value.body, ref);
    if (value.status == 200) return decoded;
    final error = decoded.valueOrNull?['error'];
    final message = error is Map<String, Object?> ? error['message'] : null;
    return Failure(
      ModelFailure(
        kind: value.status == 499 ? FailureKind.cancelled : FailureKind.engine,
        reference: '$ref.${value.status}',
        message: message is String ? message : value.body,
      ),
    );
  }

  @override
  void cancel() {
    final helper = _helper;
    if (helper == null) return;
    // The helper is already spawned when a chat is in flight.
    helper.then((result) => result.valueOrNull?.cancel()).ignore();
  }

  @override
  Future<ResultOf<void>> free() async {
    final helper = _helper;
    if (helper == null) return const Success<void>(null);
    return switch (await helper) {
      Success(:final value) => value.free(),
      Failure() => const Success<void>(null),
    };
  }

  @override
  Future<void> dispose() async {
    final helper = _helper;
    _helper = null;
    if (helper == null) return;
    await (await helper).valueOrNull?.dispose();
  }
}

/// The engine. Overridden in `bootstrap()` with a [ServiceEngineFfi], and in
/// tests with a Fake.
final Provider<ServiceEngine> providerServiceEngine = Provider<ServiceEngine>(
  (ref) => throw StateError(
    'providerServiceEngine was read before bootstrap() overrode it.',
  ),
);
