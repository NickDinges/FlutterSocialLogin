import 'dart:convert';

import 'package:social_login/social_login.dart';

/// Builds an unsigned-but-well-formed JWS (fake signature) for claim tests.
String fakeJwt(Map<String, Object?> claims, {String alg = 'RS256'}) {
  String seg(Object o) =>
      base64Url.encode(utf8.encode(json.encode(o))).replaceAll('=', '');
  return '${seg({'alg': alg, 'kid': 'k1'})}.${seg(claims)}.c2lnbmF0dXJl';
}

int epoch(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

class FakeNativeBridge implements NativeBridge {
  FakeNativeBridge({
    this.onAuthenticate,
    this.onApple,
    this.appleAvailable = true,
  });

  Future<Uri> Function(Uri authorizationUri, Uri callbackUri)? onAuthenticate;
  Future<AppleNativeCredential> Function(String nonce, String state)? onApple;
  bool appleAvailable;
  Uri? lastAuthorizationUri;

  @override
  Future<Uri> authenticate({
    required Uri authorizationUri,
    required Uri callbackUri,
    required bool preferEphemeralSession,
  }) {
    lastAuthorizationUri = authorizationUri;
    return onAuthenticate!(authorizationUri, callbackUri);
  }

  @override
  Future<bool> isAppleSignInAvailable() async => appleAvailable;

  @override
  Future<AppleNativeCredential> signInWithApple({
    required List<String> scopes,
    required String nonce,
    required String state,
  }) => onApple!(nonce, state);
}

/// Simulates a well-behaved provider: echoes state and returns a code.
Future<Uri> Function(Uri, Uri) echoingProvider({
  String code = 'auth-code',
  Map<String, String> extra = const {},
}) =>
    (Uri auth, Uri callback) async => callback.replace(
      queryParameters: {
        'code': code,
        'state': auth.queryParameters['state']!,
        ...extra,
      },
    );
