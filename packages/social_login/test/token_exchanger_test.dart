import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:social_login/social_login.dart';

import 'support/fakes.dart';

void main() {
  final redirect = Uri.parse('com.example.app:/oauth2redirect');
  final now = DateTime.now().toUtc();

  final google = GoogleProvider(clientId: 'client-1', redirectUri: redirect);
  final github = GitHubProvider(clientId: 'gh', redirectUri: redirect);

  AuthorizationGrant grant({
    String provider = 'google',
    String nonce = 'n-1',
  }) => AuthorizationGrant(
    providerId: provider,
    authorizationCode: 'code-1',
    clientId: provider == 'google' ? 'client-1' : 'gh',
    codeVerifier: 'v' * 43,
    redirectUri: redirect,
    nonce: nonce,
  );

  String idToken({String nonce = 'n-1', String aud = 'client-1'}) => fakeJwt({
    'iss': 'https://accounts.google.com',
    'sub': '1234',
    'aud': aud,
    'email': 'a@example.com',
    'email_verified': true,
    'exp': epoch(now.add(const Duration(hours: 1))),
    'iat': epoch(now),
    'nonce': nonce,
  });

  http.Response jsonResponse(Object body, [int status = 200]) => http.Response(
    json.encode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  Matcher code(SocialLoginErrorCode c) =>
      throwsA(isA<SocialLoginException>().having((e) => e.code, 'code', c));

  group('DirectTokenExchanger', () {
    test('redeems code with PKCE and validates the ID token', () async {
      late http.Request captured;
      final exchanger = DirectTokenExchanger(
        httpClient: MockClient((request) async {
          captured = request;
          return jsonResponse({
            'access_token': 'at',
            'token_type': 'Bearer',
            'expires_in': 3600,
            'id_token': idToken(),
            'scope': 'openid email',
          });
        }),
      );
      final result = await exchanger.exchange(grant(), google);
      expect(captured.url.toString(), 'https://oauth2.googleapis.com/token');
      expect(captured.followRedirects, isFalse);
      expect(captured.bodyFields, {
        'grant_type': 'authorization_code',
        'code': 'code-1',
        'redirect_uri': redirect.toString(),
        'client_id': 'client-1',
        'code_verifier': 'v' * 43,
      });
      expect(captured.bodyFields.containsKey('client_secret'), isFalse);
      expect(result.user!.id, '1234');
      expect(result.user!.emailVerified, isTrue);
      expect(result.tokens!.accessToken, 'at');
      expect(result.tokens!.scopes, {'openid', 'email'});
      expect(result.tokens.toString(), isNot(contains('at,')));
    });

    test('rejects nonce mismatch (token injection)', () async {
      final exchanger = DirectTokenExchanger(
        httpClient: MockClient(
          (_) async => jsonResponse({
            'access_token': 'at',
            'token_type': 'Bearer',
            'id_token': idToken(nonce: 'other'),
          }),
        ),
      );
      await expectLater(
        exchanger.exchange(grant(), google),
        code(SocialLoginErrorCode.securityViolation),
      );
    });

    test('requires an id_token for OIDC providers', () async {
      final exchanger = DirectTokenExchanger(
        httpClient: MockClient(
          (_) async =>
              jsonResponse({'access_token': 'at', 'token_type': 'Bearer'}),
        ),
      );
      await expectLater(
        exchanger.exchange(grant(), google),
        code(SocialLoginErrorCode.invalidResponse),
      );
    });

    test('rejects unknown token types', () async {
      final exchanger = DirectTokenExchanger(
        httpClient: MockClient(
          (_) async => jsonResponse({
            'access_token': 'at',
            'token_type': 'mac',
            'id_token': idToken(),
          }),
        ),
      );
      await expectLater(
        exchanger.exchange(grant(), google),
        code(SocialLoginErrorCode.invalidResponse),
      );
    });

    test('maps OAuth errors without leaking descriptions', () async {
      final exchanger = DirectTokenExchanger(
        httpClient: MockClient(
          (_) async => jsonResponse({
            'error': 'invalid_grant',
            'error_description': '<script>',
          }, 400),
        ),
      );
      await expectLater(
        exchanger.exchange(grant(), google),
        throwsA(
          isA<SocialLoginException>()
              .having((e) => e.providerErrorCode, 'error', 'invalid_grant')
              .having((e) => e.toString(), 'text', isNot(contains('<script>'))),
        ),
      );
    });

    test('refuses confidential-client providers', () async {
      final exchanger = DirectTokenExchanger(
        httpClient: MockClient((_) async => fail('must not be called')),
      );
      await expectLater(
        exchanger.exchange(grant(provider: 'github'), github),
        code(SocialLoginErrorCode.configuration),
      );
    });

    test('refuses grants of another provider', () async {
      final exchanger = DirectTokenExchanger(
        httpClient: MockClient((_) async => fail('must not be called')),
      );
      await expectLater(
        exchanger.exchange(grant(provider: 'github'), google),
        code(SocialLoginErrorCode.securityViolation),
      );
    });

    test('rejects oversized responses', () async {
      final exchanger = DirectTokenExchanger(
        httpClient: MockClient(
          (_) async => http.Response('{"a":"${'x' * 70000}"}', 200),
        ),
      );
      await expectLater(
        exchanger.exchange(grant(), google),
        code(SocialLoginErrorCode.invalidResponse),
      );
    });
  });

  group('BackendTokenExchanger', () {
    test('requires https', () {
      expect(
        () => BackendTokenExchanger(
          endpoint: Uri.parse('http://api.example/auth'),
        ),
        code(SocialLoginErrorCode.configuration),
      );
    });

    test('posts the grant and returns the backend session', () async {
      late http.Request captured;
      final exchanger = BackendTokenExchanger(
        endpoint: Uri.parse('https://api.example/auth/social'),
        headers: () async => {'x-app-check': 'token'},
        httpClient: MockClient((request) async {
          captured = request;
          return jsonResponse({'sessionToken': 's-1'});
        }),
      );
      final result = await exchanger.exchange(
        grant(provider: 'github'),
        github,
      );
      final body = json.decode(captured.body) as Map<String, Object?>;
      expect(captured.method, 'POST');
      expect(captured.followRedirects, isFalse);
      expect(captured.headers['x-app-check'], 'token');
      expect(body, {
        'provider': 'github',
        'clientId': 'gh',
        'code': 'code-1',
        'codeVerifier': 'v' * 43,
        'redirectUri': redirect.toString(),
        'nonce': 'n-1',
      });
      expect(result.session, {'sessionToken': 's-1'});
      expect(result.user, isNull);
    });

    test('maps the backend user profile', () async {
      final exchanger = BackendTokenExchanger(
        endpoint: Uri.parse('https://api.example/auth/social'),
        httpClient: MockClient(
          (_) async => jsonResponse({
            'sessionToken': 's-1',
            'user': {
              'sub': 'u1',
              'given_name': 'Ada',
              'phone_number': '+491711234567',
              'address': {'locality': 'Berlin'},
            },
          }),
        ),
      );
      final result = await exchanger.exchange(grant(), google);
      expect(result.user!.id, 'u1');
      expect(result.user!.phoneNumber, '+491711234567');
      expect(result.user!.address!.locality, 'Berlin');
    });

    test('maps 401 to a security violation', () async {
      final exchanger = BackendTokenExchanger(
        endpoint: Uri.parse('https://api.example/auth/social'),
        httpClient: MockClient(
          (_) async => jsonResponse({'error': 'bad_nonce'}, 401),
        ),
      );
      await expectLater(
        exchanger.exchange(grant(), google),
        code(SocialLoginErrorCode.securityViolation),
      );
    });
  });
}
