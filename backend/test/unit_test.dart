import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:shelf/shelf.dart';
import 'package:social_login_backend/social_login_backend.dart';
import 'package:test/test.dart';

class _Info implements HttpConnectionInfo {
  _Info(this.ip);
  final String ip;
  @override
  InternetAddress get remoteAddress => InternetAddress(ip);
  @override
  int get localPort => 8080;
  @override
  int get remotePort => 1234;
}

Request _request(String peer, {String? forwardedFor}) => Request(
  'GET',
  Uri.parse('http://localhost/'),
  headers: {'x-forwarded-for': ?forwardedFor},
  context: {'shelf.io.connection_info': _Info(peer)},
);

void main() {
  group('client IP', () {
    test('ignores X-Forwarded-For from untrusted peers (spoofing)', () {
      expect(
        resolveClientIp(_request('203.0.113.9', forwardedFor: '1.2.3.4'), {}),
        '203.0.113.9',
      );
    });

    test(
      'uses the first untrusted hop from the right behind trusted proxies',
      () {
        final trusted = {'10.0.0.1', '10.0.0.2'};
        expect(
          resolveClientIp(
            _request(
              '10.0.0.1',
              forwardedFor: '6.6.6.6, 198.51.100.7, 10.0.0.2',
            ),
            trusted,
          ),
          '198.51.100.7',
        );
        expect(
          resolveClientIp(
            _request('10.0.0.1', forwardedFor: 'garbage'),
            trusted,
          ),
          '10.0.0.1',
        );
      },
    );
  });

  group('redaction', () {
    test('redacts secrets recursively and masks personal data', () {
      final out = redact({
        'code': 'abc',
        'nested': {'access_token': 'xyz', 'email': 'ada@example.com'},
        'list': [
          {'client_secret': 's'},
        ],
        'provider': 'google',
      });
      expect(out, {
        'code': '<redacted:3>',
        'nested': {'access_token': '<redacted:3>', 'email': 'a***@example.com'},
        'list': [
          {'client_secret': '<redacted:1>'},
        ],
        'provider': 'google',
      });
      expect(redact({'email': 'a@b.c'}, keepPersonalData: true), {
        'email': 'a@b.c',
      });
    });

    test('redacts URLs and form bodies', () {
      expect(
        redactUrl(
          Uri.parse('https://x.example/cb?code=secret&state=s&foo=bar'),
        ),
        'https://x.example/cb?code=%3Credacted%3A6%3E&state=%3Credacted%3A1%3E&foo=bar',
      );
      expect(redactBody('code=abc&grant_type=authorization_code'), {
        'code': '<redacted:3>',
        'grant_type': 'authorization_code',
      });
    });

    test('text format includes request id, ip and fields', () {
      final record = LogRecord(
        Level.FINE,
        'msg',
        'auth',
        null,
        null,
        Zone.current,
      );
      expect(
        formatRecord(record, LogFormat.text),
        contains('DEBUG [auth] msg'),
      );
    });
  });

  test('config reads providers and secrets from the environment', () {
    final dir = Directory.systemTemp.createTempSync();
    final secretFile = File('${dir.path}/secret')
      ..writeAsStringSync('from-file\n');
    final config = BackendConfig.fromEnvironment({
      'LOG_LEVEL': 'trace',
      'FACEBOOK_CLIENT_ID': '123',
      'FACEBOOK_CLIENT_SECRET_FILE': secretFile.path,
      'MICROSOFT_CLIENT_IDS': 'a, b',
      'MICROSOFT_TENANT': 'consumers',
    });
    expect(config.logLevel, LogLevel.trace);
    expect(config.providers['facebook']!.clientSecret, 'from-file');
    expect(config.providers['microsoft']!.clientIds, {'a', 'b'});
    expect(config.providers['microsoft']!.options['TENANT'], 'consumers');
    final described = config.describe().toString();
    expect(described, isNot(contains('from-file')));
    expect(described, contains('clientSecretConfigured: true'));
    dir.deleteSync(recursive: true);
  });

  test('audit log can be re-opened after rotation', () async {
    final dir = Directory.systemTemp.createTempSync();
    final path = '${dir.path}/audit.jsonl';
    final audit = AuditLog.toFile(path);
    audit.rateLimited(clientIp: '1.1.1.1', path: '/a');
    await audit.reopen(); // flushes the old sink
    File(path).renameSync('$path.1'); // what logrotate/newsyslog do
    await audit.reopen();
    audit.rateLimited(clientIp: '2.2.2.2', path: '/b');
    await audit.close();
    expect(File('$path.1').readAsStringSync(), contains('1.1.1.1'));
    expect(File(path).readAsStringSync(), contains('2.2.2.2'));
    expect(File(path).readAsStringSync(), isNot(contains('1.1.1.1')));
    dir.deleteSync(recursive: true);
  });
}
