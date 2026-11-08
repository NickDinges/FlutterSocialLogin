# How-to für Einsteiger: vom leeren Mac zum ersten Login

Diese Anleitung setzt **kein Vorwissen** voraus. Am Ende läuft auf deinem Mac:

* das Backend mit einem echten HTTPS-Zertifikat von Let's Encrypt,
* die App im iPhone-Simulator,
* ein Login mit deinem Google-Konto, inklusive Profilseite und Eintrag im Audit-Log.

Zeitbedarf: etwa 1,5 bis 2 Stunden, das meiste davon Wartezeit beim Installieren.

```mermaid
flowchart LR
    SIM["📱 iPhone-Simulator<br/>(die App)"] -->|"1. Login"| G["Google"]
    SIM -->|"2. HTTPS"| NG["nginx<br/>(Türsteher mit Zertifikat)"]
    NG --> BE["Backend<br/>(prüft den Login)"]
    BE -->|"3. Gegenprobe"| G
    BE --> LOG["Audit-Log<br/>wer hat sich wann angemeldet"]
```

---

## Die wichtigsten Begriffe

| Begriff | Bedeutung |
|---|---|
| **App** | Das Programm auf dem Handy. Hier mit Flutter gebaut, läuft auf iPhone und Android. |
| **Backend** | Ein Programm auf einem Server (hier: dein Mac). Es prüft, ob ein Login echt ist, und merkt sich die Nutzer. |
| **Anbieter / Provider** | Google, Apple, Facebook usw. Dort meldet sich der Nutzer an. |
| **Client-ID** | Die öffentliche „Kundennummer“ deiner App bei einem Anbieter. Darf in die App. |
| **Client-Secret** | Ein **geheimes** Passwort deiner App beim Anbieter. Gehört **nur** ins Backend, nie in die App. |
| **HTTPS / TLS** | Verschlüsselte Verbindung, erkennbar am Schloss im Browser. Ohne HTTPS verweigert die App die Verbindung. |
| **Zertifikat** | Ein Ausweis, der beweist: Dieser Server ist wirklich `dev.meinprojekt.dedyn.io`. |
| **Let's Encrypt** | Eine gemeinnützige Stelle, die solche Ausweise kostenlos ausstellt. |
| **Domain / DNS** | Der Name eines Servers (`dev.meinprojekt.dedyn.io`). DNS ist das Telefonbuch, das den Namen in eine IP-Adresse übersetzt. |
| **nginx** | Ein „Türsteher“ vor dem Backend. Er nimmt die verschlüsselten Verbindungen an und reicht sie weiter. |
| **Terminal** | Das Fenster für Befehle. Zu finden mit ⌘+Leertaste und „Terminal“. |

**So liest du die Befehle in dieser Anleitung:** Kopiere den Text aus den grauen Kästen ins Terminal und drücke Enter. Zeilen, die mit `#` beginnen, sind Erklärungen, die musst du nicht abtippen. Steht in einem Befehl etwas in `<spitzen Klammern>`, ersetzt du es samt Klammern durch deinen eigenen Wert.

> [!CAUTION]
> **Gefährliches ist in dieser Anleitung rot markiert.** Lies diese Kästen. Sie beschreiben Fehler, die zu Sicherheitslücken, Datenlecks oder Kosten führen. Die vollständige Liste steht in [sicherheit.md](sicherheit.md).

---

## Was du brauchst

- [ ] einen Mac mit aktuellem macOS und mindestens 30 GB freiem Speicher
- [ ] eine Apple-ID (für Xcode aus dem App Store; für den Simulator reicht ein kostenloser Account)
- [ ] ein Google-Konto
- [ ] eine E-Mail-Adresse für ein kostenloses Konto bei [deSEC](https://desec.io) (die Domain)
- [ ] dass dein Mac im WLAN ist und dort bleibt

---

## Schritt 1: Werkzeuge installieren

### 1a. Xcode (Apples Entwicklungsumgebung, enthält den iPhone-Simulator)

Installiere **Xcode** aus dem App Store (groß, das dauert). Öffne es danach einmal, bestätige die Lizenz und lass die Zusatzkomponenten installieren. Dann im Terminal:

```bash
sudo xcodebuild -license accept      # fragt nach deinem Mac-Passwort (Eingabe ist unsichtbar)
xcodebuild -downloadPlatform iOS     # lädt den iPhone-Simulator, falls noch nicht vorhanden
```

### 1b. Homebrew (Installationsprogramm für Entwickler-Werkzeuge)

Kopiere den Installationsbefehl **direkt von [brew.sh](https://brew.sh)** und führe ihn aus. Am Ende zeigt Homebrew unter „Next steps“ zwei bis drei Befehle an. **Führe diese auch aus**, sonst findet das Terminal `brew` nicht.

> [!CAUTION]
> Befehle der Form `curl … | bash` führen Programme aus dem Internet mit deinen Rechten aus. Kopiere sie **nur von der offiziellen Seite** (brew.sh), nie aus Foren oder Chats.

### 1c. Flutter, Git und Hilfsprogramme

```bash
brew install --cask flutter
brew install git cocoapods jq
flutter doctor
```

`flutter doctor` zeigt eine Liste mit Häkchen. Wichtig sind **Flutter** und **Xcode**. Ein rotes Kreuz bei Android oder Chrome kannst du vorerst ignorieren. Steht dort ein Hinweis mit einem Befehl, führe ihn aus.

---

## Schritt 2: Projekt holen und prüfen

```bash
cd ~
git clone https://github.com/nickdinges/fluttersociallogin.git
cd fluttersociallogin
# Falls die Änderungen noch nicht im Haupt-Branch sind:
git checkout claude/determined-archimedes-qqrqh1

# Funktioniert alles? Jeder Block muss mit "All tests passed!" enden.
(cd packages/social_login && flutter test)
(cd app && flutter test)
(cd backend && dart pub get && dart test)
```

---

## Schritt 3: Domain und Zertifikat (Let's Encrypt)

### 3a. Domain anlegen

1. Registriere dich auf [desec.io](https://desec.io) und bestätige die E-Mail.
2. Lege eine **neue Domain** an, z. B. `meinprojekt.dedyn.io`. Der Name muss noch frei sein. Wähle **keinen** vertraulichen Namen, denn er wird öffentlich sichtbar.
3. Finde die IP deines Macs im WLAN heraus:

   ```bash
   ipconfig getifaddr en0       # zeigt z. B. 192.168.178.20
   ```

4. Lege in deSEC für deine Domain einen **DNS-Eintrag** an: Typ **A**, Subname **`dev`**, Wert **deine IP von eben**. Daraus wird der Name `dev.meinprojekt.dedyn.io`.
5. Erstelle unter **Token Management** einen neuen Token, z. B. mit dem Namen „certbot“. **Kopiere ihn**, denn er wird nur einmal angezeigt.

> [!CAUTION]
> **Der Token ist wie ein Schlüssel zu deiner Domain.** Wer ihn hat, kann deine DNS-Einträge ändern. Schicke ihn niemandem, speichere ihn nicht in Notizen oder im Projektordner, und füge ihn nur in das Skript im nächsten Schritt ein. Wenn er in falsche Hände gerät, löschst du ihn sofort in deSEC.

> [!WARNING]
> Die IP deines Macs darf sich nicht ändern. Stelle im Router ein, dass der Mac immer dieselbe IP bekommt (Fritz!Box: *Heimnetz → Netzwerk → Mac auswählen → Bearbeiten → „Immer die gleiche IPv4-Adresse zuweisen“*).

### 3b. Zertifikat holen und nginx einrichten

```bash
cd ~/fluttersociallogin
LE_EMAIL=<deine-email> deploy/macos/setup-letsencrypt.sh dev.<deine-domain>
# Beispiel: LE_EMAIL=anna@example.com deploy/macos/setup-letsencrypt.sh dev.meinprojekt.dedyn.io
```

Das Skript fragt dreimal nach:

1. nach deinem **Mac-Passwort**,
2. nach dem **deSEC-Token** (einfügen mit ⌘V, die Eingabe bleibt unsichtbar),
3. ob du den **Nutzungsbedingungen von Let's Encrypt** zustimmst (`y`).

Danach installiert es alles, holt das Zertifikat, startet nginx und richtet die automatische Erneuerung ein. Am Ende steht **„Done“** mit den nächsten Schritten.

> [!WARNING]
> Bricht das Skript mit `too many certificates` ab, hast du das Limit von Let's Encrypt erreicht (5 gleiche Zertifikate pro Woche). Probiere künftig mit `LE_STAGING=1` vor dem Befehl. Das ist ein Testmodus, der nicht gegen das Limit zählt.

### 3c. Router: Ausnahme für den Namen

Viele Router (z. B. die Fritz!Box) blockieren Namen, die auf eine Adresse im Heimnetz zeigen. Trage `dev.meinprojekt.dedyn.io` unter *Heimnetz → Netzwerk → Netzwerkeinstellungen → DNS-Rebind-Schutz* ein. Für den Simulator auf dem Mac ist das meist nicht nötig, für echte Geräte im WLAN schon.

> [!CAUTION]
> Trage dort **nur genau diesen einen Namen** ein. Der Schutz verhindert, dass Webseiten über Umwege auf Geräte in deinem Heimnetz zugreifen.

---

## Schritt 4: Google-Login einrichten

1. Öffne die [Google Cloud Console](https://console.cloud.google.com) und lege ein **neues Projekt** an.
2. Öffne **„Google Auth Platform“**, in älteren Ansichten „APIs & Dienste → OAuth-Zustimmungsbildschirm“:
   * **Branding:** App-Name und Support-E-Mail eintragen.
   * **Zielgruppe (Audience):** „Extern“ wählen und unter **Testnutzer** dein eigenes Google-Konto hinzufügen.
3. **Clients → Client erstellen**:
   * Anwendungstyp: **iOS**
   * Bundle-ID: `com.example.socialLoginDemo`
4. Kopiere die **Client-ID**. Sie sieht so aus: `1234567890-abcdefg.apps.googleusercontent.com`.
5. Daraus ergibt sich deine **Redirect-URI**: Drehe die Client-ID um und hänge `:/oauth2redirect` an.
   * Client-ID: `1234567890-abcdefg.apps.googleusercontent.com`
   * Redirect-URI: `com.googleusercontent.apps.1234567890-abcdefg:/oauth2redirect`

Für einen iOS-Client gibt es kein Client-Secret. Das ist richtig so.

---

## Schritt 5: Backend konfigurieren und starten

```bash
cd ~/fluttersociallogin/backend
cat > .env <<'EOF'
HOST=127.0.0.1
PORT=8081
TRUSTED_PROXIES=127.0.0.1,::1
LOG_LEVEL=debug
LOG_FORMAT=text
GOOGLE_CLIENT_IDS=<deine Client-ID>
GOOGLE_REDIRECT_URIS=<deine Redirect-URI>
EOF
chmod 600 .env
open -e .env        # öffnet die Datei in TextEdit: Platzhalter ersetzen, speichern, schließen
```

Starte das Backend und lass dieses Terminalfenster offen, denn hier erscheinen die Logs:

```bash
set -a && . ./.env && set +a
dart run bin/server.dart
```

Erwartet wird eine Zeile mit `listening … port=8081`. Prüfe in einem **zweiten** Terminalfenster (⌘N):

```bash
curl https://dev.<deine-domain>/healthz
# {"status":"ok","version":"0.1.0", … "providers":["google"]}
```

> [!CAUTION]
> * **`.env` niemals committen oder weitergeben.** Später stehen dort echte Secrets. Die Datei ist in `.gitignore` eingetragen. Prüfe trotzdem vor jedem `git push` mit `git status`, dass sie nicht auftaucht.
> * **`HOST` muss `127.0.0.1` bleiben.** Sonst wäre das Backend ohne Verschlüsselung im WLAN erreichbar.

---

## Schritt 6: App konfigurieren und starten

```bash
cd ~/fluttersociallogin/app
cat > config/social_login.json <<'EOF'
{
  "BACKEND_URL": "https://dev.<deine-domain>/auth/social",
  "GOOGLE_CLIENT_ID": "<deine Client-ID>",
  "GOOGLE_REDIRECT_URI": "<deine Redirect-URI>"
}
EOF
open -e config/social_login.json     # Platzhalter ersetzen, speichern

open -a Simulator
flutter run --dart-define-from-file=config/social_login.json
```

Gibt es mehrere Geräte, fragt Flutter nach dem Ziel. Wähle das **iPhone**. Der erste Start dauert einige Minuten.

**In der App:**

1. Tippe auf **„Weiter mit Google“**. Ein Anmeldefenster von Google erscheint, melde dich mit dem Testnutzer an.
2. **Profil vervollständigen:** Name und E-Mail sind schon von Google ausgefüllt. Trage die Telefonnummer mit Ländervorwahl ein (`+49 …`).
3. **Lieferadresse speichern?** Wähle „Adresse hinzufügen“ oder „Nicht jetzt“, beides ist erlaubt.
4. **Versand-Updates:** Wähle E-Mail und/oder SMS, oder „Nicht jetzt“.
5. Die **Profilseite** zeigt jetzt alles an. Hier kannst du jede Einwilligung wieder abschalten.

---

## Schritt 7: Nachsehen, was protokolliert wurde

Im Terminal des Backends siehst du den Ablauf (`DEBUG`-Zeilen) mit Request-ID. Das Audit-Log liegt in `backend/logs/audit.jsonl`:

```bash
tail -1 ~/fluttersociallogin/backend/logs/audit.jsonl
# {"timestamp":"…","event":"login.success","provider":"google","email":"du@gmail.com","sourceIp":"192.168.178.20",…}
```

Geht etwas schief, steht in der Fehlermeldung der App bzw. im Header `X-Request-Id` eine Kennung. Mit `grep <Kennung>` findest du im Log alles zu diesem Vorgang.

> [!CAUTION]
> **Das Audit-Log enthält E-Mail- und IP-Adressen**, also personenbezogene Daten. Gib es nicht weiter. Sobald echte Nutzer dazukommen, brauchst du eine Aufbewahrungsfrist (z. B. 30 Tage) und einen Hinweis in der Datenschutzerklärung, siehe [sicherheit.md](sicherheit.md#4-logging-und-datenschutz).

---

## Wenn etwas nicht klappt

| Was du siehst | Was du tun kannst |
|---|---|
| Der Google-Button fehlt | `GOOGLE_CLIENT_ID` in `config/social_login.json` ist leer, oder der Start erfolgte ohne `--dart-define-from-file=…`. |
| Google: „Zugriff blockiert: App wurde nicht überprüft“ | Dein Konto fehlt unter Testnutzer (Schritt 4.2). |
| Google: `Error 400: redirect_uri_mismatch` / `invalid_request` | Die Redirect-URI ist falsch umgedreht, oder die Client-ID gehört nicht zum Typ iOS. |
| App startet nicht, im Terminal steht `SocialLoginException(configuration …)` | Tippfehler in der Redirect-URI. Sie muss mit `com.googleusercontent.apps.` beginnen und darf nur `:/` (ein Schrägstrich) enthalten. Die genaue Ursache steht in der Fehlermeldung. |
| App: „Keine Verbindung.“ | Läuft das Backend? Klappt `curl https://dev.<deine-domain>/healthz`? Stimmt `BACKEND_URL`? |
| Im Backend-Log: `redirect_uri_not_allowed` | `GOOGLE_REDIRECT_URIS` in `.env` muss exakt `GOOGLE_REDIRECT_URI` aus der App entsprechen. |
| Im Backend-Log: `invalid_client` | `GOOGLE_CLIENT_IDS` in `.env` stimmt nicht mit der App überein. |
| `curl: Could not resolve host` | Der A-Eintrag bei deSEC fehlt oder ist noch nicht verteilt (ein paar Minuten warten). Prüfe mit `dig +short dev.<deine-domain>`. |
| `curl: (7) Failed to connect` | nginx läuft nicht. Starte es mit `sudo brew services restart nginx`. Prüfe außerdem, ob die IP im A-Eintrag noch stimmt. |
| `502 Bad Gateway` | Das Backend läuft nicht (Schritt 5). |

Mehr dazu in [tls-setup.md → Fehlerbehebung](tls-setup.md#7-fehlerbehebung).

---

## Was du auf keinen Fall tun solltest

> [!CAUTION]
> * **Secrets in die App schreiben**, etwa ein Client-Secret oder den Apple-Schlüssel. Jede App lässt sich auslesen.
> * **`.env`, `*.p8` oder Tokens committen**, per Chat verschicken oder in Screenshots zeigen.
> * **Im Router Port 8081 freigeben** oder das Backend mit `HOST=0.0.0.0` starten.
> * **`LOG_LEVEL=trace` dauerhaft laufen lassen**, wenn echte Nutzer die App verwenden.
> * **Konten über die E-Mail-Adresse zusammenführen.** Das ermöglicht Kontoübernahmen.
> * **Die Einwilligungstexte ungeprüft veröffentlichen.** Sie sind Entwürfe.

---

## Wie geht es weiter?

| Ziel | Anleitung |
|---|---|
| Sign in with Apple | [packages/social_login/README.md](../packages/social_login/README.md). Du brauchst einen kostenpflichtigen Apple-Developer-Account und die Capability in Xcode. |
| Android | Emulator in Android Studio starten, `flutter run` und Android wählen. Hinweise zu Google auf Android stehen in [bekannte-grenzen.md](bekannte-grenzen.md). |
| Facebook, Amazon, LinkedIn | Brauchen einen öffentlich erreichbaren Server: [tls-setup.md → Abschnitt 4](tls-setup.md#4-öffentlich-erreichbar-machen). |
| Echter Betrieb | [sicherheit.md → Checkliste vor dem Livegang](sicherheit.md#checkliste-vor-dem-livegang) und [bekannte-grenzen.md](bekannte-grenzen.md). |
| Verstehen, wie alles zusammenhängt | [architektur.md](architektur.md) |
