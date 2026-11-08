import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';

import 'redact.dart';

/// Log levels used by the backend.
///
/// * `error`: unexpected failures (with stack trace), needs attention.
/// * `warn`: rejected/suspicious requests, misconfiguration, upstream errors.
/// * `info`: one line per request, startup summary, audit events (masked).
/// * `debug`: the decision path of a sign-in: which provider, which checks
///   ran, timings of token exchange / JWKS, why something was rejected.
/// * `trace`: everything on the wire: incoming headers, (redacted) request
///   and upstream request/response bodies, JWT headers and claims (redacted),
///   JWKS key ids. Very verbose - only for local debugging.
///
/// Secrets are redacted at every level; personal data (e-mail, names) is
/// masked everywhere except in the dedicated audit log.
enum LogLevel {
  trace(Level.FINEST),
  debug(Level.FINE),
  info(Level.INFO),
  warn(Level.WARNING),
  error(Level.SEVERE);

  const LogLevel(this.level);
  final Level level;

  static LogLevel parse(String? value) => LogLevel.values.firstWhere(
    (l) => l.name == value?.trim().toLowerCase(),
    orElse: () => LogLevel.info,
  );

  static String nameOf(Level level) {
    if (level <= Level.FINEST) return 'TRACE';
    if (level <= Level.FINE) return 'DEBUG';
    if (level <= Level.INFO) return 'INFO';
    if (level <= Level.WARNING) return 'WARN';
    return 'ERROR';
  }
}

enum LogFormat { json, text }

/// Keys of the request context carried through the zone of each request.
const Symbol requestIdZoneKey = #socialLoginRequestId;
const Symbol clientIpZoneKey = #socialLoginClientIp;

/// Structured logger with `trace`/`debug` on top of `package:logging`.
class Log {
  Log(String name) : _logger = Logger(name);

  final Logger _logger;

  bool isEnabled(LogLevel level) => _logger.isLoggable(level.level);

  void trace(String message, [Map<String, Object?>? fields]) =>
      _log(LogLevel.trace, message, fields);
  void debug(String message, [Map<String, Object?>? fields]) =>
      _log(LogLevel.debug, message, fields);
  void info(String message, [Map<String, Object?>? fields]) =>
      _log(LogLevel.info, message, fields);
  void warn(String message, [Map<String, Object?>? fields, Object? error]) =>
      _log(LogLevel.warn, message, fields, error);
  void error(
    String message, [
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stack,
  ]) => _log(LogLevel.error, message, fields, error, stack);

  /// Measures [action] and logs its duration at debug level.
  Future<T> timed<T>(
    String message,
    Future<T> Function() action, [
    Map<String, Object?>? fields,
  ]) async {
    final watch = Stopwatch()..start();
    try {
      return await action();
    } finally {
      debug(message, {...?fields, 'durationMs': watch.elapsedMilliseconds});
    }
  }

  void _log(
    LogLevel level,
    String message,
    Map<String, Object?>? fields, [
    Object? error,
    StackTrace? stack,
  ]) {
    if (!_logger.isLoggable(level.level)) return;
    _logger.log(
      level.level,
      LogEvent(message, fields ?? const {}),
      error,
      stack,
    );
  }
}

class LogEvent {
  const LogEvent(this.message, this.fields);
  final String message;
  final Map<String, Object?> fields;

  @override
  String toString() => message;
}

StreamSubscription<LogRecord>? _subscription;

/// Configures the root logger. Returns a function that flushes and stops.
void configureLogging({
  required LogLevel level,
  LogFormat format = LogFormat.json,
  StringSink? sink,
}) {
  final out = sink ?? stdout;
  hierarchicalLoggingEnabled = false;
  Logger.root.level = level.level;
  _subscription?.cancel();
  _subscription = Logger.root.onRecord.listen(
    (record) => out.writeln(formatRecord(record, format)),
  );
}

/// Formats one record. Secret fields are redacted and personal data masked
/// here, centrally.
String formatRecord(LogRecord record, LogFormat format) {
  final event = record.object is LogEvent
      ? record.object! as LogEvent
      : LogEvent(record.message, const {});
  final requestId = record.zone?[requestIdZoneKey] as String?;
  final clientIp = record.zone?[clientIpZoneKey] as String?;
  final fields = redact(event.fields) as Map<String, Object?>;
  final error = record.error;

  if (format == LogFormat.json) {
    return jsonEncode({
      'ts': record.time.toUtc().toIso8601String(),
      'level': LogLevel.nameOf(record.level),
      'logger': record.loggerName,
      'msg': event.message,
      'requestId': ?requestId,
      'ip': ?clientIp,
      if (fields.isNotEmpty) 'fields': fields,
      if (error != null) 'error': _describeError(error),
      if (record.stackTrace != null) 'stack': record.stackTrace.toString(),
    }, toEncodable: (o) => o.toString());
  }

  final buffer = StringBuffer()
    ..write(record.time.toUtc().toIso8601String())
    ..write(' ${LogLevel.nameOf(record.level).padRight(5)}')
    ..write(' [${record.loggerName}]');
  if (requestId != null) buffer.write(' rid=$requestId');
  if (clientIp != null) buffer.write(' ip=$clientIp');
  buffer.write(' ${event.message}');
  fields.forEach((k, v) {
    buffer.write(
      ' $k=${v is String ? v : jsonEncode(v, toEncodable: (o) => o.toString())}',
    );
  });
  if (error != null) buffer.write(' error="${_describeError(error)}"');
  if (record.stackTrace != null) buffer.write('\n${record.stackTrace}');
  return buffer.toString();
}

/// Exception messages may contain URLs with codes; only the type and a
/// redacted message are logged.
String _describeError(Object error) {
  final text = error.toString();
  final cleaned = text.replaceAllMapped(
    RegExp(
      r'((?:code|token|secret|verifier|nonce|state)[^=&\s]*)=([^&\s]+)',
      caseSensitive: false,
    ),
    (m) => '${m[1]}=<redacted>',
  );
  return '${error.runtimeType}: $cleaned';
}
