import 'package:flutter/material.dart';
import 'package:social_login/social_login.dart';

import 'auth/auth_config.dart';
import 'auth/auth_controller.dart';
import 'profile/profile_controller.dart';
import 'profile/profile_repository.dart';
import 'ui/login_screen.dart';
import 'ui/profile_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final store = SecureSessionStore();
  final auth = AuthController(
    socialLogin: SocialLogin(
      providers: AuthConfig.createProviders(),
      exchanger: AuthConfig.createExchanger(),
    ),
    store: store,
  );
  await auth.restore();

  runApp(
    SocialLoginDemoApp(
      auth: auth,
      profiles: ProfileController(repository: LocalProfileRepository(store)),
    ),
  );
}

class SocialLoginDemoApp extends StatelessWidget {
  const SocialLoginDemoApp({
    super.key,
    required this.auth,
    required this.profiles,
  });

  final AuthController auth;
  final ProfileController profiles;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Social Login Demo',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: ListenableBuilder(
        listenable: auth,
        builder: (context, _) => switch (auth.state) {
          final SignedIn session => ProfileGate(
            key: ValueKey(session.accountKey),
            session: session,
            auth: auth,
            profiles: profiles,
          ),
          _ => LoginScreen(controller: auth),
        },
      ),
    );
  }
}
