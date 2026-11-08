import '../core/social_login_exception.dart';
import '../oauth/oauth_provider.dart';
import '../oidc/id_token.dart';

/// Microsoft identity platform (Entra ID / personal Microsoft accounts).
///
/// [tenant] is `common` (work + personal), `organizations`, `consumers` or
/// a tenant id / domain. Register the app as "Mobile and desktop
/// application" with the redirect URI `msauth.<bundle id>://auth` or a
/// custom reverse-domain scheme.
class MicrosoftProvider extends OAuthProvider {
  MicrosoftProvider({
    required super.clientId,
    required super.redirectUri,
    super.callbackUri,
    String tenant = 'common',
    super.scopes = const ['openid', 'profile', 'email'],
    String? loginHint,
    String? domainHint,
    String? prompt,
    super.preferEphemeralSession,
  }) : super(
         id: 'microsoft',
         displayName: 'Microsoft',
         authorizationEndpoint: Uri.parse(
           'https://login.microsoftonline.com/'
           '${_checkTenant(tenant)}/oauth2/v2.0/authorize',
         ),
         tokenEndpoint: Uri.parse(
           'https://login.microsoftonline.com/$tenant/oauth2/v2.0/token',
         ),
         openIdConnect: true,
         issuerValidator: microsoftIssuerValidator(tenant),
         supportsPublicClientExchange: true,
         additionalParameters: {
           'login_hint': ?loginHint,
           'domain_hint': ?domainHint,
           'prompt': ?prompt,
         },
       );

  /// Tenant id of personal Microsoft accounts.
  static const String consumersTenantId =
      '9188040d-6c67-4c5b-b112-36a304b66dad';

  static final RegExp _guid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  static String _checkTenant(String tenant) {
    if (!RegExp(r'^[A-Za-z0-9.\-]{1,128}$').hasMatch(tenant)) {
      throw const SocialLoginException(
        SocialLoginErrorCode.configuration,
        'microsoft: invalid tenant',
      );
    }
    return tenant;
  }

  /// Multi-tenant aware issuer validation: the issuer must be
  /// `https://login.microsoftonline.com/{tid}/v2.0` where `tid` is the
  /// token's tenant claim and is allowed by the configured [tenant].
  static IssuerValidator microsoftIssuerValidator(String tenant) {
    final normalized = tenant.toLowerCase();
    return (String issuer, IdToken token) {
      final tid = token.claims['tid'];
      if (tid is! String || !_guid.hasMatch(tid)) return false;
      if (issuer != 'https://login.microsoftonline.com/$tid/v2.0') {
        return false;
      }
      return switch (normalized) {
        'common' => true,
        'consumers' => tid == consumersTenantId,
        'organizations' => tid != consumersTenantId,
        // A tenant GUID must match exactly. A domain name cannot be mapped
        // to its GUID offline; configure the GUID for strict validation.
        _ when _guid.hasMatch(normalized) => tid == normalized,
        _ => true,
      };
    };
  }
}
