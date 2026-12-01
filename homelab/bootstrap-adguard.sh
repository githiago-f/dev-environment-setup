#!/usr/bin/env bash
# Configures AdGuard Home through its HTTP API (stable across versions, unlike its YAML):
#   - first run: finishes the setup wizard (admin user, web UI on :3000, DNS on :53)
#   - every run: privacy-focused DNS upstream (Quad9, DNS-over-HTTPS) and the
#     *.LAB_DOMAIN -> LAB_IP rewrite, added only when missing
# env: ADGUARD_URL (http://127.0.0.1:3000), ADGUARD_USER, ADGUARD_PASSWORD, LAB_DOMAIN, LAB_IP
set -euo pipefail

URL="${ADGUARD_URL:-http://127.0.0.1:3000}"
: "${ADGUARD_USER:?}" "${ADGUARD_PASSWORD:?}" "${LAB_DOMAIN:?}" "${LAB_IP:?}"

api() { # api METHOD PATH [JSON]
  local args=(-fsS -u "$ADGUARD_USER:$ADGUARD_PASSWORD" -X "$1" "$URL$2")
  [ $# -ge 3 ] && args+=(-H "Content-Type: application/json" --data "$3")
  curl "${args[@]}"
}

echo "  waiting for AdGuard Home at $URL..."
for _ in $(seq 1 60); do
  curl -s -o /dev/null "$URL" && break
  sleep 2
done

# the install API only answers while the first-run wizard is pending
if curl -fs -o /dev/null "$URL/control/install/get_addresses"; then
  echo "  first run: creating admin user '$ADGUARD_USER'"
  body=$(jq -n --arg u "$ADGUARD_USER" --arg p "$ADGUARD_PASSWORD" \
    '{web: {ip: "0.0.0.0", port: 3000}, dns: {ip: "0.0.0.0", port: 53}, username: $u, password: $p}')
  curl -fsS -X POST -H "Content-Type: application/json" --data "$body" "$URL/control/install/configure" >/dev/null
  for _ in $(seq 1 30); do
    api GET /control/status >/dev/null 2>&1 && break
    sleep 2
  done
fi

api GET /control/status >/dev/null || { echo "  AdGuard API not reachable with the .env credentials" >&2; exit 1; }

api POST /control/dns_config "$(jq -n '{
  upstream_dns: ["https://dns.quad9.net/dns-query"],
  bootstrap_dns: ["9.9.9.9", "149.112.112.112"]
}')" >/dev/null
echo "  DNS upstream: Quad9 (DNS-over-HTTPS)"

rewrites=$(api GET /control/rewrite/list)
for domain in "$LAB_DOMAIN" "*.$LAB_DOMAIN"; do
  current=$(jq -r --arg d "$domain" '.[] | select(.domain == $d) | .answer' <<<"$rewrites")
  if [ "$current" = "$LAB_IP" ]; then
    echo "  rewrite $domain -> $LAB_IP already set"
    continue
  fi
  if [ -n "$current" ]; then
    api POST /control/rewrite/delete "$(jq -n --arg d "$domain" --arg a "$current" '{domain: $d, answer: $a}')" >/dev/null
  fi
  api POST /control/rewrite/add "$(jq -n --arg d "$domain" --arg a "$LAB_IP" '{domain: $d, answer: $a}')" >/dev/null
  echo "  rewrite $domain -> $LAB_IP added"
done
