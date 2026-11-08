# Konzept: Migration von E-Mail/Passwort zu Social Login

**Ausgangslage:** Ein selbst geschriebenes Login-System mit E-Mail-Adresse und Passwort. Die Passwörter liegen als Hash in der Datenbank, und es gibt bestehende Konten mit Bestellungen, Adressen und Historie.

**Ziel:** Die Nutzer melden sich künftig mit Google, Apple & Co. an. Dabei soll **kein Konto verloren gehen**, **niemand ausgesperrt werden** und **kein Konto übernommen werden können**. Am Ende werden die Passwort-Hashes möglichst gelöscht.

Das Konzept setzt auf den Komponenten dieses Repositories auf (Paket `social_login`, Backend in `backend/`). Es gilt aber genauso für andere Backends.

> [!CAUTION]
> Der gefährlichste Teil jeder Migration ist die **Zuordnung eines Social Logins zu einem bestehenden Konto**. Ein naives „gleiche E-Mail-Adresse, also gleiches Konto“ ermöglicht Kontoübernahmen. Abschnitt 3 beschreibt, wie es sicher geht.

---

## 1. Zielbild und Phasen

```mermaid
flowchart LR
    P0["Phase 0<br/>Vorbereitung<br/>Hashes härten, Datenmodell,<br/>Backend-Endpunkte"] --> P1["Phase 1<br/>Social Login zusätzlich<br/>Passwort bleibt gleichwertig"]
    P1 --> P2["Phase 2<br/>Social Login bevorzugt<br/>Verknüpfen anbieten,<br/>Passwort nur noch sekundär"]
    P2 --> P3["Phase 3<br/>Passwort abschalten<br/>Fallback: E-Mail-Code / Passkey<br/>Hashes löschen"]
```

| Phase | Für Nutzer sichtbar | Passwort | Rückweg |
|---|---|---|---|
| **0 Vorbereitung** | nichts | unverändert, Hashes werden gehärtet | jederzeit |
| **1 Zusätzlich** | Social-Buttons neben dem Passwortformular; „Mit Google verbinden“ in den Einstellungen | gleichwertig | Feature-Flag aus |
| **2 Bevorzugt** | Social-Buttons oben, „Mit E-Mail anmelden“ darunter; nach einem Passwort-Login einmalig das Angebot zu verknüpfen | sekundär, kann vom Nutzer entfernt werden | Feature-Flag aus |
| **3 Abschalten** *(optional)* | kein Passwortfeld mehr | deaktiviert, Hashes gelöscht | **nicht** mehr möglich, daher erst nach ausreichender Beobachtung |

> [!IMPORTANT]
> **Ein Fallback ohne Social Login muss bleiben.** Nicht jeder hat ein Google- oder Apple-Konto oder will eines nutzen. Konten bei den Anbietern können außerdem gesperrt oder gelöscht werden. Spätestens in Phase 3 brauchst du deshalb einen Login ohne Social Login: einen **Einmal-Code per E-Mail** (Magic Link/OTP) oder einen **Passkey**. Ohne einen solchen Fallback werden Nutzer ausgesperrt.

> [!WARNING]
> **App Store Review Guideline 4.8:** Bietet eine iOS-App Logins über Drittanbieter wie Google oder Facebook an, verlangt Apple zusätzlich eine gleichwertige datenschutzfreundliche Login-Option. In der Praxis heißt das: Sign in with Apple einbauen. Plane das von Anfang an ein.

---

## 2. Datenmodell

Ein Nutzer kann **mehrere** Login-Methoden haben, zum Beispiel ein Passwort, Google und Apple. Die bestehende Tabelle `users` bleibt erhalten. Neu kommt eine Tabelle `user_identities` hinzu, in der jeder Eintrag ein Social-Login-Konto ist.

```mermaid
erDiagram
    USERS ||--o{ USER_IDENTITIES : "hat"
    USERS ||--o{ ACCOUNT_EVENTS : "protokolliert"
    USERS {
        uuid id PK "bleibt unverändert, Bestellungen hängen daran"
        string email "Kontakt-E-Mail, vom Nutzer verwaltet"
        bool email_verified "im alten System bestätigt?"
        string password_hash "NULL = kein Passwort mehr"
        string password_algo "z. B. argon2id, bcrypt, legacy-sha1"
        timestamp password_removed_at
        timestamp created_at
    }
    USER_IDENTITIES {
        uuid id PK
        uuid user_id FK
        string provider "google, apple, …"
        string subject "sub des Anbieters - der eigentliche Schlüssel"
        string email_at_link "nur zur Info, nie als Schlüssel"
        bool email_verified_at_link
        timestamp linked_at
        timestamp last_login_at
    }
    ACCOUNT_EVENTS {
        uuid id PK
        uuid user_id FK
        string type "identity.linked, password.removed, …"
        string source_ip
        timestamp at
    }
```

```sql
-- PostgreSQL (Beispiel)
ALTER TABLE users
  ALTER COLUMN password_hash DROP NOT NULL,
  ADD COLUMN password_algo text,
  ADD COLUMN password_removed_at timestamptz;

CREATE TABLE user_identities (
  id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                 uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider                text NOT NULL,
  subject                 text NOT NULL,
  email_at_link           text,
  email_verified_at_link  boolean NOT NULL DEFAULT false,
  linked_at               timestamptz NOT NULL DEFAULT now(),
  last_login_at           timestamptz,
  UNIQUE (provider, subject)          -- ein Anbieter-Konto gehört genau EINEM Nutzer
);
CREATE INDEX ON user_identities (user_id);
CREATE UNIQUE INDEX users_email_lower ON users (lower(email));  -- falls noch nicht vorhanden
```

**Regeln:**

* **Schlüssel ist `(provider, subject)`**, niemals die E-Mail. Die E-Mail kann sich beim Anbieter ändern, bei Apple ist es oft eine Relay-Adresse, und bei manchen Anbietern ist sie unbestätigt.
* **`UNIQUE (provider, subject)`** verhindert, dass dasselbe Google-Konto an zwei Nutzer gehängt wird, auch bei gleichzeitigen Anfragen.
* **`users.email` überschreibst du nicht still mit der E-Mail des Anbieters.** Sie ist die Kontaktadresse, die der Nutzer verwaltet.
* E-Mails vergleichst du **nur case-insensitiv** (`lower(trim(email))`). Entferne keine Punkte oder `+tag`-Anteile. Solche Gmail-Tricks gelten nicht für andere Anbieter und erzeugen falsche Treffer.

---

## 3. Kontozuordnung: der kritische Teil

### 3.1 Entscheidungsbaum für `POST /auth/social`

```mermaid
flowchart TD
    A["Social Login verifiziert<br/>(Signatur, nonce, aud …)"] --> B{"(provider, sub) schon<br/>mit einem Nutzer verknüpft?"}
    B -->|ja| OK["✅ Anmelden als dieser Nutzer"]
    B -->|nein| C{"E-Mail vom Anbieter<br/>bestätigt?"}
    C -->|"nein / unbekannt<br/>(z. B. Microsoft)"| NEW["Neues Konto anlegen<br/>+ Hinweis: „Schon ein Konto?<br/>Mit Passwort anmelden und verknüpfen“"]
    C -->|ja| D{"Bestehendes Konto mit<br/>gleicher E-Mail?"}
    D -->|nein| NEW2["✅ Neues Konto anlegen"]
    D -->|ja| E{"E-Mail dieses Kontos<br/>im alten System bestätigt?"}
    E -->|ja| LINK["🔐 link_required<br/>Einmal beweisen, dass es dein Konto ist:<br/>Passwort ODER Code an die Konto-E-Mail"]
    E -->|nein| TAKE["⚠️ Übernahme mit Bereinigung<br/>verknüpfen, Passwort löschen,<br/>alle Sessions beenden, Nutzer informieren"]
    LINK -->|bewiesen| LINKED["✅ Verknüpfen + anmelden<br/>+ Info-Mail „Google wurde verknüpft“"]
```

### 3.2 Warum nicht einfach automatisch über die E-Mail verknüpfen?

> [!CAUTION]
> **Angriff 1, unbestätigte Anbieter-E-Mail:** Der Angreifer legt bei einem Anbieter, der E-Mails nicht verlässlich bestätigt, ein Konto mit **deiner** Adresse an und meldet sich damit bei uns an. Wird automatisch über die E-Mail verknüpft, ist er in deinem Konto, mit deinen Bestellungen und Adressen.
> **Abwehr:** Unbestätigte E-Mails führen **nie** zu einer Verknüpfung (Zweig „nein“ bei C). Das Backend meldet für Microsoft, Facebook und Amazon bewusst `email_verified: false`.

> [!CAUTION]
> **Angriff 2, Pre-Hijacking:** Der Angreifer registriert im alten System ein Konto mit **deiner** E-Mail und **seinem** Passwort, ohne die E-Mail zu bestätigen. Später meldest du dich mit Google an. Würde das Backend einfach verknüpfen, nutzt du das Konto, aber der Angreifer kommt mit seinem Passwort weiterhin hinein und liest alles mit.
> **Abwehr:** Ein Konto mit **unbestätigter** E-Mail gilt als nicht vertrauenswürdig (Zweig E → „Übernahme mit Bereinigung“). Beim Verknüpfen wird das alte Passwort gelöscht, alle Sessions werden beendet, und der Nutzer wird gebeten, Profil und Adressen zu prüfen.

> [!CAUTION]
> **Angriff 3, veraltete Bestätigung:** Auch eine vom Anbieter bestätigte E-Mail kann veraltet sein, etwa wenn eine Firmen-Domain ausgelaufen ist und neu registriert wurde, oder wenn die Adresse beim Mailanbieter neu vergeben wurde. Deshalb verlangt der Standardweg (Zweig „ja“ bei E) einen **zusätzlichen Beweis** gegenüber dem bestehenden Konto: das Passwort oder einen Code an die Konto-E-Mail.

**Optionaler Komfortmodus:** Automatisch verknüpfen ohne zusätzlichen Beweis nur, wenn **alle** Bedingungen erfüllt sind:

1. Der Anbieter ist für die Domain der E-Mail **autoritativ**: Google für `@gmail.com` bzw. Google Workspace mit passendem `hd`-Claim, Microsoft für Entra-ID-Konten der eigenen Firma, Apple für `@icloud.com`.
2. Die E-Mail des bestehenden Kontos ist bestätigt.
3. Der Nutzer erhält sofort eine Info-Mail mit dem Link „Warst du das nicht?“.

Aus Sicherheitssicht ist das schwächer, aus Sicht der Nutzer bequemer. Diese Abwägung entscheidet das Produktteam und dokumentiert sie.

### 3.3 Ablauf „Verknüpfung erforderlich“

```mermaid
sequenceDiagram
    autonumber
    actor U as Nutzer
    participant A as App
    participant S as Backend
    participant M as E-Mail-Versand

    U->>A: „Weiter mit Google“
    A->>S: POST /auth/social (Code, Verifier, nonce)
    S->>S: Identität verifiziert, (google, sub) unbekannt,<br/>E-Mail bestätigt = Konto mit bestätigter E-Mail vorhanden
    S-->>A: 409 link_required<br/>linkToken (10 min, einmalig), maskedEmail „a***@example.com“,<br/>methods: [password, email_code]
    A->>U: „Du hast schon ein Konto. Bestätige einmal,<br/>dass es deins ist.“
    alt Passwort bekannt
        U->>A: Passwort
        A->>S: POST /auth/link/password {linkToken, password}
    else Passwort vergessen
        A->>S: POST /auth/link/email-code/start {linkToken}
        S->>M: 6-stelliger Code an Konto-E-Mail
        U->>A: Code
        A->>S: POST /auth/link/email-code/verify {linkToken, code}
    end
    S->>S: user_identities anlegen,<br/>Audit: identity.linked
    S->>M: Info-Mail „Google wurde mit deinem Konto verknüpft“
    S-->>A: sessionToken + Profil
```

**Anforderungen an den `linkToken`:**

* zufällig (256 Bit) und serverseitig gespeichert, als Hash wie die Sessions,
* gebunden an `(provider, sub, user_id)`,
* **einmal verwendbar** und **10 Minuten** gültig,
* höchstens 5 Fehlversuche (Passwort oder Code), danach verfällt er.

> [!WARNING]
> **Nutzer-Enumeration:** Die Antwort `link_required` verrät, dass zu einer E-Mail ein Konto existiert. Das ist vertretbar, weil der Anfragende gerade per Anbieter nachgewiesen hat, dass ihm diese E-Mail gehört. Bei **unbestätigter** E-Mail darf diese Antwort deshalb nie kommen (Zweig C). Zeige die E-Mail nur maskiert.

### 3.4 Verknüpfen im eingeloggten Zustand (der sicherste Weg)

Ein Nutzer, der sich bereits mit Passwort angemeldet hat, verknüpft unter *Einstellungen → Anmeldemethoden → Mit Google verbinden*.

* `POST /me/identities` mit Session-Token und derselben Social-Anfrage wie bei `/auth/social`.
* **Erneute Authentifizierung**, wenn der letzte Login älter als 10 Minuten ist (Passwort erneut abfragen). Sonst könnte jemand an einem fremden, entsperrten Gerät sein eigenes Google-Konto anhängen.
* Ist `(provider, sub)` bereits mit einem **anderen** Nutzer verknüpft, wird die Anfrage **abgelehnt**, nie stillschweigend umgehängt. Der Nutzer erhält dann die Meldung „Dieses Google-Konto gehört zu einem anderen Konto“.

In Phase 2 bietet die App nach einem erfolgreichen Passwort-Login **einmalig** an: „Nächstes Mal schneller mit Google/Apple anmelden?“. Wer ablehnt, wird frühestens nach 30 Tagen erneut gefragt.

---

## 4. Die Passwort-Hashes

### 4.1 Sofort in Phase 0: Hashes prüfen und härten

| Vorhandener Algorithmus | Bewertung | Maßnahme |
|---|---|---|
| Argon2id, scrypt, bcrypt (Kosten ≥ 10), PBKDF2 (≥ 600.000 Iterationen) | in Ordnung | beibehalten |
| bcrypt mit niedrigen Kosten, PBKDF2 mit wenigen Iterationen | schwach | beim nächsten Login neu hashen |
| MD5, SHA-1, SHA-256 ohne Salt oder mit einer Runde | **gefährlich** | **sofort** einpacken (siehe unten) |

> [!CAUTION]
> **Schnelle Hashes (MD5/SHA) sind praktisch Klartext**, wenn die Datenbank abfließt. Warte nicht auf den nächsten Login der Nutzer. Packe **alle** alten Hashes sofort offline ein, etwa so:
> `neuer_hash = argon2id(alter_hash)` mit `password_algo = 'argon2id(legacy-sha1)'`.
> Beim Login rechnest du `argon2id(sha1(eingabe))` und speicherst danach `argon2id(eingabe)` direkt.
> Empfohlene Parameter laut OWASP: Argon2id mit m = 19 MiB, t = 2, p = 1.

### 4.2 Passwörter abbauen

* **Phase 2:** Der Nutzer kann sein Passwort selbst entfernen (`DELETE /me/password`). Das geht nur, wenn mindestens eine andere Login-Methode verknüpft ist, und nur nach erneuter Authentifizierung. Danach werden alle anderen Sessions beendet, und der Nutzer erhält eine Info-Mail.
* **Phase 3:** Für alle Nutzer mit verknüpfter Identität wird `password_hash = NULL` gesetzt. Nutzer **ohne** Social-Konto melden sich ab dann mit Code per E-Mail oder mit einem Passkey an. Kündige diese Umstellung **mindestens 30 Tage vorher** per E-Mail an.
* **Danach:** Lösche die Hashes endgültig, auch aus Backups gemäß deren Aufbewahrungsfrist. Das folgt der Datenminimierung nach DSGVO Art. 5 und reduziert den Schaden bei einem Datenleck.

> [!CAUTION]
> **Niemand darf ohne Login-Methode dastehen.** Jede Aktion, die eine Methode entfernt (Passwort löschen, Identität trennen), prüft vorher serverseitig: Bleibt mindestens eine andere funktionierende Methode? Andernfalls wird sie abgelehnt.

---

## 5. Kontowiederherstellung und Sonderfälle

| Situation | Lösung |
|---|---|
| Google- oder Apple-Konto des Nutzers gelöscht oder gesperrt | Fallback: Code an die bestätigte Konto-E-Mail, danach neue Methode verknüpfen. Empfiehl Nutzern, **zwei** Methoden zu verknüpfen. |
| Apple „E-Mail-Adresse verbergen“ (Relay-Adresse) | Die Relay-Adresse passt nie zur alten E-Mail, daher gibt es keinen automatischen Treffer. Der Nutzer verknüpft im eingeloggten Zustand (3.4) oder über „Schon ein Konto? Mit Passwort anmelden“. |
| Apple: Nutzer widerruft die App bzw. löscht sein Apple-Konto | Werte Apples Server-to-Server-Benachrichtigungen aus (`consent-revoked`, `account-delete`, `email-disabled`). Entferne dann die Identität, und behalte das Konto, wenn eine andere Methode existiert. |
| E-Mail beim Anbieter geändert | Egal, denn der Schlüssel ist `sub`. Biete optional an, die Kontakt-E-Mail anzupassen. |
| Nutzer hat versehentlich ein **zweites** Konto per Social Login angelegt | Zusammenführen nur als Support-Vorgang mit Beweis für **beide** Konten (beide Logins in einer Sitzung). Nie auf Zuruf. |
| Support-Anfrage „Ich komme nicht mehr in mein Konto“ | Klarer Prozess mit Identitätsnachweis, etwa Code an die Konto-E-Mail und Bestelldaten. |

> [!CAUTION]
> **Social Engineering beim Support** ist der häufigste Weg, Schutzmaßnahmen zu umgehen. Support-Mitarbeitende dürfen **niemals** auf telefonischen oder schriftlichen Zuruf eine E-Mail ändern, eine Identität verknüpfen oder ein Passwort entfernen. Solche Aktionen gehen nur über dokumentierte Prüfschritte und erscheinen im Audit-Log.

---

## 6. API-Änderungen im Backend

| Endpunkt | Neu/geändert | Zweck |
|---|---|---|
| `POST /auth/password/login` | bestehend | bleibt bis Phase 3 und erhält Rate-Limit und Sperre bei Fehlversuchen |
| `POST /auth/social` | geändert | zusätzlich `409 link_required` gemäß Entscheidungsbaum 3.1 |
| `POST /auth/link/password` | neu | `{linkToken, password}` → Session |
| `POST /auth/link/email-code/start` / `…/verify` | neu | Code an die Konto-E-Mail (6 Ziffern, 10 min, max. 5 Versuche) |
| `GET /me/identities` | neu | verknüpfte Methoden anzeigen |
| `POST /me/identities` | neu | Verknüpfen im eingeloggten Zustand (mit erneuter Authentifizierung) |
| `DELETE /me/identities/{id}` | neu | Trennen, nur wenn eine andere Methode bleibt |
| `DELETE /me/password` | neu | Passwort entfernen (Phase 2) |
| `POST /auth/email-code/login` | neu (Phase 3) | Fallback-Login ohne Passwort |
| `POST /apple/notifications` | neu | Server-to-Server-Ereignisse von Apple |

**Neue Audit-Ereignisse** (wie `login.success` mit Zeitstempel, IP und Request-ID): `login.password`, `identity.link_required`, `identity.linked`, `identity.link_failed`, `identity.unlinked`, `account.takeover_cleanup`, `password.removed`, `password.rehashed`, `email_code.sent`.

> [!CAUTION]
> **Passwörter nie loggen.** Der Logger des Backends schwärzt das Feld `password` automatisch, aber nur, wenn es als Feld übergeben wird. Logge Request-Bodies von Passwort-Endpunkten **nie** als Text, auch nicht bei `trace`. Vergleiche Passwörter und Codes in konstanter Zeit.

**Konkret in diesem Repository:**

* **Backend:** `InMemoryUserStore` ersetzen durch einen Store für die Tabellen `users` und `user_identities`. Ein neuer `IdentityResolver` setzt den Entscheidungsbaum 3.1 um und wird in `AuthRoutes._signIn` vor `users.upsert` aufgerufen. Die neuen Routen bekommen dasselbe Rate-Limit wie `/auth/*`.
* **Paket `social_login`:** Der `BackendTokenExchanger` behandelt derzeit jede Antwort außerhalb von 2xx als Fehler. Für `409 link_required` braucht er eine eigene Ausnahme (z. B. `AccountLinkRequired` mit `linkToken`, `maskedEmail` und `methods`), damit die App den Dialog zeigen kann.
* **App:** Ein Bildschirm „Konto bestätigen“ (Passwort oder Code), ein Bildschirm „Anmeldemethoden“ in den Einstellungen und ein Hinweis-Dialog zum Verknüpfen nach einem Passwort-Login.

---

## 7. Nutzerkommunikation

| Zeitpunkt | Kanal | Inhalt |
|---|---|---|
| Start von Phase 1 | In-App-Hinweis | „Jetzt auch mit Google und Apple anmelden. Dein Konto und deine Bestellungen bleiben erhalten.“ |
| Nach jeder Verknüpfung | **E-Mail** (Pflicht) | „Google wurde mit deinem Konto verknüpft, am {Datum} von {Gerät/Ort}. Warst du das nicht? → Link zum Sperren“ |
| Passwort entfernt | E-Mail | Bestätigung mit Sperr-Link |
| 30 Tage vor Phase 3 | E-Mail an alle ohne verknüpfte Methode | „Ab {Datum} meldest du dich mit Google/Apple oder einem Code per E-Mail an.“ |
| Übernahme mit Bereinigung (3.2) | E-Mail + In-App | „Wir haben ein altes, unbestätigtes Passwort entfernt. Bitte prüfe deine Adressen.“ |

Aktualisiere außerdem die **Datenschutzerklärung**: neue Empfänger (die Login-Anbieter), welche Daten von dort kommen, das Audit-Log der Anmeldungen und die Aufbewahrungsfristen.

---

## 8. Rollout, Kennzahlen und Rückweg

```mermaid
flowchart LR
    F1["Feature-Flag<br/>intern / Beta"] --> F2["10 % der Nutzer"] --> F3["100 %"]
    F3 --> M{"Kennzahlen ok?<br/>2–3 Monate"}
    M -->|ja| P2["Phase 2"]
    M -->|nein| FIX["Ursachen beheben"] --> F3
```

**Kennzahlen:**

* Anteil der Logins per Social Login,
* Anteil der Konten mit mindestens einer verknüpften Identität bzw. mit zwei oder mehr,
* Abbruchrate bei `link_required`,
* Zahl der Fälle „Übernahme mit Bereinigung“ (ein Anstieg deutet auf einen Angriff hin),
* Support-Tickets „komme nicht in mein Konto“,
* Fehlerquote pro Anbieter (`login.failure` nach `reason`).

**Rückweg:**

* In Phase 1 und 2 schaltet ein Feature-Flag die Social Logins ab. Passwörter funktionieren dann weiter, Verknüpfungen bleiben bestehen.
* Phase 3 ist **nicht umkehrbar**, wenn die Hashes gelöscht sind. Starte sie erst nach stabiler Phase 2 und mit funktionierendem Fallback-Login.
* Lege vor jeder Schema-Änderung ein **Backup** an und probe die Rücksicherung.

> [!WARNING]
> **Migrationsskripte nie direkt auf der Produktionsdatenbank entwickeln.** Teste sie zuerst auf einer anonymisierten Kopie und führe sie dann in einer Transaktion mit Backup aus. Das Einpacken der Hashes (4.1) betrifft jede Zeile der Nutzertabelle.

---

## 9. Testfälle (Auszug)

**Login und Verknüpfung**
- [ ] Bekannte `(provider, sub)` meldet den richtigen Nutzer an, auch wenn sich die E-Mail beim Anbieter geändert hat.
- [ ] Unbestätigte Anbieter-E-Mail plus bestehendes Konto mit gleicher E-Mail führt zu **keiner** Verknüpfung und **keinem** Hinweis auf das bestehende Konto.
- [ ] Bestätigte Anbieter-E-Mail plus Konto mit bestätigter E-Mail führt zu `link_required`. Ohne Passwort oder Code wird nicht verknüpft.
- [ ] Bestätigte Anbieter-E-Mail plus Konto mit **unbestätigter** E-Mail: Das alte Passwort ist danach ungültig, alte Sessions sind beendet (Pre-Hijacking).

**linkToken**
- [ ] Ein `linkToken` funktioniert genau einmal, verfällt nach 10 Minuten, nach 5 Fehlversuchen und für eine andere `(provider, sub)`.

**Konsistenz und Aussperren**
- [ ] `(provider, sub)` an Nutzer A verknüpft: Ein Verknüpfen-Versuch durch Nutzer B wird abgelehnt.
- [ ] Gleichzeitige Verknüpfung derselben Identität: Durch den Unique-Constraint gewinnt genau eine Anfrage.
- [ ] Die letzte Login-Methode kann nicht entfernt werden.
- [ ] Nach dem Entfernen des Passworts sind alle anderen Sessions beendet, und es geht eine Info-Mail raus.

**Hashes**
- [ ] Eingepackte Legacy-Hashes lassen sich prüfen und werden beim Login auf Argon2id umgestellt.

**Logs**
- [ ] Im Log (auch bei `trace`) erscheint kein Passwort, kein Code und kein `linkToken`.

---

## 10. Grobe Aufwandsschätzung

Die Werte sind Richtwerte für ein kleines Team und hängen stark vom Altsystem ab.

| Paket | Aufwand |
|---|---|
| Hashes prüfen und einpacken, Rehash beim Login | 2–4 Tage |
| Datenmodell und Migration, Store-Implementierung | 3–5 Tage |
| `IdentityResolver`, Link-Endpunkte, E-Mail-Codes, Audit-Ereignisse | 5–8 Tage |
| App: Bestätigungs-Dialog, Anmeldemethoden, Verknüpfungsangebot | 4–6 Tage |
| Info-Mails, Datenschutzerklärung, Support-Prozess | 2–4 Tage |
| Tests (inklusive der Sicherheitsfälle aus Abschnitt 9) | 3–5 Tage |
| Phase 3: Fallback-Login (E-Mail-Code/Passkey), Abschaltung | 4–8 Tage |
