/// Uploads a results file to the Mac receiver, HARNESS `bench/receive.py`
/// (docs/DESIGN.md D13, §6.3).
///
/// `PUT <receiver_url>?name=<file>` with `X-Bench-Token` and an explicit
/// `Content-Length`: Python's `BaseHTTPRequestHandler` cannot read a chunked
/// body. The receiver replies `201 {"bytes", "lines"}`, and the upload only
/// counts when both match what the phone sent. `dart:io` `HttpClient`, no
/// `http` or `dio` package.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fyp_bench/core/result/result_of.dart';

/// What the receiver acknowledged.
typedef UploadReceipt = ({int bytes, int lines});

/// The uploader.
class ServiceUploader {
  /// Creates the uploader.
  const ServiceUploader({
    // house:allow raw-duration — a LAN connect either happens fast or not.
    this.connectTimeout = const Duration(seconds: 5),
    // house:allow raw-duration — a samples file is a few MB over Wi-Fi.
    this.replyTimeout = const Duration(seconds: 120),
  });

  /// How long to wait for the TCP connection.
  final Duration connectTimeout;

  /// How long to wait for the reply after the body is sent.
  final Duration replyTimeout;

  /// Uploads [file] as [name] to [receiverUrl] with [token]; succeeds only
  /// on 201 with the receiver's `bytes` and `lines` equal to the file's size
  /// and [expectedLines].
  Future<ResultOf<UploadReceipt>> upload({
    required String receiverUrl,
    required String token,
    required File file,
    required String name,
    required int expectedLines,
  }) async {
    final ref = 'ServiceUploader.upload($name)';
    Failure<UploadReceipt> fail(String message) => Failure(
      ModelFailure(kind: FailureKind.http, reference: ref, message: message),
    );
    final base = Uri.tryParse(receiverUrl);
    if (base == null || !base.hasScheme || base.host.isEmpty) {
      return fail('invalid receiver URL');
    }
    final url = base.replace(
      queryParameters: <String, String>{...base.queryParameters, 'name': name},
    );
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final length = await file.length();
      final request = await client.putUrl(url);
      request.headers
        ..contentType = ContentType('application', 'x-ndjson', charset: 'utf-8')
        ..set('X-Bench-Token', token);
      request.contentLength = length;
      await request.addStream(file.openRead());
      final response = await request.close().timeout(replyTimeout);
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.created) {
        return fail('status ${response.statusCode}: $text');
      }
      final reply = jsonDecode(text);
      if (reply is! Map<String, Object?>) return fail('reply is not an object');
      final bytes = reply['bytes'];
      final lines = reply['lines'];
      if (bytes is! int || lines is! int) return fail('reply lacks counts');
      if (bytes != length || lines != expectedLines) {
        return fail(
          'receiver counted $bytes bytes / $lines lines, '
          'sent $length / $expectedLines',
        );
      }
      return Success((bytes: bytes, lines: lines));
    } on SocketException catch (e) {
      return fail(e.message);
    } on HttpException catch (e) {
      return fail(e.message);
    } on TimeoutException {
      return fail('timed out');
    } on FormatException catch (e) {
      return fail('bad reply: ${e.message}');
    } on FileSystemException catch (e) {
      return Failure(
        ModelFailure(kind: FailureKind.io, reference: ref, message: e.message),
      );
    } finally {
      client.close(force: true);
    }
  }
}

/// The uploader.
final Provider<ServiceUploader> providerServiceUploader =
    Provider<ServiceUploader>((ref) => const ServiceUploader());
