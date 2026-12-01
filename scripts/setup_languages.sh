#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

YAY_AVAILABLE=false
if command -v yay &>/dev/null; then
  YAY_AVAILABLE=true
fi

install_zig() {
  echo "=== Installing Zig ==="
  if $YAY_AVAILABLE; then
    # shellcheck disable=SC2046 # pkg_flags is a list of flags
    yay -S $(pkg_flags) zig
  else
    local version
    version=$(curl -s https://ziglang.org/download/index.json | python3 -c "import sys,json; print(json.load(sys.stdin)['master']['version'])")
    local url="https://ziglang.org/builds/zig-linux-x86_64-${version}.tar.xz"
    curl -fsSL "$url" -o /tmp/zig.tar.xz
    sudo tar -xf /tmp/zig.tar.xz -C /usr/local --strip-components=1
    rm /tmp/zig.tar.xz
    echo "Zig $version installed to /usr/local"
  fi
}

sdkman_init() {
  # shellcheck disable=SC1091
  source "$HOME/.sdkman/bin/sdkman-init.sh"
}

# SDKMAN counts as installed only when its init script exists and a shell rc loads it;
# the installer writes the rc snippet last, so anything less is a half-finished install
sdkman_complete() {
  [ -s "$HOME/.sdkman/bin/sdkman-init.sh" ] &&
    grep -qsF "sdkman-init.sh" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"
}

sdkman_install_once() {
  rm -rf "$HOME/.sdkman"   # the installer refuses to run over a partial install
  curl -fsSL "https://get.sdkman.io" | bash && sdkman_complete
}

install_sdkman() {
  echo "=== Installing SDKMAN ==="
  if [ -d "$HOME/.sdkman" ] && ! sdkman_complete; then
    warn "incomplete SDKMAN install found (an earlier install was interrupted) — reinstalling"
  fi
  if sdkman_complete; then
    run_relaxed sdkman_init
    if is_fresh; then
      run_relaxed sdk selfupdate force </dev/null || warn "sdk selfupdate force failed"
    else
      run_relaxed sdk selfupdate </dev/null || warn "sdk selfupdate failed"
    fi
    run_relaxed sdk update </dev/null || warn "sdk update failed"
  else
    retry 3 sdkman_install_once || { rm -rf "$HOME/.sdkman"; return 1; }
    run_relaxed sdkman_init
  fi
}

nvm_load() {
  export NVM_DIR="$HOME/.nvm"
  # shellcheck disable=SC1091
  [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
}

install_nvm() {
  echo "=== Installing NVM + Node LTS ==="
  local latest current=""
  latest=$(github_latest_tag nvm-sh/nvm)
  [ -z "$latest" ] && latest="v0.40.3"
  if [ -s "$HOME/.nvm/nvm.sh" ]; then
    run_relaxed nvm_load
    current="v$(run_relaxed nvm --version)"
  fi

  # the official installer also upgrades an existing ~/.nvm in place
  if is_fresh || [ "$current" != "$latest" ]; then
    echo "  nvm ${current:-not installed} -> $latest"
    curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/${latest}/install.sh" | bash
  else
    echo "  nvm $current is the latest"
  fi
  run_relaxed nvm_load

  # installs the newest LTS if it is not installed yet; a no-op otherwise
  run_relaxed nvm install --lts || warn "nvm install --lts failed"
  if [ ! -s "$NVM_DIR/alias/default" ]; then
    run_relaxed nvm alias default 'lts/*' || warn "could not set default node"
  fi
}

install_go() {
  echo "=== Installing Go ==="
  if $YAY_AVAILABLE; then
    # shellcheck disable=SC2046 # pkg_flags is a list of flags
    yay -S $(pkg_flags) go
  else
    local version
    version=$(curl -s https://go.dev/dl/ | grep -oP 'go[\d]+\.[\d]+\.[\d]+\.linux-amd64\.tar\.gz' | head -1 | sed 's/\.linux-amd64\.tar\.gz//')
    curl -fsSL "https://go.dev/dl/${version}.linux-amd64.tar.gz" -o /tmp/go.tar.gz
    sudo rm -rf /usr/local/go
    sudo tar -C /usr/local -xzf /tmp/go.tar.gz
    rm /tmp/go.tar.gz
    export PATH="$PATH:/usr/local/go/bin"
    echo "Go installed: $(go version)"
  fi
}

install_golangci_lint() {
  echo "=== Installing golangci-lint ==="
  if $YAY_AVAILABLE; then
    # shellcheck disable=SC2046 # pkg_flags is a list of flags
    yay -S $(pkg_flags) golangci-lint-bin
  else
    curl -sSfL https://raw.githubusercontent.com/golangci/golangci-lint/master/install.sh | sh -s -- -b "$(go env GOPATH)/bin" v1.60.1
  fi
}

# one failing installer (often a download) must not stop the others
failed=()
for step in install_zig install_sdkman install_nvm install_go install_golangci_lint; do
  "$step" || failed+=("$step")
done

echo
if [ ${#failed[@]} -gt 0 ]; then
  warn "failed: ${failed[*]} — re-run setup.sh to retry"
  exit 1
fi
echo "=== Setup complete ==="
echo "You may need to restart your shell or source the new files."
