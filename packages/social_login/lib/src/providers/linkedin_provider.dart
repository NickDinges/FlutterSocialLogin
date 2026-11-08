import '../oauth/oauth_provider.dart';

/// "Sign In with LinkedIn using OpenID Connect".
///
/// LinkedIn requires the client secret for the code exchange and HTTPS
/// redirect URIs, so a backend is required.
class LinkedInProvider extends OAuthProvider {
  LinkedInProvider({
    required super.clientId,
    required super.redirectUri,
    super.callbackUri,
    super.scopes = const ['openid', 'profile', 'email'],
    super.preferEphemeralSession,
  }) : super(
         id: 'linkedin',
         displayName: 'LinkedIn',
         authorizationEndpoint: Uri.parse(
           'https://www.linkedin.com/oauth/v2/authorization',
         ),
         tokenEndpoint: Uri.parse(
           'https://www.linkedin.com/oauth/v2/accessToken',
         ),
         openIdConnect: true,
         issuer: 'https://www.linkedin.com/oauth',
         supportsPublicClientExchange: false,
       );
}
