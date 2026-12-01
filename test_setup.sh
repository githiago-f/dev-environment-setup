#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
TEMP_HOME="$(mktemp -d)"
RC_FILE="$TEMP_HOME/.bashrc"
PASS=0
FAIL=0

cleanup() {
  rm -rf "$TEMP_HOME"
}
trap cleanup EXIT

# run setup.sh against the temp HOME; print its full output only if it fails
run_setup() {
  local log="$TEMP_HOME/setup.log"
  if HOME="$TEMP_HOME" bash "$REPO_DIR/setup.sh" >"$log" 2>&1 </dev/null; then
    tail -1 "$log"
  else
    echo "setup.sh failed:"; cat "$log"; exit 1
  fi
}

pass() {
  echo "  PASS: $1"
  PASS=$((PASS + 1))
}
fail() {
  echo "  FAIL: $1"
  FAIL=$((FAIL + 1))
}

# --- test 1: setup.sh adds the block to .bashrc ---
echo "=== Test 1: setup.sh registers block in .bashrc ==="
echo "# existing content" > "$RC_FILE"
run_setup

if ! grep -q '# >>> setup repo >>>' "$RC_FILE"; then
  fail "block marker not found in .bashrc"
else
  pass "block marker found in .bashrc"
fi

if grep -q "$REPO_DIR/my-scripts" "$RC_FILE"; then
  pass "block contains correct my-scripts path"
else
  fail "block missing my-scripts path"
fi

# --- test 2: opener functions work when sourced ---
echo "=== Test 2: sourced .bashrc creates opener functions ==="
# shellcheck source=/dev/null
source "$RC_FILE"

if declare -f gc &>/dev/null; then
  pass "opener function 'gc' defined"
else
  fail "opener function 'gc' not defined"
fi

if declare -f np &>/dev/null; then
  pass "opener function 'np' defined"
else
  fail "opener function 'np' not defined"
fi

# --- test 3: idempotent (running again doesn't duplicate) ---
echo "=== Test 3: setup.sh is idempotent ==="
BEFORE=$(wc -l < "$RC_FILE")
run_setup
AFTER=$(wc -l < "$RC_FILE")

if [ "$BEFORE" -eq "$AFTER" ]; then
  pass "no duplicate lines added on second run"
else
  fail "duplicate lines added: $BEFORE -> $AFTER lines"
fi

# --- test 4: PATH entry for my-scripts is present ---
echo "=== Test 4: PATH includes my-scripts directory ==="
NEW_SESSION_PATH=$(bash -c "source '$RC_FILE' && echo \$PATH")
if [[ "$NEW_SESSION_PATH" == *"$REPO_DIR/my-scripts"* ]]; then
  pass "PATH includes my-scripts directory"
else
  fail "PATH missing my-scripts directory"
fi

# --- test 5: --gh-email sets the git email; an invalid one is refused ---
echo "=== Test 5: --gh-email ==="
GH_HOME="$(mktemp -d)"
if HOME="$GH_HOME" bash "$REPO_DIR/setup.sh" --gh-email ci@example.invalid >/dev/null 2>&1 </dev/null &&
   [ "$(HOME="$GH_HOME" git config --global user.email)" = ci@example.invalid ]; then
  pass "--gh-email sets git user.email"
else
  fail "--gh-email did not set git user.email"
fi
if HOME="$GH_HOME" bash "$REPO_DIR/setup.sh" --gh-email not-an-email >/dev/null 2>&1 </dev/null; then
  fail "--gh-email accepted an invalid address"
else
  pass "--gh-email rejects an invalid address"
fi
rm -rf "$GH_HOME"

# --- test 6: lab-rotate stores the password in Proton Pass, then applies the same one ---
echo "=== Test 6: lab-rotate (pass-cli + ssh stubs) ==="
RT="$(mktemp -d)"
mkdir -p "$RT/bin"
cat > "$RT/bin/pass-cli" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "info "*) exit 0 ;;
  "item update") [ -f "$RT/created" ] || exit 1
                 for a in "$@"; do case "$a" in password=*) echo "${a#password=}" > "$RT/stored" ;; esac; done ;;
  "item create") touch "$RT/created"
                 while [ $# -gt 0 ]; do [ "$1" = --password ] && echo "$2" > "$RT/stored"; shift; done ;;
esac
STUB
cat > "$RT/bin/ssh" <<'STUB'
#!/usr/bin/env bash
[ "${*: -1}" = true ] && exit 0
[ -f "$RT/ssh_fail" ] && exit 1
cat > "$RT/applied"
STUB
chmod +x "$RT/bin/"*
export RT
rotate() { PATH="$RT/bin:$PATH" bash "$REPO_DIR/my-scripts/lab-rotate" box >"$RT/out" 2>&1; }
if rotate && grep -q "created" "$RT/out" && [ -s "$RT/stored" ] && cmp -s "$RT/stored" "$RT/applied"; then
  pass "first run creates the Proton Pass item and applies the same password"
else
  fail "first run: $(cat "$RT/out")"
fi
first="$(cat "$RT/stored")"
if rotate && grep -q "updated" "$RT/out" && cmp -s "$RT/stored" "$RT/applied" && [ "$(cat "$RT/stored")" != "$first" ] &&
   [ "$(wc -c < "$RT/stored")" -ge 32 ]; then
  pass "second run updates the item with a new 32-char password"
else
  fail "second run: $(cat "$RT/out")"
fi
touch "$RT/ssh_fail"
if ! rotate && grep -q "did not take it" "$RT/out"; then
  pass "a failed apply is reported (exit 1)"
else
  fail "failed apply not reported: $(cat "$RT/out")"
fi
rm -rf "$RT"
unset RT

# --- summary ---
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
