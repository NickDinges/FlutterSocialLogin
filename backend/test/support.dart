import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:social_login_backend/social_login_backend.dart';

SecureRandom _rng() {
  final r = Random.secure();
  return FortunaRandom()..seed(
    KeyParameter(Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)))),
  );
}

List<int> _bigIntBytes(BigInt v) {
  final out = <int>[];
  var x = v;
  while (x > BigInt.zero) {
    out.insert(0, (x & BigInt.from(0xff)).toInt());
    x = x >> 8;
  }
  return out;
}

/// RSA key pair that signs test JWTs and publishes a matching JWKS.
class TestIssuer {
  TestIssuer({this.kid = 'test-key'}) {
    final gen = RSAKeyGenerator()
      ..init(
        ParametersWithRandom(
          RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
          _rng(),
        ),
      );
    final pair = gen.generateKeyPair();
    publicKey = pair.publicKey;
    privateKey = pair.privateKey;
  }

  final String kid;
  late final RSAPublicKey publicKey;
  late final RSAPrivateKey privateKey;

  String get jwks => jsonEncode({
    'keys': [
      {
        'kty': 'RSA',
        'kid': kid,
        'use': 'sig',
        'alg': 'RS256',
        'n': b64url(_bigIntBytes(publicKey.modulus!)),
        'e': b64url(_bigIntBytes(publicKey.exponent!)),
      },
    ],
  });

  String sign(
    Map<String, Object?> claims, {
    String alg = 'RS256',
    String? kid,
  }) {
    final header = b64url(
      utf8.encode(jsonEncode({'alg': alg, 'kid': kid ?? this.kid})),
    );
    final payload = b64url(utf8.encode(jsonEncode(claims)));
    final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(privateKey));
    final sig = signer.generateSignature(
      Uint8List.fromList(ascii.encode('$header.$payload')),
    );
    return '$header.$payload.${b64url(sig.bytes)}';
  }
}

int epoch(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Generates a P-256 key and returns it as Apple-style PKCS#8 PEM plus the
/// public key for signature verification.
(String pem, ECPublicKey publicKey) generateAppleKey() {
  final gen = ECKeyGenerator()
    ..init(
      ParametersWithRandom(
        ECKeyGeneratorParameters(ECCurve_prime256v1()),
        _rng(),
      ),
    );
  final pair = gen.generateKeyPair();
  final d = _bigIntBytes(pair.privateKey.d!);
  final dPadded = [...List.filled(32 - d.length, 0), ...d];

  List<int> tlv(int tag, List<int> value) {
    final len = value.length;
    final lenBytes = len < 128 ? [len] : [0x81, len];
    return [tag, ...lenBytes, ...value];
  }

  final ecPrivateKey = tlv(0x30, [
    ...tlv(0x02, [1]),
    ...tlv(0x04, dPadded),
  ]);
  final algorithm = tlv(0x30, [
    ...tlv(0x06, [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01]),
    ...tlv(0x06, [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07]),
  ]);
  final pkcs8 = tlv(0x30, [
    ...tlv(0x02, [0]),
    ...algorithm,
    ...tlv(0x04, ecPrivateKey),
  ]);
  final pem =
      '-----BEGIN PRIVATE KEY-----\n${base64.encode(pkcs8)}\n-----END PRIVATE KEY-----';
  return (pem, pair.publicKey);
}
