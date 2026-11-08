import 'package:http/http.dart' as http;

import '../auth/auth_failure.dart';
import '../config.dart';
import '../jwt/apple_client_secret.dart';
import '../jwt/jwks.dart';
import '../jwt/jwt.dart';
import 'oidc_verifier.dart';
import 'provider_verifier.dart';

/// Sign in with Apple, native (ID token from the device + code) and web.
class AppleVerifier extends OidcVerifier {
  AppleVerifier(
    ProviderConfig config,
    http.Client client,
    JwtVerifier verifier, {
    JwksCache? jwks,
  }) : _secret = _createSecret(config),
       super(
         config,
         client,
         tokenEndpoint: Uri.parse('https://appleid.apple.com/auth/token'),
         jwks:
             jwks ??
             JwksCache(
               Uri.parse('https://appleid.apple.com/auth/keys'),
               client,
             ),
         issuerValidator: (iss, _) => iss == 'https://appleid.apple.com',
         jwtVerifier: verifier,
       );

  final AppleClientSecret? _secret;

  static AppleClientSecret? _createSecret(ProviderConfig config) {
    final team = config.options['TEAM_ID'];
    final key = config.options['KEY_ID'];
    final pem = config.options['PRIVATE_KEY'];
    if (team == null || key == null || pem == null) return null;
    return AppleClientSecret(teamId: team, keyId: key, privateKeyPem: pem);
  }

  @override
  bool requiresRedirectUri(SignInRequest request) => request.idToken == null;

  @override
  List<String> configurationWarnings() => [
    if (_secret == null)
      'apple: APPLE_TEAM_ID / APPLE_KEY_ID / APPLE_PRIVATE_KEY(_FILE) missing - '
          'native sign-ins are accepted by ID token signature only, web sign-ins will fail',
  ];

  @override
  Future<VerifiedIdentity> verifyRequest(SignInRequest request) async {
    final nonce = request.nonce;
    if (nonce == null) {
      throw const AuthFailure('invalid_nonce', 'nonce missing', status: 400);
    }
    final secret = _secret;
    final deviceToken = request.idToken;

    Jwt? deviceJwt;
    if (deviceToken != null) {
      // Native: the token came from the device - verify it fully.
      deviceJwt = await jwtVerifier.verify(
        deviceToken,
        jwks: jwks,
        issuerValidator: issuerValidator,
        audiences: {request.clientId},
        expectedNonce: nonce,
      );
      if (secret == null) {
        log.debug('apple code not redeemed: no signing key configured');
        return identityFromJwt(
          deviceJwt,
          request.clientId,
          hints: request.userHints,
        );
      }
    } else if (secret == null) {
      throw const AuthFailure(
        'server_misconfigured',
        'apple key missing',
        status: 500,
      );
    }

    // Redeem the code: proves it is fresh and was issued to us.
    final tokens = await exchangeCode(tokenEndpoint, {
      'grant_type': 'authorization_code',
      'code': request.code,
      'client_id': request.clientId,
      'client_secret': secret.create(request.clientId),
      if (request.redirectUri != null) 'redirect_uri': request.redirectUri!,
      if (request.codeVerifier != null && deviceToken == null)
        'code_verifier': request.codeVerifier!,
    });
    final idToken = tokens['id_token'];
    if (idToken is! String) {
      throw const AuthFailure(
        'invalid_token',
        'token response without id_token',
      );
    }
    final jwt = await jwtVerifier.verify(
      idToken,
      jwks: jwks,
      issuerValidator: issuerValidator,
      audiences: {request.clientId},
      // Web: the nonce binds the token to this sign-in. Native: the device
      // token was already nonce-checked; the subject comparison below binds
      // both tokens together.
      expectedNonce: deviceJwt == null ? nonce : null,
    );
    if (deviceJwt != null &&
        deviceJwt.stringClaim('sub') != jwt.stringClaim('sub')) {
      throw const AuthFailure(
        'subject_mismatch',
        'device and server tokens differ',
      );
    }
    return identityFromJwt(jwt, request.clientId, hints: request.userHints);
  }
}
