import '../oauth/oauth_provider.dart';

/// X (formerly Twitter), OAuth 2.0 with PKCE.
///
/// Configure the app as "Native App" (public client) to allow the direct
/// exchange. X does not issue ID tokens; your backend resolves the user via
/// `GET https://api.x.com/2/users/me`.
class XProvider extends OAuthProvider {
  XProvider({
    required super.clientId,
    required super.redirectUri,
    super.callbackUri,
    super.scopes = const ['users.read', 'tweet.read'],
    super.preferEphemeralSession,
  }) : super(
         id: 'x',
         displayName: 'X',
         authorizationEndpoint: Uri.parse('https://x.com/i/oauth2/authorize'),
         tokenEndpoint: Uri.parse('https://api.x.com/2/oauth2/token'),
         supportsPublicClientExchange: true,
       );
}
