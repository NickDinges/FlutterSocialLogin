import 'dart:convert';
import 'dart:io';

import 'log.dart';

/// Security audit trail: who signed in with which provider, when and from
/// where. Written as JSON lines to a dedicated file (unmasked), and
/// additionally as a masked `info` line to the normal log.
///
/// Contains personal data (e-mail, IP address). Restrict file access,
/// rotate it and define a retention period (see README, "Datenschutz").
class AuditLog {
  AuditLog({StringSink? sink, DateTime Function()? clock})
    : _sink = sink,
      _path = null,
      _clock = clock ?? DateTime.now;

  /// Opens (appends to) [path], creating parent directories. The file is
  /// created with the process umask; run the service with `umask 077` or
  /// restrict the directory (see docs/tls-setup.md).
  AuditLog.toFile(String path, {DateTime Function()? clock})
    : _path = path,
      _sink = _open(path),
      _clock = clock ?? DateTime.now;

  static IOSink _open(String path) {
    final file = File(path)..parent.createSync(recursive: true);
    return file.openWrite(mode: FileMode.append);
  }

  final String? _path;
  StringSink? _sink;
  final DateTime Function() _clock;
  final Log _log = Log('audit');

  void loginSucceeded({
    required String provider,
    required String subject,
    required String userId,
    required String? email,
    required bool? emailVerified,
    required String clientIp,
    required String clientId,
    required bool newUser,
    String? userAgent,
    String? requestId,
    int? durationMs,
  }) => _write('login.success', {
    'provider': provider,
    'email': email,
    'emailVerified': emailVerified,
    'subject': subject,
    'userId': userId,
    'newUser': newUser,
    'clientId': clientId,
    'sourceIp': clientIp,
    'userAgent': userAgent,
    'requestId': requestId,
    'durationMs': durationMs,
  });

  void loginFailed({
    required String? provider,
    required String reason,
    required String clientIp,
    String? email,
    String? userAgent,
    String? requestId,
  }) => _write('login.failure', {
    'provider': provider,
    'reason': reason,
    'email': email,
    'sourceIp': clientIp,
    'userAgent': userAgent,
    'requestId': requestId,
  });

  void logout({
    required String userId,
    required String provider,
    required String? email,
    required String clientIp,
    String? requestId,
  }) => _write('logout', {
    'provider': provider,
    'email': email,
    'userId': userId,
    'sourceIp': clientIp,
    'requestId': requestId,
  });

  void rateLimited({required String clientIp, required String path}) =>
      _write('rate_limited', {'sourceIp': clientIp, 'path': path});

  void _write(String event, Map<String, Object?> fields) {
    final entry = {
      'timestamp': _clock().toUtc().toIso8601String(),
      'event': event,
      for (final e in fields.entries)
        if (e.value != null) e.key: e.value,
    };
    _sink?.writeln(jsonEncode(entry));
    // The general log gets the same event with personal data masked.
    _log.info(event, entry);
  }

  /// Re-opens the file after an external rotation (logrotate, newsyslog).
  /// Triggered by `SIGHUP` in `bin/server.dart`.
  Future<void> reopen() async {
    final path = _path;
    if (path == null) return;
    final old = _sink;
    _sink = _open(path);
    if (old is IOSink) {
      await old.flush();
      await old.close();
    }
    _log.info('audit log reopened', {'path': path});
  }

  Future<void> close() async {
    final sink = _sink;
    if (sink is IOSink) {
      await sink.flush();
      await sink.close();
    }
  }
}
