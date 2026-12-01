#!/usr/bin/env bash
# Installs dev CLIs that are not in the Arch repos/AUR:
#   - Go tools from go_tools.txt (go install ...@latest) into $(go env GOPATH)/bin
#   - ztask, as the ztask-bin pacman package built from the PKGBUILD in its latest GitHub release
#   - Claude Code, with the official native installer (it keeps itself updated)
set -euo pipefail
source "$(dirname "$0")/lib.sh"

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GO_TOOLS_FILE="$REPO_DIR/go_tools.txt"
RC_FILE="$HOME/.bashrc"

install_go_tools() {
  echo "=== Installing Go tools ==="
  if ! command -v go &>/dev/null; then
    echo "  Warning: go not found — run setup_languages.sh first; skipping Go tools"
    return
  fi
  local gobin
  gobin="$(go env GOPATH)/bin"
  export PATH="$gobin:$PATH"

  while IFS= read -r line; do
    line="${line%%#*}"
    line="${line// /}"
    [ -z "$line" ] && continue
    echo "--- go install $line@latest ---"
    go install "$line@latest" || warn "failed to install $line"
  done < "$GO_TOOLS_FILE"

  # a hand-written go/bin PATH line outside the managed block counts as done
  if ! grep -qxF "# >>> go bin >>>" "$RC_FILE" 2>/dev/null && grep -qF 'go/bin' "$RC_FILE" 2>/dev/null; then
    echo "  $gobin already in PATH via $RC_FILE"
  else
    upsert_block "go bin" "export PATH=\"$gobin:\$PATH\"" "$RC_FILE"
  fi
}

install_ztask() {
  echo "=== Installing ztask ==="
  local latest installed
  latest=$(github_latest_tag githiago-f/ztask)
  latest="${latest#v}"
  if [ -z "$latest" ]; then
    echo "  Warning: could not fetch latest ztask release — skipping"
    return
  fi
  installed=$(pacman -Q ztask-bin 2>/dev/null | awk '{print $2}' || true)
  if ! is_fresh && [ "${installed%-*}" = "$latest" ]; then
    echo "  ztask-bin $installed already installed"
    return
  fi

  local build
  build="$(mktemp -d)"
  curl -fsSL "https://github.com/githiago-f/ztask/releases/download/v${latest}/PKGBUILD" -o "$build/PKGBUILD"
  # -f rebuilds even if a package file exists; no --needed so --fresh reinstalls
  (cd "$build" && makepkg -sif --noconfirm)
  rm -rf "$build"
  echo "  ztask $latest installed"
}

install_claude() {
  echo "=== Installing Claude Code ==="
  local claude_bin
  claude_bin=$(command -v claude || true)
  [ -z "$claude_bin" ] && [ -x "$HOME/.local/bin/claude" ] && claude_bin="$HOME/.local/bin/claude"
  if [ -n "$claude_bin" ] && ! is_fresh; then
    "$claude_bin" update </dev/null || warn "claude update failed"
    return
  fi
  curl -fsSL https://claude.ai/install.sh | bash
}

install_go_tools
install_ztask
install_claude

echo
echo "=== Tools installed ==="
