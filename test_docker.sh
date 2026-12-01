#!/usr/bin/env bash
# End-to-end re-apply test in a fresh archlinux container (tests/in_container.sh):
# runs setup.sh RUNS times, then once with --fresh, checking after every run that
# everything is installed and that re-running left .bashrc and configs unchanged.
#
#   bash test_docker.sh               # full mode, 3 runs + 1 --fresh run (slow)
#   bash test_docker.sh --safe        # safe mode only (fast)
#   RUNS=2 FRESH=0 bash test_docker.sh
#   PROFILE=server bash test_docker.sh   # headless home-lab profile
#   KEEP=1 bash test_docker.sh        # keep the container for inspection
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
MODE="--full"
[ "${1:-}" = "--safe" ] && MODE=""

if ! docker info >/dev/null 2>&1; then
  echo "docker is not available (on WSL, enable Docker Desktop's WSL integration for this distro)"
  exit 1
fi

args=(--name "setup-test-$$" -v "$REPO_DIR":/repo:ro
      -e MODE="$MODE" -e RUNS="${RUNS:-3}" -e FRESH="${FRESH:-1}" -e PROFILE="${PROFILE:-desktop}" -e GITHUB_TOKEN)
[ -z "${KEEP:-}" ] && args+=(--rm)

docker run "${args[@]}" archlinux:latest bash /repo/tests/in_container.sh
