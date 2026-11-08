import 'package:flutter/material.dart';

import '../auth/auth_controller.dart';
import '../profile/profile_controller.dart';
import 'personal_data_screen.dart';
import 'profile_screen.dart';

/// After sign-in: loads the profile, runs the completion / opt-in
/// onboarding if needed and then shows the profile.
class ProfileGate extends StatefulWidget {
  const ProfileGate({
    super.key,
    required this.session,
    required this.auth,
    required this.profiles,
  });

  final SignedIn session;
  final AuthController auth;
  final ProfileController profiles;

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  @override
  void initState() {
    super.initState();
    widget.profiles.load(
      accountKey: widget.session.accountKey,
      providerId: widget.session.providerId,
      user: widget.session.user,
    );
  }

  String get _providerName {
    final id = widget.session.providerId;
    return widget.auth.providers
            .where((p) => p.id == id)
            .map((p) => p.displayName)
            .firstOrNull ??
        id;
  }

  Future<void> _signOut() async {
    await widget.auth.signOut();
    widget.profiles.reset();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.profiles,
      builder: (context, _) {
        final profile = widget.profiles.profile;
        if (profile == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (!profile.isComplete || !profile.optionalPromptsShown) {
          return PersonalDataScreen(
            controller: widget.profiles,
            providerName: _providerName,
            onboarding: true,
          );
        }
        return ProfileScreen(
          controller: widget.profiles,
          providerName: _providerName,
          onSignOut: _signOut,
        );
      },
    );
  }
}
