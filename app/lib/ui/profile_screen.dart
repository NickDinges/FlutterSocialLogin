import 'package:flutter/material.dart';

import '../profile/consent.dart';
import '../profile/profile_controller.dart';
import '../profile/user_profile.dart';
import '../profile/validators.dart';
import 'consent_dialogs.dart';
import 'personal_data_screen.dart';
import 'profile_flows.dart';

/// Shows all data after a successful sign-in and lets the user change or
/// withdraw every optional consent.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    required this.controller,
    required this.providerName,
    required this.onSignOut,
  });

  final ProfileController controller;
  final String providerName;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final profile = controller.profile!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mein Profil'),
        actions: [
          IconButton(
            tooltip: 'Abmelden',
            icon: const Icon(Icons.logout),
            onPressed: onSignOut,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Angemeldet über $providerName',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            _Section(
              title: 'Persönliche Daten',
              trailing: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => PersonalDataScreen(
                      controller: controller,
                      providerName: providerName,
                    ),
                  ),
                ),
                child: const Text('Bearbeiten'),
              ),
              children: [
                _Field(label: 'Vorname', value: profile.givenName),
                _Field(label: 'Nachname', value: profile.familyName),
                _Field(
                  label: 'E-Mail',
                  value: profile.email,
                  verified: profile.emailVerified,
                  verifiedBy: providerName,
                ),
                _Field(
                  label: 'Telefon',
                  value: profile.phone,
                  verified: profile.phoneVerified,
                  verifiedBy: providerName,
                ),
              ],
            ),
            _AddressSection(controller: controller, profile: profile),
            _NotificationSection(controller: controller, profile: profile),
            const SizedBox(height: 8),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Meine Daten auf diesem Gerät löschen'),
              onPressed: () => _confirmDelete(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Daten löschen?'),
        content: const Text(
          'Profil, Adresse und alle Einwilligungen werden von diesem Gerät '
          'gelöscht und du wirst abgemeldet.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await controller.deleteAllData();
    await onSignOut();
  }
}

class _AddressSection extends StatelessWidget {
  const _AddressSection({required this.controller, required this.profile});

  final ProfileController controller;
  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final address = profile.address;
    return _Section(
      title: 'Lieferadresse (optional)',
      children: [
        if (address == null) ...[
          const Text('Keine Adresse gespeichert.'),
          const SizedBox(height: 4),
          _Muted(ConsentPurpose.storeShippingAddress.explanation),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Adresse hinzufügen'),
              onPressed: () => addAddressFlow(context, controller),
            ),
          ),
        ] else ...[
          for (final line in address.lines)
            Text(
              line == address.countryCode
                  ? shippingCountries[line] ?? line
                  : line,
            ),
          _ConsentDate(profile.consents[ConsentPurpose.storeShippingAddress]),
          Row(
            children: [
              TextButton(
                onPressed: () => openAddressForm(context, controller),
                child: const Text('Bearbeiten'),
              ),
              TextButton(
                onPressed: () => controller.setConsent(
                  ConsentPurpose.storeShippingAddress,
                  granted: false,
                ),
                child: const Text('Entfernen & Einwilligung widerrufen'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _NotificationSection extends StatelessWidget {
  const _NotificationSection({required this.controller, required this.profile});

  final ProfileController controller;
  final UserProfile profile;

  Future<void> _toggle(
    BuildContext context,
    ConsentPurpose purpose,
    String target,
    bool enable,
  ) async {
    if (enable) {
      final confirmed = await confirmConsent(context, purpose, target: target);
      if (!confirmed) return;
    }
    // Withdrawing is a single tap (GDPR Art. 7(3)).
    await controller.setConsent(purpose, granted: enable);
  }

  @override
  Widget build(BuildContext context) {
    Widget toggle(ConsentPurpose purpose, String target) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(purpose.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('An: $target'),
          _ConsentDate(profile.consents[purpose]),
        ],
      ),
      value: profile.hasConsent(purpose),
      onChanged: (value) => _toggle(context, purpose, target, value),
    );

    return _Section(
      title: 'Versand- & Statusupdates (optional)',
      children: [
        const _Muted(
          'Benachrichtigungen zum Status deiner Bestellungen. Keine Werbung.',
        ),
        toggle(ConsentPurpose.shippingUpdatesEmail, profile.email),
        toggle(ConsentPurpose.shippingUpdatesSms, profile.phone),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.trailing});

  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.value,
    this.verified,
    this.verifiedBy,
  });

  final String label;
  final String value;
  final bool? verified;
  final String? verifiedBy;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 90, child: _Muted(label)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(value.isEmpty ? '–' : value),
              if (verified != null)
                _Muted(
                  verified!
                      ? '✓ bestätigt durch $verifiedBy'
                      : 'nicht bestätigt',
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ConsentDate extends StatelessWidget {
  const _ConsentDate(this.record);
  final ConsentRecord? record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    if (r == null || !r.granted) return const SizedBox.shrink();
    final d = r.decidedAt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return _Muted('Eingewilligt am ${two(d.day)}.${two(d.month)}.${d.year}');
  }
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
