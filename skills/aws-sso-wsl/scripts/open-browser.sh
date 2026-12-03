#!/usr/bin/env bash
# Opens a URL in the Windows browser from WSL. Used as $BROWSER by aws sso login.
# Order: $WIN_BROWSER_EXE, Vivaldi (per-user, then system), wslview, cmd.exe start (Windows default browser).
set -u
url="${1:?usage: open-browser.sh URL}"

candidates=()
[[ -n "${WIN_BROWSER_EXE:-}" ]] && candidates+=("$WIN_BROWSER_EXE")
for d in /mnt/c/Users/*/AppData/Local/Vivaldi/Application/vivaldi.exe \
         "/mnt/c/Program Files/Vivaldi/Application/vivaldi.exe"; do
  [[ -x "$d" ]] && candidates+=("$d")
done

for exe in "${candidates[@]}"; do
  if [[ -x "$exe" ]]; then
    # detach so the CLI does not wait for the browser process
    nohup "$exe" "$url" >/dev/null 2>&1 &
    exit 0
  fi
done

if command -v wslview >/dev/null 2>&1; then
  wslview "$url" && exit 0
fi

if command -v cmd.exe >/dev/null 2>&1; then
  # the empty "" is the window title; ^& keeps query strings intact
  cmd.exe /c start "" "${url//&/^&}" >/dev/null 2>&1 && exit 0
fi

echo "open-browser: no Windows browser found; open this URL manually: $url" >&2
exit 1
