# HTTPS für das Backend mit Let's Encrypt

Die App spricht das Backend **nur über HTTPS** an. Diese Anleitung beschreibt, wie du ein kostenloses, überall vertrauenswürdiges Zertifikat von [Let's Encrypt](https://letsencrypt.org) bekommst und mit nginx vor das Backend stellst: auf macOS (Schwerpunkt) und auf Linux.

> Neu in dem Thema? Lies zuerst die [Einsteiger-Anleitung](howto-einsteiger.md). Sie führt Schritt für Schritt durch alles.

## Wie das aussieht

```mermaid
flowchart LR
    APP["📱 App<br/>Simulator, Emulator, Gerät"] -->|"HTTPS :443<br/>Let's-Encrypt-Zertifikat"| NGINX["nginx<br/>TLS, Rate-Limit,<br/>setzt X-Forwarded-For"]
    NGINX -->|"HTTP, nur lokal<br/>127.0.0.1:8081"| BE["Backend"]
    CB["certbot<br/>(erneuert automatisch)"] -.->|"Zertifikat"| NGINX
```

* **nginx** nimmt die verschlüsselte Verbindung an und reicht sie an das Backend weiter. Das Backend ist nur auf dem eigenen Rechner (`127.0.0.1`) erreichbar.
* **certbot** holt das Zertifikat bei Let's Encrypt und erneuert es automatisch.
* Damit Let's Encrypt ein Zertifikat ausstellt, musst du beweisen, dass dir die Domain gehört. Wir nutzen dafür die **DNS-Prüfung**: certbot legt kurz einen TXT-Eintrag in deinem DNS an. Dafür sind **keine offenen Ports** nötig, und das Verfahren funktioniert auch für einen Rechner im Heimnetz.

```mermaid
sequenceDiagram
    participant C as certbot (dein Mac)
    participant LE as Let's Encrypt
    participant DNS as DNS-Anbieter (deSEC)
    C->>LE: Zertifikat für dev.meinprojekt.dedyn.io?
    LE-->>C: Beweise es: setze TXT _acme-challenge = „abc…“
    C->>DNS: TXT-Eintrag anlegen (per API-Token)
    LE->>DNS: TXT-Eintrag prüfen
    LE-->>C: Zertifikat (90 Tage gültig)
    C->>DNS: TXT-Eintrag wieder entfernen
    Note over C: erneuert zweimal täglich bei Bedarf
```

## Welche Variante?

| Ziel | Hostname zeigt auf | Offene Ports | Abschnitt |
|---|---|---|---|
| **Entwicklung**: App im Simulator, Emulator oder auf Geräten im WLAN | WLAN-IP des Macs, z. B. `192.168.178.20` | keine | [1](#1-domain-und-dns-token-besorgen), [2](#2-macos-einrichten) |
| **Betrieb**: erreichbar aus dem Internet, alle Anbieter inklusive Bridge | öffentliche IP des Servers | 443, ggf. 80 | [1](#1-domain-und-dns-token-besorgen), [2](#2-macos-einrichten) bzw. [3](#3-linux-server), dazu [4](#4-öffentlich-erreichbar-machen) |
| Optional: kein eigener Server | – | keine | [Anhang A: Cloudflare Tunnel](#anhang-a-optional-cloudflare-tunnel) |
| Optional: ohne Internet oder Domain | – | keine | [Anhang B: eigene Zertifikate (mkcert)](#anhang-b-optional-eigene-zertifikate-mit-mkcert) |

> [!IMPORTANT]
> **Welche Anbieter brauchen eine öffentliche Erreichbarkeit?** Google, Microsoft, GitHub, X und Apple (iPhone/Mac) funktionieren auch in der Entwicklungsvariante, denn dort ruft nur die App das Backend auf. **Facebook, Amazon, LinkedIn und Apple auf Android** leiten den Browser des Nutzers über die Bridge des Backends (`/auth/bridge/…`). Das klappt nur, wenn der Server aus dem Internet erreichbar ist (Abschnitt 4).

---

## 0. Backend vorbereiten

Das Backend lauscht **nur auf `127.0.0.1`** und vertraut der Client-IP nur, wenn sie von nginx kommt:

```bash
cd backend
dart pub get
HOST=127.0.0.1 PORT=8081 TRUSTED_PROXIES=127.0.0.1,::1 LOG_FORMAT=text LOG_LEVEL=debug \
  dart run bin/server.dart
```

> [!CAUTION]
> * `HOST=0.0.0.0` würde das Backend **ohne TLS** im Netz erreichbar machen. Wenn nginx davor steht, verwende immer `127.0.0.1`.
> * In `TRUSTED_PROXIES` gehört **nur** nginx (`127.0.0.1,::1`). Mehr Einträge erlauben es Clients, ihre IP im Audit-Log zu fälschen.

Wir verwenden Port **8081**, weil die Standardkonfiguration von Homebrew-nginx Port 8080 belegt.

---

## 1. Domain und DNS-Token besorgen

Du brauchst einen Hostnamen und einen DNS-Anbieter mit API. Kostenlos und datenschutzfreundlich ist **[deSEC](https://desec.io)**, ein gemeinnütziger Verein aus Berlin. Dort bekommst du kostenlos eine Subdomain unter `dedyn.io`.

1. Lege bei desec.io ein Konto an und erstelle eine Domain, z. B. `meinprojekt.dedyn.io`.
2. Lege in deSEC einen **DNS-Eintrag** an:
   * Typ `A`, Name (Subname) `dev`, Wert = IP-Adresse deines Macs, z. B. `192.168.178.20`.
     * Die IP im WLAN zeigt `ipconfig getifaddr en0` im Terminal.
     * Für den öffentlichen Betrieb trägst du stattdessen die öffentliche IP ein (Abschnitt 4).
   * Ergebnis: `dev.meinprojekt.dedyn.io` zeigt auf deinen Mac.
3. Erstelle unter *Token Management* einen **neuen Token** nur für certbot.

> [!CAUTION]
> **Der Token kann deine DNS-Einträge ändern.** Wer ihn hat, kann Zertifikate auf deinen Namen ausstellen und deinen Verkehr umleiten.
> * Verwende einen eigenen Token nur für certbot und beschränke ihn, wenn deSEC das anbietet (Token-Policies), auf diese Domain bzw. auf TXT-Einträge.
> * Schicke ihn nie per Chat oder E-Mail und lege ihn nicht ins Repository. Das Skript speichert ihn nur für root lesbar unter `/etc/letsencrypt/desec.ini`.
> * Bei Verdacht auf ein Leck löschst du den Token in deSEC sofort.

> [!WARNING]
> **Der Hostname wird öffentlich.** Alle Zertifikate werden in öffentlichen Logs (Certificate Transparency, z. B. crt.sh) aufgeführt. Wähle keinen vertraulichen Namen. Auch die interne IP im DNS-Eintrag ist öffentlich sichtbar. Das ist harmlos, sollte dir aber bewusst sein.

> [!WARNING]
> **Die WLAN-IP darf sich nicht ändern.** Richte im Router eine feste IP für den Mac ein (bei der Fritz!Box: *Heimnetz → Netzwerk → Gerät bearbeiten → „Diesem Netzwerkgerät immer die gleiche IPv4-Adresse zuweisen“*). Sonst zeigt der DNS-Eintrag irgendwann ins Leere.

**Eigene Domain statt deSEC?** Das geht genauso, wenn dein DNS-Anbieter ein certbot-Plugin hat (z. B. Cloudflare, Hetzner, IONOS, OVH, Route 53). Dann ersetzt du in Abschnitt 2 und 3 `certbot-dns-desec` durch das passende Plugin.

---

## 2. macOS einrichten

### 2.1 Automatisch mit dem Skript (empfohlen)

```bash
LE_EMAIL=du@example.com deploy/macos/setup-letsencrypt.sh dev.meinprojekt.dedyn.io
```

Das Skript fragt nach deinem Mac-Passwort (sudo), nach dem deSEC-Token (die Eingabe ist unsichtbar) und nach der Zustimmung zu den Nutzungsbedingungen von Let's Encrypt. Dann richtet es ein:

1. nginx und Python über Homebrew.
2. certbot mit dem deSEC-Plugin in `/opt/certbot` (das offizielle pip-Verfahren von certbot).
3. Den Token in `/etc/letsencrypt/desec.ini` (Rechte 600, nur root).
4. Das Zertifikat per DNS-Prüfung.
5. Die nginx-Konfiguration `$(brew --prefix)/etc/nginx/servers/social-login.conf` und den Neustart von nginx als root.
6. Die **automatische Erneuerung** als LaunchDaemon (zweimal täglich), samt Probelauf (`--dry-run`).

Zum Ausprobieren setzt du `LE_STAGING=1`. Dann kommt das Zertifikat aus der Testumgebung von Let's Encrypt. Es ist nicht vertrauenswürdig, zählt aber auch nicht gegen die Ausstellungslimits.

### 2.2 Manuell (was das Skript macht)

```bash
# Werkzeuge
brew install nginx python
sudo "$(brew --prefix)/bin/python3" -m venv /opt/certbot
sudo /opt/certbot/bin/pip install --upgrade pip certbot certbot-dns-desec

# Token (Rechte 600, nur root)
sudo mkdir -p /etc/letsencrypt && sudo chmod 700 /etc/letsencrypt
sudo sh -c 'umask 077 && cat > /etc/letsencrypt/desec.ini'   # Zeile eintippen: dns_desec_token = <TOKEN>, dann Ctrl-D

# Zertifikat
sudo /opt/certbot/bin/certbot certonly \
  --authenticator dns-desec --dns-desec-credentials /etc/letsencrypt/desec.ini \
  -d dev.meinprojekt.dedyn.io --email du@example.com --agree-tos \
  --deploy-hook "$(brew --prefix)/bin/nginx -s reload"
# -> /etc/letsencrypt/live/dev.meinprojekt.dedyn.io/fullchain.pem + privkey.pem
```

**nginx:** Kopiere [`deploy/nginx/social-login-public.conf`](../deploy/nginx/social-login-public.conf) nach `$(brew --prefix)/etc/nginx/servers/social-login.conf` und ersetze die Platzhalter:

| Platzhalter | Wert auf einem Apple-Silicon-Mac |
|---|---|
| `api.example.com` (4 Stellen) | `dev.meinprojekt.dedyn.io` |
| `__ACME_ROOT__` | `/opt/homebrew/var/www/acme` |
| `__LOG_DIR__` | `/opt/homebrew/var/log/nginx` |

Auf Intel-Macs steht `/usr/local` statt `/opt/homebrew`. Anschließend:

```bash
sudo nginx -t
brew services stop nginx 2>/dev/null; sudo brew services restart nginx
```

**Automatische Erneuerung:**

```bash
sudo cp deploy/macos/com.example.certbot-renew.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/com.example.certbot-renew.plist
sudo chmod 644 /Library/LaunchDaemons/com.example.certbot-renew.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/com.example.certbot-renew.plist
sudo /opt/certbot/bin/certbot renew --dry-run
```

> [!IMPORTANT]
> **Warum läuft nginx als root?** Die Ports 80 und 443 sowie die Schlüsseldateien in `/etc/letsencrypt` sind nur für root zugänglich. nginx startet als root, die Worker-Prozesse, die die Anfragen bearbeiten, laufen aber als `nobody`. Starte nginx **nie gleichzeitig** als Benutzer (`brew services start`) und als root (`sudo brew services start`), sonst blockieren sich die Instanzen.

> [!WARNING]
> **Ohne Erneuerung fällt alles aus.** Zertifikate sind 90 Tage gültig, und die Laufzeit sinkt ab 2027 schrittweise auf 45 Tage. Let's Encrypt verschickt keine Erinnerungs-E-Mails mehr. Prüfe ab und zu das Ablaufdatum:
> `sudo /opt/certbot/bin/certbot certificates`

### 2.3 Router: DNS-Rebind-Schutz

Viele Router, auch die Fritz!Box, blockieren aus Sicherheitsgründen DNS-Antworten, die auf interne IPs (`192.168.…`) zeigen. Geräte im WLAN finden `dev.meinprojekt.dedyn.io` dann nicht. Trage den Namen als Ausnahme ein, bei der Fritz!Box unter *Heimnetz → Netzwerk → Netzwerkeinstellungen → DNS-Rebind-Schutz*.

> [!CAUTION]
> Trage dort **nur genau diesen Hostnamen** ein, keine ganze Domain und keine Platzhalter. Der Schutz verhindert, dass bösartige Webseiten über DNS auf Geräte in deinem Heimnetz zugreifen.

### 2.4 Backend als Dienst (optional)

Damit das Backend nach einem Neustart von selbst startet: [`deploy/macos/com.example.social-login-backend.plist`](../deploy/macos/com.example.social-login-backend.plist) (LaunchAgent). Die Anleitung steht in der Datei. Rotation und Aufbewahrungsfrist des Audit-Logs regelt [`deploy/macos/newsyslog-social-login.conf`](../deploy/macos/newsyslog-social-login.conf) (30 Tage).

> [!CAUTION]
> Secrets (`.p8`-Schlüssel, Client-Secrets) übergibst du als Dateien (`*_FILE`) mit Rechten `600`, **nicht direkt in der plist**, denn die ist für alle Benutzer des Macs lesbar.

---

## 3. Linux-Server

Unter Debian oder Ubuntu ist das Vorgehen dasselbe, nur die Pfade unterscheiden sich:

```bash
sudo apt install nginx python3-venv
sudo python3 -m venv /opt/certbot
sudo /opt/certbot/bin/pip install --upgrade pip certbot certbot-dns-desec
sudo ln -sf /opt/certbot/bin/certbot /usr/local/bin/certbot

sudo mkdir -p /etc/letsencrypt && sudo chmod 700 /etc/letsencrypt
sudo sh -c 'umask 077 && cat > /etc/letsencrypt/desec.ini'   # dns_desec_token = <TOKEN>
sudo certbot certonly --authenticator dns-desec --dns-desec-credentials /etc/letsencrypt/desec.ini \
  -d api.meinprojekt.dedyn.io --email du@example.com --agree-tos \
  --deploy-hook "systemctl reload nginx"
```

* **nginx:** Kopiere `deploy/nginx/social-login-public.conf` nach `/etc/nginx/sites-enabled/`. Dabei ersetzt du `__ACME_ROOT__` durch `/var/www/acme` und `__LOG_DIR__` durch `/var/log/nginx`. Prüfe mit `sudo nginx -t` und lade mit `sudo systemctl reload nginx` neu.
* **Erneuerung:** Bei der pip-Installation gibt es keinen Timer. Lege einen Cronjob an, wie ihn die certbot-Dokumentation empfiehlt:

  ```bash
  echo "17 3,15 * * * root /opt/certbot/bin/certbot renew -q" | sudo tee /etc/cron.d/certbot
  ```

* **Backend als Dienst:** [`deploy/linux/social-login-backend.service`](../deploy/linux/social-login-backend.service) (systemd mit Härtung), Log-Rotation über [`deploy/linux/logrotate-social-login`](../deploy/linux/logrotate-social-login).

---

## 4. Öffentlich erreichbar machen

Das ist nur für den Betrieb nötig bzw. für Facebook, Amazon, LinkedIn und Apple auf Android.

1. Ändere den DNS-Eintrag `A` (IPv4) und/oder `AAAA` (IPv6) auf die **öffentliche** IP. Bei wechselnder Heim-IP aktualisiert die Fritz!Box ihn als DynDNS-Client automatisch (deSEC unterstützt DynDNS).
2. Richte im Router eine Portweiterleitung für **443** (und optional 80 für die Umleitung auf HTTPS) auf den Mac bzw. Server ein.
3. Trage bei den Anbietern als Redirect-URI `https://<host>/auth/bridge/<provider>` ein, und dieselbe URI im Backend unter `<PROVIDER>_REDIRECT_URIS`.

> [!CAUTION]
> **Eine Portweiterleitung macht deinen Rechner aus dem Internet erreichbar.**
> * Leite **nur** 443 (und 80) weiter, **nie** 8081 (das Backend direkt) oder andere Ports wie SSH oder Bildschirmfreigabe.
> * Halte macOS, nginx und das Backend aktuell (`brew upgrade`) und aktiviere die Firewall (*Systemeinstellungen → Netzwerk → Firewall*).
> * Ein Heim-Mac ist kein Rechenzentrum. Für den echten Betrieb ist ein kleiner Linux-Server bei einem Hoster die robustere Wahl.

> [!WARNING]
> **DS-Lite:** Viele deutsche Anschlüsse haben keine eigene öffentliche IPv4-Adresse. Dann funktioniert nur IPv6 (`AAAA`-Eintrag, Freigabe in der Fritz!Box). Ist das nicht möglich, bleibt ein Cloudflare Tunnel (Anhang A).

> [!WARNING]
> **Der Mac darf nicht schlafen**, sonst ist der Server nicht erreichbar:
> `sudo pmset -a sleep 0 disksleep 0 autorestart 1`

---

## 5. App konfigurieren

In `app/config/social_login.json`:

```json
{ "BACKEND_URL": "https://dev.meinprojekt.dedyn.io/auth/social" }
```

Das funktioniert unverändert im iOS-Simulator, im Android-Emulator, auf Geräten im WLAN und auf dem Mac. Weil das Zertifikat von Let's Encrypt kommt, musst du **nichts** auf den Geräten installieren. Den Eintrag `DEV_ROOT_CA_PEM` brauchst du nur bei eigenen Zertifikaten (Anhang B).

---

## 6. Prüfen

```bash
H=dev.meinprojekt.dedyn.io

# 1. Erreichbar, gültiges Zertifikat (ohne -k!)
curl https://$H/healthz

# 2. Ablaufdatum und Aussteller
echo | openssl s_client -connect $H:443 -servername $H 2>/dev/null | openssl x509 -noout -issuer -enddate

# 3. Alte Protokolle werden abgelehnt (erwartet: "alert protocol version")
openssl s_client -connect $H:443 -tls1_1 -cipher 'DEFAULT:@SECLEVEL=0' </dev/null

# 4. Gefälschte Client-IP wird ignoriert (im Audit-Log steht die echte IP, nicht 6.6.6.6)
curl -X POST -H 'content-type: application/json' -H 'X-Forwarded-For: 6.6.6.6' -d '{}' https://$H/auth/social
tail -1 backend/logs/audit.jsonl

# 5. Keine Codes im nginx-Log
curl -s -o /dev/null "https://$H/auth/bridge/apple?code=TEST&state=x"
grep -c 'code=TEST' "$(brew --prefix)/var/log/nginx/social-login.access.log"   # erwartet: 0

# 6. Öffentlicher Server: Bewertung extern
#    https://www.ssllabs.com/ssltest/   -> Ziel: A oder besser
```

Die Prüfungen 1 sowie 3 bis 5 habe ich mit der Vorlage und nginx unter Linux nachgestellt.

---

## 7. Fehlerbehebung

| Symptom | Ursache und Lösung |
|---|---|
| certbot: `DNS problem: NXDOMAIN` / Prüfung schlägt fehl | Token falsch, Domain nicht bei deSEC, oder der TXT-Eintrag war noch nicht verteilt. Wiederhole den Versuch nach ein paar Minuten. Mit `LE_STAGING=1` testen, um die Limits zu schonen. |
| certbot: `too many certificates already issued` | Ausstellungslimit (5 gleiche Zertifikate pro Woche). Warte, und teste künftig mit `--staging`. |
| `curl: Could not resolve host` (im WLAN) | DNS-Rebind-Schutz des Routers (Abschnitt 2.3), oder der A-Eintrag fehlt. Prüfe mit `dig +short $H`. |
| `curl` / App: Zeitüberschreitung | Falsche IP im DNS (WLAN-IP geändert?), Mac im Ruhezustand, Firewall blockiert nginx, oder es fehlt die Portweiterleitung (öffentlich). |
| `502 Bad Gateway` | Das Backend läuft nicht oder auf einem anderen Port. Prüfe mit `curl http://127.0.0.1:8081/healthz`. |
| nginx: `permission denied` auf `/etc/letsencrypt/…` | nginx läuft nicht als root. Starte es mit `sudo brew services restart nginx`. |
| nginx: `bind() to 0.0.0.0:443 failed (48: Address already in use)` | nginx läuft doppelt (als Benutzer und als root). Führe `brew services stop nginx` aus, dann `sudo brew services restart nginx`. |
| nginx: `unknown directive "http2"` | nginx ist älter als 1.25.1. Entferne `http2 on;` und schreibe `listen 443 ssl http2;`. |
| Im Audit-Log steht immer `127.0.0.1` | `TRUSTED_PROXIES` fehlt beim Backend. |
| App: `HandshakeException` | Das Zertifikat passt nicht zum Namen in `BACKEND_URL` (verwende den Hostnamen, nicht die IP), oder das Zertifikat ist abgelaufen. |
| App: `Backend endpoint must be an absolute https URL` | `BACKEND_URL` beginnt mit `http://`. |

---

## Anhang A (optional): Cloudflare Tunnel

Ohne eigenen Server und ohne offene Ports. Cloudflare stellt das Zertifikat bereit, nginx ist nicht nötig.

```bash
brew install cloudflared
cloudflared tunnel --url http://127.0.0.1:8081
# -> https://<zufall>.trycloudflare.com   (ändert sich bei jedem Start; nur zum Testen)
```

Feste Adresse mit eigener Domain bei Cloudflare: `cloudflared tunnel login`, `create`, `route dns`, `run`.

> [!CAUTION]
> **Die Verschlüsselung endet bei Cloudflare.** Cloudflare sieht Login-Codes und Profildaten im Klartext. Für Tests ist das in Ordnung. Für den Betrieb mit echten Nutzerdaten brauchst du einen Auftragsverarbeitungsvertrag, besser ist aber Let's Encrypt auf einem eigenen Server.

Mit `TRUSTED_PROXIES=127.0.0.1,::1` übernimmt das Backend die Client-IP, die `cloudflared` in `X-Forwarded-For` mitliefert. Prüfe nach dem ersten Login im Audit-Log, ob die echte IP erscheint.

## Anhang B (optional): eigene Zertifikate mit mkcert

**Nur für den Fall, dass Let's Encrypt nicht möglich ist** (kein Internet, keine Domain). mkcert erzeugt eine eigene Zertifizierungsstelle auf deinem Mac. Jedes Gerät muss ihr ausdrücklich vertrauen.

```bash
deploy/macos/setup-local-mkcert-optional.sh
```

Das Skript erzeugt Zertifikate für `localhost`, `10.0.2.2` (Android-Emulator) und die WLAN-IP und startet nginx auf `https://localhost:8443`. Danach müssen die Geräte der CA vertrauen:

| Gerät | So vertraut es der CA |
|---|---|
| macOS | automatisch |
| iOS-Simulator | `xcrun simctl keychain booted add-root-cert "$(mkcert -CAROOT)/rootCA.pem"` |
| iPhone/iPad | `rootCA.pem` per AirDrop schicken, das Profil installieren, dann unter *Einstellungen → Allgemein → Info → Zertifikatsvertrauenseinstellungen* aktivieren |
| Android (Emulator/Gerät) | Dart ignoriert auf Android selbst installierte CAs. Die Demo-App lädt die CA deshalb **nur in Debug-Builds** aus `DEV_ROOT_CA_PEM`: `jq --rawfile ca "$(mkcert -CAROOT)/rootCA.pem" '.DEV_ROOT_CA_PEM=$ca' config/social_login.json` |

> [!CAUTION]
> **`rootCA-key.pem` ist hochgefährlich.** Wer diese Datei hat, kann Zertifikate für **jede** Website ausstellen, denen dein Mac und deine Testgeräte vertrauen, auch für deine Bank. Gib sie nie weiter und sichere sie nicht in der Cloud. Wenn du fertig bist:
> * `mkcert -uninstall` ausführen,
> * auf iOS-Geräten das Profil löschen,
> * `DEV_ROOT_CA_PEM` aus der Konfiguration entfernen.

Bridge-Anbieter (Facebook, Amazon, LinkedIn, Apple auf Android) funktionieren mit dieser Variante **nicht**, weil sie eine öffentliche HTTPS-Adresse verlangen.
