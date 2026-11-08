import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'jwt.dart';

/// Creates the `client_secret` for Apple's token endpoint: an ES256 JWT
/// signed with the private key (.p8) from the Apple developer account.
///
/// The secret is short-lived (5 minutes) and generated per request, so a
/// leaked log line or captured request is useless shortly after.
class AppleClientSecret {
  AppleClientSecret({
    required this.teamId,
    required this.keyId,
    required String privateKeyPem,
    this.lifetime = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _privateKey = parsePkcs8EcPrivateKey(privateKeyPem),
       _clock = clock ?? DateTime.now;

  final String teamId;
  final String keyId;
  final Duration lifetime;
  final ECPrivateKey _privateKey;
  final DateTime Function() _clock;

  String create(String clientId) {
    final now = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    final header = b64url(
      utf8.encode(json.encode({'alg': 'ES256', 'kid': keyId})),
    );
    final payload = b64url(
      utf8.encode(
        json.encode({
          'iss': teamId,
          'iat': now,
          'exp': now + lifetime.inSeconds,
          'aud': 'https://appleid.apple.com',
          'sub': clientId,
        }),
      ),
    );
    final input = Uint8List.fromList(ascii.encode('$header.$payload'));
    // Deterministic ECDSA (RFC 6979): no dependency on RNG quality.
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(_privateKey));
    final signature = signer.generateSignature(input) as ECSignature;
    return '$header.$payload.${b64url([..._fixed(signature.r), ..._fixed(signature.s)])}';
  }

  static List<int> _fixed(BigInt value) {
    final bytes = List<int>.filled(32, 0);
    var v = value;
    for (var i = 31; i >= 0; i--) {
      bytes[i] = (v & BigInt.from(0xff)).toInt();
      v = v >> 8;
    }
    return bytes;
  }
}

/// Parses a PEM encoded PKCS#8 P-256 private key (Apple's .p8 format).
ECPrivateKey parsePkcs8EcPrivateKey(String pem) {
  final body = pem
      .replaceAll(RegExp(r'-----(BEGIN|END) PRIVATE KEY-----'), '')
      .replaceAll(RegExp(r'\s'), '');
  final der = base64.decode(body);

  // PrivateKeyInfo ::= SEQUENCE { version, algorithm, privateKey OCTET STRING }
  final info = _Der(der).sequence();
  info.integer();
  final algorithm = info.sequence();
  final oid = algorithm.oid();
  final curve = algorithm.oid();
  if (oid != '1.2.840.10045.2.1' || curve != '1.2.840.10045.3.1.7') {
    throw const FormatException('not a P-256 EC private key');
  }
  // ECPrivateKey ::= SEQUENCE { version, privateKey OCTET STRING, ... }
  final ecKey = _Der(info.octetString()).sequence();
  ecKey.integer();
  final d = ecKey.octetString();
  var value = BigInt.zero;
  for (final b in d) {
    value = (value << 8) | BigInt.from(b);
  }
  return ECPrivateKey(value, ECCurve_prime256v1());
}

/// Minimal DER reader for the structures above.
class _Der {
  _Der(this._bytes);
  final List<int> _bytes;
  int _pos = 0;

  (int, List<int>) _next() {
    if (_pos + 2 > _bytes.length) throw const FormatException('truncated DER');
    final tag = _bytes[_pos++];
    var length = _bytes[_pos++];
    if (length & 0x80 != 0) {
      final count = length & 0x7f;
      if (count == 0 || count > 3)
        throw const FormatException('bad DER length');
      length = 0;
      for (var i = 0; i < count; i++) {
        length = (length << 8) | _bytes[_pos++];
      }
    }
    if (_pos + length > _bytes.length)
      throw const FormatException('truncated DER');
    final value = _bytes.sublist(_pos, _pos + length);
    _pos += length;
    return (tag, value);
  }

  List<int> _expect(int tag) {
    final (t, v) = _next();
    if (t != tag) throw FormatException('unexpected DER tag $t');
    return v;
  }

  _Der sequence() => _Der(_expect(0x30));
  List<int> integer() => _expect(0x02);
  List<int> octetString() => _expect(0x04);

  String oid() {
    final v = _expect(0x06);
    final parts = <int>[v[0] ~/ 40, v[0] % 40];
    var acc = 0;
    for (final b in v.skip(1)) {
      acc = (acc << 7) | (b & 0x7f);
      if (b & 0x80 == 0) {
        parts.add(acc);
        acc = 0;
      }
    }
    return parts.join('.');
  }
}
