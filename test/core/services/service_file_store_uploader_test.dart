/// The `fyp_bench/` store (create, list, append with flush, atomic write,
/// no escape through `..`) and the uploader against a local receiver that
/// answers like HARNESS `bench/receive.py`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/core/services/service_file_store.dart';
import 'package:fyp_bench/core/services/service_uploader.dart';

void main() {
  late Directory tmp;
  late ServiceFileStore store;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('fyp_store_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    store = ServiceFileStore.under(tmp);
  });

  group('ServiceFileStore', () {
    test('creates fyp_bench with its folders', () async {
      final root = (await store.root()).valueOrNull!;
      expect(root.path, '${tmp.path}/fyp_bench');
      for (final folder in ServiceFileStore.folders) {
        expect(Directory('${root.path}/$folder').existsSync(), isTrue);
      }
    });

    test('a missing file reads as null and counts 0 lines', () async {
      expect(await store.readString('plan.json'), const Success<String?>(null));
      expect(
        await store.readLines('x.jsonl'),
        const Success<List<String>?>(null),
      );
      expect(await store.countLines('x.jsonl'), const Success(0));
      expect(await store.length('models/m.gguf'), const Success<int?>(null));
    });

    test('appends lines, counts the non-empty ones, lists files', () async {
      await store.appendLines('results/a.jsonl', <String>['{"a":1}']);
      await store.appendLines('results/a.jsonl', <String>['{"a":2}', '']);
      expect(await store.countLines('results/a.jsonl'), const Success(2));
      expect(
        (await store.readLines('results/a.jsonl')).valueOrNull,
        <String>['{"a":1}', '{"a":2}'],
      );
      await store.writeString('results/b.meta.json', '{}\n');
      final listed = (await store.list('results')).valueOrNull!;
      expect(listed.map((f) => f.name), <String>['a.jsonl', 'b.meta.json']);
      expect(
        File('${tmp.path}/fyp_bench/results/b.meta.json.tmp').existsSync(),
        isFalse,
      );
    });

    test('refuses a path that climbs out', () async {
      final result = await store.readString('../secret');
      expect(result, isA<Failure<String?>>());
      expect((result as Failure<String?>).failure.kind, FailureKind.io);
    });

    test('no storage directory is an io failure', () async {
      final none = ServiceFileStore(() async => null);
      final result = await none.root();
      expect((result as Failure<Directory>).failure.kind, FailureKind.io);
    });
  });

  group('ServiceUploader', () {
    late HttpServer server;
    late String url;
    final received = <String, Object?>{};
    var replyStatus = 201;
    int? lieAboutLines;

    setUp(() async {
      // A widget test elsewhere in the same isolate (very_good test bundles
      // every file into one) installs flutter_test's mock HttpOverrides,
      // which answers every request with 400. These tests need the real
      // client against the local receiver, so lift it for this group only.
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);
      received.clear();
      replyStatus = 201;
      lieAboutLines = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      url = 'http://127.0.0.1:${server.port}/upload';
      server.listen((request) async {
        final body = await utf8.decodeStream(request);
        received
          ..['method'] = request.method
          ..['name'] = request.uri.queryParameters['name']
          ..['token'] = request.headers.value('X-Bench-Token')
          ..['length'] = request.headers.contentLength
          ..['chunked'] = request.headers.chunkedTransferEncoding
          ..['body'] = body;
        final lines = body.split('\n').where((l) => l.trim().isNotEmpty).length;
        request.response.statusCode = replyStatus;
        request.response.write(
          jsonEncode(<String, Object?>{
            'bytes': utf8.encode(body).length,
            'lines': lieAboutLines ?? lines,
          }),
        );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
    });

    Future<File> file() async {
      await store.appendLines('results/r.jsonl', <String>[
        '{"a":1}',
        '{"b":2}',
      ]);
      return File('${tmp.path}/fyp_bench/results/r.jsonl');
    }

    test(
      'PUTs with Content-Length and the token; 201 with matching counts',
      () async {
        final result = await const ServiceUploader().upload(
          receiverUrl: url,
          token: 'tok',
          file: await file(),
          name: 'r.jsonl',
          expectedLines: 2,
        );
        expect(result, isA<Success<UploadReceipt>>());
        expect(result.valueOrNull?.lines, 2);
        expect(received['method'], 'PUT');
        expect(received['name'], 'r.jsonl');
        expect(received['token'], 'tok');
        expect(received['chunked'], isFalse);
        expect(received['length'], 16);
      },
    );

    test('a refusal is an http failure', () async {
      replyStatus = 403;
      final result = await const ServiceUploader().upload(
        receiverUrl: url,
        token: 'wrong',
        file: await file(),
        name: 'r.jsonl',
        expectedLines: 2,
      );
      expect((result as Failure<UploadReceipt>).failure.kind, FailureKind.http);
    });

    test('counts that disagree are a failure', () async {
      lieAboutLines = 1;
      final result = await const ServiceUploader().upload(
        receiverUrl: url,
        token: 'tok',
        file: await file(),
        name: 'r.jsonl',
        expectedLines: 2,
      );
      expect(result, isA<Failure<UploadReceipt>>());
    });

    test('an invalid URL or no receiver is a failure, not a throw', () async {
      final f = await file();
      final bad = await const ServiceUploader().upload(
        receiverUrl: 'not a url',
        token: 't',
        file: f,
        name: 'r.jsonl',
        expectedLines: 2,
      );
      expect(bad, isA<Failure<UploadReceipt>>());
      await server.close(force: true);
      final down = await const ServiceUploader().upload(
        receiverUrl: url,
        token: 't',
        file: f,
        name: 'r.jsonl',
        expectedLines: 2,
      );
      expect((down as Failure<UploadReceipt>).failure.kind, FailureKind.http);
    });
  });
}
