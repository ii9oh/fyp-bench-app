/// Hand-written `dart:ffi` bindings for `native/engine/fyp_engine.h`
/// (docs/DESIGN.md §5, D7). No ffigen: nine functions do not justify a code
/// generator (DESIGN.md D10).
///
/// The library is `libfyp_engine.so` from `jniLibs` on Android and is
/// force-loaded into the Runner binary on iOS, so it is found with
/// `DynamicLibrary.process()` there.
///
/// [EngineNative] is the seam: the worker isolate talks to it in Dart
/// strings and integers, and only [BindingsFypEngine] touches pointers.
/// Every `char *` the engine returns is copied into a Dart string and handed
/// straight back to `fyp_string_free`; every string Dart passes in lives in
/// an arena released when the call returns.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:fyp_bench/core/result/result_of.dart';

/// The opaque `fyp_engine` struct.
final class FypEngineHandle extends Opaque {}

/// What `fyp_engine_load` returned: the engine's address (0 on failure)
/// and the malloc'd error message, if any.
typedef EngineLoadOutcome = ({int address, String? error});

/// What `fyp_engine_chat` returned: the HTTP-equivalent status and the
/// response JSON.
typedef EngineChatOutcome = ({int status, String body});

/// The engine's C API in Dart terms. Engines are addressed by their pointer
/// address so the value can cross an isolate boundary.
abstract interface class EngineNative {
  /// `fyp_engine_load`. [argv] includes `argv[0]` (`llama-server`).
  EngineLoadOutcome load(List<String> argv);

  /// `fyp_engine_chat`.
  EngineChatOutcome chat(int engine, String requestJson);

  /// `fyp_engine_apply_template`, or null.
  String? applyTemplate(int engine, String requestJson);

  /// `fyp_engine_props`, or null.
  String? props(int engine);

  /// `fyp_engine_info`, or null.
  String? info();

  /// `fyp_sha256_file`: lowercase hex, or null when unreadable.
  String? sha256File(String path);

  /// `fyp_engine_cancel`. Safe from any thread while a chat runs.
  void cancel(int engine);

  /// `fyp_engine_free`.
  void free(int engine);
}

/// Opens the engine library. A top-level or static function, so it can be
/// handed to `Isolate.spawn`.
typedef EngineNativeOpener = ResultOf<EngineNative> Function();

// The C and Dart signatures are kept as named pairs so each lookup reads
// against the header, even where a pair is used once.
// ignore: avoid_private_typedef_functions
typedef _LoadC =
    Pointer<FypEngineHandle> Function(
      Int32 argc,
      Pointer<Pointer<Utf8>> argv,
      Pointer<Pointer<Utf8>> errOut,
    );
typedef _LoadDart =
    Pointer<FypEngineHandle> Function(
      int argc,
      Pointer<Pointer<Utf8>> argv,
      Pointer<Pointer<Utf8>> errOut,
    );
typedef _ChatC =
    Pointer<Utf8> Function(
      Pointer<FypEngineHandle> engine,
      Pointer<Utf8> requestJson,
      Pointer<Int32> statusOut,
    );
typedef _ChatDart = _ChatC;
typedef _TemplateC =
    Pointer<Utf8> Function(
      Pointer<FypEngineHandle> engine,
      Pointer<Utf8> requestJson,
    );
typedef _TemplateDart = _TemplateC;
typedef _PropsC = Pointer<Utf8> Function(Pointer<FypEngineHandle> engine);
typedef _PropsDart = _PropsC;
typedef _InfoC = Pointer<Utf8> Function();
typedef _InfoDart = _InfoC;
typedef _ShaC = Pointer<Utf8> Function(Pointer<Utf8> path);
typedef _ShaDart = _ShaC;
typedef _EngineVoidC = Void Function(Pointer<FypEngineHandle> engine);
typedef _EngineVoidDart = void Function(Pointer<FypEngineHandle> engine);
// Kept as a named pair, as above.
// ignore: avoid_private_typedef_functions
typedef _StringFreeC = Void Function(Pointer<Utf8> s);
typedef _StringFreeDart = void Function(Pointer<Utf8> s);

/// The FFI implementation of [EngineNative].
final class BindingsFypEngine implements EngineNative {
  /// Looks every symbol up in [library]. Call [open] instead, which checks
  /// the symbols exist first.
  BindingsFypEngine(DynamicLibrary library)
    : _load = library.lookupFunction<_LoadC, _LoadDart>('fyp_engine_load'),
      _chat = library.lookupFunction<_ChatC, _ChatDart>('fyp_engine_chat'),
      _applyTemplate = library.lookupFunction<_TemplateC, _TemplateDart>(
        'fyp_engine_apply_template',
      ),
      _props = library.lookupFunction<_PropsC, _PropsDart>('fyp_engine_props'),
      _info = library.lookupFunction<_InfoC, _InfoDart>('fyp_engine_info'),
      _sha256 = library.lookupFunction<_ShaC, _ShaDart>('fyp_sha256_file'),
      _cancel = library.lookupFunction<_EngineVoidC, _EngineVoidDart>(
        'fyp_engine_cancel',
      ),
      _free = library.lookupFunction<_EngineVoidC, _EngineVoidDart>(
        'fyp_engine_free',
      ),
      _stringFree = library.lookupFunction<_StringFreeC, _StringFreeDart>(
        'fyp_string_free',
      );

  /// The nine exported names (native/engine/exports.map).
  static const List<String> symbols = <String>[
    'fyp_engine_load',
    'fyp_engine_chat',
    'fyp_engine_apply_template',
    'fyp_engine_props',
    'fyp_engine_info',
    'fyp_sha256_file',
    'fyp_engine_cancel',
    'fyp_engine_free',
    'fyp_string_free',
  ];

  /// The Android library file name.
  static const String androidLibrary = 'libfyp_engine.so';

  /// Opens the platform's engine library. Never throws.
  static ResultOf<EngineNative> open() {
    const ref = 'BindingsFypEngine.open';
    try {
      final library = Platform.isAndroid
          ? DynamicLibrary.open(androidLibrary)
          : DynamicLibrary.process();
      final missing = symbols.where((s) => !library.providesSymbol(s));
      if (missing.isNotEmpty) {
        return Failure(
          ModelFailure(
            kind: FailureKind.engine,
            reference: ref,
            message: 'missing symbols: ${missing.join(', ')}',
          ),
        );
      }
      return Success(BindingsFypEngine(library));
      // DynamicLibrary.open reports a library it cannot load as an
      // ArgumentError; that is the one Error worth turning into a result.
      // ignore: avoid_catching_errors
    } on ArgumentError catch (e) {
      return Failure(
        ModelFailure(
          kind: FailureKind.engine,
          reference: ref,
          message: '${e.message}',
        ),
      );
    }
  }

  final _LoadDart _load;
  final _ChatDart _chat;
  final _TemplateDart _applyTemplate;
  final _PropsDart _props;
  final _InfoDart _info;
  final _ShaDart _sha256;
  final _EngineVoidDart _cancel;
  final _EngineVoidDart _free;
  final _StringFreeDart _stringFree;

  /// Copies [s] into Dart and frees it; null for a null pointer.
  String? _take(Pointer<Utf8> s) {
    if (s == nullptr) return null;
    try {
      return s.toDartString();
    } finally {
      _stringFree(s);
    }
  }

  Pointer<FypEngineHandle> _engine(int address) =>
      Pointer<FypEngineHandle>.fromAddress(address);

  @override
  EngineLoadOutcome load(List<String> argv) => using((arena) {
    final args = arena<Pointer<Utf8>>(argv.length);
    for (var i = 0; i < argv.length; i++) {
      args[i] = argv[i].toNativeUtf8(allocator: arena);
    }
    final errOut = arena<Pointer<Utf8>>()..value = nullptr;
    final engine = _load(argv.length, args, errOut);
    final error = _take(errOut.value);
    return (address: engine.address, error: error);
  });

  @override
  EngineChatOutcome chat(int engine, String requestJson) => using((arena) {
    final status = arena<Int32>()..value = 0;
    final body = _chat(
      _engine(engine),
      requestJson.toNativeUtf8(allocator: arena),
      status,
    );
    return (status: status.value, body: _take(body) ?? '');
  });

  @override
  String? applyTemplate(int engine, String requestJson) => using(
    (arena) => _take(
      _applyTemplate(
        _engine(engine),
        requestJson.toNativeUtf8(allocator: arena),
      ),
    ),
  );

  @override
  String? props(int engine) => _take(_props(_engine(engine)));

  @override
  String? info() => _take(_info());

  @override
  String? sha256File(String path) =>
      using((arena) => _take(_sha256(path.toNativeUtf8(allocator: arena))));

  @override
  void cancel(int engine) => _cancel(_engine(engine));

  @override
  void free(int engine) => _free(_engine(engine));
}
