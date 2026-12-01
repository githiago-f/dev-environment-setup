# shellcheck shell=bash
# Shared helpers — sourced by setup.sh and scripts/*.sh, not run on its own.
#
# Re-run model:
#   default        every run brings things up to date (installs what is missing,
#                  upgrades what is installed, rewrites managed config blocks)
#   SETUP_FRESH=1  (setup.sh --fresh) reinstall everything even if it is current.
#                  Never deletes user data (node versions, JDKs, keys, configs).

SETUP_FRESH="${SETUP_FRESH:-0}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/setup-repo"
mkdir -p "$STATE_DIR"

is_fresh() { [ "$SETUP_FRESH" = 1 ]; }

# desktop (default: workstation / WSL) or server (headless home-lab box); setup.sh
# remembers the last one in $STATE_DIR/profile so a plain re-run keeps it
SETUP_PROFILE="${SETUP_PROFILE:-$(cat "$STATE_DIR/profile" 2>/dev/null || echo desktop)}"
is_server() { [ "$SETUP_PROFILE" = server ]; }

warn() { echo "  Warning: $*" >&2; }

# Flags for pacman/yay -S: skip up-to-date packages unless --fresh.
pkg_flags() {
  if is_fresh; then echo "--noconfirm"; else echo "--needed --noconfirm"; fi
}

# Run nvm/sdkman functions, which reference unset variables and rely on failing
# commands internally: run them without -e/-u and return their status.
run_relaxed() {
  local rc=0
  set +eu
  "$@"
  rc=$?
  set -eu
  return $rc
}

# retry <attempts> <command...> — re-runs a flaky network step with a growing pause
retry() {
  local attempts="$1" n=1
  shift
  until "$@"; do
    if [ "$n" -ge "$attempts" ]; then
      warn "failed after $attempts attempts: $*"
      return 1
    fi
    warn "attempt $n/$attempts failed: $* — retrying in $((n * 10))s"
    sleep $((n * 10))
    n=$((n + 1))
  done
}

# GitHub API GET; uses $GITHUB_TOKEN when set (CI runners share IPs and hit the
# 60 requests/hour anonymous limit quickly).
github_api() {
  local auth=()
  [ -n "${GITHUB_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
  curl -fsSL "${auth[@]}" "https://api.github.com/$1"
}

# Latest release tag of a GitHub repo ("" on failure).
github_latest_tag() {
  github_api "repos/$1/releases/latest" 2>/dev/null |
    grep '"tag_name"' | head -1 | cut -d'"' -f4 || true
}

# upsert_block <name> <content> [file]
# Keeps exactly one "# >>> name >>>" ... "# <<< name <<<" block in file (default ~/.bashrc):
# appends it if missing, rewrites it in place if its content changed, otherwise leaves it.
upsert_block() {
  local name="$1" content="$2" file="${3:-$HOME/.bashrc}"
  local start="# >>> $name >>>" end="# <<< $name <<<"
  local block
  block=$(printf '%s\n%s\n%s' "$start" "$content" "$end")
  touch "$file"

  local has_start=0 has_end=0
  grep -qxF "$start" "$file" && has_start=1
  grep -qxF "$end" "$file" && has_end=1

  if [ $has_start = 0 ] && [ $has_end = 0 ]; then
    printf '\n%s\n' "$block" >> "$file"
    echo "  Added '$name' block to $file"
    return
  fi
  if [ $has_start != $has_end ]; then
    warn "'$name' block in $file has only one of its markers — fix it by hand; leaving it alone"
    return 1
  fi

  local tmp
  tmp=$(mktemp)
  # ENVIRON (not -v) so backslashes in the block are kept verbatim
  B="$block" awk -v s="$start" -v e="$end" '
    $0 == s { if (!done) print ENVIRON["B"]; done = 1; skip = 1; next }
    skip && $0 == e { skip = 0; next }
    !skip
  ' "$file" > "$tmp"

  if cmp -s "$tmp" "$file"; then
    echo "  '$name' block in $file is up to date"
  else
    cat "$tmp" > "$file"   # keep the original file (inode, permissions, symlinks)
    echo "  Updated '$name' block in $file"
  fi
  rm -f "$tmp"
}

# write_if_changed <target> — reads new content from stdin; writes it only when it differs,
# keeping a timestamped backup of a previous version that is being replaced.
write_if_changed() {
  local target="$1" tmp
  tmp=$(mktemp)
  cat > "$tmp"
  mkdir -p "$(dirname "$target")"
  if [ -f "$target" ] && cmp -s "$tmp" "$target"; then
    echo "  $target is up to date"
    rm -f "$tmp"
    return
  fi
  if [ -f "$target" ]; then
    cp "$target" "$target.bak.$(date +%Y%m%d%H%M%S)"
    echo "  Backed up previous $target"
  fi
  mv "$tmp" "$target"
  echo "  Wrote $target"
}
