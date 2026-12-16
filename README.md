# dev-environment-setup

One script to set up an Arch Linux machine the way I work, and to keep it that way.
Run it on a new machine to install everything; run it again later to update everything.
It is safe to re-run any number of times.

Two profiles:

- **desktop** (default): a development workstation, also under WSL. Neovim with
  tests, debugging and fuzzy search, tmux with project sessions, Go / Node / Java / Zig,
  Claude Code, Proton VPN and Proton Pass.
- **server**: a headless home-lab box. DNS ad blocking, HTTPS for lab services,
  WireGuard to reach it from outside, and optional Proton VPN for outbound traffic.

[![CI](https://github.com/githiago-f/dev-environment-setup/actions/workflows/ci.yml/badge.svg)](https://github.com/githiago-f/dev-environment-setup/actions/workflows/ci.yml)

## Quick start

```sh
git clone https://github.com/githiago-f/dev-environment-setup.git ~/projects/setup
cd ~/projects/setup

./setup.sh --full --gh-email you@example.com             # desktop / WSL
./setup.sh --full --profile server --gh-email you@...     # home-lab box
```

Open a new terminal afterwards so the shell picks up the changes.

| Flag | What it does |
|---|---|
| *(none)* | Safe mode: shell scripts, GitHub SSH key + commit signing, Neovim config, Claude Code skills. Installs no packages. |
| `--full` | Everything for the profile: packages (full system upgrade), languages, tools, configs. |
| `--fresh` | With `--full`: reinstall everything even if it is current. Never deletes your data (Node versions, JDKs, keys). |
| `--profile desktop\|server` | Choose the profile. It is remembered, so later runs keep it. |
| `--gh-email <email>` | Your git email. Needed for the GitHub step; without one, no key or signing is set up. |

Requirements: Arch Linux (or WSL running Arch) and a user with `sudo`.

## What a run does

Every step updates what is already there instead of skipping it:

- **Packages**: one `yay -Syu` transaction upgrades the system and AUR packages and
  installs what is missing (`requirements*.txt`).
- **Languages** (desktop): Zig, Go, golangci-lint, SDKMAN (Java), nvm with the latest
  Node LTS.
- **Tools** (desktop): lazyapi, gopls, swag, task (`go install`), ztask, Claude Code.
- **GitHub**: creates `~/.ssh/id_ed25519`, uploads it to GitHub as an authentication
  key and a signing key with `gh`, and turns on signing for every commit and tag, so
  commits show as *Verified*.
- **tmux**, **Neovim** and **kitty** configs, the scripts in `my-scripts/`, and the Claude Code skills in `skills/` (mirrored to `~/.claude/skills`, other skills there are left alone).
- **Home lab** (server): the stack in `homelab/`, see below.

A step that fails (a download that times out, say) does not stop the others. The run
lists what failed at the end and exits with an error; run it again to retry.

## Working in it

Neovim (leader is `Space`) and tmux (prefix `Ctrl-b`) are set up as one environment.

- **Find**: `<leader>fg` live grep across the project, `<leader>ff` files, select text
  and `<leader>fg` to search for it.
- **Tests**: `<leader>Tn` runs the nearest test, `<leader>Tf` the file; pass and fail
  marks appear in the gutter.
- **Debug**: `<leader>Db` breakpoint, `F5` start, `F10` / `F11` step; works for Go,
  Python, JS/TS, Java, Zig and C.
- **Tasks**: `<leader>or` runs a build / dev-server / watch task in the background;
  the statusline shows what is running or failed.
- **Panes**: `Ctrl-h/j/k/l` moves between Neovim splits and tmux panes alike.
- **Projects**: `prefix f` opens a tmux session per project or git worktree;
  `op` does the same for the current shell.
- **Sessions**: tmux saves itself every 10 minutes and restores after a reboot; Neovim
  reopens the files you had open in each directory.

Every key is listed in a searchable page: `<leader>?` in Neovim or `prefix ?` in tmux.

Shell helpers in `my-scripts/`: `op` (open a project), `ts` (tmux session per project),
`np` (new project), `gc` (clone and cd), `pm` (run a package.json script), `keys`
(the key page), `cht` (cheat sheets), `frk` (Maven phases); home lab: `lab-rotate`
and `lab-pair` (your computers), `lab-passwd` and `wg-peer` (box).

## Home lab

`./setup.sh --full --profile server` installs the stack to `~/homelab`:

The box needs no screen: everything is done from an admin page in the browser.

| Service | What it is for |
|---|---|
| Admin page | `https://admin.lab.home.arpa`: service status, restart and logs, WireGuard devices with QR codes, settings |
| Task board | `https://admin.lab.home.arpa/tasks` (or `https://<LAB_IP>:8443/tasks` without the lab's DNS): the ztask tasks of every computer (desktop, work) as sticky notes; finished ones under "feito" |
| AdGuard Home | DNS with ad and tracker blocking (`https://adguard.lab.home.arpa`), optionally only for your computers |
| gopush | End-to-end encrypted notifications between your devices, installable on phones with push notifications (`https://<LAB_IP>`, also `https://push.lab.home.arpa`), built from `~/projects/gopush` when present |
| Caddy | The front door: HTTPS from the lab's own name-constrained certificate authority, private networks only |
| WireGuard | Reach the lab from your phone or laptop away from home |
| gluetun + Proton VPN | Optional: send chosen services' traffic out through Proton VPN |

**Without the lab's DNS** (a work computer with no admin rights, a phone): the admin page and
task board are also at `https://<LAB_IP>:8443` (`ADMIN_IP_PORT`); trust the lab CA in the
user's own certificate store (Windows: `certutil -user -addstore Root lab-push-ca.crt`, no admin
needed). The session there is a host-only cookie; AdGuard still needs the lab name.

**Access.** Only your LAN and WireGuard devices can open the pages; anything else gets
403, and nothing is exposed to the internet except the WireGuard port (which ignores
anyone without a key). One login covers the admin page and AdGuard.

**Fixed address.** Setup pins the box's current LAN address on its network interface
(`LAB_STATIC_IP=auto`, or give one; NetworkManager, systemd-networkd or dhcpcd), so it stays
the same across reboots. Also reserve it on the router so no other device gets it. As a
safety net, the admin page checks every minute and, if the address still changes, updates
`LAB_IP` and AdGuard's lab names (`LAB_IP_AUTO=off` to stop that).

**Which computers get DNS.** `ADGUARD_ALLOWED_CLIENTS` (settings page or `~/homelab/.env`):
comma-separated IPs or CIDRs without spaces, e.g. `192.168.0.0/24,10.13.13.0/24` (the whole LAN
and WireGuard) or `192.168.0.120,10.13.13.2`. AdGuard then answers only
those and the box itself; empty means everyone. Give each listed computer a DHCP reservation
on the router so its address does not change. A WSL desktop is seen as its Windows host's
address.

**gopush.** Setup builds it from `$GOPUSH_SRC` (default `~/projects/gopush`; set
`GOPUSH_REPO` to clone it there) and serves the web app and API at `https://<LAB_IP>` (no
lab DNS needed, which is what phones use) and `https://push.lab.home.arpa`, with no lab
login: its API signs every request. Data: `~/homelab/data/gopush`.

Every lab site's certificate comes from the lab CA (`homelab/push-ca.sh`, in
`~/homelab/push-ca`), not Caddy's general one: the root and the intermediate are
name-constrained to `home.arpa` names and private IP addresses, and the root key is destroyed
after signing, so trusting it on a phone can never let it vouch for another site. To install
the app on a phone:

1. Open `http://<LAB_IP>/lab-push-ca.crt` and install it as a CA certificate (Android:
   Settings > Security > Encryption & credentials > Install a certificate > CA certificate;
   iPhone: install the downloaded profile, then Settings > General > About > Certificate
   Trust Settings). Check that its SHA-256 fingerprint is the one setup printed.
2. Open `https://<LAB_IP>`, add it to the home screen, open it from there, join a topic
   with an invite link and press "Turn on notifications".

The CLI: `SSL_CERT_FILE=~/homelab/push-ca/public/root.crt gopush --server https://<LAB_IP> …`
(any copy of `root.crt`).

**Task board.** Each computer's ztask store (`~/.ztask`, a git repo) is pushed to its own
repo on the box (`~/homelab/ztask/<name>.git`, names from `ZTASK_STORES`, default
`desktop,work`); a hook checks every push out for the board, which shows open tasks as sticky
notes (with the user's decisions and the next step) and finished ones under "feito". Those
repos refuse force-pushes and deletions. On each computer, once:

    ztask-sync --setup desktop you@<LAB_IP>      # or: work

That adds the git remote `lab` and a post-commit hook, so every ztask change is pulled
(`--rebase`) and pushed in the background; `ztask-sync` syncs by hand. A work computer should
not get a full login on the box: add its key to `~/.ssh/authorized_keys` there as
`restrict,command="/home/<you>/homelab/ztask-git-shell work" ssh-ed25519 AAAA… work-laptop`,
which allows only git push/pull of `homelab/ztask/work.git`.

**ztask worker.** The `ztask-worker` container sends a gopush notification when a computer is
off and something there came due or is going stale. Each computer says it is on with
`ztask config set heartbeat <its git remote to the box>` (needs the ztask schedule timer). Setup
starts the container when `~/homelab/ztask-worker/bin/ztask` exists (a static ztask >= 1.6).
Next to it, `gopush/ztask.json` (mode 600) is the box's own device: invite it with
`gopush invite ztask`, then `gopush --keys-path <dir> join ztask --code .. --key ..`. Configure it once, in
`~/homelab`:

    z() { docker compose --profile ztask-worker run --rm ztask-worker /opt/ztask/ztask "$@"; }
    z notify add phone --type gopush --server https://<LAB_IP> --topic ztask \
      --identity-file /gopush/ztask.json --ca-file /push-ca/root.crt
    z config set timezone America/Sao_Paulo

**Media (Jellyfin).** Videos, photos and free-to-air TV at `https://media.<LAB_DOMAIN>`; TVs
and phones without the lab's DNS or CA use the Jellyfin app with `http://<LAB_IP>:8097` (plain
HTTP, LAN and WireGuard only). It has its own users: `admin`, and `tv`, which only watches; their
generated passwords are `JELLYFIN_*_PASSWORD` in `~/homelab/.env`. Files go in `filmes/`, `series/`,
`videos/` and `fotos/` of `~/homelab/media` (`MEDIA_DIR` for another disk); Jellyfin mounts them
read-only. Copy with `rsync -av --progress Fotos/ you@<LAB_IP>:homelab/media/fotos/`.

**TV channels.** The dashboard's **tv** tab (labctl) shows what is on now, each channel's schedule
and these buttons. *buscar no catálogo* reads the public [iptv-org](https://github.com/iptv-org/iptv)
catalogue: channels in Portuguese that play go straight into the list, the thousands in English and Spanish are listed by group, to add one by one. *bloquear* takes a
channel, a whole group or a domain off the TVs and out of later imports, and can be undone. *atualizar
canais* tests every channel: one that stopped gets a new address from the catalogue, or leaves the
TVs until it plays again. *atualizar programação* downloads the guide (also done every 12 h; about
half the channels have one).

Never accepted: what `~/homelab/iptv/regras.json` blocks, plain HTTP and bare IP addresses. That file
is yours: setup creates it once from the model `homelab/iptv/regras.example.json`, whose blocklist is only
an example, so list there the hosts that restream pay TV before the first import.
`~/homelab/check-iptv.sh` is a deeper test that decodes the video.

**Password.** It is never typed into the box. From your desktop, `lab-rotate homelab`
creates a 32-character password, saves it in Proton Pass ("home lab admin") and applies
it to the box over SSH, logging every session out. `lab-rotate --install-timer homelab`
rotates it weekly. Needs `pass-cli login` once on the desktop and an SSH key on the box.

After the first run:

1. First SSH login, no password needed: on the desktop run `lab-pair <user>@<box-ip>` (it
   waits); the first setup run on the box waits for it (`lab-pair --accept`, 15 min), shows
   the key's fingerprint and asks you to confirm. Once a key is authorized, SSH is key-only.
2. From the desktop: `lab-rotate <box>` to set the admin password.
3. Point your router's DNS (or each device) to the box.
4. Open `https://admin.lab.home.arpa` (trust the lab's root certificate once per device:
   `http://<LAB_IP>/lab-push-ca.crt`, name-constrained to the lab; check its fingerprint).
5. Remote access: set `WG_ENDPOINT` on the settings page, forward UDP 51820 on the
   router, then add a device on the devices page and scan its QR code.
6. Proton VPN: paste your WireGuard private key from your Proton account on the settings
   page (free plan: also `PROTON_FREE_ONLY=on`) and press Apply.

## Tests

| Command | What it checks |
|---|---|
| `bash test_setup.sh` | `.bashrc` blocks, shell helpers, idempotency, `--gh-email` |
| `bash test_docker.sh` | A fresh Arch container: setup run 3 times, then `--fresh`; every tool and config is checked after each run, and re-runs must change nothing. `--safe` for safe mode, `PROFILE=server` for the home lab |
| `bash tests/homelab_stack.sh` | The real home-lab stack in Docker: AdGuard setup, DNS answers, the allowed-clients list (unlisted clients refused), the login in front of admin and AdGuard, WireGuard devices from the page, `.env` ownership after edits, password rotation logging sessions out, Jellyfin with its users, library and channels. Not on the real box: it would replace its WireGuard devices. `GOPUSH_SRC=~/projects/gopush` adds gopush behind Caddy |

CI runs all of them, plus ShellCheck, on every push, on pull requests and weekly.

## Layout

```
setup.sh                 entry point
scripts/                 one script per step (lib.sh: shared helpers)
requirements*.txt        packages: common, desktop, server
go_tools.txt             go install list
my-scripts/              shell helpers, copied to ~/.local/bin
config/nvim/             Neovim config, mirrored to ~/.config/nvim
skills/                  generic Claude Code skills (aws-sso-wsl, cloud-backup), mirrored to ~/.claude/skills
homelab/                 compose stack, Caddyfile, env.example, AdGuard bootstrap
homelab/panel/           the dashboard's config layer for this lab (DNS tab, routes.json)
tests/                   container test, checks, home-lab stack test
AGENTS.md                notes for coding agents working on this repo
```
