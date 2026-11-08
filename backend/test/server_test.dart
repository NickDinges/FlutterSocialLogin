import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:social_login_backend/social_login_backend.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Simulated identity providers. Records every upstream request.
class FakeProviders {
  FakeProviders() {
    client = MockClient(_handle);
  }

  final google = TestIssuer(kid: 'g1');
  final apple = TestIssuer(kid: 'a1');
  late final MockClient client;
  final requests = <http.Request>[];
  String nonceForNextToken = 'nonce-123';
  String appleSub = 'apple-sub';

  Future<http.Response> _handle(http.Request r) async {
    requests.add(r);
    final now = DateTime.now().toUtc();
    final url = r.url.toString();
    if (url == 'https://www.googleapis.com/oauth2/v3/certs') {
      return http.Response(google.jwks, 200);
    }
    if (url == 'https://appleid.apple.com/auth/keys') {
      return http.Response(apple.jwks, 200);
    }
    if (url == 'https://oauth2.googleapis.com/token') {
      if (r.bodyFields['code'] != 'good-code') {
        return http.Response('{"error":"invalid_grant"}', 400);
      }
      return _json({
        'access_token': 'ya29.secret-access-token',
        'token_type': 'Bearer',
        'id_token': google.sign({
          'iss': 'https://accounts.google.com',
          'sub': 'google-sub',
          'aud': 'google-client',
          'email': 'ada@example.com',
          'email_verified': true,
          'given_name': 'Ada',
          'family_name': 'Lovelace',
          'iat': epoch(now),
          'exp': epoch(now.add(const Duration(hours: 1))),
          'nonce': nonceForNextToken,
        }),
      });
    }
    if (url == 'https://appleid.apple.com/auth/token') {
      return _json({
        'access_token': 'apple-at',
        'token_type': 'Bearer',
        'id_token': appleToken(now, sub: appleSub),
      });
    }
    if (url == 'https://github.com/login/oauth/access_token') {
      return _json({'access_token': 'gho_secret', 'token_type': 'bearer'});
    }
    if (url == 'https://api.github.com/user') {
      return _json({'id': 42, 'login': 'octo', 'name': 'Octo Cat'});
    }
    if (url == 'https://api.github.com/user/emails') {
      return http.Response(
        jsonEncode([
          {'email': 'other@example.com', 'primary': false, 'verified': true},
          {'email': 'octo@example.com', 'primary': true, 'verified': true},
        ]),
        200,
      );
    }
    return http.Response('not found', 404);
  }

  String appleToken(
    DateTime now, {
    String sub = 'apple-sub',
    String nonce = 'nonce-123',
  }) => apple.sign({
    'iss': 'https://appleid.apple.com',
    'sub': sub,
    'aud': 'com.example.app',
    'email': 'x@privaterelay.appleid.com',
    'email_verified': 'true',
    'iat': epoch(now),
    'exp': epoch(now.add(const Duration(minutes: 10))),
    'nonce': nonce,
  });

  static http.Response _json(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  late HttpServer server;
  late Uri base;
  late FakeProviders providers;
  late StringBuffer audit;
  late StringBuffer logs;
  final (applePem, _) = generateAppleKey();

  Future<void> start({
    LogLevel level = LogLevel.trace,
    int rateLimit = 100,
  }) async {
    providers = FakeProviders();
    audit = StringBuffer();
    logs = StringBuffer();
    configureLogging(level: level, sink: logs);
    final config = BackendConfig.fromEnvironment({
      'RATE_LIMIT_PER_MINUTE': '$rateLimit',
      'GOOGLE_CLIENT_IDS': 'google-client',
      'GOOGLE_REDIRECT_URIS': 'com.googleusercontent.apps.x:/oauth2redirect',
      'APPLE_CLIENT_IDS': 'com.example.app,com.example.web',
      'APPLE_REDIRECT_URIS': 'https://api.example/auth/bridge/apple',
      'APPLE_APP_CALLBACK': 'com.example.app:/apple',
      'APPLE_ANDROID_PACKAGE': 'com.example.app',
      'APPLE_TEAM_ID': 'TEAM',
      'APPLE_KEY_ID': 'KEY',
      'APPLE_PRIVATE_KEY': applePem,
      'GITHUB_CLIENT_ID': 'gh-client',
      'GITHUB_CLIENT_SECRET': 'gh-secret-value',
      'GITHUB_REDIRECT_URIS': 'com.example.app:/github',
    });
    final handler = buildHandler(
      config: config,
      audit: AuditLog(sink: audit),
      httpClient: providers.client,
    );
    server = await shelf_io.serve(handler, InternetAddress.loopbackIPv4, 0);
    base = Uri.parse('http://127.0.0.1:${server.port}');
  }

  tearDown(() => server.close(force: true));

  Future<http.Response> post(
    String path,
    Map<String, Object?> body, {
    Map<String, String>? headers,
  }) => http.post(
    base.resolve(path),
    headers: {
      'content-type': 'application/json',
      'user-agent': 'social-login-test',
      ...?headers,
    },
    body: jsonEncode(body),
  );

  Map<String, Object?> googleRequest({String code = 'good-code'}) => {
    'provider': 'google',
    'clientId': 'google-client',
    'code': code,
    'codeVerifier': 'v' * 43,
    'redirectUri': 'com.googleusercontent.apps.x:/oauth2redirect',
    'nonce': 'nonce-123',
  };

  List<Map<String, Object?>> auditEntries() => const LineSplitter()
      .convert(audit.toString())
      .map((l) => jsonDecode(l) as Map<String, Object?>)
      .toList();

  group('POST /auth/social', () {
    test(
      'Google: exchanges code, verifies ID token, issues session, writes audit',
      () async {
        await start();
        final response = await post('/auth/social', googleRequest());
        expect(response.statusCode, 200, reason: response.body);
        final body = jsonDecode(response.body) as Map<String, Object?>;
        expect(body['sessionToken'], isA<String>());
        expect(body['user'], containsPair('sub', 'google-sub'));
        expect(body['user'], containsPair('email_verified', true));
        expect(response.headers['x-request-id'], isNotEmpty);
        expect(response.headers['cache-control'], 'no-store');

        final tokenRequest = providers.requests.firstWhere(
          (r) => r.url.host == 'oauth2.googleapis.com',
        );
        expect(tokenRequest.bodyFields['code_verifier'], 'v' * 43);
        expect(tokenRequest.followRedirects, isFalse);

        final entry = auditEntries().single;
        expect(entry['event'], 'login.success');
        expect(entry['provider'], 'google');
        expect(entry['email'], 'ada@example.com');
        expect(entry['sourceIp'], '127.0.0.1');
        expect(entry['newUser'], true);
        expect(entry['requestId'], response.headers['x-request-id']);
        expect(DateTime.tryParse(entry['timestamp']! as String), isNotNull);

        // Session works for /me and logout revokes it.
        final auth = {'authorization': 'Bearer ${body['sessionToken']}'};
        final me = await http.get(base.resolve('/me'), headers: auth);
        expect(me.statusCode, 200);
        expect(jsonDecode(me.body), containsPair('provider', 'google'));
        expect(
          (await http.post(
            base.resolve('/auth/logout'),
            headers: auth,
          )).statusCode,
          204,
        );
        expect(
          (await http.get(base.resolve('/me'), headers: auth)).statusCode,
          401,
        );
        expect(auditEntries().last['event'], 'logout');
      },
    );

    test('second login of the same subject is not a new user', () async {
      await start();
      await post('/auth/social', googleRequest());
      final second =
          jsonDecode((await post('/auth/social', googleRequest())).body) as Map;
      expect(second['newUser'], false);
    });

    test('nonce mismatch is rejected and audited as failure', () async {
      await start();
      providers.nonceForNextToken = 'replayed-nonce';
      final response = await post('/auth/social', googleRequest());
      expect(response.statusCode, 401);
      expect(jsonDecode(response.body), {
        'error': 'invalid_nonce',
        'requestId': response.headers['x-request-id'],
      });
      final entry = auditEntries().single;
      expect(entry['event'], 'login.failure');
      expect(entry['reason'], 'invalid_nonce');
      expect(entry['sourceIp'], '127.0.0.1');
    });

    test(
      'rejects redirect URIs outside the allow-list and unknown clients',
      () async {
        await start();
        final bad = await post('/auth/social', {
          ...googleRequest(),
          'redirectUri': 'com.evil.app:/cb',
        });
        expect(jsonDecode(bad.body)['error'], 'redirect_uri_not_allowed');
        final client = await post('/auth/social', {
          ...googleRequest(),
          'clientId': 'evil',
        });
        expect(jsonDecode(client.body)['error'], 'invalid_client');
        expect(providers.requests, isEmpty, reason: 'nothing sent upstream');
      },
    );

    test('invalid code -> token_exchange_failed', () async {
      await start();
      final response = await post('/auth/social', googleRequest(code: 'bad'));
      expect(jsonDecode(response.body)['error'], 'token_exchange_failed');
    });

    test('malformed bodies are rejected', () async {
      await start();
      final notJson = await http.post(base.resolve('/auth/social'), body: 'x');
      expect(notJson.statusCode, 400);
      final huge = await post('/auth/social', {
        ...googleRequest(),
        'code': 'a' * 20000,
      });
      expect(huge.statusCode, 400);
      final unknown = await post('/auth/social', {
        ...googleRequest(),
        'provider': 'myspace',
      });
      expect(jsonDecode(unknown.body)['error'], 'unsupported_provider');
    });

    test(
      'Apple native: verifies device token, redeems code with ES256 secret',
      () async {
        await start();
        final response = await post('/auth/social', {
          'provider': 'apple',
          'clientId': 'com.example.app',
          'code': 'apple-code',
          'nonce': 'nonce-123',
          'idToken': providers.appleToken(DateTime.now().toUtc()),
          'user': {'givenName': 'Ada', 'familyName': 'Lovelace'},
        });
        expect(response.statusCode, 200, reason: response.body);
        final user = (jsonDecode(response.body) as Map)['user'] as Map;
        expect(user['given_name'], 'Ada');
        expect(user['email_verified'], true);

        final tokenRequest = providers.requests.firstWhere(
          (r) => r.url.path == '/auth/token',
        );
        final secret = Jwt.parse(tokenRequest.bodyFields['client_secret']!);
        expect(secret.algorithm, 'ES256');
        expect(secret.claims['sub'], 'com.example.app');
      },
    );

    test(
      'Apple native: subject mismatch between device and server token',
      () async {
        await start();
        providers.appleSub = 'someone-else';
        final response = await post('/auth/social', {
          'provider': 'apple',
          'clientId': 'com.example.app',
          'code': 'apple-code',
          'nonce': 'nonce-123',
          'idToken': providers.appleToken(DateTime.now().toUtc()),
        });
        expect(jsonDecode(response.body)['error'], 'subject_mismatch');
      },
    );

    test('GitHub: profile and primary verified e-mail', () async {
      await start();
      final response = await post('/auth/social', {
        'provider': 'github',
        'clientId': 'gh-client',
        'code': 'c',
        'codeVerifier': 'v' * 43,
        'redirectUri': 'com.example.app:/github',
        'nonce': 'n',
      });
      expect(response.statusCode, 200, reason: response.body);
      final user = (jsonDecode(response.body) as Map)['user'] as Map;
      expect(user, containsPair('sub', '42'));
      expect(user, containsPair('email', 'octo@example.com'));
      final exchange = providers.requests.first;
      expect(exchange.bodyFields['client_secret'], 'gh-secret-value');
      expect(auditEntries().single['email'], 'octo@example.com');
    });
  });

  group('logging', () {
    test('secrets never appear in any log line, even at trace level', () async {
      await start(level: LogLevel.trace);
      final response = await post('/auth/social', googleRequest());
      final token =
          (jsonDecode(response.body) as Map)['sessionToken'] as String;
      final output = logs.toString();
      for (final secret in [
        'good-code',
        'v' * 43,
        'nonce-123',
        'ya29.secret-access-token',
        token,
        providers.requests.first.bodyFields['code']!,
      ]) {
        expect(output, isNot(contains(secret)), reason: 'leaked: $secret');
      }
      // Personal data is masked outside the audit log.
      expect(output, isNot(contains('ada@example.com')));
      expect(output, contains('a***@example.com'));
      // Trace shows the wire, debug the decision path.
      expect(output, contains('"level":"TRACE"'));
      expect(output, contains('upstream request'));
      expect(output, contains('jwt signature valid'));
      // Every line of the request carries its id and the client IP.
      final rid = response.headers['x-request-id']!;
      final requestLines = output
          .split('\n')
          .where((l) => l.contains('"logger":"provider.google"'));
      expect(requestLines, isNotEmpty);
      expect(
        requestLines.every((l) => l.contains(rid) && l.contains('127.0.0.1')),
        isTrue,
      );
    });

    test('info level: one access log line, no debug/trace', () async {
      await start(level: LogLevel.info);
      await post('/auth/social', googleRequest());
      final output = logs.toString();
      expect(output, isNot(contains('"level":"DEBUG"')));
      expect(output, isNot(contains('"level":"TRACE"')));
      expect(output, contains('"msg":"request"'));
      expect(output, contains('"msg":"login.success"'));
    });

    test(
      'debug level shows rejection details that the client does not get',
      () async {
        await start(level: LogLevel.debug);
        final response = await post('/auth/social', {
          ...googleRequest(),
          'redirectUri': 'com.evil.app:/x',
        });
        expect(response.body, isNot(contains('com.evil.app')));
        expect(
          logs.toString(),
          contains('com.evil.app:/x is not in the allow-list'),
        );
        expect(logs.toString(), isNot(contains('"level":"TRACE"')));
      },
    );
  });

  group('bridge', () {
    test(
      'Apple form_post is forwarded to the configured callback only',
      () async {
        await start();
        final client = HttpClient();
        final request = await client.postUrl(
          base.resolve('/auth/bridge/apple'),
        );
        request.followRedirects = false;
        request.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
        );
        request.write(
          'code=abc&state=xyz&id_token=secret&redirect=https%3A%2F%2Fevil.example'
          '&user=${Uri.encodeQueryComponent('{"name":{"firstName":"Ada"}}')}',
        );
        final response = await request.close();
        expect(response.statusCode, 302);
        final location = Uri.parse(response.headers.value('location')!);
        expect(location.scheme, 'com.example.app');
        expect(location.path, '/apple');
        expect(
          location.queryParameters.keys,
          unorderedEquals(['code', 'state', 'user']),
        );
        client.close();
      },
    );

    test('Android gets an intent:// URL for the configured package', () async {
      await start();
      final client = HttpClient();
      final request = await client.getUrl(
        base.resolve('/auth/bridge/apple?code=a&state=b'),
      );
      request.followRedirects = false;
      request.headers.set('user-agent', 'Mozilla/5.0 (Linux; Android 15)');
      final response = await request.close();
      expect(
        response.headers.value('location'),
        'intent:///apple?code=a&state=b#Intent;scheme=com.example.app;package=com.example.app;end',
      );
      client.close();
    });

    test('unknown provider -> 404 (no open redirect)', () async {
      await start();
      final response = await http.get(
        base.resolve('/auth/bridge/google?code=x'),
      );
      expect(response.statusCode, 404);
    });
  });

  test('rate limit per IP on /auth/*', () async {
    await start(rateLimit: 3);
    final statuses = [
      for (var i = 0; i < 5; i++)
        (await post('/auth/social', {'provider': 'x'})).statusCode,
    ];
    expect(statuses.take(3), everyElement(400));
    expect(statuses.skip(3), everyElement(429));
    expect((await http.get(base.resolve('/healthz'))).statusCode, 200);
    expect(
      auditEntries().where((e) => e['event'] == 'rate_limited'),
      hasLength(1),
    );
  });

  test('healthz reports providers without secrets', () async {
    await start();
    final body = (await http.get(base.resolve('/healthz'))).body;
    expect(
      jsonDecode(body),
      containsPair('providers', ['google', 'apple', 'github']),
    );
    expect(body, isNot(contains('gh-secret-value')));
  });
}
