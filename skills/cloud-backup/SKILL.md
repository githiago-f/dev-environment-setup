---
name: cloud-backup
description: Back up data files (reports, ndjson/csv exports, backups before a data fix) to the user's cloud drives — OneDrive, Google Drive, Proton Drive or any rclone remote — configured per machine. Use whenever a result or a backup must outlive /tmp, when the user asks to save/back up/push files to OneDrive, Google Drive or Proton Drive, or before cleaning up data that still needs a copy.
---

# Cloud backup (OneDrive / Google Drive / Proton Drive / rclone)

Each machine lists its backup targets in `~/.config/cloud-backup/targets.json` (outside any repo, so
every development environment keeps its own). The script copies, verifies checksums and writes a
manifest; it never deletes or overwrites anything already in the drive.

## Commands

```bash
B="python3 -I ~/.claude/skills/cloud-backup/scripts/backup.py"
$B list                                   # targets on this machine and whether they are reachable
$B init                                   # writes an example config (only if none exists) and shows its path
$B push <file|dir>... --topic <slug> [--target <name>] [--project <name>] [--sensitive]
$B ls [--target <name>] [<subpath>]       # what is already backed up
```

`push` lands at `<target base>/<project>/<yyyy-mm-dd>-<topic>/`, plus `manifest.json` (files, sizes,
sha256, host, source paths). `--project` defaults to the git repo name of the current directory.

## Config

```json
{
  "default": "work-onedrive",
  "targets": {
    "work-onedrive": { "kind": "folder", "path": "/mnt/c/Users/<user>/OneDrive - <Company>/work-backups", "classification": "company" },
    "gdrive":        { "kind": "folder", "path": "/mnt/g/My Drive/backups", "classification": "personal" },
    "proton":        { "kind": "rclone", "remote": "proton:backups", "classification": "personal" }
  }
}
```

- `kind: folder`: a folder synced by the drive's desktop app (Windows apps reached from WSL under
  `/mnt/c/...` or `/mnt/<letter>`, or a Linux sync client). The app uploads it.
- `kind: rclone`: an rclone remote (`onedrive`, `drive`, `protondrive` backends); good for Linux/homelab
  machines with no desktop app. The user sets the remote up with `rclone config`; Claude never
  handles drive passwords or tokens and never reads rclone's config file.
- `classification`: `company` or `personal`.

## Rules

- **Production or company data (`--sensitive`) only goes to a `company` target.** The script refuses
  otherwise. Mark as sensitive anything with customer ids, UCs, sale ids, amounts or DB/S3 exports.
- Only back up when the data needs to outlive the task; temporary data stays in `/tmp` and is
  cleaned up when the task ends. Never write backups inside `~/projects`.
- After a push, give the user the destination path and the file count/size from the output.
- No targets configured, or the chosen one unreachable → run `list`, tell the user what is missing
  (path not mounted, rclone not installed, remote not configured) and ask; do not pick another
  target silently.
- Installing rclone or a drive client on a machine goes through the user's setup repo
  (`dev-environment-setup`: `requirements.txt` + `skills/`) and needs their permission.
