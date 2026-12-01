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

# Reload config
bind -N "Reload tmux config" r source-file ~/.config/tmux/tmux.conf \; display "Reloaded!"

# Vi-style copy mode
setw -g mode-keys vi
bind-key -T copy-mode-vi v send-keys -X begin-selection
bind-key -T copy-mode-vi y send-keys -X copy-selection
bind-key -T copy-mode-vi r send-keys -X rectangle-toggle

# Move between nvim splits and tmux panes with the same keys (nvim side: smart-splits.nvim,
# which sets @pane-is-vim). Ctrl-hjkl move, Ctrl-Alt-hjkl resize. prefix + Ctrl-l clears.
bind-key -n -N "Move left (nvim split or tmux pane)" C-h if -F "#{@pane-is-vim}" 'send-keys C-h' 'select-pane -L'
bind-key -n -N "Move down (nvim split or tmux pane)" C-j if -F "#{@pane-is-vim}" 'send-keys C-j' 'select-pane -D'
bind-key -n -N "Move up (nvim split or tmux pane)" C-k if -F "#{@pane-is-vim}" 'send-keys C-k' 'select-pane -U'
bind-key -n -N "Move right (nvim split or tmux pane)" C-l if -F "#{@pane-is-vim}" 'send-keys C-l' 'select-pane -R'
bind-key -n -N "Resize left (nvim split or tmux pane)" C-M-h if -F "#{@pane-is-vim}" 'send-keys C-M-h' 'resize-pane -L 3'
bind-key -n -N "Resize down (nvim split or tmux pane)" C-M-j if -F "#{@pane-is-vim}" 'send-keys C-M-j' 'resize-pane -D 3'
bind-key -n -N "Resize up (nvim split or tmux pane)" C-M-k if -F "#{@pane-is-vim}" 'send-keys C-M-k' 'resize-pane -U 3'
bind-key -n -N "Resize right (nvim split or tmux pane)" C-M-l if -F "#{@pane-is-vim}" 'send-keys C-M-l' 'resize-pane -R 3'
bind-key -T copy-mode-vi C-h select-pane -L
bind-key -T copy-mode-vi C-j select-pane -D
bind-key -T copy-mode-vi C-k select-pane -U
bind-key -T copy-mode-vi C-l select-pane -R
bind -N "Clear the screen (Ctrl-l moves panes)" C-l send-keys C-l

# Sessions: one per project / worktree (ts script)
bind -N "Sessions: pick / open project or worktree (ts)" f display-popup -E -w 80% -h 75% -d "#{pane_current_path}" "ts"
bind -N "Sessions: back to previous session" L switch-client -l
bind -N "Keybindings cheat sheet (nvim + tmux) in the browser" ? run-shell -b "keys >/dev/null 2>&1"
bind -N "lazygit in a popup" g display-popup -E -w 90% -h 90% -d "#{pane_current_path}" "lazygit"
bind -N "Scratch shell in a popup" T display-popup -E -w 80% -h 75% -d "#{pane_current_path}"
# new windows / splits open in the current directory
bind -N "New window (current directory)" c new-window -c "#{pane_current_path}"
bind -N "Split left/right (current directory)" | split-window -h -c "#{pane_current_path}"
bind -N "Split top/bottom (current directory)" - split-window -v -c "#{pane_current_path}"

# Status bar
set -g status-interval 5
set -g status-style bg=colour235,fg=white
set -g status-left-length 40
set -g status-left '#[fg=white,bg=colour235] #S '
set -g status-right '#[fg=brightgrey,bg=colour235] #{?#{>:#{server_sessions},1},#{server_sessions} sessions · ,}%Y-%m-%d %H:%M '

# Save / restore sessions across reboots: resurrect (prefix Ctrl-s save, prefix Ctrl-r
# restore) + continuum (auto-save every 10 min, auto-restore when tmux starts).
# nvim is restarted plainly and reopens its own per-directory session (plugins/sessions.lua).
set -g @resurrect-dir '~/.local/state/tmux/resurrect'
set -g @resurrect-processes 'nvim lazygit btop yazi'
set -g @resurrect-capture-pane-contents 'on'
set -g @continuum-restore 'on'
set -g @continuum-save-interval '10'
run-shell '~/.config/tmux/plugins/tmux-resurrect/resurrect.tmux'
run-shell '~/.config/tmux/plugins/tmux-continuum/continuum.tmux'
TMUX_EOF

echo
echo "=== tmux plugins ==="
# plain git checkouts (no TPM): cloned once, fast-forwarded on every run
sync_plugin() {
  local repo="$1" dir="$TMUX_DIR/plugins/${1##*/}"
  if [ -d "$dir/.git" ] && ! is_fresh; then
    git -C "$dir" pull --ff-only --quiet && echo "  ${repo##*/} up to date"
  else
    rm -rf "$dir"
    git clone --depth 1 --quiet "https://github.com/$repo" "$dir" && echo "  ${repo##*/} installed"
  fi
}
plugins_failed=0
for repo in tmux-plugins/tmux-resurrect tmux-plugins/tmux-continuum; do
  retry 3 sync_plugin "$repo" || plugins_failed=1
done

if ! is_server; then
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
fi  # desktop only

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
if [ "$plugins_failed" = 1 ]; then
  warn "some tmux plugins could not be installed — re-run setup.sh"
  exit 1
fi
echo "=== Tmux setup complete ==="
