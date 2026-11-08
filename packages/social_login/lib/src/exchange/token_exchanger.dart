import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/models.dart';
import '../core/social_login_exception.dart';
import '../core/social_provider.dart';
import '../oauth/oauth_provider.dart';
import '../oidc/id_token.dart';
import 'http_support.dart';

/// Completes a sign-in by turning an [AuthorizationGrant] into a result.
abstract interface class TokenExchanger {
  Future<SocialAuthResult> exchange(
    AuthorizationGrant grant,
    SocialProvider provider,
  );
}

/// Recommended: hands the grant to YOUR backend, which redeems the code with
/// the provider (holding the client secret where required), verifies the ID
/// token signature, links the account and returns its own session.
///
/// The request is a JSON `POST`:
///
/// ```json
/// {
///   "provider": "google",
///   "clientId": "...",
///   "code": "...",
///   "codeVerifier": "...",
///   "redirectUri": "com.example.app:/oauth2redirect",
///   "nonce": "...",
///   "idToken": "...",          // only Sign in with Apple (native)
///   "user": {"givenName": "…"} // only Sign in with Apple, first login
/// }
/// ```
///
/// Any 2xx JSON object response is returned as [SocialAuthResult.session].
/// An optional `user` object in the response (OIDC claim names: `sub`,
/// `email`, `email_verified`, `given_name`, `family_name`, `phone_number`,
/// `phone_number_verified`, `address`) becomes [SocialAuthResult.user].
class BackendTokenExchanger implements TokenExchanger {
  BackendTokenExchanger({
    required this.endpoint,
    http.Client? httpClient,
    this.headers,
    this.timeout = const Duration(seconds: 20),
  }) : _client = httpClient ?? http.Client() {
    if (!endpoint.isScheme('https') ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasFragment) {
      throw const SocialLoginException(
        SocialLoginErrorCode.configuration,
        'Backend endpoint must be an absolute https URL',
      );
    }
  }

  final Uri endpoint;
  final http.Client _client;

  /// Additional headers per request, e.g. an App Check / Play Integrity /
  /// App Attest token so the backend can verify the calling app.
  final Future<Map<String, String>> Function()? headers;
  final Duration timeout;

  @override
  Future<SocialAuthResult> exchange(
    AuthorizationGrant grant,
    SocialProvider provider,
  ) async {
    final request = http.Request('POST', endpoint)
      ..headers.addAll({
        ...?await headers?.call(),
        'content-type': 'application/json; charset=utf-8',
        'accept': 'application/json',
      })
      ..body = json.encode({
        'provider': grant.providerId,
        'clientId': grant.clientId,
        'code': grant.authorizationCode,
        if (grant.codeVerifier != null) 'codeVerifier': grant.codeVerifier,
        if (grant.redirectUri != null)
          'redirectUri': grant.redirectUri.toString(),
        if (grant.nonce != null) 'nonce': grant.nonce,
        if (grant.idToken != null) 'idToken': grant.idToken!.raw,
        if (grant.userHints.isNotEmpty) 'user': grant.userHints,
      });

    final (status, body) = await sendJsonRequest(
      _client,
      request,
      timeout: timeout,
      providerId: provider.id,
    );
    if (status < 200 || status > 299) {
      throw SocialLoginException(
        status == 401 || status == 403
            ? SocialLoginErrorCode.securityViolation
            : SocialLoginErrorCode.network,
        'Backend rejected the sign-in (HTTP $status)',
        providerErrorCode: sanitizeErrorCode(body?['error'] as String?),
        providerId: provider.id,
      );
    }
    if (body == null) {
      throw SocialLoginException(
        SocialLoginErrorCode.invalidResponse,
        'Backend returned no JSON object',
        providerId: provider.id,
      );
    }
    // The backend's view of the user (verified server side) wins; data from
    // the front channel only fills gaps.
    final idToken = grant.idToken;
    final fromBackend = SocialUser.fromJson(provider.id, body['user']);
    final fromDevice = idToken == null
        ? null
        : SocialUser.fromIdToken(provider.id, idToken, hints: grant.userHints);
    return SocialAuthResult(
      providerId: provider.id,
      session: Map.unmodifiable(body),
      user: fromBackend?.mergeWith(fromDevice) ?? fromDevice,
    );
  }
}

/// Redeems the code directly at the provider's token endpoint as a public
/// client (PKCE, no client secret) - RFC 8252 §8.5.
///
/// Only for providers with [SocialProvider.supportsPublicClientExchange]
/// (Google, Microsoft, X, generic OIDC). Use it for apps without a backend
/// that only need provider tokens (e.g. to call the provider's API).
///
/// Never send the obtained ID token to a backend as proof of identity
/// without verifying its signature there.
class DirectTokenExchanger implements TokenExchanger {
  DirectTokenExchanger({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
    DateTime Function()? clock,
  }) : _client = httpClient ?? http.Client(),
       _clock = clock ?? DateTime.now;

  final http.Client _client;
  final Duration timeout;
  final DateTime Function() _clock;

  @override
  Future<SocialAuthResult> exchange(
    AuthorizationGrant grant,
    SocialProvider provider,
  ) async {
    final frontChannelIdToken = grant.idToken;
    if (frontChannelIdToken != null && grant.providerId == provider.id) {
      // Sign in with Apple (native): the operating system delivered an ID
      // token whose claims were already validated by the provider. There is
      // nothing to redeem without a client secret.
      return SocialAuthResult(
        providerId: provider.id,
        user: SocialUser.fromIdToken(
          provider.id,
          frontChannelIdToken,
          hints: grant.userHints,
        ),
      );
    }
    if (provider is! OAuthProvider ||
        !provider.supportsPublicClientExchange ||
        provider.tokenEndpoint == null) {
      throw SocialLoginException(
        SocialLoginErrorCode.configuration,
        '${provider.id} requires a confidential client; '
        'use BackendTokenExchanger',
        providerId: provider.id,
      );
    }
    if (grant.providerId != provider.id || grant.codeVerifier == null) {
      throw SocialLoginException(
        SocialLoginErrorCode.securityViolation,
        'Grant does not belong to this provider',
        providerId: provider.id,
      );
    }

    final request = http.Request('POST', provider.tokenEndpoint!)
      ..headers['accept'] = 'application/json'
      ..bodyFields = {
        'grant_type': 'authorization_code',
        'code': grant.authorizationCode,
        'redirect_uri': grant.redirectUri.toString(),
        'client_id': grant.clientId,
        'code_verifier': grant.codeVerifier!,
      };

    final (status, body) = await sendJsonRequest(
      _client,
      request,
      timeout: timeout,
      providerId: provider.id,
    );
    if (body == null) {
      throw SocialLoginException(
        SocialLoginErrorCode.invalidResponse,
        'Token endpoint returned no JSON (HTTP $status)',
        providerId: provider.id,
      );
    }
    if (status != 200 || body['error'] != null) {
      throw SocialLoginException(
        SocialLoginErrorCode.providerError,
        'Token request failed (HTTP $status)',
        providerErrorCode: sanitizeErrorCode(body['error']?.toString()),
        providerId: provider.id,
      );
    }

    final tokens = _parseTokens(body, provider);
    IdToken? idToken = tokens.idToken;
    final validator = provider.idTokenValidator;
    if (validator != null) {
      if (idToken == null) {
        throw SocialLoginException(
          SocialLoginErrorCode.invalidResponse,
          'OpenID Connect token response lacks an id_token',
          providerId: provider.id,
        );
      }
      validator.validate(idToken, expectedNonce: grant.nonce);
    } else {
      idToken = null;
    }

    return SocialAuthResult(
      providerId: provider.id,
      tokens: tokens,
      user: idToken == null
          ? null
          : SocialUser.fromIdToken(provider.id, idToken),
    );
  }

  OAuthTokens _parseTokens(Map<String, Object?> body, OAuthProvider provider) {
    SocialLoginException invalid(String m) => SocialLoginException(
      SocialLoginErrorCode.invalidResponse,
      m,
      providerId: provider.id,
    );

    final accessToken = body['access_token'];
    if (accessToken is! String || accessToken.isEmpty) {
      throw invalid('Token response lacks an access_token');
    }
    final tokenType = body['token_type'];
    if (tokenType is! String || tokenType.toLowerCase() != 'bearer') {
      // RFC 6749 §7.1: unknown token types must not be used.
      throw invalid('Unsupported token_type');
    }
    final expiresIn = switch (body['expires_in']) {
      final int v => v,
      final String v => int.tryParse(v),
      _ => null,
    };
    final idTokenRaw = body['id_token'];
    final scope = body['scope'];
    return OAuthTokens(
      accessToken: accessToken,
      tokenType: 'Bearer',
      expiresAt: expiresIn == null || expiresIn <= 0
          ? null
          : _clock().toUtc().add(Duration(seconds: expiresIn)),
      refreshToken: body['refresh_token'] is String
          ? body['refresh_token'] as String
          : null,
      idToken: idTokenRaw is String ? IdToken.parse(idTokenRaw) : null,
      scopes: scope is String
          ? scope.split(RegExp(r'[\s,]+')).where((s) => s.isNotEmpty).toSet()
          : const {},
    );
  }
}
