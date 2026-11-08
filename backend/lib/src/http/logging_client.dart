import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../logging/log.dart';
import '../logging/redact.dart';

/// HTTP client for calls to identity providers.
///
/// * debug: method, URL (secrets redacted), status, duration
/// * trace: request/response headers and bodies (secrets redacted)
/// * enforces a timeout and a response size limit, never follows redirects
class LoggingClient extends http.BaseClient {
  LoggingClient(
    this._inner, {
    this.timeout = const Duration(seconds: 10),
    this.maxResponseBytes = 1024 * 1024,
  });

  final http.Client _inner;
  final Duration timeout;
  final int maxResponseBytes;
  final Log _log = Log('upstream');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.followRedirects = false;
    final url = redactUrl(request.url);
    final watch = Stopwatch()..start();
    if (_log.isEnabled(LogLevel.trace)) {
      _log.trace('upstream request', {
        'method': request.method,
        'url': url,
        'headers': redact(request.headers),
        if (request is http.Request) 'body': redactBody(request.body),
      });
    }
    try {
      final response = await _inner.send(request).timeout(timeout);
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > maxResponseBytes) {
          throw const FormatException('upstream response too large');
        }
      }
      final level = response.statusCode >= 400 ? LogLevel.warn : LogLevel.debug;
      final summary = {
        'method': request.method,
        'url': url,
        'status': response.statusCode,
        'durationMs': watch.elapsedMilliseconds,
      };
      level == LogLevel.warn
          ? _log.warn('upstream error response', summary)
          : _log.debug('upstream response', summary);
      if (_log.isEnabled(LogLevel.trace)) {
        _log.trace('upstream response body', {
          ...summary,
          'headers': redact(response.headers),
          'body': redactBody(utf8.decode(bytes, allowMalformed: true)),
        });
      }
      return http.StreamedResponse(
        Stream.value(bytes),
        response.statusCode,
        contentLength: bytes.length,
        request: response.request,
        headers: response.headers,
        reasonPhrase: response.reasonPhrase,
      );
    } on TimeoutException {
      _log.warn('upstream timeout', {
        'method': request.method,
        'url': url,
        'durationMs': watch.elapsedMilliseconds,
      });
      rethrow;
    }
  }

  @override
  void close() => _inner.close();
}
