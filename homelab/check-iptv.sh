#!/usr/bin/env bash
# Which channels of a list really play? Decodes 2 seconds of each one's video with the ffmpeg of
# the Jellyfin image (isolated container, nothing installed) and refuses entries that are not HTTPS.
# The dashboard's tv tab does a lighter check (and repairs the list); this one decodes the video.
#   check-iptv.sh [list.m3u]      (default: iptv/canais.m3u, else iptv/oficiais.m3u, next to this script)
set -euo pipefail

dir="$(dirname "$0")/iptv"
list="$dir/canais.m3u"
[ -f "$list" ] || list="$dir/oficiais.m3u"
LIST="$(realpath "${1:-$list}")"
IMAGE="${JELLYFIN_IMAGE:-jellyfin/jellyfin:12}"

# shellcheck disable=SC2016  # expanded inside the container
docker run --rm -i --user 1000:1000 --read-only --tmpfs /tmp --cap-drop ALL \
  --security-opt no-new-privileges:true -v "$LIST":/list.m3u:ro --entrypoint bash "$IMAGE" -c '
  probe() { # name url
    if [[ "$2" != https://* ]]; then echo "FAIL  $1 (not HTTPS)"; return; fi
    if err=$(timeout 45 /usr/lib/jellyfin-ffmpeg/ffmpeg -nostdin -v error -i "$2" -map 0:v:0 -t 2 -f null - 2>&1); then
      echo "ok    $1"
    else
      echo "FAIL  $1: $(tail -n 1 <<<"$err" | cut -c1-120)"
    fi
  }
  while IFS= read -r line; do
    case "$line" in
      "#EXTINF"*) name="${line##*,}" ;;
      "#"*|"") ;;
      *) while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n || true; done
         probe "$name" "$line" & ;;
    esac
  done < /list.m3u
  wait' | sort | { out=$(cat); echo "$out"; ! grep -q "^FAIL" <<<"$out"; }
