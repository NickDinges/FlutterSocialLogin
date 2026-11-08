import '../oauth/oauth_provider.dart';

/// Facebook Login (manual flow).
///
/// Facebook only accepts HTTPS redirect URIs, so either use a verified
/// Universal Link / App Link, or an HTTPS bridge on your backend that
/// forwards `code` and `state` to [callbackUri] (see README). The code
/// exchange needs the app secret and therefore happens on your backend,
/// which must also verify the access token with `/debug_token`.
class FacebookProvider extends OAuthProvider {
  FacebookProvider({
    required String appId,
    required super.redirectUri,
    super.callbackUri,
    String graphApiVersion = 'v24.0',
    super.scopes = const ['email', 'public_profile'],
    bool reRequestDeclinedPermissions = false,
    super.preferEphemeralSession,
  }) : super(
         id: 'facebook',
         displayName: 'Facebook',
         clientId: appId,
         authorizationEndpoint: Uri.parse(
           'https://www.facebook.com/${_version(graphApiVersion)}'
           '/dialog/oauth',
         ),
         tokenEndpoint: Uri.parse(
           'https://graph.facebook.com/$graphApiVersion/oauth/access_token',
         ),
         scopeDelimiter: ',',
         supportsPublicClientExchange: false,
         additionalParameters: {
           if (reRequestDeclinedPermissions) 'auth_type': 'rerequest',
         },
       );

  static String _version(String v) {
    if (!RegExp(r'^v\d{1,2}\.\d$').hasMatch(v)) {
      throw ArgumentError.value(v, 'graphApiVersion');
    }
    return v;
  }
}
