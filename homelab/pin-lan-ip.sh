#!/usr/bin/env bash
# Pins the box's LAN address so it never changes (DNS clients, WireGuard configs and the
# registrar all point at it). Run by setup_homelab.sh when LAB_STATIC_IP is set:
#   LAB_STATIC_IP=auto          keep the address the box has now (its current DHCP lease)
#   LAB_STATIC_IP=192.168.0.50  use this one (same subnet)
# Prefix and gateway are copied from the live default route, DNS is the gateway plus Quad9;
# nothing else about the network changes. Works with NetworkManager, systemd-networkd or
# dhcpcd, whichever manages the interface. Idempotent: no change, no network blip.
# Tell the router too (DHCP reservation, or an address outside its DHCP pool), so it never
# hands this address to another device.
#   pin-lan-ip.sh <auto|address>     DRY_RUN=1 prints what it would do
set -euo pipefail

want="${1:?usage: pin-lan-ip.sh <auto|address>}"
MARK="homelab: static LAN address (pin-lan-ip.sh)"

run() { if [ -n "${DRY_RUN:-}" ]; then echo "  would run: $*"; else "$@"; fi; }
write_root() { # write_root <file>: stdin -> file (root), only when it changed
  local tmp; tmp=$(mktemp)
  cat > "$tmp"
  if cmp -s "$tmp" "$1" 2>/dev/null || sudo cmp -s "$tmp" "$1" 2>/dev/null; then rm -f "$tmp"; return 1; fi
  if [ -n "${DRY_RUN:-}" ]; then echo "  would write $1:"; sed 's/^/    /' "$tmp"; rm -f "$tmp"; return 0; fi
  sudo install -D -m 644 "$tmp" "$1"
  rm -f "$tmp"
}

route=$(ip -4 route show default | head -1)
dev=$(awk '{for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit }}' <<<"$route")
gw=$(awk '{for (i = 1; i < NF; i++) if ($i == "via") { print $(i + 1); exit }}' <<<"$route")
[ -n "$dev" ] && [ -n "$gw" ] || { echo "  no default route: LAN address not pinned" >&2; exit 1; }
cidr=$(ip -4 -o addr show dev "$dev" scope global | awk '{print $4; exit}')
[ -n "$cidr" ] || { echo "  $dev has no IPv4 address: not pinned" >&2; exit 1; }
prefix="${cidr#*/}"
ip="${cidr%/*}"
[ "$want" = auto ] || ip="$want"
[[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "  LAB_STATIC_IP=$want is not an IPv4 address" >&2; exit 1; }

manager="${MANAGER:-}"
if [ -z "$manager" ]; then
  if systemctl is-active --quiet NetworkManager 2>/dev/null; then manager="nm"
  elif systemctl is-active --quiet systemd-networkd 2>/dev/null &&
    networkctl status "$dev" 2>/dev/null | grep -qiE 'State: .*(configured|configuring)'; then manager="networkd"
  elif systemctl is-active --quiet dhcpcd 2>/dev/null || systemctl is-active --quiet "dhcpcd@$dev" 2>/dev/null; then manager="dhcpcd"
  else
    echo "  no NetworkManager, systemd-networkd or dhcpcd managing $dev: pin $ip/$prefix by hand" >&2
    exit 1
  fi
fi

case "$manager" in
  nm)
    con=$(nmcli -g GENERAL.CONNECTION device show "$dev")
    [ -n "$con" ] || { echo "  NetworkManager: no connection on $dev" >&2; exit 1; }
    cur="$(nmcli -g ipv4.method,ipv4.addresses,ipv4.gateway connection show "$con" | tr '\n' ' ')"
    if [ "$cur" = "manual $ip/$prefix $gw " ]; then
      echo "  $dev ($con): $ip/$prefix already static (NetworkManager)"
      exit 0
    fi
    run sudo nmcli connection modify "$con" ipv4.method manual ipv4.addresses "$ip/$prefix" \
      ipv4.gateway "$gw" ipv4.dns "$gw 9.9.9.9" ipv4.ignore-auto-dns yes
    run sudo nmcli device reapply "$dev"
    echo "  $dev ($con): pinned to $ip/$prefix, gateway $gw (NetworkManager)"
    ;;
  networkd)
    # 05- sorts before distro/installer files, so this one matches the interface first
    if printf '%s\n' "# $MARK" "[Match]" "Name=$dev" "" "[Network]" "Address=$ip/$prefix" \
      "Gateway=$gw" "DNS=$gw" "DNS=9.9.9.9" | write_root /etc/systemd/network/05-homelab-lan.network; then
      run sudo networkctl reload
      run sudo networkctl reconfigure "$dev"
      echo "  $dev: pinned to $ip/$prefix, gateway $gw (systemd-networkd)"
    else
      echo "  $dev: $ip/$prefix already static (systemd-networkd)"
    fi
    ;;
  dhcpcd)
    conf=/etc/dhcpcd.conf
    current=$(sudo cat "$conf" 2>/dev/null || true)
    block=$(printf '%s\n' "# >>> $MARK >>>" "interface $dev" "static ip_address=$ip/$prefix" \
      "static routers=$gw" "static domain_name_servers=$gw 9.9.9.9" "# <<< $MARK <<<")
    rest=$(awk -v m="$MARK" 'index($0, "# >>> " m) {skip = 1} !skip {print} index($0, "# <<< " m) {skip = 0}' <<<"$current")
    if printf '%s\n%s\n' "$rest" "$block" | write_root "$conf"; then
      run sudo systemctl restart dhcpcd 2>/dev/null || run sudo systemctl restart "dhcpcd@$dev"
      echo "  $dev: pinned to $ip/$prefix, gateway $gw (dhcpcd)"
    else
      echo "  $dev: $ip/$prefix already static (dhcpcd)"
    fi
    ;;
  *) echo "  unknown MANAGER=$manager" >&2; exit 2 ;;
esac
