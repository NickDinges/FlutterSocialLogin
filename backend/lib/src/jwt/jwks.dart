import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';

import '../auth/auth_failure.dart';
import '../logging/log.dart';
import 'jwt.dart';

BigInt _decodeBigInt(List<int> bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

/// Caches the signing keys (JWKS) of one issuer.
class JwksCache {
  JwksCache(
    this.uri,
    this._client, {
    this.defaultTtl = const Duration(hours: 1),
    this.minRefreshInterval = const Duration(minutes: 1),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Uri uri;
  final http.Client _client;
  final Duration defaultTtl;

  /// An unknown `kid` triggers a refresh at most this often, so forged
  /// tokens cannot be used to hammer the provider (or us).
  final Duration minRefreshInterval;
  final DateTime Function() _clock;
  final Log _log = Log('jwks');

  Map<String, RSAPublicKey> _keys = const {};
  DateTime? _fetchedAt;
  DateTime? _expiresAt;

  Future<RSAPublicKey> key(String kid) async {
    final now = _clock();
    final expired = _expiresAt == null || now.isAfter(_expiresAt!);
    if (expired) {
      await _refresh('expired');
    } else if (!_keys.containsKey(kid) &&
        (_fetchedAt == null ||
            now.difference(_fetchedAt!) >= minRefreshInterval)) {
      await _refresh('unknown kid');
    } else {
      _log.trace('jwks cache hit', {'uri': '$uri', 'kid': kid});
    }
    final key = _keys[kid];
    if (key == null) {
      throw AuthFailure('invalid_token', 'unknown signing key $kid');
    }
    return key;
  }

  Future<void> _refresh(String why) async {
    final watch = Stopwatch()..start();
    final response = await _client.get(
      uri,
      headers: {'accept': 'application/json'},
    );
    if (response.statusCode != 200) {
      _log.warn('jwks fetch failed', {
        'uri': '$uri',
        'status': response.statusCode,
      });
      throw const AuthFailure(
        'provider_unavailable',
        'JWKS fetch failed',
        status: 502,
      );
    }
    final body = json.decode(response.body);
    final keys = <String, RSAPublicKey>{};
    if (body is Map && body['keys'] is List) {
      for (final jwk
          in (body['keys'] as List).whereType<Map<String, Object?>>()) {
        final kid = jwk['kid'];
        final n = jwk['n'];
        final e = jwk['e'];
        if (jwk['kty'] != 'RSA' ||
            kid is! String ||
            n is! String ||
            e is! String) {
          continue;
        }
        if (jwk['use'] != null && jwk['use'] != 'sig') continue;
        keys[kid] = RSAPublicKey(
          _decodeBigInt(b64urlDecode(n)),
          _decodeBigInt(b64urlDecode(e)),
        );
      }
    }
    final now = _clock();
    _keys = Map.unmodifiable(keys);
    _fetchedAt = now;
    _expiresAt = now.add(_ttl(response.headers['cache-control']));
    _log.debug('jwks refreshed', {
      'uri': '$uri',
      'reason': why,
      'keyCount': keys.length,
      'durationMs': watch.elapsedMilliseconds,
    });
    _log.trace('jwks key ids', {'uri': '$uri', 'kids': keys.keys.toList()});
  }

  Duration _ttl(String? cacheControl) {
    final match = RegExp(r'max-age=(\d+)').firstMatch(cacheControl ?? '');
    final seconds = int.tryParse(match?.group(1) ?? '');
    if (seconds == null) return defaultTtl;
    // Bound the TTL: at least 5 minutes, at most 24 hours.
    return Duration(seconds: seconds.clamp(300, 86400));
  }
}

/// Verifies RS256 signatures and OIDC claims.
class JwtVerifier {
  JwtVerifier({
    this.clockSkew = const Duration(minutes: 2),
    this.maxTokenAge = const Duration(hours: 1),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration clockSkew;
  final Duration maxTokenAge;
  final DateTime Function() _clock;
  final Log _log = Log('jwt');

  /// Only asymmetric RS256 is accepted. `none`, `HS*` (key confusion) and
  /// anything else is rejected before a key is even looked up.
  static const Set<String> allowedAlgorithms = {'RS256'};

  Future<Jwt> verify(
    String token, {
    required JwksCache jwks,
    required bool Function(String issuer, Jwt jwt) issuerValidator,
    required Set<String> audiences,
    String? expectedNonce,
  }) async {
    final jwt = Jwt.parse(token);
    _log.trace('verifying jwt', {'header': jwt.header, 'claims': jwt.claims});

    final alg = jwt.algorithm;
    if (!allowedAlgorithms.contains(alg)) {
      throw AuthFailure('invalid_token', 'algorithm $alg not allowed');
    }
    final kid = jwt.keyId;
    if (kid == null) throw const AuthFailure('invalid_token', 'missing kid');

    final key = await jwks.key(kid);
    final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(false, PublicKeyParameter<RSAPublicKey>(key));
    bool valid;
    try {
      valid = signer.verifySignature(
        jwt.signingInput,
        RSASignature(jwt.signature),
      );
    } on Object {
      valid = false;
    }
    if (!valid)
      throw const AuthFailure('invalid_signature', 'signature mismatch');
    _log.debug('jwt signature valid', {'kid': kid, 'alg': alg});

    _validateClaims(jwt, issuerValidator, audiences, expectedNonce);
    _log.debug('jwt claims valid', {
      'iss': jwt.stringClaim('iss'),
      'aud': jwt.audiences,
    });
    return jwt;
  }

  void _validateClaims(
    Jwt jwt,
    bool Function(String, Jwt) issuerValidator,
    Set<String> audiences,
    String? expectedNonce,
  ) {
    final now = _clock().toUtc();
    final iss = jwt.stringClaim('iss');
    if (iss == null || !issuerValidator(iss, jwt)) {
      throw AuthFailure('invalid_issuer', 'unexpected issuer $iss');
    }
    final sub = jwt.stringClaim('sub');
    if (sub == null || sub.isEmpty) {
      throw const AuthFailure('invalid_token', 'missing sub');
    }
    final aud = jwt.audiences;
    if (!aud.any(audiences.contains)) {
      throw AuthFailure('invalid_audience', 'audience $aud not accepted');
    }
    final azp = jwt.stringClaim('azp');
    if (aud.length > 1 && azp == null) {
      throw const AuthFailure(
        'invalid_audience',
        'multiple audiences without azp',
      );
    }
    if (azp != null && !audiences.contains(azp)) {
      throw AuthFailure('invalid_audience', 'azp $azp not accepted');
    }
    final exp = jwt.timeClaim('exp');
    if (exp == null || !now.isBefore(exp.add(clockSkew))) {
      throw const AuthFailure('token_expired', 'token expired');
    }
    final iat = jwt.timeClaim('iat');
    if (iat == null || iat.isAfter(now.add(clockSkew))) {
      throw const AuthFailure('invalid_token', 'iat missing or in the future');
    }
    if (now.difference(iat) > maxTokenAge + clockSkew) {
      throw const AuthFailure('token_expired', 'token too old');
    }
    if (expectedNonce != null) {
      final nonce = jwt.stringClaim('nonce');
      if (nonce == null || !constantTimeEquals(nonce, expectedNonce)) {
        throw const AuthFailure('invalid_nonce', 'nonce mismatch');
      }
    }
  }
}

bool constantTimeEquals(String a, String b) {
  final x = utf8.encode(a);
  final y = utf8.encode(b);
  var diff = x.length ^ y.length;
  for (var i = 0; i < x.length && i < y.length; i++) {
    diff |= x[i] ^ y[i];
  }
  return diff == 0;
}
