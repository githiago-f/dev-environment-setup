#!/bin/bash
# docker-up.sh check                    free Windows memory and disk against what Docker usually takes (.claude-mem)
# docker-up.sh up                       check and, when it fits, open Docker Desktop and wait for it
# docker-up.sh measure [host [label]]   measure the containers here (or over ssh) and update the means in .claude-mem
#
# .claude-mem is looked for at the root of the git project of the current folder.
set -euo pipefail
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
mem=${CLAUDE_MEM_FILE:-$root/.claude-mem}
ps=/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe
spare=${SPARE_MB:-2048}        # what stays free for the user
unknown=${UNKNOWN_MB:-4096}    # assumed when the project has no measurement yet
disk_min=${DISK_MIN_MB:-10240} # image builds need room
version() { timeout 8 docker info --format '{{.ServerVersion}}' 2>/dev/null; }

check() {
  local free need=0 disk
  free=$(cd /mnt/c && timeout 25 "$ps" -NoProfile -Command '[int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1024)' | tr -dc 0-9)
  disk=$(df -Pm /mnt/c | awk 'NR==2 {print $4}')
  # A service counts by its limit when it has one (a build can reach it), else by its peak.
  [ ! -f "$mem" ] || need=$(awk '$1=="local" {split("",v); for(i=3;i<=NF;i++){split($i,k,"="); v[k[1]]=k[2]} s+=(v["limit"]>0 ? v["limit"] : v["peak"])} END {printf "%d", s+0.5}' "$mem")
  [ "$need" -gt 0 ] || { need=$unknown; echo "no local measurement in $mem: assuming ${need} MB"; }
  [ -n "$free" ] && [ -n "$disk" ] || { echo "could not measure (memory='$free' disk='$disk'): not opening Docker blind" >&2; return 2; }
  echo "Windows: ${free} MB free · Docker expected: ${need} MB · spare: ${spare} MB · C: ${disk} MB free"
  [ "$free" -ge $((need + spare)) ] || { echo "NOT ENOUGH MEMORY: $((need + spare - free)) MB short"; return 1; }
  [ "$disk" -ge "$disk_min" ] || { echo "NOT ENOUGH DISK: less than ${disk_min} MB on C:"; return 1; }
  echo "fits"
}

start() {
  local v
  if v=$(version) && [ -n "$v" ]; then echo "Docker $v is already running"; return; fi
  check
  (cd /mnt/c && "$ps" -NoProfile -Command "Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe'")
  for _ in $(seq 1 45); do v=$(version) && [ -n "$v" ] && { echo "Docker $v is up"; docker ps --format '{{.Names}} {{.Status}}'; return; }; sleep 2; done
  echo "Docker did not answer in 90 s" >&2; return 1
}

measure() {
  local host=${1:-} where=${2:-remote} data filter tmp
  local cmd='for i in 1 2 3 4 5; do docker stats --no-stream --format "{{.Name}} {{.MemUsage}}"; done; docker ps -q | xargs -r docker inspect -f "limit {{.Name}} {{.HostConfig.Memory}}"'
  [ -f "$mem" ] || printf '%s\n' '# Memory of the services, in MB (skills docker-up and claude-mem). limit=0: no limit set.' > "$mem"
  filter=$(sed -n 's/^# services: *//p' "$mem" | head -1)
  if [ -z "$host" ]; then where=local; data=$(bash -c "$cmd"); else data=$(ssh -o BatchMode=yes "$host" "$cmd"); fi
  data=$(echo "$data" | sed 's/^limit \//limit /' | awk -v f="${filter:-.}" '($1 == "limit" ? $2 : $1) ~ f')
  echo "$data" | grep -qv '^limit ' || { echo "no matching container is running" >&2; return 1; }
  if [ "$where" = local ] && [ -x "$ps" ]; then
    data+=$'\n'"docker-desktop $(cd /mnt/c && "$ps" -NoProfile -Command '[int]((Get-Process | ? {$_.ProcessName -match "docker"} | measure WorkingSet64 -Sum).Sum/1MB)' | tr -dc 0-9)MiB / 0MiB"
  fi
  tmp=$(mktemp)
  echo "$data" | awk -v where="$where" -v today="$(date +%F)" '
    function mb(s,  n) { n = s + 0; return s ~ /GiB/ ? n * 1024 : s ~ /KiB/ ? n / 1024 : n }
    function put(s, m, p, n) { printf "%s %s mean=%.1f peak=%.1f limit=%d samples=%d date=%s\n", where, s, m, p, lim[s], n, today }
    NR == FNR && $1 == "limit" { lim[$2] = $3 / 1048576; next }
    NR == FNR { if ($2 != "") { u = mb($2); sum[$1] += u; cnt[$1]++; if (u > top[$1]) top[$1] = u } next }
    $1 == where && ($2 in cnt) {
      split("", v); for (i = 3; i <= NF; i++) { split($i, k, "="); v[k[1]] = k[2] }
      s = $2; n = v["samples"] + cnt[s]; put(s, (v["mean"] * v["samples"] + sum[s]) / n, v["peak"] > top[s] ? v["peak"] : top[s], n); done[s] = 1; next }
    { print }
    END { for (s in cnt) if (!(s in done)) put(s, sum[s] / cnt[s], top[s], cnt[s]) }' - "$mem" > "$tmp"
  cat "$tmp" > "$mem"; rm -f "$tmp"
  grep "^$where " "$mem"
}

case ${1:-} in check) check ;; up) start ;; measure) measure "${2:-}" "${3:-}" ;; *) sed -n '2,6p' "$0"; exit 2 ;; esac
