#!/usr/bin/env bash
# Post-setup assertions. Run as the target user in an interactive shell so ~/.bashrc
# is loaded the way a new terminal would load it:   bash -i tests/checks.sh [--full]
# Prints PASS/FAIL lines; exit status is the number of failures (capped at 255).
FULL=false
[ "${1:-}" = "--full" ] && FULL=true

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
check "git signing configured"            test "$(git config --global gpg.format)" = ssh

if $FULL; then
  for bin in yay fzf rg fd gh nvim tmux lazygit go zig golangci-lint node npm lazyapi gopls swag task ztask claude; do
    check "$bin on PATH" command -v "$bin"
  done
  check "nvm loaded"                      declare -f nvm
  check "nvm default alias set"           test -s "$NVM_DIR/alias/default"
  check "sdk loaded"                      declare -f sdk
  check "'tmux' block exactly once"       one_block "tmux"
  check "nvm loader at most once"         at_most_once 'NVM_DIR/nvm.sh'
  check "sdkman init at most once"        at_most_once 'sdkman-init.sh'
  check "go/bin on PATH once in .bashrc"  at_most_once 'go/bin'
  check "tmux.conf present"               test -f ~/.config/tmux/tmux.conf
  check "kitty option set once"           test "$(grep -c confirm_os_window_close ~/.config/kitty/kitty.conf)" = 1
fi

echo "  -> $fails failure(s)"
exit $(( fails > 255 ? 255 : fails ))
