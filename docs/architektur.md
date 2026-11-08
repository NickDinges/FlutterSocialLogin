# Architektur

Wie die Teile zusammenspielen: App, Paket `social_login`, Backend, nginx und die Login-Anbieter. Die Diagramme sind in Mermaid geschrieben und werden auf GitHub direkt dargestellt.

## Überblick

```mermaid
flowchart TB
    subgraph Geraet["📱 Gerät (nicht vertrauenswürdig)"]
        direction LR
        UI["Demo-App<br/>Login, Profil, Einwilligungen"] --> PKG["Paket social_login<br/>PKCE, state, nonce, Prüfungen"]
        PKG --> NATIVE["Systembrowser oder<br/>Apple-Anmeldefenster"]
        UI --> STORE[("Sicherer Speicher<br/>Keychain / Keystore")]
    end

    subgraph Anbieter["🔑 Login-Anbieter"]
        IDP["Google, Apple, Microsoft, Facebook,<br/>Amazon, GitHub, LinkedIn, X"]
    end

    subgraph Server["🖥️ Dein Server"]
        direction LR
        NGINX["nginx<br/>TLS mit Let's Encrypt"] --> BE["Backend (Dart)<br/>Code einlösen, Signatur prüfen,<br/>Session ausstellen<br/>🔒 Secrets nur hier"]
        BE --> AUDIT[("Audit-Log<br/>wer, wann, woher")]
    end

    NATIVE <-->|"① Anmeldung des Nutzers"| IDP
    PKG -->|"② HTTPS: Code + PKCE-Verifier"| NGINX
    BE <-->|"③ Code einlösen,<br/>Schlüssel prüfen, Profil"| IDP
```

| Teil | Ort | Aufgabe |
|---|---|---|
| `packages/social_login` | Flutter-Paket | Startet den Login im Systembrowser bzw. nativ bei Apple. Erzeugt und prüft `state`, `nonce` und PKCE. Liefert einen einmal nutzbaren Code an den Exchanger |
| `app/` | Demo-App | Login-Buttons, Profil vervollständigen, Opt-in-Dialoge, Profilseite. Zeigt, wie man das Paket einbindet |
| `backend/` | Dart-Server | Löst den Code beim Anbieter ein, prüft die Identität kryptografisch, stellt eine eigene Session aus und schreibt das Audit-Log |
| nginx | vor dem Backend | TLS mit einem Let's-Encrypt-Zertifikat, Rate-Limit, korrekte Client-IP |

## Ablauf 1: Login im Browser (z. B. Google, Microsoft, GitHub)

```mermaid
sequenceDiagram
    autonumber
    actor U as Nutzer
    participant A as App (social_login)
    participant B as Systembrowser
    participant G as Anbieter (z. B. Google)
    participant S as Backend

    U->>A: tippt „Weiter mit Google“
    A->>A: erzeugt state, nonce, PKCE-Verifier<br/>(zufällig, nur im Speicher)
    A->>B: öffnet Login-URL mit state, nonce,<br/>code_challenge = SHA256(Verifier)
    B->>G: Nutzer meldet sich an und stimmt zu
    G-->>B: Weiterleitung an App-Schema<br/>?code=…&state=…
    B-->>A: Callback-URL
    A->>A: prüft Ziel-URL, state, iss,<br/>doppelte Parameter
    A->>S: POST /auth/social<br/>code + Verifier + nonce + redirect_uri
    S->>S: prüft Client-ID und redirect_uri<br/>gegen Allowlist
    S->>G: Code einlösen (mit Verifier)
    G-->>S: ID-Token (signiert)
    S->>G: Signaturschlüssel (JWKS, gecacht)
    S->>S: prüft Signatur, iss, aud, exp, nonce
    S->>S: Nutzer anlegen oder finden, Session erzeugen,<br/>Audit-Log schreiben
    S-->>A: sessionToken + Profil
    A->>U: Profil vervollständigen bzw. anzeigen
```

**Warum so umständlich?**

* `state` verhindert, dass ein Angreifer dir seinen Login unterschiebt (CSRF).
* PKCE sorgt dafür, dass ein abgefangener Code wertlos ist: Ohne den Verifier, der nie das Gerät verlässt, außer zu deinem Backend, lässt er sich nicht einlösen.
* `nonce` bindet das ID-Token an genau diesen Login (kein Replay).
* Die Signaturprüfung im Backend stellt sicher, dass das Token wirklich vom Anbieter stammt.

## Ablauf 2: Sign in with Apple (iPhone/Mac, nativ)

```mermaid
sequenceDiagram
    autonumber
    actor U as Nutzer
    participant A as App
    participant OS as iOS / macOS
    participant S as Backend
    participant AP as Apple

    U->>A: tippt „Weiter mit Apple“
    A->>OS: Anmeldefenster mit nonce + state
    OS-->>A: identityToken (JWT), authorizationCode,<br/>Name/E-Mail (nur beim 1. Mal!)
    A->>A: prüft state, nonce, aud = Bundle-ID
    A->>S: POST /auth/social (idToken, code, nonce, Name)
    S->>AP: Signaturschlüssel (JWKS)
    S->>S: prüft Signatur + Claims des Geräte-Tokens
    S->>AP: Code einlösen mit Client-Secret<br/>(ES256-JWT aus deinem .p8-Schlüssel)
    AP-->>S: zweites ID-Token
    S->>S: sub beider Tokens gleich?
    S-->>A: sessionToken + Profil
```

> [!IMPORTANT]
> Apple liefert den Namen **nur beim allerersten Login**. Das Backend muss ihn sofort speichern. Geht er verloren, muss der Nutzer die App in seinen Apple-ID-Einstellungen entfernen und sich neu anmelden.

## Ablauf 3: Anbieter, die nur HTTPS-Rücksprünge erlauben (Facebook, Amazon, LinkedIn, Apple auf Android)

```mermaid
sequenceDiagram
    autonumber
    participant A as App
    participant B as Systembrowser
    participant P as Anbieter (z. B. Facebook)
    participant BR as Backend /auth/bridge/facebook
    participant S as Backend /auth/social

    A->>B: Login-URL, redirect_uri = https://api.…/auth/bridge/facebook
    B->>P: Anmeldung
    P-->>B: 302 → https://api.…/auth/bridge/facebook?code&state
    B->>BR: GET (bzw. POST bei Apple)
    BR-->>B: 302 → com.example.app:/facebook?code&state<br/>(Ziel fest konfiguriert, nie aus der Anfrage)
    B-->>A: Callback
    A->>A: prüft state
    A->>S: POST /auth/social (Code + Verifier)
    S->>P: Code einlösen mit App-Secret, Token prüfen (debug_token)
    S-->>A: sessionToken
```

Die Bridge löst **nichts** ein. Sie reicht nur `code`, `state`, `iss`, `error` und `user` weiter, und zwar an eine Adresse aus der Konfiguration. So kann sie nicht als offene Weiterleitung missbraucht werden.

## Vertrauensgrenzen

```mermaid
flowchart TB
    subgraph U["❌ Nicht vertrauenswürdig"]
        D["Gerät des Nutzers<br/>(kann gerootet / manipuliert sein)"]
        N["Netzwerk / WLAN"]
        R["Alles in Weiterleitungen<br/>und Request-Bodies"]
    end
    subgraph T["✅ Vertrauenswürdig"]
        BE["Backend<br/>trifft die Entscheidung"]
        IDP["Anbieter über TLS<br/>(Token-Endpunkt, JWKS)"]
        SEC["Secrets nur auf dem Server"]
    end
    D -->|"wird geprüft"| BE
    R -->|"wird geprüft"| BE
    IDP -->|"Signatur geprüft"| BE
    SEC --> BE
```

**Grundsatz:** Was vom Gerät kommt, wird vom Backend geprüft. Die Prüfungen in der App, also `state`, `nonce` und die Claims, sind nur eine zusätzliche Schutzschicht und ersetzen die Prüfung im Backend nicht.

## Profil und Einwilligungen nach dem Login

```mermaid
flowchart TD
    L["Login erfolgreich"] --> P{"Profil vollständig<br/>und Opt-ins gefragt?"}
    P -->|ja| PS["Profilseite<br/>alle Daten, Widerruf möglich"]
    P -->|nein| F["Formular Pflichtdaten<br/>Vorname, Nachname, E-Mail, Telefon<br/>vorbelegt vom Anbieter"]
    F --> A1{"Dialog: Lieferadresse speichern?<br/>Zweck erklärt"}
    A1 -->|"Adresse hinzufügen"| AF["Adressformular"] --> N1
    A1 -->|"Nicht jetzt"| N1{"Dialog: Versand-Updates<br/>☐ E-Mail ☐ SMS<br/>nichts vorausgewählt"}
    N1 --> S["Einwilligungen speichern<br/>Zweck, Ja/Nein, Zeitpunkt, Textversion"]
    S --> PS
    PS -->|"Widerruf Adresse"| DEL["Adresse sofort gelöscht"]
```

## Logging

```mermaid
flowchart LR
    REQ["Anfrage"] --> MW["Middleware<br/>Request-ID + Client-IP"]
    MW --> H["Handler / Anbieterprüfung"]
    H --> LOG["Log-Zeilen<br/>trace / debug / info / warn / error"]
    H --> AUD["Audit-Ereignis<br/>login.success / login.failure / logout"]
    LOG --> RED{"Formatter<br/>schwärzt Secrets,<br/>maskiert E-Mail"}
    RED --> OUT["stdout / Log-System"]
    AUD --> FILE[("audit.jsonl<br/>E-Mail + IP im Klartext")]
    AUD --> RED
```

Details zum Logging stehen in [backend/README.md](../backend/README.md#logging).

## Verzeichnisstruktur

```
packages/social_login/   Flutter-Plugin (Dart + Kotlin + Swift)
  lib/src/core/           Fassade SocialLogin, Modelle, Fehler
  lib/src/oauth/          PKCE, state, generischer OAuth-Provider
  lib/src/oidc/           ID-Token-Parsing und Claim-Prüfung
  lib/src/providers/      Google, Apple, Microsoft, Facebook, Amazon, GitHub, LinkedIn, X, OIDC
  lib/src/exchange/       BackendTokenExchanger, DirectTokenExchanger
  android/  darwin/       native Browser-Integration, Sign in with Apple
app/                      Demo-App
  lib/auth/               Konfiguration, AuthController
  lib/profile/            Profil, Einwilligungen, Validierung, Speicherung
  lib/ui/                 Screens und Dialoge
backend/                  Dart-Backend (shelf)
  lib/src/providers/      Prüfung pro Anbieter
  lib/src/jwt/            JWKS, RS256-Prüfung, Apple-Client-Secret (ES256)
  lib/src/logging/        Logger, Schwärzung, Audit-Log
  lib/src/http/           Middleware, Client-IP, protokollierender HTTP-Client
deploy/                   nginx, macOS (launchd), Linux (systemd), Skripte
docs/                     diese Dokumentation
```
