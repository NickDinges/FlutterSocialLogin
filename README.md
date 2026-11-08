# Flutter Social Login

Ein Flutter-Projekt mit Social Logins für Google, Apple, Facebook, Microsoft, Amazon, GitHub, LinkedIn, X und beliebige OpenID-Connect-Anbieter. Der Schwerpunkt liegt auf Sicherheit und wenigen Abhängigkeiten.

```
packages/social_login/   wiederverwendbares Plugin, das in bestehende Apps eingebunden wird
app/                     Demo-App, die zeigt, wie man es integriert
backend/                 Dart-Backend (shelf): Code-Austausch, Signaturprüfung, Sessions, Audit-Log
```

Das Backend, sein Logging und Audit-Log sowie die Variablen beschreibt **[backend/README.md](backend/README.md)**.

Sicherheitsmodell, Backend-Anforderungen und das Setup pro Anbieter beschreibt **[packages/social_login/README.md](packages/social_login/README.md)**.

## Demo starten

```bash
cd app
cp config/social_login.example.json config/social_login.json   # Client-IDs eintragen
flutter run --dart-define-from-file=config/social_login.json
```

* Ist `BACKEND_URL` gesetzt, laufen alle Anbieter über dein Backend (empfohlen).
* Ist `BACKEND_URL` leer, werden nur Anbieter angezeigt, die einen Public Client erlauben: Google, Microsoft, X und Apple (nativ).
* Anbieter ohne Client-ID werden ausgeblendet.
* In die Konfiguration gehören nur öffentliche Client-IDs, **niemals Secrets**.

Den Code der Demo, der zur App gehört, findest du in `app/lib/auth/`. Bei der Integration in eine bestehende App ersetzt du `AuthController` durch deine eigene Session-Verwaltung.

## Ablauf nach dem Login (Demo-App)

1. **Pflichtangaben:** Vorname, Nachname, E-Mail und Telefonnummer. Das Formular ist mit den Daten des Anbieters vorbelegt (gekennzeichnet mit „von Google übernommen“) und muss bestätigt oder ergänzt werden. Unter jedem Feld steht, wofür es gebraucht wird. Die Telefonnummer wird ins Format E.164 gebracht (`+491711234567`). Wer die E-Mail ändert, verliert den Status „bestätigt“.
2. **Opt-in Lieferadresse (optional):** Ein Dialog erklärt den Zweck („nur für den Versand, Weitergabe an den Versanddienstleister“). „Nicht jetzt“ ist gleichwertig zu „Adresse hinzufügen“. Erst danach kommt das Adressformular, vorbelegt mit einer Adresse vom Anbieter, falls vorhanden. Eine Adresse vom Anbieter wird **nie** ohne Einwilligung gespeichert.
3. **Opt-in Benachrichtigungen (optional):** Versand- und Statusupdates per E-Mail und per SMS. Beide Zwecke werden getrennt angeboten, sind **nicht** vorausgewählt und jeweils erklärt („Keine Werbung“, Hinweis auf SMS-Kosten).
4. **Profilseite:** Sie zeigt alle Daten samt Verifizierungsstatus, gespeicherter Adresse und Datum der Einwilligungen. Jede Einwilligung lässt sich mit einem Tipp widerrufen. Wer die Adress-Einwilligung widerruft, dessen Adresse wird sofort gelöscht. Wer etwas wieder einschaltet, sieht zuerst die Erklärung. Außerdem gibt es „Meine Daten auf diesem Gerät löschen“.

Jede Entscheidung wird als `ConsentRecord` gespeichert, mit Zweck, Ja/Nein, Zeitpunkt und Textversion (`consentTextVersion`), damit der Nachweis nach Art. 7 Abs. 1 DSGVO möglich ist. Wenn sich ein Erklärungstext ändert, erhöhst du die Version. Das Profil liegt verschlüsselt pro Konto (`provider:sub`) im `SecureSessionStore`.

**Für den Produktivbetrieb** (in der Demo bewusst nicht enthalten):

* Profil und Einwilligungen mit dem Backend synchronisieren. Das Backend ist die Quelle der Wahrheit und bewahrt die Einwilligungsnachweise auf. Dafür implementierst du `ProfileRepository`.
* Die Telefonnummer per SMS-Code bestätigen lassen, bevor SMS verschickt werden. E-Mail-Adressen, die der Nutzer selbst eingegeben hat, ebenfalls per Link bestätigen.
* Bei Apples Relay-Adressen (`@privaterelay.appleid.com`) die Absender-Domain bei Apple registrieren, sonst kommen keine Versand-E-Mails an.
* Die Erklärungstexte mit der Datenschutzerklärung abstimmen und rechtlich prüfen lassen.

## Entwicklung

```bash
cd packages/social_login && flutter test && flutter analyze
cd app && flutter test && flutter analyze
cd backend && dart test && dart analyze
```

Lokal mit Backend: Die App akzeptiert nur HTTPS. **[docs/tls-setup.md](docs/tls-setup.md)** beschreibt, wie du das Backend kostenlos mit TLS betreibst:

* lokal auf macOS mit mkcert und nginx; ein einziges Skript erledigt das: `deploy/macos/setup-local-tls.sh`
* öffentlich mit Let's Encrypt (macOS oder Linux)
* über einen Cloudflare Tunnel
