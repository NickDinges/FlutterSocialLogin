import 'package:flutter/material.dart';

import '../auth/auth_controller.dart';
import 'social_button.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key, required this.controller});

  final AuthController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final busyId = state is SigningIn ? state.providerId : null;
    final error = state is SignedOut ? state.error : null;
    final providers = controller.providers;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  'Anmelden',
                  style: Theme.of(context).textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                if (providers.isEmpty)
                  const Text(
                    'Keine Anbieter konfiguriert. Siehe README: '
                    '--dart-define-from-file=config/social_login.json',
                    textAlign: TextAlign.center,
                  ),
                for (final provider in providers) ...[
                  SocialButton(
                    providerId: provider.id,
                    label: provider.displayName,
                    busy: busyId == provider.id,
                    onPressed: busyId == null
                        ? () => controller.signIn(provider.id)
                        : null,
                  ),
                  const SizedBox(height: 12),
                ],
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
