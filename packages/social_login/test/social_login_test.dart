import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:social_login/social_login.dart';

import 'support/fakes.dart';

void main() {
  final redirect = Uri.parse('com.example.app:/oauth2redirect');

  SocialLogin build(FakeNativeBridge bridge) => SocialLogin(
    providers: [GitHubProvider(clientId: 'gh', redirectUri: redirect)],
    exchanger: BackendTokenExchanger(
      endpoint: Uri.parse('https://api.example/auth'),
      httpClient: MockClient(
        (_) async => http.Response(
          '{"session":"s"}',
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    ),
    nativeBridge: bridge,
    platform: TargetPlatform.android,
    isWeb: false,
  );

  Matcher code(SocialLoginErrorCode c) =>
      throwsA(isA<SocialLoginException>().having((e) => e.code, 'code', c));

  test('full sign-in via backend', () async {
    final login = build(FakeNativeBridge(onAuthenticate: echoingProvider()));
    final result = await login.signIn('github');
    expect(result.session, {'session': 's'});
    expect(login.isSignInInProgress, isFalse);
  });

  test('unknown provider and duplicates are configuration errors', () {
    final login = build(FakeNativeBridge());
    expect(
      () => login.signIn('nope'),
      code(SocialLoginErrorCode.configuration),
    );
    expect(
      () => SocialLogin(
        providers: [
          GitHubProvider(clientId: 'a', redirectUri: redirect),
          GitHubProvider(clientId: 'b', redirectUri: redirect),
        ],
        exchanger: DirectTokenExchanger(),
      ),
      code(SocialLoginErrorCode.configuration),
    );
  });

  test('only one flow at a time', () async {
    final completer = Completer<Uri>();
    final login = build(
      FakeNativeBridge(onAuthenticate: (_, _) => completer.future),
    );
    final first = login.signIn('github');
    await expectLater(
      login.signIn('github'),
      code(SocialLoginErrorCode.concurrentFlow),
    );
    completer.complete(
      Uri.parse('com.example.app:/oauth2redirect?code=x&state=wrong'),
    );
    await expectLater(first, code(SocialLoginErrorCode.securityViolation));
    expect(login.isSignInInProgress, isFalse);
  });

  test('unexpected exceptions are wrapped without leaking messages', () async {
    final login = build(
      FakeNativeBridge(
        onAuthenticate: (_, _) async => throw Exception('secret-url?code=123'),
      ),
    );
    await expectLater(
      login.signIn('github'),
      throwsA(
        isA<SocialLoginException>().having(
          (e) => e.toString(),
          'text',
          isNot(contains('123')),
        ),
      ),
    );
  });
}
