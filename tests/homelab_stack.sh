#!/usr/bin/env bash
# Runs the real home-lab stack (homelab/) in an isolated compose project on spare ports and
# checks it end to end: AdGuard bootstrap (twice: idempotent, its own login removed), DNS
# rewrites, the allowed-clients list, the labctl login in front of the dashboard (control-pane) and
# AdGuard (a route control-pane generates), WireGuard devices and settings through the dashboard's
# actions, password rotation logging sessions out, the gopush CA and its root download. Needs docker,
# and labctl + control-pane checkouts (LABCTL_SRC, CONTROL_PANE_SRC; default ~/projects/<name>).
#   bash tests/homelab_stack.sh        (KEEP=1 leaves the stack running)
#   GOPUSH_SRC=~/projects/gopush bash tests/homelab_stack.sh   also builds and checks gopush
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
    compose --profile gopush --profile control-pane down -v --remove-orphans >/dev/null 2>&1 || true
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
for name in labctl control-pane; do
  var="$(echo "$name" | tr a-z- A-Z_)_SRC"; src="${!var:-$HOME/projects/$name}"
  if [ ! -d "$src/.git" ]; then # CI: no checkout next to this repo
    src="$WORK/src-$name"
    git clone --quiet --depth 1 "https://github.com/githiago-f/$name.git" "$src"
  fi
  mkdir -p "$WORK/$name"
  (cd "$src" && git ls-files -z --cached --others --exclude-standard | xargs -0 -r tar -cf -) | tar -xif - -C "$WORK/$name"
done
mkdir -p "$WORK/panel.local"
cp "$REPO_DIR/my-scripts/wg-peer" "$WORK/wg-peer"
bash "$WORK/push-ca.sh" "$WORK" "$DOMAIN" >/dev/null   # Caddy needs gopush's CA to start
mkdir -p "$WORK/wg" "$WORK"/jellyfin/{config,cache} "$WORK"/media/{filmes,series,videos,fotos}
# the published models, never your own configuration
cp "$WORK/iptv/oficiais.example.m3u" "$WORK/iptv/oficiais.m3u"
cp "$WORK/iptv/regras.example.json" "$WORK/iptv/regras.json"
cp "$WORK/iptv/oficiais.m3u" "$WORK/iptv/canais.m3u"
cat > "$WORK/.env" <<EOF
LAB_DOMAIN=$DOMAIN
LAB_IP=$IP
LAB_IP_AUTO=off
TZ=UTC
WG_ENDPOINT=vpn.example.invalid
WG_PORT=51820
PROTON_WIREGUARD_PRIVATE_KEY=
HOMELAB_DIR=$WORK
WG_DIR=$WORK/wg
CONTROL_PANE_PORT=18091
CADDY_HTTP_PORT=18080
CADDY_HTTPS_PORT=$HTTPS
LABCTL_PORT=18090
ADGUARD_PORT=13000
GOPUSH_PORT=18088
GOPUSH_BACKEND_PORT=18089
ADMIN_IP_PORT=18444
LAB_UID=$(id -u)
LAB_GID=$(id -g)
MEDIA_DIR=
MEDIA_HTTP_PORT=18097
JELLYFIN_PORT=18092
JELLYFIN_BACKEND_PORT=18098
JELLYFIN_ADMIN_PASSWORD=
JELLYFIN_TV_PASSWORD=
MEDIA_GPU=$([ -e /dev/dri/renderD128 ] && echo /dev/dri || echo /dev/null)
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
profiles=(--profile control-pane)
if [ -n "${GOPUSH_SRC:-}" ]; then
  mkdir -p "$WORK/gopush"
  (cd "$GOPUSH_SRC" && git ls-files -z --cached --others --exclude-standard | xargs -0 -r tar -cf -) | tar -xif - -C "$WORK/gopush"
  profiles+=(--profile gopush)
fi
compose "${profiles[@]}" up -d --quiet-pull --build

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

echo "### allowed clients: only listed computers get DNS"
ADGUARD_ALLOWED_CLIENTS="192.0.2.50,192.0.2.51" bash "$WORK/bootstrap-adguard.sh" >/dev/null
allowed=$(curl -fsS "$ADGUARD_URL/control/access/list" | jq -r '.allowed_clients | join(",")')
echo "    AdGuard allowed_clients: $allowed"
check "listed computers + the box allowed" test "$allowed" = "127.0.0.1,192.0.2.50,192.0.2.51,::1"
answer=$(docker run --rm --network homelab_default busybox:stable nslookup -timeout=2 "adguard.$DOMAIN" adguardhome 2>/dev/null | awk '/^Address/ {a=$NF} END {print a}' || true)
check "an unlisted client gets no answer" test "$answer" != "$IP"
out=$(ADGUARD_ALLOWED_CLIENTS="192.0.2.50,192.0.2.51" bash "$WORK/bootstrap-adguard.sh" 2>&1)
check "re-run keeps the list" grep -q "allowed clients unchanged" <<<"$out"
ADGUARD_ALLOWED_CLIENTS='' bash "$WORK/bootstrap-adguard.sh" >/dev/null
check "empty setting = everyone" test "$(curl -fsS "$ADGUARD_URL/control/access/list" | jq -c .allowed_clients)" = "[]"
check "blocked hosts kept" test "$(curl -fsS "$ADGUARD_URL/control/access/list" | jq '.blocked_hosts | length')" -gt 0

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
# adguard.<domain> is a route control-pane writes for Caddy (routes.json): wait for it
for _ in $(seq 1 30); do [ "$(hc -o /dev/null -w '%{http_code}' "https://adguard.$DOMAIN:$HTTPS/")" = 302 ] && break; sleep 1; done
# when Caddy is still starting, control-pane takes the file back and tries again in 30 s
for _ in $(seq 1 45); do grep -q "adguard" <<<"$(rd "$WORK/data/control-pane/routes/sites.caddy")" && break; sleep 1; done
check "control-pane generated the adguard route" grep -q "adguard.{\$LAB_DOMAIN}" <<<"$(rd "$WORK/data/control-pane/routes/sites.caddy")"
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
check "the dashboard opens with the lab login" test "$(hc -o /dev/null -w '%{http_code}' "$ADMIN/")" = 200
containers=$(hc "$ADMIN/api/source/docker?tab=containers")
check "containers tab lists the services" bash -c 'grep -q caddy <<<"$1" && grep -q adguardhome <<<"$1" && grep -q labctl <<<"$1"' _ "$containers"
check "tabs from every layer (built-in, labctl, lab)" bash -c 'for t in live devices tasks settings dns; do grep -q "\"id\":\"$t\"" <<<"$1" || exit 1; done' _ "$(hc "$ADMIN/api/config")"
for _ in $(seq 1 40); do grep -q '"errors":\[\]' <<<"$(hc "$ADMIN/api/config")" && break; sleep 1; done # routes retry every 30 s
errors=$(hc "$ADMIN/api/config" | grep -o '"errors":\[[^]]*\]' || true)
check "no config errors" test "$errors" = '"errors":[]'
[ "$errors" = '"errors":[]' ] || echo "    $errors"
check "AdGuard opens with the lab login" test "$(hc -o /dev/null -w '%{http_code}' "https://adguard.$DOMAIN:$HTTPS/")" = 200

if [ -n "${GOPUSH_SRC:-}" ]; then
  echo "### gopush behind Caddy"
  hp() { docker run --rm --network host curlimages/curl:latest -sk --resolve "push.$DOMAIN:$HTTPS:127.0.0.1" "$@"; }
  for _ in $(seq 1 30); do [ "$(hp -o /dev/null -w '%{http_code}' "https://push.$DOMAIN:$HTTPS/api/push/vapid-public-key")" = 200 ] && break; sleep 1; done
  check "gopush page at push.$DOMAIN sends to the one origin https://LAB_IP" test "$(hp -o /dev/null -w '%{http_code} %{redirect_url}' "https://push.$DOMAIN:$HTTPS/x?y=1")" = "308 https://$IP/x?y=1"
  check "gopush API answers (unsigned SSE refused)" test "$(hp -o /dev/null -w '%{http_code}' "https://push.$DOMAIN:$HTTPS/api/topics/x/events")" = 401
  check "gopush image can verify push services' TLS (CA roots installed)" compose --profile gopush exec -T gopush test -s /etc/ssl/certs/ca-certificates.crt
  check "gopush Web Push key published" grep -q public_key <<<"$(hp "https://push.$DOMAIN:$HTTPS/api/push/vapid-public-key")"
  check "push.$DOMAIN chains to the name-constrained push CA" test "$(docker run --rm --network host -v "$WORK/push-ca/public":/ca:ro curlimages/curl:latest -s \
    --cacert /ca/root.crt --resolve "push.$DOMAIN:$HTTPS:127.0.0.1" -o /dev/null -w '%{http_code}' "https://push.$DOMAIN:$HTTPS/api/push/vapid-public-key")" = 200
fi

echo "### Jellyfin: videos, photos, TV"
ffmpeg() { docker run --rm --user "$(id -u):$(id -g)" -v "$WORK/media":/m --entrypoint /usr/lib/jellyfin-ffmpeg/ffmpeg jellyfin/jellyfin:12 -v error "$@"; }
ffmpeg -f lavfi -i testsrc=d=3 -pix_fmt yuv420p /m/videos/ferias.mp4
ffmpeg -f lavfi -i testsrc -frames:v 1 /m/fotos/praia.jpg
check "bootstrap first run" bash "$WORK/bootstrap-jellyfin.sh"
out=$(bash "$WORK/bootstrap-jellyfin.sh" 2>&1) || true
check "re-run changes nothing" bash -c '! grep -qE "added|first run|cannot" <<<"$1" && grep -q "users: admin, tv" <<<"$1"' _ "$out"
check "generated passwords kept in .env" grep -qE "^JELLYFIN_TV_PASSWORD=[0-9a-f]{18}$" "$WORK/.env"
# as a TV on the LAN: plain HTTP on the bare address, through Caddy, with the tv user
jf() { docker run --rm --network host curlimages/curl:latest -s -H "Host: $IP:18097" \
  -H "Authorization: MediaBrowser Client=\"test\", Device=\"test\", DeviceId=\"test\", Version=\"1\"${jf_token:+, Token=\"$jf_token\"}" "$@"; }
JF=http://127.0.0.1:18097
jf_token=$(jf -H 'Content-Type: application/json' -d "{\"Username\":\"tv\",\"Pw\":\"$(sed -n 's/^JELLYFIN_TV_PASSWORD=//p' "$WORK/.env")\"}" "$JF/Users/AuthenticateByName" | jq -r '.AccessToken // empty')
check "tv signs in over http://LAB_IP:MEDIA_HTTP_PORT" test -n "$jf_token"
items=""
for _ in $(seq 1 40); do
  items=$(jf "$JF/Items?recursive=true&includeItemTypes=Video,Photo" | jq -r '[.Items[].Name] | sort | join(",")' || true)
  [ "$items" = "ferias,praia" ] && break; sleep 3
done
check "the video and the photo are in the library ($items)" test "$items" = "ferias,praia"
unlisted() { # no address of the starting list is on the blocklist
  local url host h
  while read -r url; do
    host=$(sed -E 's|^https://([^/:]+).*|\1|' <<<"$url")
    while read -r h; do
      if [[ "$host" == "$h" || "$host" == *".$h" ]]; then echo "    blocked: $url"; return 1; fi
    done < <(jq -r '.block.hosts[]' "$WORK/iptv/regras.json")
  done < <(grep -v '^#' "$WORK/iptv/oficiais.m3u")
}
check "no starting channel is on the blocklist" unlisted
want=$(grep -c '^#EXTINF' "$WORK/iptv/oficiais.m3u"); channels=0
for _ in $(seq 1 40); do
  channels=$(jf "$JF/LiveTv/Channels" | jq -r .TotalRecordCount || true)
  [ "$channels" = "$want" ] && break; sleep 3
done
check "every TV channel is listed ($channels/$want)" test "$channels" = "$want"
check "tv cannot administer" test "$(jf -o /dev/null -w '%{http_code}' "$JF/System/Configuration/livetv" -X POST -H 'Content-Type: application/json' -d '{}')" = 403
check "nothing without signing in" test "$(jf_token=''; jf -o /dev/null -w '%{http_code}' "$JF/Items")" = 401
check "media is read-only for Jellyfin" bash -c '! docker compose --project-directory "$1" exec -T jellyfin touch /media/fotos/x 2>/dev/null' _ "$WORK"
hm() { docker run --rm --network host curlimages/curl:latest -sk --resolve "media.$DOMAIN:$HTTPS:127.0.0.1" "$@"; }
check "https://media.$DOMAIN opens Jellyfin" grep -q '"ProductName":"Jellyfin Server"' <<<"$(hm "https://media.$DOMAIN:$HTTPS/System/Info/Public")"

echo "### gopush root certificate over plain HTTP"
docker run --rm --network host curlimages/curl:latest -s -H "Host: $IP" "http://127.0.0.1:18080/lab-push-ca.crt" > "$WORK/ca-download.der"
check "http://LAB_IP/lab-push-ca.crt is the push root" cmp -s "$WORK/ca-download.der" "$WORK/push-ca/public/root.der"
check "the CA's private files are not served" test "$(docker run --rm --network host curlimages/curl:latest -s -o /dev/null -w '%{http_code}' -H "Host: $IP" "http://127.0.0.1:18080/private/intermediate.key")" = 308

echo "### WireGuard devices from the dashboard (control-pane action -> labctl API)"
act() { hc "${ORIGIN[@]}" -H 'Content-Type: application/json' -d "$2" "$ADMIN/api/action/$1"; }
added=$(act wireguard-add '{"name":"phone"}')
check "add device returns its QR code" grep -q "svg" <<<"$added"
check "a bad name is refused" grep -q '"error"' <<<"$(act wireguard-add '{"name":"x y"}')"
client=$(rd "$WORK/wireguard/phone.conf")
check "client config: endpoint, address, DNS" bash -c 'grep -q "Endpoint = vpn.example.invalid:51820" <<<"$1" && grep -q "Address = 10.13.13.2/32" <<<"$1" && grep -q "DNS = 10.13.13.1" <<<"$1"' _ "$client"
check "server config has the peer" grep -qx "# peer: phone" <<<"$(rd "$WORK/wg/wg0.conf")"
check "device listed" grep -q "phone" <<<"$(hc "$ADMIN/api/source/wireguard")"
check "a cross-site action is refused (403)" test "$(hc -o /dev/null -w '%{http_code}' -H 'Origin: https://evil.example' -H 'Content-Type: application/json' -d '{"name":"phone"}' "$ADMIN/api/action/wireguard-remove")" = 403
act wireguard-remove '{"name":"phone"}' >/dev/null
check "device removed" bash -c '! grep -q "# peer: phone" <<<"$1" && [ -z "$2" ]' _ "$(rd "$WORK/wg/wg0.conf")" "$(rd "$WORK/wireguard/phone.conf")"

echo "### .env stays yours after labctl edits it"
act settings-save '{"values":{"TZ":"Europe/Lisbon"},"clear":[]}' >/dev/null
check "settings saved the value" grep -qx "TZ=Europe/Lisbon" "$WORK/.env"
check ".env still owned by you after the save" test "$(stat -c %u "$WORK/.env")" = "$(id -u)"

echo "### settings never show secrets"
compose exec -T labctl sh -c "sed -i 's/^PROTON_WIREGUARD_PRIVATE_KEY=.*/PROTON_WIREGUARD_PRIVATE_KEY=topsecretkey/' $WORK/.env"
check "secret not in the settings source" bash -c '! grep -q topsecretkey <<<"$1" && grep -q PROTON_WIREGUARD_PRIVATE_KEY <<<"$1"' _ "$(hc "$ADMIN/api/source/settings")"
compose exec -T labctl sh -c "sed -i 's/^PROTON_WIREGUARD_PRIVATE_KEY=.*/PROTON_WIREGUARD_PRIVATE_KEY=/' $WORK/.env"

echo "### rotation"
compose exec -T labctl labctl passwd <<<"second-password-$(date +%s)-y" >/dev/null
check "old session logged out after rotation" test "$(hc -o /dev/null -w '%{http_code}' "$ADMIN/")" = 303
check "AdGuard locked again after rotation" test "$(hc -o /dev/null -w '%{http_code}' "https://adguard.$DOMAIN:$HTTPS/")" = 302

echo "### results: $fails failure(s)"
[ "$fails" = 0 ]
