#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
pkgs=()
for req in "$REPO_DIR/requirements.txt" "$REPO_DIR/requirements-$SETUP_PROFILE.txt"; do
  [ -f "$req" ] || continue
  while IFS= read -r line; do
    line="${line%%#*}"        # strip comments
    line="${line// /}"        # strip whitespace
    [ -z "$line" ] && continue
    pkgs+=("$line")
  done < "$req"
done
echo "  profile: $SETUP_PROFILE"

if command -v yay &>/dev/null; then
  PM=(yay)
elif command -v pacman &>/dev/null; then
  PM=(sudo pacman)
else
  warn "no package manager found, skipping ${pkgs[*]}"
  exit 0
fi

# One transaction: sync, upgrade everything already installed (repo + AUR), install
# what is missing. --needed skips current packages; --fresh drops it to reinstall them.
echo "=== Upgrading system and installing ${#pkgs[@]} packages ==="
# shellcheck disable=SC2046
if ! "${PM[@]}" -Syu $(pkg_flags) "${pkgs[@]}"; then
  warn "batch install failed — retrying one package at a time"
  for pkg in "${pkgs[@]}"; do
    # shellcheck disable=SC2046
    "${PM[@]}" -S $(pkg_flags) "$pkg" || warn "failed to install $pkg"
  done
fi

echo
echo "=== Requirements installed ==="
