#!/usr/bin/env bash
# Runs the real home-lab stack (homelab/) in an isolated compose project on spare ports and
# checks it end to end: AdGuard bootstrap (twice: idempotent, its own login removed), DNS
# rewrites, the labctl login in front of admin + AdGuard, WireGuard devices from the admin
# page, and password rotation logging sessions out. Needs docker.
#   bash tests/homelab_stack.sh        (KEEP=1 leaves the stack running)
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
DOMAIN="lab.test.home.arpa"
IP="192.0.2.10"     # TEST-NET-1: only used as the rewrite answer
HTTPS=18443
fails=0

compose() { docker compose --project-directory "$WORK" "$@"; }
rd() { compose exec -T labctl cat "$1" 2>/dev/null || true; }   # files root writes with mode 600

cleanup() {
  if [ -z "${KEEP:-}" ]; then
    compose down -v --remove-orphans >/dev/null 2>&1 || true
    # data/ and wg/ are written by the containers as root
    docker run --rm -v "$WORK":/w busybox:stable rm -rf /w/data /w/wg /w/wireguard >/dev/null 2>&1 || true
    rm -rf "$WORK"
  else
    echo "kept: $WORK"
  fi
}
trap cleanup EXIT

check() {
  local desc="$1"; shift
  if "$@"; then echo "  PASS: $desc"; else echo "  FAIL: $desc"; fails=$((fails + 1)); fi
}

if docker compose ls -q 2>/dev/null | grep -qx homelab; then
  echo "a compose project named 'homelab' is already running here — not touching it" >&2
  exit 1
fi

cp -r "$REPO_DIR/homelab/." "$WORK/"
cp "$REPO_DIR/my-scripts/wg-peer" "$WORK/wg-peer"
mkdir -p "$WORK/wg"
cat > "$WORK/.env" <<EOF
LAB_DOMAIN=$DOMAIN
LAB_IP=$IP
WG_ENDPOINT=vpn.example.invalid
WG_PORT=51820
PROTON_WIREGUARD_PRIVATE_KEY=
HOMELAB_DIR=$WORK
WG_DIR=$WORK/wg
CADDY_HTTP_PORT=18080
CADDY_HTTPS_PORT=$HTTPS
LABCTL_PORT=18090
ADGUARD_PORT=13000
EOF
# AdGuard DNS on a spare port (the real stack uses 53)
cat > "$WORK/compose.override.yaml" <<'EOF'
services:
  adguardhome:
    ports: !override
      - "127.0.0.1:15353:53/udp"
      - "127.0.0.1:13000:3000"
EOF

echo "### build + start"
check "compose file is valid" compose config --quiet
compose build --quiet labctl
server_key=$(docker run --rm --entrypoint wg homelab-labctl genkey)
printf '[Interface]\nAddress = 10.13.13.1/24\nListenPort = 51820\nPrivateKey = %s\n' "$server_key" > "$WORK/wg/wg0.conf"
chmod 600 "$WORK/wg/wg0.conf"
compose up -d --quiet-pull

set -a; . "$WORK/.env"; set +a
export ADGUARD_URL=http://127.0.0.1:13000
echo "### bootstrap AdGuard (first run)"
check "bootstrap first run" bash "$WORK/bootstrap-adguard.sh"
echo "### bootstrap AdGuard (re-run)"
out=$(bash "$WORK/bootstrap-adguard.sh" 2>&1) || true
echo "$out" | sed 's/^/    /'
check "re-run changes nothing" grep -q "already set" <<<"$out"
check "AdGuard has no login of its own (lab login covers it)" \
  test "$(curl -s -o /dev/null -w '%{http_code}' "$ADGUARD_URL/control/status")" = 200

echo "### DNS"
answer=$(docker run --rm --network homelab_default busybox:stable nslookup "adguard.$DOMAIN" adguardhome 2>/dev/null | awk '/^Address/ {a=$NF} END {print a}')
echo "    adguard.$DOMAIN -> $answer"
check "AdGuard answers *.$DOMAIN with LAB_IP" test "$answer" = "$IP"

# curl from the host network namespace, where Caddy listens
JAR=/w/jar
hc() { # hc <args...>: curl as a browser on the LAN would, cookies kept in $WORK/jar
  docker run --rm --network host --user "$(id -u):$(id -g)" -v "$WORK":/w curlimages/curl:latest -sk \
    --resolve "admin.$DOMAIN:$HTTPS:127.0.0.1" --resolve "adguard.$DOMAIN:$HTTPS:127.0.0.1" \
    -b "$JAR" -c "$JAR" "$@"
}
ADMIN="https://admin.$DOMAIN:$HTTPS"
ORIGIN=(-H "Origin: $ADMIN")
touch "$WORK/jar"; chmod 666 "$WORK/jar"

echo "### login gate"
loc=$(hc -o /dev/null -w '%{redirect_url}' "https://adguard.$DOMAIN:$HTTPS/")
echo "    adguard without login -> $loc"
check "AdGuard needs the lab login" grep -q "^$ADMIN/login?next=" <<<"$loc"
check "login page says no password yet" grep -q "No admin password is set" <<<"$(hc "$ADMIN/login")"

PW1="first-password-$(date +%s)-x"
compose exec -T labctl labctl passwd <<<"$PW1" >/dev/null
hc -o /dev/null "${ORIGIN[@]}" --data-urlencode "password=nope" "$ADMIN/login"
check "wrong password refused" bash -c '! grep -q lab_session "$1"' _ "$WORK/jar"
check "cross-site login refused (403)" test "$(hc -o /dev/null -w '%{http_code}' -H 'Origin: https://evil.example' --data-urlencode "password=$PW1" "$ADMIN/login")" = 403
code=$(hc -o /dev/null -w '%{http_code}' "${ORIGIN[@]}" --data-urlencode "password=$PW1" "$ADMIN/login")
check "login with the password" test "$code" = 303
status_page=$(hc "$ADMIN/")
check "status page lists the services" bash -c 'grep -q caddy <<<"$1" && grep -q adguardhome <<<"$1" && grep -q labctl <<<"$1"' _ "$status_page"
check "AdGuard opens with the lab login" test "$(hc -o /dev/null -w '%{http_code}' "https://adguard.$DOMAIN:$HTTPS/")" = 200

echo "### WireGuard devices from the admin page"
loc=$(hc -o /dev/null -w '%{redirect_url}' "${ORIGIN[@]}" --data-urlencode "name=phone" "$ADMIN/wireguard/add")
check "add device redirects to its QR page" grep -q "/wireguard/show?name=phone" <<<"$loc"
show=$(hc "$ADMIN/wireguard/show?name=phone")
check "QR code rendered" grep -q "<svg" <<<"$show"
client=$(rd "$WORK/wireguard/phone.conf")
check "client config: endpoint, address, DNS" bash -c 'grep -q "Endpoint = vpn.example.invalid:51820" <<<"$1" && grep -q "Address = 10.13.13.2/32" <<<"$1" && grep -q "DNS = 10.13.13.1" <<<"$1"' _ "$client"
check "server config has the peer" grep -qx "# peer: phone" <<<"$(rd "$WORK/wg/wg0.conf")"
check "device listed" grep -q "phone" <<<"$(hc "$ADMIN/wireguard")"
hc -o /dev/null "${ORIGIN[@]}" --data-urlencode "name=phone" "$ADMIN/wireguard/remove"
check "device removed" bash -c '! grep -q "# peer: phone" <<<"$1" && [ -z "$2" ]' _ "$(rd "$WORK/wg/wg0.conf")" "$(rd "$WORK/wireguard/phone.conf")"

echo "### settings never show secrets"
compose exec -T labctl sh -c "sed -i 's/^PROTON_WIREGUARD_PRIVATE_KEY=.*/PROTON_WIREGUARD_PRIVATE_KEY=topsecretkey/' $WORK/.env"
check "secret not in the settings page" bash -c '! grep -q topsecretkey <<<"$1" && grep -q PROTON_WIREGUARD_PRIVATE_KEY <<<"$1"' _ "$(hc "$ADMIN/settings")"
compose exec -T labctl sh -c "sed -i 's/^PROTON_WIREGUARD_PRIVATE_KEY=.*/PROTON_WIREGUARD_PRIVATE_KEY=/' $WORK/.env"

echo "### rotation"
compose exec -T labctl labctl passwd <<<"second-password-$(date +%s)-y" >/dev/null
check "old session logged out after rotation" test "$(hc -o /dev/null -w '%{http_code}' "$ADMIN/")" = 303
check "AdGuard locked again after rotation" test "$(hc -o /dev/null -w '%{http_code}' "https://adguard.$DOMAIN:$HTTPS/")" = 302

echo "### results: $fails failure(s)"
[ "$fails" = 0 ]
