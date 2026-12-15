#!/usr/bin/env bash
set -euo pipefail

NODE_VERSION="${1:?Node.js version required}"
ARTIFACT_DIR="${2:-artifacts}"
mkdir -p "$ARTIFACT_DIR"
ARTIFACT_DIR="$(cd "$ARTIFACT_DIR" && pwd)"
SDK_URL="${OPENWRT_SDK_URL:-https://downloads.openwrt.org/releases/24.10.0/targets/rockchip/armv8/openwrt-sdk-24.10.0-rockchip-armv8_gcc-13.3.0_musl.Linux-x86_64.tar.zst}"
CACHE_DIR="${NODE_ACTIONS_CACHE:-$HOME/.cache/node-actions}"
WORK_DIR="${NODE_ACTIONS_WORK:-$RUNNER_TEMP/node-actions-node}"
SDK_ARCHIVE="$CACHE_DIR/$(basename "$SDK_URL")"

mkdir -p "$CACHE_DIR" "$WORK_DIR"
cd "$WORK_DIR"

SOURCE_ARCHIVE="node-v${NODE_VERSION}.tar.gz"
if [ ! -f "$SOURCE_ARCHIVE" ]; then
  curl -fL --retry 3 --max-time 900 \
    "https://github.com/nodejs/node/archive/refs/tags/v${NODE_VERSION}.tar.gz" \
    -o "$SOURCE_ARCHIVE"
fi
if [ ! -d "node-${NODE_VERSION}" ]; then
  tar -xzf "$SOURCE_ARCHIVE"
fi

if [ ! -f "$SDK_ARCHIVE" ]; then
  curl -fL --retry 3 --max-time 1800 "$SDK_URL" -o "$SDK_ARCHIVE"
fi
if [ ! -d "$WORK_DIR/sdk" ]; then
  mkdir -p "$WORK_DIR/sdk"
  tar --zstd -xf "$SDK_ARCHIVE" -C "$WORK_DIR/sdk"
fi
SDK_DIR="$(find "$WORK_DIR/sdk" -maxdepth 1 -mindepth 1 -type d | head -n 1)"
if [ -z "$SDK_DIR" ] || [ ! -d "$SDK_DIR/staging_dir" ]; then
  echo "OpenWrt SDK not found" >&2
  exit 1
fi

TOOLCHAIN_DIR="$(find "$SDK_DIR/staging_dir" -maxdepth 1 -type d -name 'toolchain-*' | head -n 1)"
if [ -z "$TOOLCHAIN_DIR" ] || [ ! -d "$TOOLCHAIN_DIR/bin" ]; then
  echo "OpenWrt toolchain not found" >&2
  exit 1
fi

export STAGING_DIR="$SDK_DIR/staging_dir"
export PATH="$TOOLCHAIN_DIR/bin:$PATH"
export CC=aarch64-openwrt-linux-musl-gcc
export CXX=aarch64-openwrt-linux-musl-g++
export AR=aarch64-openwrt-linux-musl-ar
export RANLIB=aarch64-openwrt-linux-musl-ranlib
export STRIP=aarch64-openwrt-linux-musl-strip
export LINK=aarch64-openwrt-linux-musl-g++
export CC_host=gcc
export CXX_host=g++
export AR_host=ar
export RANLIB_host=ranlib
export LINK_host=g++

cd "node-${NODE_VERSION}"
# The Node.js source tarball already contains a top-level Makefile; use the
# generated config.gypi/out/Makefile as the "configured" markers instead.
if [ ! -f config.gypi ] || [ ! -f out/Makefile ]; then
  ./configure \
    --dest-cpu=arm64 --dest-os=linux --cross-compiling \
    --prefix=/usr \
    --with-intl=small-icu \
    --without-lief \
    --v8-disable-temporal-support
fi
NO_LOAD_TARGETS="cctest.target.mk embedtest.target.mk overlapped-checker.target.mk"
make -j"$(nproc)" NO_LOAD="$NO_LOAD_TARGETS"

rm -rf "$WORK_DIR/install"
make install DESTDIR="$WORK_DIR/install" NO_LOAD="$NO_LOAD_TARGETS"

NODE_ROOT="$WORK_DIR/package/node-v${NODE_VERSION}-linux-arm64-musl"
rm -rf "$NODE_ROOT"
mkdir -p "$NODE_ROOT"
cp -a "$WORK_DIR/install/usr/." "$NODE_ROOT/"
for f in LICENSE README.md CHANGELOG.md; do
  [ -f "$f" ] && cp "$f" "$NODE_ROOT/"
done

test -x "$NODE_ROOT/bin/node"
file "$NODE_ROOT/bin/node" || true
readelf -l "$NODE_ROOT/bin/node" | grep -E 'interpreter|Requesting' || true
readelf -d "$NODE_ROOT/bin/node" | grep NEEDED || true

if command -v qemu-aarch64-static >/dev/null 2>&1; then
  QEMU="$(command -v qemu-aarch64-static)"
elif command -v qemu-aarch64 >/dev/null 2>&1; then
  QEMU="$(command -v qemu-aarch64)"
else
  QEMU=""
fi
TARGET_ROOT="$SDK_DIR/staging_dir/target-aarch64_generic_musl"
if [ -n "$QEMU" ] && [ -x "$TARGET_ROOT/lib/ld-musl-aarch64.so.1" ]; then
  "$QEMU" -L "$TARGET_ROOT" "$NODE_ROOT/bin/node" --version || true
fi

ASSET="node-v${NODE_VERSION}-linux-arm64-musl.tar.xz"
tar -cJf "$ARTIFACT_DIR/$ASSET" -C "$WORK_DIR/package" \
  "node-v${NODE_VERSION}-linux-arm64-musl"
ls -lh "$ARTIFACT_DIR/$ASSET"
sha256sum "$ARTIFACT_DIR/$ASSET"
