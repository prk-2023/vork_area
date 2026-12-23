# OpenCode Rust Sandbox

A hardened, rootless Podman sandbox for running [OpenCode](https://opencode.ai) against a Rust repository, with [RTK](https://github.com/rtk-ai/rtk) (Rust Token Killer) preinstalled to compress command output before it reaches the agent.

## Contents

| File | Purpose |
| --- | --- |
| `ContainerfileRust` | Builds the sandbox image: Debian testing-slim + Rust toolchain mounts + Bun + OpenCode 2.6.1 + RTK 1.4.0 (OSS edition) |
| `run-agent-rust-web.sh` | Builds the image if needed and runs OpenCode in a locked-down rootless Podman container |
| `Opencode-rust-web-launch.sh` | Convenience wrapper that starts `opencode serve` on port 4096 |
| `rtk-opencode.ts` | Pinned RTK OpenCode plugin (v1.4.0), bind-mounted into the container |

## How the scripts fit together

```text
Opencode-rust-web-launch.sh
        │  sets OPENCODE_VERSION / OPENCODE_PASSWORD, calls the runner with
        │  `opencode serve --hostname 0.0.0.0 --port 4096`
        ▼
~/bin/run-agent-rust-web.sh <repo> [command...]
        │  1. builds the image if missing (or REBUILD=1) from ContainerfileRust
        │  2. starts a rootless Podman container with the repo at /work,
        │     the agent-home / agent-target volumes, and rtk-opencode.ts
        ▼
ContainerfileRust ──builds──▶ localhost/opencode-sandbox:<OPENCODE_VERSION>
                                ├── /usr/local/bin/opencode          (OpenCode 2.6.1)
                                ├── /usr/local/bin/rtk               (RTK 1.4.0 OSS)
                                └── /usr/local/share/rtk-opencode.ts
                                             │ runner bind-mounts
                                             ▼
                    /home/agent/.config/opencode/plugins/rtk.ts
                                             │ loaded by OpenCode at startup
                                             ▼
  OpenCode bash tool ──▶ rtk hook opencode "git log" ──▶ "rtk git log"
                                                                  │
                                                                  ▼
                                              filtered output + stats in
                                              ~/.local/share/rtk/history.db
```

- **`ContainerfileRust`** defines the image. It installs Bun, OpenCode, and RTK (binary + plugin source), sets `HOME` / `XDG_*` to `/home/agent`, and disables RTK telemetry. It does not install Rust; the host toolchain is mounted read-only at runtime.
- **`rtk-opencode.ts`** is the pinned upstream OpenCode plugin. It is the file OpenCode actually loads, because the runner bind-mounts it read-only over the plugin path. It is a thin shim: all rewrite logic lives in the `rtk` binary (`rtk hook opencode`).
- **`run-agent-rust-web.sh`** is the entry point. It validates the host setup, builds the image if needed, and `exec`s `podman run` with the hardened flags, mounts, and forwarded API-key env vars.
- **`Opencode-rust-web-launch.sh`** is a small wrapper for the common web-server case. It calls `~/bin/run-agent-rust-web.sh` and passes `opencode serve --hostname 0.0.0.0 --port 4096`.

> **`~/bin` note:** the runner computes `HERE` from the directory of the script that was invoked (`BASH_SOURCE[0]`), not from symlink targets. If `~/bin/run-agent-rust-web.sh` is a symlink to `/work/ai-agents/run-agent-rust-web.sh`, then `HERE` is `~/bin`, so `~/bin/ContainerfileRust` and `~/bin/rtk-opencode.ts` must exist alongside it (or invoke `/work/ai-agents/run-agent-rust-web.sh` directly). A missing `rtk-opencode.ts` can make Podman create a directory at the bind-mount source, which prevents the plugin from loading.

## Prerequisites

On the host:

- Rootless Podman (the runner refuses to run as root).
- A Rust toolchain installed under `$HOME/.rustup/toolchains/$RUST_TOOLCHAIN` (default `stable-x86_64-unknown-linux-gnu`). The toolchain is mounted read-only; it is not installed in the image.
- `curl`, `tar`, and network access for the initial image build.
- A standalone clone of the repository you want the agent to work on. Git worktrees are rejected by the runner.
- Optional: `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `OPENROUTER_API_KEY`, `OPENCODE_PASSWORD` exported in the environment.

## Quick start

```bash
cd /work/ai-agents
./run-agent-rust-web.sh /path/to/your-repo
```

The first run builds `localhost/opencode-sandbox:<OPENCODE_VERSION>` (default `2.6.1`) if it does not exist. Force a rebuild after changing the Containerfile or pinned versions:

```bash
REBUILD=1 ./run-agent-rust-web.sh /path/to/your-repo
```

Run a one-off command instead of the interactive TUI:

```bash
./run-agent-rust-web.sh /path/to/your-repo opencode --version
./run-agent-rust-web.sh /path/to/your-repo rtk --version
```

Serve the web UI (bound to `127.0.0.1` only):

```bash
PORT=4096 ./run-agent-rust-web.sh /path/to/your-repo \
  opencode serve --hostname 0.0.0.0 --port 4096
```

`Opencode-rust-web-launch.sh` wraps the same `serve` invocation with `OPENCODE_PASSWORD=123456789`; change or avoid that hardcoded password for anything beyond a local throwaway test. The `serve` command also triggers port forwarding automatically even without `PORT` set.

## Container layout

| Host | Container | Mode |
| --- | --- | --- |
| `/path/to/your-repo` | `/work` | read-write (working directory) |
| `$HOME/.rustup` | `/rustup` | read-only |
| `$HOME/.cargo/registry` | `/cargo/registry` | overlay |
| `$HOME/.cargo/git` | `/cargo/git` | overlay |
| named volume `agent-target` | `/target` | read-write |
| named volume `agent-home` | `/home/agent` | read-write |
| `./rtk-opencode.ts` | `/home/agent/.config/opencode/plugins/rtk.ts` | read-only single file |

The container runs with `--read-only`, `--cap-drop=all`, `--security-opt no-new-privileges`, `--security-opt label=disable`, `--userns=keep-id`, a tmpfs for `/tmp` and `/cargo`, and limits of 8 GB RAM / 4 CPUs / 512 PIDs. All agent state (OpenCode config, RTK config and SQLite stats, shell history, etc.) lives in the `agent-home` volume.

## What RTK is

[RTK — Rust Token Killer](https://github.com/rtk-ai/rtk) is a single-binary Rust CLI proxy that filters and compresses command output before it reaches an LLM agent's context. Instead of the agent reading raw `git log`, `ls -l`, or `cargo test` output, it runs `rtk <command>`: RTK executes the real tool, applies a per-command filter (noise removal, grouping, truncation, deduplication), prints the compact result, and records the estimated savings in a local SQLite database (`~/.local/share/rtk/history.db`).

In this sandbox OpenCode does not have to be told to call `rtk`. The plugin intercepts Bash/shell tool calls before execution and asks `rtk hook opencode` whether the command has a rewrite. Supported commands are rewritten in place:

| Agent asks to run | Actually executed | What the agent sees |
| --- | --- | --- |
| `git log` | `rtk git log` | one-line commit(s) with the body truncated/omitted |
| `ls -l /work` | `rtk ls -l /work` | compact listing (mode, size, name) instead of owner/date columns |
| `git status` | `rtk git status` | compact status summary |
| `cargo test` | `rtk cargo test` | failures only plus a summary |

Commands with no RTK filter, and commands the plugin cannot safely rewrite, pass through unchanged. If the plugin or binary is missing or fails, OpenCode runs the original command.

**Interpreting savings:** `rtk gain` estimates tokens as `bytes / 4` and counts only the command output RTK filtered — not the whole prompt/context or the total API bill. Percentages are useful for comparing commands; absolute token counts are approximate.

## RTK integration

RTK is installed from the upstream **rtk-ai/rtk** release, **OSS edition** (`rtk-oss-x86_64-unknown-linux-musl.tar.gz`, Apache-2.0 only, no pipeline engine or proxy), pinned and checksum-verified:

- Version: `1.4.0`
- Binary: `/usr/local/bin/rtk` (already on the container `PATH`)
- Plugin source: `https://github.com/rtk-ai/rtk/blob/v1.4.0/hooks/opencode/rtk.ts`
- Telemetry: disabled via `RTK_TELEMETRY_DISABLED=1`
- Configuration: `~/.config/rtk/config.toml` (inside `agent-home`)
- Savings report: `rtk gain`

The OpenCode plugin is a thin shim that calls `rtk hook opencode`; it rewrites supported Bash tool commands (e.g. `git status` → `rtk git status`) so OpenCode reads the compressed output. Any plugin failure passes the original command through unchanged.

Escape hatches:

```bash
RTK_DISABLED=1 git status        # bypass one command
RTK_DISABLED=1 opencode          # disable rewriting for the whole session
```

Permanent per-command exclusions go in `~/.config/rtk/config.toml`:

```toml
[hooks]
exclude_commands = ["git rebase", "curl"]
```

### Why the plugin is both baked and bind-mounted

The image bakes the plugin into `/home/agent/.config/opencode/plugins/rtk.ts`, **and** `run-agent-rust-web.sh` bind-mounts `./rtk-opencode.ts` over that same path read-only. This makes RTK work in both volume scenarios described below.

## Verifying RTK is being used

Run these checks **inside the sandbox container**. When `opencode serve` is running in the foreground, open a second host terminal and enter the running container:

```bash
CID=$(podman ps -q --filter ancestor=localhost/opencode-sandbox:2.6.1 | head -1)
podman exec -it "$CID" bash
```

Or run one-off commands through the runner — `agent-home` persists, so RTK stats survive between containers:

```bash
./run-agent-rust-web.sh /path/to/repo rtk gain --history
```

### 1. Preflight checks

```bash
rtk --version                              # rtk 1.4.0
rtk hook opencode --help                   # exit 0 — the plugin disables itself if this fails
rtk hook opencode "git status"             # {"command":"rtk git status"}
rtk rewrite "git status"                   # rtk git status
ls -ld ~/.config/opencode/plugins/rtk.ts   # regular file, not a directory
mount | grep rtk.ts                        # ro bind mount from ./rtk-opencode.ts
```

Also watch the terminal where `opencode serve` runs. If the plugin cannot use RTK it logs one of these to stderr at startup:

```text
[rtk] rtk binary not found (checked PATH, RTK_BIN and the standard install directories) — plugin disabled
[rtk] /usr/local/bin/rtk has no `rtk hook opencode` subcommand — plugin disabled
```

No `[rtk]` warning plus the preflight checks above means the plugin loaded.

### 2. Check the OpenCode server process

```bash
pgrep -af 'opencode serve'
pid=$(pgrep -f 'opencode serve' | head -1)
tr '\0' '\n' < /proc/$pid/environ | grep -E '^(PATH|HOME|XDG_|RTK_)'
```

Expected:

```text
HOME=/home/agent
XDG_CONFIG_HOME=/home/agent/.config
XDG_DATA_HOME=/home/agent/.local/share
PATH=/rustup/toolchains/stable-x86_64-unknown-linux-gnu/bin:/usr/local/bin:/usr/bin:/bin
RTK_TELEMETRY_DISABLED=1
```

- `PATH` must contain `/usr/local/bin` so the plugin resolves `rtk`.
- `RTK_DISABLED` must be absent or not `1` — otherwise rewriting is off for the whole server session.
- `HOME` and `XDG_*` must point at `/home/agent`, where the plugin and RTK stats live.

### 3. Functional test through OpenCode

1. Take a baseline inside the container (optionally reset first for a clean count):

   ```bash
   rtk gain --reset --yes        # optional: clear existing stats
   rtk gain --format json
   ```

2. In the OpenCode web UI (`http://127.0.0.1:4096`), start a session in the mounted repo and ask the agent to run a supported command, for example `git status`, `ls -l /work`, or `git log`.

3. Check the tool call displayed in the session. When you asked for `git log`, it should show **`rtk git log`**, not `git log`.

4. Check that the invocation was recorded:

   ```bash
   rtk gain --history
   ```

#### Example: `ls -l /work`

- OpenCode tool call shows `rtk ls -l /work`.
- Output is compact (`755 af-xdp/`, `644 AI-Model.md 30.4K`, …) instead of raw `ls -l` columns.
- Running `/bin/ls -l /work` with the absolute binary path bypasses the rewrite and returns the full raw listing — useful as an A/B comparison.
- `rtk gain --history` records:

  ```text
  1.  rtk ls -l /work       1    147   65.9%
  12-23 02:56 ■ rtk ls -l /work    -66% (147)
  ```

#### Example: `git log` in a git repository

In `/work/pci/project1` (a git repo), `git log` becomes `rtk git log` and the agent sees:

```text
26345cf Implement the PCIe observability agent (12 days ago) <daybreak>
  Hybrid Rust + Aya eBPF agent scaffolded from aya-template:
  * pci_discovery - dynamic discovery in /sys/bus/pci/devices, BDF parsing
  and glob filtering, PCI class names
  [+20 lines omitted]
```

Raw `/usr/bin/git log` still shows the full commit hash, author, date, and body. `rtk gain --history` records:

```text
1.  rtk git log            1    314   82.4%
12-23 02:58 ▲ rtk git log    -82% (314)
```

`git status` in `/work` (not a git repository) is still rewritten to `rtk git status` and tracked, but reports 0 saved because the command failed.

### 4. Inspect the savings with `rtk gain`

```bash
rtk gain                    # summary + per-command table + recent commands
rtk gain --history          # include the recent command log
rtk gain --format json      # machine-readable summary for scripts
rtk gain --graph            # ASCII graph, last 30 days
rtk gain --reset --yes      # clear stats before a clean test
```

A full `rtk gain --history` looks like:

```text
RTK Token Savings (Global Scope)
════════════════════════════════════════════════════════════

Total commands:    3
Input tokens:      604
Output tokens:     143
Tokens saved:      461 (76.3%)
...

By Command
  #  Command                   Count  Saved  Total%    Time  Impact
  1.  rtk git log                  1    314   82.4%     1ms  ██████████
  2.  rtk ls -l /work              1    147   65.9%    17ms  █████░░░░░
  3.  rtk git status               1      0    0.0%     2ms  ░░░░░░░░░░

Recent Commands
  12-23 02:58 ▲ rtk git log               -82% (314)
  12-23 02:56 ■ rtk ls -l /work           -66% (147)
  12-23 02:55 • rtk git status            -0% (0)
```

What proves what:

- A `rtk ...` entry in `rtk gain --history` proves the `rtk` binary ran and tracking works.
- Seeing `rtk git log` in the OpenCode tool call when you asked for plain `git log` proves the **plugin rewrite** happened (the agent could otherwise have called `rtk` itself).
- No `[rtk]` warnings on server startup plus a passing preflight proves the plugin loaded successfully.

**Interpreting the numbers:** `rtk gain` estimates tokens as `bytes / 4` and counts only the command output RTK filtered. `rtk git log` saving 82.4% means 82.4% of that command's output tokens, not 82.4% of your total context or API bill.

### 5. Negative test

- **Single command:** ask the agent to run `RTK_DISABLED=1 git log`. The plugin passes the string through; the rewrite engine sees the prefix and leaves the command unchanged, so no `rtk` invocation is recorded.
- **Whole server session:** the runner forwards only selected environment variables, so set `RTK_DISABLED` inside the container command:

  ```bash
  ./run-agent-rust-web.sh /path/to/repo \
    env RTK_DISABLED=1 opencode serve --hostname 0.0.0.0 --port 4096
  ```

  Ask the agent to run `git log`; `rtk gain --history` should show no new entry. Restart without `env RTK_DISABLED=1`, repeat, and the entry should reappear.

### 6. Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `~/.config/opencode/plugins/rtk.ts` is a directory or missing | Host `rtk-opencode.ts` was missing when Podman created the bind mount, or the runner is an old copy. Copy `rtk-opencode.ts` next to the script in `~/bin`, update the runner, or run the script from `/work/ai-agents`. For an existing volume, `install -D -m 0644 /usr/local/share/rtk-opencode.ts ~/.config/opencode/plugins/rtk.ts` inside the container and restart. |
| `rtk: command not found` | Image was not rebuilt after adding RTK; run with `REBUILD=1`. |
| `[rtk]` warning in the server terminal | Plugin disabled itself: check `rtk` is on `PATH` and `rtk hook opencode --help` exits 0. |
| Commands still run raw | Restart `opencode serve` (plugins load at startup), confirm the tool is `bash`/`shell`, and verify `rtk hook opencode "git status"` returns `{"command":"rtk git status"}`. |
| `rtk gain` shows no commands | Either the plugin did not rewrite, or `RTK_DISABLED=1` is set in the server environment. |

## Fresh system (no `agent-home` volume yet)

On a machine that has never run the sandbox, the `agent-home` and `agent-target` volumes do not exist. Podman creates them on first `podman run`. When a named volume is newly created and empty, Podman copies the image's contents of that directory into the volume.

What happens:

1. `REBUILD=1 ./run-agent-rust-web.sh /path/to/repo` builds the image, including `/usr/local/bin/rtk` and `/home/agent/.config/opencode/plugins/rtk.ts`.
2. On first run, Podman creates `agent-home` and populates it from the image's `/home/agent` (including the baked RTK plugin and the OpenCode swarm install).
3. The runner's read-only bind mount of `./rtk-opencode.ts` overlays the same plugin path, so OpenCode loads the host-pinned plugin file either way.
4. `agent-target` is created empty for Cargo build artifacts.

Nothing extra is required — the first `./run-agent-rust-web.sh` run is all you need.

Verify after startup:

```bash
rtk --version                                  # rtk 1.4.0
rtk gain                                       # savings dashboard
rtk hook opencode --help                       # exit 0 (plugin probe)
rtk rewrite "git status"                       # prints: rtk git status
ls -l ~/.config/opencode/plugins/rtk.ts
```

See [Verifying RTK is being used](#verifying-rtk-is-being-used) for the full preflight, process-env, functional, and negative tests.

If you want to simulate a fresh system later, stop the container and remove the volumes (this deletes all persisted agent state):

```bash
podman volume rm agent-home agent-target
```

## Existing system (already has `agent-home` volume)

If `agent-home` already exists from an earlier run, Podman does **not** copy new files from a rebuilt image into it. Anything added to `/home/agent` in the image after the volume was first populated will be missing from the volume.

For RTK this is handled automatically:

- The runner bind-mounts `./rtk-opencode.ts` to `/home/agent/.config/opencode/plugins/rtk.ts` read-only, so the plugin is present regardless of what is or is not inside the existing volume.
- The `rtk` binary lives in `/usr/local/bin`, outside the volume, so it comes from the rebuilt image.
- RTK's runtime files are created on demand under `/home/agent` (`~/.config/rtk`, `~/.local/share/rtk`) and persist in the existing volume.

Steps:

```bash
# 1. Rebuild the image so the new /usr/local/bin/rtk is present
REBUILD=1 ./run-agent-rust-web.sh /path/to/repo

# 2. Inside the container, verify
rtk --version
ls -l ~/.config/opencode/plugins/rtk.ts
```

No volume deletion or manual copy is needed. If you have a custom setup that invokes the image without `run-agent-rust-web.sh` (and therefore without the bind mount), install the plugin into the existing volume once instead:

```bash
install -D -m 0644 /usr/local/share/rtk-opencode.ts \
  ~/.config/opencode/plugins/rtk.ts
```

(That file exists in the image from the RTK build step.)

## Updating RTK

The runner bind mount means the host file `rtk-opencode.ts` is what OpenCode actually loads; the copy baked into the image is the fallback for direct `podman run` use. When bumping versions, update all of:

1. `RTK_VERSION`, `RTK_SHA256`, and `RTK_PLUGIN_SHA256` defaults in `ContainerfileRust`.
2. `rtk-opencode.ts` in this directory — fetch the matching `hooks/opencode/rtk.ts` from the same release tag and verify its SHA-256.
3. Rebuild with `REBUILD=1`.

The checksum for the release asset can be confirmed against the release's `checksums.txt` or the GitHub API asset digest.

## Architecture note

The pinned RTK asset is `x86_64` (`rtk-oss-x86_64-unknown-linux-musl.tar.gz`). On arm64 hosts, switch the asset name and `RTK_SHA256` in `ContainerfileRust` to `rtk-oss-aarch64-unknown-linux-musl.tar.gz` and its checksum.
