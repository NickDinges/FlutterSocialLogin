import 'package:flutter/foundation.dart';

import '../exchange/token_exchanger.dart';
import '../platform/native_bridge.dart';
import 'models.dart';
import 'social_login_exception.dart';
import 'social_provider.dart';

/// Entry point of the package.
///
/// ```dart
/// final socialLogin = SocialLogin(
///   providers: [GoogleProvider(...), AppleProvider(...)],
///   exchanger: BackendTokenExchanger(endpoint: Uri.parse('https://...')),
/// );
/// final result = await socialLogin.signIn('google');
/// ```
class SocialLogin {
  SocialLogin({
    required List<SocialProvider> providers,
    required this.exchanger,
    NativeBridge? nativeBridge,
    TargetPlatform? platform,
    bool? isWeb,
  }) : _providers = _index(providers),
       _context = AuthorizationContext(
         nativeBridge: nativeBridge ?? const MethodChannelNativeBridge(),
         platform: platform ?? defaultTargetPlatform,
         isWeb: isWeb ?? kIsWeb,
       );

  final Map<String, SocialProvider> _providers;
  final AuthorizationContext _context;
  final TokenExchanger exchanger;
  bool _inProgress = false;

  /// Registered providers in registration order.
  List<SocialProvider> get providers => List.unmodifiable(_providers.values);

  SocialProvider provider(String id) {
    final provider = _providers[id];
    if (provider == null) {
      throw SocialLoginException(
        SocialLoginErrorCode.configuration,
        'Provider "$id" is not registered',
        providerId: id,
      );
    }
    return provider;
  }

  bool get isSignInInProgress => _inProgress;

  /// Runs the complete sign-in for [providerId].
  ///
  /// Throws [SocialLoginException]; check
  /// [SocialLoginException.isCancellation] to silently ignore user aborts.
  Future<SocialAuthResult> signIn(String providerId) async {
    final selected = provider(providerId);
    if (_inProgress) {
      // One flow at a time keeps the state/PKCE bookkeeping unambiguous and
      // prevents a second redirect from being matched to the wrong request.
      throw SocialLoginException(
        SocialLoginErrorCode.concurrentFlow,
        'Another sign-in is already in progress',
        providerId: providerId,
      );
    }
    _inProgress = true;
    try {
      final grant = await selected.authorize(_context);
      if (grant.providerId != selected.id) {
        throw SocialLoginException(
          SocialLoginErrorCode.securityViolation,
          'Grant issued for a different provider',
          providerId: providerId,
        );
      }
      return await exchanger.exchange(grant, selected);
    } on SocialLoginException {
      rethrow;
    } on Exception {
      // Do not leak arbitrary exception messages (they might contain URLs).
      throw SocialLoginException(
        SocialLoginErrorCode.platform,
        'Unexpected error during sign-in',
        providerId: providerId,
      );
    } finally {
      _inProgress = false;
    }
  }

  static Map<String, SocialProvider> _index(List<SocialProvider> providers) {
    final map = <String, SocialProvider>{};
    for (final provider in providers) {
      if (map.containsKey(provider.id)) {
        throw SocialLoginException(
          SocialLoginErrorCode.configuration,
          'Provider "${provider.id}" registered twice',
          providerId: provider.id,
        );
      }
      map[provider.id] = provider;
    }
    if (map.isEmpty) {
      throw const SocialLoginException(
        SocialLoginErrorCode.configuration,
        'At least one provider is required',
      );
    }
    return Map.unmodifiable(map);
  }
}
