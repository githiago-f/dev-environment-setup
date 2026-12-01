#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

echo "=== Configuring tmux ==="
TMUX_DIR="$HOME/.config/tmux"
TMUX_CONF="$TMUX_DIR/tmux.conf"
mkdir -p "$TMUX_DIR"

# rewritten only when it differs; the previous version is kept as tmux.conf.bak.<timestamp>
write_if_changed "$TMUX_CONF" << 'TMUX_EOF'
# Base settings
set -g default-terminal "tmux-256color"
set -ga terminal-overrides ",*256col*:Tc"
set -g update-environment "DISPLAY WAYLAND_DISPLAY SSH_AUTH_SOCK KITTY_PID KITTY_WINDOW_ID"
set -g allow-passthrough on
set -g visual-activity off
set -g mouse on
set -g history-limit 50000
set -g escape-time 10
set -g base-index 1
setw -g pane-base-index 1

# Splitting panes
bind | split-window -h
bind - split-window -v

# Reload config
bind r source-file ~/.config/tmux/tmux.conf \; display "Reloaded!"

# Vi-style copy mode
setw -g mode-keys vi
bind-key -T copy-mode-vi v send-keys -X begin-selection
bind-key -T copy-mode-vi y send-keys -X copy-selection
bind-key -T copy-mode-vi r send-keys -X rectangle-toggle

# Status bar
set -g status-interval 5
set -g status-style bg=colour235,fg=white
set -g status-left '#[fg=white,bg=colour235] #S '
set -g status-right '#[fg=brightgrey,bg=colour235] %Y-%m-%d %H:%M '
TMUX_EOF

echo
echo "=== Configuring kitty ==="
KITTY_CONF="$HOME/.config/kitty/kitty.conf"
mkdir -p "$(dirname "$KITTY_CONF")"

if grep -qF "confirm_os_window_close" "$KITTY_CONF" 2>/dev/null; then
  echo "Kitty confirm_os_window_close already set in $KITTY_CONF"
else
  printf '\nconfirm_os_window_close 0\n' >> "$KITTY_CONF"
  echo "Added confirm_os_window_close 0 to $KITTY_CONF"
fi

echo
echo "=== Registering tmux auto-start in bashrc ==="
RC_FILE="$HOME/.bashrc"

TMUX_BLOCK=$(cat << 'BLOCK_EOF'
if command -v tmux >/dev/null 2>&1 && [ -z "$TMUX" ]; then
    tmux attach-session -t main || tmux new-session -s main
fi
BLOCK_EOF
)

if ! grep -qxF "# >>> tmux >>>" "$RC_FILE" 2>/dev/null && grep -qF "tmux attach-session -t main" "$RC_FILE" 2>/dev/null; then
  echo "Note: existing tmux block found without markers. Adding the managed block;"
  echo "      remove the old one by hand."
fi
upsert_block "tmux" "$TMUX_BLOCK" "$RC_FILE"

echo
echo "=== Tmux setup complete ==="
