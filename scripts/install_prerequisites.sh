#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

echo "=== Installing prerequisites ==="

# shellcheck disable=SC2046
sudo pacman -S $(pkg_flags) zip unzip base-devel git

if command -v yay &>/dev/null; then
  if is_fresh; then
    yay_pkg=$(pacman -Qqo "$(command -v yay)" 2>/dev/null || echo yay-bin)
    echo "  Reinstalling $yay_pkg..."
    yay -S --noconfirm "$yay_pkg"
  else
    echo "  yay already installed (upgraded with the system by yay -Syu)"
  fi
else
  echo "  Installing yay..."
  build="$(mktemp -d)"
  git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$build/yay-bin"
  (cd "$build/yay-bin" && makepkg -si --needed --noconfirm)
  rm -rf "$build"
fi

echo "=== Prerequisites installed ==="
