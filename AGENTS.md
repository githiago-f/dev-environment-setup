# dev-environment-setup

Personal Arch Linux dev environment bootstrapper. Installs tools via pacman/yay and GitHub releases, configures SSH/Git signing, tmux, kitty, Neovim, and custom shell scripts.

## Entrypoints

- `setup.sh` — copies `my-scripts/` to `~/.local/bin`, registers PATH + opener functions in `.bashrc`, runs script suites
  - No flag: safe mode — runs only `github_setup.sh` and `sync_config.sh`
  - `--full`: runs all scripts under `scripts/`
  - `--fresh` (with `--full`): reinstall everything even if current; never deletes user data (node versions, JDKs, keys)
- `bash test_setup.sh` — tests block registration, opener functions, idempotency, PATH injection
- `bash test_docker.sh [--safe]` — fresh archlinux container: runs `setup.sh` 3× then once with `--fresh` (`RUNS`, `FRESH`, `KEEP` env), runs `tests/checks.sh` after each run and fails if `.bashrc`/configs changed between runs

## Re-running

`setup.sh` is meant to be run again at any time; every run brings the machine up to date:
- packages: one `yay -Syu --needed` transaction (system + AUR upgrade, missing packages installed)
- nvm upgraded to its latest release, newest Node LTS installed; SDKMAN `selfupdate` + `update`
- GitHub releases re-downloaded only when the tag changed (stamps in `~/.local/state/setup-repo/`)
- Go tools `go install @latest`; ztask rebuilt when a new release exists; `claude update`
- `.bashrc` blocks (`# >>> name >>>` … `# <<< name <<<`) are rewritten in place with `upsert_block` from `scripts/lib.sh`, never duplicated; config files are written only when changed, with a timestamped `.bak`

## Scripts (run by `setup.sh --full` in this explicit order)

1. `install_prerequisites.sh` — zip, unzip, base-devel, git, yay (`yay-bin` from AUR)
2. `install_requirements.sh` — system upgrade + packages from `requirements.txt`
3. `install_github_releases.sh` — latest GitHub releases from `github_requirements.txt`
4. `setup_languages.sh` — Zig, SDKMAN (Java), NVM + Node LTS, Go, golangci-lint
5. `install_tools.sh` — Go tools from `go_tools.txt` (`go install`), ztask (`ztask-bin` built from its release PKGBUILD), Claude Code (native installer)
6. `github_setup.sh` — SSH key gen, GitHub auth test, Git commit signing (SSH)
7. `setup_tmux.sh` — tmux config (shared nvim/tmux navigation, session popups, resurrect/continuum cloned into `~/.config/tmux/plugins`, `bind -N` notes on every custom key), kitty `confirm_os_window_close 0`, tmux auto-start in `.bashrc`
8. `sync_config.sh` — mirrors `config/nvim/` → `~/.config/nvim/` (files not in the repo are moved to `~/.local/state/setup-repo/nvim-removed-<ts>/`)

## Constraints

- **Arch Linux only** — uses `pacman` + `yay`. Other distros will fail on `requirements.txt`.

## Opener scripts

Any file in `my-scripts/` with `# opener: cd` within the first 3 lines gets special treatment by `setup.sh` — it becomes a bash function in `.bashrc` that `cd`s to the script's output directory. Current openers: `gc` (git clone + cd), `np` (new project scaffold), `op` (fzf project/config picker; `op --list` prints the candidates).

Other scripts: `ts` (one tmux session per project/worktree, `prefix f`), `keys` (nvim + tmux cheat sheet page from the live keymaps, `<leader>?` / `prefix ?`), `pm`, `cht`, `frk`.

## Dev workflow (nvim + tmux)

- Tests: neotest, results as gutter signs (`<leader>T…`); debugging: nvim-dap + dap-ui, adapters from Mason (`<leader>D…`, F5/F10/F11)
- Multi-tasking: `Ctrl-hjkl` moves across nvim splits and tmux panes (smart-splits), `Ctrl-Alt-hjkl` resizes; overseer tasks (`<leader>o…`) with counts in the statusline; per-directory nvim sessions (`<leader>S…`) restored when tmux-resurrect restarts nvim
- New tmux keys need `bind -N "note"` and new nvim keys a `desc`, or they will not show in the `keys` page

## Key files

- `requirements.txt` — AUR/official packages (one per line, `#` comments)
- `github_requirements.txt` — `owner/repo` entries for GitHub release downloads
- `go_tools.txt` — Go module paths installed with `go install <module>@latest` (lazyapi, gopls, swag, task)
- `config/nvim/` — Neovim configuration (managed separately)
