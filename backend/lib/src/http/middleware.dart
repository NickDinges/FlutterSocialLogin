import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shelf/shelf.dart';

import '../logging/audit_log.dart';
import '../logging/log.dart';
import '../logging/redact.dart';
import 'client_ip.dart';

final _random = Random.secure();

String newRequestId() =>
    base64Url.encode(List.generate(12, (_) => _random.nextInt(256)));

extension RequestContext on Request {
  String get requestId => context['requestId']! as String;
  String get clientIp => context['clientIp']! as String;
  String? get userAgent {
    final ua = headers['user-agent'];
    if (ua == null) return null;
    return ua.length > 256 ? ua.substring(0, 256) : ua;
  }
}

Response jsonResponse(
  int status,
  Object body, {
  Map<String, String>? headers,
}) => Response(
  status,
  body: jsonEncode(body),
  headers: {'content-type': 'application/json; charset=utf-8', ...?headers},
);

/// Assigns a request id, resolves the client IP and runs the rest of the
/// pipeline in a zone so every log line of this request carries both.
/// The id is returned as `X-Request-Id` (and in error bodies) so a user or
/// the app can report it and you can grep for it.
Middleware requestContext(Set<String> trustedProxies) =>
    (inner) => (request) {
      final requestId = newRequestId();
      final ip = resolveClientIp(request, trustedProxies);
      final updated = request.change(
        context: {'requestId': requestId, 'clientIp': ip},
      );
      return runZoned(() async {
        final response = await inner(updated);
        return response.change(headers: {'x-request-id': requestId});
      }, zoneValues: {requestIdZoneKey: requestId, clientIpZoneKey: ip});
    };

/// One `info` line per request (warn for 4xx, error for 5xx). At trace
/// level also the (redacted) request headers.
Middleware accessLog() {
  final log = Log('http');
  return (inner) => (request) async {
    final watch = Stopwatch()..start();
    log.trace('request received', {
      'method': request.method,
      'path': '/${request.url.path}',
      'query': request.url.hasQuery ? redactUrl(request.url) : null,
      'headers': redact(request.headers),
    });
    final response = await inner(request);
    final fields = {
      'method': request.method,
      'path': '/${request.url.path}',
      'status': response.statusCode,
      'durationMs': watch.elapsedMilliseconds,
      'userAgent': request.userAgent,
    };
    if (response.statusCode >= 500) {
      log.error('request failed', fields);
    } else if (response.statusCode >= 400) {
      log.warn('request rejected', fields);
    } else {
      log.info('request', fields);
    }
    return response;
  };
}

/// Responses never get cached, sniffed, framed or leak a referrer.
Middleware securityHeaders() =>
    (inner) => (request) async {
      final response = await inner(request);
      return response.change(
        headers: {
          'cache-control': 'no-store',
          'pragma': 'no-cache',
          'x-content-type-options': 'nosniff',
          'referrer-policy': 'no-referrer',
          'x-frame-options': 'DENY',
          'content-security-policy':
              "default-src 'none'; frame-ancestors 'none'",
          'strict-transport-security': 'max-age=63072000; includeSubDomains',
        },
      );
    };

/// Turns unexpected exceptions into a generic 500. Details (incl. stack
/// trace) only go to the log, together with the request id.
Middleware errorHandler() {
  final log = Log('http');
  return (inner) => (request) async {
    try {
      return await inner(request);
    } on HijackException {
      rethrow;
    } on Object catch (e, stack) {
      log.error(
        'unhandled exception',
        {'path': '/${request.url.path}'},
        e,
        stack,
      );
      return jsonResponse(500, {
        'error': 'internal_error',
        'requestId': request.requestId,
      });
    }
  };
}

/// Simple per-IP fixed-window rate limit for the auth endpoints.
/// For multiple instances use a shared store (e.g. Redis) or the proxy.
Middleware rateLimit({
  required int perMinute,
  required AuditLog audit,
  bool Function(Request)? applies,
  DateTime Function()? clock,
}) {
  final log = Log('ratelimit');
  final now = clock ?? DateTime.now;
  final windows = <String, (int, int)>{}; // ip -> (minute, count)
  return (inner) => (request) {
    if (applies != null && !applies(request)) return inner(request);
    final minute = now().millisecondsSinceEpoch ~/ 60000;
    final ip = request.clientIp;
    final (windowMinute, count) = windows[ip] ?? (minute, 0);
    final current = windowMinute == minute ? count + 1 : 1;
    windows[ip] = (minute, current);
    if (windows.length > 10000) {
      windows.removeWhere((_, v) => v.$1 != minute);
    }
    if (current > perMinute) {
      log.warn('rate limit exceeded', {
        'path': '/${request.url.path}',
        'count': current,
      });
      if (current == perMinute + 1) {
        audit.rateLimited(clientIp: ip, path: '/${request.url.path}');
      }
      return jsonResponse(
        429,
        {'error': 'rate_limited', 'requestId': request.requestId},
        headers: {'retry-after': '60'},
      );
    }
    log.trace('rate limit ok', {'count': current, 'limit': perMinute});
    return inner(request);
  };
}

/// Reads a JSON object body with a size limit and content-type check.
Future<Map<String, Object?>> readJsonBody(
  Request request, {
  int maxBytes = 16 * 1024,
}) async {
  final type = request.mimeType;
  if (type != 'application/json') {
    throw const FormatException('content-type must be application/json');
  }
  final length = request.contentLength;
  if (length != null && length > maxBytes) {
    throw const FormatException('body too large');
  }
  final bytes = <int>[];
  await for (final chunk in request.read()) {
    bytes.addAll(chunk);
    if (bytes.length > maxBytes) throw const FormatException('body too large');
  }
  final decoded = jsonDecode(utf8.decode(bytes));
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('body must be a JSON object');
  }
  return decoded;
}
