import '../oauth/oauth_provider.dart';

/// GitHub (OAuth App or GitHub App user authorization).
///
/// The token exchange requires the client secret, so a backend is
/// mandatory.
class GitHubProvider extends OAuthProvider {
  GitHubProvider({
    required super.clientId,
    required super.redirectUri,
    super.callbackUri,
    super.scopes = const ['read:user', 'user:email'],
    bool allowSignup = true,
    super.preferEphemeralSession,
  }) : super(
         id: 'github',
         displayName: 'GitHub',
         authorizationEndpoint: Uri.parse(
           'https://github.com/login/oauth/authorize',
         ),
         tokenEndpoint: Uri.parse(
           'https://github.com/login/oauth/access_token',
         ),
         supportsPublicClientExchange: false,
         additionalParameters: {if (!allowSignup) 'allow_signup': 'false'},
       );
}
