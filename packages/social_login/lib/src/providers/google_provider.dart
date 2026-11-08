import '../oauth/oauth_provider.dart';

/// Google Sign-In via OpenID Connect.
///
/// Console: create an OAuth client of type *iOS* (also used for macOS) and
/// use its reversed client id as scheme, e.g.
/// `com.googleusercontent.apps.1234-abcd:/oauth2redirect`.
/// For Android see README ("Google on Android").
class GoogleProvider extends OAuthProvider {
  GoogleProvider({
    required super.clientId,
    required super.redirectUri,
    super.callbackUri,
    super.scopes = const ['openid', 'email', 'profile'],
    String? hostedDomain,
    String? loginHint,
    bool forceAccountSelection = false,
    super.preferEphemeralSession,
  }) : super(
         id: 'google',
         displayName: 'Google',
         authorizationEndpoint: Uri.parse(
           'https://accounts.google.com/o/oauth2/v2/auth',
         ),
         tokenEndpoint: Uri.parse('https://oauth2.googleapis.com/token'),
         openIdConnect: true,
         issuer: 'https://accounts.google.com',
         issuerValidator: (iss, _) =>
             iss == 'https://accounts.google.com' ||
             iss == 'accounts.google.com',
         // `hd` in the request is only a UI hint; the claim must be checked.
         claimsValidator: hostedDomain == null
             ? null
             : (token) => token.claims['hd'] == hostedDomain,
         supportsPublicClientExchange: true,
         additionalParameters: {
           'hd': ?hostedDomain,
           'login_hint': ?loginHint,
           if (forceAccountSelection) 'prompt': 'select_account',
         },
       );
}
