#!/usr/bin/env bash
# AWS SSO login from WSL, opening the Windows browser. Never prints credentials.
# usage: sso-login.sh [PROFILE] [--device-code]
#   PROFILE defaults to $AWS_PROFILE, else the only SSO profile in ~/.aws/config.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

profile="" device=0
for a in "$@"; do
  case "$a" in
    --device-code) device=1 ;;
    -*) echo "unknown option $a" >&2; exit 2 ;;
    *) profile="$a" ;;
  esac
done

sso_profiles() {
  local p
  for p in $(aws configure list-profiles 2>/dev/null); do
    if aws configure get sso_session --profile "$p" >/dev/null 2>&1 || aws configure get sso_start_url --profile "$p" >/dev/null 2>&1; then
      echo "$p"
    fi
  done
}

if [[ -z "$profile" ]]; then
  profile="${AWS_PROFILE:-}"
fi
if [[ -z "$profile" ]]; then
  mapfile -t found < <(sso_profiles)
  if [[ ${#found[@]} -eq 1 ]]; then
    profile="${found[0]}"
  else
    echo "Choose a profile. SSO profiles in ~/.aws/config:" >&2
    printf '  %s\n' "${found[@]:-(none)}" >&2
    exit 2
  fi
fi

# Already logged in? Nothing to do.
if aws sts get-caller-identity --profile "$profile" >/dev/null 2>&1; then
  echo "already logged in: profile $profile"
  aws sts get-caller-identity --profile "$profile" --query Arn --output text
  exit 0
fi

export BROWSER="$here/open-browser.sh"
args=(sso login --profile "$profile")
[[ $device -eq 1 ]] && args+=(--use-device-code)

echo "opening the browser for profile $profile; approve the request there..." >&2
# The CLI waits for the approval (Authorization Code flow uses a 127.0.0.1 callback,
# which WSL2 forwards from Windows). If it hangs, rerun with --device-code.
aws "${args[@]}"

aws sts get-caller-identity --profile "$profile" --query Arn --output text
echo "ok: use --profile $profile (or export AWS_PROFILE=$profile)"
