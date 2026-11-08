import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_failure.dart';
import '../config.dart';
import '../logging/log.dart';

/// What the app sends to `POST /auth/social` (see the Flutter package's
/// `BackendTokenExchanger`).
class SignInRequest {
  const SignInRequest({
    required this.provider,
    required this.clientId,
    required this.code,
    this.codeVerifier,
    this.redirectUri,
    this.nonce,
    this.idToken,
    this.userHints = const {},
  });

  /// Validates types and lengths of the untrusted JSON body.
  factory SignInRequest.fromJson(Map<String, Object?> json) {
    String? str(String key, {bool required = false, int max = 4096}) {
      final value = json[key];
      if (value == null) {
        if (required)
          throw AuthFailure('invalid_request', 'missing $key', status: 400);
        return null;
      }
      if (value is! String || value.isEmpty || value.length > max) {
        throw AuthFailure('invalid_request', 'invalid $key', status: 400);
      }
      return value;
    }

    final hints = <String, String>{};
    final user = json['user'];
    if (user is Map) {
      for (final key in const ['givenName', 'familyName', 'email']) {
        final v = user[key];
        if (v is String && v.isNotEmpty && v.length <= 256) hints[key] = v;
      }
    }
    final verifier = str('codeVerifier', max: 128);
    if (verifier != null &&
        !RegExp(r'^[A-Za-z0-9\-._~]{43,128}$').hasMatch(verifier)) {
      throw const AuthFailure(
        'invalid_request',
        'invalid codeVerifier',
        status: 400,
      );
    }
    return SignInRequest(
      provider: str('provider', required: true, max: 32)!,
      clientId: str('clientId', required: true, max: 256)!,
      code: str('code', required: true)!,
      codeVerifier: verifier,
      redirectUri: str('redirectUri', max: 512),
      nonce: str('nonce', max: 256),
      idToken: str('idToken', max: 16 * 1024),
      userHints: hints,
    );
  }

  final String provider;
  final String clientId;
  final String code;
  final String? codeVerifier;
  final String? redirectUri;
  final String? nonce;
  final String? idToken;
  final Map<String, String> userHints;

  /// For debug logs: which fields are present, never their values.
  Map<String, Object?> describe() => {
    'provider': provider,
    'clientId': clientId,
    'redirectUri': redirectUri,
    'hasCodeVerifier': codeVerifier != null,
    'hasNonce': nonce != null,
    'hasIdToken': idToken != null,
    'userHints': userHints.keys.toList(),
  };
}

/// A user identity whose authenticity the backend has verified.
class VerifiedIdentity {
  const VerifiedIdentity({
    required this.provider,
    required this.subject,
    required this.clientId,
    this.email,
    this.emailVerified,
    this.givenName,
    this.familyName,
    this.name,
    this.picture,
    this.phoneNumber,
    this.phoneNumberVerified,
  });

  final String provider;

  /// Stable, provider-scoped user id. Together with [provider] the account
  /// key - never the e-mail address.
  final String subject;
  final String clientId;
  final String? email;
  final bool? emailVerified;
  final String? givenName;
  final String? familyName;
  final String? name;
  final String? picture;
  final String? phoneNumber;
  final bool? phoneNumberVerified;

  /// OIDC-style representation returned to the app as `user`.
  Map<String, Object?> toClaims() => {
    'sub': subject,
    'email': ?email,
    'email_verified': ?emailVerified,
    'given_name': ?givenName,
    'family_name': ?familyName,
    'name': ?name,
    if (picture != null && picture!.startsWith('https://')) 'picture': picture,
    'phone_number': ?phoneNumber,
    'phone_number_verified': ?phoneNumberVerified,
  };
}

/// Verifies a sign-in for one provider.
abstract class ProviderVerifier {
  ProviderVerifier(this.config, this.client);

  final ProviderConfig config;
  final http.Client client;
  late final Log log = Log('provider.${config.id}');

  String get id => config.id;

  /// Whether the provider needs a `redirect_uri` (code flow in a browser).
  bool requiresRedirectUri(SignInRequest request) => true;

  /// Configuration problems reported at startup.
  List<String> configurationWarnings() => [
    if (config.redirectUris.isEmpty)
      '${config.id}: no ${config.id.toUpperCase()}_REDIRECT_URIS configured - '
          'browser sign-ins will be rejected',
  ];

  Future<VerifiedIdentity> verify(SignInRequest request) async {
    if (!config.clientIds.contains(request.clientId)) {
      throw AuthFailure(
        'invalid_client',
        'client id ${request.clientId} not allowed',
        status: 400,
      );
    }
    if (requiresRedirectUri(request)) {
      final redirect = request.redirectUri;
      if (redirect == null || !config.redirectUris.contains(redirect)) {
        throw AuthFailure(
          'redirect_uri_not_allowed',
          'redirect_uri $redirect is not in the allow-list',
          status: 400,
        );
      }
      if (request.codeVerifier == null) {
        throw const AuthFailure(
          'invalid_request',
          'PKCE code verifier missing',
          status: 400,
        );
      }
    }
    log.debug('verifying sign-in', request.describe());
    return verifyRequest(request);
  }

  Future<VerifiedIdentity> verifyRequest(SignInRequest request);

  /// Redeems an authorization code (RFC 6749 §4.1.3).
  Future<Map<String, Object?>> exchangeCode(
    Uri tokenEndpoint,
    Map<String, String> fields, {
    Map<String, String> headers = const {},
  }) async {
    final request = http.Request('POST', tokenEndpoint)
      ..headers.addAll({'accept': 'application/json', ...headers})
      ..bodyFields = fields;
    final body = await log.timed('token exchange', () => _sendJson(request), {
      'endpoint': tokenEndpoint.toString(),
    });
    if (body.$1 != 200 ||
        body.$2['error'] != null ||
        body.$2['access_token'] is! String) {
      final error = body.$2['error'];
      throw AuthFailure(
        'token_exchange_failed',
        'token endpoint returned ${body.$1} ${error is String ? error : ''}',
      );
    }
    return body.$2;
  }

  /// GET with optional bearer token, returns the decoded JSON object.
  Future<Map<String, Object?>> getJson(
    Uri uri, {
    String? bearer,
    Map<String, String> headers = const {},
    String failureReason = 'profile_fetch_failed',
  }) async {
    final request = http.Request('GET', uri)
      ..headers.addAll({
        'accept': 'application/json',
        'authorization': ?(bearer == null ? null : 'Bearer $bearer'),
        ...headers,
      });
    final (status, body) = await _sendJson(request);
    if (status != 200) {
      throw AuthFailure(
        failureReason,
        '${uri.host}${uri.path} returned $status',
      );
    }
    return body;
  }

  Future<(int, Map<String, Object?>)> _sendJson(http.Request request) async {
    final response = await http.Response.fromStream(await client.send(request));
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      decoded = null;
    }
    return (
      response.statusCode,
      decoded is Map<String, Object?> ? decoded : <String, Object?>{},
    );
  }
}
