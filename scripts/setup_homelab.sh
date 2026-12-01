#!/usr/bin/env bash
# Home lab (setup.sh --profile server): installs homelab/ to ~/homelab, creates its .env once,
# sets up the WireGuard server (wg0, peers via `wg-peer`), starts the docker compose stack
# (Caddy, AdGuard Home, and gluetun -> Proton VPN when a key is set) and configures AdGuard.
# Every run updates: config files rewritten when changed, images pulled, AdGuard re-checked.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$REPO_DIR/homelab"
DEST="${HOMELAB_DIR:-$HOME/homelab}"
WG_CONF=/etc/wireguard/wg0.conf

has_systemd() { [ -d /run/systemd/system ]; }

echo "=== Home lab files ($DEST) ==="
mkdir -p "$DEST"
write_if_changed "$DEST/compose.yaml" < "$SRC/compose.yaml"
write_if_changed "$DEST/Caddyfile" < "$SRC/Caddyfile"
write_if_changed "$DEST/bootstrap-adguard.sh" < "$SRC/bootstrap-adguard.sh"
chmod 755 "$DEST/bootstrap-adguard.sh"

if [ ! -f "$DEST/.env" ]; then
  lan_ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit }}' || true)
  password=$(head -c 24 /dev/urandom | base64 | tr -d '/+=' | head -c 20)
  sed -e "s|^LAB_IP=.*|LAB_IP=${lan_ip}|" -e "s|^ADGUARD_PASSWORD=.*|ADGUARD_PASSWORD=${password}|" \
    "$SRC/env.example" > "$DEST/.env"
  chmod 600 "$DEST/.env"
  echo "  Created $DEST/.env (LAB_IP=${lan_ip:-?}, AdGuard password generated)"
else
  # settings added to env.example later are appended with their defaults; values are kept
  added=0
  while IFS= read -r line; do
    key="${line%%=*}"
    if [[ "$line" =~ ^[A-Z_]+= ]] && ! grep -q "^${key}=" "$DEST/.env"; then
      echo "$line" >> "$DEST/.env"
      added=$((added + 1))
    fi
  done < "$SRC/env.example"
  if [ "$added" -gt 0 ]; then
    echo "  $DEST/.env kept ($added new setting(s) appended with defaults)"
  else
    echo "  $DEST/.env kept"
  fi
fi
set -a
# shellcheck disable=SC1091
. "$DEST/.env"
set +a
[ -n "${LAB_IP:-}" ] || warn "LAB_IP is empty in $DEST/.env — set this server's LAN address"

echo
echo "=== WireGuard (remote access) ==="
if sudo test -f "$WG_CONF"; then
  echo "  $WG_CONF exists (peers are kept; add devices with: wg-peer <name>)"
else
  sudo install -d -m 700 /etc/wireguard
  server_key=$(wg genkey)
  printf '%s\n' "[Interface]" \
    "# lab WireGuard server — devices are added with wg-peer; clients reach only this server" \
    "Address = 10.13.13.1/24" \
    "ListenPort = ${WG_PORT:-51820}" \
    "PrivateKey = $server_key" | sudo tee "$WG_CONF" >/dev/null
  sudo chmod 600 "$WG_CONF"
  echo "  Created $WG_CONF (10.13.13.1/24, UDP ${WG_PORT:-51820})"
fi
if has_systemd; then
  sudo systemctl enable --now wg-quick@wg0 >/dev/null 2>&1 && echo "  wg-quick@wg0 enabled" ||
    warn "could not start wg-quick@wg0 (kernel module missing?)"
else
  warn "no systemd (container?) — wg0 not started"
fi

echo
echo "=== Docker ==="
if has_systemd; then
  # AdGuard needs port 53; systemd-resolved's stub listener holds it when resolved runs
  if systemctl is-active --quiet systemd-resolved; then
    printf '[Resolve]\nDNSStubListener=no\n' | sudo install -D -m 644 /dev/stdin /etc/systemd/resolved.conf.d/no-stub-listener.conf
    sudo systemctl restart systemd-resolved
    echo "  systemd-resolved stub listener disabled (port 53 is AdGuard's)"
  fi
  sudo systemctl enable --now docker >/dev/null && echo "  docker enabled"
  if ! id -nG "$USER" | tr ' ' '\n' | grep -qx docker; then
    sudo usermod -aG docker "$USER"
    echo "  $USER added to the docker group (log in again to use docker without sudo)"
  fi
fi
DOCKER=(docker)
docker info >/dev/null 2>&1 || DOCKER=(sudo docker)

cd "$DEST"
"${DOCKER[@]}" compose config --quiet && echo "  compose.yaml valid"
if ! "${DOCKER[@]}" info >/dev/null 2>&1; then
  warn "docker daemon is not running (no systemd?) — stack not started"
  exit 0
fi

profiles=()
if [ -n "${PROTON_WIREGUARD_PRIVATE_KEY:-}" ]; then
  profiles=(--profile vpn)
  echo "  Proton VPN key set: gluetun enabled"
else
  echo "  Proton VPN off (set PROTON_WIREGUARD_PRIVATE_KEY in $DEST/.env to enable)"
fi
retry 3 "${DOCKER[@]}" compose "${profiles[@]}" pull --quiet
"${DOCKER[@]}" compose "${profiles[@]}" up -d --remove-orphans

echo
echo "=== AdGuard Home ==="
ADGUARD_URL=http://127.0.0.1:3000 bash "$DEST/bootstrap-adguard.sh"

cat <<EOF

=== Home lab ready ===
  https://${LAB_DOMAIN}            landing page
  https://adguard.${LAB_DOMAIN}    AdGuard Home (user ${ADGUARD_USER}, password in $DEST/.env)
  DNS for the network: point your router's DNS (or each device) to ${LAB_IP:-<LAB_IP>}
  HTTPS: trust $DEST/data/caddy/caddy/pki/authorities/local/root.crt once per device
  Remote access: wg-peer <device>  (forward UDP ${WG_PORT:-51820} on the router; set WG_ENDPOINT)
EOF
