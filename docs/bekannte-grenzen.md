# Bekannte Grenzen und offene Punkte

Hier steht ehrlich, was getestet ist, was nicht, und was vor einem echten Einsatz noch fehlt.

## Was getestet ist und was nicht

| Bereich | Status | Bemerkung |
|---|---|---|
| Dart-Code im Paket `social_login` | ✅ automatisch getestet | PKCE, state, nonce, Redirect-Prüfung, ID-Token-Claims, Exchanger, Apple-Logik |
| Demo-App (Dart) | ✅ automatisch getestet | Login-Ablauf mit simuliertem Anbieter, Profilformular, Opt-in-Dialoge, Widerruf |
| Backend | ✅ automatisch getestet | mit echten RSA- und EC-Schlüsseln und simulierten Anbietern: Google, Apple nativ, GitHub, Bridge, Rate-Limit, Logging |
| nginx-Konfiguration | ✅ unter Linux nachgestellt | TLS, Ablehnung von TLS 1.1, Schutz von `X-Forwarded-For`, keine Codes im Log, `nginx -t` für die Let's-Encrypt-Vorlage |
| **Nativer Android-Code (Kotlin)** | ⚠️ **nie kompiliert** | In der Entwicklungsumgebung war das Android SDK nicht verfügbar |
| **Nativer iOS/macOS-Code (Swift)** | ⚠️ **nie kompiliert** | kein Xcode verfügbar |
| **Echte Logins bei Google, Apple usw.** | ⚠️ **nie durchgeführt** | Es gab keine echten Client-IDs, die Anbieter wurden simuliert |
| **macOS-Skripte und launchd-Dateien** | ⚠️ **nicht auf einem Mac ausgeführt** | Syntax geprüft (`bash -n`, plist-Parser), Ablauf nicht |
| **certbot gegen echtes Let's Encrypt** | ⚠️ **nicht ausgeführt** | Befehle entsprechen der Dokumentation von certbot bzw. deSEC |

> [!WARNING]
> Bevor du dich auf das Projekt verlässt, baue die App einmal für Android und iOS und führe auf echten Geräten mindestens je einen Login pro Anbieter durch. Kompilierfehler im nativen Code sind wahrscheinlich und meist schnell behoben. Melde sie dann mit Fehlermeldung.

## Funktionale Grenzen

### Paket und App

* **Plattformen**: Android, iOS und macOS. Web, Windows und Linux werden nicht unterstützt (keine native Browser-Integration).
* **Google auf Android**: Google erlaubt für Android-Clients keine eigenen URL-Schemata mehr. Lösungen sind ein verifizierter App Link als Redirect zusammen mit dem Backend, oder ein eigener Provider über den Android Credential Manager.
* **HTTPS-Rücksprünge**: Facebook, Amazon, LinkedIn und Apple auf Android brauchen eine öffentliche HTTPS-Adresse für die Bridge, also einen Server mit Let's Encrypt. Auf iOS funktionieren Universal Links als Callback erst ab iOS 17.4.
* **`preferEphemeralSession`** (kein Teilen von Cookies mit dem Browser) wirkt nur auf Apple-Plattformen.
* **Sign in with Apple in Xcode**: Die Capability „Sign in with Apple“ musst du selbst hinzufügen. Dafür brauchst du einen kostenpflichtigen Apple-Developer-Account.
* **Login-Buttons** sind neutral gestaltet und müssen vor dem Release durch die offiziellen Buttons ersetzt werden.
* **Abmelden** löscht nur die lokale Session. Die App ruft `POST /auth/logout` im Backend **noch nicht** auf, die Session im Backend läuft daher erst nach `SESSION_TTL_MINUTES` ab.

### Profildaten

Telefonnummer und Lieferadresse liefert praktisch kein Anbieter zuverlässig:

| Anbieter | Name | E-Mail | Telefon | Adresse |
|---|---|---|---|---|
| Apple | nur beim **ersten** Login | ✓ (oft eine Relay-Adresse `@privaterelay.appleid.com`) | ✗ | ✗ |
| Google | ✓ | ✓ bestätigt | nur mit Zusatz-Schnittstelle (People API), braucht eine Prüfung durch Google | ebenso |
| Microsoft | ✓ | ✓, aber **unbestätigt** | meist nur bei Geschäftskonten | ✗ |
| Facebook, LinkedIn | ✓ | ✓ | ✗ | ✗ |
| Amazon | ein Namensfeld | ✓ | ✗ | nur die PLZ |
| GitHub, X | ein Namensfeld | GitHub ✓ / X ✗ | ✗ | ✗ |

Die App nimmt die Daten des Anbieters deshalb nur als **Vorbelegung**, die der Nutzer bestätigt oder ergänzt.

* **Telefon und E-Mail werden nicht per Code bestätigt.** Vor dem ersten SMS-Versand brauchst du eine Bestätigung per SMS-Code, sonst verschickst du kostenpflichtige SMS an Fremde.
* **Apple-Relay-Adressen** erhalten nur dann E-Mails, wenn deine Absender-Domain bei Apple registriert ist (Apple Developer → Services → Sign in with Apple for Email Communication).
* **Profil und Einwilligungen liegen nur auf dem Gerät** (verschlüsselt). Sie werden **nicht** ans Backend übertragen. Für einen Einwilligungsnachweis nach DSGVO muss das Backend sie speichern (geplant: `PUT /me/profile`).
* **Die Einwilligungstexte** sind Entwürfe und nicht rechtlich geprüft.

### Backend

* **Nutzer und Sessions liegen im Arbeitsspeicher.** Nach einem Neustart sind alle Sessions ungültig und alle Nutzer „neu“. Bei Apple geht dabei der Name verloren, weil Apple ihn nur einmal liefert. Für den Betrieb implementierst du `UserStore` und `SessionStore` mit einer Datenbank (z. B. PostgreSQL).
* **Das Rate-Limit** gilt pro Prozess. Bei mehreren Instanzen setzt du es in Redis oder in nginx um (nginx hat bereits ein zweites Limit).
* **Keine Refresh-Tokens der Anbieter**: Das Backend verwirft die Access-Tokens der Anbieter nach dem Login. Wer später im Namen des Nutzers auf Anbieter-APIs zugreifen will, muss das ergänzen und die Tokens verschlüsselt speichern.
* **Abhängigkeit `pointycastle`**: Für RSA- und ECDSA-Kryptografie gibt es vom Dart-Team keine Bibliothek. `pointycastle` ist dafür der verbreitete Standard.

## Offene Punkte (empfohlene Reihenfolge)

1. Native Builds auf echten Geräten testen. Mit dem Anbieter Google beginnen, siehe [howto-einsteiger.md](howto-einsteiger.md).
2. Datenbank für `UserStore` und `SessionStore`.
3. `POST /auth/logout` beim Abmelden in der App aufrufen.
4. `PUT /me/profile`: Profil und Einwilligungen serverseitig speichern.
5. Bestätigung von Telefon und E-Mail per Code.
6. App-IDs, Branding und Login-Buttons nach den Vorgaben der Anbieter anpassen.
7. Rechtliche Prüfung der Texte, Datenschutzerklärung.
8. Google auf Android über einen App Link oder den Credential Manager.
