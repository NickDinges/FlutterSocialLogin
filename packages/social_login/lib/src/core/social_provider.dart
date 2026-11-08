import 'package:flutter/foundation.dart';

import '../platform/native_bridge.dart';
import 'models.dart';

/// Everything a provider needs from the environment. Injected so that the
/// flows are testable without a device.
@immutable
class AuthorizationContext {
  const AuthorizationContext({
    required this.nativeBridge,
    required this.platform,
    this.isWeb = kIsWeb,
  });

  final NativeBridge nativeBridge;
  final TargetPlatform platform;
  final bool isWeb;

  bool get isApplePlatform =>
      !isWeb &&
      (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS);
}

/// A social identity provider.
///
/// Implement this to integrate further providers or to wrap a native SDK.
abstract class SocialProvider {
  /// Stable identifier, e.g. `google`. Sent to your backend.
  String get id;

  /// Human readable name for buttons.
  String get displayName;

  /// Whether the provider's token endpoint can be called directly by a
  /// public client (PKCE, no client secret). If `false`, a backend is
  /// required to complete the sign-in.
  bool get supportsPublicClientExchange;

  /// Runs the interactive, front-channel part of the sign-in.
  Future<AuthorizationGrant> authorize(AuthorizationContext context);
}
