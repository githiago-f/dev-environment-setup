#!/usr/bin/env bash
# Mirrors config/nvim from the repo to ~/.config/nvim: copies everything and removes files
# that are no longer in the repo. Removed files are moved (not deleted) to
# ~/.local/state/setup-repo/nvim-removed-<timestamp>/ so nothing is lost.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$REPO_DIR/config/nvim"
DEST="$HOME/.config/nvim"

echo "Syncing config/nvim from repo to $DEST..."
mkdir -p "$DEST"

backup=""
while IFS= read -r -d '' rel; do
  rel="${rel#./}"
  if [ ! -e "$SRC/$rel" ] && [ ! -L "$SRC/$rel" ]; then
    [ -z "$backup" ] && backup="$STATE_DIR/nvim-removed-$(date +%Y%m%d%H%M%S)"
    mkdir -p "$backup/$(dirname "$rel")"
    mv "$DEST/$rel" "$backup/$rel"
    echo "  Removed $rel (moved to $backup)"
  fi
done < <(cd "$DEST" && find . \( -type f -o -type l \) -not -path './.git/*' -print0)

# drop directories left empty by the removals
find "$DEST" -mindepth 1 -type d -empty -not -path "$DEST/.git*" -delete

cp -rf "$SRC/." "$DEST/"
echo "Done."
