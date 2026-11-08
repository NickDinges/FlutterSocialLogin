import 'package:http/http.dart' as http;

import '../auth/auth_failure.dart';
import '../config.dart';
import '../jwt/jwks.dart';
import '../jwt/jwt.dart';
import 'provider_verifier.dart';

/// Google, Microsoft, LinkedIn: code exchange + ID token verification.
class OidcVerifier extends ProviderVerifier {
  OidcVerifier(
    super.config,
    super.client, {
    required this.tokenEndpoint,
    required this.jwks,
    required this.issuerValidator,
    required this.jwtVerifier,
    this.secretRequired = false,
    this.emailTrusted = true,
  });

  final Uri tokenEndpoint;
  final JwksCache jwks;
  final bool Function(String issuer, Jwt jwt) issuerValidator;
  final JwtVerifier jwtVerifier;
  final bool secretRequired;

  /// Microsoft's `email` claim is not verified by Microsoft; it must not be
  /// reported as verified.
  final bool emailTrusted;

  @override
  List<String> configurationWarnings() => [
    ...super.configurationWarnings(),
    if (secretRequired && !config.hasSecret)
      '${config.id}: ${config.id.toUpperCase()}_CLIENT_SECRET missing - code exchange will fail',
  ];

  @override
  Future<VerifiedIdentity> verifyRequest(SignInRequest request) async {
    final nonce = request.nonce;
    if (nonce == null) {
      throw const AuthFailure('invalid_nonce', 'nonce missing', status: 400);
    }
    final tokens = await exchangeCode(tokenEndpoint, {
      'grant_type': 'authorization_code',
      'code': request.code,
      'redirect_uri': request.redirectUri!,
      'client_id': request.clientId,
      'code_verifier': request.codeVerifier!,
      if (config.hasSecret) 'client_secret': config.clientSecret!,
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
      expectedNonce: nonce,
    );
    return identityFromJwt(jwt, request.clientId);
  }

  VerifiedIdentity identityFromJwt(
    Jwt jwt,
    String clientId, {
    Map<String, String> hints = const {},
  }) {
    final verified = jwt.claims['email_verified'];
    return VerifiedIdentity(
      provider: id,
      subject: jwt.stringClaim('sub')!,
      clientId: clientId,
      email: jwt.stringClaim('email') ?? hints['email'],
      emailVerified: emailTrusted
          ? (verified == true || verified == 'true')
          : false,
      givenName: jwt.stringClaim('given_name') ?? hints['givenName'],
      familyName: jwt.stringClaim('family_name') ?? hints['familyName'],
      name: jwt.stringClaim('name'),
      picture: jwt.stringClaim('picture'),
      phoneNumber: jwt.stringClaim('phone_number'),
      phoneNumberVerified: jwt.claims['phone_number_verified'] == true,
    );
  }

  static OidcVerifier google(
    ProviderConfig config,
    http.Client client,
    JwtVerifier verifier,
  ) => OidcVerifier(
    config,
    client,
    tokenEndpoint: Uri.parse('https://oauth2.googleapis.com/token'),
    jwks: JwksCache(
      Uri.parse('https://www.googleapis.com/oauth2/v3/certs'),
      client,
    ),
    issuerValidator: (iss, _) =>
        iss == 'https://accounts.google.com' || iss == 'accounts.google.com',
    jwtVerifier: verifier,
  );

  static OidcVerifier linkedIn(
    ProviderConfig config,
    http.Client client,
    JwtVerifier verifier,
  ) => OidcVerifier(
    config,
    client,
    tokenEndpoint: Uri.parse('https://www.linkedin.com/oauth/v2/accessToken'),
    jwks: JwksCache(
      Uri.parse('https://www.linkedin.com/oauth/openid/jwks'),
      client,
    ),
    issuerValidator: (iss, _) => iss == 'https://www.linkedin.com/oauth',
    jwtVerifier: verifier,
    secretRequired: true,
  );

  static const _consumersTenant = '9188040d-6c67-4c5b-b112-36a304b66dad';
  static final _guid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  static OidcVerifier microsoft(
    ProviderConfig config,
    http.Client client,
    JwtVerifier verifier,
  ) {
    final tenant = config.options['TENANT'] ?? 'common';
    if (!RegExp(r'^[A-Za-z0-9.\-]{1,128}$').hasMatch(tenant)) {
      throw ArgumentError('invalid MICROSOFT_TENANT');
    }
    final t = tenant.toLowerCase();
    return OidcVerifier(
      config,
      client,
      tokenEndpoint: Uri.parse(
        'https://login.microsoftonline.com/$tenant/oauth2/v2.0/token',
      ),
      jwks: JwksCache(
        Uri.parse(
          'https://login.microsoftonline.com/$tenant/discovery/v2.0/keys',
        ),
        client,
      ),
      issuerValidator: (iss, jwt) {
        final tid = jwt.stringClaim('tid');
        if (tid == null || !_guid.hasMatch(tid)) return false;
        if (iss != 'https://login.microsoftonline.com/$tid/v2.0') return false;
        return switch (t) {
          'common' => true,
          'consumers' => tid == _consumersTenant,
          'organizations' => tid != _consumersTenant,
          _ when _guid.hasMatch(t) => tid == t,
          _ => true,
        };
      },
      jwtVerifier: verifier,
      emailTrusted: false,
    );
  }
}
