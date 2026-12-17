/// The `fyp_bench/` directory on the phone and the few file operations the
/// app needs on it (docs/DESIGN.md §6.1).
///
/// * Android: `getExternalStorageDirectory()/fyp_bench`, which is
///   `/sdcard/Android/data/<app id>/files/fyp_bench`: no permission, and
///   `adb push` / `adb pull` reach it on any build type.
/// * iOS: `getApplicationDocumentsDirectory()/fyp_bench`, reached by
///   `xcrun devicectl device copy to|from --domain-type appDataContainer`.
///
/// The directory and its `requests/`, `models/` and `results/` folders are
/// created on first use, so `scripts/app_push.sh` finds them after the app
/// has been opened once.
///
/// Paths are relative to `fyp_bench/` and use `/`. Every call returns a
/// `ResultOf`; a file-system error is a [FailureKind.io] failure.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:path_provider/path_provider.dart';

/// A file in a listed directory.
typedef StoredFile = ({String name, int bytes});

/// The `fyp_bench/` directory.
class ServiceFileStore {
  /// Creates a store whose parent directory comes from [resolveParent].
  ServiceFileStore(this.resolveParent);

  /// The platform's store (see the library doc).
  factory ServiceFileStore.platform() => ServiceFileStore(_platformParent);

  /// A store under [parent], for tests.
  factory ServiceFileStore.under(Directory parent) =>
      ServiceFileStore(() async => parent);

  /// The directory `fyp_bench/` lives in.
  final Future<Directory?> Function() resolveParent;

  /// The directory name.
  static const String dirName = 'fyp_bench';

  /// The folders created inside it.
  static const List<String> folders = <String>[
    'requests',
    'models',
    'results',
  ];

  Directory? _root;

  static Future<Directory?> _platformParent() async => Platform.isAndroid
      ? getExternalStorageDirectory()
      : getApplicationDocumentsDirectory();

  static Failure<T> _io<T>(String reference, Object? error) => Failure<T>(
    ModelFailure(
      kind: FailureKind.io,
      reference: reference,
      message: error == null ? null : '$error',
    ),
  );

  /// `fyp_bench/`, created with its folders on first use.
  Future<ResultOf<Directory>> root() async {
    final cached = _root;
    if (cached != null) return Success(cached);
    const ref = 'ServiceFileStore.root';
    try {
      final parent = await resolveParent();
      if (parent == null) return _io(ref, 'no storage directory');
      final root = Directory('${parent.path}/$dirName');
      for (final folder in folders) {
        await Directory('${root.path}/$folder').create(recursive: true);
      }
      return Success(_root = root);
    } on FileSystemException catch (e) {
      return _io(ref, e);
    } on MissingPluginException catch (e) {
      return _io(ref, e.message);
    } on PlatformException catch (e) {
      return _io(ref, e.message);
    }
  }

  Future<ResultOf<File>> _file(String relative) async {
    if (relative.split('/').any((part) => part == '..' || part.isEmpty)) {
      return _io('ServiceFileStore.path', relative);
    }
    return switch (await root()) {
      Success(:final value) => Success(File('${value.path}/$relative')),
      Failure(:final failure) => Failure(failure),
    };
  }

  /// The absolute path of [relative].
  Future<ResultOf<String>> absolutePath(String relative) async =>
      switch (await _file(relative)) {
        Success(:final value) => Success(value.path),
        Failure(:final failure) => Failure(failure),
      };

  Future<ResultOf<T>> _guard<T>(
    String relative,
    String reference,
    Future<T> Function(File file) body,
  ) async {
    final File file;
    switch (await _file(relative)) {
      case Success(:final value):
        file = value;
      case Failure(:final failure):
        return Failure(failure);
    }
    try {
      return Success(await body(file));
    } on FileSystemException catch (e) {
      return _io('$reference($relative)', e.osError?.message ?? e.message);
    } on FormatException catch (e) {
      return Failure(
        ModelFailure(
          kind: FailureKind.format,
          reference: '$reference($relative)',
          message: e.message,
        ),
      );
    }
  }

  /// The size of [relative], or null when it does not exist.
  Future<ResultOf<int?>> length(String relative) => _guard(
    relative,
    'ServiceFileStore.length',
    (file) async => file.existsSync() ? file.length() : null,
  );

  /// The text of [relative] (UTF-8), or null when it does not exist.
  Future<ResultOf<String?>> readString(String relative) => _guard(
    relative,
    'ServiceFileStore.readString',
    (file) async => file.existsSync() ? file.readAsString() : null,
  );

  /// The non-empty lines of [relative], or null when it does not exist.
  Future<ResultOf<List<String>?>> readLines(String relative) => _guard(
    relative,
    'ServiceFileStore.readLines',
    (file) async {
      if (!file.existsSync()) return null;
      final lines = await file.readAsLines();
      return <String>[
        for (final line in lines)
          if (line.trim().isNotEmpty) line,
      ];
    },
  );

  /// How many non-empty lines [relative] has (0 when it does not exist),
  /// counted the way HARNESS `bench/receive.py` counts them.
  Future<ResultOf<int>> countLines(String relative) => _guard(
    relative,
    'ServiceFileStore.countLines',
    (file) async {
      if (!file.existsSync()) return 0;
      var count = 0;
      await for (final line
          in file
              .openRead()
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        if (line.trim().isNotEmpty) count++;
      }
      return count;
    },
  );

  /// The files directly inside the folder [relative], sorted by name.
  Future<ResultOf<List<StoredFile>>> list(String relative) => _guard(
    relative,
    'ServiceFileStore.list',
    (file) async {
      final dir = Directory(file.path);
      if (!dir.existsSync()) return const <StoredFile>[];
      final out = <StoredFile>[];
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (name.startsWith('.')) continue;
        out.add((name: name, bytes: await entity.length()));
      }
      out.sort((a, b) => a.name.compareTo(b.name));
      return out;
    },
  );

  /// Appends [lines] to [relative], one per line, and flushes before
  /// returning, so a kill after this call loses nothing.
  Future<ResultOf<void>> appendLines(String relative, List<String> lines) =>
      _guard(relative, 'ServiceFileStore.appendLines', (file) async {
        if (lines.isEmpty) return;
        final handle = await file.open(mode: FileMode.append);
        try {
          await handle.writeString('${lines.join('\n')}\n');
          await handle.flush();
        } finally {
          await handle.close();
        }
      });

  /// When [relative] does not end in a newline, its last line was torn by a
  /// write that did not finish (a kill, a full disk). If [keep] accepts that
  /// tail it is terminated with a newline; otherwise the file is truncated
  /// back to its last newline, so the next append cannot merge into it.
  /// Returns the dropped tail, or null when nothing was dropped.
  Future<ResultOf<String?>> repairTail(
    String relative, {
    required bool Function(String tail) keep,
  }) => _guard(relative, 'ServiceFileStore.repairTail', (file) async {
    if (!file.existsSync()) return null;
    final handle = await file.open(mode: FileMode.append);
    try {
      final length = await handle.length();
      if (length == 0) return null;
      const chunk = 64 * 1024;
      var end = length;
      var lastNewline = -1;
      while (end > 0 && lastNewline < 0) {
        final start = end > chunk ? end - chunk : 0;
        await handle.setPosition(start);
        final bytes = await handle.read(end - start);
        for (var i = bytes.length - 1; i >= 0; i--) {
          if (bytes[i] == 0x0A) {
            lastNewline = start + i;
            break;
          }
        }
        end = start;
      }
      final tailStart = lastNewline + 1;
      if (tailStart >= length) return null;
      await handle.setPosition(tailStart);
      final tail = utf8.decode(
        await handle.read(length - tailStart),
        allowMalformed: true,
      );
      if (tail.trim().isEmpty || keep(tail)) {
        await handle.setPosition(length);
        await handle.writeString('\n');
        await handle.flush();
        return null;
      }
      await handle.truncate(tailStart);
      await handle.flush();
      return tail;
    } finally {
      await handle.close();
    }
  });

  /// When [relative] was last modified, or null when it does not exist.
  Future<ResultOf<DateTime?>> modified(String relative) => _guard(
    relative,
    'ServiceFileStore.modified',
    (file) async => file.existsSync() ? file.lastModifiedSync() : null,
  );

  /// Copies [relative] to [copyRelative] and returns the copy: a snapshot
  /// whose size and lines cannot change while it is read.
  Future<ResultOf<File>> copy(String relative, String copyRelative) async {
    final File target;
    switch (await _file(copyRelative)) {
      case Success(:final value):
        target = value;
      case Failure(:final failure):
        return Failure(failure);
    }
    return _guard(
      relative,
      'ServiceFileStore.copy',
      (file) => file.copy(target.path),
    );
  }

  /// Deletes [relative] if it exists.
  Future<ResultOf<void>> delete(String relative) => _guard(
    relative,
    'ServiceFileStore.delete',
    (file) async {
      if (file.existsSync()) await file.delete();
    },
  );

  /// Replaces [relative] with [content] atomically (write, flush, rename).
  Future<ResultOf<void>> writeString(String relative, String content) =>
      _guard(relative, 'ServiceFileStore.writeString', (file) async {
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(content, flush: true);
        await tmp.rename(file.path);
      });

  /// Opens [relative] for reading, for an upload.
  Future<ResultOf<File>> file(String relative) => _guard(
    relative,
    'ServiceFileStore.file',
    (file) async {
      if (!file.existsSync()) {
        throw FileSystemException('not found', file.path);
      }
      return file;
    },
  );
}

/// The phone's `fyp_bench/` directory.
final Provider<ServiceFileStore> providerServiceFileStore =
    Provider<ServiceFileStore>((ref) => ServiceFileStore.platform());
