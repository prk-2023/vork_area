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
  -v agent-home-rust:/home/agent \
  -v "$HERE/rtk-opencode.ts:/home/agent/.config/opencode/plugins/rtk.ts:ro" \
  -e RUSTUP_TOOLCHAIN="$TOOLCHAIN" \
  -e PATH="/rustup/toolchains/$TOOLCHAIN/bin:/usr/local/bin:/usr/bin:/bin" \
  -e ANTHROPIC_API_KEY -e OPENAI_API_KEY -e OPENROUTER_API_KEY \
  "$IMG" "${CMD[@]}"
