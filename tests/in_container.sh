#!/usr/bin/env bash
# Runs inside a fresh archlinux container (as root) — started by test_docker.sh.
# Runs setup.sh RUNS times as a normal sudo user, then once more with --fresh, and after
# every run checks the result and that re-running left .bashrc and configs unchanged.
#
# env: MODE (--full | ""), RUNS (default 3), FRESH (1 = add a final --fresh run),
#      PROFILE (desktop | server, default desktop)
set -euo pipefail

MODE="${MODE---full}"
RUNS="${RUNS:-3}"
FRESH="${FRESH:-1}"
PROFILE="${PROFILE:-desktop}"
FULL_FLAG=""
[ "$MODE" = "--full" ] && FULL_FLAG="--full"
CHECK_FLAGS="$FULL_FLAG"
if [ "$PROFILE" = server ]; then
  MODE="$MODE --profile server"
  CHECK_FLAGS="$CHECK_FLAGS --server"
fi

echo "### bootstrap container"
pacman -Syu --noconfirm --needed sudo git base-devel openssh which >/dev/null
useradd -m dev
echo "dev ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/dev
# github_setup.sh only sets up keys/signing with an email: pass it the way a user would
MODE="$MODE --gh-email ci@example.invalid"
su - dev -c "cp -r /repo ~/setup"

# login shell for a clean env, but keep GITHUB_TOKEN (API rate limit in CI)
as_dev() { su - dev -w GITHUB_TOKEN -c "$1"; }

# files whose content must not change between re-runs
snapshot() {
  as_dev 'cd ~ && sha256sum .bashrc .config/tmux/tmux.conf .config/kitty/kitty.conf .gitconfig homelab/.env homelab/compose.yaml 2>/dev/null' || true
}

plan=()
for ((i = 1; i <= RUNS; i++)); do plan+=("$MODE"); done
[ "$FRESH" = 1 ] && plan+=("${MODE:+$MODE }--fresh")

total_fail=0
summary=()
first_snapshot=""
run=0
for args in "${plan[@]}"; do
  run=$((run + 1))
  echo
  echo "################################################################"
  echo "### run $run/${#plan[@]}: setup.sh $args"
  echo "################################################################"
  start=$(date +%s)
  rc=0
  as_dev "cd ~/setup && bash setup.sh $args </dev/null" || rc=$?
  secs=$(( $(date +%s) - start ))

  echo "### checks after run $run"
  cfail=0
  as_dev "bash -i ~/setup/tests/checks.sh $CHECK_FLAGS 2>/dev/null </dev/null" || cfail=$?

  snap=$(snapshot)
  idem="n/a"
  if [ -z "$first_snapshot" ]; then
    first_snapshot="$snap"
  elif [ "$snap" = "$first_snapshot" ]; then
    idem="unchanged"
  else
    idem="CHANGED"
    echo "### files changed compared to run 1:"
    diff <(echo "$first_snapshot") <(echo "$snap") || true
  fi

  status="ok"
  if [ "$rc" != 0 ] || [ "$cfail" != 0 ] || [ "$idem" = "CHANGED" ]; then
    status="FAIL"
    total_fail=$((total_fail + 1))
  fi
  summary+=("$(printf 'run %d  %-16s exit=%-3s checks_failed=%-3s files=%-9s %4ss  %s' \
    "$run" "${args:-safe}" "$rc" "$cfail" "$idem" "$secs" "$status")")
done

echo
echo "################################################################"
echo "### summary"
printf '%s\n' "${summary[@]}"
[ "$total_fail" = 0 ] && echo "### ALL RUNS PASSED" || echo "### $total_fail RUN(S) FAILED"
exit "$total_fail"
