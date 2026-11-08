import '../oauth/oauth_provider.dart';

/// Login with Amazon regions (they use different endpoints).
enum AmazonRegion {
  northAmerica(
    'https://www.amazon.com/ap/oa',
    'https://api.amazon.com/auth/o2/token',
  ),
  europe(
    'https://eu.account.amazon.com/ap/oa',
    'https://api.amazon.co.uk/auth/o2/token',
  ),
  farEast(
    'https://apac.account.amazon.com/ap/oa',
    'https://api.amazon.co.jp/auth/o2/token',
  );

  const AmazonRegion(this.authorizationEndpoint, this.tokenEndpoint);
  final String authorizationEndpoint;
  final String tokenEndpoint;
}

/// Login with Amazon (OAuth 2.0, not OIDC).
///
/// Amazon requires HTTPS "Allowed Return URLs"; use a Universal/App Link or
/// a backend bridge. Profile data is fetched by your backend from
/// `https://api.amazon.com/user/profile` after it redeemed the code and
/// verified the token's `aud` via `/auth/o2/tokeninfo`.
class AmazonProvider extends OAuthProvider {
  AmazonProvider({
    required super.clientId,
    required super.redirectUri,
    super.callbackUri,
    AmazonRegion region = AmazonRegion.northAmerica,
    super.scopes = const ['profile'],
    super.preferEphemeralSession,
  }) : super(
         id: 'amazon',
         displayName: 'Amazon',
         authorizationEndpoint: Uri.parse(region.authorizationEndpoint),
         tokenEndpoint: Uri.parse(region.tokenEndpoint),
         supportsPublicClientExchange: false,
       );
}
