import 'dart:convert';
import 'dart:typed_data';

import '../auth/auth_failure.dart';

/// Base64url without padding.
String b64url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List b64urlDecode(String s) => base64Url.decode(base64Url.normalize(s));

/// A parsed compact JWS (not yet verified).
class Jwt {
  Jwt._(this.raw, this.header, this.claims, this.signingInput, this.signature);

  static const int maxLength = 16 * 1024;

  factory Jwt.parse(String raw) {
    if (raw.length > maxLength) {
      throw const AuthFailure('invalid_token', 'JWT too large');
    }
    final parts = raw.split('.');
    if (parts.length != 3 || parts.any((p) => p.isEmpty)) {
      throw const AuthFailure('invalid_token', 'not a signed compact JWS');
    }
    try {
      final header = json.decode(utf8.decode(b64urlDecode(parts[0])));
      final claims = json.decode(utf8.decode(b64urlDecode(parts[1])));
      if (header is! Map<String, Object?> || claims is! Map<String, Object?>) {
        throw const FormatException('not an object');
      }
      return Jwt._(
        raw,
        header,
        claims,
        Uint8List.fromList(ascii.encode('${parts[0]}.${parts[1]}')),
        b64urlDecode(parts[2]),
      );
    } on FormatException catch (e) {
      throw AuthFailure('invalid_token', 'malformed JWT: ${e.message}');
    }
  }

  final String raw;
  final Map<String, Object?> header;
  final Map<String, Object?> claims;
  final Uint8List signingInput;
  final Uint8List signature;

  String? get algorithm => header['alg'] as String?;
  String? get keyId => header['kid'] as String?;

  String? stringClaim(String key) {
    final v = claims[key];
    return v is String ? v : null;
  }

  List<String> get audiences {
    final aud = claims['aud'];
    if (aud is String) return [aud];
    if (aud is List) return aud.whereType<String>().toList();
    return const [];
  }

  DateTime? timeClaim(String key) {
    final v = claims[key];
    if (v is num && v.isFinite) {
      return DateTime.fromMillisecondsSinceEpoch(
        (v * 1000).round(),
        isUtc: true,
      );
    }
    return null;
  }
}
