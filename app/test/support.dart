import 'package:flutter/foundation.dart';
import 'package:social_login/social_login.dart';
import 'package:social_login_demo/auth/auth_controller.dart';
import 'package:social_login_demo/profile/profile_controller.dart';
import 'package:social_login_demo/profile/profile_repository.dart';

/// Simulated provider + backend: completes a sign-in with a fixed profile.
class FakeProvider implements SocialProvider {
  FakeProvider(this.user);

  final SocialUser? user;

  @override
  String get id => 'google';
  @override
  String get displayName => 'Google';
  @override
  bool get supportsPublicClientExchange => true;

  @override
  Future<AuthorizationGrant> authorize(AuthorizationContext context) async =>
      const AuthorizationGrant(
        providerId: 'google',
        authorizationCode: 'code',
        clientId: 'client',
      );
}

class FakeExchanger implements TokenExchanger {
  FakeExchanger(this.user, {this.cancel = false});

  final SocialUser? user;
  final bool cancel;

  @override
  Future<SocialAuthResult> exchange(
    AuthorizationGrant grant,
    SocialProvider provider,
  ) async {
    if (cancel) {
      throw const SocialLoginException(
        SocialLoginErrorCode.cancelled,
        'cancelled',
      );
    }
    return SocialAuthResult(providerId: provider.id, user: user);
  }
}

class _UnusedBridge implements NativeBridge {
  @override
  Future<Uri> authenticate({
    required Uri authorizationUri,
    required Uri callbackUri,
    required bool preferEphemeralSession,
  }) => throw UnimplementedError();

  @override
  Future<bool> isAppleSignInAvailable() async => false;

  @override
  Future<AppleNativeCredential> signInWithApple({
    required List<String> scopes,
    required String nonce,
    required String state,
  }) => throw UnimplementedError();
}

({AuthController auth, ProfileController profiles, SessionStore store})
buildControllers({SocialUser? user, bool cancel = false, SessionStore? store}) {
  final sessionStore = store ?? InMemorySessionStore();
  return (
    auth: AuthController(
      socialLogin: SocialLogin(
        providers: [FakeProvider(user)],
        exchanger: FakeExchanger(user, cancel: cancel),
        nativeBridge: _UnusedBridge(),
        platform: TargetPlatform.android,
        isWeb: false,
      ),
      store: sessionStore,
    ),
    profiles: ProfileController(
      repository: LocalProfileRepository(sessionStore),
    ),
    store: sessionStore,
  );
}

const googleUser = SocialUser(
  providerId: 'google',
  id: 'sub-1',
  email: 'ada@example.com',
  emailVerified: true,
  givenName: 'Ada',
  familyName: 'Lovelace',
  address: SocialAddress(
    streetAddress: 'Hauptstraße 1',
    postalCode: '10115',
    locality: 'Berlin',
    country: 'DE',
  ),
);
