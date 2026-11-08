import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pointycastle/export.dart';
import 'package:social_login_backend/social_login_backend.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final issuer = TestIssuer();
  final now = DateTime.now().toUtc();
  var jwksFetches = 0;

  JwksCache cache() => JwksCache(
    Uri.parse('https://idp.example/jwks'),
    MockClient((_) async {
      jwksFetches++;
      return http.Response(
        issuer.jwks,
        200,
        headers: {'cache-control': 'max-age=3600'},
      );
    }),
  );

  Map<String, Object?> claims([Map<String, Object?> o = const {}]) => {
    'iss': 'https://idp.example',
    'sub': 'u1',
    'aud': 'client-1',
    'exp': epoch(now.add(const Duration(minutes: 5))),
    'iat': epoch(now),
    'nonce': 'n1',
    ...o,
  };

  Future<Jwt> verify(String token, JwksCache jwks) => JwtVerifier().verify(
    token,
    jwks: jwks,
    issuerValidator: (iss, _) => iss == 'https://idp.example',
    audiences: {'client-1'},
    expectedNonce: 'n1',
  );

  Matcher reason(String r) =>
      throwsA(isA<AuthFailure>().having((e) => e.reason, 'reason', r));

  test('accepts a correctly signed token and caches the JWKS', () async {
    jwksFetches = 0;
    final jwks = cache();
    final jwt = await verify(issuer.sign(claims()), jwks);
    expect(jwt.stringClaim('sub'), 'u1');
    await verify(issuer.sign(claims()), jwks);
    expect(jwksFetches, 1);
  });

  test('rejects tampered payloads and foreign keys', () async {
    final token = issuer.sign(claims());
    final parts = token.split('.');
    final forged = b64url(utf8.encode(jsonEncode(claims({'sub': 'admin'}))));
    await expectLater(
      verify('${parts[0]}.$forged.${parts[2]}', cache()),
      reason('invalid_signature'),
    );

    final attacker = TestIssuer(); // same kid, different key
    await expectLater(
      verify(attacker.sign(claims()), cache()),
      reason('invalid_signature'),
    );
  });

  test('rejects alg confusion (none / HS256) before key lookup', () async {
    jwksFetches = 0;
    await expectLater(
      verify(issuer.sign(claims(), alg: 'HS256'), cache()),
      reason('invalid_token'),
    );
    await expectLater(
      verify(issuer.sign(claims(), alg: 'none'), cache()),
      reason('invalid_token'),
    );
    expect(jwksFetches, 0);
  });

  test('unknown kid refreshes at most once per interval', () async {
    jwksFetches = 0;
    final jwks = cache();
    await verify(issuer.sign(claims()), jwks);
    for (var i = 0; i < 5; i++) {
      await expectLater(
        verify(issuer.sign(claims(), kid: 'other'), jwks),
        reason('invalid_token'),
      );
    }
    expect(jwksFetches, 1);
  });

  for (final entry in {
    'invalid_issuer': {'iss': 'https://evil.example'},
    'invalid_audience': {'aud': 'other'},
    'token_expired': {'exp': epoch(now.subtract(const Duration(minutes: 10)))},
    'invalid_nonce': {'nonce': 'replayed'},
  }.entries) {
    test('rejects ${entry.key}', () async {
      await expectLater(
        verify(issuer.sign(claims(entry.value)), cache()),
        reason(entry.key),
      );
    });
  }

  test('Apple client secret is a valid ES256 JWT', () {
    final (pem, publicKey) = generateAppleKey();
    final secret = AppleClientSecret(
      teamId: 'TEAM123456',
      keyId: 'KEY1234567',
      privateKeyPem: pem,
    ).create('com.example.app');
    final jwt = Jwt.parse(secret);
    expect(jwt.header, {'alg': 'ES256', 'kid': 'KEY1234567'});
    expect(jwt.claims['iss'], 'TEAM123456');
    expect(jwt.claims['sub'], 'com.example.app');
    expect(jwt.claims['aud'], 'https://appleid.apple.com');
    expect((jwt.claims['exp']! as int) - (jwt.claims['iat']! as int), 300);

    final sig = jwt.signature;
    BigInt num(List<int> b) =>
        b.fold(BigInt.zero, (a, x) => (a << 8) | BigInt.from(x));
    final verifier = ECDSASigner(SHA256Digest())
      ..init(false, PublicKeyParameter<ECPublicKey>(publicKey));
    expect(
      verifier.verifySignature(
        Uint8List.fromList(jwt.signingInput),
        ECSignature(num(sig.sublist(0, 32)), num(sig.sublist(32))),
      ),
      isTrue,
    );
  });

  test('rejects non P-256 keys', () {
    expect(
      () => parsePkcs8EcPrivateKey(
        '-----BEGIN PRIVATE KEY-----\nMAA=\n-----END PRIVATE KEY-----',
      ),
      throwsFormatException,
    );
  });
}
