/// The long-lived worker isolate that owns the engine (docs/DESIGN.md D8).
///
/// `fyp_engine_load` and `fyp_engine_chat` block for seconds to minutes. On
/// the UI isolate that would freeze the screen and starve the 500 ms metrics
/// sampler, so they run here, in one isolate spawned once and kept for the
/// app's life: `Isolate.run` per call would lose the engine between calls.
///
/// The protocol is typed both ways: an [EngineRequest] subclass goes in with
/// an id, an [EngineReply] carrying a `ResultOf` comes back with the same id.
/// The worker never throws across the port; a native error is a
/// [Failure] like any other.
///
/// **Cancel is the one call that does not go through the worker**: while a
/// chat runs, the worker's event loop is blocked inside the FFI call and
/// would only see a cancel message after the chat returned. So the UI
/// isolate opens the library too and calls `fyp_engine_cancel` on the
/// engine's address itself, which the header allows from any thread. The
/// address is cleared before a free is sent, so a cancel can never reach a
/// freed engine.
///
/// **A cancel is sticky for the chat it was aimed at.** The native chat
/// clears the cancel flag when it starts (`call_locked`), so a cancel that
/// lands after `chat` was sent but before the worker entered the engine
/// would be erased. While that chat is in flight the cancel is therefore
/// re-issued every [HelperEngineIsolate.cancelRepeat] until its reply
/// arrives.
///
/// **No caller is left waiting.** The worker answers every request, an
/// `Error` included, with a [Failure]; a worker that exits (before it is
/// ready or after) fails everything pending and the spawn itself.
library;

import 'dart:async';
import 'dart:isolate';

import 'package:fyp_bench/core/ffi/bindings_fyp_engine.dart';
import 'package:fyp_bench/core/result/result_of.dart';

/// A message to the worker.
sealed class EngineRequest {
  /// Base constructor.
  const EngineRequest();
}

/// Load a model with the full argv (`llama-server -m <path> ...`).
final class EngineRequestLoad extends EngineRequest {
  /// Creates the request.
  const EngineRequestLoad(this.argv);

  /// The argv, `argv[0]` included.
  final List<String> argv;
}

/// One `/v1/chat/completions` request.
final class EngineRequestChat extends EngineRequest {
  /// Creates the request.
  const EngineRequestChat(this.requestJson);

  /// The body, encoded.
  final String requestJson;
}

/// One `/apply-template` request (prompt parity checks).
final class EngineRequestApplyTemplate extends EngineRequest {
  /// Creates the request.
  const EngineRequestApplyTemplate(this.requestJson);

  /// The body, encoded.
  final String requestJson;
}

/// `/props` of the loaded model.
final class EngineRequestProps extends EngineRequest {
  /// Creates the request.
  const EngineRequestProps();
}

/// `fyp_engine_info()`; needs no model.
final class EngineRequestInfo extends EngineRequest {
  /// Creates the request.
  const EngineRequestInfo();
}

/// SHA-256 of a file.
final class EngineRequestSha256 extends EngineRequest {
  /// Creates the request.
  const EngineRequestSha256(this.path);

  /// Absolute path.
  final String path;
}

/// Free the loaded model, if any.
final class EngineRequestFree extends EngineRequest {
  /// Creates the request.
  const EngineRequestFree();
}

/// Free the model and stop the worker.
final class EngineRequestShutdown extends EngineRequest {
  /// Creates the request.
  const EngineRequestShutdown();
}

/// A chat's raw outcome.
final class EngineChatReply {
  /// Creates the reply.
  const EngineChatReply({required this.status, required this.body});

  /// 200, 400, 499 (cancelled) or 500.
  final int status;

  /// The response JSON (or `{"error": ...}`), as text.
  final String body;
}

/// The worker's answer to request [id].
final class EngineReply {
  /// Creates the reply.
  const EngineReply(this.id, this.result);

  /// The request id.
  final int id;

  /// What happened.
  final ResultOf<Object?> result;
}

/// The UI-isolate handle on the worker.
class HelperEngineIsolate {
  HelperEngineIsolate._(this._isolate, this._replies, this._opener);

  /// Spawns the worker, which opens the library with [opener] (a top-level
  /// or static function). Never throws.
  static Future<ResultOf<HelperEngineIsolate>> spawn({
    EngineNativeOpener opener = BindingsFypEngine.open,
  }) async {
    const ref = 'HelperEngineIsolate.spawn';
    final replies = ReceivePort('fyp_engine.replies');
    // Anything that arrives before the helper exists (the worker's port, or
    // its exit) is buffered here and replayed into it.
    final early = <Object?>[];
    HelperEngineIsolate? helper;
    replies.listen((message) {
      final h = helper;
      if (h == null) {
        early.add(message);
      } else {
        h._onMessage(message);
      }
    });
    try {
      // The exit listener is registered by the spawn itself, so an exit
      // before the worker is ready is still seen (as a null message).
      final isolate = await Isolate.spawn<(SendPort, EngineNativeOpener)>(
        _workerMain,
        (replies.sendPort, opener),
        debugName: 'fyp_engine',
        errorsAreFatal: false,
        onExit: replies.sendPort,
      );
      final h = helper = HelperEngineIsolate._(isolate, replies, opener);
      early
        ..forEach(h._onMessage)
        ..clear();
      final commands = await h._commands.future;
      h._sendPort = commands;
      return Success(h);
      // An IsolateSpawnException, an ArgumentError for an opener that cannot
      // be sent, or the worker exiting before it was ready: all are a
      // failed spawn, never a throw.
    } on Object catch (e) {
      replies.close();
      return Failure(
        ModelFailure(
          kind: FailureKind.engine,
          reference: ref,
          message: e is IsolateSpawnException ? e.message : '$e',
        ),
      );
    }
  }

  /// How often a cancel is re-issued while its chat is in flight.
  // house:allow raw-duration — the cancel retry period, not an animation.
  static const Duration cancelRepeat = Duration(milliseconds: 50);

  final Isolate _isolate;
  final ReceivePort _replies;
  final EngineNativeOpener _opener;
  final Completer<SendPort> _commands = Completer<SendPort>();
  final Map<int, Completer<ResultOf<Object?>>> _pending =
      <int, Completer<ResultOf<Object?>>>{};
  SendPort? _sendPort;
  EngineNative? _uiNative;
  int _nextId = 0;
  int _engine = 0;
  bool _chatInFlight = false;
  bool _closed = false;
  Timer? _cancelTimer;

  /// Whether a model is loaded.
  bool get isLoaded => _engine != 0;

  void _onMessage(Object? message) {
    switch (message) {
      case final SendPort port when !_commands.isCompleted:
        _commands.complete(port);
      case EngineReply(:final id, :final result):
        _pending.remove(id)?.complete(result);
      case null:
        // The worker exited (Isolate.spawn's onExit message).
        _closed = true;
        _engine = 0;
        _stopCancelling();
        const failure = Failure<Object?>(
          ModelFailure(
            kind: FailureKind.engine,
            reference: 'HelperEngineIsolate',
            message: 'the engine worker exited',
          ),
        );
        for (final pending in _pending.values) {
          pending.complete(failure);
        }
        _pending.clear();
        if (!_commands.isCompleted) {
          _commands.completeError(
            StateError('the engine worker exited before it was ready'),
          );
        }
        _replies.close();
    }
  }

  Future<ResultOf<T>> _send<T>(EngineRequest request) async {
    final port = _sendPort;
    if (_closed || port == null) {
      return Failure(
        ModelFailure(
          kind: FailureKind.engine,
          reference: 'HelperEngineIsolate.${request.runtimeType}',
          message: 'the engine worker is not running',
        ),
      );
    }
    final id = _nextId++;
    final completer = Completer<ResultOf<Object?>>();
    _pending[id] = completer;
    port.send((id, request));
    final result = await completer.future;
    return switch (result) {
      Success(:final value) when value is T => Success<T>(value),
      Success(:final value) => Failure<T>(
        ModelFailure(
          kind: FailureKind.unknown,
          reference: 'HelperEngineIsolate.${request.runtimeType}',
          message: 'unexpected reply ${value.runtimeType}',
        ),
      ),
      Failure(:final failure) => Failure<T>(failure),
    };
  }

  /// Loads a model; the reply is the engine's address.
  Future<ResultOf<int>> load(List<String> argv) async {
    final result = await _send<int>(EngineRequestLoad(argv));
    if (result case Success(:final value)) _engine = value;
    return result;
  }

  /// Sends one chat request.
  Future<ResultOf<EngineChatReply>> chat(String requestJson) async {
    _chatInFlight = true;
    try {
      return await _send<EngineChatReply>(EngineRequestChat(requestJson));
    } finally {
      _chatInFlight = false;
      _stopCancelling();
    }
  }

  /// Renders the prompt for a body.
  Future<ResultOf<String>> applyTemplate(String requestJson) =>
      _send<String>(EngineRequestApplyTemplate(requestJson));

  /// The loaded model's props JSON.
  Future<ResultOf<String>> props() => _send<String>(const EngineRequestProps());

  /// The engine build's info JSON.
  Future<ResultOf<String>> info() => _send<String>(const EngineRequestInfo());

  /// SHA-256 of [path].
  Future<ResultOf<String>> sha256File(String path) =>
      _send<String>(EngineRequestSha256(path));

  /// Asks a running chat to stop; it returns status 499. A no-op when no
  /// chat runs. Called on the UI isolate (see the library doc); repeated
  /// every [cancelRepeat] until the chat's reply arrives.
  void cancel() {
    if (!_chatInFlight || _engine == 0) return;
    final native = _uiNative ??= _opener().valueOrNull;
    if (native == null) return;
    native.cancel(_engine);
    _cancelTimer ??= Timer.periodic(cancelRepeat, (_) {
      final engine = _engine;
      if (!_chatInFlight || engine == 0) {
        _stopCancelling();
      } else {
        native.cancel(engine);
      }
    });
  }

  void _stopCancelling() {
    _cancelTimer?.cancel();
    _cancelTimer = null;
  }

  /// Frees the loaded model.
  Future<ResultOf<void>> free() async {
    _engine = 0;
    _stopCancelling();
    final result = await _send<Object?>(const EngineRequestFree());
    return switch (result) {
      Success() => const Success<void>(null),
      Failure(:final failure) => Failure<void>(failure),
    };
  }

  /// Frees the model and ends the worker.
  Future<void> dispose() async {
    if (_closed) return;
    cancel();
    _engine = 0;
    await _send<Object?>(const EngineRequestShutdown());
    _closed = true;
    _replies.close();
    _isolate.kill();
  }
}

// ---- The worker side. Runs in the spawned isolate. ----

void _workerMain((SendPort, EngineNativeOpener) message) {
  final (replies, opener) = message;
  final commands = ReceivePort('fyp_engine.commands');
  final worker = _Worker(opener);
  replies.send(commands.sendPort);
  commands.listen((command) {
    if (command case (final int id, final EngineRequest request)) {
      replies.send(EngineReply(id, worker.handle(request)));
      if (request is EngineRequestShutdown) commands.close();
    }
  });
}

class _Worker {
  _Worker(this._opener);

  final EngineNativeOpener _opener;
  ResultOf<EngineNative>? _native;
  int _engine = 0;

  static Failure<Object?> _fail(
    String reference, [
    String? message,
    FailureKind kind = FailureKind.engine,
  ]) => Failure(
    ModelFailure(kind: kind, reference: reference, message: message),
  );

  ResultOf<Object?> handle(EngineRequest request) {
    // Every request gets a reply, or its caller waits forever: an Error
    // (an allocation, a bad argument) is a Failure like an Exception.
    try {
      final opened = _native ??= _opener();
      final EngineNative native;
      switch (opened) {
        case Success(:final value):
          native = value;
        case Failure(:final failure):
          return Failure<Object?>(failure);
      }
      return _handle(native, request);
    } on Object catch (e) {
      return _fail('HelperEngineIsolate.${request.runtimeType}', '$e');
    }
  }

  ResultOf<Object?> _handle(EngineNative native, EngineRequest request) {
    switch (request) {
      case EngineRequestLoad(:final argv):
        if (_engine != 0) {
          return _fail('fyp_engine_load', 'a model is already loaded');
        }
        final outcome = native.load(argv);
        if (outcome.address == 0) {
          return _fail('fyp_engine_load', outcome.error ?? 'load failed');
        }
        _engine = outcome.address;
        return Success<Object?>(outcome.address);
      case EngineRequestChat(:final requestJson):
        if (_engine == 0) return _fail('fyp_engine_chat', 'no model loaded');
        final outcome = native.chat(_engine, requestJson);
        return Success<Object?>(
          EngineChatReply(status: outcome.status, body: outcome.body),
        );
      case EngineRequestApplyTemplate(:final requestJson):
        if (_engine == 0) {
          return _fail('fyp_engine_apply_template', 'no model loaded');
        }
        final prompt = native.applyTemplate(_engine, requestJson);
        return prompt == null
            ? _fail('fyp_engine_apply_template')
            : Success<Object?>(prompt);
      case EngineRequestProps():
        if (_engine == 0) return _fail('fyp_engine_props', 'no model loaded');
        final props = native.props(_engine);
        return props == null
            ? _fail('fyp_engine_props')
            : Success<Object?>(props);
      case EngineRequestInfo():
        final info = native.info();
        return info == null ? _fail('fyp_engine_info') : Success<Object?>(info);
      case EngineRequestSha256(:final path):
        final digest = native.sha256File(path);
        return digest == null
            ? _fail('fyp_sha256_file', path, FailureKind.io)
            : Success<Object?>(digest);
      case EngineRequestFree() || EngineRequestShutdown():
        if (_engine != 0) {
          native.free(_engine);
          _engine = 0;
        }
        return const Success<Object?>(null);
    }
  }
}
