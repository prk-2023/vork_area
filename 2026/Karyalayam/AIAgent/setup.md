# Fedora 43 Rust AI Agent Container Setup Guide 

This guide sets up a repeatable **rootless Podman** environment on **Fedora 43** for running a 
console AI agent against a shared Git repository while reusing host Rust toolchains (`~/.rustup`) and 
cached crates (`~/.cargo`), with clean adjustments for **work** vs. **home** machines.

---

## Step 1: Verify Host Readiness on Fedora 43

1. Confirm you are running Fedora 43, Podman is installed, and rootless subuid/subgid ranges exist:
```bash
cat /etc/fedora-release
podman --version
grep "^$USER:" /etc/subuid /etc/subgid

```


*(If `subuid` or `subgid` has no entry for your user, add it or check `/etc/login.defs` and run `podman system migrate`.)*
2. Confirm your host Rust directories exist:
```bash
ls -ld "$HOME/.rustup" "$HOME/.cargo"

```


3. Ensure your non-root container UID (`1000` in the `Containerfile` below) matches your Fedora user UID so `--userns=keep-id` maps cleanly:
```bash
id -u

```


*(If your Fedora UID is not `1000`, pass `--build-arg UID="$(id -u)"` when building the image in Step 2.)*

---

## Step 2: Create the Fedora 43 `Containerfile`

Create a dedicated directory for your container definition—for example, `~/containers/rust-agent/`:

```bash
mkdir -p ~/containers/rust-agent
cd ~/containers/rust-agent

```

Create `Containerfile` with Fedora 43 as the base image, native build dependencies for common Rust crates, and a non-root user:

```dockerfile
FROM registry.fedoraproject.org/fedora:43

ARG UID=1000

RUN dnf install -y \
      gcc \
      gcc-c++ \
      clang \
      make \
      cmake \
      pkgconf-pkg-config \
      openssl-devel \
      git \
      ca-certificates \
      findutils \
      ripgrep \
      which \
    && dnf clean all

RUN useradd -m -u "${UID}" dev
USER dev
WORKDIR /workspace

```

Build the image:

```bash
podman build --build-arg UID="$(id -u)" -t fedora43-rust-agent:latest .

```

---

## Step 3: Create Named Volumes for Build Output & New Crates

Keeping `target/` and new crate downloads out of your host directories prevents build lock conflicts and avoids writing unvetted downloads directly into `~/.cargo`:

```bash
podman volume create rust-agent-target
podman volume create rust-agent-cargo-cache

```

* Mount `~/.rustup:ro` and `~/.cargo:ro` for fast access to your existing toolchains and pre-cached crates.
* Mount `rust-agent-target` to `/workspace/target` so container builds stay isolated from host build artifacts.

---

## Step 4: Create a Reusable Launch Script (`run-rust-agent`)

Create `~/bin/run-rust-agent` (and make sure `~/bin` is in your `PATH`):

```bash
mkdir -p ~/bin
cat <<'EOF' > ~/bin/run-rust-agent
#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${1:-$PWD}"
REPO_ABS="$(readlink -f "$REPO_DIR")"
VOL_SLUG="$(printf '%s' "$REPO_ABS" | sha256sum | cut -c1-12)"
TARGET_VOL="rust-target-${VOL_SLUG}"

podman volume exists "$TARGET_VOL" || podman volume create "$TARGET_VOL" >/dev/null

exec podman run -it --rm \
  --userns=keep-id \
  -v "${REPO_ABS}:/workspace:Z" \
  -v "${TARGET_VOL}:/workspace/target" \
  -v "$HOME/.rustup:/home/dev/.rustup:ro" \
  -v "$HOME/.cargo:/home/dev/.cargo:ro" \
  -e RUSTUP_HOME=/home/dev/.rustup \
  -e CARGO_HOME=/home/dev/.cargo \
  -e CARGO_TARGET_DIR=/workspace/target \
  -e PATH="/home/dev/.cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
  -w /workspace \
  fedora43-rust-agent:latest
EOF
chmod +x ~/bin/run-rust-agent

```

Run it from inside any Git repository:

```bash
cd /path/to/your/rust-repo
run-rust-agent

```

---

## Step 5: Adapt the Setup for Work vs. Home

Because your work and home environments have different policies, networks, and risk profiles, use these adjustments:

### At Work (Corporate Network, Proxies, Compliance)

* **Pass proxy & CA settings explicitly:** If your work network uses an HTTP/HTTPS proxy or custom corporate root CA, pass `-e HTTPS_PROXY=... -e HTTP_PROXY=... -e NO_PROXY=...` (and mount your corporate CA cert if `dnf` or TLS tools need it).
* **Keep `~/.cargo` read-only (`:ro`):** Avoid letting an agent modify `~/.cargo` or touch `~/.cargo/credentials.toml` / registry auth tokens.
* **Never mount work secrets or SSH agents:** Do not mount `~/.ssh`, `~/.aws`, `~/.config`, or `.env` files into the container unless strictly required and approved.
* **Prefer stronger isolation for risky tasks:** If reviewing untrusted PRs or running broad autonomous commands on work code, consider a VM/microVM workflow rather than a shared live working tree.

### At Home (Personal Projects, Faster Iteration)

* **Allow new crate downloads safely without touching `~/.cargo`:** If the agent needs crates not already in your host `~/.cargo`, mount a writable volume over `/home/dev/.cargo/registry` and `/home/dev/.cargo/git` (or set a separate `CARGO_HOME` volume) while keeping `~/.rustup:ro` so your host toolchain stays clean.
* **Use a staging clone for experimental agent runs:** When letting an agent refactor aggressively on a personal repo, run it against a separate clone or branch folder so your main working tree stays untouched until you review the diff.
* **Rebuild periodically:** Re-run `podman build --pull --build-arg UID="$(id -u)" -t fedora43-rust-agent:latest .` every few weeks to pick up Fedora 43 security and package updates.

---

## Step 6: Daily Workflow Checklist

1. Start in your target Git repo on the host and check `git status` before launching.
2. Run `run-rust-agent` so the container starts with only the repo mount, per-repo `target` volume, and read-only Rust directories.
3. Have your console AI agent edit code and run `cargo check` / `cargo test` inside `/workspace`.
4. Exit the container (`exit`) when finished—because `--rm` is set, the container cleans itself up automatically while preserving your repo edits and `rust-target-*` volume.
5. Inspect `git diff` on the host before committing or pushing.


---

Install opencode in host :
curl -fsSL https://opencode.ai/v2/install | bash

- Create a Dedicated OpenCode State Volume

Create a Podman volume so OpenCode authentication and session state persist across --rm runs without writing into your host ~/.local/share/opencode or ~/.config/opencode:

```bash 
podman volume create opencode-state
```
Verification: podman volume exists opencode-state && echo "OK" prints OK.

Mount Host OpenCode Binary into run-rust-agent
Update ~/bin/run-rust-agent to mount $HOME/.opencode/bin read-only, prepend /home/dev/.opencode/bin to PATH, and mount opencode-state at /home/dev/.local/share/opencode:

```bash 
cat <<'EOF' > ~/bin/run-rust-agent
#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${1:-$PWD}"
REPO_ABS="$(readlink -f "$REPO_DIR")"
VOL_SLUG="$(printf '%s' "$REPO_ABS" | sha256sum | cut -c1-12)"
TARGET_VOL="rust-target-${VOL_SLUG}"

podman volume exists "$TARGET_VOL" || podman volume create "$TARGET_VOL" >/dev/null
podman volume exists opencode-state || podman volume create opencode-state >/dev/null

exec podman run -it --rm \
  --userns=keep-id \
  -v "${REPO_ABS}:/workspace:Z" \
  -v "${TARGET_VOL}:/workspace/target" \
  -v "$HOME/.rustup:/home/dev/.rustup:ro" \
  -v "$HOME/.cargo:/home/dev/.cargo:ro" \
  -v "$HOME/.opencode/bin:/home/dev/.opencode/bin:ro" \
  -v "opencode-state:/home/dev/.local/share/opencode" \
  -e RUSTUP_HOME=/home/dev/.rustup \
  -e CARGO_HOME=/home/dev/.cargo \
  -e CARGO_TARGET_DIR=/workspace/target \
  -e PATH="/home/dev/.opencode/bin:/home/dev/.cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
  -w /workspace \
  fedora43-rust-agent:latest
EOF
chmod +x ~/bin/run-rust-agent
```

Verification: Run run-rust-agent inside a Git repo, then run command -v opencode && opencode --version inside the container to confirm /home/dev/.opencode/bin/opencode executes cleanly.

These steps should work for Host-installed OpenCode:

Single install on the host: Updating OpenCode on Fedora updates what the container mounts automatically—no Containerfile rebuild needed.

Isolated execution: Inside the container, opencode runs as dev with /workspace as its working directory rather than directly on your host OS.

No Containerfile changes needed: Your existing fedora43-rust-agent:latest image stays untouched. (Check ls -la "$HOME/.opencode/bin" on the host first in case the installer placed the binary under $HOME/.local/bin instead of $HOME/.opencode/bin.)


