# Sandboxed AI agent (opencode) with rootless
PodmanAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA

A repeatable way to run a console AI agent (opencode) against a Git repo on a
Linux dev machine, while reusing the host's Rust toolchains (`~/.rustup`) and
cached crates (`~/.cargo`) without exposing credentials or letting the agent
write into your host caches.

Tested design target: **Fedora 43 host, Debian 12 (bookworm) container, x86_64**.
Works on other distros with small changes (see [Other hosts](#other-hosts-and-work-machines)).

---

## 1. Why this design

| Option | Isolation | Friction | Verdict |
|---|---|---|---|
| **VM** (libvirt, Lima, Multipass) | Strongest (own kernel) | Heavier, slower file sharing | Use for untrusted or unattended work |
| **Rootless Podman** | Good (user namespace, dropped caps, seccomp); shares host kernel | Light, scriptable | **Default choice (this repo)** |
| Jail (bubblewrap/firejail/Landlock) | Good for filesystem limits | Fiddly, less repeatable | Fine for quick wrapping |
| Dedicated Unix user | Protects your home and creds; no limits or sandboxing | Easiest | OK for trusted repos and supervised sessions |
| Rootful Docker/Podman | Weak (daemon is effectively root) | Easy | **Do not use for this** |

### What we are defending against

1. **Prompt injection leading to exfiltration.** No secrets inside the sandbox:
   no `~/.ssh`, no cloud credentials, no `~/.cargo/credentials.toml`.
2. **Code execution via Rust builds.** `build.rs` and proc macros run arbitrary
   code, so anything the agent writes or pulls runs inside the sandbox only.
3. **Host-side execution via the repo.** `.git/hooks/*` and `.git/config` written
   by the agent execute later on your host when you run git there.
4. **Cache poisoning.** A writable shared `~/.cargo/registry` would let the
   agent alter extracted crate sources that your host builds later.

---

## 2. Design summary

- **Rootless only.** Never `sudo podman`, never a rootful socket.
- **Agent baked into the image**, pinned to a version, installed as root into
  `/usr/local/bin` (read-only at runtime). Nothing is installed at container start.
- **`~/.rustup` mounted read-only.** Official toolchains run on Debian (glibc baseline is old).
- **`~/.cargo` is NOT mounted wholesale.** Only `registry` and `git` are mounted,
  with Podman's `:O` overlay: the agent gets a writable view, writes are discarded
  on exit, the host cache stays clean. `~/.cargo/bin` and credentials stay out.
- **`target/` lives in a named volume** (`agent-target`): no `.cargo-lock` conflicts
  with host builds, no container-built artifacts in your host tree, no mixing of
  Debian-linked and Fedora-linked build outputs.
- **The repo is a separate standalone `git clone`**, not a worktree (a worktree's
  `.git` points to host paths that don't exist in the container, and would require
  exposing your main repo's `.git`).
- **Hardening:** all capabilities dropped, `no-new-privileges`, read-only root
  filesystem, PID/memory/CPU limits, no host SSH agent, no container sockets.
- **Portable:** everything derives from `$HOME` and `id -u`; no hardcoded user paths.

---

## 3. Requirements

- Podman (rootless), with subuid/subgid ranges for your user
- x86_64 host (the toolchain architecture must match the image)
- Rust installed via **rustup** on the host (`~/.rustup`). Fedora's `dnf` Rust has
  no `~/.rustup`; use rustup, or install Rust inside the image instead
- Network access during image build to `opencode.ai`, `registry.npmjs.org`, and the
  Debian mirrors (the v2 installer fetches version metadata from opencode.ai and a
  platform package from npm)

Verify rootless setup:

```bash
podman info --format '{{.Host.Security.Rootless}}'   # expect: true
grep "^$USER:" /etc/subuid /etc/subgid               # expect an entry in both
podman unshare cat /proc/self/uid_map                # your UID mapped to 0 inside
```

Fedora: `sudo dnf install podman`

---

## 4. Files

Create this layout (any directory, e.g. `~/agent-sandbox/`):

```
agent-sandbox/
├── Containerfile
├── run-agent.sh
└── certs/            # optional corporate CA files (*.crt); keep a .gitkeep here
```

### `Containerfile`

```dockerfile
FROM docker.io/library/debian:bookworm-slim

# curl/tar/unzip/gzip: needed by the opencode installer
# git/ripgrep: used by the agent
# build-essential/pkg-config/libssl-dev: Rust builds and common -sys crates
# nodejs/npm intentionally omitted (the v2 CLI is a platform binary); add them
# back if your LSP servers or MCP tools need Node.
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates git build-essential pkg-config libssl-dev \
      curl tar unzip gzip ripgrep less \
    && rm -rf /var/lib/apt/lists/*

# Optional corporate CA(s): drop *.crt files into ./certs before building.
COPY certs/ /usr/local/share/ca-certificates/
RUN update-ca-certificates

# ---- opencode: pinned, installed as root, copied to a root-owned path ----
ARG OPENCODE_VERSION
# Optional: sha256 of the installer script you reviewed (empty = skip check)
ARG INSTALLER_SHA256=
RUN set -eux; \
    : "${OPENCODE_VERSION:?pass --build-arg OPENCODE_VERSION=x.y.z}"; \
    curl -fsSL https://opencode.ai/v2/install -o /tmp/opencode-install.sh; \
    if [ -n "${INSTALLER_SHA256}" ]; then \
      echo "${INSTALLER_SHA256}  /tmp/opencode-install.sh" | sha256sum -c -; \
    fi; \
    bash /tmp/opencode-install.sh --version "${OPENCODE_VERSION}" --no-modify-path; \
    BIN="$(find /root/.opencode -type f -name opencode | head -n1)"; \
    install -m 0755 "$BIN" /usr/local/bin/opencode; \
    rm -rf /root/.opencode /root/.cache /tmp/opencode-install.sh; \
    opencode --version

# Writable mount points; world-writable inside the image so named volumes
# are usable by the non-root --userns=keep-id user.
RUN mkdir -p /work /target /home/agent && chmod 1777 /work /target /home/agent

# Self-update cannot write to /usr/local anyway; also disable it explicitly.
# (Verify the exact variable/config key in the opencode docs for your version.)
ENV OPENCODE_DISABLE_AUTOUPDATE=1

ENV HOME=/home/agent \
    RUSTUP_HOME=/rustup \
    CARGO_HOME=/cargo \
    CARGO_TARGET_DIR=/target \
    PATH=/usr/local/bin:/usr/bin:/bin
WORKDIR /work
```

### `run-agent.sh`

```bash
#!/usr/bin/env bash
# Run opencode in a hardened rootless Podman container.
# Usage: OPENCODE_VERSION=x.y.z ./run-agent.sh /path/to/agent-clone [command...]
#   Optional env: RUST_TOOLCHAIN (default stable-x86_64-unknown-linux-gnu),
#                 REBUILD=1 (force image rebuild, pulls fresh base)
set -euo pipefail

[ "$(id -u)" -ne 0 ] || { echo "Refusing to run as root; use rootless podman." >&2; exit 1; }

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OPENCODE_VERSION=${OPENCODE_VERSION:?set OPENCODE_VERSION (e.g. 1.2.3)}
TOOLCHAIN=${RUST_TOOLCHAIN:-stable-x86_64-unknown-linux-gnu}
IMG=localhost/opencode-sandbox:$OPENCODE_VERSION
REPO=$(realpath "${1:?usage: run-agent.sh <repo-dir> [command...]}")
shift
CMD=("$@"); [ ${#CMD[@]} -gt 0 ] || CMD=(opencode)

# The agent repo must be a standalone clone, not a git worktree.
if [ -f "$REPO/.git" ]; then
  echo "$REPO looks like a git worktree. Use a standalone clone instead:" >&2
  echo "  git clone /path/to/main-repo $REPO" >&2
  exit 1
fi

# The toolchain must already be installed on the host (rustup is read-only here).
if [ ! -d "$HOME/.rustup/toolchains/$TOOLCHAIN" ]; then
  echo "Toolchain '$TOOLCHAIN' not found. Installed:" >&2
  ls "$HOME/.rustup/toolchains" >&2 || true
  echo "Set RUST_TOOLCHAIN=<name> or run: rustup toolchain install ..." >&2
  exit 1
fi

# Mount sources must exist.
mkdir -p "$HOME/.cargo/registry" "$HOME/.cargo/git"

# Build the image if missing (or on REBUILD=1).
if [ -n "${REBUILD:-}" ] || ! podman image exists "$IMG"; then
  podman build --pull=always \
    --build-arg OPENCODE_VERSION="$OPENCODE_VERSION" \
    -t "$IMG" -f "$HERE/Containerfile" "$HERE"
fi

# Proxy variables (HTTP_PROXY etc.) are forwarded by podman by default.

exec podman run --rm -it \
  --userns=keep-id --user "$(id -u):$(id -g)" \
  --cap-drop=all --security-opt no-new-privileges \
  --security-opt label=disable \
  --read-only --tmpfs /tmp:rw,exec --tmpfs /cargo:rw,exec \
  --pids-limit 512 --memory 8g --cpus 4 \
  -v "$REPO:/work:rw" \
  -v "$HOME/.rustup:/rustup:ro" \
  -v "$HOME/.cargo/registry:/cargo/registry:O" \
  -v "$HOME/.cargo/git:/cargo/git:O" \
  -v agent-target:/target \
  -v agent-home:/home/agent \
  -e RUSTUP_TOOLCHAIN="$TOOLCHAIN" \
  -e PATH="/rustup/toolchains/$TOOLCHAIN/bin:/usr/local/bin:/usr/bin:/bin" \
  -e ANTHROPIC_API_KEY -e OPENAI_API_KEY -e OPENROUTER_API_KEY \
  "$IMG" "${CMD[@]}"
```

`-e NAME` (no value) passes a variable only if it is set on the host. Keep only
the providers you actually use.

---

## 5. First-time setup on a new machine

```bash
# 1. Install podman, confirm rootless works (section 3)
# 2. Install Rust via rustup on the host if missing
rustup toolchain list

# 3. Put the files above in ~/agent-sandbox and make the script executable
chmod +x ~/agent-sandbox/run-agent.sh

# 4. (Work/office) drop your corporate CA into ~/agent-sandbox/certs/*.crt

# 5. Create a standalone clone for the agent to work in
git clone ~/src/myrepo ~/src/myrepo-agent
git -C ~/src/myrepo-agent switch -c agent/task1

# 6. Set a dedicated, budget-limited API key for the agent (not your main key)
export ANTHROPIC_API_KEY=...

# 7. Run (first run builds the image)
OPENCODE_VERSION=x.y.z ~/agent-sandbox/run-agent.sh ~/src/myrepo-agent
```

Find a version to pin with `opencode --version` on a machine that has it, or from
the project's releases page.

---

## 6. Daily workflow

1. Run the agent inside the container on the **agent clone** only.
2. Build and test **inside the container** (`cargo build`, `cargo test`).
3. Review what changed **from your main repo on the host**:

   ```bash
   cd ~/src/myrepo
   git fetch ~/src/myrepo-agent agent/task1:agent/task1
   git diff main...agent/task1
   ```

4. Pay special attention to: `Cargo.toml`, `Cargo.lock`, `build.rs`, `.cargo/config.toml`,
   CI files, scripts, and anything under `.git/`. Consider `cargo deny check` / `cargo vet`
   for dependency changes.
5. Merge/push from the main repo on the host. Only then build on the host.

**Do not run git commands inside the agent clone on the host.** Its `.git/hooks`
and `.git/config` are writable by the agent and can run code. Always `fetch` from the
main repo instead (fetching does not copy hooks).

---

## 7. Rootless rules (do not break these)

- Never run with `sudo`; images and volumes are per-user, so `sudo podman` uses a different store.
- Never mount `/run/podman/podman.sock`, `$XDG_RUNTIME_DIR/podman/podman.sock`, or `/var/run/docker.sock`.
- Don't add yourself to a `docker` group or enable the rootful `podman.socket` for this job.
- No `--privileged`, `--device`, `--cap-add`, or `--security-opt seccomp=unconfined`.
- Don't mount `~/.ssh`, `~/.aws`, `~/.config/gcloud`, `~/.cargo/bin`, `~/.cargo/credentials.toml`,
  or your whole home directory.
- Keep `--userns=keep-id` so files in the repo stay owned by you.

Checks inside a running container:

```bash
id                                   # your UID, not 0
grep Cap /proc/self/status           # CapEff: 0000000000000000
```

---

## 8. Upgrading and maintenance

| Task | How |
|---|---|
| Upgrade opencode | `OPENCODE_VERSION=<new> ./run-agent.sh ...` builds a new tag once; old tags remain for rollback |
| Refresh the Debian base / security patches | `REBUILD=1 OPENCODE_VERSION=<same> ./run-agent.sh ...` (monthly is reasonable) |
| Add a system library for a `-sys` crate | Add it to the `apt-get install` line, then rebuild |
| Reset agent state (logins, history, settings) | `podman volume rm agent-home` |
| Reset build cache | `podman volume rm agent-target` |
| Free disk space | `podman system df`, then `podman image prune -a` |
| Pin the installer script | Read it once, record `sha256sum`, build with `--build-arg INSTALLER_SHA256=...` |

### Keeping downloaded crates between runs (optional)

The `:O` overlay is discarded on exit, so crates missing from your host cache are
re-downloaded each run. To persist the upper layer **outside** `~/.cargo`:

```bash
mkdir -p ~/.cache/agent/reg-up ~/.cache/agent/reg-work
# in run-agent.sh, replace the registry mount with:
-v "$HOME/.cargo/registry:/cargo/registry:O,upperdir=$HOME/.cache/agent/reg-up,workdir=$HOME/.cache/agent/reg-work"
```

Alternatively run `cargo fetch` on the host first and build with `--offline` in the container.

---

## 9. Compatibility notes (Fedora host, Debian container)

- Only the kernel is shared; the two userlands coexist fine.
- Host `~/.rustup` toolchains run in Debian (old glibc baseline). Architecture must match.
- Binaries built in Debian run on Fedora; the reverse may not. Another reason `target/` stays separate.
- `-sys` crates link against Debian libraries in the container and Fedora's on the host;
  sharing `target/` would leave stale build-script results pointing at wrong paths.
- Because `~/.rustup` is read-only, rustup cannot auto-install a toolchain requested by
  `rust-toolchain.toml`. Install needed toolchains on the host first and set `RUST_TOOLCHAIN`.
- Zero-mismatch alternative: use `registry.fedoraproject.org/fedora:43` as the base
  (`dnf install gcc git openssl-devel pkgconf-pkg-config ripgrep`). Debian is more portable
  to non-Fedora work machines.

---

## 10. Other hosts and work machines

- **SELinux (Fedora/RHEL):** the script uses `--security-opt label=disable` so mounts from
  `$HOME` work. This relaxes SELinux separation for this container only (namespaces, dropped
  capabilities and seccomp still apply). Stricter alternative: keep the repo in a dedicated
  directory and use `:Z`, but note `:z/:Z` relabels host files, so avoid it on `~/.rustup`
  and `~/.cargo`.
- **Debian/Ubuntu:** `sudo apt install podman uidmap passt` (or `slirp4netns`). SELinux options are harmless there.
- **`:O` overlay mounts** need a recent kernel (5.13+) or `fuse-overlayfs`. If unavailable, mount
  the registry `:ro`, fetch on the host, and build with `--offline`.
- **Proxies:** `HTTP_PROXY`, `HTTPS_PROXY`, `NO_PROXY` are forwarded by Podman for both build and
  run. A proxy listening on `127.0.0.1` on the host is not reachable from the container; use
  the host's real address.
- **TLS-inspecting proxy:** put the CA in `certs/*.crt` and rebuild. If the agent still reports
  TLS errors, try `-e NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt` (unverified for opencode).
- **Company policy:** check whether sending source code to an external AI service is allowed.
  Some employers require approved tools or a self-hosted endpoint; that usually only means
  changing the provider's base URL setting.
- **Network restriction (optional, stronger):** run the container on an internal network and
  allow only your model API host (and crates.io if needed) via a small proxy. Worth doing if the
  agent reads untrusted content (web pages, issues). On first run, watch what the agent contacts.

---

## 11. Things to verify for your opencode version

These were assumed from the v1 installer and docs, not confirmed for v2:

- Installer places the binary in `~/.opencode/bin` (the Containerfile uses `find`, so it tolerates other subpaths under `/root/.opencode`).
- `--no-modify-path` is accepted (an unknown option only prints a warning in v1).
- `OPENCODE_DISABLE_AUTOUPDATE` is the correct switch (otherwise use the config-file `autoupdate` setting).
- State directories (`~/.config/opencode`, `~/.local/share/opencode`, ...). Logins stored there persist in the `agent-home` volume; passing keys via `-e` avoids storing them.
- Whether `OPENCODE_CONFIG` can point to a read-only config baked into the image to enforce conservative permissions (ask before shell/edit) and disable session sharing.

---

## 12. When to step up to a VM

Use a VM (own clone of the repo inside it, same Containerfile run inside) if:

- the repo or credentials are high-value,
- you run the agent with auto-approve/"yolo" permissions,
- it processes untrusted input, or
- you need strict network isolation.

---

## Appendix: lighter alternative (dedicated Unix user)

Good for trusted repos and supervised sessions; weaker than a container (no capability
dropping, read-only root, or seccomp; the user still sees world-readable host files).

```bash
sudo useradd -m -s /bin/bash agent && sudo passwd -l agent
setfacl -m u:agent:--x ~ && setfacl -R -m u:agent:rX ~/.rustup
sudo -u agent -i        # use this (or machinectl shell), not plain `su`
```

Optional limits without a container:

```bash
sudo systemd-run --uid=agent --pty --wait --collect \
  -p MemoryMax=8G -p TasksMax=512 -p CPUQuota=400% \
  -p NoNewPrivileges=yes -p ProtectSystem=strict -p ReadWritePaths=/home/agent \
  bash -l
```

Best of both: run the Podman setup above under that `agent` user, so even a container
escape lands in an account with none of your files.
