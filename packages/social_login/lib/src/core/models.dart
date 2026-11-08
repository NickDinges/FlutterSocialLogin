import 'package:flutter/foundation.dart';

import '../oidc/id_token.dart';

/// The outcome of the front-channel part of a sign-in: an authorization code
/// plus everything a token exchange needs.
///
/// A grant is single-use and short-lived (authorization codes typically
/// expire after 30-600 seconds). Never persist or log it.
@immutable
class AuthorizationGrant {
  const AuthorizationGrant({
    required this.providerId,
    required this.authorizationCode,
    required this.clientId,
    this.codeVerifier,
    this.redirectUri,
    this.nonce,
    this.idToken,
    this.userHints = const {},
  });

  final String providerId;
  final String authorizationCode;

  /// The client id the code was issued to. Lets a backend that serves
  /// several apps pick the right credentials.
  final String clientId;

  /// PKCE verifier. Must accompany the code in the token request.
  final String? codeVerifier;

  /// The exact `redirect_uri` sent in the authorization request; must be
  /// repeated verbatim in the token request (RFC 6749 §4.1.3).
  final Uri? redirectUri;

  /// The raw nonce sent to the provider. A backend must compare it with the
  /// `nonce` claim of the ID token it obtains.
  final String? nonce;

  /// ID token delivered in the front channel (Sign in with Apple native).
  /// Its claims were validated on the device, its signature was NOT.
  final IdToken? idToken;

  /// Data the provider delivers only once and only on the client, e.g. the
  /// user's name on the first Sign in with Apple. Unverified user input.
  final Map<String, String> userHints;

  @override
  String toString() =>
      'AuthorizationGrant(provider: $providerId, code: <redacted>)';
}

/// OAuth 2.0 token response (RFC 6749 §5.1).
@immutable
class OAuthTokens {
  const OAuthTokens({
    required this.accessToken,
    required this.tokenType,
    this.expiresAt,
    this.refreshToken,
    this.idToken,
    this.scopes = const {},
  });

  final String accessToken;
  final String tokenType;
  final DateTime? expiresAt;
  final String? refreshToken;
  final IdToken? idToken;
  final Set<String> scopes;

  bool isExpired({
    DateTime? now,
    Duration leeway = const Duration(seconds: 30),
  }) {
    final expiry = expiresAt;
    if (expiry == null) return false;
    return !(now ?? DateTime.now()).toUtc().add(leeway).isBefore(expiry);
  }

  @override
  String toString() =>
      'OAuthTokens(type: $tokenType, expiresAt: $expiresAt, '
      'hasRefreshToken: ${refreshToken != null}, '
      'hasIdToken: ${idToken != null}, <tokens redacted>)';
}

/// Basic profile information about the signed-in user.
///
/// Built either from validated ID token claims or from data your backend
/// returned. [id] is the provider-scoped, stable subject identifier. Never
/// use [email] as an account key: it can change and, depending on the
/// provider, may be unverified.
@immutable
class SocialUser {
  const SocialUser({
    required this.providerId,
    required this.id,
    this.email,
    this.emailVerified,
    this.name,
    this.givenName,
    this.familyName,
    this.pictureUrl,
  });

  factory SocialUser.fromIdToken(
    String providerId,
    IdToken token, {
    Map<String, String> hints = const {},
  }) {
    final given = token.givenName ?? hints['givenName'];
    final family = token.familyName ?? hints['familyName'];
    final composed = [given, family].whereType<String>().join(' ').trim();
    final picture = token.picture;
    final pictureUri = picture == null ? null : Uri.tryParse(picture);
    return SocialUser(
      providerId: providerId,
      id: token.subject!,
      email: token.email ?? hints['email'],
      emailVerified: token.emailVerified,
      name: token.name ?? (composed.isEmpty ? null : composed),
      givenName: given,
      familyName: family,
      pictureUrl: pictureUri?.isScheme('https') == true ? pictureUri : null,
    );
  }

  final String providerId;
  final String id;
  final String? email;
  final bool? emailVerified;
  final String? name;
  final String? givenName;
  final String? familyName;
  final Uri? pictureUrl;

  @override
  String toString() => 'SocialUser(provider: $providerId, id: <redacted>)';
}

/// Final result of [SocialLogin.signIn].
@immutable
class SocialAuthResult {
  const SocialAuthResult({
    required this.providerId,
    this.user,
    this.tokens,
    this.session,
  });

  final String providerId;

  /// Profile data, if available.
  final SocialUser? user;

  /// Provider tokens. Only set by [DirectTokenExchanger].
  final OAuthTokens? tokens;

  /// Whatever your backend returned (e.g. your own session token). Only set
  /// by [BackendTokenExchanger].
  final Map<String, Object?>? session;

  @override
  String toString() =>
      'SocialAuthResult(provider: $providerId, '
      'hasUser: ${user != null}, hasTokens: ${tokens != null}, '
      'hasSession: ${session != null})';
}
