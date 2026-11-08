/// Categorised error codes so that callers can react without parsing
/// messages.
enum SocialLoginErrorCode {
  /// The user aborted the flow (closed the browser / sheet, denied consent).
  cancelled,

  /// The integration is misconfigured (e.g. non-HTTPS endpoint, missing
  /// client id, provider not registered). This is a developer error.
  configuration,

  /// A security check failed: state mismatch, nonce mismatch, unexpected
  /// issuer/audience, expired token, parameter injection, ... Treat as a
  /// potential attack and never retry automatically.
  securityViolation,

  /// The identity provider returned an OAuth error (e.g. `invalid_grant`).
  providerError,

  /// The response from the provider or backend could not be understood.
  invalidResponse,

  /// Transport level problem (timeout, DNS, TLS, non-2xx status).
  network,

  /// The requested provider / flow is not supported on this platform.
  unsupportedPlatform,

  /// Another sign-in flow is already running.
  concurrentFlow,

  /// Unexpected native platform error.
  platform,
}

/// The only exception type thrown by this package.
///
/// Messages are designed to be safe to log: they never contain tokens,
/// authorization codes, PKCE verifiers or nonces.
class SocialLoginException implements Exception {
  const SocialLoginException(
    this.code,
    this.message, {
    this.providerErrorCode,
    this.providerId,
  });

  final SocialLoginErrorCode code;
  final String message;

  /// OAuth `error` value as reported by the provider (e.g. `access_denied`).
  /// Untrusted input, sanitised to a restricted character set.
  final String? providerErrorCode;

  final String? providerId;

  bool get isCancellation => code == SocialLoginErrorCode.cancelled;

  @override
  String toString() {
    final buffer = StringBuffer('SocialLoginException(${code.name}');
    if (providerId != null) buffer.write(', provider: $providerId');
    if (providerErrorCode != null) buffer.write(', error: $providerErrorCode');
    buffer.write('): $message');
    return buffer.toString();
  }
}

/// Restricts untrusted provider supplied error codes to the character set
/// allowed by RFC 6749 §4.1.2.1 and a sane length, so they can be logged and
/// displayed without injection issues.
String? sanitizeErrorCode(String? value) {
  if (value == null) return null;
  final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9_.\-]'), '');
  if (cleaned.isEmpty) return null;
  return cleaned.length > 64 ? cleaned.substring(0, 64) : cleaned;
}
