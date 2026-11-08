import 'package:flutter/material.dart';
import 'package:social_login/social_login.dart';

import '../profile/user_profile.dart';
import '../profile/validators.dart';

/// Form for the shipping address. Returns the address via `Navigator.pop`.
class AddressFormScreen extends StatefulWidget {
  const AddressFormScreen({
    super.key,
    required this.defaultRecipient,
    this.initial,
    this.suggestion,
  });

  final String defaultRecipient;
  final PostalAddress? initial;

  /// Address delivered by the identity provider, offered as pre-fill.
  final SocialAddress? suggestion;

  @override
  State<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends State<AddressFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _recipient;
  late final TextEditingController _street;
  late final TextEditingController _line2;
  late final TextEditingController _postalCode;
  late final TextEditingController _city;
  late String _country;
  late final bool _usedSuggestion;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final suggestion = initial == null ? widget.suggestion : null;
    _usedSuggestion = suggestion != null;
    final suggestedLines = suggestion?.streetAddress?.split('\n') ?? const [];
    _recipient = TextEditingController(
      text: initial?.recipient ?? widget.defaultRecipient,
    );
    _street = TextEditingController(
      text: initial?.street ?? suggestedLines.firstOrNull ?? '',
    );
    _line2 = TextEditingController(
      text: initial?.addressLine2 ?? suggestedLines.skip(1).join(', '),
    );
    _postalCode = TextEditingController(
      text: initial?.postalCode ?? suggestion?.postalCode ?? '',
    );
    _city = TextEditingController(
      text: initial?.city ?? suggestion?.locality ?? '',
    );
    final suggestedCountry = suggestion?.country?.toUpperCase();
    _country =
        initial?.countryCode ??
        (shippingCountries.containsKey(suggestedCountry)
            ? suggestedCountry!
            : 'DE');
  }

  @override
  void dispose() {
    for (final c in [_recipient, _street, _line2, _postalCode, _city]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      PostalAddress(
        recipient: _recipient.text.trim(),
        street: _street.text.trim(),
        addressLine2: _line2.text.trim().isEmpty ? null : _line2.text.trim(),
        postalCode: _postalCode.text.trim().toUpperCase(),
        city: _city.text.trim(),
        countryCode: _country,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Lieferadresse')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Wird nur für den Versand deiner Bestellungen verwendet.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (_usedSuggestion) ...[
                const SizedBox(height: 8),
                const Text(
                  'Vorausgefüllt mit der Adresse deines Anmeldekontos. '
                  'Bitte prüfen.',
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _recipient,
                decoration: const InputDecoration(labelText: 'Empfänger'),
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                validator: (v) => Validators.name(v, label: 'Empfänger'),
              ),
              TextFormField(
                controller: _street,
                decoration: const InputDecoration(
                  labelText: 'Straße und Hausnummer',
                ),
                autofillHints: const [AutofillHints.streetAddressLine1],
                validator: (v) => Validators.requiredText(v, label: 'Straße'),
              ),
              TextFormField(
                controller: _line2,
                decoration: const InputDecoration(
                  labelText: 'Adresszusatz (optional)',
                ),
                autofillHints: const [AutofillHints.streetAddressLine2],
                validator: (v) =>
                    Validators.optionalText(v, label: 'Adresszusatz'),
              ),
              DropdownButtonFormField<String>(
                initialValue: _country,
                decoration: const InputDecoration(labelText: 'Land'),
                items: [
                  for (final e in shippingCountries.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _country = v ?? _country),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: TextFormField(
                      controller: _postalCode,
                      decoration: const InputDecoration(labelText: 'PLZ'),
                      autofillHints: const [AutofillHints.postalCode],
                      validator: (v) => Validators.postalCode(v, _country),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _city,
                      decoration: const InputDecoration(labelText: 'Ort'),
                      autofillHints: const [AutofillHints.addressCity],
                      validator: (v) =>
                          Validators.requiredText(v, label: 'Ort'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _submit,
                child: const Text('Adresse speichern'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
