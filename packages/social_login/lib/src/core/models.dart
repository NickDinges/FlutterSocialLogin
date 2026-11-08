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

/// Postal address as defined by OpenID Connect Core §5.1.1.
@immutable
class SocialAddress {
  const SocialAddress({
    this.formatted,
    this.streetAddress,
    this.locality,
    this.region,
    this.postalCode,
    this.country,
  });

  /// Parses an OIDC `address` claim or the `address` object of a backend
  /// profile. Unknown keys are ignored, oversized values dropped.
  static SocialAddress? fromJson(Object? json) {
    if (json is! Map) return null;
    final address = SocialAddress(
      formatted: _boundedString(json['formatted']),
      streetAddress: _boundedString(json['street_address']),
      locality: _boundedString(json['locality']),
      region: _boundedString(json['region']),
      postalCode: _boundedString(json['postal_code']),
      country: _boundedString(json['country']),
    );
    return address.isEmpty ? null : address;
  }

  final String? formatted;

  /// Street, house number and optional additional lines separated by `\n`.
  final String? streetAddress;
  final String? locality;
  final String? region;
  final String? postalCode;

  /// Country name or ISO 3166-1 code, as delivered by the provider.
  final String? country;

  bool get isEmpty =>
      formatted == null &&
      streetAddress == null &&
      locality == null &&
      region == null &&
      postalCode == null &&
      country == null;

  @override
  String toString() => 'SocialAddress(<redacted>)';
}

/// Profile information about the signed-in user.
///
/// Built from validated ID token claims and/or from the `user` object your
/// backend returned (which may include data it fetched from provider APIs,
/// e.g. Google People API). [id] is the provider-scoped, stable subject
/// identifier. Never use [email] or [phoneNumber] as an account key: they
/// can change and may be unverified.
///
/// All fields except [id] come from the provider or the user and must be
/// treated as unverified input unless the corresponding `*Verified` flag is
/// `true`.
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
    this.phoneNumber,
    this.phoneNumberVerified,
    this.address,
  });

  factory SocialUser.fromIdToken(
    String providerId,
    IdToken token, {
    Map<String, String> hints = const {},
  }) {
    final given = token.givenName ?? hints['givenName'];
    final family = token.familyName ?? hints['familyName'];
    final composed = [given, family].whereType<String>().join(' ').trim();
    return SocialUser(
      providerId: providerId,
      id: token.subject!,
      email: token.email ?? hints['email'],
      emailVerified: token.emailVerified,
      name: token.name ?? (composed.isEmpty ? null : composed),
      givenName: given,
      familyName: family,
      pictureUrl: _httpsUri(token.picture),
      phoneNumber: token.phoneNumber,
      phoneNumberVerified: token.phoneNumberVerified,
      address: SocialAddress.fromJson(token.claims['address']),
    );
  }

  /// Parses the `user` object of a backend response. Keys use the OIDC
  /// standard claim names (`sub`, `given_name`, `phone_number`, ...).
  /// Returns `null` if no subject is present.
  static SocialUser? fromJson(String providerId, Object? json) {
    if (json is! Map) return null;
    final id = _boundedString(json['sub']);
    if (id == null) return null;
    return SocialUser(
      providerId: providerId,
      id: id,
      email: _boundedString(json['email']),
      emailVerified: _bool(json['email_verified']),
      name: _boundedString(json['name']),
      givenName: _boundedString(json['given_name']),
      familyName: _boundedString(json['family_name']),
      pictureUrl: _httpsUri(_boundedString(json['picture'], 2048)),
      phoneNumber: _boundedString(json['phone_number']),
      phoneNumberVerified: _bool(json['phone_number_verified']),
      address: SocialAddress.fromJson(json['address']),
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

  /// E.164 format if the provider follows OIDC, e.g. `+491711234567`.
  final String? phoneNumber;
  final bool? phoneNumberVerified;
  final SocialAddress? address;

  /// Fills gaps in this profile with values from [other] (same subject).
  /// Values already present here win.
  SocialUser mergeWith(SocialUser? other) {
    if (other == null || other.id != id || other.providerId != providerId) {
      return this;
    }
    return SocialUser(
      providerId: providerId,
      id: id,
      email: email ?? other.email,
      emailVerified: email != null ? emailVerified : other.emailVerified,
      name: name ?? other.name,
      givenName: givenName ?? other.givenName,
      familyName: familyName ?? other.familyName,
      pictureUrl: pictureUrl ?? other.pictureUrl,
      phoneNumber: phoneNumber ?? other.phoneNumber,
      phoneNumberVerified: phoneNumber != null
          ? phoneNumberVerified
          : other.phoneNumberVerified,
      address: address ?? other.address,
    );
  }

  @override
  String toString() => 'SocialUser(provider: $providerId, id: <redacted>)';
}

String? _boundedString(Object? value, [int maxLength = 512]) {
  if (value is! String) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed.length > maxLength) return null;
  return trimmed;
}

bool? _bool(Object? value) {
  if (value is bool) return value;
  if (value == 'true') return true;
  if (value == 'false') return false;
  return null;
}

Uri? _httpsUri(String? value) {
  if (value == null) return null;
  final uri = Uri.tryParse(value);
  return uri != null && uri.isScheme('https') && uri.host.isNotEmpty
      ? uri
      : null;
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
