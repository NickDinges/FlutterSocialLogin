# Backend mit TLS betreiben (nginx, macOS, kostenlose Zertifikate)

Die App spricht das Backend nur über **HTTPS** an (`BackendTokenExchanger` lehnt `http://` ab). Diese Anleitung beschreibt drei kostenlose Wege dorthin. Das Backend selbst spricht kein TLS. Davor steht nginx, das TLS terminiert und an das Backend auf `127.0.0.1` weiterleitet.

```
App / Browser ──HTTPS──▶ nginx :443 / :8443 ──HTTP──▶ Backend 127.0.0.1:8081
                         (TLS, Rate-Limit,             (nur lokal erreichbar,
                          X-Forwarded-For)              TRUSTED_PROXIES=127.0.0.1)
```

| Variante | Zertifikat | Wofür | Öffentliche Domain nötig? |
|---|---|---|---|
| **A: macOS lokal** | [mkcert](https://github.com/FiloSottile/mkcert) (eigene lokale CA) | Entwicklung mit Simulator, Emulator und Geräten im WLAN | nein |
| **B: macOS oder Linux öffentlich** | [Let's Encrypt](https://letsencrypt.org) über certbot | echter Betrieb, alle Anbieter, alle Geräte ohne Zusatzschritte | ja |
| **C: ohne offene Ports** | Cloudflare Tunnel | Tests von außen, z. B. hinter DS-Lite oder einer Firmen-Firewall | optional |

> **Welche Anbieter gehen lokal (A)?** Google, Microsoft, GitHub, X und Apple nativ. Dort ruft nur die App das Backend auf. **Facebook, Amazon, LinkedIn und Apple auf Android** leiten den Browser auf die HTTPS-Bridge des Backends um (`/auth/bridge/…`). Diese URL muss in der Konsole des Anbieters eingetragen sein, und die Anbieter akzeptieren dort nur echte, öffentliche HTTPS-Adressen. Dafür brauchst du Variante B oder C.

Die Dateien, auf die verwiesen wird, liegen in [`deploy/`](../deploy).

---

## 0. Backend vorbereiten (alle Varianten)

Das Backend lauscht **nur auf localhost**, damit niemand nginx umgehen kann. Es vertraut `X-Forwarded-For` nur von nginx:

```bash
cd backend
dart pub get
dart compile exe bin/server.dart -o build/server     # nativ, ohne Dart-Runtime lauffähig

HOST=127.0.0.1 PORT=8081 TRUSTED_PROXIES=127.0.0.1,::1 \
LOG_FORMAT=text LOG_LEVEL=debug \
  ./build/server                                       # oder: dart run bin/server.dart
```

* Wir nehmen **Port 8081**, weil die Standard-`nginx.conf` von Homebrew bereits 8080 belegt.
* In `TRUSTED_PROXIES` gehört **ausschließlich** nginx, also `127.0.0.1` und `::1`. Steht dort mehr, könnte ein Client mit einem gefälschten `X-Forwarded-For` seine IP im Audit-Log manipulieren.
* nginx **überschreibt** den Header mit `X-Forwarded-For $remote_addr`. Was ein Client mitschickt, wird verworfen.

---

## A. macOS lokal mit mkcert (Entwicklung)

mkcert erzeugt eine lokale Zertifizierungsstelle, trägt sie in die macOS-Keychain ein und stellt damit Zertifikate für `localhost` und IP-Adressen aus. Das ist kostenlos und braucht weder Internet noch Domain.

### A.1 Automatisch

```bash
deploy/macos/setup-local-tls.sh          # optional: Backend-Port als Argument, Standard 8081
```

Das Skript erledigt Folgendes:

1. Es installiert `nginx`, `mkcert`, `nss` (Firefox-Truststore) und `jq` über Homebrew.
2. `mkcert -install` legt die lokale CA in der Keychain an. Dafür wird einmal dein Passwort abgefragt.
3. Es stellt ein Zertifikat für `localhost`, `127.0.0.1`, `::1`, `10.0.2.2` (Android-Emulator) und deine WLAN-IP aus.
4. Es schreibt `$(brew --prefix)/etc/nginx/servers/social-login-local.conf` und startet nginx auf **https://localhost:8443** neu. Für Port 8443 sind keine Root-Rechte nötig.
5. Es gibt die nächsten Schritte aus.

### A.2 Manuell (was das Skript macht)

```bash
brew install nginx mkcert nss
mkcert -install

CERT_DIR="$HOME/.local/share/social-login-tls"
mkdir -p "$CERT_DIR" && chmod 700 "$CERT_DIR"
mkcert -cert-file "$CERT_DIR/cert.pem" -key-file "$CERT_DIR/key.pem" \
  localhost 127.0.0.1 ::1 10.0.2.2 "$(ipconfig getifaddr en0)"

# Vorlage einsetzen (Pfade ersetzen)
sed -e "s|__CERT_DIR__|$CERT_DIR|g" \
    -e "s|__LOG_DIR__|$(brew --prefix)/var/log/nginx|g" \
    -e "s|__BACKEND__|127.0.0.1:8081|g" \
    deploy/nginx/social-login-local.conf > "$(brew --prefix)/etc/nginx/servers/social-login-local.conf"

nginx -t && brew services restart nginx
curl --cacert "$(mkcert -CAROOT)/rootCA.pem" https://localhost:8443/healthz
```

### A.3 Geräte und Simulatoren der CA vertrauen lassen

| Ziel | `BACKEND_URL` | Damit das Zertifikat vertraut wird |
|---|---|---|
| macOS-App | `https://localhost:8443/auth/social` | automatisch (`mkcert -install`) |
| iOS-Simulator | `https://localhost:8443/auth/social` | einmal pro Simulator: `xcrun simctl keychain booted add-root-cert "$(mkcert -CAROOT)/rootCA.pem"` |
| iPhone/iPad im WLAN | `https://<WLAN-IP>:8443/auth/social` | `rootCA.pem` per AirDrop aufs Gerät schicken. Dann **Einstellungen → Profil geladen → Installieren** und **Einstellungen → Allgemein → Info → Zertifikatsvertrauenseinstellungen → aktivieren** |
| Android-Emulator | `https://10.0.2.2:8443/auth/social` | `DEV_ROOT_CA_PEM` (siehe unten) |
| Android-Gerät per USB | `https://localhost:8443/auth/social` nach `adb reverse tcp:8443 tcp:8443` | `DEV_ROOT_CA_PEM` |
| Android-Gerät im WLAN | `https://<WLAN-IP>:8443/auth/social` | `DEV_ROOT_CA_PEM` |

**Android:** Dart (`dart:io`) vertraut auf Android nur den System-Zertifikaten. Selbst installierte CAs werden ignoriert. Die Demo-App kann deshalb in **Debug-Builds** zusätzlich eine Entwicklungs-CA aus der Konfiguration laden (`DEV_ROOT_CA_PEM`). In Release-Builds wird der Wert ignoriert (`kReleaseMode`), eine Release-Version vertraut also nie einer privaten CA. Das funktioniert auf allen Plattformen und erspart auch auf iOS-Geräten die Profil-Installation:

```bash
cd app
jq --rawfile ca "$(mkcert -CAROOT)/rootCA.pem" \
   '.DEV_ROOT_CA_PEM = $ca | .BACKEND_URL = "https://10.0.2.2:8443/auth/social"' \
   config/social_login.json > /tmp/sl.json && mv /tmp/sl.json config/social_login.json
flutter run --dart-define-from-file=config/social_login.json
```

`config/social_login.json` steht in `.gitignore`.

**Geräte im WLAN:** Bei der ersten Verbindung fragt die macOS-Firewall eventuell, ob nginx eingehende Verbindungen annehmen darf. Erlaube das. Ändert sich die WLAN-IP, führst du das Skript erneut aus.

**Sicherheit:**

* `$(mkcert -CAROOT)/rootCA-key.pem` darf **nie** weitergegeben werden. Wer diese Datei hat, kann für jede Domain Zertifikate ausstellen, denen dein Mac vertraut.
* Auf iOS-Geräten entfernst du das Profil nach der Entwicklung wieder.
* `mkcert -uninstall` entfernt die CA aus der Keychain.

---

## B. Öffentlich mit Let's Encrypt (macOS oder Linux)

Let's Encrypt stellt kostenlos Zertifikate aus, denen alle Geräte vertrauen. Sie sind derzeit 90 Tage gültig, und die Laufzeit wird bis 2028 schrittweise auf 45 Tage verkürzt. **Die automatische Erneuerung ist deshalb Pflicht.**

### B.1 Voraussetzungen

* Eine Domain oder Subdomain, z. B. `api.example.com`. Für wechselnde Heim-IPs gibt es kostenlose DynDNS-Dienste wie deSEC oder DuckDNS.
* Ein DNS-Eintrag `A` (IPv4) und/oder `AAAA` (IPv6) auf deine öffentliche IP.
* Die Ports **80** (nur für die Zertifikatsprüfung und die Weiterleitung) und **443** sind von außen erreichbar. Zu Hause richtest du dafür im Router eine Portweiterleitung auf den Mac ein.
  * **DS-Lite** (bei vielen deutschen Anschlüssen) hat keine öffentliche IPv4-Adresse. Dann geht es nur über IPv6 (`AAAA`-Eintrag, Freigabe in der Fritz!Box) oder über Variante C. Alternativ nutzt du die DNS-Prüfung (B.5), die gar keine offenen Ports braucht.
* Ein Mac als Server darf nicht einschlafen:

  ```bash
  sudo pmset -a sleep 0 disksleep 0 autorestart 1
  ```

  Alternativ: Systemeinstellungen → Energie → „Automatischen Ruhezustand verhindern“.

### B.2 nginx und certbot installieren

**macOS (Homebrew):**

```bash
brew install nginx certbot
sudo mkdir -p /opt/homebrew/var/www/acme     # Intel-Macs: /usr/local/...
```

Für die Ports 80 und 443 und zum Lesen von `/etc/letsencrypt` muss nginx als root laufen. Die Worker-Prozesse laufen trotzdem als `nobody`.

```bash
brew services stop nginx 2>/dev/null          # nicht als Benutzer UND als root starten
sudo brew services start nginx
```

**Debian/Ubuntu:**

```bash
sudo apt install nginx certbot
sudo mkdir -p /var/www/acme
```

### B.3 nginx-Konfiguration

Kopiere [`deploy/nginx/social-login-public.conf`](../deploy/nginx/social-login-public.conf) und ersetze die Platzhalter:

| Platzhalter | macOS (Apple Silicon) | Linux |
|---|---|---|
| Zielort der Datei | `/opt/homebrew/etc/nginx/servers/` | `/etc/nginx/sites-enabled/` oder `/etc/nginx/conf.d/` |
| `api.example.com` | deine Domain (4 Stellen) | deine Domain |
| `__ACME_ROOT__` | `/opt/homebrew/var/www/acme` | `/var/www/acme` |
| `__LOG_DIR__` | `/opt/homebrew/var/log/nginx` | `/var/log/nginx` |

Die Konfiguration enthält bereits:

* TLS 1.2 und 1.3 mit Forward Secrecy (Mozilla-Profil „intermediate“) und HTTP/2.
* Port 80 leitet auf HTTPS um, mit Ausnahme der ACME-Challenge.
* `X-Forwarded-For` wird überschrieben, sodass das Backend die echte Client-IP sieht.
* Ein zusätzliches Rate-Limit auf `/auth/` und ein Body-Limit von 32 KB.
* Ein Access-Log **ohne Query-Strings**. Sonst stünden Autorisierungscodes der Bridge im Log. Jede Zeile enthält außerdem `rid=<Request-ID>` des Backends zur Zuordnung.
* Nur die Pfade des Backends sind erreichbar, alles andere liefert 404.

**Henne-Ei-Problem:** Den 443-Block kann nginx erst laden, wenn das Zertifikat existiert. Kommentiere ihn deshalb für den ersten Abruf aus, oder hole das Zertifikat vorher mit `--standalone`, solange nginx gestoppt ist.

### B.4 Zertifikat holen (HTTP-Prüfung)

```bash
# Erst gegen die Staging-Umgebung testen (eigene Rate-Limits, Zertifikat ist nicht vertrauenswürdig):
sudo certbot certonly --webroot -w /opt/homebrew/var/www/acme -d api.example.com --staging
# Dann echt:
sudo certbot certonly --webroot -w /opt/homebrew/var/www/acme -d api.example.com \
  --deploy-hook "nginx -s reload"
```

Unter Linux nimmst du `-w /var/www/acme`. Das Zertifikat liegt anschließend unter `/etc/letsencrypt/live/api.example.com/`. Danach aktivierst du den 443-Block und führst `sudo nginx -t && sudo nginx -s reload` aus.

**Automatische Erneuerung:**

* **Linux:** Das certbot-Paket bringt einen systemd-Timer mit. Prüfen kannst du ihn mit `systemctl list-timers | grep certbot`. Der `--deploy-hook` von oben wird gespeichert und lädt nginx nach jeder Erneuerung neu.
* **macOS:** Homebrew richtet **keine** automatische Erneuerung ein. Installiere dafür den LaunchDaemon [`deploy/macos/com.example.certbot-renew.plist`](../deploy/macos/com.example.certbot-renew.plist). Er läuft zweimal täglich, und certbot erneuert nur, wenn es fällig ist:

  ```bash
  sudo cp deploy/macos/com.example.certbot-renew.plist /Library/LaunchDaemons/
  sudo chown root:wheel /Library/LaunchDaemons/com.example.certbot-renew.plist
  sudo chmod 644 /Library/LaunchDaemons/com.example.certbot-renew.plist
  sudo launchctl bootstrap system /Library/LaunchDaemons/com.example.certbot-renew.plist
  sudo certbot renew --dry-run      # Test
  ```

### B.5 Alternative: DNS-Prüfung (keine offenen Ports nötig)

Wenn Port 80 nicht erreichbar ist (DS-Lite, Firmennetz) oder du nur intern testen willst, beweist du die Kontrolle über die Domain per DNS-TXT-Eintrag. Mit einem DNS-Anbieter, der eine API hat, geht das automatisch, z. B. mit Cloudflare (kostenloser DNS):

```bash
# macOS: Plugin in die certbot-Umgebung von Homebrew installieren
"$(brew --prefix certbot)/libexec/bin/pip" install certbot-dns-cloudflare
# Linux: sudo apt install python3-certbot-dns-cloudflare

sudo install -m 600 /dev/null /etc/letsencrypt/cloudflare.ini
echo "dns_cloudflare_api_token = <Token nur mit Zone:DNS:Edit>" | sudo tee /etc/letsencrypt/cloudflare.ini >/dev/null
sudo certbot certonly --dns-cloudflare --dns-cloudflare-credentials /etc/letsencrypt/cloudflare.ini \
  -d api.example.com --deploy-hook "nginx -s reload"
```

Plugins gibt es auch für viele andere DNS-Anbieter. Die Erneuerung läuft wie in B.4. Bei dieser Variante darf der Port-80-Block in der nginx-Konfiguration entfallen.

### B.6 Backend als Dienst

**macOS (LaunchAgent)**, Vorlage [`deploy/macos/com.example.social-login-backend.plist`](../deploy/macos/com.example.social-login-backend.plist):

```bash
mkdir -p ~/social-login/{data,secrets} && chmod 700 ~/social-login/{data,secrets}
cp path/to/AuthKey_XXXX.p8 ~/social-login/secrets/apple_auth_key.p8 && chmod 600 ~/social-login/secrets/*
# /Users/YOU und die Client-IDs in der plist anpassen, dann:
cp deploy/macos/com.example.social-login-backend.plist ~/Library/LaunchAgents/
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.example.social-login-backend.plist
tail -f ~/social-login/data/backend.log
```

Die plist setzt `HOST=127.0.0.1`, `PORT=8081`, `TRUSTED_PROXIES` und `Umask 077`, damit das Audit-Log nur für dich lesbar ist. Sie startet den Dienst automatisch neu. Secrets werden als Dateien übergeben (`*_FILE`), nie direkt in der plist.

Ein LaunchAgent läuft nur, solange du angemeldet bist. Für einen Server ohne Anmeldung legst du die plist als LaunchDaemon nach `/Library/LaunchDaemons/` und ergänzt `UserName`.

**Linux (systemd)**, Vorlage [`deploy/linux/social-login-backend.service`](../deploy/linux/social-login-backend.service). Die Unit läuft mit `DynamicUser` und weiterer Härtung. Secrets reicht systemd über `LoadCredential` herein, das Audit-Log liegt unter `/var/log/social-login-backend/`.

```bash
sudo install -D -m 755 build/server /opt/social-login-backend/server
sudo install -d -m 700 /etc/social-login-backend
sudo install -m 600 .env /etc/social-login-backend/env
sudo install -m 600 AuthKey_XXXX.p8 /etc/social-login-backend/apple_auth_key.p8
sudo cp deploy/linux/social-login-backend.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now social-login-backend
journalctl -u social-login-backend -f
```

### B.7 Aufbewahrungsfrist der Logs (DSGVO)

Das Audit-Log enthält E-Mail- und IP-Adressen. Rotiere es deshalb und lösche alte Dateien. Das Backend öffnet die Datei bei `SIGHUP` neu.

* **macOS:** [`deploy/macos/newsyslog-social-login.conf`](../deploy/macos/newsyslog-social-login.conf) nach `/etc/newsyslog.d/` kopieren. Die Datei hält 30 Tage vor und schickt über `PID_FILE` ein SIGHUP an das Backend.
* **Linux:** [`deploy/linux/logrotate-social-login`](../deploy/linux/logrotate-social-login) nach `/etc/logrotate.d/` kopieren. Sie hält das Audit-Log 30 Tage und die nginx-Logs 14 Tage vor.

### B.8 App und Anbieter-Konsolen

* App: `BACKEND_URL=https://api.example.com/auth/social`, **kein** `DEV_ROOT_CA_PEM`.
* Facebook, Amazon und LinkedIn: Trage als Redirect-URI `https://api.example.com/auth/bridge/<provider>` ein. Im Backend kommt dieselbe Adresse in `<PROVIDER>_REDIRECT_URIS`.
* Apple: Unter Services ID → *Sign in with Apple* → *Domains and Subdomains* trägst du `api.example.com` ein, unter *Return URLs* `https://api.example.com/auth/bridge/apple`.

---

## C. Ohne offene Ports: Cloudflare Tunnel (kostenlos)

`cloudflared` baut eine ausgehende Verbindung zu Cloudflare auf. Cloudflare stellt das Zertifikat bereit, und nginx ist dafür nicht nötig.

```bash
brew install cloudflared

# Sofort, ohne Account (zufällige Adresse, ändert sich bei jedem Start, nur zum Testen):
cloudflared tunnel --url http://127.0.0.1:8081
#  -> https://<zufall>.trycloudflare.com   =>  BACKEND_URL=https://<zufall>.trycloudflare.com/auth/social
```

Für eine feste Adresse brauchst du einen kostenlosen Cloudflare-Account mit eigener Domain:

```bash
cloudflared tunnel login
cloudflared tunnel create social-login
cloudflared tunnel route dns social-login api.example.com
cloudflared tunnel run --url http://127.0.0.1:8081 social-login
```

Was du dabei beachten musst:

* **TLS endet bei Cloudflare**, Cloudflare kann den Verkehr also im Klartext sehen. Für Produktion mit personenbezogenen Daten ist Variante B die sauberere Wahl.
* `cloudflared` verbindet sich von `127.0.0.1` und reicht die Client-IP in `X-Forwarded-For` weiter. Mit `TRUSTED_PROXIES=127.0.0.1,::1` landet sie im Audit-Log. Prüfe das nach dem ersten Login.
* Bei Quick-Tunnels (`trycloudflare.com`) ändert sich die URL bei jedem Start. Für die Bridge-Anbieter, deren Redirect-URI fest registriert sein muss, eignen sie sich daher nicht.

---

## Prüfen

Diese Prüfungen habe ich mit der Vorlage und nginx unter Linux nachgestellt.

```bash
# 1. TLS und Backend erreichbar
curl https://api.example.com/healthz                     # lokal: --cacert "$(mkcert -CAROOT)/rootCA.pem" https://localhost:8443/healthz

# 2. Alte Protokolle werden abgelehnt (erwartet: "alert protocol version")
openssl s_client -connect api.example.com:443 -tls1_1 -cipher 'DEFAULT:@SECLEVEL=0' </dev/null

# 3. Gefälschte Client-IP wird ignoriert: im Audit-Log muss die echte IP stehen, nicht 6.6.6.6
curl -X POST -H 'content-type: application/json' -H 'X-Forwarded-For: 6.6.6.6' \
     -d '{}' https://api.example.com/auth/social
tail -1 ~/social-login/data/audit.jsonl

# 4. Bridge leitet unverändert weiter, Codes erscheinen nicht im nginx-Log
curl -sD - -o /dev/null 'https://api.example.com/auth/bridge/apple?code=TEST&state=x' | grep -i location
grep -c 'code=TEST' /opt/homebrew/var/log/nginx/social-login.access.log      # erwartet: 0

# 5. Öffentliche Instanz extern bewerten lassen
#    https://www.ssllabs.com/ssltest/  (Ziel: A oder besser)
```

## Fehlerbehebung

| Symptom | Ursache und Lösung |
|---|---|
| `502 Bad Gateway` | Das Backend läuft nicht oder auf einem anderen Port. Prüfe `curl http://127.0.0.1:8081/healthz` und das Backend-Log. |
| Im Audit-Log steht immer `127.0.0.1` | `TRUSTED_PROXIES` ist nicht gesetzt. Setze `TRUSTED_PROXIES=127.0.0.1,::1`. |
| Im Audit-Log steht eine IP, die der Client gesendet hat | Zu viele Einträge in `TRUSTED_PROXIES`, oder nginx nutzt `$proxy_add_x_forwarded_for` statt `$remote_addr`. |
| App: `HandshakeException` / `CERTIFICATE_VERIFY_FAILED` | Das Zertifikat ist nicht vertrauenswürdig. Lokal: Siehe Tabelle A.3 (Android: `DEV_ROOT_CA_PEM`; nur Debug-Builds). Öffentlich: Fehlt die Kette? Nutze `fullchain.pem`, nicht `cert.pem`. |
| App: `Backend endpoint must be an absolute https URL` | `BACKEND_URL` beginnt mit `http://`. |
| Zertifikat passt nicht zur IP (`IP address mismatch`) | Die WLAN-IP hat sich geändert. Führe `setup-local-tls.sh` erneut aus. |
| `certbot`: `Timeout during connect` / `Connection refused` | Port 80 ist von außen nicht erreichbar (Router, DS-Lite, Firewall), oder DNS zeigt woanders hin. Prüfe mit `dig +short api.example.com`, oder nimm die DNS-Prüfung (B.5). |
| `certbot`: `too many certificates already issued` | Rate-Limit von Let's Encrypt (5 identische Zertifikate pro Woche). Teste mit `--staging` bzw. `--dry-run`. |
| nginx: `permission denied` auf `/etc/letsencrypt/...` | nginx läuft nicht als root. Starte es mit `sudo brew services start nginx`. |
| nginx: `bind() to 0.0.0.0:80 failed` | Dasselbe Problem: Ports unter 1024 brauchen root. Lokal nimmst du 8443 (Variante A). |
| nginx: `unknown directive "http2"` | nginx ist älter als 1.25.1. Entferne `http2 on;` und nutze `listen 443 ssl http2;`. |
| nginx: `address already in use :8080` | Die Standardkonfiguration von Homebrew belegt 8080. Das Backend deshalb auf 8081 laufen lassen. |
| Mac ist nachts nicht erreichbar | Ruhezustand. Siehe B.1 (`pmset`). |
