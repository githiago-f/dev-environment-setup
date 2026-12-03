#!/usr/bin/env bash
# Mirrors config/nvim from the repo to ~/.config/nvim: copies everything and removes files
# that are no longer in the repo. Removed files are moved (not deleted) to
# ~/.local/state/setup-repo/nvim-removed-<timestamp>/ so nothing is lost.
# Also mirrors each skill in skills/ to ~/.claude/skills/<name> the same way; skills that are
# not in the repo (local or work-only ones) are never touched.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$REPO_DIR/config/nvim"
DEST="$HOME/.config/nvim"

# mirror <src> <dest> <backup-label>: copy everything, move files no longer in <src> to a backup dir
mirror() {
  local src="$1" dest="$2" label="$3" backup="" rel
  mkdir -p "$dest"
  while IFS= read -r -d '' rel; do
    rel="${rel#./}"
    if [ ! -e "$src/$rel" ] && [ ! -L "$src/$rel" ]; then
      [ -z "$backup" ] && backup="$STATE_DIR/$label-removed-$(date +%Y%m%d%H%M%S)"
      mkdir -p "$backup/$(dirname "$rel")"
      mv "$dest/$rel" "$backup/$rel"
      echo "  Removed $rel (moved to $backup)"
    fi
  done < <(cd "$dest" && find . \( -type f -o -type l \) -not -path './.git/*' -not -path '*/__pycache__/*' -print0)

  # drop directories left empty by the removals
  find "$dest" -mindepth 1 -type d -empty -not -path "$dest/.git*" -delete
  cp -rf "$src/." "$dest/"
}

echo "Syncing config/nvim from repo to $DEST..."
mirror "$SRC" "$DEST" nvim

SKILLS_DEST="$HOME/.claude/skills"
for skill in "$REPO_DIR"/skills/*/; do
  [ -f "$skill/SKILL.md" ] || continue
  name="$(basename "$skill")"
  echo "Syncing skill $name to $SKILLS_DEST/$name..."
  mirror "${skill%/}" "$SKILLS_DEST/$name" "skill-$name"
done
echo "Done."
