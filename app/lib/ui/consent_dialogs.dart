import 'package:flutter/material.dart';

import '../profile/consent.dart';

/// Opt-in dialogs. Rules applied (GDPR Art. 7, EDPB Guidelines 05/2020):
/// * one purpose per decision, explained in plain language,
/// * nothing pre-selected, declining is as easy as agreeing,
/// * the user is told that the decision can be changed at any time.

const _revocationHint =
    'Freiwillig. Du kannst deine Entscheidung jederzeit in deinem Profil '
    'ändern oder widerrufen.';

/// Asks whether the user wants to store a shipping address.
Future<bool> showAddressOptInDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.local_shipping_outlined),
      title: const Text('Lieferadresse speichern?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ConsentPurpose.storeShippingAddress.explanation),
            SizedBox(height: 12),
            _Hint(_revocationHint),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Nicht jetzt'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Adresse hinzufügen'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Asks for shipping / status notifications. Returns the granted purposes;
/// an empty set if the user declined or dismissed the dialog.
Future<Set<ConsentPurpose>> showNotificationOptInDialog(
  BuildContext context, {
  required String email,
  required String phone,
}) async {
  final selected = <ConsentPurpose>{};
  final result = await showDialog<Set<ConsentPurpose>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        Widget option(ConsentPurpose purpose, String target) =>
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: selected.contains(purpose),
              onChanged: (value) => setState(() {
                value == true
                    ? selected.add(purpose)
                    : selected.remove(purpose);
              }),
              title: Text(purpose.title),
              subtitle: Text('${purpose.explanation}\nAn: $target'),
              isThreeLine: true,
            );

        return AlertDialog(
          icon: const Icon(Icons.notifications_outlined),
          title: const Text('Über deine Bestellungen informiert werden?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Wir können dich über den Versand und Status deiner '
                  'Bestellungen auf dem Laufenden halten. Wähle aus, wie:',
                ),
                const SizedBox(height: 8),
                option(ConsentPurpose.shippingUpdatesEmail, email),
                option(ConsentPurpose.shippingUpdatesSms, phone),
                const SizedBox(height: 8),
                const _Hint(_revocationHint),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(context, <ConsentPurpose>{}),
              child: const Text('Nicht jetzt'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, Set.of(selected)),
              child: const Text('Auswahl bestätigen'),
            ),
          ],
        );
      },
    ),
  );
  return result ?? const {};
}

/// Explains a single purpose before it is switched on from the profile.
Future<bool> confirmConsent(
  BuildContext context,
  ConsentPurpose purpose, {
  String? target,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(purpose.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(purpose.explanation),
          if (target != null) ...[
            const SizedBox(height: 8),
            Text('An: $target'),
          ],
          const SizedBox(height: 12),
          const _Hint(_revocationHint),
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Zustimmen'),
        ),
      ],
    ),
  );
  return result ?? false;
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
