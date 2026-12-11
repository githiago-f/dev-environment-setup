#!/usr/bin/env bash
# Configures AdGuard Home through its HTTP API (stable across versions, unlike its YAML):
#   - first run: finishes the setup wizard (web UI on :3000, DNS on :53)
#   - removes AdGuard's own users: its UI listens only on loopback and Caddy puts it
#     behind the labctl login, so one password (rotated from the desktop) covers both
#   - every run: privacy-focused DNS upstream (Quad9, DNS-over-HTTPS), the
#     *.LAB_DOMAIN -> LAB_IP rewrites, added only when missing, and the allowed clients
#     (ADGUARD_ALLOWED_CLIENTS + the box; empty = everyone), other access settings kept
# env: ADGUARD_URL (http://127.0.0.1:3000), LAB_DOMAIN, LAB_IP, HOMELAB_DIR, ADGUARD_ALLOWED_CLIENTS,
#      DOCKER (docker command, e.g. "sudo docker"; default docker)
set -euo pipefail

URL="${ADGUARD_URL:-http://127.0.0.1:3000}"
: "${LAB_DOMAIN:?}" "${LAB_IP:?}" "${HOMELAB_DIR:?}"
read -r -a DOCKER_CMD <<<"${DOCKER:-docker}"
compose() { "${DOCKER_CMD[@]}" compose --project-directory "$HOMELAB_DIR" "$@"; }

api() { # api METHOD PATH [JSON]
  local args=(-fsS -X "$1" "$URL$2")
  [ $# -ge 3 ] && args+=(-H "Content-Type: application/json" --data "$3")
  curl "${args[@]}"
}
status_code() { curl -s -o /dev/null -w '%{http_code}' "$URL/control/status" || true; }

echo "  waiting for AdGuard Home at $URL..."
for _ in $(seq 1 60); do
  curl -s -o /dev/null "$URL" && break
  sleep 2
done

# the install API only answers while the first-run wizard is pending
if curl -fs -o /dev/null "$URL/control/install/get_addresses"; then
  echo "  first run: finishing the setup wizard"
  throwaway=$(head -c 24 /dev/urandom | base64 | tr -d '/+=')
  body=$(jq -n --arg p "$throwaway" \
    '{web: {ip: "0.0.0.0", port: 3000}, dns: {ip: "0.0.0.0", port: 53}, username: "setup", password: $p}')
  curl -fsS -X POST -H "Content-Type: application/json" --data "$body" "$URL/control/install/configure" >/dev/null
  for _ in $(seq 1 30); do
    [ "$(status_code)" != 000 ] && break
    sleep 2
  done
fi

if [ "$(status_code)" != 200 ]; then
  echo "  removing AdGuard's own login (the lab login protects it)"
  compose exec -T adguardhome sh -c '
    f=/opt/adguardhome/conf/AdGuardHome.yaml
    awk "/^users:/ {print \"users: []\"; skip = 1; next} skip && /^[^ ]/ {skip = 0} !skip" "$f" > /tmp/agh.yaml &&
      cat /tmp/agh.yaml > "$f"'
  compose restart adguardhome >/dev/null
  for _ in $(seq 1 30); do
    [ "$(status_code)" = 200 ] && break
    sleep 2
  done
fi
[ "$(status_code)" = 200 ] || { echo "  AdGuard API not reachable at $URL" >&2; exit 1; }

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

# who gets DNS answers: your computers plus the box itself; an empty list means everyone
allowed=$(jq -cn --arg list "${ADGUARD_ALLOWED_CLIENTS:-}" '
  ($list | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(. != ""))) as $l
  | if ($l | length) == 0 then [] else ($l + ["127.0.0.1", "::1"] | unique) end')
access=$(api GET /control/access/list)
if [ "$(jq -c '.allowed_clients // [] | sort' <<<"$access")" = "$(jq -c 'sort' <<<"$allowed")" ]; then
  echo "  allowed clients unchanged: $(jq -r 'if length == 0 then "everyone" else join(", ") end' <<<"$allowed")"
else
  api POST /control/access/set "$(jq -c --argjson a "$allowed" '.allowed_clients = $a' <<<"$access")" >/dev/null
  echo "  allowed clients: $(jq -r 'if length == 0 then "everyone" else join(", ") end' <<<"$allowed")"
fi
