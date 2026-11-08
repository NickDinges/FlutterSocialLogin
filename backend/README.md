# social_login_backend

Dart-Backend (shelf) für das Flutter-Paket `social_login`. Es löst die Autorisierungscodes bei den Anbietern ein, prüft Identitäten kryptografisch, vergibt eigene Sessions und protokolliert jeden Login in einem Audit-Log.

```bash
cd backend
dart pub get
cp .env.example .env                       # Werte eintragen, nie committen
set -a && . ./.env && set +a
dart run bin/server.dart                   # oder: docker build -t social-login-backend .
```

Für den Betrieb mit HTTPS siehe **[docs/tls-setup.md](../docs/tls-setup.md)**: Let's Encrypt mit nginx auf macOS und Linux, Dienste, Log-Rotation. Gefahren stehen gesammelt in [docs/sicherheit.md](../docs/sicherheit.md).

> [!CAUTION]
> * Starte das Backend hinter nginx immer mit `HOST=127.0.0.1` und `TRUSTED_PROXIES=127.0.0.1,::1`.
> * Gib Secrets nur als Dateien (`*_FILE`) mit Rechten `600` an. Die Datei `.env` wird nie committet.
> * Nutzer und Sessions liegen derzeit **im Arbeitsspeicher** und sind nach einem Neustart verloren, siehe [docs/bekannte-grenzen.md](../docs/bekannte-grenzen.md#backend).

## Endpunkte

| Methode und Pfad | Zweck |
|---|---|
| `POST /auth/social` | Vertrag des `BackendTokenExchanger`. Löst den Code ein, prüft die Identität und gibt `sessionToken`, `expiresAt`, `userId`, `newUser` und `user` (OIDC-Claims) zurück |
| `GET /me` | Mit `Authorization: Bearer <sessionToken>`. Liefert Profil und Session |
| `POST /auth/logout` | Widerruft die Session (idempotent, immer `204`) |
| `GET/POST /auth/bridge/<provider>` | HTTPS-Bridge für Facebook, Amazon, LinkedIn und den Apple-Web-Flow (`form_post`). Leitet `code`, `state`, `iss`, `error` und `user` an `<PROVIDER>_APP_CALLBACK` weiter |
| `GET /healthz` | Status, Version, Laufzeit und aktive Anbieter (ohne Secrets) |

Fehler kommen immer als `{"error": "<code>", "requestId": "…"}` zurück. Details zum Fehler stehen nur im Log, unter derselben Request-ID.

## Was pro Anbieter geprüft wird

| Anbieter | Prüfung |
|---|---|
| Google, Microsoft, LinkedIn | Code-Austausch mit PKCE, danach **RS256-Signatur** des ID-Tokens gegen die JWKS sowie `iss`, `aud`/`azp`, `exp`, `iat` und `nonce`. Bei Microsoft wird der Issuer pro Tenant über `tid` geprüft, und die E-Mail gilt als **nicht** verifiziert |
| Apple nativ | Signatur und Claims des Geräte-Tokens (inklusive `nonce`). Ist ein Schlüssel konfiguriert, wird außerdem der Code eingelöst (Client-Secret als ES256-JWT, 5 Minuten gültig) und geprüft, ob `sub` beider Tokens übereinstimmt |
| Apple Web | Code-Austausch mit Client-Secret, danach Signatur und `nonce` des ID-Tokens |
| Facebook | Code-Austausch, `debug_token` (prüft `app_id` und `is_valid`), Graph-Profil mit `appsecret_proof`, Abgleich von `user_id` |
| Amazon | Code-Austausch, `tokeninfo` (prüft `aud` gegen die Client-ID), Profil, Abgleich von `user_id` |
| GitHub | Code-Austausch, `/user` und die primäre, verifizierte E-Mail aus `/user/emails` |
| X | Code-Austausch (Public Client oder per Basic Auth), danach `/2/users/me` |

Für alle Anbieter gilt außerdem:

* Die Client-ID muss in der Allowlist stehen.
* `redirect_uri` muss in der Allowlist stehen. Ist sie leer, wird jeder Browser-Login abgelehnt.
* Der PKCE-Verifier ist Pflicht.
* Es werden nur `RS256`-Tokens akzeptiert, `none` und `HS*` werden abgelehnt, bevor überhaupt ein Schlüssel nachgeschlagen wird.
* JWKS werden gecacht. Bei einem unbekannten `kid` wird höchstens einmal pro Minute neu geladen.
* Upstream-Aufrufe folgen keinen Redirects und haben Timeouts und Größenlimits.
* Konten werden über `(provider, sub)` identifiziert und **nie automatisch über die E-Mail verknüpft**. Sonst wäre eine Kontoübernahme möglich.
* Sessions sind opake 256-Bit-Tokens. Gespeichert wird nur ihr SHA-256-Hash.
* Antworten tragen die Header `Cache-Control: no-store`, `nosniff`, `no-referrer`, CSP und HSTS.
* Pro IP gibt es ein Rate-Limit auf `/auth/*`.

## Logging

### Audit-Log (wer, wann, über welchen Anbieter, von wo)

Das Audit-Log liegt in `AUDIT_LOG_FILE`, Standard ist `logs/audit.jsonl`. Pro Ereignis wird eine JSON-Zeile geschrieben, **unabhängig vom Log-Level**:

```json
{"timestamp":"2026-11-08T17:11:28.338Z","event":"login.success","provider":"google","email":"ada@example.com","emailVerified":true,"subject":"1029…","userId":"usr_…","newUser":false,"clientId":"1234-ios.apps.googleusercontent.com","sourceIp":"198.51.100.7","userAgent":"…","requestId":"e2XjT1RGynbwzAdf","durationMs":412}
{"timestamp":"…","event":"login.failure","provider":"google","reason":"invalid_nonce","sourceIp":"…","userAgent":"…","requestId":"…"}
{"timestamp":"…","event":"logout","provider":"apple","email":"…","userId":"usr_…","sourceIp":"…","requestId":"…"}
{"timestamp":"…","event":"rate_limited","sourceIp":"…","path":"/auth/social"}
```

Dieselben Ereignisse erscheinen zusätzlich im normalen Log, dort aber mit maskierter E-Mail (`a***@example.com`).

**Source-IP**: Standardmäßig ist das die IP der TCP-Verbindung. Läuft der Server hinter einem Reverse Proxy oder Load Balancer, trägst du dessen IP in `TRUSTED_PROXIES` ein. Nur dann wird `X-Forwarded-For` ausgewertet, und zwar von rechts, bis zum ersten Hop, der nicht vertrauenswürdig ist. Ein Client kann den Header deshalb nicht fälschen, um eine andere IP vorzutäuschen.

### Betriebs-Log und `LOG_LEVEL`

| Level | Inhalt |
|---|---|
| `error` | Unerwartete Fehler mit Stacktrace, Antworten mit 5xx |
| `warn` | Abgelehnte Requests (4xx), Rate-Limit, Upstream-Fehler und -Timeouts, Konfigurationsprobleme beim Start |
| `info` *(Standard)* | Eine Zeile pro Request (Methode, Pfad, Status, Dauer, User-Agent), Zusammenfassung der Konfiguration beim Start, Audit-Ereignisse (maskiert) |
| `debug` | Der **Entscheidungspfad**: welcher Anbieter, welche Felder geschickt wurden, Dauer des Token-Austauschs, JWKS-Refresh, Ergebnis von Signatur- und Claim-Prüfung, **warum** abgelehnt wurde (z. B. `redirect_uri com.evil:/x is not in the allow-list`), Session-Erstellung |
| `trace` | Der **Datenverkehr**: eingehende Header, Request- und Response-Bodies der Anbieter, JWT-Header und -Claims, JWKS-Key-IDs, Cache-Treffer. Sehr ausführlich, nur für die lokale Fehlersuche gedacht |

Jede Logzeile eines Requests enthält `requestId` und `ip`. Die Request-ID kommt auch als Header `X-Request-Id` und im Fehler-Body an die App zurück. Meldet ein Nutzer einen Fehler, findest du mit `grep <requestId>` den kompletten Ablauf.

**Schwärzung**: Der Formatter schwärzt zentral und auf jedem Level, auch bei `trace`, alle Felder wie `code`, `code_verifier`, `client_secret`, `access_token`, `refresh_token`, `id_token`, `sessionToken`, `nonce`, `state`, `authorization` und `cookie`. Er greift auch in verschachtelten Werten, in URLs und in Fehlermeldungen. Personenbezogene Daten (E-Mail, Name, Telefon) werden außerhalb des Audit-Logs maskiert. Ein Test stellt sicher, dass kein Secret im Trace-Log erscheint.

`LOG_FORMAT=json` ist für Log-Aggregation gedacht (Loki, ELK, CloudWatch …), `LOG_FORMAT=text` für Menschen:

```
2026-11-08T17:11:28.337Z DEBUG [auth] rid=e2XjT1RGynbwzAdf ip=127.0.0.1 sign-in started provider=google
2026-11-08T17:11:28.338Z DEBUG [auth] rid=e2XjT1RGynbwzAdf ip=127.0.0.1 sign-in rejected provider=google reason=redirect_uri_not_allowed detail=redirect_uri com.evil:/x is not in the allow-list
2026-11-08T17:11:28.339Z INFO  [audit] rid=e2XjT1RGynbwzAdf ip=127.0.0.1 login.failure provider=google reason=redirect_uri_not_allowed sourceIp=127.0.0.1 …
2026-11-08T17:11:28.339Z WARN  [http] rid=e2XjT1RGynbwzAdf ip=127.0.0.1 request rejected method=POST path=/auth/social status=400 durationMs=10
```

### Datenschutz

> [!CAUTION]
> Das Audit-Log enthält E-Mail- und IP-Adressen im Klartext.

E-Mail-Adresse und IP-Adresse im Audit-Log sind personenbezogene Daten. Für das Protokollieren zur Missbrauchserkennung kommt in der Regel Art. 6 Abs. 1 lit. f DSGVO als Rechtsgrundlage in Frage. Folgendes ist dabei nötig:

* Eine **Aufbewahrungsfrist** festlegen (z. B. 30 bis 90 Tage) und durchsetzen, z. B. per `logrotate` mit `maxage`.
* Den Zugriff auf die Datei beschränken.
* Die Protokollierung in der Datenschutzerklärung nennen.

`trace` kann umfangreiche Profildaten von Anbietern enthalten (maskiert, aber trotzdem). Verwende das Level deshalb nicht dauerhaft in Produktion.

## Konfiguration

Alle Variablen stehen in [`.env.example`](.env.example). Jedes Secret kann statt direkt auch über `<NAME>_FILE` angegeben werden, für Docker- oder Kubernetes-Secrets. Beim Start wird die Konfiguration ohne Secret-Werte geloggt. Fehlt etwas, wird gewarnt, z. B. `github: GITHUB_CLIENT_SECRET missing - code exchange will fail`.

Damit Redirect-URIs und Client-IDs zusammenpassen, gilt: `<PROVIDER>_REDIRECT_URIS` muss exakt die `redirectUri` enthalten, die in der App konfiguriert ist. `<PROVIDER>_APP_CALLBACK` muss der `callbackUri` der App entsprechen.

## Tests

```bash
dart test
```

Die Tests nutzen echte RSA- und EC-Schlüssel. Sie decken ab:

* Signaturprüfung: Manipulation, fremder Schlüssel, `alg`-Confusion, `kid`-Flooding.
* Claims: Issuer, Audience, Ablauf, Nonce.
* ES256-Client-Secret für Apple.
* Komplette Flows für Google, Apple nativ (inklusive `sub`-Abgleich) und GitHub gegen einen echten lokalen Server.
* Allowlists, Body-Limits, Bridge (kein Open Redirect, `intent://` für Android), Rate-Limit.
* Client-IP hinter Proxys, Inhalt des Audit-Logs.
* Log-Level: keine Secrets selbst bei `trace`, Request-ID in jeder Zeile, Trennung von `debug` und `trace`.

## Für den Produktivbetrieb

* `InMemoryUserStore` und `InMemorySessionStore` durch eine Datenbank ersetzen. Die Interfaces `UserStore` und `SessionStore` sind dafür vorbereitet.
* Bei mehreren Instanzen das Rate-Limit in Redis oder im Proxy umsetzen.
* TLS am Reverse Proxy terminieren und dessen IP in `TRUSTED_PROXIES` eintragen (siehe [docs/tls-setup.md](../docs/tls-setup.md)).
* `SIGHUP` öffnet das Audit-Log neu (für logrotate/newsyslog). `PID_FILE` schreibt die PID in eine Datei.
* Profil- und Einwilligungs-Sync der App ergänzen (`PUT /me/profile`), damit die Einwilligungsnachweise serverseitig liegen.
