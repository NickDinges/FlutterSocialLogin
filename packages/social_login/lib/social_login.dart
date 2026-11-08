/// Secure, dependency-light social sign-in for Flutter.
///
/// Authorization Code flow + PKCE in the system browser (RFC 8252,
/// RFC 9700), native Sign in with Apple, strict state / nonce / ID token
/// claim validation and a backend-first token exchange.
library;

export 'src/core/models.dart';
export 'src/core/social_login.dart';
export 'src/core/social_login_exception.dart'
    show SocialLoginErrorCode, SocialLoginException;
export 'src/core/social_provider.dart';
export 'src/exchange/token_exchanger.dart';
export 'src/oauth/oauth_provider.dart'
    show AuthorizationRequestState, OAuthProvider;
export 'src/oauth/pkce.dart';
export 'src/oidc/id_token.dart';
export 'src/platform/native_bridge.dart';
export 'src/providers/amazon_provider.dart';
export 'src/providers/apple_provider.dart';
export 'src/providers/facebook_provider.dart';
export 'src/providers/generic_oidc_provider.dart';
export 'src/providers/github_provider.dart';
export 'src/providers/google_provider.dart';
export 'src/providers/linkedin_provider.dart';
export 'src/providers/microsoft_provider.dart';
export 'src/providers/x_provider.dart';
export 'src/storage/session_store.dart';
