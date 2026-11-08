#!/usr/bin/env bash
# Free, publicly trusted TLS certificate (Let's Encrypt) for the social login
# backend on macOS - via DNS challenge, so NO open ports are required.
#
#   deploy/macos/setup-letsencrypt.sh dev.meinprojekt.dedyn.io [backend-port]
#
# Requirements (see docs/tls-setup.md):
#   * Homebrew (https://brew.sh)
#   * a domain at deSEC (https://desec.io, free *.dedyn.io) and an API token
#   * a DNS A record for the host name pointing to this Mac (LAN or public IP)
#
# Environment:
#   LE_EMAIL=you@example.com   optional, for account recovery (recommended)
#   LE_STAGING=1               use Let's Encrypt staging (testing, untrusted cert)
#
# What it changes on this Mac (asks for your password via sudo):
#   /opt/certbot                         certbot in its own Python venv
#   /etc/letsencrypt/                    certificates + deSEC token (root only)
#   $(brew --prefix)/etc/nginx/servers/social-login.conf
#   /Library/LaunchDaemons/com.example.certbot-renew.plist  (auto renewal)
#   nginx is (re)started as root (needed for ports 80/443 and the key files)
set -euo pipefail

DOMAIN="${1:-}"
BACKEND_PORT="${2:-8081}"
REPO_DIR="$(cd "$(dirname "$0")/../.." && pwd)"

if [[ -z "$DOMAIN" || ! "$DOMAIN" =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]]; then
  echo "Usage: $0 <host name, e.g. dev.meinprojekt.dedyn.io> [backend-port]" >&2
  exit 1
fi
[[ "$BACKEND_PORT" =~ ^[0-9]+$ ]] || { echo "Invalid port" >&2; exit 1; }
command -v brew >/dev/null || { echo "Homebrew is required: https://brew.sh" >&2; exit 1; }

BREW_PREFIX="$(brew --prefix)"
NGINX_DIR="$BREW_PREFIX/etc/nginx"
LOG_DIR="$BREW_PREFIX/var/log/nginx"
ACME_ROOT="$BREW_PREFIX/var/www/acme"
CERTBOT=/opt/certbot/bin/certbot
CREDENTIALS=/etc/letsencrypt/desec.ini

echo "==> 1/6 Installing nginx and Python (Homebrew)"
for pkg in nginx python; do
  brew list --formula "$pkg" >/dev/null 2>&1 || brew install "$pkg"
done
PYTHON="$BREW_PREFIX/bin/python3"

echo "==> 2/6 Installing certbot + deSEC plugin into /opt/certbot (official pip method)"
if [[ ! -x "$CERTBOT" ]]; then
  sudo "$PYTHON" -m venv /opt/certbot
fi
sudo /opt/certbot/bin/pip install --quiet --upgrade pip certbot certbot-dns-desec

echo "==> 3/6 deSEC API token"
sudo mkdir -p /etc/letsencrypt
sudo chmod 700 /etc/letsencrypt
if sudo test -f "$CREDENTIALS"; then
  echo "    using existing $CREDENTIALS"
else
  echo "    DANGER: this token can change your DNS. Use a dedicated token,"
  echo "    restricted to this domain if deSEC offers it. It is stored root-only."
  read -rsp "    Paste deSEC token (input hidden): " TOKEN; echo
  [[ -n "$TOKEN" ]] || { echo "No token given" >&2; exit 1; }
  printf 'dns_desec_token = %s\n' "$TOKEN" | sudo sh -c "umask 077 && cat > '$CREDENTIALS'"
  unset TOKEN
fi

echo "==> 4/6 Requesting the certificate from Let's Encrypt (DNS challenge)"
echo "    By continuing you accept the Let's Encrypt Subscriber Agreement:"
echo "    https://letsencrypt.org/repository/"
read -rp "    Continue? [y/N] " OK
[[ "$OK" == "y" || "$OK" == "Y" ]] || exit 1

ARGS=(certonly --non-interactive --agree-tos
      --authenticator dns-desec --dns-desec-credentials "$CREDENTIALS"
      -d "$DOMAIN"
      --deploy-hook "$BREW_PREFIX/bin/nginx -s reload")
if [[ -n "${LE_EMAIL:-}" ]]; then
  ARGS+=(--email "$LE_EMAIL")
else
  # Without an e-mail the Let's Encrypt account cannot be recovered.
  # Let's Encrypt no longer sends expiry e-mails anyway.
  ARGS+=(--register-unsafely-without-email)
fi
[[ -n "${LE_STAGING:-}" ]] && ARGS+=(--staging)
sudo "$CERTBOT" "${ARGS[@]}"

echo "==> 5/6 Configuring nginx"
mkdir -p "$NGINX_DIR/servers" "$LOG_DIR"
sudo mkdir -p "$ACME_ROOT"
sed -e "s|api\.example\.com|$DOMAIN|g" \
    -e "s|__ACME_ROOT__|$ACME_ROOT|g" \
    -e "s|__LOG_DIR__|$LOG_DIR|g" \
    -e "s|127\.0\.0\.1:8081|127.0.0.1:$BACKEND_PORT|g" \
    "$REPO_DIR/deploy/nginx/social-login-public.conf" > "$NGINX_DIR/servers/social-login.conf"
sudo "$BREW_PREFIX/bin/nginx" -t
# Never run nginx both as user and as root.
brew services stop nginx >/dev/null 2>&1 || true
sudo brew services restart nginx

echo "==> 6/6 Automatic renewal (LaunchDaemon, twice a day)"
PLIST=/Library/LaunchDaemons/com.example.certbot-renew.plist
sed -e "s|/opt/homebrew/bin/nginx|$BREW_PREFIX/bin/nginx|g" \
    "$REPO_DIR/deploy/macos/com.example.certbot-renew.plist" | sudo tee "$PLIST" >/dev/null
sudo chown root:wheel "$PLIST"
sudo chmod 644 "$PLIST"
sudo launchctl bootout system "$PLIST" 2>/dev/null || true
sudo launchctl bootstrap system "$PLIST"
sudo "$CERTBOT" renew --dry-run --quiet && echo "    renewal dry-run OK"

cat <<INFO

Done: https://$DOMAIN  ->  nginx  ->  http://127.0.0.1:$BACKEND_PORT

Next steps:
  1) Start the backend (only on localhost!):
       cd "$REPO_DIR/backend"
       HOST=127.0.0.1 PORT=$BACKEND_PORT TRUSTED_PROXIES=127.0.0.1,::1 LOG_FORMAT=text LOG_LEVEL=debug \\
         dart run bin/server.dart
  2) Test:   curl https://$DOMAIN/healthz
  3) App:    "BACKEND_URL": "https://$DOMAIN/auth/social"   (app/config/social_login.json)

If devices in your Wi-Fi cannot resolve $DOMAIN: allow it in your router's
DNS rebind protection (Fritz!Box: Heimnetz > Netzwerk > Netzwerkeinstellungen).
INFO
