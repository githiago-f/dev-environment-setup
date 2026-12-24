#!/usr/bin/env bash
# Post-setup assertions. Run as the target user in an interactive shell so ~/.bashrc
# is loaded the way a new terminal would load it:   bash -i tests/checks.sh [--full] [--server]
# Prints PASS/FAIL lines; exit status is the number of failures (capped at 255).
FULL=false
SERVER=false
for arg in "$@"; do
  case "$arg" in --full) FULL=true ;; --server) SERVER=true ;; esac
done

fails=0
check() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "  PASS: $desc"
  else
    echo "  FAIL: $desc"
    fails=$((fails + 1))
  fi
}
# a managed "# >>> name >>>" block must appear exactly once
one_block() { [ "$(grep -cxF "# >>> $1 >>>" ~/.bashrc)" = 1 ] && [ "$(grep -cxF "# <<< $1 <<<" ~/.bashrc)" = 1 ]; }
at_most_once() { [ "$(grep -cF "$1" ~/.bashrc)" -le 1 ]; }

check "'setup repo' block exactly once"   one_block "setup repo"
check "opener gc defined"                 declare -f gc
check "opener op defined"                 declare -f op
check "opener np defined"                 declare -f np
check "nvim config synced"                test -f ~/.config/nvim/init.lua
check "skills synced"                    test -f ~/.claude/skills/cloud-backup/SKILL.md -a -f ~/.claude/skills/aws-sso-wsl/SKILL.md -a -x ~/.claude/skills/docker-up/scripts/docker-up.sh -a -f ~/.claude/skills/claude-mem/SKILL.md
check "git signing configured"            test "$(git config --global gpg.format)" = ssh

if $FULL; then
  # every profile
  for bin in yay fzf rg fd gh nvim tmux lazygit jq rclone; do
    check "$bin on PATH" command -v "$bin"
  done
  check "'tmux' block exactly once"       one_block "tmux"
  check "tmux.conf present"               test -f ~/.config/tmux/tmux.conf
fi

if $FULL && ! $SERVER; then
  # desktop: languages, dev tools, Proton apps, kitty
  for bin in go zig golangci-lint node npm lazyapi gopls swag task ztask claude pass-cli; do
    check "$bin on PATH" command -v "$bin"
  done
  check "Proton VPN + Pass installed"     pacman -Q proton-vpn-gtk-app proton-pass-bin proton-pass-cli-bin
  check "nvm loaded"                      declare -f nvm
  check "nvm default alias set"           test -s "$NVM_DIR/alias/default"
  check "sdk loaded"                      declare -f sdk
  check "nvm loader at most once"         at_most_once 'NVM_DIR/nvm.sh'
  check "sdkman init at most once"        at_most_once 'sdkman-init.sh'
  check "go/bin on PATH once in .bashrc"  at_most_once 'go/bin'
  check "kitty option set once"           test "$(grep -c confirm_os_window_close ~/.config/kitty/kitty.conf)" = 1
fi

if $FULL && $SERVER; then
  # server: home lab, no desktop apps
  for bin in docker wg qrencode wg-peer; do
    check "$bin on PATH" command -v "$bin"
  done
  check "no desktop apps (kitty, Proton)" bash -c '! command -v kitty && ! pacman -Q proton-vpn-gtk-app'
  check "profile remembered as server"    test "$(cat ~/.local/state/setup-repo/profile)" = server
  check "homelab files installed"         test -f ~/homelab/compose.yaml -a -f ~/homelab/Caddyfile -a -x ~/homelab/bootstrap-adguard.sh
  check "Jellyfin files + media folders"   test -x ~/homelab/bootstrap-jellyfin.sh -a -s ~/homelab/iptv/oficiais.m3u -a -d ~/homelab/media/fotos -a -O ~/homelab/jellyfin/config
  check ".env private, HOMELAB_DIR set"   bash -c '[ "$(stat -c %a ~/homelab/.env)" = 600 ] && grep -qx "HOMELAB_DIR=$HOME/homelab" ~/homelab/.env'
  check "admin page source + tools"       test -f ~/homelab/labctl/Dockerfile -a -x ~/homelab/wg-peer -a -x ~/.local/bin/lab-passwd
  check "LAB_IP detected"                 grep -qE "^LAB_IP=[0-9]" ~/homelab/.env
  check "compose config valid"            bash -c 'cd ~/homelab && sudo docker compose config --quiet'
  check "WireGuard server config (600)"   bash -c '[ "$(sudo stat -c %a /etc/wireguard/wg0.conf)" = 600 ] && sudo grep -q "^Address = 10.13.13.1/24" /etc/wireguard/wg0.conf'
  # a device is added once; later runs must keep it and refuse a duplicate
  [ -f ~/homelab/wireguard/ci-phone.conf ] || wg-peer ci-phone >/dev/null 2>&1
  check "wg-peer wrote a client config"   grep -q "^Address = 10.13.13.2/32" ~/homelab/wireguard/ci-phone.conf
  check "wg-peer refuses a duplicate"     bash -c '! wg-peer ci-phone'
  check "server has exactly one peer"     test "$(sudo grep -c '^\[Peer\]' /etc/wireguard/wg0.conf)" = 1
fi

if $FULL; then
  check "ts / keys on PATH"               command -v ts keys
  check "tmux.conf loads without errors"  tmux -L checks -f ~/.config/tmux/tmux.conf start-server \; show -gv prefix
  check "tmux-resurrect + continuum"      test -f ~/.config/tmux/plugins/tmux-resurrect/resurrect.tmux -a -f ~/.config/tmux/plugins/tmux-continuum/continuum.tmux
  # end to end: the whole nvim config loads on this machine and every key gets collected
  keys_ok() {
    keys --no-open >/dev/null 2>&1 || return 1
    local counts
    counts=$(sed 's/^window.KEYS = //; s/;$//' ~/.cache/keys/data.js | jq -r '[.tools[] | [.sections[].keys[]] | length] | join(" ")')
    echo "    (keys: nvim/tmux = $counts)" >&2
    set -- $counts
    [ "${1:-0}" -gt 150 ] && [ "${2:-0}" -gt 50 ]
  }
  check "keys cheat sheet (nvim config loads, nvim+tmux keys collected)" keys_ok
fi

echo "  -> $fails failure(s)"
exit $(( fails > 255 ? 255 : fails ))
