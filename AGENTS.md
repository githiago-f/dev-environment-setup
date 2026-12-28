# dev-environment-setup

Personal Arch Linux bootstrapper with two profiles: `desktop` (default; workstation/WSL dev environment with kitty, Neovim, tmux, languages, Proton VPN + Pass) and `server` (headless home-lab box: Docker stack with Caddy, AdGuard Home, Proton VPN egress, plus WireGuard remote access).

## Entrypoints

- `setup.sh` — copies `my-scripts/` to `~/.local/bin`, registers PATH + opener functions in `.bashrc`, runs script suites
  - No flag: safe mode — runs only `github_setup.sh` and `sync_config.sh`
  - `--full`: runs all scripts under `scripts/`
  - `--fresh` (with `--full`): reinstall everything even if current; never deletes user data (node versions, JDKs, keys)
  - `--profile desktop|server`: remembered in `~/.local/state/setup-repo/profile`, so later runs keep it
  - `--gh-email you@example.com`: sets `git config --global user.email`; `github_setup.sh` (installs `gh` if missing, uploads the SSH key to GitHub as authentication + signing key, enables commit/tag signing) does nothing without an email
- `bash test_setup.sh` — tests block registration, opener functions, idempotency, PATH injection
- `bash tests/homelab_stack.sh` — runs the real compose stack on spare ports, configures AdGuard twice, checks DNS rewrites and the Caddy HTTPS proxy (needs docker)
- `bash test_docker.sh [--safe]` (`PROFILE=server` for the home-lab profile) — fresh archlinux container: runs `setup.sh` 3× then once with `--fresh` (`RUNS`, `FRESH`, `KEEP` env), runs `tests/checks.sh` after each run and fails if `.bashrc`/configs changed between runs

## Re-running

`setup.sh` is meant to be run again at any time; every run brings the machine up to date:
- packages: one `yay -Syu --needed` transaction (system + AUR upgrade, missing packages installed)
- nvm upgraded to its latest release, newest Node LTS installed; SDKMAN `selfupdate` + `update`
- GitHub releases re-downloaded only when the tag changed (stamps in `~/.local/state/setup-repo/`)
- Go tools `go install @latest`; ztask rebuilt when a new release exists; `claude update`
- `.bashrc` blocks (`# >>> name >>>` … `# <<< name <<<`) are rewritten in place with `upsert_block` from `scripts/lib.sh`, never duplicated; config files are written only when changed, with a timestamped `.bak`

## Scripts (run by `setup.sh --full` in this explicit order; server profile: prerequisites, requirements, releases, github_setup, tmux, sync_config, setup_homelab)

1. `install_prerequisites.sh` — zip, unzip, base-devel, git, yay (`yay-bin` from AUR)
2. `install_requirements.sh` — system upgrade + packages from `requirements.txt`
3. `install_github_releases.sh` — latest GitHub releases from `github_requirements.txt`
4. `setup_languages.sh` — Zig, SDKMAN (Java), NVM + Node LTS, Go, golangci-lint
5. `install_tools.sh` — Go tools from `go_tools.txt` (`go install`), ztask (`ztask-bin` built from its release PKGBUILD), Claude Code (native installer)
6. `github_setup.sh` — SSH key gen, GitHub auth test, Git commit signing (SSH)
7. `setup_tmux.sh` — tmux config (shared nvim/tmux navigation, session popups, resurrect/continuum cloned into `~/.config/tmux/plugins`, `bind -N` notes on every custom key), kitty `confirm_os_window_close 0`, tmux auto-start in `.bashrc`
8. `sync_config.sh` — mirrors `config/nvim/` → `~/.config/nvim/` (files not in the repo are moved to `~/.local/state/setup-repo/nvim-removed-<ts>/`) and each `skills/<name>/` → `~/.claude/skills/<name>/` the same way (`skill-<name>-removed-<ts>/`); skills that are not in the repo are left alone
9. `setup_homelab.sh` (server only) — installs `homelab/` to `~/homelab`, creates `.env` once (LAN IP, generated AdGuard password; later runs only append new settings), creates `/etc/wireguard/wg0.conf` once, starts docker + `wg-quick@wg0`, `docker compose pull && up -d` (gluetun only when `PROTON_WIREGUARD_PRIVATE_KEY` is set), then `bootstrap-adguard.sh` (AdGuard HTTP API: wizard, Quad9 DoH upstream, `*.LAB_DOMAIN` rewrite)

## Constraints

- **Arch Linux only** — uses `pacman` + `yay`. Other distros will fail on `requirements.txt`.
- Home lab: nothing is exposed to the internet except the WireGuard UDP port; services use the lab's name-constrained CA (`homelab/push-ca.sh`), names under `home.arpa`.

## Opener scripts

Any file in `my-scripts/` with `# opener: cd` within the first 3 lines gets special treatment by `setup.sh` — it becomes a bash function in `.bashrc` that `cd`s to the script's output directory. Current openers: `gc` (git clone + cd), `np` (new project scaffold), `op` (fzf project/config picker; `op --list` prints the candidates).

Other scripts: `ztask-sync` (ztask store ⇄ lab task board), `ts` (one tmux session per project/worktree, `prefix f`), `keys` (nvim + tmux cheat sheet page from the live keymaps, `<leader>?` / `prefix ?`), `pm`, `cht`, `frk`.

## Dev workflow (nvim + tmux)

- Tests: neotest, results as gutter signs (`<leader>T…`); debugging: nvim-dap + dap-ui, adapters from Mason (`<leader>D…`, F5/F10/F11)
- Multi-tasking: `Ctrl-hjkl` moves across nvim splits and tmux panes (smart-splits), `Ctrl-Alt-hjkl` resizes; overseer tasks (`<leader>o…`) with counts in the statusline; per-directory nvim sessions (`<leader>S…`) restored when tmux-resurrect restarts nvim
- New tmux keys need `bind -N "note"` and new nvim keys a `desc`, or they will not show in the `keys` page

## Key files

- `skills/` — generic Claude Code skills (`aws-sso-wsl`: AWS SSO login from WSL; `cloud-backup`: back up files to OneDrive / Google Drive / Proton Drive folders or rclone remotes, targets per machine in `~/.config/cloud-backup/targets.json`; `docker-up`: open Docker Desktop from WSL after checking memory and disk; `claude-mem`: keep each project's measured service memory in its `.claude-mem`, which `docker-up` reads). Work-specific skills never go here: this repo is public
- `requirements.txt` — packages for every profile; `requirements-desktop.txt` / `requirements-server.txt` — profile extras (one per line, `#` comments)
- `homelab/` — `compose.yaml`, `Caddyfile`, `env.example`, `bootstrap-adguard.sh`, `pin-lan-ip.sh`, `push-ca.sh`; `wg-peer [--remove] <name>` (my-scripts, also copied to `~/homelab` for labctl) manages WireGuard devices. Clients reach only the server (AllowedIPs = 10.13.13.0/24 + LAN_IP/32), so no IP forwarding/NAT is configured
- labctl ([githiago-f/labctl](https://github.com/githiago-f/labctl), `$LABCTL_SRC` default `~/projects/labctl`, cloned from `$LABCTL_REPO` when missing, copied to `~/homelab/labctl` like gopush): the lab login (bcrypt `~/homelab/admin.hash`, `labctl passwd` via `lab-passwd`/`lab-rotate`; rewriting the hash logs every session out), `/auth/check` for Caddy `forward_auth` and control-pane, and a JSON API (WireGuard, `.env` settings, ztask board) that control-pane calls on loopback with the session cookie + Origin. Its tabs are a control-pane config layer in its `panel/`. Listens on 127.0.0.1 with host networking; Caddy routes only `/login /logout /auth/check` of the admin site to it
- the admin site is also at `https://<LAB_IP>:<ADMIN_IP_PORT>` (default 8443): labctl `config.ipHost` accepts exactly that Origin for CSRF, and the session cookie there is host-only (lab names keep `Domain=<LAB_DOMAIN>`)
- ztask board: labctl `GET /api/tasks` (the dashboard's tasks tab, filters abertas / feito / store) reads `~/homelab/ztask/<store>/` (tasks/*.json + log.jsonl; `Decisão:` notes shown as decisions), checked out by `homelab/ztask-post-receive` from the bare repos `~/homelab/ztask/<store>.git` that setup creates for `ZTASK_STORES` (denyNonFastForwards + denyDeletes). Computers push with `my-scripts/ztask-sync --setup <store> user@box` (remote `lab` + post-commit hook running `ztask-sync --quiet` detached); a work computer's key is limited with `homelab/ztask-git-shell <store>` as an authorized_keys forced command
- First login: `my-scripts/lab-pair` — setup_homelab (interactive terminal, not yet paired, `LAB_PAIR!=0`) runs `--accept`: socat on TCP 8096 limited to the LAN subnet, fingerprint confirmed on the box's keyboard, state `~/.local/state/setup-repo/lab-paired`
- SSH on the server: key-only (`/etc/ssh/sshd_config.d/10-homelab.conf`) only when `~/.ssh/authorized_keys` exists, so a headless box is never locked out
- AdGuard allow-list: `ADGUARD_ALLOWED_CLIENTS` (.env) applied by bootstrap-adguard.sh (+127.0.0.1, ::1; empty = everyone; other access fields kept). labctl must pass it whenever it runs the bootstrap
- LAB_IP: `pin-lan-ip.sh` (setup, `LAB_STATIC_IP`) pins the address via NM/networkd/dhcpcd; labctl re-detects it every minute (`LAB_IP_AUTO`) and re-runs bootstrap-adguard. labctl runs as root: `writeEnv` must keep `.env` owned by the user
- gopush: compose profile `gopush`, enabled when `~/homelab/gopush/Dockerfile` exists (setup copies `$GOPUSH_SRC`, git-tracked + untracked-not-ignored files); Caddy `https://<LAB_IP>` and `push.<domain>` → 127.0.0.1:GOPUSH_PORT, no lab login (Web Push PWA; phones use the IP: no lab DNS). TLS for every lab site (admin, adguard, push, the IP) comes from the `push` CA (`lab_tls` snippet; `homelab/push-ca.sh` → `~/homelab/push-ca/`): name-constrained to home.arpa + private IPs, root key destroyed after signing the intermediate Caddy uses; root served at `http://<LAB_IP>/lab-push-ca.crt` (only that path). Caddy does not start without it, so setup and tests/homelab_stack.sh create it first. labctl re-creates caddy when LAB_IP changes
- Jellyfin (`jellyfin`, no compose profile, so labctl's Apply keeps it): `homelab/bootstrap-jellyfin.sh` (HTTP API, idempotent: users `admin`/`tv` with generated `JELLYFIN_*_PASSWORD` in `.env`, libraries filmes/series/videos/fotos of `MEDIA_DIR`, default `~/homelab/media`, mounted read-only, tuner `iptv/canais.m3u`, guide `iptv/guia.xml`, VAAPI). State in `~/homelab/jellyfin/` (owned by the user, not under root-owned `data/`). `https://media.<domain>` is a route; TVs use `http://<LAB_IP>:MEDIA_HTTP_PORT` (8097; 8096 is lab-pair's). No lab login: the apps cannot pass forward_auth
- TV channels: labctl (`iptv.go`, its `tv` tab, `/api/tv*`) owns `~/homelab/iptv/`: `canais.json` is the list, `canais.m3u` (only what plays) and `guia.xml` are made from it, then it runs `bootstrap-jellyfin.sh` so Jellyfin reads them again (the script must keep working inside labctl's Alpine image). `oficiais.m3u` (the starting list only) and `regras.json` are the user's configuration: this public repo has only the `homelab/iptv/*.example.*` models, the real ones are git-ignored here and created once in `~/homelab/iptv/` (never commit them or overwrite them in setup). `regras.json`: blocklist (meant for pirate restreams of pay TV only, the user reviews the rest in the tab: hosts, and channel-id patterns with `except` for the brands' own free services), languages to add / to offer, catalogue URLs, guide map (channel id → [epgshare01 feed, its channel id]) and `services` whose stream URL holds the guide id (Pluto TV). Page blocks go to `bloqueados.json`, never overwritten. Monitor (`monitor.go`, the tab's first box, `monitor.json`): every 6 h, when nobody watches, plays each channel with the jellyfin container's ffmpeg and wants image + sound; two failed tests in a row take it off the TVs. The tuner must keep `IgnoreDts` false (the bootstrap enforces it): with it on, ffmpeg drops the sound of most HLS channels and picks the lowest quality. Jellyfin caches the guide file: the bootstrap deletes `jellyfin/cache/xmltv/*.xml`
- tv-clean (compose service, same image as labctl, `labctl tv-clean`, `tvclean.go`): Pluto TV changes stream ids and restarts the clock at ad breaks, and Jellyfin's ffmpeg (stream copy) then outputs nothing for the whole break, so the player stops for good. labctl writes those channels in `canais.m3u` as `http://tv-clean:8097/pluto/<id>.m3u8` (`TV_CLEAN_URL`; empty = direct), `canais.json` keeps the real address. Jellyfin's network only, no published port
- `tests/homelab_stack.sh` must never run on the real box: its labctl shares the host network and would `wg syncconf` the real wg0
- control-pane ([githiago-f/control-pane](https://github.com/githiago-f/control-pane), `$CONTROL_PANE_SRC`/`$CONTROL_PANE_REPO`, compose profile `control-pane`): the admin site itself, a data-driven dashboard. Config layers `CONFIG_DIRS=/config/labctl:/config/lab:/config/local` = `~/homelab/labctl/panel` (labctl's tabs), `~/homelab/panel` (this repo's `homelab/panel/`: DNS tab, AdGuard history series, `routes.json`; overwritten by setup), `~/homelab/panel.local` (the user's, never touched). `routes.json` → `~/homelab/data/control-pane/routes/{sites,paths}.caddy` (its own root-owned data dir: with every capability dropped it cannot write files of the user's), imported by the Caddyfile, Caddy reloaded via `docker exec` (a refused reload restores the old files). labctl's `profiles()` must list it, or Apply's `--remove-orphans` deletes it. In the Caddyfile use `reverse_proxy <matcher>`, not `handle`: `handle` sorts before `private_only`'s `respond`
- `github_requirements.txt` — `owner/repo` entries for GitHub release downloads
- `go_tools.txt` — Go module paths installed with `go install <module>@latest` (lazyapi, gopls, swag, task)
- `config/nvim/` — Neovim configuration (managed separately)
