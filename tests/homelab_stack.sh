#!/usr/bin/env bash
# Runs the real home-lab stack (homelab/compose.yaml) in an isolated compose project on
# spare host ports, configures AdGuard twice (must be idempotent), then checks DNS
# rewrites and the Caddy HTTPS proxy from inside the stack network. Needs docker.
#   bash tests/homelab_stack.sh        (KEEP=1 leaves the stack running)
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="homelab-test-$$"
WORK="$(mktemp -d)"
DOMAIN="lab.test.home.arpa"
IP="192.0.2.10"   # TEST-NET-1: only used as the rewrite answer
fails=0

cleanup() {
  if [ -z "${KEEP:-}" ]; then
    docker compose -p "$PROJECT" --project-directory "$WORK" down -v --remove-orphans >/dev/null 2>&1 || true
    # data/ is written by the containers as root
    docker run --rm -v "$WORK":/w busybox:stable rm -rf /w/data >/dev/null 2>&1 || true
    rm -rf "$WORK"
  else
    echo "kept: project $PROJECT in $WORK"
  fi
}
trap cleanup EXIT

check() {
  local desc="$1"; shift
  if "$@"; then echo "  PASS: $desc"; else echo "  FAIL: $desc"; fails=$((fails + 1)); fi
}

cp "$REPO_DIR/homelab/compose.yaml" "$REPO_DIR/homelab/Caddyfile" "$WORK/"
cat > "$WORK/.env" <<EOF
LAB_DOMAIN=$DOMAIN
LAB_IP=$IP
ADGUARD_USER=admin
ADGUARD_PASSWORD=test-$(date +%s)-pass
EOF
# spare host ports so the test never collides with a real stack or a local DNS
cat > "$WORK/compose.override.yaml" <<'EOF'
services:
  caddy:
    ports: !override
      - "127.0.0.1:18443:443"
  adguardhome:
    ports: !override
      - "127.0.0.1:15353:53/udp"
      - "127.0.0.1:13000:3000"
EOF

compose() { docker compose -p "$PROJECT" --project-directory "$WORK" "$@"; }

echo "### compose config"
check "compose file is valid" compose config --quiet

echo "### start stack"
compose up -d --quiet-pull

set -a; . "$WORK/.env"; set +a
export ADGUARD_URL=http://127.0.0.1:13000
echo "### bootstrap AdGuard (first run)"
check "bootstrap first run" bash "$REPO_DIR/homelab/bootstrap-adguard.sh"
echo "### bootstrap AdGuard (re-run)"
out=$(bash "$REPO_DIR/homelab/bootstrap-adguard.sh" 2>&1) || true
echo "$out" | sed 's/^/    /'
check "re-run changes nothing" grep -q "already set" <<<"$out"

net="${PROJECT}_default"
in_net() { docker run --rm --network "$net" "$@"; }

echo "### DNS"
answer=$(in_net busybox:stable nslookup "adguard.$DOMAIN" adguardhome 2>/dev/null | awk '/^Address/ {a=$NF} END {print a}')
echo "    adguard.$DOMAIN -> $answer"
check "AdGuard answers *.$DOMAIN with LAB_IP" test "$answer" = "$IP"

echo "### HTTPS proxy"
code=$(in_net curlimages/curl:latest -sk -o /dev/null -w '%{http_code}' \
  --connect-to "adguard.$DOMAIN:443:caddy:443" "https://adguard.$DOMAIN/login.html" || true)
echo "    https://adguard.$DOMAIN/login.html -> $code"
check "Caddy serves AdGuard over HTTPS" test "$code" = 200
landing=$(in_net curlimages/curl:latest -sk --connect-to "$DOMAIN:443:caddy:443" "https://$DOMAIN/" || true)
check "landing page lists the services" grep -q "adguard.$DOMAIN" <<<"$landing"

echo "### results: $fails failure(s)"
[ "$fails" = 0 ]
