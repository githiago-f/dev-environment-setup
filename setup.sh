#!/usr/bin/env bash
set -euo pipefail

# Safe to run again at any time: each run brings everything up to date.
#   ./setup.sh                 safe mode: my-scripts, GitHub SSH/signing, nvim config
#   ./setup.sh --full          everything: packages (yay -Syu), languages, tools, configs
#   ./setup.sh --full --fresh  same, but reinstall everything even if already current
#   --profile desktop|server   desktop (default): workstation / WSL with kitty, fonts, Proton
#                              apps, languages; server: headless home-lab box (homelab/).
#                              Remembered, so later runs keep the same profile.
#   --gh-email you@example.com sets your git email (git config --global user.email); the
#                              GitHub SSH key + commit signing are only set up with one
INSTALL=false
export SETUP_FRESH=0
PROFILE_ARG=""

usage() { echo "Usage: $0 [--full] [--fresh] [--profile desktop|server] [--gh-email you@example.com]"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --full) INSTALL=true ;;
    --fresh) SETUP_FRESH=1 ;;
    --gh-email|--gh-email=*)
      if [[ "$1" == *=* ]]; then GIT_EMAIL="${1#*=}"; else shift; GIT_EMAIL="${1:-}"; fi
      if [[ ! "$GIT_EMAIL" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]]; then
        echo "--gh-email: '$GIT_EMAIL' does not look like an email address"; exit 1
      fi
      export GIT_EMAIL ;;
    --profile)
      shift
      case "${1:-}" in desktop|server) PROFILE_ARG="$1" ;; *) usage; exit 1 ;; esac ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 1 ;;
  esac
  shift
done

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
[ -n "$PROFILE_ARG" ] && export SETUP_PROFILE="$PROFILE_ARG"
# shellcheck source=scripts/lib.sh
source "$REPO_DIR/scripts/lib.sh"
export SETUP_PROFILE
echo "$SETUP_PROFILE" > "$STATE_DIR/profile"
echo "=== Profile: $SETUP_PROFILE ==="
is_fresh && echo "=== Fresh mode: reinstalling everything ==="
FAILED=()
BIN_DIR="${HOME}/.local/bin"
mkdir -p "$BIN_DIR"

echo "=== Installing my-scripts to $BIN_DIR ==="
for f in "$REPO_DIR"/my-scripts/*; do
  [ -f "$f" ] && chmod +x "$f" && cp "$f" "$BIN_DIR/$(basename "$f")" && echo "  Installed $(basename "$f")"
done

export PATH="$BIN_DIR:$PATH"

if $INSTALL; then
  echo "=== Running setup scripts ==="
  # explicit order: prerequisites (unzip, yay) must run before anything that needs them
  # a failing script (often a download) is reported at the end instead of stopping the rest
  if is_server; then
    steps=(install_prerequisites install_requirements install_github_releases
           github_setup setup_tmux sync_config setup_homelab)
  else
    steps=(install_prerequisites install_requirements install_github_releases
           setup_languages install_tools github_setup setup_tmux sync_config)
  fi
  for name in "${steps[@]}"; do
    script="$REPO_DIR/scripts/$name.sh"
    echo "--- Running $name.sh ---"
    bash "$script" || FAILED+=("$name.sh")
    echo
  done
else
  echo "=== Running safe setup scripts ==="
  for script in "$REPO_DIR"/scripts/github_setup.sh "$REPO_DIR"/scripts/sync_config.sh; do
    if [ -f "$script" ]; then
      echo "--- Running $(basename "$script") ---"
      bash "$script" || FAILED+=("$(basename "$script")")
      echo
    fi
  done
fi

RC_FILE="$HOME/.bashrc"

echo "=== Registering $BIN_DIR in PATH ==="
LINE='export PATH="$HOME/.local/bin:$PATH"'
if ! grep -q "\.local/bin" "$RC_FILE" 2>/dev/null; then
  echo "$LINE" >> "$RC_FILE"
  echo "Added $BIN_DIR to $RC_FILE"
else
  echo "$BIN_DIR already registered in $RC_FILE"
fi

echo "=== Registering my-scripts loader in $RC_FILE ==="
MY_SCRIPTS_DIR="$REPO_DIR/my-scripts"
read -r -d '' BLOCK <<- 'BLOCK_EOF' || true
	# my-scripts: PATH and opener functions
	export PATH="__MY_SCRIPTS_DIR__:$PATH"
	for ___f in "__MY_SCRIPTS_DIR__"/*; do
	    [ -f "$___f" ] && [ -x "$___f" ] || continue
	    if head -3 "$___f" | grep -qs '# opener: cd'; then
	        ___n=$(basename "$___f")
	        eval "function $___n() { local d=\$(\"$___f\") && [ -n \"\$d\" ] && cd \"\$d\"; }"
	    fi
	done
BLOCK_EOF
BLOCK="${BLOCK//__MY_SCRIPTS_DIR__/$MY_SCRIPTS_DIR}"
upsert_block "setup repo" "$BLOCK" "$RC_FILE"

echo
if [ ${#FAILED[@]} -gt 0 ]; then
  echo "=== Setup finished with failures: ${FAILED[*]} ==="
  echo "    Everything else was applied; re-run setup.sh to retry the failed steps."
  exit 1
fi
echo "=== Setup complete ==="
