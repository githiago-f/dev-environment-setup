#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REQ_FILE="$REPO_DIR/github_requirements.txt"
BIN_DIR="${HOME}/.local/bin"
mkdir -p "$BIN_DIR"

detect_asset() {
  local assets="$1"
  local arch
  arch="$(uname -m)"
  local os
  os="$(uname -s | tr '[:upper:]' '[:lower:]')"

  # normalize arch names
  case "$arch" in
    x86_64) arch="amd64" ;;
    aarch64) arch="arm64" ;;
  esac

  # drop checksums/signatures/packages, then match os + arch first, then os only
  local candidates
  candidates=$(echo "$assets" | tr ',' '\n' | grep -viE '(checksum|\.sha[0-9]*|\.sig|\.asc|\.pem|\.sbom|\.deb|\.rpm|\.apk)' || true)
  for pattern in "${os}[_-]${arch}" "${os}[_-]x86_64" "${os}"; do
    echo "$candidates" | grep -iE "$pattern" | head -1 && return 0
  done
  echo "$candidates" | head -1
}

install_github_release() {
  local repo="$1"
  local tag url name

  echo "--- Installing $repo ---"

  local release_json
  release_json=$(curl -fsSL "https://api.github.com/repos/${repo}/releases/latest" || true)
  tag=$(echo "$release_json" | grep '"tag_name"' | head -1 | cut -d'"' -f4)
  [ -z "$tag" ] && { warn "could not fetch latest release of $repo"; return; }

  name="${repo##*/}"
  local stamp="$STATE_DIR/release-${repo//\//_}"
  if ! is_fresh && [ -x "$BIN_DIR/$name" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$tag" ]; then
    echo "  $name $tag already installed"
    return
  fi

  local pairs selected
  pairs=$(echo "$release_json" | awk -F'"' '
    /"assets":/ {a=1; next}
    a && /"name":/ {n=$4}
    a && /"browser_download_url":/ {print n "|" $4; n=""}
  ')

  [ -z "$pairs" ] && { echo "  Warning: no assets found"; return; }

  selected=$(detect_asset "$(echo "$pairs" | cut -d'|' -f1 | paste -sd, -)")
  url=$(echo "$pairs" | grep -F "$selected" | cut -d'|' -f2 | head -1)
  [ -z "$url" ] && url=$(echo "$pairs" | cut -d'|' -f2 | head -1)

  echo "  Downloading $name $tag..."
  local work
  work="$(mktemp -d)"
  curl -fsSL "$url" -o "$work/download" || { warn "download failed: $url"; rm -rf "$work"; return; }

  # extract, then prefer an executable named like the repo, else the first executable
  mkdir -p "$work/x"
  case "$url" in
    *.tar.gz|*.tgz) tar -xzf "$work/download" -C "$work/x" ;;
    *.tar.xz)       tar -xJf "$work/download" -C "$work/x" ;;
    *.zip)          unzip -qo "$work/download" -d "$work/x" ;;
    *)              cp "$work/download" "$work/x/$name"; chmod +x "$work/x/$name" ;;
  esac
  local bin
  bin=$(find "$work/x" -type f -name "$name" | head -1)
  [ -z "$bin" ] && bin=$(find "$work/x" -type f -executable | head -1)
  if [ -z "$bin" ]; then
    warn "no executable found in $url"
  else
    install -m755 "$bin" "$BIN_DIR/$name"
    echo "$tag" > "$stamp"
    echo "  Installed $name $tag to $BIN_DIR/$name"
  fi
  rm -rf "$work"
}

while IFS= read -r line; do
  line="${line%%#*}"
  line="${line// /}"
  [ -z "$line" ] && continue
  install_github_release "$line"
done < "$REQ_FILE"

echo
echo "=== GitHub releases installed ==="
echo "  PATH includes: $BIN_DIR"
