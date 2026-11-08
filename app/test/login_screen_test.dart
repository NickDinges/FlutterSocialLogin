import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:social_login/social_login.dart';
import 'package:social_login_demo/auth/auth_controller.dart';
import 'package:social_login_demo/main.dart';

class _CancellingBridge implements NativeBridge {
  @override
  Future<Uri> authenticate({
    required Uri authorizationUri,
    required Uri callbackUri,
    required bool preferEphemeralSession,
  }) async => throw const SocialLoginException(
    SocialLoginErrorCode.cancelled,
    'cancelled',
  );

  @override
  Future<bool> isAppleSignInAvailable() async => false;

  @override
  Future<AppleNativeCredential> signInWithApple({
    required List<String> scopes,
    required String nonce,
    required String state,
  }) => throw UnimplementedError();
}

void main() {
  testWidgets('shows provider buttons and handles cancellation silently', (
    tester,
  ) async {
    final controller = AuthController(
      socialLogin: SocialLogin(
        providers: [
          GoogleProvider(
            clientId: 'test.apps.googleusercontent.com',
            redirectUri: Uri.parse('com.example.socialdemo:/oauth2redirect'),
          ),
        ],
        exchanger: DirectTokenExchanger(),
        nativeBridge: _CancellingBridge(),
        platform: TargetPlatform.android,
        isWeb: false,
      ),
      store: InMemorySessionStore(),
    );

    await tester.pumpWidget(SocialLoginDemoApp(controller: controller));
    expect(find.text('Weiter mit Google'), findsOneWidget);

    await tester.tap(find.text('Weiter mit Google'));
    await tester.pumpAndSettle();

    expect(controller.state, isA<SignedOut>());
    expect((controller.state as SignedOut).error, isNull);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
