import 'package:flutter/foundation.dart';

/// Version of the consent texts below. Bump it whenever a text changes so
/// that stored consents can be re-requested (GDPR Art. 7: the controller
/// must be able to show what exactly the user agreed to).
const String consentTextVersion = '2026-11-08';

/// Optional processing purposes. Each one is asked for separately and never
/// pre-selected (GDPR Art. 4 Nr. 11, Art. 7; recital 32).
enum ConsentPurpose {
  storeShippingAddress(
    title: 'Lieferadresse speichern',
    explanation:
        'Wir speichern deine Lieferadresse, damit du sie bei künftigen '
        'Bestellungen nicht jedes Mal neu eingeben musst. Sie wird '
        'ausschließlich für den Versand deiner Bestellungen verwendet und '
        'an den jeweiligen Versanddienstleister weitergegeben. Ohne '
        'gespeicherte Adresse kannst du sie auch einfach bei jeder '
        'Bestellung angeben.',
  ),
  shippingUpdatesEmail(
    title: 'Versand- & Statusupdates per E-Mail',
    explanation:
        'Wir informieren dich per E-Mail, wenn sich der Status deiner '
        'Bestellung ändert (z. B. bestätigt, versendet, zugestellt, '
        'Verzögerung). Keine Werbung.',
  ),
  shippingUpdatesSms(
    title: 'Versand- & Statusupdates per SMS',
    explanation:
        'Wir schicken dir eine SMS an deine Telefonnummer, wenn deine '
        'Bestellung versendet wurde oder zugestellt wird. Keine Werbung. '
        'Es können Kosten gemäß deinem Mobilfunktarif entstehen.',
  );

  const ConsentPurpose({required this.title, required this.explanation});

  final String title;
  final String explanation;
}

/// A single, auditable consent decision.
@immutable
class ConsentRecord {
  const ConsentRecord({
    required this.purpose,
    required this.granted,
    required this.decidedAt,
    this.textVersion = consentTextVersion,
  });

  final ConsentPurpose purpose;
  final bool granted;
  final DateTime decidedAt;

  /// The [consentTextVersion] the user saw when deciding.
  final String textVersion;

  Map<String, Object?> toJson() => {
    'purpose': purpose.name,
    'granted': granted,
    'decidedAt': decidedAt.toUtc().toIso8601String(),
    'textVersion': textVersion,
  };

  static ConsentRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final purpose = ConsentPurpose.values
        .where((p) => p.name == json['purpose'])
        .firstOrNull;
    final decidedAt = DateTime.tryParse(json['decidedAt'] as String? ?? '');
    final granted = json['granted'];
    final version = json['textVersion'];
    if (purpose == null ||
        decidedAt == null ||
        granted is! bool ||
        version is! String) {
      return null;
    }
    return ConsentRecord(
      purpose: purpose,
      granted: granted,
      decidedAt: decidedAt,
      textVersion: version,
    );
  }
}
