import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:social_login/social_login.dart';

import 'support/fakes.dart';

void main() {
  final redirect = Uri.parse('com.example.app:/oauth2redirect');

  OAuthProvider provider({String? issuer}) => OAuthProvider(
    id: 'test',
    displayName: 'Test',
    clientId: 'client-1',
    authorizationEndpoint: Uri.parse('https://idp.example/authorize?x=1'),
    tokenEndpoint: Uri.parse('https://idp.example/token'),
    redirectUri: redirect,
    scopes: const ['openid', 'email'],
    openIdConnect: true,
    issuer: issuer ?? 'https://idp.example',
    supportsPublicClientExchange: true,
  );

  Matcher code(SocialLoginErrorCode c) =>
      throwsA(isA<SocialLoginException>().having((e) => e.code, 'code', c));

  group('configuration', () {
    OAuthProvider build({
      Uri? authorizationEndpoint,
      Uri? redirectUri,
      Map<String, String> params = const {},
      List<String> scopes = const [],
      String clientId = 'c',
    }) => OAuthProvider(
      id: 'p',
      displayName: 'P',
      clientId: clientId,
      authorizationEndpoint:
          authorizationEndpoint ?? Uri.parse('https://idp.example/a'),
      redirectUri: redirectUri ?? redirect,
      additionalParameters: params,
      scopes: scopes,
    );

    test('requires https endpoints', () {
      expect(
        () => build(authorizationEndpoint: Uri.parse('http://idp.example/a')),
        code(SocialLoginErrorCode.configuration),
      );
    });

    test('rejects http and non reverse-domain redirect schemes', () {
      for (final uri in [
        'http://app.example/cb',
        'myapp://cb',
        'com.example.app:/cb#frag',
        'com.example.app:/cb?x=1',
      ]) {
        expect(
          () => build(redirectUri: Uri.parse(uri)),
          code(SocialLoginErrorCode.configuration),
          reason: uri,
        );
      }
      build(redirectUri: Uri.parse('https://app.example/cb'));
    });

    test('reserved parameters cannot be overridden', () {
      for (final key in [
        'state',
        'redirect_uri',
        'code_challenge_method',
        'Response_Type',
      ]) {
        expect(
          () => build(params: {key: 'x'}),
          code(SocialLoginErrorCode.configuration),
        );
      }
    });

    test('rejects bad scopes and client ids', () {
      expect(
        () => build(scopes: ['a b']),
        code(SocialLoginErrorCode.configuration),
      );
      expect(
        () => build(clientId: ' '),
        code(SocialLoginErrorCode.configuration),
      );
    });
  });

  test('authorization URL contains PKCE S256, state and nonce', () {
    final p = provider();
    final request = AuthorizationRequestState(nonce: 'nonce-1');
    final uri = p.buildAuthorizationUri(request);
    final q = uri.queryParameters;
    expect(uri.host, 'idp.example');
    expect(q['x'], '1');
    expect(q['response_type'], 'code');
    expect(q['client_id'], 'client-1');
    expect(q['redirect_uri'], redirect.toString());
    expect(q['state'], request.state);
    expect(q['code_challenge'], request.pkce.codeChallenge);
    expect(q['code_challenge_method'], 'S256');
    expect(q['nonce'], 'nonce-1');
    expect(q['scope'], 'openid email');
    expect(uri.toString(), isNot(contains(request.pkce.codeVerifier)));
  });

  group('callback validation', () {
    late OAuthProvider p;
    late AuthorizationRequestState request;
    setUp(() {
      p = provider();
      request = AuthorizationRequestState(nonce: 'n');
    });

    Uri cb(String query, {String base = 'com.example.app:/oauth2redirect'}) =>
        Uri.parse('$base?$query');

    test('accepts a valid response', () {
      final grant = p.parseCallback(
        cb('code=abc&state=${request.state}&iss=https%3A%2F%2Fidp.example'),
        request,
      );
      expect(grant.authorizationCode, 'abc');
      expect(grant.codeVerifier, request.pkce.codeVerifier);
      expect(grant.nonce, 'n');
      expect(grant.redirectUri, redirect);
      expect(grant.toString(), isNot(contains('abc')));
    });

    test('rejects state mismatch / missing state', () {
      expect(
        () => p.parseCallback(cb('code=abc&state=evil'), request),
        code(SocialLoginErrorCode.securityViolation),
      );
      expect(
        () => p.parseCallback(cb('code=abc'), request),
        code(SocialLoginErrorCode.securityViolation),
      );
    });

    test('checks state before trusting error responses', () {
      expect(
        () => p.parseCallback(cb('error=access_denied&state=evil'), request),
        code(SocialLoginErrorCode.securityViolation),
      );
      expect(
        () => p.parseCallback(
          cb('error=access_denied&state=${request.state}'),
          request,
        ),
        code(SocialLoginErrorCode.cancelled),
      );
      expect(
        () => p.parseCallback(
          cb('error=server_error&state=${request.state}'),
          request,
        ),
        code(SocialLoginErrorCode.providerError),
      );
    });

    test('rejects duplicated parameters (parameter pollution)', () {
      expect(
        () => p.parseCallback(
          cb('code=abc&code=evil&state=${request.state}'),
          request,
        ),
        code(SocialLoginErrorCode.securityViolation),
      );
      expect(
        () => p.parseCallback(
          cb('code=abc&state=${request.state}&state=${request.state}'),
          request,
        ),
        code(SocialLoginErrorCode.securityViolation),
      );
    });

    test('rejects a foreign issuer (mix-up attack, RFC 9207)', () {
      expect(
        () => p.parseCallback(
          cb('code=abc&state=${request.state}&iss=https%3A%2F%2Fevil.example'),
          request,
        ),
        code(SocialLoginErrorCode.securityViolation),
      );
    });

    test('rejects a redirect to another URI', () {
      expect(
        () => p.parseCallback(
          cb(
            'code=abc&state=${request.state}',
            base: 'com.evil.app:/oauth2redirect',
          ),
          request,
        ),
        code(SocialLoginErrorCode.securityViolation),
      );
      expect(
        () => p.parseCallback(
          cb('code=abc&state=${request.state}', base: 'com.example.app:/other'),
          request,
        ),
        code(SocialLoginErrorCode.securityViolation),
      );
    });

    test('rejects missing code and oversized values', () {
      expect(
        () => p.parseCallback(cb('state=${request.state}'), request),
        code(SocialLoginErrorCode.invalidResponse),
      );
      expect(
        () => p.parseCallback(
          cb('code=${'a' * 5000}&state=${request.state}'),
          request,
        ),
        code(SocialLoginErrorCode.securityViolation),
      );
    });

    test('ignores fragments such as Facebook\'s #_=_', () {
      final grant = p.parseCallback(
        Uri.parse(
          'com.example.app:/oauth2redirect?code=abc&state=${request.state}#_=_',
        ),
        request,
      );
      expect(grant.authorizationCode, 'abc');
    });
  });

  test('authorize() runs the browser flow end to end', () async {
    final bridge = FakeNativeBridge(
      onAuthenticate: echoingProvider(code: 'xyz'),
    );
    final grant = await provider().authorize(
      AuthorizationContext(
        nativeBridge: bridge,
        platform: TargetPlatform.android,
        isWeb: false,
      ),
    );
    expect(grant.authorizationCode, 'xyz');
    expect(bridge.lastAuthorizationUri!.queryParameters['nonce'], grant.nonce);
  });

  test('provider presets construct with sane defaults', () {
    final https = Uri.parse('https://app.example/cb');
    final providers = <SocialProvider>[
      GoogleProvider(clientId: 'g', redirectUri: redirect),
      MicrosoftProvider(clientId: 'm', redirectUri: redirect),
      FacebookProvider(appId: '1', redirectUri: https),
      AmazonProvider(
        clientId: 'a',
        redirectUri: https,
        region: AmazonRegion.europe,
      ),
      GitHubProvider(clientId: 'gh', redirectUri: redirect),
      LinkedInProvider(clientId: 'l', redirectUri: https),
      XProvider(clientId: 'x', redirectUri: redirect),
      AppleProvider(bundleId: 'com.example.app'),
    ];
    expect(providers.map((p) => p.id).toSet().length, providers.length);
    final fb = providers[2] as OAuthProvider;
    expect(
      fb
          .buildAuthorizationUri(AuthorizationRequestState())
          .queryParameters['scope'],
      'email,public_profile',
    );
    expect(
      () => MicrosoftProvider(
        clientId: 'm',
        redirectUri: redirect,
        tenant: '../x',
      ),
      code(SocialLoginErrorCode.configuration),
    );
  });
}
