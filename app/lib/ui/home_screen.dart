import 'package:flutter/material.dart';

import '../auth/auth_controller.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller, required this.user});

  final AuthController controller;
  final SignedIn user;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Willkommen'),
        actions: [
          IconButton(
            tooltip: 'Abmelden',
            icon: const Icon(Icons.logout),
            onPressed: controller.signOut,
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.verified_user, size: 64),
            const SizedBox(height: 16),
            Text(
              user.displayName ?? 'Angemeldet',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (user.email != null) Text(user.email!),
            const SizedBox(height: 8),
            Text('über ${user.providerId}'),
          ],
        ),
      ),
    );
  }
}
