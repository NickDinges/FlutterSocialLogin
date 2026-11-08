# Sicherheit und Gefahren

Diese Seite sammelt **alles, was gefährlich ist**: was schiefgehen kann, wenn man es falsch macht, und was man nie tun darf. Die Markierungen bedeuten:

> [!CAUTION]
> **Gefährlich**: Sicherheitslücke, Kontoübernahme, Datenleck oder rechtliches Risiko.

> [!WARNING]
> **Achtung**: Funktioniert sonst nicht, oder es entstehen Kosten bzw. Datenverlust.

Die Details der umgesetzten Schutzmaßnahmen stehen in [packages/social_login/README.md](../packages/social_login/README.md#sicherheitsmodell) (App) und [backend/README.md](../backend/README.md#was-pro-anbieter-geprüft-wird) (Backend).

---

## 1. Secrets und Schlüssel

> [!CAUTION]
> **Niemals ein Client-Secret, den Apple-Schlüssel (`.p8`) oder das Facebook-App-Secret in die App packen.** Alles in einer App lässt sich in Minuten auslesen, auch aus Release-Builds und trotz Obfuskierung. In die App gehören nur öffentliche Client-IDs. Das Paket verweigert deshalb den direkten Code-Austausch für Anbieter, die ein Secret brauchen.

> [!CAUTION]
> **`.env`, `*.p8`, `config/social_login.json` und Token-Dateien nie committen.** Sie stehen in `.gitignore`. Prüfe vor jedem `git push` mit `git status`. Ist ein Secret einmal in der Git-Historie gelandet, gilt es als verbrannt: Erzeuge es beim Anbieter neu. Löschen allein reicht nicht.

> [!CAUTION]
> **Der API-Token deines DNS-Anbieters** (für Let's Encrypt, siehe [tls-setup.md](tls-setup.md)) erlaubt es, deine DNS-Einträge zu ändern. Wer ihn hat, kann Zertifikate für deine Domain ausstellen lassen und deinen Verkehr umleiten. Er gehört nur in `/etc/letsencrypt/…` mit Rechten `600` und Eigentümer root. Wenn der Anbieter es kann, beschränkst du ihn auf die eine Domain bzw. auf TXT-Einträge.

> [!CAUTION]
> **Private Schlüssel der Zertifikate** (`/etc/letsencrypt/live/*/privkey.pem`) nie kopieren, versenden oder in ein Backup ohne Verschlüsselung legen. Wer sie hat, kann sich als dein Server ausgeben.

> [!CAUTION]
> **Nur bei der optionalen eigenen CA (mkcert):** Die Datei `rootCA-key.pem` macht den Besitzer zu einer Zertifizierungsstelle, der dein Mac und deine Testgeräte vertrauen. Er könnte dann **jede** Website fälschen, auch deine Bank. Gib sie nie weiter und entferne die CA nach der Entwicklung (`mkcert -uninstall`, Profil auf iOS-Geräten löschen).

Secrets übergibst du dem Backend als Datei (`<NAME>_FILE=/pfad`), nicht als Kommandozeilenargument. Argumente sieht jeder Benutzer des Rechners mit `ps`.

## 2. Server und Netzwerk

> [!CAUTION]
> **`TRUSTED_PROXIES` darf nur die Adresse von nginx enthalten** (`127.0.0.1,::1`). Steht dort mehr, etwa `0.0.0.0` oder ein ganzes Netz, kann jeder Client per `X-Forwarded-For` eine falsche IP vortäuschen. Das Audit-Log und das Rate-Limit sind dann wertlos.

> [!CAUTION]
> **Das Backend muss auf `HOST=127.0.0.1` lauschen**, wenn nginx davor steht. Mit `0.0.0.0` wäre es direkt und ohne TLS aus dem Netz erreichbar. Leite im Router **nie** Port 8081 weiter, nur 443 und für die HTTP-Prüfung 80.

> [!CAUTION]
> **Ein Mac oder Heimserver mit Portweiterleitung ist aus dem Internet erreichbar.** Halte macOS bzw. Linux und nginx aktuell (`brew upgrade`), lass nur nginx nach außen und aktiviere die Firewall. Speichere auf diesem Rechner keine privaten Daten, die nicht dorthin gehören.

> [!WARNING]
> **Cloudflare Tunnel:** Die Verschlüsselung endet bei Cloudflare, Cloudflare sieht Login-Codes und Profildaten also im Klartext. Für Tests ist das in Ordnung, für den Produktivbetrieb mit personenbezogenen Daten ist ein eigener Server mit Let's Encrypt die bessere Wahl. Wenn du Cloudflare nutzt, brauchst du einen Auftragsverarbeitungsvertrag.

> [!WARNING]
> **Zertifikate sind öffentlich.** Jedes Let's-Encrypt-Zertifikat landet in den öffentlichen Certificate-Transparency-Logs (z. B. crt.sh). Der Hostname, etwa `dev-meinprojekt.dedyn.io`, ist danach für alle sichtbar. Verwende keine vertraulichen Namen. Zeigt der Name auf eine interne IP (`192.168.…`), ist auch diese IP öffentlich im DNS sichtbar. Das ist unkritisch, sollte dir aber bewusst sein.

> [!WARNING]
> **Automatische Erneuerung ist Pflicht.** Let's-Encrypt-Zertifikate sind derzeit 90 Tage gültig, und die Laufzeit wird ab 2027 schrittweise auf 45 Tage verkürzt. Läuft das Zertifikat ab, schlagen **alle** Logins fehl. Let's Encrypt verschickt seit 2025 keine Ablauf-Erinnerungen mehr per E-Mail. Prüfe deshalb die Erneuerung mit `certbot renew --dry-run` und überwache das Ablaufdatum.

## 3. Konten und Identität

> [!CAUTION]
> **Konten nie automatisch über die E-Mail-Adresse verknüpfen** (sicheres Vorgehen bei bestehenden Passwort-Konten: [migration-passwort-login.md](migration-passwort-login.md#3-kontozuordnung-der-kritische-teil)). Beispiel: Jemand legt bei einem Anbieter ein Konto mit deiner E-Mail an, ohne sie zu bestätigen, und meldet sich damit bei dir an. Er wäre dann in deinem Konto. Das Backend identifiziert Nutzer deshalb nur über `(Anbieter, sub)`. Wer verknüpfen will, macht das als ausdrückliche Aktion eines angemeldeten Nutzers.

> [!CAUTION]
> **Ein ID-Token, das die App schickt, nie ohne Signaturprüfung akzeptieren.** Das Backend prüft die Signatur. Wer ein eigenes Backend baut, muss das ebenfalls tun: nur `RS256`/`ES256` per Allowlist, niemals `none` oder `HS256`.

> [!CAUTION]
> **Allowlists für `redirect_uri` und Client-IDs nie aufweichen**, also keine Wildcards und kein „alles erlauben“. Leere Listen führen bewusst zur Ablehnung.

> [!WARNING]
> **E-Mail-Adressen nicht ungeprüft als bestätigt behandeln.** Microsoft, Facebook und Amazon bestätigen die E-Mail nicht verlässlich. Das Backend meldet sie deshalb als `email_verified: false`. Gibt ein Nutzer die E-Mail selbst ein oder ändert sie, ist sie ebenfalls unbestätigt.

## 4. Logging und Datenschutz

> [!CAUTION]
> **Das Audit-Log enthält E-Mail- und IP-Adressen im Klartext**, also personenbezogene Daten. Du brauchst:
> * eine Aufbewahrungsfrist (Vorlage: 30 Tage, `deploy/macos/newsyslog-…` bzw. `deploy/linux/logrotate-…`),
> * Dateirechte `600`,
> * keine Weitergabe,
> * einen Hinweis in der Datenschutzerklärung.

> [!CAUTION]
> **`LOG_LEVEL=trace` nicht dauerhaft in Produktion.** Secrets sind zwar geschwärzt und Namen maskiert, aber Trace enthält vollständige Profildaten der Anbieter und alle Header. Schalte es nur gezielt und kurz ein und lösche die Logs danach.

> [!WARNING]
> **Keine eigenen Logausgaben mit Tokens einbauen.** Der Formatter schwärzt bekannte Feldnamen wie `code`, `access_token` oder `id_token`. Wer aber ein Token als Teil eines Textes loggt, etwa `log.info('token=$t')`, umgeht diesen Schutz teilweise. Übergib Werte immer als Felder: `log.debug('…', {'token': t})`.

> [!WARNING]
> **Die nginx-Logs dürfen keine Query-Strings enthalten.** Die Vorlage loggt nur `$uri`. Wer das Log-Format ändert und `$request` oder `$request_uri` einbaut, schreibt Autorisierungscodes aus `/auth/bridge/…` ins Log.

## 5. App und Geräte

> [!CAUTION]
> **`DEV_ROOT_CA_PEM` gehört nur in Debug-Konfigurationen.** Die App ignoriert den Wert in Release-Builds. Trotzdem: Lege ihn nie in eine Konfiguration, aus der Release-Builds gebaut werden. Mit Let's Encrypt brauchst du ihn ohnehin nicht.

> [!WARNING]
> **Selbst gebaute Login-Buttons verstoßen gegen Markenrichtlinien.** Apple lehnt Apps ohne Buttons nach den Human Interface Guidelines ab, und Google hat ebenfalls Vorgaben. Ersetze die neutralen Buttons vor dem Release durch die offiziellen Vorlagen der Anbieter.

> [!WARNING]
> **App-IDs `com.example.*` sind Platzhalter.** Der Play Store lehnt sie ab. Ändere sie vor dem ersten Eintrag in die Anbieter-Konsolen, denn Redirect-URIs und Bundle-IDs hängen daran.

## 6. Recht

> [!CAUTION]
> **Die Einwilligungstexte sind Entwürfe.** Lass sie zusammen mit Datenschutzerklärung, Impressum und gegebenenfalls Auftragsverarbeitungsverträgen (Hosting, Cloudflare, SMS-Dienst) rechtlich prüfen. Wenn du einen Text änderst, erhöhst du `consentTextVersion`.

> [!WARNING]
> **Bevor du SMS verschickst**, lass die Telefonnummer per Code bestätigen. Sonst bekommen Fremde deine SMS, und das kostet Geld.

---

## Checkliste vor dem Livegang

**Secrets und Konfiguration**
- [ ] Keine Secrets im Repository und in der App (`git log -p | grep -i secret` liefert nichts Echtes).
- [ ] Alle Secrets als Dateien mit Rechten `600`, DNS-API-Token beschränkt.
- [ ] Platzhalter `com.example.*` ersetzt, offizielle Login-Buttons eingebaut.

**Server und TLS**
- [ ] Backend lauscht auf `127.0.0.1`, `TRUSTED_PROXIES=127.0.0.1,::1`, nur die Ports 80 und 443 sind offen.
- [ ] Let's-Encrypt-Zertifikat aktiv, `certbot renew --dry-run` erfolgreich, Ablaufdatum wird überwacht.
- [ ] SSL Labs (`ssllabs.com/ssltest`) mindestens Note A.

**Anbieter**
- [ ] Allowlists `<PROVIDER>_CLIENT_IDS` und `<PROVIDER>_REDIRECT_URIS` gesetzt, ohne Wildcards.
- [ ] Beim Start des Backends erscheint keine Warnung „missing“ im Log.
- [ ] Apple: Domain und Return-URL eingetragen. Wenn du an Apple-Relay-Adressen mailst: Absender-Domain bei Apple registriert.

**Logging und Datenschutz**
- [ ] `LOG_LEVEL=info`, Rotation und Aufbewahrungsfrist für Audit-Log und nginx-Logs eingerichtet.
- [ ] Datenschutzerklärung nennt Login-Anbieter, Audit-Log und Aufbewahrungsfrist. Einwilligungstexte rechtlich geprüft.

**Betrieb**
- [ ] Datenbank statt `InMemory…Store`, sonst ist nach jedem Neustart alles weg. Siehe [bekannte-grenzen.md](bekannte-grenzen.md).
- [ ] Nativer Code auf echten Geräten getestet (Android und iOS).
