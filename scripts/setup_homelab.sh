#!/usr/bin/env bash
# Home lab (setup.sh --profile server): installs homelab/ to ~/homelab, creates its .env once,
# sets up the WireGuard server (wg0, peers via `wg-peer`), starts the docker compose stack
# (Caddy, AdGuard Home, gopush when its source is found, and gluetun -> Proton
# VPN when a key is set) and configures AdGuard.
# gopush source: $GOPUSH_SRC (default ~/projects/gopush); cloned from $GOPUSH_REPO if missing.
# Every run updates: config files rewritten when changed, images pulled, AdGuard re-checked.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$REPO_DIR/homelab"
DEST="${HOMELAB_DIR:-$HOME/homelab}"
WG_CONF=/etc/wireguard/wg0.conf
GOPUSH_SRC="${GOPUSH_SRC:-$HOME/projects/gopush}"
CONTROL_PANE_SRC="${CONTROL_PANE_SRC:-$HOME/projects/control-pane}"
CONTROL_PANE_REPO="${CONTROL_PANE_REPO-https://github.com/githiago-f/control-pane.git}"
LABCTL_SRC="${LABCTL_SRC:-$HOME/projects/labctl}"
LABCTL_REPO="${LABCTL_REPO-https://github.com/githiago-f/labctl.git}"

has_systemd() { [ -d /run/systemd/system ]; }

echo "=== Home lab files ($DEST) ==="
mkdir -p "$DEST"
write_if_changed "$DEST/compose.yaml" < "$SRC/compose.yaml"
write_if_changed "$DEST/Caddyfile" < "$SRC/Caddyfile"
write_if_changed "$DEST/bootstrap-adguard.sh" < "$SRC/bootstrap-adguard.sh"
write_if_changed "$DEST/bootstrap-jellyfin.sh" < "$SRC/bootstrap-jellyfin.sh"
write_if_changed "$DEST/check-iptv.sh" < "$SRC/check-iptv.sh"
# TV configuration, yours: created once (from your copy in the repo folder, which git ignores,
# or from the *.example models) and never overwritten, like .env
mkdir -p "$DEST/iptv"
for f in oficiais.m3u regras.json; do
  [ ! -f "$DEST/iptv/$f" ] || continue
  from="$SRC/iptv/$f"
  [ -f "$from" ] || from="$SRC/iptv/${f%.*}.example.${f##*.}"
  install -m 644 "$from" "$DEST/iptv/$f"
  echo "  Created $DEST/iptv/$f from $(basename "$from")"
done
# what Jellyfin reads: made once here, then kept by labctl (the dashboard's tv tab)
[ -f "$DEST/iptv/canais.m3u" ] || install -m 644 "$DEST/iptv/oficiais.m3u" "$DEST/iptv/canais.m3u"
write_if_changed "$DEST/pin-lan-ip.sh" < "$SRC/pin-lan-ip.sh"
write_if_changed "$DEST/push-ca.sh" < "$SRC/push-ca.sh"
write_if_changed "$DEST/ztask-git-shell" < "$SRC/ztask-git-shell"
write_if_changed "$DEST/wg-peer" < "$REPO_DIR/my-scripts/wg-peer"   # also run by labctl
chmod 755 "$DEST/bootstrap-adguard.sh" "$DEST/bootstrap-jellyfin.sh" "$DEST/check-iptv.sh" "$DEST/pin-lan-ip.sh" "$DEST/push-ca.sh" "$DEST/ztask-git-shell" "$DEST/wg-peer"
rm -rf "$DEST/registrar"   # removed service, drop its old copy
# the dashboard's config layer for this lab (DNS tab, routes.json); panel.local/ is yours
rm -rf "$DEST/panel" && cp -r "$SRC/panel" "$DEST/panel"
mkdir -p "$DEST/panel.local"

# labctl, control-pane and gopush: built on the box from their source (cloned from their repo
# when missing); a git checkout is copied without ignored files, uncommitted changes included
copy_source() { # name src repo
  local name=$1 src=$2 repo=$3
  if [ ! -d "$src" ] && [ -n "$repo" ]; then
    retry 3 git clone --quiet "$repo" "$src" || warn "could not clone $repo"
  elif [ -d "$src/.git" ] && [ -n "$repo" ]; then
    git -C "$src" pull --ff-only --quiet || warn "$name: git pull failed, building the checkout as it is"
  fi
  rm -rf "${DEST:?}/$name"
  if [ -f "$src/Dockerfile" ]; then
    mkdir -p "$DEST/$name"
    if [ -d "$src/.git" ]; then
      (cd "$src" && git ls-files -z --cached --others --exclude-standard |
        xargs -0 -r tar -cf - --ignore-failed-read 2>/dev/null) | tar -xif - -C "$DEST/$name"
    else
      cp -r "$src/." "$DEST/$name/"
    fi
    echo "  $name source copied from $src"
  else
    echo "  $name: no source at $src (set its _SRC or _REPO variable to add it)"
  fi
}
copy_source labctl "$LABCTL_SRC" "$LABCTL_REPO"
copy_source control-pane "$CONTROL_PANE_SRC" "$CONTROL_PANE_REPO"
copy_source gopush "$GOPUSH_SRC" "${GOPUSH_REPO:-}"
[ -f "$DEST/labctl/Dockerfile" ] || { warn "labctl source missing: the lab login cannot start"; exit 1; }

lan_ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit }}' || true)
if [ ! -f "$DEST/.env" ]; then
  sed -e "s|^LAB_IP=.*|LAB_IP=${lan_ip}|" "$SRC/env.example" > "$DEST/.env"
  chmod 600 "$DEST/.env"
  echo "  Created $DEST/.env (LAB_IP=${lan_ip:-?})"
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
# where the stack lives: compose mounts it at the same path inside labctl
sed -i -e "s|^HOMELAB_DIR=.*|HOMELAB_DIR=$DEST|" -e "s|^LAB_UID=.*|LAB_UID=$(id -u)|" -e "s|^LAB_GID=.*|LAB_GID=$(id -g)|" "$DEST/.env"
# the video converter: compose refuses to start a service whose device is missing
gpu=/dev/null
[ -e /dev/dri/renderD128 ] && gpu=/dev/dri
sed -i "s|^MEDIA_GPU=.*|MEDIA_GPU=$gpu|" "$DEST/.env"
# the LAN address may change between boots (DHCP); labctl also checks it every minute
current_ip=$(sed -n 's/^LAB_IP=//p' "$DEST/.env")
if [ -n "$lan_ip" ] && [ "$lan_ip" != "$current_ip" ] && ! grep -qix "LAB_IP_AUTO=off" "$DEST/.env"; then
  sed -i "s|^LAB_IP=.*|LAB_IP=$lan_ip|" "$DEST/.env"
  echo "  LAB_IP updated: ${current_ip:-<empty>} -> $lan_ip"
fi
set -a
# shellcheck disable=SC1091
. "$DEST/.env"
set +a

# made here, as you: docker would create missing ones as root and Jellyfin could not write
mkdir -p "$DEST/jellyfin/config" "$DEST/jellyfin/cache"
media="${MEDIA_DIR:-$DEST/media}"
mkdir -p "$media"/{filmes,series,videos,fotos} || warn "cannot create the media folders in $media"

# a fixed LAN address: DNS clients and WireGuard configs point at it
if [ -n "${LAB_STATIC_IP:-}" ] && has_systemd; then
  echo
  echo "=== LAN address ==="
  if bash "$DEST/pin-lan-ip.sh" "$LAB_STATIC_IP"; then
    if [ "$LAB_STATIC_IP" != auto ] && [ "$LAB_STATIC_IP" != "${LAB_IP:-}" ]; then
      sed -i "s|^LAB_IP=.*|LAB_IP=$LAB_STATIC_IP|" "$DEST/.env"
      LAB_IP="$LAB_STATIC_IP"
    fi
    echo "  reserve ${LAB_IP} for this box on the router (or keep it outside the DHCP pool)"
  else
    warn "LAN address not pinned (LAB_STATIC_IP=$LAB_STATIC_IP); LAB_IP still follows the DHCP lease"
  fi
fi
[ -n "${LAB_IP:-}" ] || warn "LAB_IP is empty in $DEST/.env — set this server's LAN address"

echo
echo "=== gopush certificate authority ==="
# name-constrained CA for every lab site (Caddy refuses to start without it)
bash "$DEST/push-ca.sh" "$DEST" "${LAB_DOMAIN:-lab.home.arpa}"

echo
echo "=== ztask stores (task board) ==="
# one bare repo per computer's ztask store; each push is checked out for the board
mkdir -p "$DEST/ztask"
IFS=',' read -r -a ztask_stores <<<"${ZTASK_STORES:-desktop,work}"
for name in "${ztask_stores[@]}"; do
  [[ "$name" =~ ^[a-z0-9_-]+$ ]] || { warn "ZTASK_STORES: skipping \"$name\" (a-z 0-9 _ - only)"; continue; }
  repo="$DEST/ztask/$name.git"
  if [ ! -d "$repo" ]; then
    git init -q --bare -b main "$repo"
    echo "  created $repo"
  fi
  # history can only grow: a compromised computer cannot rewrite or delete it
  git -C "$repo" config receive.denyNonFastForwards true
  git -C "$repo" config receive.denyDeletes true
  install -m 755 "$SRC/ztask-post-receive" "$repo/hooks/post-receive"
  echo "  $name: push with  ztask-sync --setup $name $(id -un)@${LAB_IP:-<box>}"
done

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
echo "=== SSH (the box has no screen) ==="
# first run at the box's keyboard: wait for the desktop to send its key (lab-pair), so the
# first login needs no password; LAB_PAIR=0 skips it
if [ -t 0 ] && [ "${LAB_PAIR:-1}" != 0 ] && [ ! -f "$HOME/.local/state/setup-repo/lab-paired" ]; then
  bash "$REPO_DIR/my-scripts/lab-pair" --accept "${LAB_PAIR_MINUTES:-15}" ||
    warn "no desktop paired; later: lab-pair --accept here and lab-pair $(id -un)@${LAB_IP:-<box>} on the desktop"
fi
# key-only login, but only once a key is authorized: never lock out a headless box
if [ -s "$HOME/.ssh/authorized_keys" ]; then
  printf '%s\n' "# managed by setup_homelab.sh" "PasswordAuthentication no" \
    "KbdInteractiveAuthentication no" "PermitRootLogin no" |
    sudo install -D -m 644 /dev/stdin /etc/ssh/sshd_config.d/10-homelab.conf
  echo "  key-only login (passwords and root login disabled)"
else
  warn "no ~/.ssh/authorized_keys: password login stays on — add your desktop's key (ssh-copy-id) and re-run"
fi
if has_systemd; then
  sudo systemctl enable --now sshd >/dev/null 2>&1 && sudo systemctl reload sshd 2>/dev/null || true
  echo "  sshd enabled"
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
if [ -f "$DEST/gopush/Dockerfile" ]; then
  profiles+=(--profile gopush)
  echo "  gopush enabled"
fi
if [ -f "$DEST/control-pane/Dockerfile" ]; then
  profiles+=(--profile control-pane)
  echo "  control-pane enabled"
fi
if [ -x "$DEST/ztask-worker/bin/ztask" ]; then
  profiles+=(--profile ztask-worker)
  echo "  ztask-worker enabled"
fi
retry 3 "${DOCKER[@]}" compose "${profiles[@]}" pull --quiet --ignore-buildable
"${DOCKER[@]}" compose "${profiles[@]}" build --pull --quiet
"${DOCKER[@]}" compose "${profiles[@]}" up -d --remove-orphans
# the images are built on the box: drop the build cache afterwards (several GB of Go toolchain
# and module layers). Builds run inside dockerd, which keeps the memory it used; the next
# reboot or docker restart gives it back.
"${DOCKER[@]}" builder prune -af >/dev/null && echo "  build cache removed"

echo
echo "=== AdGuard Home ==="
DOCKER="${DOCKER[*]}" ADGUARD_URL="http://127.0.0.1:${ADGUARD_PORT:-3000}" bash "$DEST/bootstrap-adguard.sh"

echo
echo "=== Jellyfin ==="
JELLYFIN_URL="http://127.0.0.1:${JELLYFIN_PORT:-8092}" bash "$DEST/bootstrap-jellyfin.sh" ||
  warn "Jellyfin not configured; re-run setup or: bash $DEST/bootstrap-jellyfin.sh"

if [ -s "$DEST/admin.hash" ]; then
  admin_note="log in with the password from Proton Pass (\"home lab admin\")"
else
  admin_note="no password yet: from your desktop run  lab-rotate $(hostname)"
fi
if [ -n "${ADGUARD_ALLOWED_CLIENTS:-}" ]; then
  dns_note="AdGuard answers only ${ADGUARD_ALLOWED_CLIENTS} (and this box)"
else
  dns_note="everyone (set ADGUARD_ALLOWED_CLIENTS to your computers' IPs)"
fi
cat <<EOF

=== Home lab ready ===
  https://admin.${LAB_DOMAIN}      dashboard: live metrics, history, processes, containers, services,
                                   devices, tasks (ztask board), DNS, settings; tabs are JSON in
                                   ~/homelab/panel.local/tabs/ (see control-pane's README)
                                   ${admin_note}
  https://adguard.${LAB_DOMAIN}    AdGuard Home (same login; a route in ~/homelab/panel/routes.json)
  https://media.${LAB_DOMAIN}      Jellyfin: videos, photos and free-to-air TV. TVs and phones:
                                   http://${LAB_IP:-<LAB_IP>}:${MEDIA_HTTP_PORT:-8097}. Users "admin" and "tv",
                                   passwords JELLYFIN_*_PASSWORD in $DEST/.env
  https://${LAB_IP:-<LAB_IP>}            gopush app (also https://push.${LAB_DOMAIN}): install it on phones,
                                   encrypted notifications between devices (Web Push)
  http://${LAB_IP:-<LAB_IP>}/lab-push-ca.crt  root to trust for gopush only (name-constrained);
                                   SHA-256 $(openssl x509 -in "$DEST/push-ca/public/root.crt" -noout -fingerprint -sha256 2>/dev/null | cut -d= -f2)
  DNS allow-list: ${dns_note}
  Only private networks (LAN + WireGuard) can open them; nothing is exposed to the internet.
  DNS for the network: point your router's DNS (or each device) to ${LAB_IP:-<LAB_IP>}
  HTTPS: trust http://${LAB_IP:-<LAB_IP>}/lab-push-ca.crt once per device (name-constrained lab CA)
  Remote access: add devices on the admin page or with wg-peer <device>
                 (forward UDP ${WG_PORT:-51820} on the router; set WG_ENDPOINT)
EOF
