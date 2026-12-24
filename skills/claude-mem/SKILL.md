---
name: claude-mem
description: Reminder to measure how much memory each service takes and write it in the project's .claude-mem file. Use after starting, creating or changing a container or service, after a deploy, after heavy work with Docker open, when changing mem_limit in a compose file, and before saying that something does or does not fit in memory.
---

# Write .claude-mem

`.claude-mem`, at the root of the project, keeps the measured memory of each service. The skill `docker-up` reads it to decide
whether Docker fits, so a service missing there is memory nobody counted.

```bash
D=~/.claude/skills/docker-up/scripts/docker-up.sh   # run it inside the project
$D measure                 # containers here, and Docker Desktop itself
$D measure user@host box   # containers of another machine, under the label "box"
```

One line per service, in MB: `<local|label> <service> mean= peak= limit= samples= date=`. New samples are added to the old ones.
A line `# services: <regex>` limits it to the project's own containers (other projects' may be running too).

## When

- New or changed service: in the same task, while it runs.
- After building, testing or deploying: measure **during** the work or right after. Only idle samples give a mean that is too low.
- `mem_limit` changed: measure again, so `limit` follows.
- Service removed: delete its line.

## Rules

- Measured numbers only. No measurement, no line; never estimate to fill it in.
- A service outside Docker is written by hand, in the same format, from what the system reports.
- The file goes to git: service names and numbers only. No passwords, addresses, user names or personal paths.
- Peak over 80 % of the limit: warn the user, the container may be killed for lack of memory.
