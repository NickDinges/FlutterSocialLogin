import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:social_login/social_login.dart';

/// UI-facing state of the authentication.
sealed class AuthState {
  const AuthState();
}

class SignedOut extends AuthState {
  const SignedOut({this.error});

  /// User-presentable error of the last attempt, if any.
  final String? error;
}

class SigningIn extends AuthState {
  const SigningIn(this.providerId);
  final String providerId;
}

class SignedIn extends AuthState {
  const SignedIn({
    required this.providerId,
    required this.accountKey,
    this.user,
  });
  final String providerId;

  /// Stable key of the account (`provider:subject`), used to store the
  /// profile. Never derived from the e-mail address.
  final String accountKey;

  /// Profile data delivered by the provider during this sign-in. `null`
  /// after a session restore.
  final SocialUser? user;
}

/// Glue between the UI and [SocialLogin]. Replace this class with your
/// app's existing session handling when integrating the package.
class AuthController extends ChangeNotifier {
  AuthController({
    required SocialLogin socialLogin,
    required SessionStore store,
  }) : _socialLogin = socialLogin,
       _store = store;

  static const _sessionKey = 'session';

  final SocialLogin _socialLogin;
  final SessionStore _store;

  AuthState _state = const SignedOut();
  AuthState get state => _state;

  List<SocialProvider> get providers => _socialLogin.providers;

  /// Restores a previously stored backend session.
  Future<void> restore() async {
    try {
      final raw = await _store.read(_sessionKey);
      if (raw == null) return;
      final data = json.decode(raw) as Map<String, Object?>;
      final provider = data['provider'];
      final accountKey = data['accountKey'];
      if (provider is! String || accountKey is! String) {
        throw const FormatException('incomplete session');
      }
      _set(SignedIn(providerId: provider, accountKey: accountKey));
    } on Object {
      // Corrupt or undecryptable (e.g. after a backup restore): start fresh.
      await _store.delete(_sessionKey);
    }
  }

  Future<void> signIn(String providerId) async {
    if (_state is SigningIn) return;
    _set(SigningIn(providerId));
    try {
      final result = await _socialLogin.signIn(providerId);
      final user = result.user;
      final session = result.session;

      final accountKey = accountKeyFor(result.providerId, user);

      // Persist only what the backend issued (your own session token) plus
      // the account key. Provider tokens from a direct exchange and the
      // profile data are not written here.
      if (session != null) {
        await _store.write(
          _sessionKey,
          json.encode({
            ...session,
            'provider': result.providerId,
            'accountKey': accountKey,
          }),
        );
      }
      _set(
        SignedIn(
          providerId: result.providerId,
          accountKey: accountKey,
          user: user,
        ),
      );
    } on SocialLoginException catch (e) {
      // Log e (it never contains secrets), show a generic message.
      if (!e.isCancellation) debugPrint('Sign-in failed: $e');
      _set(SignedOut(error: e.isCancellation ? null : _messageFor(e)));
    }
  }

  /// `provider:subject`. Providers without identity data in a direct
  /// exchange (e.g. X, GitHub) fall back to a per-provider key.
  static String accountKeyFor(String providerId, SocialUser? user) =>
      '$providerId:${user?.id ?? 'local'}';

  Future<void> signOut() async {
    await _store.delete(_sessionKey);
    // Also revoke the session on your backend here.
    _set(const SignedOut());
  }

  void _set(AuthState state) {
    _state = state;
    notifyListeners();
  }

  static String _messageFor(SocialLoginException e) => switch (e.code) {
    SocialLoginErrorCode.network =>
      'Keine Verbindung. Bitte später erneut versuchen.',
    SocialLoginErrorCode.securityViolation =>
      'Die Anmeldung wurde aus Sicherheitsgründen abgebrochen.',
    SocialLoginErrorCode.unsupportedPlatform =>
      'Diese Anmeldung wird auf diesem Gerät nicht unterstützt.',
    SocialLoginErrorCode.configuration =>
      'Die Anmeldung ist falsch konfiguriert.',
    _ => 'Die Anmeldung ist fehlgeschlagen.',
  };
}
