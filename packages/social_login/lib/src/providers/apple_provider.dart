import 'dart:convert';

import '../core/models.dart';
import '../core/social_login_exception.dart';
import '../core/social_provider.dart';
import '../oauth/oauth_provider.dart';
import '../oauth/secure_random.dart';
import '../oidc/id_token.dart';

/// Sign in with Apple.
///
/// * iOS / macOS: native `AuthenticationServices` sheet (no browser).
/// * Other platforms: web flow. Apple posts the response (`form_post`) to
///   [webRedirectUri] on YOUR backend, which must answer with a redirect to
///   [webCallbackUri] carrying `code`, `state` and (first login only)
///   `user` as query parameters. See README.
///
/// The code exchange always needs the client secret JWT, which must be
/// signed on the backend with your Apple private key.
class AppleProvider implements SocialProvider {
  AppleProvider({
    required this.bundleId,
    this.serviceId,
    this.webRedirectUri,
    this.webCallbackUri,
    this.requestName = true,
    this.requestEmail = true,
    this.useNativeOnApplePlatforms = true,
  }) {
    if (bundleId.trim().isEmpty) {
      throw const SocialLoginException(
        SocialLoginErrorCode.configuration,
        'apple: bundleId must not be empty',
      );
    }
    final hasWeb = serviceId != null || webRedirectUri != null;
    if (hasWeb && (serviceId == null || webRedirectUri == null)) {
      throw const SocialLoginException(
        SocialLoginErrorCode.configuration,
        'apple: web flow needs serviceId and webRedirectUri',
      );
    }
    if (hasWeb) {
      _web = _AppleWebProvider(
        clientId: serviceId!,
        redirectUri: webRedirectUri!,
        callbackUri: webCallbackUri,
        scopes: _scopes,
      );
    }
  }

  static const String issuer = 'https://appleid.apple.com';

  /// App bundle id; the `aud` of natively issued ID tokens.
  final String bundleId;

  /// Services ID used as `client_id` for the web flow.
  final String? serviceId;
  final Uri? webRedirectUri;
  final Uri? webCallbackUri;
  final bool requestName;
  final bool requestEmail;
  final bool useNativeOnApplePlatforms;

  OAuthProvider? _web;

  List<String> get _scopes => [
    if (requestName) 'name',
    if (requestEmail) 'email',
  ];

  @override
  String get id => 'apple';

  @override
  String get displayName => 'Apple';

  @override
  bool get supportsPublicClientExchange => false;

  @override
  Future<AuthorizationGrant> authorize(AuthorizationContext context) async {
    if (useNativeOnApplePlatforms &&
        context.isApplePlatform &&
        await context.nativeBridge.isAppleSignInAvailable()) {
      return _authorizeNative(context);
    }
    final web = _web;
    if (web == null) {
      throw const SocialLoginException(
        SocialLoginErrorCode.unsupportedPlatform,
        'Sign in with Apple needs the web flow configuration on this '
        'platform',
        providerId: 'apple',
      );
    }
    return web.authorize(context);
  }

  Future<AuthorizationGrant> _authorizeNative(
    AuthorizationContext context,
  ) async {
    final nonce = secureRandomString();
    final state = secureRandomString();
    final credential = await context.nativeBridge.signInWithApple(
      scopes: _scopes,
      nonce: nonce,
      state: state,
    );
    final returnedState = credential.state;
    if (returnedState == null || !constantTimeEquals(returnedState, state)) {
      throw _violation('State mismatch');
    }

    final idToken = IdToken.parse(credential.identityToken);
    IdTokenValidator(
      clientIds: {bundleId},
      issuerValidator: IdTokenValidator.exactIssuer({issuer}),
    ).validate(idToken, expectedNonce: nonce);
    if (idToken.subject != credential.userIdentifier) {
      throw _violation('User identifier does not match the ID token');
    }

    return AuthorizationGrant(
      providerId: id,
      authorizationCode: credential.authorizationCode,
      clientId: bundleId,
      nonce: nonce,
      idToken: idToken,
      userHints: {
        if (credential.givenName != null) 'givenName': credential.givenName!,
        if (credential.familyName != null) 'familyName': credential.familyName!,
        if (credential.email != null) 'email': credential.email!,
      },
    );
  }

  static SocialLoginException _violation(String message) =>
      SocialLoginException(
        SocialLoginErrorCode.securityViolation,
        message,
        providerId: 'apple',
      );
}

class _AppleWebProvider extends OAuthProvider {
  _AppleWebProvider({
    required super.clientId,
    required super.redirectUri,
    required super.callbackUri,
    required super.scopes,
  }) : super(
         id: 'apple',
         displayName: 'Apple',
         authorizationEndpoint: Uri.parse(
           'https://appleid.apple.com/auth/authorize',
         ),
         tokenEndpoint: Uri.parse('https://appleid.apple.com/auth/token'),
         openIdConnect: true,
         issuer: AppleProvider.issuer,
         // Apple requires form_post as soon as name or email is requested.
         responseMode: scopes.isEmpty ? null : 'form_post',
         supportsPublicClientExchange: false,
       );

  /// The `user` JSON Apple posts on the first authorization only.
  @override
  Map<String, String> extractUserHints(String? Function(String) parameter) {
    final raw = parameter('user');
    if (raw == null) return const {};
    try {
      final decoded = json.decode(raw);
      if (decoded is! Map<String, Object?>) return const {};
      final name = decoded['name'];
      String? read(Object? map, String key) {
        if (map is! Map<String, Object?>) return null;
        final value = map[key];
        return value is String && value.length <= 256 ? value : null;
      }

      return {
        'givenName': ?read(name, 'firstName'),
        'familyName': ?read(name, 'lastName'),
        'email': ?read(decoded, 'email'),
      };
    } on FormatException {
      return const {};
    }
  }
}
