# Low-Memory Global JVM Configuration

`configure-low-memory-jvm.sh` installs a **global** (non-project-local) ultra-low-memory
JVM configuration for an 8 GB RAM Linux dev machine running Java, Scala, sbt, ZIO,
Metals, Neovim, jdtls, and Bloop — with Brave usually open. It manages one config +
one sourced loader + two profiles under `~/.config/jvm-memory/`, plus one marker-guarded
block in `~/.bashrc`. It is idempotent: re-running it is a no-op.

## Install

```sh
./configure-low-memory-jvm.sh              # install (requires java on PATH), profile = low
./configure-low-memory-jvm.sh --profile normal
./configure-low-memory-jvm.sh --dry-run
./configure-low-memory-jvm.sh --verify
./configure-low-memory-jvm.sh --diagnose
./configure-low-memory-jvm.sh --uninstall
./configure-low-memory-jvm.sh --help
```

Managed files (whole files regenerated):

| File | Purpose |
|------|---------|
| `~/.config/jvm-memory/config` | active profile selection |
| `~/.config/jvm-memory/low-memory-jvm.sh` | sourced by `~/.bashrc` |
| `~/.config/jvm-memory/profiles/low` | low memory budget |
| `~/.config/jvm-memory/profiles/normal` | normal memory budget |

- `~/.bashrc` gets one `source` line inside `# >>> low-memory-jvm >>>` markers.
- Any existing file that is **not** marked is preserved and reported — the script
  never overwrites it.
- Timestamped `.bak.<ts>` backups are created only when a file actually changes.
- The old v0 layout (`jvm-memory.sh` + `low-memory-jvm-config` markers) is migrated
  automatically on install.
- Exit codes: `0` ok, `1` error/conflict, `2` usage, `3` verification problems.

Restart your shell (or `source ~/.config/jvm-memory/low-memory-jvm.sh`) after installing.

## Memory budget

### `--profile low` (default)

| Component | -Xms | -Xmx | -Xss | -XX:MaxMetaspaceSize |
|-----------|------|------|------|-----------------------|
| sbt (`SBT_OPTS`) | 128m | **768m** | 512k | 192m |
| Metals (`JAVA_OPTS`) | 128m | **512m** | 512k | 192m |
| jdtls (`JDTLS_JVM_ARGS`) | 96m | **384m** | 512k | 128m |
| Bloop (`BLOOP_JAVA_OPTS`) | – | **768m** | launcher default | launcher default |
| ZIO dev (project-owned) | 64m | **384m** | 512k | – |

Fallbacks if a `StackOverflowError` appears: sbt `-Xmx1g` / Metals `-Xmx768m` /
jdtls `-Xmx512m`, and raise `-Xss` to `1m` (or use `--profile normal`).

### `--profile normal`

| Component | -Xmx | -Xss | -XX:MaxMetaspaceSize |
|-----------|------|------|-----------------------|
| sbt | 1g | 512k | 256m |
| Metals | 768m | 512k | 256m |
| jdtls | 512m | 512k | 192m |
| Bloop | 1g | launcher default | launcher default |
| ZIO dev | 512m | 512k | – |

### Universal default ceiling

`JDK_JAVA_OPTIONS` gets only `-XX:MaxRAM=4g -XX:MaxRAMPercentage=25` → the *default*
max heap drops from 2G to ~1G. There is **no global `-Xmx`**; an explicit `-Xmx`
on any command line always wins. This bounds everything not listed below without
capping apps you want to give more memory to.

## Configuration mechanisms

| Component | JVM? | Configuration mechanism | Global? | Target |
|-----------|------|-------------------------|---------|--------|
| Any JVM default | yes | `JDK_JAVA_OPTIONS` (prepended by every JDK launcher; explicit `-Xmx` overrides) | yes | ~1G default heap cap, no forced `-Xmx` |
| sbt | yes | `SBT_OPTS` (user-level global; beats `JAVA_OPTS` and the sdkman runner default `-mem 1024m`) | yes | 768m (low) / 1g (normal) |
| Metals | yes | `JAVA_OPTS` (expanded by the coursier launcher; nvim-metals also reads it) | yes | 512m (low) / 768m (normal) |
| Metals-spawned Bloop | yes | Metals `bloopJvmProperties` (default `["-Xmx1G"]`) | per-project | 768m (low) / 1g (normal) |
| Bloop (`bloop start`) | yes | `BLOOP_JAVA_OPTS` (launcher keeps `-Xss4m` + `-XX:+UseZGC`) | yes | 768m (low) / 1g (normal) |
| jdtls | yes | `JDTLS_JVM_ARGS` honored by nixvim-style launchers only; raw launcher reads no env — wire `-vmargs` into nvim-jdtls `cmd` or vscode `java.jdt.ls.vmargs` | launcher-bound | 384m (low) / 512m (normal) |
| ZIO applications | yes | project-owned: `build.sbt` `javaOptions` / launcher `-Xmx` / `scala-cli --java-opt -Xmx384m` | no (documented) | 384m (low) / 512m (normal) |
| scala-cli | yes | ignores heap flags in `JAVA_OPTS`/`JDK_JAVA_OPTIONS` with a warning (VirtusLab/scala-cli#2841) | no | use `--java-opt` |
| Coursier (`cs`) | no (native ELF) | — | — | `cs` itself is unaffected; JVMs it launches inherit the cap |
| Scala (REPL/compiler) | yes | inherits `JDK_JAVA_OPTIONS` | yes | ~1G default cap |
| Neovim / Brave | no | — | — | outside the JVM budget |

### Why these choices

- **No global `-Xmx`.** A global `-Xmx` would cap apps you *want* to give more memory
  to; the `MaxRAM`/`MaxRAMPercentage` cap bounds only the default. `--verify` fails if
  `JDK_JAVA_OPTIONS` ever contains `-Xmx`.
- **Per-tool flags, not one global size.** sbt (768m) gets the headroom because it is
  the interactive driver; Metals stays at 512m; jdtls at 384m; ZIO dev apps are
  project-owned so they never tax a shared global budget.
- **`-Xss512k` is aggressive.** Test it in a real compile; on `StackOverflowError`
  raise to `1m` (Metals often wants it) or switch to `--profile normal`.
- **Heap vs RSS.** `-Xmx` is the heap *maximum*, not RSS. RSS = heap + metaspace +
  thread stacks + code cache + direct buffers + native + GC structures. With Brave
  open, the whole JVM toolchain aims to stay near ~1.5–2G of RSS.
- **`JAVA_OPTS` is now set** (Metals server): scala-cli warns and ignores heap flags
  in it, but scala-cli is not installed here and Metals needs the server pinned.
- **G1 kept** (Java 26 default), **Bloop keeps ZGC** (uncommits unused heap) — the
  right fit for a low-RAM box.

## Metals and jdtls wiring

- **Metals**: `JAVA_OPTS` is picked up by the coursier launcher (see
  `coursier bootstrap ... --java-opt`); nvim-metals additionally honors
  `settings.serverProperties = { "-Xmx512m", "-Xss512k" }`. The heap you set in
  `JAVA_OPTS` also caps the Bloop instance Metals spawns for your project only if
  you set Metals `bloopJvmProperties = ["-Xmx768m"]`.
- **jdtls**: nothing global applies it. For nvim-jdtls pass a `cmd` with `-vmargs`,
  e.g. `-Xms96m -Xmx384m -Xss512k -XX:MaxMetaspaceSize=128m` (nixvim exposes the
  same as `JDTLS_JVM_ARGS`); vscode uses `java.jdt.ls.vmargs`.
- **ZIO dev**: add to `build.sbt`:

  ```scala
  Compile / run / javaOptions ++= Seq("-Xms64m", "-Xmx384m", "-Xss512k")
  ```

## Verification

`--verify` (exit `3` on problems): sources the loader, checks the files and the
`.bashrc` block, reports effective env values, checks each `-Xmx` against the active
profile target, fails on any global `-Xmx`, checks the runtime default max heap via
`java -XshowSettings:vm`, lists running JVMs via `jps -lv`, and actually launches
sbt (timeout `LMJ_VERIFY_TIMEOUT`, default 90s) to confirm the launcher JVM carries
the `SBT_OPTS` heap. Metals/jdtls need an active LSP process for live checks.

## Diagnosis

`--diagnose` (read-only): `/proc/meminfo` totals/available, top-RSS processes,
`jps -lv`, per-JVM `jcmd <pid> VM.flags` (MaxHeapSize / InitialHeapSize /
ThreadStackSize / MaxMetaspaceSize), total JVM RSS, workload identification
(nvim/metals/jdtls/sbt/bloop/brave/chrome), and a heap-vs-RSS reminder.

## Uninstall

`--uninstall` removes the `~/.bashrc` source block and the managed files (backing
each up). A pre-existing, unmarked file is left untouched.

## Notes / caveats

- `~/.bashrc` is only sourced by **interactive** bash shells. Non-interactive shells
  that need these settings should source the managed file via `BASH_ENV`.
- Arch-focused (pairs with this repo's `setup.sh`/`scripts/` layout) but the script
  is portable to any Linux with `java` on PATH. `/etc/sbt/sbtopts` is detected and
  reported, never modified (no sudo used).
- The config is safe to re-run; conflicts with existing config files are detected and
  reported, never silently overwritten.