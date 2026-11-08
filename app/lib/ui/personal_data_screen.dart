import 'package:flutter/material.dart';

import '../profile/profile_controller.dart';
import '../profile/validators.dart';
import 'profile_flows.dart';

/// Required personal data. Pre-filled with what the provider delivered;
/// the user confirms or completes it.
class PersonalDataScreen extends StatefulWidget {
  const PersonalDataScreen({
    super.key,
    required this.controller,
    required this.providerName,
    this.onboarding = false,
  });

  final ProfileController controller;
  final String providerName;

  /// In onboarding mode the optional opt-in dialogs follow after saving.
  final bool onboarding;

  @override
  State<PersonalDataScreen> createState() => _PersonalDataScreenState();
}

class _PersonalDataScreenState extends State<PersonalDataScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _given;
  late final TextEditingController _family;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final Set<String> _prefilled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.controller.profile!;
    _given = TextEditingController(text: p.givenName);
    _family = TextEditingController(text: p.familyName);
    _email = TextEditingController(text: p.email);
    _phone = TextEditingController(text: p.phone);
    _prefilled = widget.onboarding
        ? {
            if (p.givenName.isNotEmpty) 'given',
            if (p.familyName.isNotEmpty) 'family',
            if (p.email.isNotEmpty) 'email',
            if (p.phone.isNotEmpty) 'phone',
          }
        : const {};
  }

  @override
  void dispose() {
    for (final c in [_given, _family, _email, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.controller.updatePersonalData(
        givenName: _given.text,
        familyName: _family.text,
        email: _email.text,
        phone: Validators.normalizePhone(_phone.text)!,
      );
      if (!mounted) return;
      if (widget.onboarding) {
        await runOptionalOnboarding(context, widget.controller);
      } else {
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _helper(String key, String purpose) => _prefilled.contains(key)
      ? '$purpose · von ${widget.providerName} übernommen'
      : purpose;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.onboarding ? 'Profil vervollständigen' : 'Persönliche Daten',
        ),
        automaticallyImplyLeading: !widget.onboarding,
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: AutofillGroup(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.onboarding)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Für Bestellungen benötigen wir folgende Angaben. '
                      'Bitte prüfe und ergänze sie.',
                    ),
                  ),
                TextFormField(
                  controller: _given,
                  decoration: InputDecoration(
                    labelText: 'Vorname',
                    helperText: _helper('given', 'Für Rechnung und Versand'),
                  ),
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.givenName],
                  validator: (v) => Validators.name(v, label: 'Vorname'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _family,
                  decoration: InputDecoration(
                    labelText: 'Nachname',
                    helperText: _helper('family', 'Für Rechnung und Versand'),
                  ),
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.familyName],
                  validator: (v) => Validators.name(v, label: 'Nachname'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _email,
                  decoration: InputDecoration(
                    labelText: 'E-Mail',
                    helperText: _helper(
                      'email',
                      'Für Bestellbestätigung und Rechnung',
                    ),
                  ),
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  validator: Validators.email,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _phone,
                  decoration: InputDecoration(
                    labelText: 'Telefonnummer',
                    hintText: '+49 171 1234567',
                    helperText: _helper(
                      'phone',
                      'Für Rückfragen zur Bestellung und zur Zustellung',
                    ),
                  ),
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  validator: Validators.phone,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: Text(widget.onboarding ? 'Weiter' : 'Speichern'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
