---
name: docker-up
description: Open Docker Desktop on Windows from WSL, checking first that memory and disk have room for it and the project's services. Use when `docker` does not answer and the task needs it (building images, deploying, running containers), or when the user asks to start Docker ("liga o docker", "sobe o docker", "abre o Docker Desktop").
---

# Start Docker Desktop from WSL

```bash
D=~/.claude/skills/docker-up/scripts/docker-up.sh   # run it inside the project
$D up        # check, then open; only says so when it is already running
$D check     # check only
```

1. `up` adds what the local services usually take (`.claude-mem` at the project root: each one's limit, or its peak when it has
   none), plus 2 GB spare for the user, and compares it with the memory free **on Windows**. It also wants 10 GB free on C:.
   A project with no measurement counts as 4 GB.
2. **Does not fit:** do not open it. Tell the user how much is missing and let them decide. Never close their programs, and never
   lower `SPARE_MB`, `UNKNOWN_MB` or `DISK_MIN_MB` on your own.
3. **Could not measure:** same as not fitting.
4. Opening Docker also brings back the containers that restart by themselves. Do not start or stop others without being asked.
5. When the work is done, update the means with the services in use: `$D measure` (skill `claude-mem`).
6. Tell the user Docker was left open. Close it only if they ask.
