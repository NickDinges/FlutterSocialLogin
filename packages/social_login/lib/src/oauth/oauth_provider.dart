import 'package:flutter/foundation.dart';

import '../core/models.dart';
import '../core/social_login_exception.dart';
import '../core/social_provider.dart';
import '../oidc/id_token.dart';
import 'pkce.dart';
import 'secure_random.dart';

/// Parameters that are controlled by this package and must never be
/// overridden through [OAuthProvider.additionalParameters].
const Set<String> reservedAuthorizationParameters = {
  'response_type',
  'client_id',
  'redirect_uri',
  'scope',
  'state',
  'nonce',
  'code_challenge',
  'code_challenge_method',
  'response_mode',
  'request',
  'request_uri',
};

/// Maximum accepted length of single callback parameters.
const int _maxParameterLength = 4096;

/// Per-flow secrets generated for one authorization request.
@immutable
class AuthorizationRequestState {
  AuthorizationRequestState({String? state, Pkce? pkce, this.nonce})
    : state = state ?? secureRandomString(),
      pkce = pkce ?? Pkce.generate();

  final String state;
  final Pkce pkce;
  final String? nonce;

  @override
  String toString() => 'AuthorizationRequestState(<redacted>)';
}

/// Generic OAuth 2.0 / OpenID Connect provider using the Authorization Code
/// flow with PKCE in the system browser, as mandated by RFC 8252 (OAuth 2.0
/// for Native Apps) and RFC 9700 (OAuth 2.0 Security Best Current Practice).
///
/// Use it directly for providers without a dedicated class, or extend it.
class OAuthProvider implements SocialProvider {
  OAuthProvider({
    required this.id,
    required this.displayName,
    required this.clientId,
    required this.authorizationEndpoint,
    required this.redirectUri,
    this.tokenEndpoint,
    Uri? callbackUri,
    List<String> scopes = const [],
    Map<String, String> additionalParameters = const {},
    this.openIdConnect = false,
    this.issuer,
    IssuerValidator? issuerValidator,
    this.claimsValidator,
    this.supportsPublicClientExchange = false,
    this.preferEphemeralSession = false,
    this.scopeDelimiter = ' ',
    this.responseMode,
  }) : callbackUri = callbackUri ?? redirectUri,
       scopes = List.unmodifiable(scopes),
       additionalParameters = Map.unmodifiable(additionalParameters),
       issuerValidator =
           issuerValidator ??
           (issuer == null ? null : IdTokenValidator.exactIssuer({issuer})) {
    _validateConfiguration();
  }

  @override
  final String id;
  @override
  final String displayName;
  final String clientId;
  final Uri authorizationEndpoint;
  final Uri? tokenEndpoint;

  /// The `redirect_uri` registered at the provider.
  final Uri redirectUri;

  /// The URI the browser session waits for. Equals [redirectUri] unless an
  /// HTTPS bridge on your backend forwards the response to the app (needed
  /// for providers that only accept HTTPS redirects, e.g. Sign in with Apple
  /// on Android).
  final Uri callbackUri;
  final List<String> scopes;
  final Map<String, String> additionalParameters;
  final bool openIdConnect;

  /// Expected issuer identifier. Used for the RFC 9207 `iss` response
  /// parameter and, unless [issuerValidator] is given, for ID tokens.
  final String? issuer;
  final IssuerValidator? issuerValidator;

  /// Extra provider specific ID token checks (e.g. Google `hd`).
  final bool Function(IdToken token)? claimsValidator;

  @override
  final bool supportsPublicClientExchange;

  /// Do not share cookies with the user's browser (Apple platforms only).
  /// More private, but the user has to log in to the provider every time.
  final bool preferEphemeralSession;
  final String scopeDelimiter;
  final String? responseMode;

  /// Validator for ID tokens issued to this client, if this is an OIDC
  /// provider.
  IdTokenValidator? get idTokenValidator {
    final validator = issuerValidator;
    if (!openIdConnect || validator == null) return null;
    return IdTokenValidator(
      clientIds: {clientId},
      issuerValidator: validator,
      additionalChecks: claimsValidator,
    );
  }

  void _validateConfiguration() {
    void fail(String message) => throw SocialLoginException(
      SocialLoginErrorCode.configuration,
      '$id: $message',
      providerId: id,
    );

    if (id.isEmpty || !RegExp(r'^[a-z0-9_\-]+$').hasMatch(id)) {
      fail('provider id must match [a-z0-9_-]+');
    }
    if (clientId.trim().isEmpty || clientId.contains(RegExp(r'\s'))) {
      fail('clientId must be non-empty and must not contain whitespace');
    }
    _requireHttpsEndpoint(authorizationEndpoint, 'authorizationEndpoint', fail);
    final token = tokenEndpoint;
    if (token != null) _requireHttpsEndpoint(token, 'tokenEndpoint', fail);
    if (supportsPublicClientExchange && token == null) {
      fail('public client exchange requires a tokenEndpoint');
    }
    _requireRedirect(redirectUri, 'redirectUri', fail);
    _requireRedirect(callbackUri, 'callbackUri', fail);
    if (openIdConnect && issuerValidator == null) {
      fail('OpenID Connect providers need an issuer or issuerValidator');
    }
    for (final scope in scopes) {
      if (scope.isEmpty || scope.contains(RegExp(r'[\s,]'))) {
        fail('invalid scope "$scope"');
      }
    }
    for (final key in additionalParameters.keys) {
      if (reservedAuthorizationParameters.contains(key.toLowerCase())) {
        fail('additionalParameters must not override "$key"');
      }
    }
  }

  static void _requireHttpsEndpoint(
    Uri uri,
    String name,
    void Function(String) fail,
  ) {
    if (!uri.isScheme('https') || uri.host.isEmpty) {
      fail('$name must be an absolute https URL');
    }
    if (uri.hasFragment || uri.userInfo.isNotEmpty) {
      fail('$name must not contain a fragment or credentials');
    }
  }

  static void _requireRedirect(
    Uri uri,
    String name,
    void Function(String) fail,
  ) {
    if (uri.hasFragment || uri.userInfo.isNotEmpty || uri.hasQuery) {
      fail('$name must not contain a query, fragment or credentials');
    }
    if (uri.isScheme('https')) {
      if (uri.host.isEmpty) fail('$name needs a host');
      return;
    }
    if (uri.isScheme('http')) {
      // Loopback redirects (RFC 8252 §7.3) are not supported by the native
      // browser integrations, plain http is never acceptable.
      fail('$name must not use http');
    }
    // RFC 8252 §7.1: private-use schemes MUST be reverse domain names to
    // reduce the risk of other apps claiming the same scheme.
    if (!uri.scheme.contains('.')) {
      fail(
        '$name must use https or a reverse-domain custom scheme '
        '(e.g. com.example.app:/oauth2redirect)',
      );
    }
  }

  /// Builds the authorization request URL.
  @visibleForTesting
  Uri buildAuthorizationUri(AuthorizationRequestState request) {
    final parameters = <String, String>{
      ...authorizationEndpoint.queryParameters,
      ...additionalParameters,
      'response_type': 'code',
      'client_id': clientId,
      'redirect_uri': redirectUri.toString(),
      'state': request.state,
      'code_challenge': request.pkce.codeChallenge,
      'code_challenge_method': Pkce.method,
      if (scopes.isNotEmpty) 'scope': scopes.join(scopeDelimiter),
      if (request.nonce != null) 'nonce': request.nonce!,
      'response_mode': ?responseMode,
    };
    return authorizationEndpoint.replace(queryParameters: parameters);
  }

  /// Creates the per-request secrets. Override to customise.
  @protected
  AuthorizationRequestState createRequestState() => AuthorizationRequestState(
    nonce: openIdConnect ? secureRandomString() : null,
  );

  @override
  Future<AuthorizationGrant> authorize(AuthorizationContext context) async {
    final request = createRequestState();
    final callback = await context.nativeBridge.authenticate(
      authorizationUri: buildAuthorizationUri(request),
      callbackUri: callbackUri,
      preferEphemeralSession: preferEphemeralSession,
    );
    return parseCallback(callback, request);
  }

  /// Validates the redirect and extracts the authorization code.
  ///
  /// Order of checks follows RFC 6749 §10.12 / RFC 9700 §4.7: the `state`
  /// is verified before anything else in the response is trusted.
  @visibleForTesting
  AuthorizationGrant parseCallback(
    Uri callback,
    AuthorizationRequestState request,
  ) {
    if (!_matchesCallbackUri(callback)) {
      throw _violation('Redirect does not match the expected callback URI');
    }

    final all = callback.queryParametersAll;
    String? single(String name) {
      final values = all[name];
      if (values == null || values.isEmpty) return null;
      if (values.length > 1) {
        // Parameter pollution: an attacker could append a second value.
        throw _violation('Duplicate "$name" parameter in redirect');
      }
      final value = values.single;
      if (value.length > _maxParameterLength) {
        throw _violation('Oversized "$name" parameter in redirect');
      }
      return value;
    }

    final state = single('state');
    if (state == null) {
      throw _violation('Redirect is missing the state parameter');
    }
    if (!constantTimeEquals(state, request.state)) {
      throw _violation('State mismatch (possible CSRF or replay)');
    }

    // RFC 9207: authorization server issuer identification. Defends against
    // mix-up attacks when several providers share one redirect URI.
    final iss = single('iss');
    if (iss != null && issuer != null && iss != issuer) {
      throw _violation('Unexpected issuer in authorization response');
    }

    final error = single('error');
    if (error != null) {
      final code = sanitizeErrorCode(error);
      if (code == 'access_denied' || code == 'user_cancelled_login') {
        throw SocialLoginException(
          SocialLoginErrorCode.cancelled,
          'The user denied the authorization request',
          providerErrorCode: code,
          providerId: id,
        );
      }
      throw SocialLoginException(
        SocialLoginErrorCode.providerError,
        'The provider rejected the authorization request',
        providerErrorCode: code,
        providerId: id,
      );
    }

    final code = single('code');
    if (code == null || code.isEmpty) {
      throw SocialLoginException(
        SocialLoginErrorCode.invalidResponse,
        'Redirect contains no authorization code',
        providerId: id,
      );
    }

    return AuthorizationGrant(
      providerId: id,
      authorizationCode: code,
      clientId: clientId,
      codeVerifier: request.pkce.codeVerifier,
      redirectUri: redirectUri,
      nonce: request.nonce,
      userHints: extractUserHints(single),
    );
  }

  /// Hook for providers that deliver extra data in the redirect.
  @protected
  Map<String, String> extractUserHints(String? Function(String) parameter) =>
      const {};

  bool _matchesCallbackUri(Uri actual) {
    final expected = callbackUri;
    String normalizePath(String path) => path.isEmpty ? '/' : path;
    return actual.scheme.toLowerCase() == expected.scheme.toLowerCase() &&
        actual.host.toLowerCase() == expected.host.toLowerCase() &&
        actual.port == expected.port &&
        actual.userInfo.isEmpty &&
        normalizePath(actual.path) == normalizePath(expected.path);
  }

  SocialLoginException _violation(String message) => SocialLoginException(
    SocialLoginErrorCode.securityViolation,
    message,
    providerId: id,
  );

  @override
  String toString() => 'OAuthProvider($id)';
}
