import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'secure_random.dart';

/// Proof Key for Code Exchange (RFC 7636), always using `S256`.
///
/// The `plain` method is intentionally not supported.
class Pkce {
  Pkce._(this.codeVerifier, this.codeChallenge);

  /// Generates a fresh verifier with 512 bit of entropy (86 characters,
  /// within the 43..128 range mandated by RFC 7636 §4.1).
  factory Pkce.generate() => Pkce.fromVerifier(secureRandomString(64));

  /// Builds a PKCE pair from an existing verifier. Mainly for tests.
  factory Pkce.fromVerifier(String verifier) {
    if (!_verifierPattern.hasMatch(verifier)) {
      throw ArgumentError('Invalid PKCE code verifier');
    }
    final digest = sha256.convert(ascii.encode(verifier));
    return Pkce._(verifier, base64UrlNoPadding(digest.bytes));
  }

  static final RegExp _verifierPattern = RegExp(r'^[A-Za-z0-9\-._~]{43,128}$');

  static const String method = 'S256';

  final String codeVerifier;
  final String codeChallenge;

  @override
  String toString() => 'Pkce(<redacted>)';
}
