import '../oauth/oauth_provider.dart';

/// Any OpenID Connect provider (Keycloak, Auth0, Okta, Zitadel, Authentik,
/// Yahoo, LINE, Kakao, ...).
///
/// Endpoints are configured explicitly instead of being loaded from the
/// discovery document at runtime, so a compromised or spoofed discovery
/// response cannot redirect the flow. Copy them from
/// `<issuer>/.well-known/openid-configuration`.
class GenericOidcProvider extends OAuthProvider {
  GenericOidcProvider({
    required super.id,
    required super.displayName,
    required super.clientId,
    required String super.issuer,
    required super.authorizationEndpoint,
    required Uri super.tokenEndpoint,
    required super.redirectUri,
    super.callbackUri,
    super.scopes = const ['openid', 'email', 'profile'],
    super.additionalParameters,
    super.claimsValidator,
    super.supportsPublicClientExchange = true,
    super.preferEphemeralSession,
  }) : super(openIdConnect: true);
}
