import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:social_login/social_login.dart';

/// Builds the provider list from compile-time configuration
/// (`--dart-define-from-file=config/social_login.json`).
///
/// Only public identifiers live in the app. Client secrets, the Apple
/// private key and the Facebook app secret belong exclusively on the
/// backend.
class AuthConfig {
  const AuthConfig._();

  static const String backendUrl = String.fromEnvironment('BACKEND_URL');

  static bool get hasBackend => backendUrl.isNotEmpty;

  /// PEM of a local development CA (mkcert), see docs/tls-setup.md.
  /// Needed on Android: Dart does not trust user-installed CAs there.
  static const String _devRootCa = String.fromEnvironment('DEV_ROOT_CA_PEM');

  static TokenExchanger createExchanger() => hasBackend
      ? BackendTokenExchanger(
          endpoint: Uri.parse(backendUrl),
          httpClient: _devHttpClient(),
        )
      : DirectTokenExchanger();

  /// HTTP client that additionally trusts the development CA. Never active
  /// in release builds, so a release can never trust a private CA.
  static http.Client? _devHttpClient() {
    if (kReleaseMode || _devRootCa.isEmpty) return null;
    final context = SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificatesBytes(utf8.encode(_devRootCa));
    debugPrint('social_login: trusting DEV_ROOT_CA_PEM (debug build only)');
    return IOClient(HttpClient(context: context));
  }

  static List<SocialProvider> createProviders() {
    final providers = <SocialProvider>[
      if (_has('APPLE_BUNDLE_ID'))
        AppleProvider(
          bundleId: _env('APPLE_BUNDLE_ID'),
          serviceId: _optional('APPLE_SERVICE_ID'),
          webRedirectUri: _optionalUri('APPLE_WEB_REDIRECT_URI'),
          webCallbackUri: _optionalUri('APPLE_WEB_CALLBACK_URI'),
        ),
      if (_has('GOOGLE_CLIENT_ID'))
        GoogleProvider(
          clientId: _env('GOOGLE_CLIENT_ID'),
          redirectUri: _uri('GOOGLE_REDIRECT_URI'),
        ),
      if (_has('MICROSOFT_CLIENT_ID'))
        MicrosoftProvider(
          clientId: _env('MICROSOFT_CLIENT_ID'),
          tenant: _optional('MICROSOFT_TENANT') ?? 'common',
          redirectUri: _uri('MICROSOFT_REDIRECT_URI'),
        ),
      if (_has('FACEBOOK_APP_ID'))
        FacebookProvider(
          appId: _env('FACEBOOK_APP_ID'),
          redirectUri: _uri('FACEBOOK_REDIRECT_URI'),
          callbackUri: _optionalUri('FACEBOOK_CALLBACK_URI'),
        ),
      if (_has('AMAZON_CLIENT_ID'))
        AmazonProvider(
          clientId: _env('AMAZON_CLIENT_ID'),
          redirectUri: _uri('AMAZON_REDIRECT_URI'),
          callbackUri: _optionalUri('AMAZON_CALLBACK_URI'),
        ),
      if (_has('GITHUB_CLIENT_ID'))
        GitHubProvider(
          clientId: _env('GITHUB_CLIENT_ID'),
          redirectUri: _uri('GITHUB_REDIRECT_URI'),
        ),
      if (_has('LINKEDIN_CLIENT_ID'))
        LinkedInProvider(
          clientId: _env('LINKEDIN_CLIENT_ID'),
          redirectUri: _uri('LINKEDIN_REDIRECT_URI'),
          callbackUri: _optionalUri('LINKEDIN_CALLBACK_URI'),
        ),
      if (_has('X_CLIENT_ID'))
        XProvider(
          clientId: _env('X_CLIENT_ID'),
          redirectUri: _uri('X_REDIRECT_URI'),
        ),
    ];

    // Without a backend only providers that allow public clients (and the
    // natively validated Sign in with Apple) can complete a sign-in.
    if (!hasBackend) {
      providers.retainWhere(
        (p) => p.supportsPublicClientExchange || p is AppleProvider,
      );
    }
    return providers;
  }

  // String.fromEnvironment must be called with constant keys, hence the map.
  static const Map<String, String> _values = {
    'APPLE_BUNDLE_ID': String.fromEnvironment('APPLE_BUNDLE_ID'),
    'APPLE_SERVICE_ID': String.fromEnvironment('APPLE_SERVICE_ID'),
    'APPLE_WEB_REDIRECT_URI': String.fromEnvironment('APPLE_WEB_REDIRECT_URI'),
    'APPLE_WEB_CALLBACK_URI': String.fromEnvironment('APPLE_WEB_CALLBACK_URI'),
    'GOOGLE_CLIENT_ID': String.fromEnvironment('GOOGLE_CLIENT_ID'),
    'GOOGLE_REDIRECT_URI': String.fromEnvironment('GOOGLE_REDIRECT_URI'),
    'MICROSOFT_CLIENT_ID': String.fromEnvironment('MICROSOFT_CLIENT_ID'),
    'MICROSOFT_TENANT': String.fromEnvironment('MICROSOFT_TENANT'),
    'MICROSOFT_REDIRECT_URI': String.fromEnvironment('MICROSOFT_REDIRECT_URI'),
    'FACEBOOK_APP_ID': String.fromEnvironment('FACEBOOK_APP_ID'),
    'FACEBOOK_REDIRECT_URI': String.fromEnvironment('FACEBOOK_REDIRECT_URI'),
    'FACEBOOK_CALLBACK_URI': String.fromEnvironment('FACEBOOK_CALLBACK_URI'),
    'AMAZON_CLIENT_ID': String.fromEnvironment('AMAZON_CLIENT_ID'),
    'AMAZON_REDIRECT_URI': String.fromEnvironment('AMAZON_REDIRECT_URI'),
    'AMAZON_CALLBACK_URI': String.fromEnvironment('AMAZON_CALLBACK_URI'),
    'GITHUB_CLIENT_ID': String.fromEnvironment('GITHUB_CLIENT_ID'),
    'GITHUB_REDIRECT_URI': String.fromEnvironment('GITHUB_REDIRECT_URI'),
    'LINKEDIN_CLIENT_ID': String.fromEnvironment('LINKEDIN_CLIENT_ID'),
    'LINKEDIN_REDIRECT_URI': String.fromEnvironment('LINKEDIN_REDIRECT_URI'),
    'LINKEDIN_CALLBACK_URI': String.fromEnvironment('LINKEDIN_CALLBACK_URI'),
    'X_CLIENT_ID': String.fromEnvironment('X_CLIENT_ID'),
    'X_REDIRECT_URI': String.fromEnvironment('X_REDIRECT_URI'),
  };

  static bool _has(String key) => (_values[key] ?? '').isNotEmpty;
  static String _env(String key) => _values[key]!;
  static String? _optional(String key) => _has(key) ? _values[key] : null;
  static Uri _uri(String key) => Uri.parse(_env(key));
  static Uri? _optionalUri(String key) =>
      _has(key) ? Uri.parse(_values[key]!) : null;
}
