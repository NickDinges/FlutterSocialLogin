import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/social_login_exception.dart';

/// Credential returned by the native Sign in with Apple sheet.
@immutable
class AppleNativeCredential {
  const AppleNativeCredential({
    required this.identityToken,
    required this.authorizationCode,
    required this.userIdentifier,
    this.state,
    this.email,
    this.givenName,
    this.familyName,
  });

  final String identityToken;
  final String authorizationCode;
  final String userIdentifier;
  final String? state;
  final String? email;
  final String? givenName;
  final String? familyName;

  @override
  String toString() => 'AppleNativeCredential(<redacted>)';
}

/// Abstraction over the native code of this plugin.
abstract interface class NativeBridge {
  /// Opens [authorizationUri] in a secure system browser session
  /// (ASWebAuthenticationSession / Custom Tabs, never a WebView) and
  /// completes once the browser navigates to [callbackUri].
  Future<Uri> authenticate({
    required Uri authorizationUri,
    required Uri callbackUri,
    required bool preferEphemeralSession,
  });

  Future<bool> isAppleSignInAvailable();

  Future<AppleNativeCredential> signInWithApple({
    required List<String> scopes,
    required String nonce,
    required String state,
  });
}

/// Default [NativeBridge] backed by a [MethodChannel].
class MethodChannelNativeBridge implements NativeBridge {
  const MethodChannelNativeBridge([
    this._channel = const MethodChannel('social_login/auth'),
  ]);

  final MethodChannel _channel;

  @override
  Future<Uri> authenticate({
    required Uri authorizationUri,
    required Uri callbackUri,
    required bool preferEphemeralSession,
  }) async {
    final result = await _invoke<String>('authenticate', {
      'url': authorizationUri.toString(),
      'callbackScheme': callbackUri.scheme,
      'callbackHost': callbackUri.host,
      'callbackPath': callbackUri.path,
      'preferEphemeral': preferEphemeralSession,
    });
    final uri = result == null ? null : Uri.tryParse(result);
    if (uri == null) {
      throw const SocialLoginException(
        SocialLoginErrorCode.invalidResponse,
        'Browser returned no callback URL',
      );
    }
    return uri;
  }

  @override
  Future<bool> isAppleSignInAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAppleSignInAvailable') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<AppleNativeCredential> signInWithApple({
    required List<String> scopes,
    required String nonce,
    required String state,
  }) async {
    final result = await _invoke<Map<Object?, Object?>>('signInWithApple', {
      'scopes': scopes,
      'nonce': nonce,
      'state': state,
    });
    String? read(String key) {
      final value = result?[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final identityToken = read('identityToken');
    final authorizationCode = read('authorizationCode');
    final userIdentifier = read('userIdentifier');
    if (identityToken == null ||
        authorizationCode == null ||
        userIdentifier == null) {
      throw const SocialLoginException(
        SocialLoginErrorCode.invalidResponse,
        'Sign in with Apple returned an incomplete credential',
      );
    }
    return AppleNativeCredential(
      identityToken: identityToken,
      authorizationCode: authorizationCode,
      userIdentifier: userIdentifier,
      state: read('state'),
      email: read('email'),
      givenName: read('givenName'),
      familyName: read('familyName'),
    );
  }

  Future<T?> _invoke<T>(String method, Map<String, Object?> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw const SocialLoginException(
        SocialLoginErrorCode.unsupportedPlatform,
        'social_login has no native implementation on this platform',
      );
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'CANCELLED' => const SocialLoginException(
          SocialLoginErrorCode.cancelled,
          'The user cancelled the sign-in',
        ),
        'IN_PROGRESS' => const SocialLoginException(
          SocialLoginErrorCode.concurrentFlow,
          'Another sign-in is already in progress',
        ),
        'UNSUPPORTED' => const SocialLoginException(
          SocialLoginErrorCode.unsupportedPlatform,
          'This sign-in method is not supported on this device',
        ),
        'NO_BROWSER' => const SocialLoginException(
          SocialLoginErrorCode.unsupportedPlatform,
          'No browser available to perform the sign-in',
        ),
        'INVALID_ARGUMENT' => const SocialLoginException(
          SocialLoginErrorCode.configuration,
          'Invalid arguments passed to the native sign-in',
        ),
        // Native messages are not forwarded verbatim: they might contain
        // URLs with authorization data.
        _ => SocialLoginException(
          SocialLoginErrorCode.platform,
          'Native sign-in failed',
          providerErrorCode: sanitizeErrorCode(e.code),
        ),
      };
    }
  }
}
