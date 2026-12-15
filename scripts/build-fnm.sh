#!/usr/bin/env bash
set -euo pipefail

# fnm pins Rust 1.88 in rust-toolchain.toml.  The workflow installs the musl
# targets for the current stable toolchain, so use that rather than letting
# rustup switch to the pinned toolchain without cross targets.
export RUSTUP_TOOLCHAIN=stable

FNM_VERSION="${1:?fnm version required}"
ARTIFACT_DIR="${2:-artifacts}"
mkdir -p "$ARTIFACT_DIR"
ARTIFACT_DIR="$(cd "$ARTIFACT_DIR" && pwd)"
WORK_DIR="${FNM_ACTIONS_WORK:-$RUNNER_TEMP/node-actions-fnm}"
PATCH_FILE="$(cd "$(dirname "$0")/.." && pwd)/patches/fnm-openwrt-musl.patch"

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

SOURCE_ARCHIVE="fnm-${FNM_VERSION}.tar.gz"
if [ ! -f "$SOURCE_ARCHIVE" ]; then
  curl -fL --retry 3 --max-time 600 \
    "https://github.com/Schniz/fnm/archive/refs/tags/v${FNM_VERSION}.tar.gz" \
    -o "$SOURCE_ARCHIVE"
fi
if [ ! -d "fnm-${FNM_VERSION}" ]; then
  tar -xzf "$SOURCE_ARCHIVE"
fi

cd "fnm-${FNM_VERSION}"
if [ ! -f .openwrt-patched ]; then
  git apply --verbose "$PATCH_FILE"
  touch .openwrt-patched
fi

cargo zigbuild --release --target aarch64-unknown-linux-musl
cargo zigbuild --release --target x86_64-unknown-linux-musl

cp target/aarch64-unknown-linux-musl/release/fnm "$ARTIFACT_DIR/fnm-arm64"
cp target/x86_64-unknown-linux-musl/release/fnm "$ARTIFACT_DIR/fnm-x64"
chmod 0755 "$ARTIFACT_DIR/fnm-arm64" "$ARTIFACT_DIR/fnm-x64"
file "$ARTIFACT_DIR/fnm-arm64" "$ARTIFACT_DIR/fnm-x64" || true
sha256sum "$ARTIFACT_DIR/fnm-arm64" "$ARTIFACT_DIR/fnm-x64"
