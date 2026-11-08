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
  const SignedIn({required this.providerId, this.displayName, this.email});
  final String providerId;
  final String? displayName;
  final String? email;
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
      _set(
        SignedIn(
          providerId: data['provider'] as String? ?? '?',
          displayName: data['name'] as String?,
          email: data['email'] as String?,
        ),
      );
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

      // Persist only what the backend issued (your own session token).
      // Provider access tokens from a direct exchange are kept in memory.
      if (session != null) {
        await _store.write(
          _sessionKey,
          json.encode({
            ...session,
            'provider': result.providerId,
            if (user?.name != null) 'name': user!.name,
            if (user?.email != null) 'email': user!.email,
          }),
        );
      }
      _set(
        SignedIn(
          providerId: result.providerId,
          displayName: user?.name ?? session?['name'] as String?,
          email: user?.email ?? session?['email'] as String?,
        ),
      );
    } on SocialLoginException catch (e) {
      // Log e (it never contains secrets), show a generic message.
      if (!e.isCancellation) debugPrint('Sign-in failed: $e');
      _set(SignedOut(error: e.isCancellation ? null : _messageFor(e)));
    }
  }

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
