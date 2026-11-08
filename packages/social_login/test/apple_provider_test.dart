import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:social_login/social_login.dart';

import 'support/fakes.dart';

void main() {
  final now = DateTime.now().toUtc();

  String appleToken({
    required String nonce,
    String aud = 'com.example.app',
    String sub = 'apple-user',
  }) => fakeJwt({
    'iss': 'https://appleid.apple.com',
    'sub': sub,
    'aud': aud,
    'exp': epoch(now.add(const Duration(minutes: 10))),
    'iat': epoch(now),
    'nonce': nonce,
    'email': 'x@privaterelay.appleid.com',
    'email_verified': 'true',
  });

  AuthorizationContext ctx(FakeNativeBridge bridge, TargetPlatform platform) =>
      AuthorizationContext(
        nativeBridge: bridge,
        platform: platform,
        isWeb: false,
      );

  Matcher code(SocialLoginErrorCode c) =>
      throwsA(isA<SocialLoginException>().having((e) => e.code, 'code', c));

  test('native flow validates state, nonce, audience and subject', () async {
    final bridge = FakeNativeBridge(
      onApple: (nonce, state) async => AppleNativeCredential(
        identityToken: appleToken(nonce: nonce),
        authorizationCode: 'c',
        userIdentifier: 'apple-user',
        state: state,
        givenName: 'Ada',
        familyName: 'Lovelace',
      ),
    );
    final grant = await AppleProvider(
      bundleId: 'com.example.app',
    ).authorize(ctx(bridge, TargetPlatform.iOS));
    expect(grant.idToken!.subject, 'apple-user');
    expect(grant.userHints['givenName'], 'Ada');

    final result = await DirectTokenExchanger().exchange(
      grant,
      AppleProvider(bundleId: 'com.example.app'),
    );
    expect(result.user!.name, 'Ada Lovelace');
    expect(result.user!.emailVerified, isTrue);
  });

  for (final entry in <String, AppleNativeCredential Function(String, String)>{
    'state mismatch': (n, s) => AppleNativeCredential(
      identityToken: appleToken(nonce: n),
      authorizationCode: 'c',
      userIdentifier: 'apple-user',
      state: 'evil',
    ),
    'nonce mismatch': (n, s) => AppleNativeCredential(
      identityToken: appleToken(nonce: 'evil'),
      authorizationCode: 'c',
      userIdentifier: 'apple-user',
      state: s,
    ),
    'wrong audience': (n, s) => AppleNativeCredential(
      identityToken: appleToken(nonce: n, aud: 'com.evil.app'),
      authorizationCode: 'c',
      userIdentifier: 'apple-user',
      state: s,
    ),
    'user mismatch': (n, s) => AppleNativeCredential(
      identityToken: appleToken(nonce: n),
      authorizationCode: 'c',
      userIdentifier: 'other',
      state: s,
    ),
  }.entries) {
    test('native flow rejects ${entry.key}', () async {
      final bridge = FakeNativeBridge(
        onApple: (n, s) async => entry.value(n, s),
      );
      await expectLater(
        AppleProvider(
          bundleId: 'com.example.app',
        ).authorize(ctx(bridge, TargetPlatform.iOS)),
        code(SocialLoginErrorCode.securityViolation),
      );
    });
  }

  test('android without web config is unsupported', () async {
    await expectLater(
      AppleProvider(
        bundleId: 'com.example.app',
      ).authorize(ctx(FakeNativeBridge(), TargetPlatform.android)),
      code(SocialLoginErrorCode.unsupportedPlatform),
    );
  });

  test('web flow on android uses form_post and parses user hints', () async {
    final bridge = FakeNativeBridge(
      onAuthenticate: echoingProvider(
        extra: {
          'user': '{"name":{"firstName":"Ada","lastName":"L"},"email":"a@b.c"}',
        },
      ),
    );
    final provider = AppleProvider(
      bundleId: 'com.example.app',
      serviceId: 'com.example.web',
      webRedirectUri: Uri.parse('https://api.example/apple/callback'),
      webCallbackUri: Uri.parse('com.example.app:/apple'),
    );
    final grant = await provider.authorize(ctx(bridge, TargetPlatform.android));
    final q = bridge.lastAuthorizationUri!.queryParameters;
    expect(q['response_mode'], 'form_post');
    expect(q['client_id'], 'com.example.web');
    expect(q['scope'], 'name email');
    expect(q['redirect_uri'], 'https://api.example/apple/callback');
    expect(grant.clientId, 'com.example.web');
    expect(grant.userHints, {
      'givenName': 'Ada',
      'familyName': 'L',
      'email': 'a@b.c',
    });
  });
}
