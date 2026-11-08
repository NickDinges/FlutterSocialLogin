import 'package:flutter/material.dart';
import 'package:social_login/social_login.dart';

import 'auth/auth_config.dart';
import 'auth/auth_controller.dart';
import 'ui/home_screen.dart';
import 'ui/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final controller = AuthController(
    socialLogin: SocialLogin(
      providers: AuthConfig.createProviders(),
      exchanger: AuthConfig.createExchanger(),
    ),
    store: SecureSessionStore(),
  );
  await controller.restore();

  runApp(SocialLoginDemoApp(controller: controller));
}

class SocialLoginDemoApp extends StatelessWidget {
  const SocialLoginDemoApp({super.key, required this.controller});

  final AuthController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Social Login Demo',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => switch (controller.state) {
          final SignedIn user => HomeScreen(controller: controller, user: user),
          _ => LoginScreen(controller: controller),
        },
      ),
    );
  }
}
