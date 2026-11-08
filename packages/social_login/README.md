# social_login

Gekapseltes, sicherheitsorientiertes Social-Login-Modul für Flutter (Android, iOS, macOS).

> [!CAUTION]
> Gefahren und die Checkliste vor dem Livegang stehen gesammelt in [docs/sicherheit.md](../../docs/sicherheit.md). Der native Code (Kotlin/Swift) wurde noch nicht auf echten Geräten gebaut, siehe [docs/bekannte-grenzen.md](../../docs/bekannte-grenzen.md).

| Anbieter | Klasse | Protokoll | Direkt-Austausch ohne Backend |
|---|---|---|---|
| Apple | `AppleProvider` | Nativ (iOS/macOS) bzw. OIDC-Web-Flow | nur Identität (nativ), sonst ✗ |
| Google | `GoogleProvider` | OIDC | ✓ |
| Microsoft (Entra ID / MSA) | `MicrosoftProvider` | OIDC | ✓ |
| Facebook | `FacebookProvider` | OAuth 2.0 | ✗ (App-Secret) |
| Amazon | `AmazonProvider` | OAuth 2.0 | ✗ |
| GitHub | `GitHubProvider` | OAuth 2.0 | ✗ (Client-Secret) |
| LinkedIn | `LinkedInProvider` | OIDC | ✗ (Client-Secret) |
| X (Twitter) | `XProvider` | OAuth 2.0 | ✓ |
| Beliebige OIDC-Anbieter (Keycloak, Auth0, Okta, Zitadel, Yahoo, LINE, Kakao …) | `GenericOidcProvider` | OIDC | konfigurierbar |
| Beliebige OAuth-2.0-Anbieter (Discord, Slack, Twitch, Spotify …) | `OAuthProvider` | OAuth 2.0 | konfigurierbar |

## Abhängigkeiten

Bewusst minimal:

* `http`, `crypto`: vom Dart-Team gepflegt.
* `flutter_secure_storage`: der De-facto-Standard für Keychain und Keystore. Wird nur von `SecureSessionStore` genutzt.
* Android: `androidx.browser` (Jetpack Custom Tabs).
* iOS/macOS: nur Systemframeworks (`AuthenticationServices`).

Es werden **keine** Hersteller-SDKs (Facebook SDK, Google Sign-In, MSAL, LWA …) eingebunden. Diese SDKs bringen viel Code, Tracking und Berechtigungen mit.

## Integration in eine bestehende App

### 1. Abhängigkeit

```yaml
dependencies:
  social_login:
    path: packages/social_login   # oder git:
```

### 2. Konfigurieren und verwenden

```dart
import 'package:social_login/social_login.dart';

final socialLogin = SocialLogin(
  providers: [
    AppleProvider(bundleId: 'com.example.app'),
    GoogleProvider(
      clientId: '1234-abc.apps.googleusercontent.com',
      redirectUri: Uri.parse('com.googleusercontent.apps.1234-abc:/oauth2redirect'),
    ),
    MicrosoftProvider(
      clientId: '00000000-0000-0000-0000-000000000000',
      redirectUri: Uri.parse('com.example.app:/microsoft'),
    ),
  ],
  // Empfohlen: das eigene Backend löst den Code ein und vergibt eine eigene Session.
  exchanger: BackendTokenExchanger(
    endpoint: Uri.parse('https://api.example.com/auth/social'),
    headers: () async => {'x-app-check': await appCheckToken()}, // optional
  ),
);

try {
  final result = await socialLogin.signIn('google');
  final sessionToken = result.session?['sessionToken'];   // vom eigenen Backend
} on SocialLoginException catch (e) {
  if (e.isCancellation) return;          // Nutzer hat abgebrochen
  log('$e');                             // enthält nie Tokens/Codes
}
```

Die öffentliche API besteht aus `SocialLogin`, den Provider-Klassen, `TokenExchanger` und `SocialLoginException`. Mehr muss die App nicht kennen. Eigene Anbieter implementieren `SocialProvider` oder erweitern `OAuthProvider`.

### 3. Plattform-Setup

**Android**: In `android/app/build.gradle.kts`:

```kotlin
defaultConfig {
    manifestPlaceholders["socialLoginRedirectScheme"] = "com.example.app"
}
```

Für weitere Schemes (z. B. das Google-Schema) oder verifizierte App Links fügst du im App-Manifest einen weiteren `intent-filter` für `com.example.social_login.RedirectReceiverActivity` hinzu (Beispiel in `app/android/app/src/main/AndroidManifest.xml`). Empfohlen sind außerdem `android:allowBackup="false"` und `usesCleartextTraffic="false"`.

**iOS / macOS**: Für Custom Schemes ist keine `Info.plist`-Änderung nötig, weil `ASWebAuthenticationSession` den Callback selbst abfängt. Für Sign in with Apple fügst du in Xcode unter *Signing & Capabilities* die Capability **Sign in with Apple** hinzu. Unter macOS braucht die App zusätzlich das Entitlement `com.apple.security.network.client`. HTTPS-Callbacks (Universal Links) funktionieren ab iOS 17.4 und macOS 14.4 und benötigen Associated Domains.

## Profildaten: was welcher Anbieter liefert

`SocialAuthResult.user` (`SocialUser`) enthält, was verfügbar ist: `givenName`, `familyName`, `email` plus `emailVerified`, `phoneNumber` plus `phoneNumberVerified` sowie `address` (`SocialAddress`, OIDC §5.1.1). Die Daten stammen aus den validierten ID-Token-Claims und/oder aus dem `user`-Objekt deiner Backend-Antwort. Bei Konflikten gewinnt das Backend.

| Anbieter | Vor- und Nachname | E-Mail | Telefon | Adresse |
|---|---|---|---|---|
| Apple | ✓ (nur beim **ersten** Login) | ✓ (oft `@privaterelay.appleid.com`) | ✗ | ✗ |
| Google | ✓ | ✓, verifiziert | nur Backend über People API¹ | nur Backend über People API¹ |
| Microsoft | ✓ | ✓, aber **nicht** als verifiziert gekennzeichnet | Graph `mobilePhone` (meist nur Geschäftskonten) | ✗ |
| Facebook | ✓ (Backend über Graph API) | ✓, falls hinterlegt | ✗ | ✗ |
| Amazon | ein Namensfeld | ✓ | ✗ | nur PLZ (Scope `postal_code`) |
| GitHub | ein Namensfeld | über `/user/emails` (mit `verified`) | ✗ | ✗ |
| LinkedIn | ✓ | ✓ | ✗ | ✗ |
| X | ein Namensfeld | nur mit Zusatzfreigabe | ✗ | ✗ |
| Generisches OIDC | ✓ | ✓ | Scope `phone` | Scope `address` |

¹ Die Scopes `user.phonenumbers.read` und `user.addresses.read` sind bei Google „sensitive scopes“. Sie erfordern eine Verifizierung der App durch Google und machen den Zustimmungsbildschirm abschreckender.

**Konsequenz:** Telefonnummer und Lieferadresse liefert praktisch kein Anbieter zuverlässig. Die App behandelt Anbieterdaten deshalb nur als **Vorbelegung**, die der Nutzer bestätigt oder ergänzt (siehe Demo-App). Wenn dein Backend Profildaten über Anbieter-APIs ermittelt, gibt es sie so zurück:

```json
{
  "sessionToken": "…",
  "user": {
    "sub": "…", "given_name": "…", "family_name": "…",
    "email": "…", "email_verified": true,
    "phone_number": "+491711234567", "phone_number_verified": false,
    "address": { "street_address": "…", "postal_code": "…", "locality": "…", "country": "DE" }
  }
}
```

Alle Werte werden defensiv geparst: falsche Typen, leere Werte und zu lange Werte (über 512 Zeichen) werden verworfen, Bild-URLs nur über HTTPS akzeptiert.

## Sicherheitsmodell

### Was das Paket erzwingt

* **Authorization Code Flow + PKCE (S256)** für jeden Anbieter (RFC 7636, RFC 9700). `plain` und der Implicit Flow werden nicht unterstützt.
* **Nur der Systembrowser** (RFC 8252): `ASWebAuthenticationSession` bzw. Custom Tabs, nie ein WebView. Die App kann dadurch keine Passwörter mitlesen, und die Nutzer sehen die echte URL.
* **`state`** mit 256 Bit aus `Random.secure()`. Er wird vor allem anderen geprüft, auch vor Fehlerantworten, und mit einem Vergleich in konstanter Zeit.
* **`nonce`** für jeden OIDC-Flow. Der Wert wird gegen das ID-Token geprüft.
* **Strikte Redirect-Prüfung**: Schema, Host, Port und Pfad müssen exakt passen. Doppelte Parameter werden abgelehnt (Parameter Pollution). Zu lange Werte werden abgelehnt.
* **RFC 9207 `iss`-Parameter**: Schutz gegen Mix-Up-Angriffe.
* **Validierung der ID-Token-Claims** (OIDC Core §3.1.3.7): `iss`, `aud`, `azp`, `exp`, `iat` (auch maximales Alter), `nonce` und `sub`. Tokens mit `alg: none` werden abgelehnt. Bei Google wird mit `hostedDomain` der `hd`-Claim geprüft. Bei Microsoft wird der Issuer pro Tenant geprüft, auch mandantenfähig über `tid`.
* **Konfigurationsprüfung beim Start**: Endpunkte nur über HTTPS. Redirect-URIs nur über HTTPS oder mit Reverse-Domain-Schema (RFC 8252 §7.1). Reservierte Parameter wie `state` oder `redirect_uri` lassen sich nicht überschreiben.
* **HTTP**: Redirects werden bei POST nie gefolgt. Es gibt Timeouts und eine Grenze für die Antwortgröße (64 KB). `token_type` muss `Bearer` sein.
* **Kein Leaken**: Alle Modelle schwärzen Secrets in `toString()`. Fehlermeldungen enthalten keine Codes, Tokens oder URLs. Fehlercodes des Providers werden auf `[A-Za-z0-9_.-]` gefiltert, `error_description` wird verworfen.
* **Nur ein Flow gleichzeitig**, sowohl in Dart als auch nativ.
* **Keine Client-Secrets in der App.** Anbieter, die ein Secret brauchen, verweigern den `DirectTokenExchanger`.
* **`SecureSessionStore`**: Keychain mit `first_unlock_this_device` (keine iCloud-Synchronisierung) bzw. Speicher, der mit einem Android-Keystore-Schlüssel verschlüsselt ist.

### Was dein Backend tun MUSS

> [!CAUTION]
> Ohne diese Prüfungen im Backend ist der Login **nicht sicher**. Das mitgelieferte Backend in [`backend/`](../../backend/README.md) setzt sie alle um.

Das ID-Token wird auf dem Gerät **nicht** kryptografisch verifiziert. Clientseitige Kryptografie mit JWKS-Abruf wäre zusätzlicher Code, der Sicherheit nur vortäuscht, denn ein kompromittiertes Gerät kann jede Prüfung umgehen. Die Vertrauensentscheidung fällt deshalb im Backend:

1. Den Code **selbst** beim Provider einlösen, mit `code_verifier`, exakt derselben `redirect_uri` und gegebenenfalls dem Client-Secret. Bei Apple ist das Client-Secret ein JWT, das mit dem `.p8`-Schlüssel signiert wird.
2. **Die Signatur des ID-Tokens** gegen die JWKS des Providers prüfen. Nutze eine etablierte Bibliothek und erlaube Algorithmen nur per Allowlist (z. B. `RS256`/`ES256`).
3. `iss`, `aud` (deine Client-ID), `exp` und `iat` prüfen. Außerdem muss `nonce` dem `nonce` aus der Anfrage entsprechen.
4. Bei Anbietern ohne OIDC (Facebook, Amazon, GitHub, X) das Access-Token gegen die API des Providers prüfen und dabei sicherstellen, dass das Token für **deine** App ausgestellt wurde. Bei Facebook geht das über `GET /debug_token` und die Prüfung von `app_id`, bei Amazon über `/auth/o2/tokeninfo` und die Prüfung von `aud`.
5. Nutzer über `(provider, sub)` identifizieren, **nie über die E-Mail-Adresse**. Konten nur automatisch verknüpfen, wenn `email_verified == true` ist und der Provider für die Domain autoritativ ist. Sonst drohen Account-Takeovers.
6. Eine eigene, kurzlebige Session ausgeben (Refresh-Rotation, serverseitiger Widerruf). Provider-Tokens möglichst nicht an die App zurückgeben.
7. Optional: App Attest, Play Integrity oder Firebase App Check über `headers` prüfen und den Endpunkt mit einem Rate Limit versehen.

Anfrage vom `BackendTokenExchanger` (JSON-`POST`):

```json
{
  "provider": "google",
  "clientId": "…",
  "code": "…",
  "codeVerifier": "…",
  "redirectUri": "com.googleusercontent.apps.…:/oauth2redirect",
  "nonce": "…",
  "idToken": "…",
  "user": { "givenName": "…", "familyName": "…", "email": "…" }
}
```

`idToken` und `user` kommen nur bei Sign in with Apple. Apple liefert den Namen ausschließlich beim **ersten** Login und nur an den Client, darum muss das Backend ihn sofort speichern. Alle `user`-Daten sind unverifizierte Eingaben.

### HTTPS-Bridge (Facebook, Amazon, LinkedIn, Apple auf Android)

Einige Anbieter akzeptieren nur HTTPS-Redirects. Apple sendet die Antwort im Web-Flow zudem per `form_post`. Dafür gibt es zwei Lösungen:

* **Universal Link / App Link** als `redirectUri`. Das ist die sicherste Variante, weil das Betriebssystem die Domain verifiziert. Auf iOS funktioniert das ab 17.4.
* **Bridge-Endpunkt** im Backend, z. B. `https://api.example.com/auth/bridge/facebook`. Er leitet `code`, `state`, `iss` und bei Apple `user` **unverändert** per `302` an die `callbackUri` der App weiter (z. B. `com.example.app:/facebook?code=…&state=…`). Die Bridge selbst löst nichts ein. Sie validiert die Parameter nur syntaktisch und setzt `Cache-Control: no-store` sowie `Referrer-Policy: no-referrer`. Auf Android sollte die Bridge für Apple eine `intent://…#Intent;scheme=com.example.app;package=com.example.app;end`-URL nutzen, weil Chrome Weiterleitungen auf Custom Schemes nach einem POST sonst blockieren kann.

### Hinweise zu einzelnen Anbietern

* **Google auf Android**: Google lässt Custom Schemes für Android-Clients nicht mehr zu. Für Android gibt es zwei Möglichkeiten: Entweder du nutzt einen verifizierten App Link als Redirect zusammen mit einem Web-Client und dem `BackendTokenExchanger`, oder du bindest über einen eigenen `SocialProvider` den Credential Manager ein (`androidx.credentials` + `googleid`). Auf iOS und macOS nutzt du den iOS-Client-Typ mit der umgekehrten Client-ID als Schema.
* **Microsoft**: Lege die App als „Mobile and desktop application“ an. Für eine strikte Prüfung konfigurierst du den Tenant als GUID statt als Domain.
* **Apple**: Wenn du nur iOS und macOS unterstützt, reicht `bundleId`. Für Android brauchst du zusätzlich `serviceId`, `webRedirectUri` (die Bridge) und `webCallbackUri`.
* **X**: Lege die App als „Native App“ (Public Client) an. Ein ID-Token gibt es nicht. Die Identität ermittelst du über `GET /2/users/me`.
* **`preferEphemeralSession: true`** teilt unter iOS und macOS keine Cookies mit Safari. Das ist privater, dafür müssen sich Nutzer jedes Mal neu anmelden.

### Bewusst nicht enthalten

* Kein WebView, kein Implicit oder Hybrid Flow, kein Resource Owner Password Grant.
* Kein Laden der OIDC-Discovery zur Laufzeit. Die Endpunkte sind fest konfiguriert, damit eine manipulierte Discovery-Antwort nichts umleiten kann.
* Kein Loopback-Redirect und kein Desktop-Support für Windows/Linux. Über einen eigenen `NativeBridge` ließe sich das ergänzen.
* Kein Refresh-Token-Handling in der App. Dafür ist die Backend-Session zuständig.

## Tests

```bash
flutter test
```

Die Tests decken PKCE, State/CSRF, Parameter Pollution, Mix-Up (RFC 9207), Redirect-Manipulation, ID-Token-Claims (Issuer, Audience, Ablauf, Nonce, `alg: none`), Microsoft-Tenants, Sign in with Apple (nativ und Web), beide Exchanger und die Fassade ab.
