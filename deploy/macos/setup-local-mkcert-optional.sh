#!/usr/bin/env bash
# OPTIONAL - only if Let's Encrypt is not possible (no internet / no domain).
# The recommended way is deploy/macos/setup-letsencrypt.sh.
#
# Local TLS for the social login backend on macOS:
# mkcert (free local CA) + Homebrew nginx on https://localhost:8443.
#
# Usage: deploy/macos/setup-local-mkcert-optional.sh [backend-port]   (default 8081)
set -euo pipefail

BACKEND_PORT="${1:-8081}"
REPO_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
CERT_DIR="$HOME/.local/share/social-login-tls"

command -v brew >/dev/null || { echo "Homebrew is required: https://brew.sh" >&2; exit 1; }
for pkg in nginx mkcert nss jq; do
  brew list --formula "$pkg" >/dev/null 2>&1 || brew install "$pkg"
done

BREW_PREFIX="$(brew --prefix)"
NGINX_DIR="$BREW_PREFIX/etc/nginx"
LOG_DIR="$BREW_PREFIX/var/log/nginx"

echo "==> Installing the local CA into the macOS keychain (asks for your password)"
mkcert -install

# Names in the certificate:
#   localhost/127.0.0.1/::1  macOS, iOS Simulator
#   10.0.2.2                 Android emulator (host loopback)
#   LAN IP                   physical devices in the same Wi-Fi
LAN_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
NAMES=(localhost 127.0.0.1 ::1 10.0.2.2)
[[ -n "$LAN_IP" ]] && NAMES+=("$LAN_IP")

mkdir -p "$CERT_DIR"
chmod 700 "$CERT_DIR"
mkcert -cert-file "$CERT_DIR/cert.pem" -key-file "$CERT_DIR/key.pem" "${NAMES[@]}"
chmod 600 "$CERT_DIR/key.pem"

mkdir -p "$NGINX_DIR/servers" "$LOG_DIR"
sed -e "s|__CERT_DIR__|$CERT_DIR|g" \
    -e "s|__LOG_DIR__|$LOG_DIR|g" \
    -e "s|__BACKEND__|127.0.0.1:$BACKEND_PORT|g" \
    "$REPO_DIR/deploy/nginx/social-login-local.conf" > "$NGINX_DIR/servers/social-login-local.conf"

nginx -t
brew services restart nginx

CA_PEM="$(mkcert -CAROOT)/rootCA.pem"
cat <<INFO

Done. nginx terminates TLS on https://localhost:8443 -> http://127.0.0.1:$BACKEND_PORT

1) Start the backend (in another terminal):
     cd "$REPO_DIR/backend"
     HOST=127.0.0.1 PORT=$BACKEND_PORT TRUSTED_PROXIES=127.0.0.1,::1 LOG_FORMAT=text LOG_LEVEL=debug \\
       dart run bin/server.dart

2) Check:
     curl --cacert "$CA_PEM" https://localhost:8443/healthz

3) App (debug builds): BACKEND_URL and the CA for Android:
     macOS / iOS Simulator:  https://localhost:8443/auth/social
     Android emulator:       https://10.0.2.2:8443/auth/social
     Device in Wi-Fi:        https://${LAN_IP:-<LAN-IP>}:8443/auth/social

     cd "$REPO_DIR/app"
     jq --rawfile ca "$CA_PEM" '.DEV_ROOT_CA_PEM = \$ca' config/social_login.json > /tmp/sl.json \\
       && mv /tmp/sl.json config/social_login.json

4) iOS Simulator (once per simulator):
     xcrun simctl keychain booted add-root-cert "$CA_PEM"

Never share $(mkcert -CAROOT)/rootCA-key.pem. Remove everything with: mkcert -uninstall
INFO
