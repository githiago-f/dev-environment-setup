#!/usr/bin/env bash
# Configures Jellyfin through its HTTP API; safe to run again (adds only what is missing):
#   - first run: finishes the setup wizard (Brazilian Portuguese) with the "admin" user
#   - the "tv" user: watches everything, administers and deletes nothing
#   - libraries for filmes/ series/ videos/ fotos/ of MEDIA_DIR (mounted read-only)
#   - iptv/canais.m3u as a live TV tuner and iptv/guia.xml as its guide, both read again on
#     every run (labctl, which makes them, runs this after a change); your own tuners are left alone
#   - video conversion on the GPU (VAAPI) when the container has one
#   - every run: a scan of the libraries, for new files
# Missing passwords are generated and written to ~/homelab/.env.
# env: JELLYFIN_URL (default http://127.0.0.1:$JELLYFIN_PORT), HOMELAB_DIR (this script's folder)
set -euo pipefail

HOMELAB_DIR="${HOMELAB_DIR:-$(cd "$(dirname "$0")" && pwd)}"
ENV_FILE="$HOMELAB_DIR/.env"
env_get() { sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1; }
port=$(env_get JELLYFIN_PORT)
URL="${JELLYFIN_URL:-http://127.0.0.1:${port:-8092}}"
AUTH='MediaBrowser Client="homelab-setup", Device="homelab", DeviceId="homelab-setup", Version="1"'

# api METHOD PATH [JSON]: secrets go through files/stdin, never the command line (ps shows it)
api() {
  local body=()
  [ $# -lt 3 ] || body=(-H "Content-Type: application/json" --data-binary @-)
  curl -fsS -X "$1" "$URL$2" "${body[@]}" -H @<(printf 'Authorization: %s\n' "$AUTH") <<<"${3:-}"
}

password() { # password KEY: from .env, generated there when empty
  local value
  value=$(env_get "$1")
  if [ -z "$value" ]; then
    value=$(od -An -N9 -tx1 /dev/urandom | tr -d ' \n')
    # written in place (labctl runs this too, where sed is BusyBox's: no --follow-symlinks). A
    # password that is not in .env must never reach Jellyfin: nobody would know it
    local lines
    lines=$(sed "s|^$1=.*|$1=$value|" "$ENV_FILE") || return 1
    grep -q "^$1=" "$ENV_FILE" || lines+=$'\n'"$1=$value"
    printf '%s\n' "$lines" > "$ENV_FILE" || return 1
    [ "$(env_get "$1")" = "$value" ] || return 1
  fi
  printf '%s' "$value"
}

echo "  waiting for Jellyfin at $URL..."
info=""
for _ in $(seq 1 90); do
  info=$(curl -fs "$URL/System/Info/Public" 2>/dev/null) && jq -e 'has("StartupWizardCompleted")' <<<"$info" >/dev/null 2>&1 && break
  info=""
  sleep 2
done
[ -n "$info" ] || { echo "  Jellyfin not reachable at $URL" >&2; exit 1; }

# labctl runs this script by itself after it downloads the guide: one at a time
exec 9< "$HOMELAB_DIR"
flock 9
info=$(curl -fs "$URL/System/Info/Public")   # the other one may have finished the wizard

admin_pw=$(password JELLYFIN_ADMIN_PASSWORD) || { echo "  cannot write the password to $ENV_FILE" >&2; exit 1; }
tv_pw=$(password JELLYFIN_TV_PASSWORD) || { echo "  cannot write the password to $ENV_FILE" >&2; exit 1; }

if [ "$(jq .StartupWizardCompleted <<<"$info")" = false ]; then
  echo "  first run: finishing the setup wizard"
  api POST /Startup/Configuration '{"ServerName":"lab","UICulture":"pt-BR","MetadataCountryCode":"BR","PreferredMetadataLanguage":"pt"}'
  api GET /Startup/User >/dev/null   # creates the first user
  api POST /Startup/User "$(P="$admin_pw" jq -n '{Name: "admin", Password: env.P}')"
  api POST /Startup/RemoteAccess '{"EnableRemoteAccess":true}'   # Caddy decides who gets in
  api POST /Startup/Complete
fi

token=$(api POST /Users/AuthenticateByName "$(P="$admin_pw" jq -n '{Username: "admin", Pw: env.P}')" 2>/dev/null | jq -r '.AccessToken // empty') || true
if [ -z "$token" ]; then
  echo "  cannot sign in as admin: its password was changed in Jellyfin? Put it in JELLYFIN_ADMIN_PASSWORD ($ENV_FILE)" >&2
  exit 1
fi
AUTH="$AUTH, Token=\"$token\""
trap 'api POST /Sessions/Logout >/dev/null 2>&1 || true' EXIT

if jq -e 'any(.[]; .Name == "tv")' <<<"$(api GET /Users)" >/dev/null; then
  echo "  user tv already there"
else
  api POST /Users/New "$(P="$tv_pw" jq -n '{Name: "tv", Password: env.P}')" >/dev/null
  echo "  user tv added"
fi

libraries=$(api GET /Library/VirtualFolders)
while IFS='|' read -r name type dir; do
  if jq -e --arg p "/media/$dir" 'any(.[]; .Locations | index($p))' <<<"$libraries" >/dev/null; then
    echo "  library $name already there"
    continue
  fi
  api POST "/Library/VirtualFolders?name=$(jq -rn --arg n "$name" '$n | @uri')&collectionType=$type&refreshLibrary=true" \
    "$(jq -n --arg p "/media/$dir" '{LibraryOptions: {PathInfos: [{Path: $p}], EnablePhotos: true,
      EnableRealtimeMonitor: true, PreferredMetadataLanguage: "pt", MetadataCountryCode: "BR"}}')"
  echo "  library $name added ($dir/)"
done <<'LIBS'
Filmes|movies|filmes
Séries|tvshows|series
Vídeos|homevideos|videos
Fotos|homevideos|fotos
LIBS

livetv=$(api GET /System/Configuration/livetv)
changed=""
for id in $(jq -r '.TunerHosts[] | select(.Url == "/iptv/oficiais.m3u") | .Id' <<<"$livetv"); do
  api DELETE "/LiveTv/TunerHosts?id=$id"   # the fixed list of the first version
done
tuner=$(jq -c 'first(.TunerHosts[] | select(.Url == "/iptv/canais.m3u")) // empty' <<<"$livetv")
if [ -n "$tuner" ]; then
  echo "  TV channels already there"
  if [ "$(jq .IgnoreDts <<<"$tuner")" = true ]; then
    api POST /LiveTv/TunerHosts "$(jq '.IgnoreDts = false' <<<"$tuner")" >/dev/null
    echo "  TV channels: sound fixed (IgnoreDts off)"
    changed=1
  fi
else
  # hardware flag as Jellyfin's own form sends it; no limit of simultaneous streams. IgnoreDts
  # (on in that form) makes ffmpeg lose the sound of most HLS channels: image only
  api POST /LiveTv/TunerHosts '{"Type":"m3u","Url":"/iptv/canais.m3u","FriendlyName":"Canais abertos oficiais",
    "TunerCount":0,"AllowHWTranscoding":true,"AllowStreamSharing":true,"IgnoreDts":false}' >/dev/null
  echo "  TV channels added"
  changed=1
fi
# labctl downloads the guide a little after its first start, then runs this script again
if [ -s "$HOMELAB_DIR/iptv/guia.xml" ] && ! jq -e 'any(.ListingProviders[]; .Path == "/iptv/guia.xml")' <<<"$livetv" >/dev/null; then
  api POST "/LiveTv/ListingProviders?validateListings=false&validateLogin=false" \
    '{"Type":"xmltv","Path":"/iptv/guia.xml","EnableAllTuners":true}' >/dev/null
  echo "  TV guide added"
  changed=1
fi
# Jellyfin keeps its own copy of a guide for hours, even of a local file
rm -f "$HOMELAB_DIR"/jellyfin/cache/xmltv/*.xml
if [ -z "$changed" ]; then   # adding either one reads both; otherwise read them again now
  task=$(api GET /ScheduledTasks | jq -r '.[] | select(.Key == "RefreshGuide") | .Id')
  [ -z "$task" ] || api POST "/ScheduledTasks/Running/$task"
fi

if [ "$(env_get MEDIA_GPU)" = /dev/dri ]; then
  encoding=$(api GET /System/Configuration/encoding)
  if [ "$(jq -r .HardwareAccelerationType <<<"$encoding")" = none ]; then
    api POST /System/Configuration/encoding "$(jq '.HardwareAccelerationType = "vaapi"
      | .VaapiDevice = "/dev/dri/renderD128" | .EnableHardwareEncoding = true
      | .HardwareDecodingCodecs = ["h264", "hevc", "mpeg2video", "vc1", "vp9"]' <<<"$encoding")"
    echo "  video conversion on the GPU (VAAPI)"
  fi
fi

# real client addresses (Caddy comes in through docker's bridge), for its log and lockouts
network=$(api GET /System/Configuration/network)
if [ "$(jq -c .KnownProxies <<<"$network")" = "[]" ]; then
  api POST /System/Configuration/network "$(jq '.KnownProxies = ["172.16.0.0/12"] | .EnableUPnP = false' <<<"$network")"
fi
# files that came while Jellyfin slept (labctl's SLEEP): it does not look for them when it wakes
api POST /Library/Refresh
echo "  users: admin, tv (passwords: JELLYFIN_*_PASSWORD in $ENV_FILE)"
