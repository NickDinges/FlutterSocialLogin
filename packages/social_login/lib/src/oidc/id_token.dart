import 'dart:convert';

import '../core/social_login_exception.dart';
import '../oauth/secure_random.dart';

/// A decoded (but NOT signature-verified) OpenID Connect ID token.
///
/// Signature verification is deliberately left to the backend that consumes
/// the token (see README, "Security model"). On the client, the claims are
/// only trusted when the token was received directly from the provider over
/// TLS (OIDC Core §3.1.3.7, item 6) or from the operating system (Sign in with
/// Apple), and after [IdTokenValidator] accepted it.
class IdToken {
  IdToken._(this.raw, this.header, this.claims);

  /// Maximum accepted size of a compact JWT. Protects the JSON decoder
  /// against oversized input.
  static const int maxLength = 16 * 1024;

  /// Parses a compact JWS. Throws [SocialLoginException] on malformed input
  /// or when the token is unsigned (`alg: none`).
  factory IdToken.parse(String raw) {
    if (raw.length > maxLength) {
      throw _invalid('ID token too large');
    }
    final parts = raw.split('.');
    if (parts.length != 3 || parts.any((p) => p.isEmpty)) {
      // A JWE (5 parts) or unsigned token (empty signature) is rejected.
      throw _invalid('ID token is not a signed compact JWS');
    }
    final header = _decodeSegment(parts[0]);
    final claims = _decodeSegment(parts[1]);
    final alg = header['alg'];
    if (alg is! String || alg.isEmpty || alg.toLowerCase() == 'none') {
      throw const SocialLoginException(
        SocialLoginErrorCode.securityViolation,
        'ID token uses an unsigned algorithm',
      );
    }
    return IdToken._(raw, Map.unmodifiable(header), Map.unmodifiable(claims));
  }

  final String raw;
  final Map<String, Object?> header;
  final Map<String, Object?> claims;

  String? get issuer => _string('iss');
  String? get subject => _string('sub');
  String? get nonce => _string('nonce');
  String? get authorizedParty => _string('azp');
  String? get email => _string('email');
  String? get name => _string('name');
  String? get givenName => _string('given_name');
  String? get familyName => _string('family_name');
  String? get picture => _string('picture');
  String? get phoneNumber => _string('phone_number');

  bool? get phoneNumberVerified => _boolClaim('phone_number_verified');

  /// `aud` may be a single string or an array (OIDC Core §2).
  List<String> get audiences {
    final aud = claims['aud'];
    if (aud is String) return [aud];
    if (aud is List) return aud.whereType<String>().toList(growable: false);
    return const [];
  }

  /// Some providers (Apple) encode booleans as strings.
  bool? get emailVerified => _boolClaim('email_verified');

  bool? _boolClaim(String key) {
    final value = claims[key];
    if (value is bool) return value;
    if (value == 'true') return true;
    if (value == 'false') return false;
    return null;
  }

  DateTime? get expiresAt => _time('exp');
  DateTime? get issuedAt => _time('iat');

  String? _string(String key) {
    final value = claims[key];
    return value is String ? value : null;
  }

  DateTime? _time(String key) {
    final value = claims[key];
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value * 1000, isUtc: true);
    }
    if (value is double && value.isFinite) {
      return DateTime.fromMillisecondsSinceEpoch(
        (value * 1000).round(),
        isUtc: true,
      );
    }
    return null;
  }

  static Map<String, Object?> _decodeSegment(String segment) {
    try {
      final normalized = base64Url.normalize(segment);
      final decoded = json.decode(utf8.decode(base64Url.decode(normalized)));
      if (decoded is Map<String, Object?>) return decoded;
    } on FormatException {
      // fall through
    }
    throw _invalid('ID token segment is not valid base64url JSON');
  }

  static SocialLoginException _invalid(String message) =>
      SocialLoginException(SocialLoginErrorCode.invalidResponse, message);

  @override
  String toString() => 'IdToken(iss: $issuer, sub: <redacted>)';
}

/// Decides whether an `iss` claim is acceptable.
typedef IssuerValidator = bool Function(String issuer, IdToken token);

/// Validates the claims of an [IdToken] according to OIDC Core §3.1.3.7.
class IdTokenValidator {
  IdTokenValidator({
    required this.clientIds,
    required this.issuerValidator,
    this.clockSkew = const Duration(minutes: 5),
    this.maxTokenAge = const Duration(hours: 1),
    this.additionalChecks,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    if (clientIds.isEmpty || clientIds.any((id) => id.isEmpty)) {
      throw ArgumentError('clientIds must not be empty');
    }
  }

  /// Accepts exactly the given issuers.
  static IssuerValidator exactIssuer(Set<String> issuers) =>
      (issuer, _) => issuers.contains(issuer);

  /// Accepted audiences. Usually exactly one client id; Apple uses the
  /// bundle id for native and the Services ID for web flows.
  final Set<String> clientIds;
  final IssuerValidator issuerValidator;
  final Duration clockSkew;

  /// Rejects tokens whose `iat` is older than this. Freshly issued tokens are
  /// expected immediately after a sign-in, so a stale token is suspicious.
  final Duration maxTokenAge;

  /// Optional provider specific checks; return `false` to reject.
  final bool Function(IdToken token)? additionalChecks;
  final DateTime Function() _clock;

  /// Throws [SocialLoginException] with
  /// [SocialLoginErrorCode.securityViolation] if any check fails.
  void validate(IdToken token, {required String? expectedNonce}) {
    final now = _clock().toUtc();

    final issuer = token.issuer;
    if (issuer == null || !issuerValidator(issuer, token)) {
      throw _violation('Unexpected ID token issuer');
    }

    final subject = token.subject;
    if (subject == null || subject.isEmpty) {
      throw _violation('ID token has no subject');
    }

    final audiences = token.audiences;
    if (audiences.isEmpty || !audiences.any(clientIds.contains)) {
      throw _violation('ID token audience does not match the client id');
    }
    final azp = token.authorizedParty;
    if (audiences.length > 1 && azp == null) {
      throw _violation('ID token with multiple audiences lacks azp');
    }
    if (azp != null && !clientIds.contains(azp)) {
      throw _violation('ID token authorized party does not match');
    }

    final expiresAt = token.expiresAt;
    if (expiresAt == null || !now.isBefore(expiresAt.add(clockSkew))) {
      throw _violation('ID token is expired');
    }

    final issuedAt = token.issuedAt;
    if (issuedAt == null) {
      throw _violation('ID token has no issued-at time');
    }
    if (issuedAt.isAfter(now.add(clockSkew))) {
      throw _violation('ID token was issued in the future');
    }
    if (now.difference(issuedAt) > maxTokenAge + clockSkew) {
      throw _violation('ID token is too old');
    }

    if (expectedNonce != null) {
      final nonce = token.nonce;
      if (nonce == null || !constantTimeEquals(nonce, expectedNonce)) {
        throw _violation('ID token nonce mismatch');
      }
    }

    final checks = additionalChecks;
    if (checks != null && !checks(token)) {
      throw _violation('ID token failed provider specific checks');
    }
  }

  static SocialLoginException _violation(String message) =>
      SocialLoginException(SocialLoginErrorCode.securityViolation, message);
}
